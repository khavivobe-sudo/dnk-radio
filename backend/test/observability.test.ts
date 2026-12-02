/**
 * v3.9.0 — observability: metrics, layered health, lifecycle, graceful shutdown
 * and the background-job scheduler.
 *
 * The suite is split into three kinds of test on purpose:
 *
 *  * **Pure unit tests** (metrics rendering, path normalisation, scoring) — no
 *    server, no timers, so they are fast and deterministic;
 *  * **In-process lifecycle tests** — the real state machine and the real
 *    shutdown sequence, driven directly (never a real SIGTERM, which would kill
 *    the test runner);
 *  * **HTTP tests against a booted runtime** — `/health/*`, `/metrics` opt-in,
 *    `X-Request-Id` echo and the in-flight gauge.
 */
import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createServer as createHttpServer } from 'node:http';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

// ===========================================================================
// 1. METRICS — pure unit tests
// ===========================================================================

test('metrics: counters increment per label set and render Prometheus text', async () => {
  const { incCounter, readCounter, renderMetrics, resetMetrics, registerDefaultMetrics } = await import(
    '../src/lib/metrics.ts'
  );
  registerDefaultMetrics();
  resetMetrics();

  incCounter('dnk_http_requests_total', { method: 'GET', path: '/api/v1/rooms', status: '200' });
  incCounter('dnk_http_requests_total', { method: 'GET', path: '/api/v1/rooms', status: '200' }, 2);
  incCounter('dnk_http_requests_total', { method: 'POST', path: '/api/v1/rooms', status: '201' });

  assert.equal(readCounter('dnk_http_requests_total', { method: 'GET', path: '/api/v1/rooms', status: '200' }), 3);
  assert.equal(readCounter('dnk_http_requests_total', { method: 'POST', path: '/api/v1/rooms', status: '201' }), 1);
  assert.equal(
    readCounter('dnk_http_requests_total', { method: 'DELETE', path: '/api/v1/rooms', status: '204' }),
    0,
    'an unseen series reads as zero, never undefined',
  );

  const text = renderMetrics();
  assert.match(text, /^# HELP dnk_http_requests_total /m, 'HELP line present');
  assert.match(text, /^# TYPE dnk_http_requests_total counter$/m, 'TYPE line present');
  assert.match(
    text,
    /^dnk_http_requests_total\{method="GET",path="\/api\/v1\/rooms",status="200"\} 3$/m,
    'series line uses sorted labels and the exact value',
  );
  // Labels must be sorted alphabetically so the output is stable between scrapes.
  assert.ok(!/status="200",method=/.test(text), 'labels must be sorted');
});

test('metrics: histogram buckets are cumulative and the +Inf bucket equals count', async () => {
  const { observeHistogram, readHistogram, renderMetrics, resetMetrics } = await import('../src/lib/metrics.ts');
  resetMetrics();

  // 3 ms, 12 ms, 60 ms → bucket 5:1, 10:0 extra, 25:1 extra, 50:1 extra…
  observeHistogram('dnk_http_request_duration_ms', 3, { method: 'GET', path: '/a' });
  observeHistogram('dnk_http_request_duration_ms', 12, { method: 'GET', path: '/a' });
  observeHistogram('dnk_http_request_duration_ms', 60, { method: 'GET', path: '/a' });

  const series = readHistogram('dnk_http_request_duration_ms', { method: 'GET', path: '/a' });
  assert.ok(series, 'histogram series exists');
  assert.deepEqual(series!.buckets, [5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000], 'documented buckets');
  // Cumulative: 3 ≤ 5 → 1; 12 >10 and ≤25 → 2; 60 ≤100 → 3.
  assert.deepEqual(series!.counts, [1, 1, 2, 2, 3, 3, 3, 3, 3, 3]);
  assert.equal(series!.count, 3);
  assert.equal(series!.sum, 75);

  const text = renderMetrics();
  assert.match(text, /^# TYPE dnk_http_request_duration_ms histogram$/m);
  assert.match(
    text,
    /^dnk_http_request_duration_ms_bucket\{method="GET",path="\/a",le="25"\} 2$/m,
    'cumulative bucket value',
  );
  assert.match(text, /^dnk_http_request_duration_ms_bucket\{method="GET",path="\/a",le="\+Inf"\} 3$/m);
  assert.match(text, /^dnk_http_request_duration_ms_sum\{method="GET",path="\/a"\} 75$/m);
  assert.match(text, /^dnk_http_request_duration_ms_count\{method="GET",path="\/a"\} 3$/m);
});

test('metrics: gauges set/replace and are exported with their labels', async () => {
  const { setGauge, addGauge, readGauge, renderMetrics, resetMetrics } = await import('../src/lib/metrics.ts');
  resetMetrics();

  setGauge('dnk_process_memory_bytes', 1024, { type: 'rss' });
  setGauge('dnk_process_memory_bytes', 2048, { type: 'rss' }); // replaces, never sums
  assert.equal(readGauge('dnk_process_memory_bytes', { type: 'rss' }), 2048);

  addGauge('dnk_ws_connections', 1);
  addGauge('dnk_ws_connections', 1);
  addGauge('dnk_ws_connections', -1);
  assert.equal(readGauge('dnk_ws_connections'), 1, 'addGauge tracks a live connection count');

  const text = renderMetrics();
  assert.match(text, /^# TYPE dnk_ws_connections gauge$/m);
  assert.match(text, /^dnk_ws_connections 1$/m);
});

test('metrics: path normalisation collapses ids so cardinality stays bounded', async () => {
  const { normalisePath } = await import('../src/lib/metrics.ts');

  assert.equal(normalisePath('/api/v1/rooms/3f2a1b4c-5d6e-4f70-8192-a3b4c5d6e7f8/gifts'), '/api/v1/rooms/:id/gifts');
  assert.equal(normalisePath('/api/v1/posts/42/like'), '/api/v1/posts/:n/like');
  assert.equal(normalisePath('/api/v1/social/hashtags/trending-topics'), '/api/v1/social/hashtags/trending-topics');
  assert.equal(normalisePath('/api/v1/users/@alice/posts'), '/api/v1/users/:username/posts');
  assert.equal(normalisePath('/api/v1/very/long').length < 30, true);
  assert.equal(normalisePath(''), '/', 'empty path is the root');
  // Query strings never become part of the series key.
  assert.equal(normalisePath('/api/v1/rooms?limit=20&cursor=abc'), '/api/v1/rooms');
  // A made-up opaque token is collapsed.
  assert.equal(normalisePath('/api/v1/x/AbCdEfGhIjKlMnOpQrStUvWx_yz'), '/api/v1/x/:token');
});

test('metrics: unknown metrics are ignored instead of growing the registry', async () => {
  const { incCounter, seriesCount, resetMetrics } = await import('../src/lib/metrics.ts');
  resetMetrics();
  incCounter('dnk_metric_that_does_not_exist', { bad: 'label' });
  assert.equal(seriesCount('dnk_metric_that_does_not_exist'), 0);
});

test('metrics: a family folds new labels into __overflow__ past its cap', async () => {
  const { incCounter, readCounter, resetMetrics, OVERFLOW_LABEL } = await import('../src/lib/metrics.ts');
  resetMetrics();
  // Drive more distinct label sets than the family cap (2000). Every value must
  // still be counted: the cap only changes which series counts it.
  for (let i = 0; i < 2_050; i += 1) {
    incCounter('dnk_http_requests_total', { method: 'GET', path: `/api/v1/test-route-${i}`, status: '200' });
  }
  // The overflow series carries the ALL-overflow label set (every label folds).
  const overflow = readCounter('dnk_http_requests_total', {
    method: OVERFLOW_LABEL,
    path: OVERFLOW_LABEL,
    status: OVERFLOW_LABEL,
  });
  assert.ok(overflow > 0, 'requests beyond the cap are still counted in the overflow series');
  resetMetrics();
});

// ===========================================================================
// 2. HEALTH — unit + HTTP
// ===========================================================================

test('health: runCheck converts a throw into a fail and a hang into a timeout', async () => {
  const { runCheck, CHECK_TIMEOUT_MS } = await import('../src/lib/health.ts');
  assert.equal(CHECK_TIMEOUT_MS, 2_000);

  const ok = await runCheck(() => ({ status: 'ok' as const }));
  assert.equal(ok.status, 'ok');
  assert.ok(ok.durationMs >= 0);

  const failed = await runCheck(() => {
    throw new Error('boom');
  });
  assert.equal(failed.status, 'fail');
  assert.equal(failed.error, 'boom');

  const started = Date.now();
  const timedOut = await runCheck(
    () =>
      new Promise<{ status: 'ok' }>((resolve) => {
        // Never resolves: the checker must still answer.
        void resolve;
      }),
    40,
  );
  assert.equal(timedOut.status, 'timeout');
  assert.ok(Date.now() - started < 1_000, 'a hung check must not block the probe');
});

test('health: liveness is dependency-free and always ok', async () => {
  const { liveness } = await import('../src/lib/health.ts');
  const result = liveness();
  assert.equal(result.status, 'ok');
  assert.equal(typeof result.uptimeSec, 'number');
  assert.ok(Number.isFinite(Date.parse(result.at)), 'ISO timestamp');
});

test('health: readiness fails when boot facts are incomplete', async () => {
  const { readiness } = await import('../src/lib/health.ts');
  const db = { driver: 'sqlite', one: async () => ({ ok: 1 }) } as never;

  const ready = await readiness({ db, migrationsApplied: true, seedCompleted: true });
  assert.equal(ready.status, 'ok');
  assert.deepEqual(ready.checks, { db: true, migrations: true, seed: true });
  assert.equal(ready.reason, null);

  const noMigrations = await readiness({ db, migrationsApplied: false, seedCompleted: true });
  assert.equal(noMigrations.status, 'fail');
  assert.equal(noMigrations.reason, 'migrations');

  const noSeed = await readiness({ db, migrationsApplied: true, seedCompleted: false });
  assert.equal(noSeed.status, 'fail');
  assert.equal(noSeed.reason, 'seed');

  const dbDown = await readiness({
    db: { driver: 'sqlite', one: async () => null } as never,
    migrationsApplied: true,
    seedCompleted: true,
  });
  assert.equal(dbDown.status, 'fail');
  assert.equal(dbDown.reason, 'db');
});

test('health: deep report classifies components and critical failures', async () => {
  const { deepHealth, CRITICAL_COMPONENTS } = await import('../src/lib/health.ts');
  assert.deepEqual(CRITICAL_COMPONENTS, ['db', 'migrations', 'seed']);

  const goodDb = { driver: 'sqlite', one: async () => ({ ok: 1 }) } as never;
  const healthy = await deepHealth({
    db: goodDb,
    migrationsApplied: true,
    seedCompleted: true,
    version: '1.2.3',
  });
  assert.equal(healthy.version, '1.2.3');
  // This unit test runs without a Socket.IO server, so the honest overall verdict
  // is `degraded` (nothing is broken, one component is absent). A fully booted
  // runtime reports `ok` — that is asserted in the HTTP test below.
  assert.ok(['ok', 'degraded'].includes(healthy.status), `unexpected status ${healthy.status}`);
  for (const name of ['db', 'migrations', 'seed', 'cache', 'ws', 'memory', 'uptime']) {
    assert.ok(healthy.components[name], `component ${name} must be reported`);
    assert.ok(
      ['ok', 'degraded', 'fail', 'timeout'].includes(healthy.components[name]!.status),
      `${name} has a valid status`,
    );
  }
  assert.equal(healthy.components.db!.status, 'ok');
  assert.equal(healthy.components.migrations!.status, 'ok');
  // No io initialised in this unit test → the WS check must degrade, not fail.
  assert.equal(healthy.components.ws!.status, 'degraded');

  const failed = await deepHealth({
    db: { driver: 'sqlite', one: async () => null } as never,
    migrationsApplied: true,
    seedCompleted: true,
  });
  assert.equal(failed.status, 'fail', 'a dead DB fails the report');
  assert.equal(failed.components.db!.status, 'fail');
});

test('health: HTTP live/ready/deep answer the documented shapes and statuses', async () => {
  const server = await startTestServer();
  try {
    const live = await server.fetchRaw('/health/live');
    assert.equal(live.status, 200);
    const liveBody = (await live.json()) as { status: string; uptimeSec: number; at: string };
    assert.equal(liveBody.status, 'ok');
    assert.equal(typeof liveBody.uptimeSec, 'number');
    assert.ok(Number.isFinite(Date.parse(liveBody.at)));

    const ready = await server.fetchRaw('/health/ready');
    assert.equal(ready.status, 200, 'a booted runtime is ready');
    const readyBody = (await ready.json()) as { status: string; checks: Record<string, boolean>; reason: unknown };
    assert.equal(readyBody.status, 'ok');
    assert.deepEqual(readyBody.checks, { db: true, migrations: true, seed: true });
    assert.equal(readyBody.reason, null);

    const deep = await server.fetchRaw('/health/deep');
    assert.equal(deep.status, 200);
    const deepBody = (await deep.json()) as {
      status: string;
      components: Record<string, { status: string }>;
      lifecycle: { state: string };
      version: string;
    };
    assert.equal(deepBody.status, 'ok');
    assert.equal(deepBody.components.db!.status, 'ok');
    assert.equal(deepBody.components.migrations!.status, 'ok');
    assert.equal(deepBody.components.seed!.status, 'ok');
    assert.equal(typeof deepBody.version, 'string');
    assert.equal(deepBody.lifecycle.state, 'ready', 'the runtime marked the lifecycle ready');
  } finally {
    await server.close();
  }
});

// ===========================================================================
// 3. REQUEST ID + METRICS ENDPOINT (HTTP)
// ===========================================================================

test('X-Request-Id is generated, echoed, and a sane client value is preserved', async () => {
  const server = await startTestServer();
  try {
    const generated = await server.fetchRaw('/health/live');
    const id = generated.headers.get('x-request-id');
    assert.ok(id && id.length >= 8, 'a request id must always be present');
    assert.match(id!, /^[0-9a-f-]{36}$/i, 'the generated id is a UUID');

    const preserved = await server.fetchRaw('/health/live', { headers: { 'x-request-id': 'trace-abc-123' } });
    assert.equal(preserved.headers.get('x-request-id'), 'trace-abc-123');

    // Values the sanitizer must reject are replaced rather than echoed. (A
    // newline cannot even be sent by `fetch`, so the cases below use inputs the
    // HTTP layer accepts but the log/header layer must not trust: over-long and
    // space-containing values.)
    const tooLong = 'x'.repeat(200);
    const longRes = await server.fetchRaw('/health/live', { headers: { 'x-request-id': tooLong } });
    const longId = longRes.headers.get('x-request-id');
    assert.ok(longId !== tooLong, 'an over-long id must not be echoed');
    assert.match(longId!, /^[0-9a-f-]{36}$/i);

    const spacedRes = await server.fetchRaw('/health/live', { headers: { 'x-request-id': 'two words' } });
    const spacedId = spacedRes.headers.get('x-request-id');
    assert.ok(spacedId !== 'two words', 'an id with whitespace must not be echoed');
    assert.match(spacedId!, /^[0-9a-f-]{36}$/i);
  } finally {
    await server.close();
  }
});

test('/metrics is off by default and serves Prometheus text when enabled', async () => {
  const { metricsEnabled } = await import('../src/lib/metrics.ts');
  assert.equal(metricsEnabled({} as NodeJS.ProcessEnv), false, 'off unless explicitly enabled');
  assert.equal(metricsEnabled({ METRICS_ENABLED: '0' } as NodeJS.ProcessEnv), false);
  assert.equal(metricsEnabled({ METRICS_ENABLED: '1' } as NodeJS.ProcessEnv), true);
  assert.equal(metricsEnabled({ METRICS_ENABLED: 'true' } as NodeJS.ProcessEnv), true);

  // Disabled (default): the route does not exist at all.
  const disabled = await startTestServer();
  try {
    const res = await disabled.fetchRaw('/metrics');
    assert.equal(res.status, 404, '/metrics must not exist without METRICS_ENABLED=1');
  } finally {
    await disabled.close();
  }

  // Enabled: real Prometheus text with our families.
  process.env.METRICS_ENABLED = '1';
  // Reset first: earlier tests in this file drive thousands of synthetic series
  // through the shared process-wide registry.
  const metrics = await import('../src/lib/metrics.ts');
  metrics.resetMetrics();
  const enabled = await startTestServer();
  try {
    await enabled.api('GET', '/api/v1/health');
    expectOk(await enabled.api('GET', '/api/v1/gifts/catalog'), 'catalog');

    const res = await enabled.fetchRaw('/metrics');
    assert.equal(res.status, 200);
    assert.match(res.headers.get('content-type') ?? '', /text\/plain/, 'Prometheus content type');
    const text = await res.text();
    assert.match(text, /^# TYPE dnk_http_requests_total counter$/m);
    assert.match(text, /^# TYPE dnk_http_request_duration_ms histogram$/m);
    assert.match(text, /^# TYPE dnk_process_memory_bytes gauge$/m);
    assert.match(text, /^# TYPE dnk_ws_connections gauge$/m);
    assert.match(text, /^# TYPE dnk_jobs_registered gauge$/m);
    assert.match(text, /^# TYPE dnk_inflight_requests gauge$/m);
    // At least one real request was counted, and `/metrics` itself was excluded.
    assert.match(text, /^dnk_http_requests_total\{method="GET",path="\/api\/v1\/gifts\/catalog",status="200"\} 1$/m);
    assert.ok(!/path="\/metrics"/.test(text), 'the scrape endpoint must not pollute its own metrics');
  } finally {
    delete process.env.METRICS_ENABLED;
    await enabled.close();
  }
});

// ===========================================================================
// 4. LIFECYCLE + GRACEFUL SHUTDOWN
// ===========================================================================

test('lifecycle: legal transitions only, draining is visible to readiness', async () => {
  const lifecycle = await import('../src/lib/lifecycle.ts');
  lifecycle.resetLifecycle();

  assert.equal(lifecycle.lifecycleState(), 'starting');
  assert.equal(lifecycle.isDraining(), false);
  assert.equal(lifecycle.markReady(), true);
  assert.equal(lifecycle.lifecycleState(), 'ready');
  assert.equal(lifecycle.markReady(), false, 'ready is idempotent');

  // Illegal: ready → stopped without draining.
  assert.equal(lifecycle.finishShutdown(), false);
  assert.equal(lifecycle.lifecycleState(), 'ready');

  assert.equal(lifecycle.beginShutdown('SIGTERM'), true);
  assert.equal(lifecycle.lifecycleState(), 'draining');
  assert.equal(lifecycle.isDraining(), true);
  assert.equal(lifecycle.lifecycleSnapshot().signal, 'SIGTERM');

  lifecycle.recordShutdownStep('close_server');
  lifecycle.recordShutdownStep('close_db');
  lifecycle.recordShutdownStep('close_db'); // idempotent
  assert.deepEqual(lifecycle.lifecycleSnapshot().shutdownSteps, ['close_server', 'close_db']);

  assert.equal(lifecycle.finishShutdown(), true);
  assert.equal(lifecycle.lifecycleState(), 'stopped');
  assert.equal(lifecycle.isDraining(), true);

  lifecycle.resetLifecycle();
  assert.equal(lifecycle.lifecycleState(), 'starting');
});

test('lifecycle: a boot failure is terminal, and reset restores the initial state', async () => {
  const lifecycle = await import('../src/lib/lifecycle.ts');
  lifecycle.resetLifecycle();
  assert.equal(lifecycle.failLifecycle('migration failed'), true);
  assert.equal(lifecycle.lifecycleState(), 'failed');
  assert.equal(lifecycle.lifecycleSnapshot().failure, 'migration failed');
  assert.equal(lifecycle.markReady(), false, 'a failed process cannot become ready');
  lifecycle.resetLifecycle();
  assert.equal(lifecycle.lifecycleState(), 'starting');
});

test('shutdown: the full sequence closes every handle in order and reports timings', async () => {
  const { gracefulShutdown } = await import('../src/lib/shutdown.ts');
  const lifecycle = await import('../src/lib/lifecycle.ts');
  const observability = await import('../src/middleware/observability.ts');
  lifecycle.resetLifecycle();
  lifecycle.markReady();
  observability.resetInflight();

  const called: string[] = [];
  let closed = false;
  const server = createHttpServer((_req, res) => {
    // A handler that never answers: shutdown must not wait for it forever.
    void res;
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));

  const result = await gracefulShutdown({
    signal: 'SIGTERM',
    server,
    readinessDelayMs: 0,
    drainTimeoutMs: 100,
    forceExitMs: 0, // never call process.exit from a test
    steps: {
      closeServer: () => undefined,
      closeIo: () => {
        called.push('closeIo');
      },
      stopJobs: () => {
        called.push('stopJobs');
      },
      closeDb: async () => {
        await new Promise<void>((resolve) => setTimeout(resolve, 5));
        called.push('closeDb');
        closed = true;
      },
      extra: [{ name: 'presence_dispose', run: () => called.push('presence') }],
    },
  });

  assert.equal(result.ok, true);
  assert.deepEqual(called, ['closeIo', 'stopJobs', 'presence', 'closeDb'], 'steps run in dependency order');
  assert.equal(closed, true, 'the DB was closed');
  assert.equal(typeof result.steps.close_db, 'number', 'per-step timing recorded');
  assert.equal(typeof result.steps.drain_inflight, 'number');
  assert.equal(lifecycle.lifecycleState(), 'stopped');
  lifecycle.resetLifecycle();
});

test('shutdown: overlapping calls are refused, a later sequential call runs again', async () => {
  const { gracefulShutdown } = await import('../src/lib/shutdown.ts');
  const lifecycle = await import('../src/lib/lifecycle.ts');
  lifecycle.resetLifecycle();
  lifecycle.markReady();

  let closedCount = 0;
  const server = createHttpServer((_req, res) => res.end('ok'));
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));

  const run = (signal: string): Promise<{ ok: boolean; totalMs: number }> =>
    gracefulShutdown({
      signal,
      server,
      readinessDelayMs: 0,
      drainTimeoutMs: 50,
      forceExitMs: 0,
      steps: {
        closeServer: () => undefined,
        closeIo: () => undefined,
        stopJobs: () => undefined,
        closeDb: async () => {
          await new Promise<void>((resolve) => setTimeout(resolve, 20));
          closedCount += 1;
        },
      },
    });

  // Two CONCURRENT calls (SIGTERM + SIGINT arriving together): exactly one
  // sequence runs, so the DB is closed once.
  const [first, second] = await Promise.all([run('SIGTERM'), run('SIGINT')]);
  assert.equal(first.ok, true);
  assert.equal(second.ok, true);
  assert.equal(closedCount, 1, 'overlapping shutdowns must not close twice');
  const refused = [first, second].filter((result) => result.totalMs === 0);
  assert.equal(refused.length, 1, 'the overlapping call short-circuits');

  // A subsequential call is a *different* runtime's shutdown: it runs, because a
  // process-wide "already drained" flag would make a second runtime leak its DB.
  await run('SIGTERM');
  assert.equal(closedCount, 2, 'a later sequential call gets its own sequence');
  lifecycle.resetLifecycle();
});

test('shutdown: drainInflight waits for in-flight work and reports a timeout', async () => {
  const { drainInflight } = await import('../src/lib/shutdown.ts');
  const observability = await import('../src/middleware/observability.ts');
  observability.resetInflight();
  // `waitedMs` is wall-clock: with nothing in flight the function returns on its
  // first pass, but two `Date.now()` reads can still straddle a millisecond
  // boundary. Asserting `waitedMs === 0` made this test fail roughly one run in
  // fifty on a loaded machine. What actually matters is that it drained at once
  // rather than sleeping out the budget.
  const immediate = await drainInflight(50);
  assert.equal(immediate.drained, true);
  assert.equal(immediate.remaining, 0);
  assert.ok(immediate.waitedMs < 50, `drained without waiting the budget (waited ${immediate.waitedMs}ms)`);

  // Simulate a request holding the slot: create a wrapped response and never
  // finish it.
  observability.resetInflight();
  const fakeRes = { on: () => undefined, setHeader: () => undefined } as unknown as import('express').Response;
  const fakeReq = { headers: {}, method: 'GET', originalUrl: '/x', socket: {} } as unknown as import('express').Request;
  const middleware = observability.createObservability({ accessLog: false });
  middleware(fakeReq, fakeRes, () => undefined);
  assert.equal(observability.inflightRequests(), 1);

  const timedOut = await drainInflight(30);
  assert.equal(timedOut.drained, false);
  assert.equal(timedOut.remaining, 1);
  observability.resetInflight();
});

// ===========================================================================
// 5. JOB SCHEDULER
// ===========================================================================

test('scheduler: kill switch, interval run, no self-overlap and failure counting', async () => {
  const scheduler = await import('../src/jobs/scheduler.ts');
  const metrics = await import('../src/lib/metrics.ts');
  scheduler.resetScheduler();
  metrics.resetMetrics();
  scheduler.registerJob({ name: 'tick', intervalMs: 20, timeoutMs: 1_000, jitterMs: 0, run: () => undefined });

  assert.equal(scheduler.jobsEnabled({ JOBS_ENABLED: '0' } as NodeJS.ProcessEnv), false);
  assert.equal(scheduler.jobsEnabled({ JOBS_ENABLED: '1' } as NodeJS.ProcessEnv), true);
  assert.equal(scheduler.jobsEnabled({ NODE_ENV: 'test' } as NodeJS.ProcessEnv), false, 'tests are idle by default');
  assert.equal(scheduler.jobsEnabled({} as NodeJS.ProcessEnv), true, 'on in production/development');

  const ticked = await scheduler.runJobByName('tick');
  assert.ok(ticked);
  assert.equal(ticked!.runs, 1);
  assert.equal(ticked!.successes, 1);
  assert.equal(ticked!.failures, 0);
  assert.equal(metrics.readCounter('dnk_job_runs_total', { job: 'tick', outcome: 'success' }), 1);

  // Failure + timeout both count as failed runs.
  scheduler.registerJob({
    name: 'boom',
    intervalMs: 20,
    timeoutMs: 30,
    jitterMs: 0,
    run: () => {
      throw new Error('nope');
    },
  });
  const failed = await scheduler.runJobByName('boom');
  assert.equal(failed!.failures, 1);
  assert.equal(failed!.lastError, 'nope');
  assert.equal(metrics.readCounter('dnk_job_failures_total', { job: 'boom' }), 1);

  scheduler.registerJob({
    name: 'hang',
    intervalMs: 20,
    timeoutMs: 20,
    jitterMs: 0,
    run: () => new Promise<void>(() => undefined),
  });
  const hung = await scheduler.runJobByName('hang');
  assert.equal(hung!.failures, 1);
  assert.match(hung!.lastError ?? '', /timed out/);

  // No self-overlap: a job that is still running rejects the second run.
  let release: (() => void) | null = null;
  scheduler.registerJob({
    name: 'slow',
    intervalMs: 20,
    timeoutMs: 1_000,
    jitterMs: 0,
    run: () =>
      new Promise<void>((resolve) => {
        release = resolve;
      }),
  });
  const running = scheduler.runJobByName('slow');
  const skipped = await scheduler.runJobByName('slow');
  assert.equal(skipped!.skipped, 1, 'the overlapping tick was skipped, not queued');
  assert.equal(metrics.readCounter('dnk_job_runs_total', { job: 'slow', outcome: 'skipped' }), 1);
  release?.();
  const finished = await running;
  assert.equal(finished!.successes, 1);

  assert.equal(scheduler.jobStates().length, 4);
  scheduler.resetScheduler();
  assert.equal(scheduler.jobStates().length, 0);
});

test('scheduler: start/stop own the timers and jitter is deterministic', async () => {
  const scheduler = await import('../src/jobs/scheduler.ts');
  scheduler.resetScheduler();

  let runs = 0;
  scheduler.registerJob({ name: 'counter', intervalMs: 15, timeoutMs: 500, jitterMs: 0, run: () => void (runs += 1) });
  // Disabled in tests: starting must not schedule anything.
  assert.equal(scheduler.jobsEnabled({ NODE_ENV: 'test' } as NodeJS.ProcessEnv), false);
  scheduler.startScheduler();
  await new Promise<void>((resolve) => setTimeout(resolve, 60));
  assert.equal(runs, 0, 'nothing runs while the scheduler is disabled');
  assert.equal(scheduler.jobState('counter')!.nextRunAt, null);

  // Deterministic jitter: same name → same offset, and always within 10 %.
  const a = scheduler.jitterFor('room_reaper', 60_000);
  const b = scheduler.jitterFor('room_reaper', 60_000);
  const c = scheduler.jitterFor('ledger_audit', 60_000);
  assert.equal(a, b, 'jitter is stable for one job name');
  assert.notEqual(a, c, 'different jobs get different offsets');
  assert.ok(a >= 0 && a <= 6_000, 'jitter stays inside 10 % of the interval');

  scheduler.stopScheduler();
  scheduler.resetScheduler();
});

// ===========================================================================
// 6. ERROR TAXONOMY (correlation id reaches the envelope)
// ===========================================================================

test('errors: status map is canonical and every code has a status', async () => {
  const { ERROR_STATUS, statusForCode, isClientSafeStatus, buildErrorEnvelope } = await import('../src/lib/errorTaxonomy.ts');
  const { ErrorCodes } = await import('../src/lib/errors.ts');

  for (const code of Object.values(ErrorCodes)) {
    assert.equal(typeof statusForCode(code), 'number', `${code} must have an HTTP status`);
    assert.ok(statusForCode(code) >= 400, `${code} must map to an error status`);
  }
  assert.equal(statusForCode(ErrorCodes.NOT_FOUND), 404);
  assert.equal(statusForCode(ErrorCodes.INSUFFICIENT_DIAMONDS), 402);
  assert.equal(statusForCode(ErrorCodes.ROOM_ENDED), 410);
  assert.equal(statusForCode('SOME_UNKNOWN_CODE'), 500, 'an unmapped code defaults to 500');
  assert.equal(ERROR_STATUS[ErrorCodes.RATE_LIMITED], 429);

  assert.equal(isClientSafeStatus(400), true);
  assert.equal(isClientSafeStatus(500), false);

  const envelope = buildErrorEnvelope({
    code: 'NOT_FOUND',
    message: 'Không tìm thấy',
    requestId: 'trace-1',
    isProd: true,
  });
  assert.deepEqual(envelope, { error: { code: 'NOT_FOUND', message: 'Không tìm thấy', requestId: 'trace-1' } });

  // A 500 in production always hides its real message, even if asked not to.
  const hidden = buildErrorEnvelope({
    code: 'INTERNAL',
    message: 'SQLITE_ERROR: no such table: users',
    requestId: 'trace-2',
    isProd: true,
  });
  assert.equal(hidden.error.message, 'Lỗi hệ thống, vui lòng thử lại sau');
  assert.ok(!hidden.error.message.includes('SQLITE'));
});

test('errors: the correlation id is echoed and a 404 keeps the error envelope', async () => {
  const server = await startTestServer();
  try {
    const res = await server.fetchRaw('/api/v1/definitely-not-a-route', {
      headers: { 'x-request-id': 'trace-err-1' },
    });
    assert.equal(res.status, 404);
    assert.equal(res.headers.get('x-request-id'), 'trace-err-1');
    const body = (await res.json()) as { error?: { code?: string; message?: string; requestId?: string } };
    assert.equal(body.error?.code, 'NOT_FOUND');
    assert.equal(typeof body.error?.message, 'string');
    assert.equal(body.error?.requestId, 'trace-err-1', 'the envelope carries the correlation id');
    // No stack trace / internals leak on a normal 404.
    assert.ok(!JSON.stringify(body).includes('at '), 'no stack frames in the envelope');
  } finally {
    await server.close();
  }
});

test('errors: a validation failure uses the same envelope shape', async () => {
  const server = await startTestServer();
  try {
    const session: Session = await server.devLogin(uniqueEmail('obs.err'));
    const res = await server.api('POST', '/api/v1/posts', { token: session.accessToken, body: {} });
    assert.equal(res.status, 400);
    const body = res.body as { error?: { code?: string; message?: string; requestId?: string } };
    assert.equal(body.error?.code, 'VALIDATION_ERROR');
    assert.equal(typeof body.error?.message, 'string');
    assert.equal(typeof body.error?.requestId, 'string', 'every error envelope carries a request id');
  } finally {
    await server.close();
  }
});

test('errors: a validation failure uses the same envelope shape', async () => {
  const server = await startTestServer();
  try {
    const session: Session = await server.devLogin(uniqueEmail('obs.err'));
    const res = await server.api('POST', '/api/v1/posts', { token: session.accessToken, body: {} });
    assert.equal(res.status, 400);
    const body = res.body as { error?: { code?: string; message?: string } };
    assert.equal(body.error?.code, 'VALIDATION_ERROR');
    assert.equal(typeof body.error?.message, 'string');
  } finally {
    await server.close();
  }
});
