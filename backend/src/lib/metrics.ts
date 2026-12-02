/**
 * Prometheus-style metrics (zero dependency).
 *
 * ## Why hand-rolled
 *
 * `prom-client` is a fine library, but this backend ships with four runtime
 * dependencies and a policy of not adding more. The subset needed here is small
 * and completely specified by the Prometheus text exposition format:
 *
 * ```
 * # HELP http_requests_total Total HTTP requests
 * # TYPE http_requests_total counter
 * http_requests_total{method="GET",path="/api/v1/rooms",status="200"} 41
 * ```
 *
 * ## Cost model (this is the part that matters)
 *
 * Every recording call is **O(1)**: build one string key, bump one number in a
 * `Map` (or one bucket count in a small fixed array). No sorting, no scanning,
 * no allocation per *existing* series beyond the key string. Aggregation happens
 * only in [renderMetrics], which runs on the scrape path (`/metrics`), not on the
 * request path.
 *
 * ## Cardinality control
 *
 * An unbounded label set is the classic way to OOM a metrics registry: one bad
 * URL with a user id in it creates a new series per request forever. Three
 * guards, all cheap:
 *
 *  1. [normalisePath] maps concrete request paths onto a stable pattern
 *     (`/api/v1/rooms/<uuid>/gifts` → `/api/v1/rooms/:id/gifts`), so a series is
 *     per *route*, not per request.
 *  2. Each metric family has a hard `maxSeries` cap; once reached, further novel
 *     labels are folded into a single `__overflow__` series (still counted, never
 *     silently dropped) and a warning is logged once.
 *  3. The registry is process-wide and in-memory only (no timers, no I/O).
 */

const NS = 'dnk';

/** Buckets in milliseconds for `http_request_duration_ms`. */
export const HTTP_DURATION_BUCKETS_MS: readonly number[] = [5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000];

/** Default per-family series cap before folding into `__overflow__`. */
export const DEFAULT_MAX_SERIES = 2_000;

/** Label value used once a family hits its cap. */
export const OVERFLOW_LABEL = '__overflow__';

interface CounterFamily {
  help: string;
  /** label names in output order */
  labels: string[];
  series: Map<string, number>;
  maxSeries: number;
  overflowed: boolean;
}

interface HistogramFamily {
  help: string;
  labels: string[];
  buckets: readonly number[];
  /** one entry per series: parallel count arrays + sum + count */
  series: Map<string, { counts: number[]; sum: number; count: number }>;
  maxSeries: number;
  overflowed: boolean;
}

interface GaugeFamily {
  help: string;
  labels: string[];
  series: Map<string, number>;
}

const counters = new Map<string, CounterFamily>();
const histograms = new Map<string, HistogramFamily>();
const gauges = new Map<string, GaugeFamily>();

/** One-shot warnings so a cardinality problem shows up exactly once in the logs. */
const warned = new Set<string>();

function warnOnce(key: string, message: string, fields: Record<string, unknown>): void {
  if (warned.has(key)) return;
  warned.add(key);
  // Lazy import avoids a cycle: logger → config → (nothing) but metrics is
  // imported by middleware that logger also sees during boot.
  try {
    // eslint-disable-next-line @typescript-eslint/no-var-requires -- dynamic ESM import
    void import('./logger.ts').then(({ logger }) => logger.warn(message, fields)).catch(() => undefined);
  } catch {
    // Metrics must never throw because logging failed.
  }
}

/** Stable, escape-safe label serialisation: `a="1",b="2"` (labels sorted by name). */
function labelKey(labels: Record<string, string | number | undefined>): string {
  const keys = Object.keys(labels).sort();
  let out = '';
  for (const key of keys) {
    const raw = labels[key];
    if (raw === undefined) continue;
    if (out.length > 0) out += ',';
    out += `${key}="${escapeLabelValue(String(raw))}"`;
  }
  return out;
}

/** Prometheus label-value escaping: backslash, quote and newline. */
export function escapeLabelValue(value: string): string {
  return value.replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, '\\n');
}

