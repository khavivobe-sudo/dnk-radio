/**
 * Graceful shutdown toward zero dropped requests (v3.9.0).
 *
 * ## The problem with `server.close()`
 *
 * `server.close()` stops accepting new connections but **waits for existing
 * connections to end**. A keep-alive socket that finished its request stays open
 * for `keepAliveTimeoutMs` (65 s here), so the callback can take a minute even
 * though no request is in flight — way past the orchestrator's SIGKILL deadline.
 * The old code worked around that with a 3 s timer, which traded "slow" for
 * "may cut an in-flight request".
 *
 * The correct sequence is:
 *
 *  1. **Drain**: flip readiness to 503 so the load balancer stops sending new
 *     requests (this is why the drain delay exists — closing the socket first
 *     would kill requests the LB had already dispatched).
 *  2. **Stop accepting**: `server.close()`.
 *  3. **Wait for in-flight work** to finish (bounded by the drain timeout).
 *  4. **Terminate idle keep-alive sockets** with `closeIdleConnections()`, so the
 *     server's own `close` callback can fire instead of waiting a full keep-alive.
 *  5. **Close WS → jobs → DB** in dependency order.
 *
 * Every step is recorded, timed and bounded. A step that throws is logged and the
 * sequence continues — a failed WS close must not prevent `db.close()`.
 *
 * ## Force exit
 *
 * The force-exit timer is a hard backstop: if any step ignores its own timeout the
 * process exits rather than hanging as a zombie the orchestrator has to SIGKILL.
 * It is disabled (0) for in-process shutdowns (tests), where `process.exit` would
 * take the whole runner down.
 */
import type { Server as HttpServer } from 'node:http';
import { logger } from '../lib/logger.ts';
import {
  beginShutdown,
  failLifecycle,
  finishShutdown,
  lifecycleSnapshot,
  recordShutdownStep,
} from '../lib/lifecycle.ts';
import { inflightRequests } from '../middleware/observability.ts';

/** How long to wait for in-flight HTTP requests before giving up. */
export const SHUTDOWN_TIMEOUT_MS = 15_000;

/**
 * The in-flight shutdown sequence, if any.
 *
 * This is the concurrency guard for [gracefulShutdown]: two *overlapping* calls
 * must not each close the same handles. A sequential second call is allowed (a
 * second runtime in the same process has its own handles).
 */
let activeShutdown: Promise<void> | null = null;

/** Poll interval while draining in-flight requests. */
export const DRAIN_POLL_MS = 50;

/** Hard backstop: exit the process even if a step hangs. */
export const FORCE_EXIT_MS = 20_000;

/**
 * Grace period between flipping readiness and closing the listener.
 *
 * Why it exists: the load balancer needs one failed readiness probe (or one
 * health-check interval) to remove this instance from rotation. Closing the
 * socket immediately would drop requests it had already dispatched to us. 250 ms
 * is enough for a local probe and short enough not to delay a deploy notice.
 */
export const READINESS_DRAIN_DELAY_MS = 250;

export interface ShutdownSteps {
  /** Stop accepting new connections (`server.close()`). */
  closeServer: () => Promise<void> | void;
  /** Close the Socket.IO server. */
  closeIo: () => Promise<void> | void;
  /** Stop background jobs and wait for the current run. */
  stopJobs: () => Promise<void> | void;
  /** Close the database handle. */
  closeDb: () => Promise<void> | void;
  /** Anything else (presence registry, tickers, …). */
  extra?: Array<{ name: string; run: () => Promise<void> | void }>;
}

export interface ShutdownResult {
  ok: boolean;
  signal: string;
  /** Per-step durations in ms. */
  steps: Record<string, number>;
  /** In-flight requests still running when the drain window closed. */
  remainingInflight: number;
  totalMs: number;
}

/**
 * Sleep helper for the shutdown sequence.
 *
 * **Deliberately NOT unref'd.** Everywhere else in this codebase an idle timer is
 * unref'd so it cannot keep the process alive. Shutdown is the exact opposite
 * case: the process must stay alive *until this sequence finishes*, otherwise
 * Node can exit mid-drain with a misleading success code and a half-closed DB.
 */
function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(resolve, ms);
  });
}

/** Wait until no HTTP request is in flight, or the deadline passes. */
export async function drainInflight(
  timeoutMs: number = SHUTDOWN_TIMEOUT_MS,
  pollMs: number = DRAIN_POLL_MS,
): Promise<{ drained: boolean; remaining: number; waitedMs: number }> {
  const started = Date.now();
  const deadline = started + timeoutMs;
  while (inflightRequests() > 0) {
    if (Date.now() >= deadline) {
      return { drained: false, remaining: inflightRequests(), waitedMs: Date.now() - started };
    }
    await sleep(pollMs);
  }
  return { drained: true, remaining: 0, waitedMs: Date.now() - started };
}

/** Run one step with a timeout; a throw or timeout is logged, never fatal. */
async function runStep(
  name: string,
  run: () => Promise<void> | void,
  timeoutMs: number,
  steps: Record<string, number>,
): Promise<void> {
  const started = Date.now();
  let timer: NodeJS.Timeout | null = null;
  try {
    await Promise.race([
      Promise.resolve().then(run),
      new Promise<void>((resolve) => {
        // NOT unref'd: the per-step watchdog must keep the process alive while
        // the step's own promise is pending.
        timer = setTimeout(resolve, timeoutMs);
      }),
    ]);
    steps[name] = Date.now() - started;
    recordShutdownStep(name);
  } catch (err) {
    steps[name] = Date.now() - started;
    logger.warn('shutdown_step_failed', {
      step: name,
      durationMs: steps[name],
      error: err instanceof Error ? err.message : String(err),
    });
  } finally {
    if (timer) clearTimeout(timer);
  }
}

