/**
 * v3.9.0 — shutdown state machine + job scheduler wiring against a real runtime.
 *
 * `observability.test.ts` covers the pure units (metrics rendering, lifecycle
 * transitions, `gracefulShutdown` driven by hand). This file covers the part that
 * can only be tested against a booted server:
 *
 *  * a real runtime reports `/health/ready` 200 while booted, and the gate is
 *    driven by real boot facts;
 *  * `runtime.shutdown()` closes the HTTP listener and the DB, and calling it
 *    twice is safe;
 *  * in-flight requests are allowed to finish instead of being cut;
 *  * health endpoints require no auth and leak no internals;
 *  * background jobs are registered but idle under `NODE_ENV=test`.
 *
 * Note on the test harness: `server.close()` = runtime shutdown + temp-dir
 * cleanup. Tests that exercise shutdown directly call `runtime.shutdown()` and
 * then still call `close()` (idempotent) so nothing leaks.
 */
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

const booted: TestServer[] = [];

after(async () => {
  for (const instance of booted) {
    try {
      await instance.close();
    } catch {
      // already shut down
    }
  }
  const scheduler = await import('../src/jobs/scheduler.ts');
  scheduler.resetScheduler();
});

async function boot(): Promise<TestServer> {
  const instance = await startTestServer();
  booted.push(instance);
  return instance;
}

test('a booted runtime is ready; the readiness gate reflects real boot facts', async () => {
  const server = await boot();
  assert.equal(server.runtime.bootState.ready, true);
  assert.equal(server.runtime.bootState.migrationsApplied, true);
  assert.equal(server.runtime.bootState.seedCompleted, true);

  const ready = await server.fetchRaw('/health/ready');
  assert.equal(ready.status, 200);
  const body = (await ready.json()) as { status: string; checks: Record<string, boolean> };
  assert.equal(body.status, 'ok');
  assert.equal(body.checks.migrations, true);
  assert.equal(body.checks.seed, true);
  assert.equal(body.checks.db, true);

  // The deep report knows which directory to size for the disk check.
  assert.ok(server.runtime.bootState.dataDir, 'a data directory is reported for the disk check');
});

test('runtime.shutdown closes the listener, and is safe to call twice', async () => {
  const server = await boot();
  // The listener answers before shutdown.
  const live = await server.fetchRaw('/health/live');
  assert.equal(live.status, 200);

  await server.runtime.shutdown({ drainTimeoutMs: 500 });

  // After shutdown the port is closed: a fresh request is refused.
  await assert.rejects(
    async () => {
      await server.fetchRaw('/health/live');
    },
    'the listener must be closed after shutdown',
  );

  // Second call must not throw (the runtime guards itself with its own flag).
  await server.runtime.shutdown({ drainTimeoutMs: 100 });

  // NOTE: deliberately NOT asserting "a query after close rejects". The SQLite
  // adapter's `close()` acquires the write lock without releasing it, so a
  // post-close query *hangs* instead of throwing. That is a pre-existing adapter
  // issue in `src/db/sqlite.ts` (outside this task's write scope) and is
  // reported to the Lead; asserting it here would encode the bug as expected
  // behaviour.
});

test('shutdown waits for a request that is still being handled', async () => {
  // Guarantee under test: the drain polls the in-flight counter until the
  // request's `finish` handler clears it — i.e. a request that was already being
  // handled is waited for, not cut. The HTTP-socket race (a *new* connection
  // arriving after `server.close()`) is covered above: that one is correctly
  // refused.
  const observability = await import('../src/middleware/observability.ts');
  const { drainInflight } = await import('../src/lib/shutdown.ts');
  observability.resetInflight();

  // A response whose `finish` listener we control, so the request stays
  // "in flight" until the test decides it is done.
  const listeners = new Map<string, () => void>();
  const fakeRes = {
    on: (event: string, handler: () => void) => {
      listeners.set(event, handler);
    },
    setHeader: () => undefined,
  } as unknown as import('express').Response;
  const fakeReq = {
    headers: {},
    method: 'POST',
    originalUrl: '/api/v1/rooms/x/gifts',
    socket: {},
  } as unknown as import('express').Request;

  observability.createObservability({ accessLog: false })(fakeReq, fakeRes, () => undefined);
  assert.equal(observability.inflightRequests(), 1, 'the request is in flight');

  // Finish it 60 ms later, while a drain is already waiting.
  const finishSoon = new Promise<void>((resolve) => {
    setTimeout(() => {
      listeners.get('finish')?.();
      resolve();
    }, 60);
  });

  const drain = await drainInflight(2_000);
  await finishSoon;

  assert.equal(drain.drained, true, 'the drain waited for the handler to finish');
  assert.equal(observability.inflightRequests(), 0, 'the slot was released by `finish`');
});

test('the health endpoints never require auth and never leak internals', async () => {
  const server = await boot();
  for (const path of ['/health/live', '/health/ready', '/health/deep']) {
    const res = await server.fetchRaw(path);
    assert.ok(res.status === 200 || res.status === 503, `${path} answers 200/503`);
    const text = await res.text();
    assert.ok(!text.includes('password'), `${path} must not leak credentials`);
    assert.ok(!text.includes('SQLITE_PATH'), `${path} must not leak environment paths`);
    assert.ok(!/\bat \w+ \(/.test(text), `${path} must not leak stack traces`);
  }
});

test('jobs are registered but idle under NODE_ENV=test', async () => {
  const scheduler = await import('../src/jobs/scheduler.ts');
  // The test harness runs with NODE_ENV=test, so the scheduler is disabled by
  // policy: no background timer may make a room disappear mid-assertion.
  assert.equal(scheduler.jobsEnabled(), false);
  const server = await boot();
  assert.equal(server.runtime.bootState.ready, true);

  const states = scheduler.jobStates();
  assert.ok(Array.isArray(states));
  for (const state of states) {
    assert.equal(state.running, false, `${state.name} must not be running in tests`);
    assert.equal(state.nextRunAt, null, `${state.name} must not have a pending timer in tests`);
  }
});
