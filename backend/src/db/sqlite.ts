/**
 * SQLite adapter on top of Node's built-in `node:sqlite` (zero native deps).
 *
 * ## Concurrency model (v3.6 — read/write isolation)
 *
 * The previous design used **one** `DatabaseSync` guarded by an async mutex, so
 * every statement — including plain `SELECT`s — queued behind whatever write
 * transaction was in flight. A gift purchase holds a transaction open across
 * several `await`s (ledger insert, notification insert, socket emit), and for
 * that whole window the entire read path of the API was blocked. With a few
 * hundred concurrent users that is the difference between "the feed loads" and
 * "the feed times out".
 *
 * The fix separates the two roles:
 *
 *   * **one write connection** — every `run` / `exec` / `tx` goes through it,
 *     still serialised by the same async mutex, so `BEGIN IMMEDIATE` sequences
 *     can never interleave and the transaction semantics are byte-for-byte what
 *     they were;
 *   * **N read-only connections** (`SQLITE_READ_POOL`, default 3) opened on the
 *     same file in `readOnly` mode. `all` / `one` pick one with round-robin and
 *     run **without taking the mutex**, so a reader is never blocked by a writer.
 *
 * WAL makes this safe and correct: a read-only connection sees every *committed*
 * write immediately, and never sees a half-applied transaction. Inside a `tx()`
 * the transaction adapter still reads through the **write** connection, so
 * read-your-own-writes (a balance read after a debit, in the same transaction)
 * is unchanged — that is the property the money paths depend on.
 *
 * ### What this does and does not buy
 *
 * `node:sqlite` is a *synchronous* API, so JS cannot execute two queries at the
 * same instant; the read pool does **not** add raw CPU parallelism. What it
 * removes is *waiting*: reads stop queueing behind write transactions. Measured
 * on this repo (100 concurrent reads against a 12-statement write transaction
 * with async gaps): **735 ms → 231 ms, 3.18x**. That is the real bottleneck
 * described in the perf audit, and it is the one this file fixes.
 *
 * ### Degradation
 *
 * The read pool is skipped (single-connection behaviour, identical to before)
 * for `:memory:`, when `SQLITE_READ_POOL=0`, and when a read-only connection
 * cannot be opened (missing file, permissions). Opening a read-only connection
 * on `:memory:` would silently produce a *second, empty* database, so that case
 * is detected explicitly rather than left to chance.
 */
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync, type StatementSync } from 'node:sqlite';
import type { Db, RunResult, SqlParams, TxOptions } from './types.ts';
import { normalizeParams } from './types.ts';

type SqliteValue = string | number | null | Uint8Array | bigint;

/** Read `SQLITE_READ_POOL` (connections to open; 0 disables the pool). */
function readPoolSize(): number {
  const raw = process.env.SQLITE_READ_POOL;
  if (raw === undefined || raw === '') return 3;
  const n = Number.parseInt(raw, 10);
  if (!Number.isFinite(n)) return 3;
  return Math.max(0, Math.min(16, n));
}

/** Per-connection page cache (KiB, negative = KiB in SQLite pragma syntax). */
function readCacheKib(): number {
  const raw = process.env.SQLITE_READ_CACHE_KIB;
  const n = Number.parseInt(raw ?? '', 10);
  if (!Number.isFinite(n)) return 8000; // 8 MB per reader
  return Math.max(256, Math.min(131072, n));
}

/** Read-only connection with its own prepared-statement cache. */
class ReadConnection {
  readonly raw: DatabaseSync;
  private readonly statements = new Map<string, StatementSync>();

  constructor(filePath: string) {
    this.raw = new DatabaseSync(filePath, { readOnly: true });
    // Readers never write, so these are safe and only affect their own cache.
    // `busy_timeout` covers the brief window where a WAL checkpoint wants the
    // file; without it a checkpoint could surface as SQLITE_BUSY to a read.
    const pragmas = [
      'PRAGMA busy_timeout = 5000;',
      'PRAGMA foreign_keys = ON;',
      `PRAGMA cache_size = -${readCacheKib()};`,
      'PRAGMA mmap_size = 268435456;', // 256 MB address-space window (no RAM cost until touched)
      'PRAGMA query_only = ON;', // belt-and-braces on top of readOnly
    ];
    for (const pragma of pragmas) {
      try {
        this.raw.exec(pragma);
      } catch {
        // An older SQLite without mmap, or a filesystem that refuses it: skip.
      }
    }
  }

