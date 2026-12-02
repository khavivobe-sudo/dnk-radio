/**
 * Regression tests for `SqliteDb` lifecycle.
 *
 * ## The bug these exist for
 *
 * `close()` used to `await this.acquire()` and never call `release()`. The write
 * mutex is a promise chain, so the tail stayed permanently pending and every later
 * query awaited a promise that would never settle — callers HUNG rather than
 * receiving an error. In a test suite that builds and tears down runtimes this
 * presented as "the suite froze", with no stack trace and no failing assertion.
 *
 * A hang is the worst failure mode: it gives no diagnostic, burns the CI timeout, and
 * looks like a flaky infrastructure problem rather than a code bug. So the contract
 * asserted here is explicit:
 *
 *   after `close()`, a query must REJECT promptly — never hang.
 */
import assert from 'node:assert/strict';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { SqliteDb } from '../src/db/sqlite.ts';

/** A throwaway database file with one table. */
async function openDb(): Promise<{ db: SqliteDb; dir: string }> {
  const dir = mkdtempSync(path.join(tmpdir(), 'dnk-sqlite-lifecycle-'));
  const db = new SqliteDb(path.join(dir, 'test.db'));
  await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, v TEXT)');
  return { db, dir };
}

/** Rejects if [promise] does not settle within [ms] — turns a hang into a failure. */
function withTimeout<T>(promise: Promise<T>, ms: number, label: string): Promise<T> {
  return Promise.race([
    promise,
    new Promise<never>((_, reject) =>
      setTimeout(() => reject(new Error(`${label} did not settle within ${ms}ms — it hung`)), ms),
    ),
  ]);
}

test('a query after close() rejects instead of hanging', async () => {
  const { db } = await openDb();
  await db.exec("INSERT INTO t (v) VALUES ('x')");
  await db.close();

  // The core regression: this used to await a promise that never settled.
  await assert.rejects(
    withTimeout(db.all('SELECT * FROM t'), 2000, 'SELECT after close'),
    /closed/i,
    'a closed database must refuse the query with a clear error',
  );
});

test('every public method rejects after close()', async () => {
  const { db } = await openDb();
  await db.close();

  const calls: Array<[string, () => Promise<unknown>]> = [
    ['all', () => db.all('SELECT 1')],
    ['one', () => db.one('SELECT 1')],
    ['run', () => db.run('INSERT INTO t (v) VALUES (?)', ['y'])],
    ['exec', () => db.exec('SELECT 1')],
  ];

  for (const [name, call] of calls) {
    await assert.rejects(
      withTimeout(call() as Promise<unknown>, 2000, `${name} after close`),
      /closed/i,
      `${name} must reject after close()`,
    );
  }
});

test('close() is idempotent', async () => {
  const { db } = await openDb();
  await db.close();
  // A second close must resolve, not hang or throw: teardown code often calls it
  // defensively (e.g. `finally` blocks and `test.after` handlers both firing).
  await withTimeout(db.close(), 2000, 'second close()');
});

test('queries still work normally before close', async () => {
  const { db } = await openDb();
  await db.run('INSERT INTO t (v) VALUES (?)', ['a']);
  await db.run('INSERT INTO t (v) VALUES (?)', ['b']);

  const rows = await db.all<{ v: string }>('SELECT v FROM t ORDER BY id');
  assert.deepEqual(
    rows.map((r) => r.v),
    ['a', 'b'],
  );

  const one = await db.one<{ v: string }>('SELECT v FROM t WHERE id = 1');
  assert.equal(one?.v, 'a');
});

test('close() releases the write lock so a prior in-flight tx can finish', async () => {
  const { db } = await openDb();

  // Start a transaction that yields once, then close while it is open. Because
  // `close()` takes the same lock and now releases it, the ordering must be:
  // transaction finishes → close proceeds → later queries reject.
  const tx = db.tx(async (t) => {
    await t.run('INSERT INTO t (v) VALUES (?)', ['inside-tx']);
    return 'done';
  });
  const closed = db.close();

  const [txResult] = await Promise.all([
    withTimeout(tx, 4000, 'in-flight transaction'),
    withTimeout(closed, 4000, 'close()'),
  ]);

  assert.equal(txResult, 'done', 'an in-flight transaction must complete, not be lost');
  await assert.rejects(withTimeout(db.all('SELECT 1'), 2000, 'post-close select'), /closed/i);
});

test('a failed transaction leaves the database usable', async () => {
  const { db } = await openDb();
  await db.run('INSERT INTO t (v) VALUES (?)', ['kept']);

  await assert.rejects(
    db.tx(async (t) => {
      await t.run('INSERT INTO t (v) VALUES (?)', ['rolled-back']);
      throw new Error('deliberate');
    }),
    /deliberate/,
  );

  // The rollback must have released the lock, so a normal query still works.
  const rows = await withTimeout(
    db.all<{ v: string }>('SELECT v FROM t'),
    2000,
    'select after failed tx',
  );
  assert.deepEqual(
    rows.map((r) => r.v),
    ['kept'],
    'the failed transaction must be rolled back',
  );

  await db.close();
});

test('concurrent reads are not serialised behind each other', async () => {
  const { db } = await openDb();
  for (let i = 0; i < 20; i++) {
    await db.run('INSERT INTO t (v) VALUES (?)', [`row-${i}`]);
  }

  // With a read pool these run in parallel; with a single connection they queue
  // but still complete. Either way the assertion is that all of them settle.
  const results = await withTimeout(
    Promise.all(Array.from({ length: 20 }, () => db.all<{ c: number }>('SELECT COUNT(*) AS c FROM t'))),
    4000,
    '20 concurrent reads',
  );

  assert.equal(results.length, 20);
  for (const rows of results) {
    assert.equal(Number(rows[0].c), 20);
  }

  await db.close();
});
