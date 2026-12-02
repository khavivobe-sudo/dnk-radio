/**
 * Token-bucket rate limiter for **read** traffic.
 *
 * ## Why a second algorithm exists at all
 *
 * `RateLimiter` (the sliding-window log in `rateLimit.ts`) is the right shape for
 * security-sensitive actions: it answers "how many times may this actor do X in
 * the last 60 s" exactly, which is what you want for login, gifting and posting.
 *
 * It is the *wrong* shape for scrolling a feed. A sliding window has no concept
 * of "saved-up allowance", so a user who reads one post every few seconds for a
 * minute and then swipes quickly gets refused in the middle of the swipe — and
 * the app shows them "Bạn thao tác quá nhanh". That is a fabricated penalty:
 * the user did nothing abusive, they just reached the window boundary.
 *
 * A token bucket models the same limit in the way humans actually behave:
 *
 *  * the bucket holds up to `capacity` tokens;
 *  * every request costs one token;
 *  * tokens refill continuously at `refillPerSec`.
 *
 * Reading slowly *saves up* tokens, so a burst after a quiet minute is free. Only
 * a client that sustains more than `refillPerSec` forever is eventually starved —
 * which is precisely the definition of abuse for a read endpoint.
 *
 * Implementation is `{ tokens, lastRefillMs }` per key: two numbers, O(1) per
 * check, no arrays. Memory is bounded by an LRU-ish cap on the key map, and a
 * periodic sweep drops keys that have been idle long enough to be full anyway
 * (a full bucket carries no information, so forgetting it is lossless).
 */

export interface TokenBucketResult {
  allowed: boolean;
  /** Seconds until the caller may retry; 0 when allowed. */
  retryAfterSec: number;
  /** Whole tokens left after this request. */
  remaining: number;
}

interface Bucket {
  tokens: number;
  lastRefillMs: number;
}

export class TokenBucketLimiter {
  private readonly capacity: number;
  private readonly refillPerMs: number;
  private readonly buckets = new Map<string, Bucket>();
  private readonly maxKeys: number;
  private sweeper: NodeJS.Timeout | null = null;

  /**
   * @param capacity     Burst size. A fast swipe can spend this many at once.
   * @param refillPerSec Sustained rate. `capacity / refillPerSec` is how long a
   *                     fully-drained bucket takes to recover.
   * @param maxKeys      Hard cap on tracked keys, so a spoofed-IP flood cannot
   *                     turn the limiter itself into a memory leak.
   */
  constructor(capacity: number, refillPerSec: number, maxKeys = 100_000) {
    this.capacity = Math.max(1, Math.floor(capacity));
    this.refillPerMs = Math.max(1, refillPerSec) / 1000;
    this.maxKeys = Math.max(16, maxKeys);

    // Drop buckets that have been idle long enough to be completely full: they
    // are indistinguishable from a key we have never seen, so eviction is
    // lossless and bounds memory under key churn.
    const fullRecoveryMs = (this.capacity / this.refillPerMs) * 1.05;
    this.sweeper = setInterval(() => this.sweep(fullRecoveryMs), Math.max(30_000, fullRecoveryMs));
    this.sweeper.unref?.();
  }

  private refill(bucket: Bucket, now: number): void {
    const elapsed = now - bucket.lastRefillMs;
    if (elapsed <= 0) return;
    bucket.tokens = Math.min(this.capacity, bucket.tokens + elapsed * this.refillPerMs);
    bucket.lastRefillMs = now;
  }

  check(key: string, cost = 1): TokenBucketResult {
    const now = Date.now();
    let bucket = this.buckets.get(key);

    if (!bucket) {
      if (this.buckets.size >= this.maxKeys) {
        // Evict the least-recently-refilled key rather than refusing to track a
        // new one — a new key must still be limited.
        let oldestKey: string | null = null;
        let oldestAt = Infinity;
        for (const [k, b] of this.buckets) {
          if (b.lastRefillMs < oldestAt) {
            oldestAt = b.lastRefillMs;
            oldestKey = k;
          }
        }
        if (oldestKey !== null) this.buckets.delete(oldestKey);
      }
      bucket = { tokens: this.capacity, lastRefillMs: now };
      this.buckets.set(key, bucket);
    } else {
      this.refill(bucket, now);
    }

    const need = Math.max(1, cost);
    if (bucket.tokens >= need) {
      bucket.tokens -= need;
      return { allowed: true, retryAfterSec: 0, remaining: Math.floor(bucket.tokens) };
    }

    const deficit = need - bucket.tokens;
    const retryAfterSec = Math.max(1, Math.ceil(deficit / this.refillPerMs / 1000));
    return { allowed: false, retryAfterSec, remaining: 0 };
  }

  /** Release the interval timer. Tests call this; production keeps it for life. */
  dispose(): void {
    if (this.sweeper) {
      clearInterval(this.sweeper);
      this.sweeper = null;
    }
    this.buckets.clear();
  }

  private sweep(fullRecoveryMs: number): void {
    const cutoff = Date.now() - fullRecoveryMs;
    for (const [key, bucket] of this.buckets) {
      if (bucket.lastRefillMs < cutoff) this.buckets.delete(key);
    }
  }
}