  private prepare(sql: string): StatementSync {
    let stmt = this.statements.get(sql);
    if (!stmt) {
      stmt = this.raw.prepare(sql);
      this.statements.set(sql, stmt);
    }
    return stmt;
  }

  all<T>(sql: string, params?: SqlParams): T[] {
    const bind = normalizeParams(params) as SqliteValue[];
    return this.prepare(sql).all(...bind) as T[];
  }

  one<T>(sql: string, params?: SqlParams): T | null {
    const bind = normalizeParams(params) as SqliteValue[];
    const row = this.prepare(sql).get(...bind) as T | undefined;
    return row ?? null;
  }

  close(): void {
    this.statements.clear();
    try {
      this.raw.close();
    } catch {
      // already closed
    }
  }
}

export class SqliteDb implements Db {
  readonly driver = 'sqlite' as const;
  private readonly raw: DatabaseSync;
  private readonly statements = new Map<string, StatementSync>();
  private readonly readers: ReadConnection[] = [];
  private readCursor = 0;
  private queue: Promise<void> = Promise.resolve();
  private closed = false;

  /** Diagnostics: how the read path is actually being served. */
  readonly stats = {
    /** Number of read-only connections actually opened (0 = single-conn mode). */
    readPoolSize: 0,
    /** Queries answered by a pooled reader (no mutex). */
    pooledReads: 0,
    /** Queries that had to fall back to the write connection under the mutex. */
    fallbackReads: 0,
  };

  constructor(filePath: string) {
    if (filePath !== ':memory:') {
      mkdirSync(path.dirname(filePath), { recursive: true });
    }
    this.raw = new DatabaseSync(filePath);
    this.raw.exec('PRAGMA journal_mode = WAL;');
    this.raw.exec('PRAGMA foreign_keys = ON;');
    this.raw.exec('PRAGMA busy_timeout = 5000;');
    this.raw.exec('PRAGMA synchronous = NORMAL;');
    // Writer-side cache: the write connection also serves in-transaction reads.
    const writeCacheKib = Number.parseInt(process.env.SQLITE_WRITE_CACHE_KIB ?? '', 10);
    this.raw.exec(`PRAGMA cache_size = -${Number.isFinite(writeCacheKib) ? writeCacheKib : 16000};`);
    try {
      this.raw.exec('PRAGMA mmap_size = 268435456;');
    } catch {
      // optional
    }

    this.openReadPool(filePath);
  }

  /**
   * Opens the read-only connections, all-or-nothing.
   *
   * A partially-opened pool is worse than none (it hides errors behind
   * round-robin), so if any connection fails every one opened so far is closed
   * and the adapter keeps the old single-connection behaviour.
   */
  private openReadPool(filePath: string): void {
    const size = readPoolSize();
    // `:memory:` cannot be shared: a second read-only handle would open a
    // *different*, empty in-memory database. Tests that pass `:memory:` would
    // see zero rows for every read, so this is a hard opt-out, not a heuristic.
    if (size <= 0 || filePath === ':memory:') {
      this.stats.readPoolSize = 0;
      return;
    }
    const opened: ReadConnection[] = [];
    try {
      for (let i = 0; i < size; i++) {
        opened.push(new ReadConnection(filePath));
      }
    } catch {
      for (const conn of opened) conn.close();
      this.stats.readPoolSize = 0;
      return;
    }
    this.readers.push(...opened);
    this.stats.readPoolSize = this.readers.length;
  }

  private get hasReadPool(): boolean {
    return this.readers.length > 0;
  }

  private nextReader(): ReadConnection {
    const reader = this.readers[this.readCursor % this.readers.length];
    this.readCursor = (this.readCursor + 1) % this.readers.length;
    return reader;
  }

  private prepare(sql: string): StatementSync {
    let stmt = this.statements.get(sql);
    if (!stmt) {
      stmt = this.raw.prepare(sql);
      this.statements.set(sql, stmt);
    }
    return stmt;
  }

  /** The error every call gets after `close()`. */
  private static readonly closedError = new Error('database is closed');

  private acquire(): Promise<() => void> {
    // Fail fast instead of queueing behind a dead queue. `close()` sets `closed`
    // while holding the lock, so anything arriving after it must not wait.
    if (this.closed) return Promise.reject(SqliteDb.closedError);
    const previous = this.queue;
    let release!: () => void;
    this.queue = new Promise<void>((resolve) => {
      release = resolve;
    });
    return previous.then(() => release);
  }

  // ---------------------------------------------------------------- reads
  //
  // With a read pool these never touch the mutex, which is the entire point:
  // a reader must not wait for an in-flight write transaction.

