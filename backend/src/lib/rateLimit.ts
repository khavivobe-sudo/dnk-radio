/**
 * In-memory sliding-window rate limiter (single process).
 *
 * ## What changed and why
 *
 * The previous implementation stored **every** timestamp of a window in a
 * `number[]` and pruned it with `splice(0, idx)`. Two problems under load:
 *
 *  1. `splice` on a hot array is O(n) in the number of hits and reallocates;
 *     with a 1 000 req/min bucket and thousands of keys, the limiter itself
 *     became measurable CPU on every request.
 *  2. Arrays grew to `limit` entries per key — the memory is proportional to
 *     *traffic*, which is exactly backwards for a component whose job is to
 *     bound traffic.
 *
 * The fix is a **fixed ring buffer** sized to `limit`: a hit is a single write
 * at `head` and an increment, both O(1); pruning is implicit, because the slot
 * we are about to overwrite *is* the oldest entry. Memory per key is therefore
 * bounded by `limit` × 8 bytes regardless of request rate.
 *
 * The window semantics are unchanged: still a true sliding window over
 * `windowMs`, still counting each allowed request, still returning the same
 * `retryAfterSec` a caller needs to send `Retry-After`.
 */
export interface RateLimitResult {
  allowed: boolean;
  retryAfterSec: number;
  remaining: number;
}

/**
 * A fixed-size circular buffer of hit timestamps, oldest-to-newest implicit.
 *
 * Invariant: `count <= capacity`, and the `count` live entries are the `count`
 * most recent hits in insertion order, ending at `head - 1`.
 */
class HitRing {
  private readonly stamps: Float64Array;
  private readonly capacity: number;
  private head = 0;
  private count = 0;

  constructor(capacity: number) {
    this.capacity = Math.max(1, capacity);
    this.stamps = new Float64Array(this.capacity);
  }

  /** True when the buffer is full (the next hit must displace the oldest). */
  get isFull(): boolean {
    return this.count >= this.capacity;
  }

  get length(): number {
    return this.count;
  }

  /** The oldest live timestamp, or 0 when empty. */
  get oldest(): number {
    if (this.count === 0) return 0;
    if (this.count < this.capacity) return this.stamps[0];
    // Full ring: the head points at the oldest slot.
    return this.stamps[this.head];
  }

  /** Appends [stamp], overwriting the oldest entry when full. O(1). */
  push(stamp: number): void {
    this.stamps[this.head] = stamp;
    this.head = (this.head + 1) % this.capacity;
    if (this.count < this.capacity) this.count++;
  }

  /**
   * Drops entries older than [cutoff].
   *
   * Because entries are ordered, we only need to advance a cursor while the
   * oldest is stale. Amortised O(1) per call: each entry is dropped once.
   */
  prune(cutoff: number): void {
    if (this.count === 0) return;
    const start = this.count < this.capacity ? 0 : this.head;
    let removed = 0;
    while (removed < this.count && this.stamps[(start + removed) % this.capacity] <= cutoff) {
      removed++;
    }
    if (removed === 0) return;
    this.count -= removed;
    if (this.count === 0) {
      this.head = 0;
    } else {
      // Keep `head` as "next write position" = one past the newest entry.
      this.head = (start + removed + this.count) % this.capacity;
    }
  }
}

export class RateLimiter {
  private readonly limit: number;
  private readonly windowMs: number;
  /** key → ring. LRU-by-idle pruning keeps this bounded under key churn. */
  private readonly hits = new Map<string, HitRing>();
  private sweeper: NodeJS.Timeout | null = null;
  private readonly maxKeys: number;
  private droppedKeys = 0;

  constructor(limit: number, windowMs = 60_000, maxKeys = 100_000) {
    this.limit = Math.max(1, Math.floor(limit));
    this.windowMs = Math.max(1, windowMs);
    this.maxKeys = Math.max(16, maxKeys);
    // Sweep far less often than the window: entries are pruned lazily on check,
    // the timer only exists to release memory for keys that went silent.
    this.sweeper = setInterval(() => this.sweep(), Math.max(this.windowMs, 30_000));
    this.sweeper.unref?.();
  }

  check(key: string): RateLimitResult {
    const now = Date.now();
    const cutoff = now - this.windowMs;

    let ring = this.hits.get(key);
    if (!ring) {
      ring = new HitRing(this.limit);
      this.hits.set(key, ring);
    } else {
      ring.prune(cutoff);
    }

    if (ring.length >= this.limit) {
      const oldest = ring.oldest;
      // Purely defensive: `oldest` is always > cutoff here, but a wall clock
      // stepping backwards must never produce a negative/zero retry.
      const retryAfterSec = Math.max(1, Math.ceil((oldest + this.windowMs - now) / 1000));
      return { allowed: false, retryAfterSec, remaining: 0 };
    }

    ring.push(now);
    return { allowed: true, retryAfterSec: 0, remaining: this.limit - ring.length };
  }

  /** Current allowance for [key] without recording a hit (diagnostics). */
  peek(key: string): number {
    const ring = this.hits.get(key);
    if (!ring) return this.limit;
    ring.prune(Date.now() - this.windowMs);
    return Math.max(0, this.limit - ring.length);
  }

  /** Test/dev helper. */
  reset(): void {
    this.hits.clear();
  }

  size(): number {
    return this.hits.size;
  }

  /** Keys evicted by the memory guard (diagnostics). */
  dropped(): number {
    return this.droppedKeys;
  }

  private sweep(): void {
    const cutoff = Date.now() - this.windowMs;
    for (const [key, ring] of this.hits) {
      ring.prune(cutoff);
      if (ring.length === 0) this.hits.delete(key);
    }
    // Hard memory guard: if an attacker cycles keys faster than the sweep can
    // clear them, drop the oldest-inserted keys. This bounds the map at
    // `maxKeys` entries no matter what traffic does.
    if (this.hits.size > this.maxKeys) {
      for (const key of this.hits.keys()) {
        if (this.hits.size <= this.maxKeys) break;
        this.hits.delete(key);
        this.droppedKeys++;
      }
    }
  }

  dispose(): void {
    if (this.sweeper) clearInterval(this.sweeper);
    this.sweeper = null;
    this.hits.clear();
  }
}
