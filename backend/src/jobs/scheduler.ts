/**
 * Background job scheduler (v3.9.0).
 *
 * ## Why a scheduler and not one `setInterval` per job
 *
 * The existing jobs (room reaper, ledger audit, schedule ticker) each created
 * their own timer with their own try/catch and their own "already running?"
 * flag. Several separate implementations of the same three rules is how a job
 * ends up overlapping itself after a slow run, or silently dying because one
 * unhandled rejection took the timer down.
 *
 * This registry centralises exactly those rules, once:
 *
 *  1. **No self-overlap.** A job still running when its next tick fires is
 *     *skipped* (not queued, not run twice). Skips are counted, so the metric
 *     shows them instead of a run vanishing.
 *  2. **Per-run timeout.** A hung job is abandoned after `timeoutMs`; the run
 *     counts as a failure and the next tick tries again. The abandoned promise is
 *     detached, so a pathological job cannot keep the process busy forever.
 *  3. **Jitter.** Jobs registered at the same interval would otherwise all fire
 *     on the same millisecond every period, producing a periodic CPU/DB spike. A
 *     stable per-job jitter offset spreads them out deterministically (a random
 *     delay would make "runs every 60 s" untestable).
 *
 * Everything is in one process and the jobs are written to be idempotent, so no
 * distributed lock is needed.
 *
 * ## Kill switch
 *
 * `JOBS_ENABLED=0` disables every job (migration run, debug session, …) and
 * `NODE_ENV=test` keeps everything off by default: a background timer in a unit
 * test makes rooms disappear mid-assertion.
 */
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';
import { incCounter, observeHistogram, setGauge } from '../lib/metrics.ts';

export interface JobDefinition {
  /** Stable name used in logs + metrics. */
  name: string;
  /** Minimum delay between the *starts* of two runs, in ms. */
  intervalMs: number;
  /** How long one run may take before it is abandoned. */
  timeoutMs?: number;
  /** Optional explicit offset added to the schedule, in ms (overrides jitter). */
  jitterMs?: number;
  /** The work. A throw (or rejection) counts as a failed run. */
  run: () => Promise<void> | void;
}

export interface JobState {
  name: string;
  intervalMs: number;
  running: boolean;
  /** Runs that actually started. */
  runs: number;
  /** Runs that resolved without throwing or timing out. */
  successes: number;
  /** Runs that threw or exceeded the timeout. */
  failures: number;
  /** Ticks skipped because the previous run was still in flight. */
  skipped: number;
  lastStartedAt: number | null;
  lastFinishedAt: number | null;
  lastDurationMs: number | null;
  lastError: string | null;
  nextRunAt: number | null;
}

interface JobEntry extends JobState {
  definition: JobDefinition;
  timer: NodeJS.Timeout | null;
  /** Incremented on every start so a stale timeout cannot affect a newer run. */
  runToken: number;
}

const jobs = new Map<string, JobEntry>();
let schedulerStarted = false;

/** Default per-run timeout when a job does not declare one (5 minutes). */
export const DEFAULT_JOB_TIMEOUT_MS = 5 * 60 * 1000;

/** Whether the background scheduler is allowed to run at all. */
export function jobsEnabled(env: NodeJS.ProcessEnv = process.env): boolean {
  const raw = (env.JOBS_ENABLED ?? '').trim().toLowerCase();
  if (raw === '0' || raw === 'false' || raw === 'no' || raw === 'off') return false;
  if (raw === '1' || raw === 'true' || raw === 'yes' || raw === 'on') return true;
  // Default: on everywhere except the test runner, which needs determinism.
  return env.NODE_ENV !== 'test';
}

/**
 * A stable non-negative jitter derived from the job name (at most 10 % of the
 * interval, capped at 5 s) so different jobs never share a tick boundary.
 */
export function jitterFor(name: string, intervalMs: number): number {
  let hash = 17;
  for (let i = 0; i < name.length; i += 1) {
    hash = (hash * 31 + name.charCodeAt(i)) & 0x7fffffff;
  }
  return Math.floor(((hash % 1000) / 1000) * Math.min(5_000, intervalMs * 0.1));
}

function snapshot(entry: JobEntry): JobState {
  return {
    name: entry.name,
    intervalMs: entry.intervalMs,
    running: entry.running,
    runs: entry.runs,
    successes: entry.successes,
    failures: entry.failures,
    skipped: entry.skipped,
    lastStartedAt: entry.lastStartedAt,
    lastFinishedAt: entry.lastFinishedAt,
    lastDurationMs: entry.lastDurationMs,
    lastError: entry.lastError,
    nextRunAt: entry.nextRunAt,
  };
}

function refreshJobGauges(): void {
  let running = 0;
  for (const entry of jobs.values()) if (entry.running) running += 1;
  setGauge('dnk_jobs_running', running);
  setGauge('dnk_jobs_registered', jobs.size);
}

/** Register (or replace) one job. Does not start anything until [startScheduler]. */
export function registerJob(definition: JobDefinition): JobState {
  const name = (definition.name ?? '').trim();
  if (name.length === 0) throw new Error('registerJob: name is required');
  if (!Number.isFinite(definition.intervalMs) || definition.intervalMs < 10) {
    throw new Error(`registerJob(${name}): intervalMs must be >= 10`);
  }
  const previous = jobs.get(name);
  if (previous?.timer) {
    clearTimeout(previous.timer);
    previous.timer = null;
  }
  const entry: JobEntry = {
    name,
    intervalMs: definition.intervalMs,
    running: false,
    runs: 0,
    successes: 0,
    failures: 0,
    skipped: 0,
    lastStartedAt: null,
    lastFinishedAt: null,
    lastDurationMs: null,
    lastError: null,
    nextRunAt: null,
    definition: { ...definition, name },
    timer: null,
    runToken: 0,
  };
  jobs.set(name, entry);
  if (schedulerStarted) scheduleNext(entry);
  refreshJobGauges();
  return snapshot(entry);
}

