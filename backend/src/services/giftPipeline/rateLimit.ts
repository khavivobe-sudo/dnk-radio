/**
 * BƯỚC 2 — sliding-window rate limits.
 *
 * The spec does this in a Lua script so the check and the increment are one
 * atomic step. `RateLimiter` here is a single synchronous call into a fixed-ring
 * buffer, which is atomic for exactly the same reason: nothing can interleave
 * between the count and the push, because there is no `await` in between.
 *
 * Two windows, both from the spec:
 *
 *  * `rate:user:{userId}` — 20 gifts per second. Bounds one client spamming.
 *  * `rate:fullscreen:{roomId}` — 5 full-screen gifts per 10 s **per room**.
 *    The room-scoped limit is what stops ten users each firing one legendary
 *    gift in the same second and burying the stream in overlays.
 *
 * A rejection is a 429 with `Retry-After`; it happens **before** the balance is
 * locked and before any idempotency state is written, so a throttled request
 * leaves nothing behind for the client to retry into.
 */
import { RateLimiter } from '../../lib/rateLimit.ts';
import { rateLimited } from '../../lib/errors.ts';
import { incCounter } from '../../lib/metrics.ts';
import { RATE, rateFullscreenKey, rateUserKey } from './keys.ts';

const userLimiter = new RateLimiter(RATE.userLimit, RATE.userWindowMs, 50_000);
const fullscreenLimiter = new RateLimiter(RATE.fullscreenLimit, RATE.fullscreenWindowMs, 5_000);

/**
 * Throws a 429 when either window is exhausted.
 *
 * The user window is checked first: it is the cheaper, per-person rule, and
 * counting a full-screen attempt against a sender who is already over their
 * per-second budget would let them consume the room's whole allowance.
 */
export function enforceGiftRateLimits(input: {
  userId: string;
  roomId: string;
  isFullscreen: boolean;
}): void {
  const userKey = rateUserKey(input.userId);
  const user = userLimiter.check(userKey);
  if (!user.allowed) {
    incCounter('dnk_gift_rate_limited_total', { scope: 'user' });
    throw rateLimited(user.retryAfterSec);
  }
  if (!input.isFullscreen) return;

  const roomKey = rateFullscreenKey(input.roomId);
  const room = fullscreenLimiter.check(roomKey);
  if (!room.allowed) {
    incCounter('dnk_gift_rate_limited_total', { scope: 'fullscreen' });
    throw rateLimited(room.retryAfterSec);
  }
}

/** Test seam. */
export function resetGiftRateLimits(): void {
  userLimiter.reset();
  fullscreenLimiter.reset();
}

/** Diagnostics: remaining allowance without recording a hit. */
export function giftRateRemaining(userId: string, roomId: string): { user: number; fullscreen: number } {
  return {
    user: userLimiter.peek(rateUserKey(userId)),
    fullscreen: fullscreenLimiter.peek(rateFullscreenKey(roomId)),
  };
}
