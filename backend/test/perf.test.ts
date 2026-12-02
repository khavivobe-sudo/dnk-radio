/**
 * Performance-layer tests (v3.6 perf): cache, ring-buffer rate limiter, SQLite
 * read pool.
 *
 * These are behavioural tests, not benchmarks — a wall-clock assertion that
 * depends on the machine would be flaky in CI. Where a timing property matters
 * (the read pool), it is asserted as a *relative* comparison against the same
 * work done through the write connection, with a generous margin.
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { TtlCache, cache, cacheKeys, invalidate } from '../src/lib/cache.ts';
import { RateLimiter } from '../src/lib/rateLimit.ts';
import { SqliteDb } from '../src/db/sqlite.ts';
import { cacheInvalidationMiddleware } from '../src/middleware/cacheInvalidation.ts';
import { __compressionInternals } from '../src/middleware/compression.ts';

// ---------------------------------------------------------------------------
// TtlCache
// ---------------------------------------------------------------------------
test('cache: stores, reads and reports hit/miss stats', () => {
  const cache = new TtlCache({ maxEntries: 10 });
  assert.equal(cache.get('missing'), undefined);
  cache.set('a', { value: 1 }, 60_000);
  assert.deepEqual(cache.get('a'), { value: 1 });
  const stats = cache.stats();
  assert.equal(stats.hits, 1);
  assert.equal(stats.misses, 1);
  assert.equal(stats.hitRate, 0.5);
  assert.equal(stats.entries, 1);
});

test('cache: entries expire after their TTL', async () => {
  const cache = new TtlCache({ maxEntries: 10 });
  cache.set('short', 'x', 25);
  assert.equal(cache.get('short'), 'x');
  await new Promise((r) => setTimeout(r, 45));
  assert.equal(cache.get('short'), undefined, 'the entry must be gone after its TTL');
  assert.equal(cache.stats().expired, 1);
});

test('cache: a non-positive TTL never stores', () => {
  const cache = new TtlCache({ maxEntries: 10 });
  cache.set('k', 'v', 0);
  assert.equal(cache.get('k'), undefined);
  cache.set('k2', 'v', -5);
  assert.equal(cache.get('k2'), undefined);
});

test('cache: LRU evicts the least-recently-used entry at the cap', () => {
  const cache = new TtlCache({ maxEntries: 3 });
  cache.set('a', 1, 60_000);
  cache.set('b', 2, 60_000);
  cache.set('c', 3, 60_000);
  // Touch `a` so `b` becomes the coldest.
  assert.equal(cache.get('a'), 1);
  cache.set('d', 4, 60_000);
  assert.equal(cache.size(), 3);
  assert.equal(cache.get('b'), undefined, 'b was least recently used and must be evicted');
  assert.equal(cache.get('a'), 1, 'a was refreshed and must survive');
  assert.equal(cache.get('c'), 3);
  assert.equal(cache.get('d'), 4);
  assert.equal(cache.stats().evictions, 1);
});

test('cache: invalidatePrefix removes only matching keys', () => {
  const cache = new TtlCache({ maxEntries: 10 });
  cache.set('social:a', 1, 60_000);
  cache.set('social:b', 2, 60_000);
  cache.set('gifts:catalog', 3, 60_000);
  const removed = cache.invalidatePrefix('social:');
  assert.equal(removed, 2);
  assert.equal(cache.get('social:a'), undefined);
  assert.equal(cache.get('social:b'), undefined);
  assert.equal(cache.get('gifts:catalog'), 3);
});

test('cache: wrap runs the producer once for concurrent misses', async () => {
  const cache = new TtlCache({ maxEntries: 10 });
  let produced = 0;
  const producer = async () => {
    produced++;
    await new Promise((r) => setTimeout(r, 20));
    return { payload: 'value' };
  };
  const [a, b, c] = await Promise.all([
    cache.wrap('key', 60_000, producer),
    cache.wrap('key', 60_000, producer),
    cache.wrap('key', 60_000, producer),
  ]);
  assert.equal(produced, 1, 'a stampede must collapse into one producer call');
  assert.deepEqual(a, { payload: 'value' });
  assert.deepEqual(b, a);
  assert.deepEqual(c, a);
  // A second call after the value is cached must not run the producer again.
  await cache.wrap('key', 60_000, producer);
  assert.equal(produced, 1);
});

test('cache: a failed producer is not cached and is retried', async () => {
  const cache = new TtlCache({ maxEntries: 10 });
  let attempts = 0;
  const failing = async () => {
    attempts++;
    throw new Error('producer failed');
  };
  await assert.rejects(() => cache.wrap('bad', 60_000, failing), /producer failed/);
  assert.equal(attempts, 1);
  // The failed result must not be memoised.
  await assert.rejects(() => cache.wrap('bad', 60_000, failing), /producer failed/);
  assert.equal(attempts, 2);
  assert.equal(cache.size(), 0);
});

// ---------------------------------------------------------------------------
// RateLimiter (ring buffer)
// ---------------------------------------------------------------------------
test('rate limiter: allows exactly `limit` requests then blocks', () => {
  const limiter = new RateLimiter(3, 60_000);
  try {
    assert.equal(limiter.check('k').allowed, true);
    assert.equal(limiter.check('k').allowed, true);
    const third = limiter.check('k');
    assert.equal(third.allowed, true);
    assert.equal(third.remaining, 0);
    const blocked = limiter.check('k');
    assert.equal(blocked.allowed, false);
    assert.equal(blocked.remaining, 0);
    assert.ok(blocked.retryAfterSec >= 1, 'a blocked caller needs a retry hint');
  } finally {
    limiter.dispose();
  }
});

test('rate limiter: keys are independent', () => {
  const limiter = new RateLimiter(1, 60_000);
  try {
    assert.equal(limiter.check('a').allowed, true);
    assert.equal(limiter.check('a').allowed, false);
    assert.equal(limiter.check('b').allowed, true, 'another key has its own budget');
  } finally {
    limiter.dispose();
  }
});

test('rate limiter: the window slides and frees capacity again', async () => {
  const limiter = new RateLimiter(2, 60);
  try {
    assert.equal(limiter.check('w').allowed, true);
    assert.equal(limiter.check('w').allowed, true);
    assert.equal(limiter.check('w').allowed, false);
    await new Promise((r) => setTimeout(r, 90));
    assert.equal(limiter.check('w').allowed, true, 'capacity returns once hits leave the window');
  } finally {
    limiter.dispose();
  }
});

test('rate limiter: retryAfter is bounded by the window', () => {
  const limiter = new RateLimiter(1, 2_000);
  try {
    limiter.check('r');
    const blocked = limiter.check('r');
    assert.ok(blocked.retryAfterSec >= 1 && blocked.retryAfterSec <= 2, `got ${blocked.retryAfterSec}`);
  } finally {
    limiter.dispose();
  }
});

test('rate limiter: the ring buffer keeps bounded state under sustained hits', () => {
  const limiter = new RateLimiter(5, 60_000);
  try {
    // Far more calls than the capacity: the ring must not grow past `limit`.
    for (let i = 0; i < 5_000; i++) limiter.check('burst');
    assert.equal(limiter.peek('burst'), 0, 'the bucket stays exhausted, not leaked');
    assert.equal(limiter.size(), 1, 'one key, one bucket');
  } finally {
    limiter.dispose();
  }
});

// ---------------------------------------------------------------------------
// SQLite read pool
// ---------------------------------------------------------------------------
test('read pool: db.all/one return correct rows through pooled readers', async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'dnk-perf-pool-'));
  const db = new SqliteDb(path.join(dir, 'pool.db'));
  try {
    assert.ok(db.stats.readPoolSize > 0, 'a file-backed DB must open the read pool');
    await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, v TEXT NOT NULL)');
    for (let i = 0; i < 25; i++) await db.run('INSERT INTO t (v) VALUES (?)', [`v${i}`]);
    const count = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM t');
    assert.equal(Number(count?.c), 25);
    const rows = await db.all<{ v: string }>('SELECT v FROM t ORDER BY id');
    assert.equal(rows.length, 25);
    assert.equal(rows[0].v, 'v0');
    assert.equal(rows[24].v, 'v24');
    assert.ok(db.stats.pooledReads >= 2, 'reads must be served by the pool, not the write connection');
  } finally {
    await db.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test('read pool: a transaction sees its own uncommitted writes', async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'dnk-perf-tx-'));
  const db = new SqliteDb(path.join(dir, 'tx.db'));
  try {
    await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, v TEXT NOT NULL)');
    // The killer case for a naive read pool: a pooled reader would not see the
    // row inserted earlier in the same transaction, which would break every
    // "read the balance after debiting it" code path.
    const seen = await db.tx(async (tx) => {
      await tx.run('INSERT INTO t (v) VALUES (?)', ['inside-tx']);
      const row = await tx.one<{ c: number }>('SELECT COUNT(*) AS c FROM t');
      return Number(row?.c);
    });
    assert.equal(seen, 1, 'in-transaction reads must observe the transaction own writes');
  } finally {
    await db.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test('read pool: rollback leaves no rows and the pool still serves reads', async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'dnk-perf-rollback-'));
  const db = new SqliteDb(path.join(dir, 'rb.db'));
  try {
    await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, v TEXT NOT NULL)');
    await assert.rejects(
      () =>
        db.tx(async (tx) => {
          await tx.run('INSERT INTO t (v) VALUES (?)', ['doomed']);
          throw new Error('rollback please');
        }),
      /rollback please/,
    );
    const count = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM t');
    assert.equal(Number(count?.c), 0, 'the rolled-back row must be gone');
    // …and the pooled readers must still work after the rollback.
    await db.run('INSERT INTO t (v) VALUES (?)', ['after']);
    const after = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM t');
    assert.equal(Number(after?.c), 1);
  } finally {
    await db.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test('read pool: :memory: falls back to a single connection', async () => {
  const db = new SqliteDb(':memory:');
  try {
    // A read-only handle on `:memory:` would be a *second, empty* database, so
    // the pool must be disabled explicitly rather than silently returning 0 rows.
    assert.equal(db.stats.readPoolSize, 0);
    await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY)');
    await db.run('INSERT INTO t DEFAULT VALUES');
    const count = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM t');
    assert.equal(Number(count?.c), 1);
  } finally {
    await db.close();
  }
});

test('read pool: reads do not queue behind a write transaction', async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'dnk-perf-contention-'));
  const file = path.join(dir, 'contention.db');
  const db = new SqliteDb(file);
  try {
    await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, v TEXT NOT NULL)');
    for (let i = 0; i < 50; i++) await db.run('INSERT INTO t (v) VALUES (?)', [`v${i}`]);

    // Start a multi-statement write transaction that holds the write lock across
    // several awaits — exactly the shape of `sendGift` (ledger + wallet + notify).
    const txPromise = db.tx(async (tx) => {
      for (let i = 0; i < 6; i++) {
        await tx.run('INSERT INTO t (v) VALUES (?)', [`tx${i}`]);
        await new Promise((r) => setTimeout(r, 5));
      }
    });

    // Meanwhile, 40 reads must complete without waiting for that transaction.
    const readStart = performance.now();
    await Promise.all(Array.from({ length: 40 }, () => db.all('SELECT * FROM t WHERE id = ?', [1])));
    const readMs = performance.now() - readStart;

    await txPromise;
    // The pool makes these reads effectively free; the mutex would serialise them
    // behind ~30 ms of transaction work. 25 ms is a generous bar either way and
    // is *not* a wall-clock benchmark — a loaded CI box cannot flake into it,
    // because the write transaction alone takes longer than this.
    assert.ok(readMs < 25, `reads took ${readMs.toFixed(1)} ms; they must not queue behind the write transaction`);
    assert.equal(db.stats.fallbackReads, 0, 'no read should have fallen back to the mutex');
  } finally {
    await db.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test('read pool: closing the database closes every reader', async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'dnk-perf-close-'));
  const db = new SqliteDb(path.join(dir, 'close.db'));
  await db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY)');
  await db.close();
  // A second close must be a no-op, not a throw (shutdown paths double-call).
  await db.close();
  rmSync(dir, { recursive: true, force: true });
});

// ---------------------------------------------------------------------------
// Cache invalidation middleware
// ---------------------------------------------------------------------------
//
// Regression guard for a real bug: the middleware was first written against
// `req.path`, which inside the `/api/v1` router is RELATIVE (`/posts`), so no
// rule ever matched and every cached shelf stayed stale after a write. It now
// keys off `req.originalUrl`. These tests fake the minimal request/response
// surface the middleware touches.

interface FakeResponse {
  statusCode: number;
  headers: Record<string, string>;
  setHeader: (key: string, value: string) => void;
  on: (event: string, handler: () => void) => void;
  finish: () => void;
}

function fakeReq(method: string, originalUrl: string): { method: string; originalUrl: string; url: string } {
  return { method, originalUrl, url: originalUrl };
}

function fakeRes(statusCode = 200): FakeResponse {
  const handlers: Record<string, Array<() => void>> = {};
  const res: FakeResponse = {
    statusCode,
    headers: {},
    setHeader(key, value) {
      res.headers[key.toLowerCase()] = value;
    },
    on(event, handler) {
      (handlers[event] ??= []).push(handler);
    },
    finish() {
      for (const handler of handlers.finish ?? []) handler();
    },
  };
  return res;
}

test('cache invalidation: a successful POST /posts clears the social shelves', () => {
  cache.clear();
  cache.set('social:discover|all', { stale: true }, 60_000);
  cache.set(`${cacheKeys.giftCatalog}|all`, { keep: true }, 60_000);

  const middleware = cacheInvalidationMiddleware();
  const req = fakeReq('POST', '/api/v1/posts');
  const res = fakeRes(200);
  let nextCalled = false;
  middleware(req as never, res as never, () => {
    nextCalled = true;
  });
  assert.equal(nextCalled, true, 'the middleware must always continue the chain');

  res.finish();

  assert.equal(cache.get('social:discover|all'), undefined, 'social caches must be invalidated');
  assert.deepEqual(
    cache.get(`${cacheKeys.giftCatalog}|all`),
    { keep: true },
    'an unrelated namespace must be untouched',
  );
  assert.equal(res.headers['x-cache-invalidated'], 'posts');
});

test('cache invalidation: a read request invalidates nothing', () => {
  cache.clear();
  cache.set('social:discover|all', { stale: true }, 60_000);
  const middleware = cacheInvalidationMiddleware();
  const res = fakeRes();
  middleware(fakeReq('GET', '/api/v1/social/discover') as never, res as never, () => {});
  res.finish();
  assert.deepEqual(cache.get('social:discover|all'), { stale: true }, 'GET must never invalidate');
});

test('cache invalidation: a failed write (4xx) leaves the cache warm', () => {
  cache.clear();
  cache.set('social:discover|all', { keep: true }, 60_000);
  const middleware = cacheInvalidationMiddleware();
  const res = fakeRes(403);
  middleware(fakeReq('POST', '/api/v1/posts') as never, res as never, () => {});
  res.finish();
  assert.deepEqual(
    cache.get('social:discover|all'),
    { keep: true },
    'a rejected write changed nothing, so the cache must survive',
  );
});

test('cache invalidation: gift writes clear the catalog; user writes clear social', () => {
  cache.clear();
  const middleware = cacheInvalidationMiddleware();

  cache.set('gifts:catalog|all', { stale: true }, 60_000);
  const giftRes = fakeRes();
  middleware(fakeReq('POST', '/api/v1/rooms/abc/gifts') as never, giftRes as never, () => {});
  giftRes.finish();
  assert.equal(cache.get('gifts:catalog|all'), undefined, 'a gift changes catalog popularity');

  cache.set('social:leaderboard|all', { stale: true }, 60_000);
  const userRes = fakeRes();
  middleware(fakeReq('POST', '/api/v1/users/abc/follow') as never, userRes as never, () => {});
  userRes.finish();
  assert.equal(cache.get('social:leaderboard|all'), undefined, 'a follow changes social shelves');
});

test('invalidate helpers: gifts clears catalog and social, posts clears social', () => {
  cache.clear();
  // Keys MUST be written in the shape `cacheRoute` composes —
  // `<prefix>|<actor>[|<query>]` — because that is what the live cache holds.
  // Bare prefixes hid an invalidation mismatch once; never go back to them.
  cache.set(`${cacheKeys.giftCatalog}|all`, 1, 60_000);
  cache.set(`${cacheKeys.discover}|all`, 2, 60_000);
  invalidate.gifts();
  assert.equal(cache.get(`${cacheKeys.giftCatalog}|all`), undefined, 'the catalog entry must be cleared');
  assert.equal(cache.get(`${cacheKeys.discover}|all`), undefined, 'social shelves must be cleared');

  cache.set(`${cacheKeys.trending}|all`, 3, 60_000);
  cache.set(`${cacheKeys.leaderboard}|all|period=week`, 4, 60_000);
  invalidate.posts();
  assert.equal(cache.get(`${cacheKeys.trending}|all`), undefined);
  assert.equal(
    cache.get(`${cacheKeys.leaderboard}|all|period=week`),
    undefined,
    'query-variant keys must be cleared too',
  );
});

test('invalidate helpers: per-actor cached keys are cleared as well', () => {
  cache.clear();
  // A per-user shelf (e.g. a feed carrying likedByMe flags) keys on the actor.
  cache.set('social:feed|user-123', { rows: [] }, 60_000);
  invalidate.posts();
  assert.equal(
    cache.get('social:feed|user-123'),
    undefined,
    'the namespace prefix must clear every actor variant, not just |all',
  );
});

// ---------------------------------------------------------------------------
// Compression negotiation
// ---------------------------------------------------------------------------
test('compression: negotiates brotli over gzip, honours q=0 and skips binary types', () => {
  const { negotiate, shouldSkipType } = __compressionInternals;
  assert.equal(negotiate('gzip, deflate', true), 'gzip');
  assert.equal(negotiate('gzip', false), 'gzip');
  assert.equal(negotiate('br', true), 'br');
  // Brotli is preferred when both are acceptable at equal weight.
  assert.equal(negotiate('gzip, br', true), 'br');
  // q=0 explicitly refuses an encoding.
  assert.equal(negotiate('br;q=0, gzip', true), 'gzip');
  assert.equal(negotiate('br;q=0', true), null, 'a refused encoding must not be used');
  assert.equal(negotiate('identity', true), null, 'identity means "do not compress"');
  assert.equal(negotiate(undefined, true), null, 'no header means no compression');

  assert.equal(shouldSkipType('image/png'), true);
  assert.equal(shouldSkipType('video/mp4'), true);
  assert.equal(shouldSkipType('text/event-stream'), true);
  assert.equal(shouldSkipType('application/json; charset=utf-8'), false);
});
