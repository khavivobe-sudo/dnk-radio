/**
 * Process lifecycle state machine (v3.9.0).
 *
 * ## Why a state machine instead of a `shuttingDown` boolean
 *
 * The old shutdown code used one boolean, so every step had to guess whether a
 * previous step had already run. That produced two real failure modes:
 *
 *  * **Double close.** SIGTERM and SIGINT arriving together (common: `Ctrl-C` on
 *    a shell that also gets a container signal) both entered the shutdown path
 *    and called `db.close()` twice.
 *  * **No honest readiness during drain.** A process that has stopped accepting
 *    traffic but not yet closed its socket is *not* ready, and readiness probes
 *    kept returning 200 for the whole drain window, so a load balancer kept
 *    sending requests to a process that was about to disappear.
 *
 * This module makes the legal transitions explicit and exposes the state to the
 * health endpoint:
 *
 * ```
 * starting ──ready()──▶ ready ──beginShutdown()──▶ draining ──finishShutdown()──▶ stopped
 *    │                    │                          │
 *    └──failStart()──▶ failed  ◀─────failShutdown()──┘
 * ```
 *
 * `draining` is what `/health/ready` reports as 503 — that is exactly the signal
 * a load balancer needs to stop routing to this instance *before* the socket
 * closes.
 */

export type LifecycleState = 'starting' | 'ready' | 'draining' | 'stopped' | 'failed';

export interface LifecycleSnapshot {
  state: LifecycleState;
  /** ISO timestamp of the last transition. */
  since: string;
  /** Epoch-ms of the last transition. */
  sinceMs: number;
  /** True once boot completed (migrations + seed + listen). */
  started: boolean;
  /** True while the shutdown sequence is in progress. */
  draining: boolean;
  /** Set when the process is shutting down, for the shutdown logs. */
  signal: string | null;
  /** Reason recorded on `failed`. */
  failure: string | null;
  /** Which shutdown steps have completed, in order (diagnostics). */
  shutdownSteps: string[];
}

const transitions: Array<{ from: LifecycleState[]; to: LifecycleState }> = [
  { from: ['starting'], to: 'ready' },
  { from: ['starting', 'ready'], to: 'draining' },
  { from: ['draining'], to: 'stopped' },
  { from: ['draining'], to: 'failed' },
  { from: ['starting'], to: 'failed' },
];

let state: LifecycleState = 'starting';
let sinceMs = Date.now();
let signalReason: string | null = null;
let failureReason: string | null = null;
let shutdownSteps: string[] = [];

function transition(to: LifecycleState): boolean {
  if (state === to) return false;
  const allowed = transitions.some((rule) => rule.to === to && rule.from.includes(state));
  if (!allowed) return false;
  state = to;
  sinceMs = Date.now();
  return true;
}

/** The current state (does not mutate anything). */
export function lifecycleState(): LifecycleState {
  return state;
}

/** Full snapshot for diagnostics / health. */
export function lifecycleSnapshot(): LifecycleSnapshot {
  return {
    state,
    since: new Date(sinceMs).toISOString(),
    sinceMs,
    started: state === 'ready' || state === 'draining' || state === 'stopped',
    draining: state === 'draining',
    signal: signalReason,
    failure: failureReason,
    shutdownSteps: [...shutdownSteps],
  };
}

/** Mark boot as complete. Returns false when the transition was illegal. */
export function markReady(): boolean {
  return transition('ready');
}

/** Begin draining. `signal` is recorded for the shutdown log. */
export function beginShutdown(signal: string): boolean {
  const changed = transition('draining');
  if (changed || signalReason === null) signalReason = signal;
  return changed;
}

/** Record one completed shutdown step (idempotent, keeps order). */
export function recordShutdownStep(step: string): void {
  if (shutdownSteps.includes(step)) return;
  shutdownSteps.push(step);
}

/** Mark the process as cleanly stopped. */
export function finishShutdown(): boolean {
  return transition('stopped');
}

/** Mark the process as failed (boot or shutdown error). */
export function failLifecycle(reason: string): boolean {
  failureReason = reason;
  return transition('failed');
}

/** True when new work must be refused (shutdown in progress or done). */
export function isDraining(): boolean {
  return state === 'draining' || state === 'stopped' || state === 'failed';
}

/** Reset to the initial state (tests only). */
export function resetLifecycle(): void {
  state = 'starting';
  sinceMs = Date.now();
  signalReason = null;
  failureReason = null;
  shutdownSteps = [];
}
