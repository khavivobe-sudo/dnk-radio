/**
 * PostgreSQL adapter (node-postgres `pg` Pool) exposing the exact same `Db`
 * interface as the SQLite adapter. SQL is written with `?` placeholders and
 * rewritten to `$1..$n` here.
 */
import pg from 'pg';
import type { Db, RunResult, SqlParams, TxOptions } from './types.ts';
import { normalizeParams } from './types.ts';

const { Pool, types } = pg;

// pg returns BIGINT (int8, oid 20) as strings — our epoch-ms columns fit in
// Number, so parse them eagerly to keep both drivers identical.
types.setTypeParser(20, (value: string) => Number(value));

export function toPgPlaceholders(sql: string): string {
  let index = 0;
  return sql.replace(/\?/g, () => `$${(index += 1)}`);
}

export class PostgresDb implements Db {
  readonly driver = 'postgres' as const;
  private readonly pool: pg.Pool;
  private closed = false;

  constructor(connectionString: string) {
    this.pool = new Pool({
      connectionString,
      max: 10,
      idleTimeoutMillis: 30_000,
      connectionTimeoutMillis: 10_000,
      // Database DoS & deadlock-pileup hardening:
      //  - cap query runtime at 10s (stops runaway scans / ReDoS / heavy query DoS)
      //  - cap lock wait at 5s (prevents cascading wallet lock exhaustion)
      //  - abort idle-in-transaction sessions after 15s (releases abandoned locks)
      statement_timeout: 10_000,
      query_timeout: 12_000,
      lock_timeout: 5_000,
      idle_in_transaction_session_timeout: 15_000,
      application_name: 'dnk-radio-api',
    });
    this.pool.on('error', (err) => {
      // Pool-level errors must never crash the process.
      process.stderr.write(`${JSON.stringify({ ts: new Date().toISOString(), level: 'error', msg: 'pg_pool_error', error: err.message })}\n`);
    });
  }

  async all<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T[]> {
    const result = await this.pool.query(toPgPlaceholders(sql), normalizeParams(params) as unknown[]);
    return result.rows as T[];
  }

  async one<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T | null> {
    const result = await this.pool.query(toPgPlaceholders(sql), normalizeParams(params) as unknown[]);
    return (result.rows[0] as T | undefined) ?? null;
  }

  async run(sql: string, params?: SqlParams): Promise<RunResult> {
    const result = await this.pool.query(toPgPlaceholders(sql), normalizeParams(params) as unknown[]);
    return { changes: result.rowCount ?? 0 };
  }

  async exec(sql: string): Promise<void> {
    await this.pool.query(sql);
  }

  async tx<T>(fn: (tx: Db) => Promise<T>, _opts: TxOptions = {}): Promise<T> {
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      const adapter = new PostgresTxDb(client);
      try {
        const result = await fn(adapter);
        await client.query('COMMIT');
        return result;
      } catch (err) {
        try {
          await client.query('ROLLBACK');
        } catch {
          // ignore rollback failures
        }
        throw err;
      }
    } finally {
      client.release();
    }
  }

  async close(): Promise<void> {
    if (this.closed) return;
    this.closed = true;
    await this.pool.end();
  }
}

class PostgresTxDb implements Db {
  readonly driver = 'postgres' as const;
  private readonly client: pg.PoolClient;

  constructor(client: pg.PoolClient) {
    this.client = client;
  }

  async all<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T[]> {
    const result = await this.client.query(toPgPlaceholders(sql), normalizeParams(params) as unknown[]);
    return result.rows as T[];
  }

  async one<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T | null> {
    const result = await this.client.query(toPgPlaceholders(sql), normalizeParams(params) as unknown[]);
    return (result.rows[0] as T | undefined) ?? null;
  }

  async run(sql: string, params?: SqlParams): Promise<RunResult> {
    const result = await this.client.query(toPgPlaceholders(sql), normalizeParams(params) as unknown[]);
    return { changes: result.rowCount ?? 0 };
  }

  async exec(sql: string): Promise<void> {
    await this.client.query(sql);
  }

  async tx<T>(_fn: (tx: Db) => Promise<T>): Promise<T> {
    throw new Error('Nested PostgreSQL transactions are not supported');
  }

  async close(): Promise<void> {
    // owned by the pool
  }
}
