/** Rate limiting middleware (global per-IP + stricter per-IP for auth routes). */
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
import { TokenBucketLimiter } from '../lib/tokenBucket.ts';
import { rateLimited } from '../lib/errors.ts';
import { clientIp, currentUserOrNull } from '../lib/http.ts';
import { verifyAccessToken } from '../lib/jwt.ts';

/**
 * Bucket key for the global and write limiters: the **verified account** when
 * the request carries a cryptographically valid bearer token, the IP otherwise.
 *
 * Security hardening: NEVER decode an unverified JWT to derive the bucket key!
 * Trusting an unverified `sub` claim lets an attacker exhaust a victim's rate
 * limit bucket (targeted account DoS) or rotate random fake `sub` values to
 * bypass the global IP rate limiter completely.
 */
function writeBucketKey(req: Request, jwtSecret?: string): string {
  const user = currentUserOrNull(req);
  if (user) return `u:${user.id}`;
  const header = req.headers.authorization;
  if (typeof header === 'string' && header.startsWith('Bearer ')) {
    try {
      const claims = verifyAccessToken(header.slice(7).trim(), jwtSecret);
      if (typeof claims.sub === 'string' && claims.sub.length > 0) return `u:${claims.sub}`;
    } catch {
      // Invalid/forged/expired bearer token -> strictly fall back to client IP bucket.
    }
  }
  return `ip:${clientIp(req)}`;
}

const GIFT_SEND_API_PATH_RE = /^\/v1\/(?:gifts\/send|rooms\/[^/]+\/gifts|v6\/gifts\/vap-pag\/send)\/?$/i;

export function createGlobalRateLimit(config: Config) {
  const readCapacity = Math.max(60, config.rateLimitRpm);
  const readLimiter = new TokenBucketLimiter(readCapacity, readCapacity / 60);
  const writeLimiter = new RateLimiter(config.rateLimitRpm, 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    // Key authenticated traffic per verified account so 50–100+ Vietnamese users
    // sharing one café Wi-Fi, university dorm, or 4G CGNAT IP never lock each other out.
    const key = writeBucketKey(req, config.jwtAccessSecret);
    // Rapid-fire gift combos from *verified authenticated* users have their own
    // dedicated per-account combo bucket (`giftSendLimit`, >=300 req/min) plus
    // `enforceGiftRateLimits` (20/sec user + 5/10s room fullscreen) inside the
    // service layer. Unauthenticated/forged-JWT traffic (`ip:...`) MUST NOT bypass
    // the 120/min global POST ceiling.
    if (req.method === 'POST' && key.startsWith('u:') && GIFT_SEND_API_PATH_RE.test(req.path)) {
      next();
      return;
    }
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
    if (req.method === 'GET' || req.method === 'HEAD' || req.method === 'OPTIONS') {
      next();
      return;
    }
    const result = limiter.check(writeBucketKey(req, config.jwtAccessSecret));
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
  const limit = config.rateLimitAuthRpm;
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

/**
 * Public email/password form endpoints (/auth/login, /auth/register).
 * The contract's strict 10/min bucket is reserved for #10-#12 (google,
 * dev-login, admin-login); a real sign-in/registration form needs a little
 * more headroom while still being abuse-limited.
 */
export function createLoginRateLimit(config: Config) {
  const limit = config.rateLimitLoginRpm;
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

/** Rate limit for OTP email requests (`POST /auth/2fa/request`). */
export function createOtpRateLimit(config: Config) {
  const limit = config.otpRateLimitRpm;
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

/**
 * Separate verification rate limit for OTP/2FA verification endpoints
 * (`/auth/2fa/verify`, `/auth/2fa/confirm`, `/auth/2fa/disable`).
 * Prevents cross-challenge brute-force while leaving the strict 5/min OTP
 * delivery bucket dedicated to outbound emails/SMS.
 */
export function createOtpVerifyRateLimit(config: Config) {
  const limit = Math.max(20, config.otpRateLimitRpm * 4);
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

/**
 * Reusable scoped rate limiter for sensitive endpoints (financial cashouts,
 * IAP, KYC, account export/delete, search, uploads, E2EE key updates, reports,
 * SFU, and Admin Portal endpoints). Always returns HTTP 429 with Retry-After.
 */
export function createScopedRateLimit(
  config: Config,
  opts: {
    rpm: number;
    windowMs?: number;
    keyMode?: 'user_or_ip' | 'ip';
    scope: string;
    /** Skip GET/HEAD/OPTIONS when true (for mutating router prefixes). */
    writesOnly?: boolean;
  },
) {
  const windowMs = opts.windowMs ?? 60_000;
  // Respect global test override (`RATE_LIMIT_RPM >= 1_000_000`) ONLY when explicitly
  // disabled via high write ceiling AND not a dedicated security limit? Keep explicit
  // limits always active so pen-tests & production enforce exact bounds!
  const limit = Math.max(1, Math.trunc(opts.rpm));
  const limiter = new RateLimiter(limit, windowMs);
  return (req: Request, res: Response, next: NextFunction): void => {
    if (opts.writesOnly && (req.method === 'GET' || req.method === 'HEAD' || req.method === 'OPTIONS')) {
      next();
      return;
    }
    const baseKey = opts.keyMode === 'ip' ? `ip:${clientIp(req)}` : writeBucketKey(req, config.jwtAccessSecret);
    const result = limiter.check(`${opts.scope}:${baseKey}`);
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
 * Per-verified-account SMS OTP request rate limit (`/v6/auth/phone-otp/request`)
 * with an independent high IP ceiling so café/4G CGNAT users don't block each
 * other while single accounts cannot SMS-bomb.
 */
export function createUserOtpRateLimit(config: Config) {
  const userLimiter = new RateLimiter(config.otpRateLimitRpm, 60_000);
  const ipLimiter = new RateLimiter(Math.max(30, config.otpRateLimitRpm * 6), 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const uRes = userLimiter.check(writeBucketKey(req, config.jwtAccessSecret));
    if (!uRes.allowed) {
      res.setHeader('Retry-After', String(uRes.retryAfterSec));
      next(rateLimited(uRes.retryAfterSec));
      return;
    }
    const ipRes = ipLimiter.check(clientIp(req));
    if (!ipRes.allowed) {
      res.setHeader('Retry-After', String(ipRes.retryAfterSec));
      next(rateLimited(ipRes.retryAfterSec));
      return;
    }
    next();
  };
}

/** Per-verified-account SMS OTP verification rate limit (`/v6/auth/phone-otp/verify`). */
export function createUserOtpVerifyRateLimit(config: Config) {
  const userLimiter = new RateLimiter(Math.max(15, config.otpRateLimitRpm * 3), 60_000);
  return (req: Request, res: Response, next: NextFunction): void => {
    const resCheck = userLimiter.check(writeBucketKey(req, config.jwtAccessSecret));
    if (!resCheck.allowed) {
      res.setHeader('Retry-After', String(resCheck.retryAfterSec));
      next(rateLimited(resCheck.retryAfterSec));
      return;
    }
    next();
  };
}