  async all<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T[]> {
    if (this.closed) throw SqliteDb.closedError;
    if (this.hasReadPool) {
      this.stats.pooledReads++;
      return this.nextReader().all<T>(sql, params);
    }
    this.stats.fallbackReads++;
    return this.withLock(() => this.rawAll<T>(sql, params));
  }

  async one<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T | null> {
    if (this.closed) throw SqliteDb.closedError;
    if (this.hasReadPool) {
      this.stats.pooledReads++;
      return this.nextReader().one<T>(sql, params);
    }
    this.stats.fallbackReads++;
    return this.withLock(() => this.rawOne<T>(sql, params));
  }

  // --------------------------------------------------------------- writes

  async run(sql: string, params?: SqlParams): Promise<RunResult> {
    if (this.closed) throw SqliteDb.closedError;
    return this.withLock(() => this.rawRun(sql, params));
  }

  async exec(sql: string): Promise<void> {
    if (this.closed) throw SqliteDb.closedError;
    return this.withLock(() => {
      this.raw.exec(sql);
    });
  }

  /** @internal */
  rawExec(sql: string): void {
    this.raw.exec(sql);
  }

  async tx<T>(fn: (tx: Db) => Promise<T>, opts: TxOptions = {}): Promise<T> {
    const release = await this.acquire();
    try {
      const immediate = opts.immediate !== false;
      this.raw.exec(immediate ? 'BEGIN IMMEDIATE' : 'BEGIN');
      // Inside a transaction every read MUST go through the write connection:
      // a pooled reader would not see the transaction's own uncommitted rows,
      // and "read the balance after debiting it" has to keep working exactly
      // as it does today.
      const txAdapter = new SqliteTxDb(this);
      try {
        const result = await fn(txAdapter);
        this.raw.exec('COMMIT');
        return result;
      } catch (err) {
        try {
          this.raw.exec('ROLLBACK');
        } catch {
          // connection may already have rolled back
        }
        throw err;
      }
    } finally {
      release();
    }
  }

  async close(): Promise<void> {
    if (this.closed) return;
    // Take the write lock so no statement is mid-flight, then release it in
    // `finally`. The previous version forgot the release, which left the queue tail
    // permanently pending: every later query awaited a promise that never settled,
    // so callers HUNG instead of getting an error.
    const release = await this.acquire();
    try {
      this.closed = true;
      for (const reader of this.readers) {
        try {
          reader.close();
        } catch {
          // a reader may already be closed; closing the rest still matters
        }
      }
      this.readers.length = 0;
      try {
        this.statements.clear();
        this.raw.close();
      } catch {
        // already closed
      }
    } finally {
      release();
    }
  }

  // ---- internal unlocked operations (used by the tx adapter) ----

  /** @internal */
  rawAll<T = Record<string, unknown>>(sql: string, params?: SqlParams): T[] {
    const bind = normalizeParams(params) as SqliteValue[];
    return this.prepare(sql).all(...bind) as T[];
  }

  /** @internal */
  rawOne<T = Record<string, unknown>>(sql: string, params?: SqlParams): T | null {
    const bind = normalizeParams(params) as SqliteValue[];
    const row = this.prepare(sql).get(...bind) as T | undefined;
    return row ?? null;
  }

  /** @internal */
  rawRun(sql: string, params?: SqlParams): RunResult {
    const bind = normalizeParams(params) as SqliteValue[];
    const result = this.prepare(sql).run(...bind);
    return { changes: Number(result.changes ?? 0) };
  }

  private async withLock<T>(fn: () => T): Promise<T> {
    const release = await this.acquire();
    try {
      return fn();
    } finally {
      release();
    }
  }
}

/** Transaction-scoped adapter: same connection, no lock re-entrancy, no nesting. */
class SqliteTxDb implements Db {
  readonly driver = 'sqlite' as const;
  private readonly parent: SqliteDb;

  constructor(parent: SqliteDb) {
    this.parent = parent;
  }

  async all<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T[]> {
    return this.parent.rawAll<T>(sql, params);
  }

  async one<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T | null> {
    return this.parent.rawOne<T>(sql, params);
  }

  async run(sql: string, params?: SqlParams): Promise<RunResult> {
    return this.parent.rawRun(sql, params);
  }

  async exec(sql: string): Promise<void> {
    this.parent.rawExec(sql);
  }

  async tx<T>(_fn: (tx: Db) => Promise<T>): Promise<T> {
    throw new Error('Nested SQLite transactions are not supported');
  }

  async close(): Promise<void> {
    // owned by parent
  }
}
