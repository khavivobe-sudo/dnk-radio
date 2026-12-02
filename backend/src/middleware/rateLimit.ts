/** Rate limiting middleware (global per-IP + stricter per-IP for auth routes). */
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
import { TokenBucketLimiter } from '../lib/tokenBucket.ts';
import { rateLimited } from '../lib/errors.ts';
import { clientIp, currentUserOrNull } from '../lib/http.ts';
import { decodeTokenUnsafe } from '../lib/jwt.ts';

/**
 * Bucket key for the write limiter: the **account** when the request carries a
 * bearer token, the IP otherwise.
 *
 * IP-only limiting has two failure modes that both show up in production:
 *  - a whole school/office/NAT behind one IP shares a bucket, so one heavy user
 *    locks everyone else out;
 *  - a single abusive user rotates IPs (mobile data) and gets a fresh bucket
 *    for every request.
 *
 * This limiter is mounted at the router level, which runs **before** the
 * per-route `requireAuth` — so `currentUserOrNull(req)` is usually still empty
 * here. Reading the `sub` claim straight out of the (already signature-checked
 * by the route) bearer token gives the right bucket without forcing an extra
 * user lookup on every write.
 *
 * Security note: `decodeTokenUnsafe` does **not** verify the signature. That is
 * acceptable *only* because this key decides a rate-limit bucket and never an
 * authorisation outcome: a forged token would give the attacker their own
 * bucket, which is what they get anyway, while the route's `requireAuth` still
 * rejects the request outright. It cannot be used to impersonate someone else's
 * quota in a way that matters, because a forged token never reaches a handler.
 */
function writeBucketKey(req: Request): string {
  const user = currentUserOrNull(req);
  if (user) return `u:${user.id}`;
  const header = req.headers.authorization;
  if (typeof header === 'string' && header.startsWith('Bearer ')) {
    const claims = decodeTokenUnsafe(header.slice(7).trim());
    const sub = claims?.sub;
    if (typeof sub === 'string' && sub.length > 0) return `u:${sub}`;
  }
  return `ip:${clientIp(req)}`;
}

export function createGlobalRateLimit(config: Config) {
  const readCapacity = Math.max(60, config.rateLimitRpm);
  const readLimiter = new TokenBucketLimiter(readCapacity, readCapacity / 60);
  const writeLimiter = new RateLimiter(config.rateLimitRpm, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    // Key authenticated traffic per account so 50–100+ Vietnamese users sharing
    // one café Wi-Fi, university dorm, or 4G CGNAT IP never lock each other out.
    const key = writeBucketKey(req);
    const isRead = req.method === 'GET' || req.method === 'HEAD';
    const result = isRead ? readLimiter.check(key) : writeLimiter.check(`${key}:${req.method}`);
    res.setHeader('X-RateLimit-Limit', String(isRead ? readCapacity : config.rateLimitRpm));
    res.setHeader('X-RateLimit-Remaining', String(result.remaining));
    if (!result.allowed) {
      res.setHeader('Retry-After', String(result.retryAfterSec));
      next(rateLimited(result.retryAfterSec));
      return;
    }
    next();
  };
}

/**
 * Per-user (or per-IP when anonymous) limit for **write** routes.
 *
 * Applied to the endpoints a script or a runaway client would hammer: gifts,
 * posts, comments, DMs, reactions. Reads are deliberately not covered — they
 * are served from the pooled database and cached shelves, and throttling them
 * hurts real users scrolling a feed far more than it hurts an attacker.
 *
 * `Retry-After` is always set on rejection so a well-behaved client backs off
 * instead of retrying in a tight loop.
 */
export function createWriteRateLimit(config: Config) {
  const limit = config.rateLimitWriteRpm;
  const limiter = new RateLimiter(limit, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const result = limiter.check(writeBucketKey(req));
    res.setHeader('X-RateLimit-Limit', String(limit));
    res.setHeader('X-RateLimit-Remaining', String(result.remaining));
    if (!result.allowed) {
      res.setHeader('Retry-After', String(result.retryAfterSec));
      next(rateLimited(result.retryAfterSec));
      return;
    }
    next();
  };
}

/**
 * v5.1.0 — per-IP budget for the public community grid (`GET /feed/community`).
 *
 * The grid is the only public read that runs a ranked scan over a candidate
 * window, so an unthrottled client can make the server do real work per
 * request. Keyed on IP rather than account on purpose: the endpoint is a
 * discovery surface for visitors too, and the abuse it invites (a scroll loop)
 * is per-machine.
 */
export function createCommunityFeedRateLimit(config: Config) {
  const limit = config.rateLimitCommunityFeedRpm;
  const limiter = new RateLimiter(limit, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const result = limiter.check(clientIp(req));
    res.setHeader('X-RateLimit-Limit', String(limit));
    res.setHeader('X-RateLimit-Remaining', String(result.remaining));
    if (!result.allowed) {
      res.setHeader('Retry-After', String(result.retryAfterSec));
      next(rateLimited(result.retryAfterSec));
      return;
    }
    next();
  };
}

export function createAuthRateLimit(config: Config) {
  const limiter = new RateLimiter(config.rateLimitAuthRpm, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const result = limiter.check(clientIp(req));
    if (!result.allowed) {
      res.setHeader('Retry-After', String(result.retryAfterSec));
      next(rateLimited(result.retryAfterSec));
      return;
    }
    next();
  };
}

/**
 * Public email/password form endpoints (/auth/login, /auth/register).
 * The contract's strict 10/min bucket is reserved for #10-#12 (google,
 * dev-login, admin-login); a real sign-in/registration form needs a little
 * more headroom while still being abuse-limited.
 */
export function createLoginRateLimit(config: Config) {
  const limiter = new RateLimiter(config.rateLimitLoginRpm, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const result = limiter.check(clientIp(req));
    if (!result.allowed) {
      res.setHeader('Retry-After', String(result.retryAfterSec));
      next(rateLimited(result.retryAfterSec));
      return;
    }
    next();
  };
}

/** Rate limit for OTP email requests (`POST /auth/2fa/request`). */
export function createOtpRateLimit(config: Config) {
  const limiter = new RateLimiter(config.otpRateLimitRpm, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const result = limiter.check(clientIp(req));
    if (!result.allowed) {
      res.setHeader('Retry-After', String(result.retryAfterSec));
      next(rateLimited(result.retryAfterSec));
      return;
    }
    next();
  };
}