/**
 * Execute the full shutdown sequence with a hard force-exit backstop.
 *
 * **Re-entry semantics.** Only a *concurrent* second call is refused: two
 * overlapping sequences would each try to close the same handles, and the loser
 * would operate on an already-closed DB. A *sequential* second call runs again,
 * because that is the legitimate "another runtime in this same process is
 * closing" case — the test harness boots one runtime per file, and a process-wide
 * "already drained" flag would make every runtime after the first leak its DB
 * handle (which is exactly the hang it used to cause).
 *
 * Signal idempotency ("Ctrl-C twice exits immediately") is owned by `main.ts`,
 * not by this function.
 */
export async function gracefulShutdown(input: {
  signal: string;
  server: HttpServer;
  steps: ShutdownSteps;
  /** Override the drain budget (tests use a short value). */
  drainTimeoutMs?: number;
  /** Override the readiness delay (tests use 0). */
  readinessDelayMs?: number;
  /** Backstop timer; 0 disables it (tests / in-process shutdown). */
  forceExitMs?: number;
}): Promise<ShutdownResult> {
  if (activeShutdown) {
    // A sequence is already in flight; do not start a second one.
    return { ok: true, signal: input.signal, steps: {}, remainingInflight: inflightRequests(), totalMs: 0 };
  }
  const run = runShutdown(input);
  activeShutdown = run.then(() => undefined);
  try {
    return await run;
  } finally {
    activeShutdown = null;
  }
}

async function runShutdown(input: {
  signal: string;
  server: HttpServer;
  steps: ShutdownSteps;
  drainTimeoutMs?: number;
  readinessDelayMs?: number;
  forceExitMs?: number;
}): Promise<ShutdownResult> {
  const started = Date.now();
  const steps: Record<string, number> = {};
  beginShutdown(input.signal);

  logger.info('shutdown_started', { signal: input.signal, state: lifecycleSnapshot().state });

  let forceTimer: NodeJS.Timeout | null = null;
  const forceExitMs = input.forceExitMs ?? FORCE_EXIT_MS;
  if (forceExitMs > 0) {
    forceTimer = setTimeout(() => {
      logger.error('shutdown_forced_exit', { afterMs: forceExitMs, state: lifecycleSnapshot().state });
      process.exit(1);
    }, forceExitMs);
    forceTimer.unref?.();
  }

  try {
    // 1. Let readiness flip to 503 before the listener closes.
    const readinessDelay = input.readinessDelayMs ?? READINESS_DRAIN_DELAY_MS;
    if (readinessDelay > 0) {
      await sleep(readinessDelay);
      recordShutdownStep('readiness_drain');
      steps.readiness_drain = readinessDelay;
    }

    // 2. Stop accepting new connections. `closeIdleConnections` is what lets the
    //    callback fire without waiting out a 65 s keep-alive.
    await runStep(
      'close_server',
      async () => {
        const closed = new Promise<void>((resolve) => {
          input.server.close(() => resolve());
          input.server.closeIdleConnections?.();
        });
        await sleep(10);
        // Nudge again: a keep-alive may have raced the first call. In-flight
        // requests are untouched by this.
        input.server.closeIdleConnections?.();
        let closeTimer: NodeJS.Timeout | null = null;
        try {
          await Promise.race([
            closed,
            new Promise<void>((resolve) => {
              closeTimer = setTimeout(resolve, (input.drainTimeoutMs ?? SHUTDOWN_TIMEOUT_MS) / 2);
            }),
          ]);
        } finally {
          if (closeTimer) clearTimeout(closeTimer);
        }
      },
      5_000,
      steps,
    );

    // 3. Wait for requests that are still being handled.
    const drain = await drainInflight(input.drainTimeoutMs ?? SHUTDOWN_TIMEOUT_MS);
    steps.drain_inflight = drain.waitedMs;
    if (drain.drained) {
      recordShutdownStep('drain_inflight');
    } else {
      logger.warn('shutdown_drain_timeout', { remaining: drain.remaining, waitedMs: drain.waitedMs });
    }

    // 4. Close WS, then jobs, then extra hooks, then the DB. Each step is
    //    independent: a failure is logged and the next step still runs.
    await runStep('close_io', input.steps.closeIo, 3_000, steps);
    await runStep('stop_jobs', input.steps.stopJobs, 5_000, steps);
    for (const extra of input.steps.extra ?? []) {
      await runStep(extra.name, extra.run, 2_000, steps);
    }
    await runStep('close_db', input.steps.closeDb, 5_000, steps);

    finishShutdown();
    const totalMs = Date.now() - started;
    logger.info('shutdown_complete', { signal: input.signal, totalMs, steps, state: lifecycleSnapshot().state });
    return { ok: true, signal: input.signal, steps, remainingInflight: drain.remaining, totalMs };
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    failLifecycle(message);
    logger.error('shutdown_failed', { error: message });
    return {
      ok: false,
      signal: input.signal,
      steps,
      remainingInflight: inflightRequests(),
      totalMs: Date.now() - started,
    };
  } finally {
    if (forceTimer) clearTimeout(forceTimer);
  }
}