function clearEntryTimer(entry: JobEntry): void {
  if (entry.timer) clearTimeout(entry.timer);
  entry.timer = null;
}

function scheduleNext(entry: JobEntry): void {
  clearEntryTimer(entry);
  const jitter = entry.definition.jitterMs ?? jitterFor(entry.name, entry.intervalMs);
  const delay = Math.max(10, entry.intervalMs + jitter);
  entry.nextRunAt = nowMs() + delay;
  const timer = setTimeout(() => {
    entry.timer = null;
    void runJob(entry).finally(() => {
      // Re-schedule only while the scheduler is up and the job still registered.
      if (schedulerStarted && jobs.get(entry.name) === entry) scheduleNext(entry);
    });
  }, delay);
  timer.unref?.();
  entry.timer = timer;
}

/**
 * Run one job now.
 *
 * Exported so tests (and boot-time sweeps) can drive a job directly instead of
 * waiting for its timer. Records the same metrics a scheduled run would.
 */
export async function runJob(entry: JobEntry): Promise<JobState> {
  if (entry.running) {
    entry.skipped += 1;
    incCounter('dnk_job_runs_total', { job: entry.name, outcome: 'skipped' });
    logger.warn('job_skipped_overlap', { job: entry.name, intervalMs: entry.intervalMs });
    refreshJobGauges();
    return snapshot(entry);
  }
  const token = ++entry.runToken;
  entry.running = true;
  entry.runs += 1;
  entry.lastStartedAt = nowMs();
  const started = entry.lastStartedAt;
  const timeoutMs = entry.definition.timeoutMs ?? DEFAULT_JOB_TIMEOUT_MS;

  let timer: NodeJS.Timeout | null = null;
  try {
    const work = Promise.resolve().then(() => entry.definition.run());
    const timeout = new Promise<never>((_resolve, reject) => {
      timer = setTimeout(() => reject(new Error(`job timed out after ${timeoutMs}ms`)), timeoutMs);
      timer.unref?.();
    });
    await Promise.race([work, timeout]);
    if (token !== entry.runToken) return snapshot(entry); // superseded
    entry.successes += 1;
    entry.lastError = null;
    incCounter('dnk_job_runs_total', { job: entry.name, outcome: 'success' });
  } catch (err) {
    if (token === entry.runToken) {
      entry.failures += 1;
      entry.lastError = err instanceof Error ? err.message : String(err);
      incCounter('dnk_job_runs_total', { job: entry.name, outcome: 'failure' });
      incCounter('dnk_job_failures_total', { job: entry.name });
      logger.warn('job_failed', { job: entry.name, error: entry.lastError });
    }
  } finally {
    if (timer) clearTimeout(timer);
    entry.running = false;
    entry.lastFinishedAt = nowMs();
    entry.lastDurationMs = entry.lastFinishedAt - started;
    observeHistogram('dnk_job_duration_ms', Math.max(0, entry.lastDurationMs), { job: entry.name });
    refreshJobGauges();
  }
  return snapshot(entry);
}

/** Run one registered job by name (tests / manual trigger). */
export async function runJobByName(name: string): Promise<JobState | null> {
  const entry = jobs.get(name);
  if (!entry) return null;
  return runJob(entry);
}

/** Start every registered job's interval loop. Idempotent. */
export function startScheduler(): void {
  if (!jobsEnabled()) {
    logger.info('scheduler_disabled', { reason: 'JOBS_ENABLED=0 or NODE_ENV=test' });
    refreshJobGauges();
    return;
  }
  if (schedulerStarted) return;
  schedulerStarted = true;
  for (const entry of jobs.values()) {
    if (!entry.timer) scheduleNext(entry);
  }
  refreshJobGauges();
  logger.info('scheduler_started', { jobs: [...jobs.keys()] });
}

/** Stop every timer (shutdown / tests). Registered jobs stay in the registry. */
export function stopScheduler(): void {
  schedulerStarted = false;
  for (const entry of jobs.values()) {
    clearEntryTimer(entry);
    entry.nextRunAt = null;
  }
  refreshJobGauges();
}

/** Stop timers and forget every registered job (tests). */
export function resetScheduler(): void {
  stopScheduler();
  jobs.clear();
  refreshJobGauges();
}

/** All job snapshots (health endpoint / diagnostics). */
export function jobStates(): JobState[] {
  return [...jobs.values()].map(snapshot);
}

/** One job snapshot by name. */
export function jobState(name: string): JobState | null {
  const entry = jobs.get(name);
  return entry ? snapshot(entry) : null;
}

/** True while any job is running (graceful shutdown waits for this). */
export function anyJobRunning(): boolean {
  for (const entry of jobs.values()) if (entry.running) return true;
  return false;
}

/**
 * Wait for in-flight jobs up to `timeoutMs`. Returns whether they all finished.
 * Used by the shutdown path: a job that is mid-write should get the chance to
 * finish before the DB closes under it.
 */
export async function drainJobs(timeoutMs = 5_000): Promise<boolean> {
  const deadline = nowMs() + timeoutMs;
  while (anyJobRunning()) {
    if (nowMs() >= deadline) return false;
    await new Promise<void>((resolve) => {
      const timer = setTimeout(resolve, 25);
      timer.unref?.();
    });
  }
  return true;
}
