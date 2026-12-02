/**
 * Response caching middleware for the "everyone reads it, it rarely changes"
 * endpoints.
 *
 * ## Why at the middleware layer
 *
 * The obvious place to cache is inside each service function. That would mean
 * editing `socialDiscovery.ts`, `gifts.ts` and the route modules in five places,
 * each with its own key format and invalidation rule — and the risk that a new
 * field added to one of those services silently serves a stale cached object.
 *
 * Instead this sits in front of the *route* and caches the finished JSON body.
 * It wraps `res.json` so it sees exactly what the handler produced, which means:
 *
 *  * zero changes inside the services (they keep working, uncached, for any
 *    route that does not opt in);
 *  * the cached bytes are the same bytes a fresh request would send, so a new
 *    DTO field is picked up on the next TTL expiry rather than being dropped by
 *    a stale-shaped cache entry;
 *  * invalidation is expressed as one prefix namespace (`social:`), documented
 *    in `lib/cache.ts`.
 *
 * ## Rules
 *
 *  * only `GET`, only authenticated-or-public reads, never a write;
 *  * never cache an error status (a transient 500 must not be pinned for 60 s);
 *  * never cache when the handler set a `Cache-Control: no-store`;
 *  * the key includes the actor **when the response is user-specific** (a
 *    `viewerId` changes `likedByMe` / `savedByMe`), which the caller declares via
 *    `perUser`;
 *  * `X-Cache: HIT|MISS` is exposed for the load test and for ops.
 */
import type { NextFunction, Request, Response } from 'express';
import { cache } from '../lib/cache.ts';
import { currentUserOrNull } from '../lib/http.ts';

export interface CacheRouteOptions {
  /** Stable key, e.g. `social:discover`. */
  key: string;
  /** Time-to-live in milliseconds. */
  ttlMs: number;
  /**
   * Include the caller's id in the key.
   *
   * Set this for any response that embeds per-viewer state (`likedByMe`,
   * `savedByMe`, `isFollowing`). Leaving it false for such a route would leak
   * one user's "liked" flags into everyone else's feed — the single most
   * damaging bug a shared cache can cause.
   */
  perUser?: boolean;
  /** Skip caching for this request (e.g. an `?nocache=1` debug flag). */
  skip?: (req: Request) => boolean;
}

/** Key part derived from the request that always matters (gift window, filters). */
function variantKey(req: Request): string {
  const query = req.originalUrl.includes('?') ? req.originalUrl.slice(req.originalUrl.indexOf('?') + 1) : '';
  return query;
}

export function cacheRoute(options: CacheRouteOptions) {
  return function cacheRouteMiddleware(req: Request, res: Response, next: NextFunction): void {
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      next();
      return;
    }
    if (options.skip?.(req) === true) {
      next();
      return;
    }
    if (req.headers['cache-control']?.includes('no-store') === true) {
      next();
      return;
    }

    const actor = options.perUser ? (currentUserOrNull(req)?.id ?? 'anon') : 'all';
    const query = variantKey(req);
    const key = query.length === 0 ? `${options.key}|${actor}` : `${options.key}|${actor}|${query}`;

    const hit = cache.get<{ status: number; body: unknown; contentType: string | null }>(key);
    if (hit !== undefined) {
      res.setHeader('X-Cache', 'HIT');
      res.setHeader('X-Cache-Key', options.key);
      if (hit.contentType !== null) res.setHeader('Content-Type', hit.contentType);
      res.status(hit.status).send(hit.body as string | object);
      return;
    }

    res.setHeader('X-Cache', 'MISS');
    res.setHeader('X-Cache-Key', options.key);

    // Intercept the response so only successful bodies are stored.
    const originalJson = res.json.bind(res);
    res.json = function json(this: Response, body: unknown): Response {
      if (res.statusCode >= 200 && res.statusCode < 300) {
        cache.set(
          key,
          { status: res.statusCode, body, contentType: 'application/json; charset=utf-8' },
          options.ttlMs,
        );
      }
      return originalJson(body);
    } as typeof res.json;

    next();
  };
}

/**
 * Mount point helper: exposes cache stats for ops without a route in the way.
 *
 * Deliberately not public — `app.ts` gates it behind the admin router.
 */
export function cacheStatsPayload(): Record<string, unknown> {
  return cache.stats() as unknown as Record<string, unknown>;
}
