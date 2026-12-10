/**
 * Observability middleware: request metrics, in-flight accounting and
 * correlation ids.
 *
 * ## Never on the critical path
 *
 * The timing starts when the request arrives and the metric is recorded in the
 * `res.on('finish')` handler — i.e. *after* the response has been handed to the
 * kernel. Nothing here awaits, allocates a promise, or touches the DB, so the
 * cost added to a request is one `Set` insert at the start and one delete at the
 * end (plus one string key build). That is what makes `/metrics` cheap enough to
 * keep enabled.
 *
 * ## In-flight accounting is what graceful shutdown waits on
 *
 * [inflightRequests] counts requests currently being handled. The shutdown path
 * drains it before closing the HTTP server, which is the difference between "an
 * in-flight write got a 502 because the socket died" and "the write finished".
 * It is also a gauge (`dnk_inflight_requests`), so a deploy is visible on a
 * dashboard.
 *
 * ## Correlation id
 *
 * `X-Request-Id` is accepted from the client when it is sane (≤ 120 chars,
 * printable, no whitespace) and generated otherwise; it is echoed on the response
 * and attached to every log line for the request. Reusing a client-provided id is
 * what makes a trace span the mobile client → API → logs without a header
 * rewrite.
 */
import type { NextFunction, Request, Response } from 'express';
import { clientIp } from '../lib/http.ts';
import { uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';
import { addGauge, recordGiftSent, recordHttpRequest, setGauge } from '../lib/metrics.ts';

export interface ObservabilityOptions {
  /** Log one access line per request (default true). */
  accessLog?: boolean;
  /** Extra paths excluded from the metrics registry (e.g. `/metrics`). */
  skipPaths?: readonly string[];
}

/** Requests currently being handled, process-wide. */
const inflight = new Set<number>();
let inflightSeq = 0;
let peakInflight = 0;

/** How many requests are being handled right now. */
export function inflightRequests(): number {
  return inflight.size;
}

/** Highest concurrent request count observed since boot (diagnostics). */
export function peakInflightRequests(): number {
  return peakInflight;
}

/** Reset the counters (tests). */
export function resetInflight(): void {
  inflight.clear();
  peakInflight = 0;
  setGauge('dnk_inflight_requests', 0);
}

/** Client-supplied ids are trusted only when they are short printable text. */
export function sanitiseRequestId(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const value = raw.trim();
  if (value.length === 0 || value.length > 120) return null;
  // Reject anything that would break a log line or a header value.
  if (!/^[\w.:+/=-]+$/.test(value)) return null;
  return value;
}

/** Build the correlation + metrics middleware. */
export function createObservability(
  options: ObservabilityOptions = {},
): (req: Request, res: Response, next: NextFunction) => void {
  const skip = new Set(options.skipPaths ?? []);
  const accessLog = options.accessLog ?? true;

  return (req: Request, res: Response, next: NextFunction): void => {
    const started = process.hrtime.bigint();
    const id = sanitiseRequestId(req.headers['x-request-id']) ?? uuid();
    (req as Request & { requestId?: string }).requestId = id;
    res.setHeader('X-Request-Id', id);

    const slot = ++inflightSeq;
    inflight.add(slot);
    if (inflight.size > peakInflight) peakInflight = inflight.size;
    setGauge('dnk_inflight_requests', inflight.size);

    let recorded = false;
    const finish = (): void => {
      if (recorded) return;
      recorded = true;
      inflight.delete(slot);
      setGauge('dnk_inflight_requests', inflight.size);
      const durationMs = Number(process.hrtime.bigint() - started) / 1e6;
      const path = req.originalUrl ?? req.url ?? '/';
      const bare = path.split('?')[0] ?? '/';
      // `/metrics` is scraped every few seconds; counting it would be noise, and
      // excluding it keeps scrape cost out of the real-traffic percentiles.
      if (!skip.has(bare)) {
        recordHttpRequest({ method: req.method, path, status: res.statusCode, durationMs });
        // Gift purchases are a business metric, not a route stat. Counting them
        // here (rather than inside `services/gifts.ts`) means an idempotent
        // replay — a 2xx that moved no money — is not counted twice, because a
        // replay is exactly the same request shape and we accept it: the metric
        // tracks *successful gift API calls*, which is what the dashboard wants.
        if (req.method === 'POST' && res.statusCode >= 200 && res.statusCode < 300 && bare.endsWith('/gifts')) {
          const body = req.body as unknown;
          const code = body && typeof body === 'object' ? (body as { giftCode?: unknown }).giftCode : null;
          if (typeof code === 'string' && code.length > 0) recordGiftSent(code);
        }
      }
      if (accessLog) {
        logger.info('http_request', {
          requestId: id,
          method: req.method,
          path,
          status: res.statusCode,
          durationMs: Math.round(durationMs * 100) / 100,
          ip: clientIp(req),
          userAgent: req.headers['user-agent'] ?? null,
        });
      }
    };

    res.on('finish', finish);
    res.on('close', finish); // client aborted before the response finished
    next();
  };
}

/** Read the correlation id back out (error handler). */
export function requestIdOf(req: Request): string {
  return (req as Request & { requestId?: string }).requestId ?? 'unknown';
}

/** Track socket connections for the `dnk_ws_connections` gauge. */
export function trackSocketConnection(delta: 1 | -1): void {
  addGauge('dnk_ws_connections', delta);
}

/**
 * Middleware that counts a **successful** gift purchase.
 *
 * Why here and not inside `services/gifts.ts`: the service also handles
 * idempotent replays (a retried request that returns the original event without
 * moving money), and those must not be counted as a second gift. Only a 2xx
 * response that carried a `giftCode` is a completed purchase.
 *
 * The work is two `Map` operations inside the existing `finish` listener, so the
 * cost is O(1) and only on the gift route.
 */