/**
 * Normalise a concrete request path to a low-cardinality route pattern.
 *
 * This is what keeps `http_requests_total` bounded: without it every room id and
 * every post id would become its own series. The rules are deliberately
 * conservative — a segment is replaced only when it *looks* like an identifier,
 * so real route words (`catalog`, `trending-topics`) survive.
 */
export function normalisePath(path: string): string {
  const clean = path.split('?')[0]?.split('#')[0] ?? '';
  if (clean.length === 0) return '/';
  const segments = clean.split('/');
  const out: string[] = [];
  for (const segment of segments) {
    if (segment.length === 0) {
      out.push('');
      continue;
    }
    out.push(replaceSegment(segment));
  }
  const joined = out.join('/');
  // Collapse absurdly long paths so a crafted URL cannot bloat the key space.
  return joined.length > 160 ? `${joined.slice(0, 160)}…` : joined;
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const HEX_RE = /^[0-9a-f]{16,}$/i;
const NUMERIC_RE = /^\d+$/;

function replaceSegment(segment: string): string {
  if (segment.length > 80) return ':long';
  if (UUID_RE.test(segment)) return ':id';
  if (HEX_RE.test(segment)) return ':hash';
  if (NUMERIC_RE.test(segment)) return ':n';
  if (segment.startsWith('@')) return ':username';
  // Base64url-ish opaque tokens (e.g. cursors used as path components).
  if (segment.length >= 24 && /^[A-Za-z0-9_-]+$/.test(segment) && /[_-]/.test(segment)) return ':token';
  return segment;
}

// ---------------------------------------------------------------------------
// Registration
// ---------------------------------------------------------------------------

function counterFamily(name: string, help: string, labels: string[], maxSeries = DEFAULT_MAX_SERIES): CounterFamily {
  const existing = counters.get(name);
  if (existing) return existing;
  const family: CounterFamily = {
    help,
    labels,
    series: new Map(),
    maxSeries,
    overflowed: false,
  };
  counters.set(name, family);
  return family;
}

function histogramFamily(
  name: string,
  help: string,
  labels: string[],
  buckets: readonly number[],
  maxSeries = DEFAULT_MAX_SERIES,
): HistogramFamily {
  const existing = histograms.get(name);
  if (existing) return existing;
  const family: HistogramFamily = {
    help,
    labels,
    buckets: [...buckets].sort((a, b) => a - b),
    series: new Map(),
    maxSeries,
    overflowed: false,
  };
  histograms.set(name, family);
  return family;
}

// ---------------------------------------------------------------------------
// Recording API (all O(1))
// ---------------------------------------------------------------------------

/** Increment a counter series (creates it on first use). */
export function incCounter(
  name: string,
  labels: Record<string, string | number | undefined> = {},
  amount = 1,
): void {
  const family = counters.get(name);
  if (!family) return; // unknown metric: ignore rather than grow memory
  let key = labelKey(labels);
  const current = family.series.get(key);
  if (current === undefined) {
    if (family.series.size >= family.maxSeries) {
      key = labelKey(overflowLabels(family.labels));
      const overflowValue = family.series.get(key);
      if (!family.overflowed) {
        family.overflowed = true;
        warnOnce(`counter:${name}`, 'metrics_series_overflow', { metric: name, maxSeries: family.maxSeries });
      }
      // First hit on the overflow series starts from `amount`, not from NaN.
      family.series.set(key, (overflowValue ?? 0) + amount);
      return;
    }
    family.series.set(key, amount);
    return;
  }
  family.series.set(key, current + amount);
}

/** Set a gauge series to an absolute value. */
export function setGauge(
  name: string,
  value: number,
  labels: Record<string, string | number | undefined> = {},
): void {
  const family = gauges.get(name);
  if (!family) return;
  family.series.set(labelKey(labels), value);
}

/** Add to a gauge (e.g. +/-1 for a connection count). */
export function addGauge(
  name: string,
  delta: number,
  labels: Record<string, string | number | undefined> = {},
): void {
  const family = gauges.get(name);
  if (!family) return;
  const key = labelKey(labels);
  family.series.set(key, (family.series.get(key) ?? 0) + delta);
}

/** Observe one histogram sample (one bucket walk over a ≤ 11-element array). */
export function observeHistogram(
  name: string,
  value: number,
  labels: Record<string, string | number | undefined> = {},
): void {
  const family = histograms.get(name);
  if (!family) return;
  const safe = Number.isFinite(value) ? Math.max(0, value) : 0;
  let key = labelKey(labels);
  let entry = family.series.get(key);
  if (entry === undefined) {
    if (family.series.size >= family.maxSeries) {
      key = labelKey(overflowLabels(family.labels));
      entry = family.series.get(key);
      if (!entry) {
        entry = { counts: new Array(family.buckets.length).fill(0), sum: 0, count: 0 };
        family.series.set(key, entry);
      }
      if (!family.overflowed) {
        family.overflowed = true;
        warnOnce(`histogram:${name}`, 'metrics_series_overflow', { metric: name, maxSeries: family.maxSeries });
      }
    } else {
      entry = { counts: new Array(family.buckets.length).fill(0), sum: 0, count: 0 };
      family.series.set(key, entry);
    }
  }
  entry.sum += safe;
  entry.count += 1;
  // Cumulative buckets: every bucket at or above the sample gets +1.
  for (let i = 0; i < family.buckets.length; i += 1) {
    if (safe <= family.buckets[i]!) entry.counts[i]! += 1;
  }
}

function overflowLabels(labelNames: string[]): Record<string, string> {
  const out: Record<string, string> = {};
  for (const label of labelNames) out[label] = OVERFLOW_LABEL;
  return out;
}

// ---------------------------------------------------------------------------
// Pre-declared metric families (the public surface)
// ---------------------------------------------------------------------------

/** Declare every metric this process can emit. Safe to call more than once. */
export function registerDefaultMetrics(): void {
  counterFamily(`${NS}_http_requests_total`, 'Total HTTP requests handled.', ['method', 'path', 'status']);
  counterFamily(`${NS}_socket_events_total`, 'Total inbound Socket.IO events handled.', ['event']);
  counterFamily(`${NS}_gift_sent_total`, 'Total gifts sent, by gift code.', ['code']);
  counterFamily(`${NS}_job_failures_total`, 'Total background-job failures, by job name.', ['job']);
  counterFamily(`${NS}_job_runs_total`, 'Total background-job runs, by job name and outcome.', ['job', 'outcome']);
  // ---- gift pipeline (v4.1.0) ----
  // `outcome` is the pipeline exit: committed, replay_*, publish_retry.
  counterFamily(`${NS}_gift_pipeline_total`, 'Gift pipeline outcomes.', ['outcome']);
  counterFamily(`${NS}_gift_rate_limited_total`, 'Gift requests refused by a rate limit.', ['scope']);
  counterFamily(`${NS}_gift_combo_fallback_total`, 'Combo counts that fell back to 1 (counter unavailable).');
  counterFamily(`${NS}_gift_recent_write_fail_total`, 'room:recent writes that failed after every retry.');
  counterFamily(`${NS}_gift_outbox_republished_total`, 'Outbox rows republished by reconciliation.');
  counterFamily(`${NS}_gift_outbox_stale_total`, 'Outbox rows still PENDING after the reconciliation window.');

  histogramFamily(
    `${NS}_http_request_duration_ms`,
    'HTTP request duration in milliseconds.',
    ['method', 'path'],
    HTTP_DURATION_BUCKETS_MS,
  );
  histogramFamily(`${NS}_job_duration_ms`, 'Background-job duration in milliseconds.', ['job'], [
    5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10_000, 30_000,
  ]);
  histogramFamily(`${NS}_job_batch_size`, 'Items a background job processed in one run.', ['job'], [
    1, 5, 10, 25, 50, 100, 200, 500, 1000,
  ]);

  gaugeFamily(`${NS}_process_memory_bytes`, 'Process memory usage in bytes.', ['type']);
  gaugeFamily(`${NS}_process_uptime_seconds`, 'Process uptime in seconds.', []);
  gaugeFamily(`${NS}_db_pool_active`, 'Active database pool connections (0 for in-process SQLite).', []);
  gaugeFamily(`${NS}_db_up`, '1 when the database answered the last health probe.', []);
  gaugeFamily(`${NS}_ws_connections`, 'Currently open WebSocket connections.', []);
  gaugeFamily(`${NS}_cache_entries`, 'Entries currently held by the in-process cache.', []);
  gaugeFamily(`${NS}_inflight_requests`, 'HTTP requests currently being handled.', []);
  gaugeFamily(`${NS}_jobs_running`, 'Background jobs running right now.', []);
  gaugeFamily(`${NS}_jobs_registered`, 'Background jobs registered in the scheduler.', []);
  // ---- gift pipeline (v4.1.0) ----
  gaugeFamily(`${NS}_gift_recent_size`, 'Entries in a room recent-gift list.', ['room']);
  gaugeFamily(`${NS}_gift_outbox_pending`, 'Outbox rows still PENDING after a reconciliation pass.', []);
}

function gaugeFamily(name: string, help: string, labels: string[]): GaugeFamily {
  const existing = gauges.get(name);
  if (existing) return existing;
  const family: GaugeFamily = { help, labels, series: new Map() };
  gauges.set(name, family);
  return family;
}

// ---------------------------------------------------------------------------
// Recording helpers used by the middleware / socket layer
// ---------------------------------------------------------------------------

/**
 * Record one finished HTTP request. Called from the `res.on('finish')` handler,
 * i.e. **after** the response is sent, so it never adds latency to the client.
 */
export function recordHttpRequest(input: {
  method: string;
  path: string;
  status: number;
  durationMs: number;
}): void {
  const path = normalisePath(input.path);
  const method = input.method.toUpperCase();
  incCounter(`${NS}_http_requests_total`, { method, path, status: String(input.status) });
  observeHistogram(`${NS}_http_request_duration_ms`, input.durationMs, { method, path });
}

/** Increment the inbound socket event counter. */
export function recordSocketEvent(event: string): void {
  incCounter(`${NS}_socket_events_total`, { event: event.slice(0, 60) });
}

/** Increment the gift counter (called from the gift route layer, not the service). */
export function recordGiftSent(code: string): void {
  incCounter(`${NS}_gift_sent_total`, { code: code.slice(0, 40) });
}

/** Refresh the process gauges; cheap enough to do on scrape. */
export function refreshRuntimeGauges(): void {
  const memory = process.memoryUsage();
  setGauge(`${NS}_process_memory_bytes`, memory.rss, { type: 'rss' });
  setGauge(`${NS}_process_memory_bytes`, memory.heapTotal, { type: 'heap_total' });
  setGauge(`${NS}_process_memory_bytes`, memory.heapUsed, { type: 'heap_used' });
  setGauge(`${NS}_process_memory_bytes`, memory.external, { type: 'external' });
  setGauge(`${NS}_process_memory_bytes`, memory.arrayBuffers, { type: 'array_buffers' });
  setGauge(`${NS}_process_uptime_seconds`, process.uptime());
}

// ---------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------

function renderLabels(rawKey: string): string {
  return rawKey.length === 0 ? '' : `{${rawKey}}`;
}

/** Render the whole registry in Prometheus text exposition format (v0.0.4). */
export function renderMetrics(): string {
  refreshRuntimeGauges();
  const lines: string[] = [];

  const sortedFamilies = [...counters.entries()].sort(([a], [b]) => a.localeCompare(b));
  for (const [name, family] of sortedFamilies) {
    lines.push(`# HELP ${name} ${family.help}`);
    lines.push(`# TYPE ${name} counter`);
    for (const [key, value] of [...family.series.entries()].sort(([a], [b]) => a.localeCompare(b))) {
      lines.push(`${name}${renderLabels(key)} ${value}`);
    }
  }

  const sortedHistograms = [...histograms.entries()].sort(([a], [b]) => a.localeCompare(b));
  for (const [name, family] of sortedHistograms) {
    lines.push(`# HELP ${name} ${family.help}`);
    lines.push(`# TYPE ${name} histogram`);
    const keys = [...family.series.keys()].sort((a, b) => a.localeCompare(b));
    for (const key of keys) {
      const entry = family.series.get(key)!;
      for (let i = 0; i < family.buckets.length; i += 1) {
        const bucketLabels = key.length === 0 ? `le="${family.buckets[i]}"` : `${key},le="${family.buckets[i]}"`;
        lines.push(`${name}_bucket{${bucketLabels}} ${entry.counts[i]}`);
      }
      const infLabels = key.length === 0 ? 'le="+Inf"' : `${key},le="+Inf"`;
      lines.push(`${name}_bucket{${infLabels}} ${entry.count}`);
      lines.push(`${name}_sum${renderLabels(key)} ${entry.sum}`);
      lines.push(`${name}_count${renderLabels(key)} ${entry.count}`);
    }
  }

  const sortedGauges = [...gauges.entries()].sort(([a], [b]) => a.localeCompare(b));
  for (const [name, family] of sortedGauges) {
    lines.push(`# HELP ${name} ${family.help}`);
    lines.push(`# TYPE ${name} gauge`);
    for (const [key, value] of [...family.series.entries()].sort(([a], [b]) => a.localeCompare(b))) {
      lines.push(`${name}${renderLabels(key)} ${value}`);
    }
  }

  return `${lines.join('\n')}\n`;
}

// ---------------------------------------------------------------------------
// Test / ops helpers
// ---------------------------------------------------------------------------

/** Wipe every series (tests). Keeps the registered families. */
export function resetMetrics(): void {
  for (const family of counters.values()) {
    family.series.clear();
    family.overflowed = false;
  }
  for (const family of histograms.values()) {
    family.series.clear();
    family.overflowed = false;
  }
  for (const family of gauges.values()) family.series.clear();
  warned.clear();
}

/** Read one counter series (tests). */
export function readCounter(
  name: string,
  labels: Record<string, string | number | undefined> = {},
): number {
  return counters.get(name)?.series.get(labelKey(labels)) ?? 0;
}

/** Read one histogram series (tests): bucket counts, sum, count. */
export function readHistogram(
  name: string,
  labels: Record<string, string | number | undefined> = {},
): { buckets: readonly number[]; counts: number[]; sum: number; count: number } | null {
  const family = histograms.get(name);
  if (!family) return null;
  const entry = family.series.get(labelKey(labels));
  if (!entry) return null;
  return { buckets: family.buckets, counts: [...entry.counts], sum: entry.sum, count: entry.count };
}

/** Read one gauge series (tests). */
export function readGauge(
  name: string,
  labels: Record<string, string | number | undefined> = {},
): number | undefined {
  return gauges.get(name)?.series.get(labelKey(labels));
}

/** Number of series currently stored for a family (cardinality guard tests). */
export function seriesCount(name: string): number {
  return counters.get(name)?.series.size ?? histograms.get(name)?.series.size ?? gauges.get(name)?.series.size ?? 0;
}

/**
 * Whether `/metrics` should be served.
 *
 * **Off by default, including in development.** Metrics expose internal route
 * structure, traffic volume and memory shape; a public deployment that forgets
 * to set the variable must not leak them. `METRICS_ENABLED=1` opts in.
 */
export function metricsEnabled(env: NodeJS.ProcessEnv = process.env): boolean {
  const raw = (env.METRICS_ENABLED ?? '').trim().toLowerCase();
  return raw === '1' || raw === 'true' || raw === 'yes';
}

registerDefaultMetrics();
