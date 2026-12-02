/**
 * Cache invalidation as middleware (v3.6 perf).
 *
 * ## Why here and not in the services
 *
 * The write paths that must clear the read caches live in `services/gifts.ts`,
 * `services/posts.ts` and `services/users.ts` — five functions across three
 * files, each already a large piece of business logic. Threading a cache import
 * through all of them would couple the money/graph code to a performance
 * concern, and any *new* write path added later would silently forget the
 * invalidation (the classic cache-staleness bug).
 *
 * Instead this watches the **HTTP outcome**: after a successful write on a
 * route that can change a cached shelf, it clears the matching namespace. That
 * is:
 *
 *  * one place to read, one place to add a rule;
 *  * impossible to forget in a new service — the route is what decides;
 *  * a failed/rolled-back write (4xx/5xx) invalidates nothing, because the
 *    handler's own response status says whether anything actually changed.
 *
 * The invalidation is coarse on purpose: a new gift/post/follow can reorder
 * every social shelf, and rebuilding those shelves costs a few queries against
 * a pool that is no longer the bottleneck. Being slightly over-eager here is far
 * cheaper than serving a stale leaderboard.
 */
import type { NextFunction, Request, Response } from 'express';
import { cache, invalidate } from '../lib/cache.ts';

/**
 * Path prefix → invalidation namespace.
 *
 * The prefixes are full API paths (`/api/v1/...`) because this middleware is
 * mounted *inside* the `/api/v1` router, where `req.path` is relative
 * (`/posts`) but `req.originalUrl` keeps the full path. Matching on
 * `originalUrl` is what makes one rule table readable regardless of where the
 * middleware is mounted.
 */
const RULES: ReadonlyArray<{ prefix: string; namespace: 'gifts' | 'posts' | 'social' }> = [
  // Gifts change the catalog's popularity counters and the gifter leaderboard.
  { prefix: '/api/v1/rooms/', namespace: 'gifts' },
  { prefix: '/api/v1/gifts', namespace: 'gifts' },
  // Posts, comments, reactions, reposts, stories, saves: the whole social shelf
  // set depends on their counts/ordering.
  { prefix: '/api/v1/posts', namespace: 'posts' },
  { prefix: '/api/v1/comments', namespace: 'posts' },
  { prefix: '/api/v1/stories', namespace: 'posts' },
  { prefix: '/api/v1/saved', namespace: 'posts' },
  { prefix: '/api/v1/social', namespace: 'social' },
  // Follow/unfollow/block changes who is suggested and what the feed contains.
  { prefix: '/api/v1/users', namespace: 'social' },
];

/** Only these verbs can change cached state. */
const MUTATING_METHODS = new Set(['POST', 'PATCH', 'PUT', 'DELETE']);

/** Full request path without its query string, tolerating a proxied prefix. */
function pathOf(req: Request): string {
  const raw = req.originalUrl ?? req.url ?? '';
  const queryIndex = raw.indexOf('?');
  const pathOnly = queryIndex === -1 ? raw : raw.slice(0, queryIndex);
  // Behind a reverse proxy the public path may carry an extra prefix. Match on
  // whichever occurrence of `/api/v1/` appears, so a mounted sub-path still
  // resolves to the same rules.
  const apiIndex = pathOnly.indexOf('/api/v1/');
  return apiIndex > 0 ? pathOnly.slice(apiIndex) : pathOnly;
}

export function cacheInvalidationMiddleware() {
  return function invalidateOnWrite(req: Request, res: Response, next: NextFunction): void {
    if (!MUTATING_METHODS.has(req.method)) {
      next();
      return;
    }
    // Find the namespace before the response is sent.
    const requestPath = pathOf(req);
    let namespace: 'gifts' | 'posts' | 'social' | null = null;
    for (const rule of RULES) {
      if (requestPath.startsWith(rule.prefix)) {
        namespace = rule.namespace;
        break;
      }
    }
    if (namespace === null) {
      next();
      return;
    }

    let invalidated = false;
    const apply = (): void => {
      if (invalidated) return;
      invalidated = true;
      try {
        switch (namespace) {
          case 'gifts':
            invalidate.gifts();
            break;
          case 'posts':
            invalidate.posts();
            break;
          case 'social':
            invalidate.social();
            break;
        }
        res.setHeader('X-Cache-Invalidated', namespace);
      } catch {
        // Invalidation must never break a successful write.
      }
    };

    // `finish` fires once the status line is set: only a 2xx actually changed
    // anything, so a 400/403/500 leaves every cache entry intact.
    res.on('finish', () => {
      if (res.statusCode >= 200 && res.statusCode < 300) apply();
    });
    next();
  };
}

/** Mount helper: `app.use(cacheInvalidationMiddleware())`. */
export const cacheInvalidation = cacheInvalidationMiddleware;

/** Exposed for tests: clears every cache namespace. */
export function clearAllCaches(): void {
  cache.clear();
}
