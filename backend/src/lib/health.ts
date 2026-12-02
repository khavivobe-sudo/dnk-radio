/**
 * Layered health checks: liveness, readiness and a deep component report.
 *
 * ## Why three levels instead of one `/health`
 *
 * A single boolean cannot answer the two different questions an orchestrator
 * asks, and getting them mixed up is how a healthy pod gets killed:
 *
 * | probe | question | must NOT do | failure means |
 * |---|---|---|---|
 * | `/health/live`  | is the process alive and responsive? | touch the DB or any I/O | restart me |
 * | `/health/ready` | can I serve traffic *now*? | be expensive | stop routing to me |
 * | `/health/deep`  | what exactly is degraded? | be a probe target | page a human |
 *
 * `/health/live` is deliberately dependency-free: a slow database must never
 * make Kubernetes restart a perfectly good process (that is what `/ready` is
 * for). `/health/ready` checks the things traffic actually needs. `/health/deep`
 * is for dashboards and incident triage, and reports each component separately,
 * so "the DB is fine but the cache is full" is visible instead of a bare 500.
 *
 * ## Timeouts
 *
 * Every check is wrapped in [CHECK_TIMEOUT_MS]. A hung component must not hang
 * the probe: the check resolves as `timeout` and the endpoint still answers
 * (503 for a critical component, 200 when only non-critical parts degrade).
 * That is the difference between "health endpoint says degraded" and "load
 * balancer times out and marks the whole pool dead".
 */
import { statfsSync } from 'node:fs';
import { getHeapStatistics } from 'node:v8';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { cache } from './cache.ts';
import { getIo } from '../realtime/io.ts';

/** Per-check deadline. */
export const CHECK_TIMEOUT_MS = 2_000;

export type CheckStatus = 'ok' | 'degraded' | 'fail' | 'timeout';

export interface ComponentCheck {
  status: CheckStatus;
  /** Measured duration in ms (0 for checks that resolved instantly). */
  durationMs: number;
  /** Human-readable detail; never contains secrets or stack traces. */
  detail?: string;
  /** Present only on timeout/fail: what went wrong, in one line. */
  error?: string;
}

export interface HealthReport {
  status: 'ok' | 'degraded' | 'fail';
  /** ISO timestamp of the observation. */
  at: string;
  uptimeSec: number;
  version: string;
  components: Record<string, ComponentCheck>;
}

export interface LivenessResult {
  status: 'ok';
  uptimeSec: number;
  at: string;
}

/** Run one check, converting a throw or a timeout into a `ComponentCheck`. */
export async function runCheck(
  fn: () => Promise<Omit<ComponentCheck, 'durationMs'>> | Omit<ComponentCheck, 'durationMs'>,
  timeoutMs: number = CHECK_TIMEOUT_MS,
): Promise<ComponentCheck> {
  const started = nowMs();
  let timer: NodeJS.Timeout | null = null;
  try {
    const timeout = new Promise<ComponentCheck>((resolve) => {
      timer = setTimeout(
        () => resolve({ status: 'timeout', durationMs: nowMs() - started, error: `quá ${timeoutMs}ms` }),
        timeoutMs,
      );
      timer.unref?.();
    });
    const work = Promise.resolve()
      .then(fn)
      .then((result) => ({ ...result, durationMs: nowMs() - started }))
      .catch((err: unknown) => ({
        status: 'fail' as CheckStatus,
        durationMs: nowMs() - started,
        error: err instanceof Error ? err.message : String(err),
      }));
    return await Promise.race([work, timeout]);
  } finally {
    if (timer) clearTimeout(timer);
  }
}

/** `/health/live` — no dependency may be touched here. */
export function liveness(): LivenessResult {
  return { status: 'ok', uptimeSec: Math.round(process.uptime()), at: new Date().toISOString() };
}

export interface ReadinessDeps {
  db: Db;
  /** Set once migrations completed (see app.ts). */
  migrationsApplied: boolean;
  /** Set once the seed completed (see app.ts). */
  seedCompleted: boolean;
}

export interface ReadinessResult {
  status: 'ok' | 'fail';
  at: string;
  checks: Record<string, boolean>;
  /** The first failing check, for a compact log line / 503 body. */
  reason: string | null;
}

/**
 * `/health/ready` — DB reachable, migrations applied, seed done.
 *
 * All three must be true. A process that has not finished booting is not ready
 * even though it is alive, which is exactly the state a rolling deploy must not
 * route traffic to.
 */
export async function readiness(deps: ReadinessDeps): Promise<ReadinessResult> {
  const dbCheck = await runCheck(async () => {
    const row = await deps.db.one<{ ok: number }>('SELECT 1 AS ok');
    return row?.ok === 1
      ? { status: 'ok' as CheckStatus }
      : { status: 'fail' as CheckStatus, error: 'database returned no row' };
  });

  const checks: Record<string, boolean> = {
    db: dbCheck.status === 'ok',
    migrations: deps.migrationsApplied,
    seed: deps.seedCompleted,
  };
  const failing = Object.entries(checks).find(([, ok]) => !ok);
  return {
    status: failing ? 'fail' : 'ok',
    at: new Date().toISOString(),
    checks,
    reason: failing ? failing[0] : null,
  };
}

export interface DeepHealthDeps {
  db: Db;
  migrationsApplied: boolean;
  seedCompleted: boolean;
  /** Directory whose free space matters (uploads / SQLite file). */
  dataDir?: string | null;
  version?: string;
}

/** Heap usage ratio that counts as "degraded" (never a hard failure). */
export const MEMORY_WARN_RATIO = 0.9;

/** Free disk space below this is reported as degraded (not fatal). */
export const DISK_MIN_FREE_BYTES = 64 * 1024 * 1024;

/** Components whose failure makes the whole report fail (and returns 503). */
export const CRITICAL_COMPONENTS: readonly string[] = ['db', 'migrations', 'seed'];

/**
 * `/health/deep` — component-by-component report.
 *
 * Critical components (`db`, `migrations`, `seed`) failing make the whole report
 * `fail` (503). A degraded non-critical component (cache near capacity, disk
 * low, WS down because the process is REST-only) keeps the endpoint at 200 with
 * `status: "degraded"`, because the process can still serve traffic.
 */
export async function deepHealth(deps: DeepHealthDeps): Promise<HealthReport> {
  const components: Record<string, ComponentCheck> = {};

  components.db = await runCheck(async () => {
    const started = nowMs();
    const row = await deps.db.one<{ ok: number }>('SELECT 1 AS ok');
    const latency = nowMs() - started;
    if (row?.ok !== 1) return { status: 'fail' as CheckStatus, error: 'no row from SELECT 1' };
    return {
      status: latency > 500 ? ('degraded' as CheckStatus) : ('ok' as CheckStatus),
      detail: `SELECT 1 in ${latency}ms (driver=${deps.db.driver})`,
    };
  });

  components.migrations = {
    status: deps.migrationsApplied ? 'ok' : 'fail',
    durationMs: 0,
    detail: deps.migrationsApplied ? 'applied' : 'not applied yet',
  };
  components.seed = {
    status: deps.seedCompleted ? 'ok' : 'fail',
    durationMs: 0,
    detail: deps.seedCompleted ? 'completed' : 'not completed yet',
  };

  // Cache: in-process, so this cannot hang; "near cap" is degraded, not fail.
  try {
    const stats = cache.stats();
    const ratio = stats.maxEntries > 0 ? stats.entries / stats.maxEntries : 0;
    components.cache = {
      status: ratio >= MEMORY_WARN_RATIO ? 'degraded' : 'ok',
      durationMs: 0,
      detail: `${stats.entries}/${stats.maxEntries} entries, hitRate=${(stats.hitRate * 100).toFixed(1)}%`,
    };
  } catch (err) {
    components.cache = { status: 'fail', durationMs: 0, error: err instanceof Error ? err.message : String(err) };
  }

  // WebSocket: absent is expected for REST-only tests, so it is *degraded*.
  try {
    const io = getIo();
    if (!io) {
      components.ws = { status: 'degraded', durationMs: 0, detail: 'realtime server not initialised (REST-only)' };
    } else {
      const sockets = io.engine?.clientsCount ?? 0;
      components.ws = { status: 'ok', durationMs: 0, detail: `${sockets} connected sockets` };
    }
  } catch (err) {
    components.ws = { status: 'fail', durationMs: 0, error: err instanceof Error ? err.message : String(err) };
  }

  // Memory: a warning band, never a hard failure (the OS decides OOM).
  try {
    const memory = process.memoryUsage();
    const heapLimit = getHeapStatistics().heap_size_limit;
    const ratio = heapLimit > 0 ? memory.heapUsed / heapLimit : 0;
    components.memory = {
      status: ratio >= MEMORY_WARN_RATIO ? 'degraded' : 'ok',
      durationMs: 0,
      detail: `heapUsed=${Math.round(memory.heapUsed / 1024 / 1024)}MB rss=${Math.round(memory.rss / 1024 / 1024)}MB`,
    };
  } catch (err) {
    components.memory = { status: 'fail', durationMs: 0, error: err instanceof Error ? err.message : String(err) };
  }

  // Disk: only when a data directory was supplied.
  const dataDir = deps.dataDir;
  if (dataDir) {
    components.disk = await runCheck(() => {
      try {
        const stats = statfsSync(dataDir);
        const freeBytes = Number(stats.bavail) * Number(stats.bsize);
        return {
          status: freeBytes < DISK_MIN_FREE_BYTES ? ('degraded' as CheckStatus) : ('ok' as CheckStatus),
          detail: `${Math.round(freeBytes / 1024 / 1024)}MB free`,
        };
      } catch (err) {
        return { status: 'fail' as CheckStatus, error: err instanceof Error ? err.message : String(err) };
      }
    });
  }

  components.uptime = {
    status: 'ok',
    durationMs: 0,
    detail: `${Math.round(process.uptime())}s`,
  };

  const failedCritical = CRITICAL_COMPONENTS.some((name) => {
    const status = components[name]?.status;
    return status === 'fail' || status === 'timeout';
  });
  const anyDegraded = Object.entries(components).some(
    ([name, check]) =>
      !CRITICAL_COMPONENTS.includes(name) && (check.status === 'degraded' || check.status === 'timeout'),
  );

  return {
    status: failedCritical ? 'fail' : anyDegraded ? 'degraded' : 'ok',
    at: new Date().toISOString(),
    uptimeSec: Math.round(process.uptime()),
    version: deps.version ?? '1.0.0',
    components,
  };
}

/** HTTP status for a health report: 503 only when a critical component failed. */
export function healthHttpStatus(report: { status: 'ok' | 'degraded' | 'fail' }): number {
  return report.status === 'fail' ? 503 : 200;
}
