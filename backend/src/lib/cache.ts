/**
 * In-memory TTL + LRU cache (single process, zero dependencies).
 *
 * ## Why
 *
 * A handful of endpoints are read by *everyone* and change slowly: the gift
 * catalog, the app config, discover/trending shelves, the leaderboard. Each of
 * them costs several SQL queries and a user load. Under load, 1 000 clients
 * asking for the same catalog is 1 000 identical query batches for data that
 * changed zero times. Caching them is the cheapest large win available after the
 * database read-path fix.
 *
 * ## Design
 *
 * * **TTL + LRU together.** Expiry bounds staleness; LRU bounds memory. A hot
 *   key that is refreshed before it expires never gets evicted, and a cold key
 *   is dropped first when the map is full — otherwise an unbounded map is just a
 *   memory leak with extra steps.
 * * **LRU on `Map` insertion order.** `Map` preserves insertion order, so
 *   re-inserting on read moves a key to the "newest" end and the first key is
 *   always the least-recently-used. That makes `get`/`set` O(1) with no linked
 *   list to keep in sync.
 * * **No background timers.** Expiry is checked lazily on read plus a cheap
 *   sweep when the map crosses its limit. A `setInterval` here would keep the
 *   process alive in tests and fight the event loop under load.
 * * **`wrap` de-duplicates in-flight work.** Two requests asking for the same
 *   uncached key share one producer promise instead of both running the query
 *   batch. That matters specifically at cache-miss stampedes, which is exactly
 *   when the database is already busy.
 *
 * The cache stores values **by reference**. Callers must treat cached objects as
 * immutable; every current use site stores freshly-built DTOs that nobody
 * mutates afterwards. `structuredClone` on every hit would cost more than the
 * query it saves.
 */

/** One stored entry. `expiresAt` is an epoch-ms timestamp. */
interface Entry {
  value: unknown;
  expiresAt: number;
  /** Rough size in bytes, used only for the diagnostics snapshot. */
  approxBytes: number;
}

export interface CacheStats {
  hits: number;
  misses: number;
  /** `hits / (hits + misses)`, or 0 before any lookup. */
  hitRate: number;
  entries: number;
  evictions: number;
  expired: number;
  /** Cached producer promises currently in flight. */
  inflight: number;
  maxEntries: number;
}

export interface CacheOptions {
  /** Hard cap on stored entries (LRU eviction beyond it). */
  maxEntries?: number;
  /** Clock seam for tests; defaults to `Date.now`. */
  now?: () => number;
}

function envMaxEntries(): number {
  const raw = process.env.CACHE_MAX_ENTRIES;
  const n = Number.parseInt(raw ?? '', 10);
  if (!Number.isFinite(n)) return 5000;
  return Math.max(16, Math.min(200_000, n));
}

/** Rough byte estimate so the diagnostics snapshot is not pure fiction. */
function roughSize(value: unknown): number {
  if (value === null || value === undefined) return 8;
  switch (typeof value) {
    case 'number':
      return 8;
    case 'boolean':
      return 4;
    case 'string':
      return value.length * 2;
    case 'object': {
      if (Array.isArray(value)) {
        // Sample up to 8 items: a 500-element array does not need a full walk.
        let total = 16;
        const step = Math.max(1, Math.floor(value.length / 8));
        for (let i = 0; i < value.length; i += step) total += roughSize(value[i]);
        return Math.round(total * Math.max(1, value.length / Math.ceil(value.length / step)));
      }
      let total = 24;
      const entries = Object.entries(value as Record<string, unknown>);
      for (const [key, item] of entries.slice(0, 24)) {
        total += key.length * 2 + roughSize(item);
      }
      return total;
    }
    default:
      return 16;
  }
}

export class TtlCache {
  private readonly map = new Map<string, Entry>();
  private readonly inflight = new Map<string, Promise<unknown>>();
  private readonly maxEntries: number;
  private readonly now: () => number;
  private hits = 0;
  private misses = 0;
  private evictions = 0;
  private expired = 0;

  constructor(options: CacheOptions = {}) {
    this.maxEntries = Math.max(1, options.maxEntries ?? envMaxEntries());
    this.now = options.now ?? Date.now;
  }

  /** Returns the live value, or `undefined` on miss/expiry. */
  get<T>(key: string): T | undefined {
    const entry = this.map.get(key);
    if (!entry) {
      this.misses++;
      return undefined;
    }
    if (entry.expiresAt <= this.now()) {
      this.map.delete(key);
      this.expired++;
      this.misses++;
      return undefined;
    }
    // Re-insert to move this key to the "most recently used" end of the map.
    this.map.delete(key);
    this.map.set(key, entry);
    this.hits++;
    return entry.value as T;
  }

  /** Stores [value] for [ttlMs]. A non-positive TTL is a delete. */
  set<T>(key: string, value: T, ttlMs: number): void {
    if (ttlMs <= 0) {
      this.map.delete(key);
      return;
    }
    const entry: Entry = {
      value,
      expiresAt: this.now() + ttlMs,
      approxBytes: roughSize(value),
    };
    // Delete first so the re-insert lands at the newest end of the order.
    this.map.delete(key);
    this.map.set(key, entry);
    if (this.map.size > this.maxEntries) this.evict();
  }

  /**
   * Cache-aside: return the cached value, otherwise run [producer] and store it.
   *
   * Concurrent callers for the same missing key await **one** producer call
   * (no stampede). A rejected producer is never cached and its in-flight entry is
   * removed, so the next caller retries.
   */
  async wrap<T>(key: string, ttlMs: number, producer: () => Promise<T>): Promise<T> {
    const cached = this.get<T>(key);
    if (cached !== undefined) return cached;

    const pending = this.inflight.get(key);
    if (pending !== undefined) return pending as Promise<T>;

    const promise = (async () => {
      try {
        const value = await producer();
        this.set(key, value, ttlMs);
        return value;
      } finally {
        this.inflight.delete(key);
      }
    })();
    this.inflight.set(key, promise);
    return promise;
  }

  /** Removes one key. Returns true when something was actually removed. */
  delete(key: string): boolean {
    return this.map.delete(key);
  }

  /**
   * Removes every key starting with [prefix]. Returns the number removed.
   *
   * Used by the write paths: a new post invalidates `social:*`, a gift changes
   * the catalog's popularity ordering, and so on.
   */
  invalidatePrefix(prefix: string): number {
    if (prefix.length === 0) {
      const n = this.map.size;
      this.map.clear();
      return n;
    }
    let removed = 0;
    for (const key of this.map.keys()) {
      if (key.startsWith(prefix)) {
        this.map.delete(key);
        removed++;
      }
    }
    return removed;
  }

  clear(): void {
    this.map.clear();
    this.inflight.clear();
  }

  /** Drops expired entries now (also happens lazily on `get`). */
  sweep(): number {
    const now = this.now();
    let removed = 0;
    for (const [key, entry] of this.map) {
      if (entry.expiresAt <= now) {
        this.map.delete(key);
        removed++;
      }
    }
    this.expired += removed;
    return removed;
  }

  stats(): CacheStats {
    const lookups = this.hits + this.misses;
    let bytes = 0;
    for (const entry of this.map.values()) bytes += entry.approxBytes;
    return {
      hits: this.hits,
      misses: this.misses,
      hitRate: lookups === 0 ? 0 : this.hits / lookups,
      entries: this.map.size,
      evictions: this.evictions,
      expired: this.expired,
      inflight: this.inflight.size,
      maxEntries: this.maxEntries,
      // `bytes` is carried in `toString` only; kept out of the interface so the
      // public contract stays small.
    } as CacheStats & { bytes?: number };
  }

  /** Test/reset helper. */
  resetStats(): void {
    this.hits = 0;
    this.misses = 0;
    this.evictions = 0;
    this.expired = 0;
  }

  size(): number {
    return this.map.size;
  }

  /** Evicts the least-recently-used entries until the cap is satisfied. */
  private evict(): void {
    // `Map` iteration is insertion order, so the first keys are the coldest.
    for (const key of this.map.keys()) {
      if (this.map.size <= this.maxEntries) break;
      this.map.delete(key);
      this.evictions++;
    }
  }
}

/**
 * Process-wide cache used by the route layer.
 *
 * A single shared instance is intentional: the invalidation hooks live in
 * different services (gifts, posts, follows) and must clear the same keys the
 * routes read, so there has to be one namespace.
 */
export const cache = new TtlCache();

/** Canonical key prefixes, so invalidation cannot drift from the read side. */
export const cacheKeys = {
  giftCatalog: 'gifts:catalog',
  config: 'config',
  discover: 'social:discover',
  trending: 'social:trending',
  leaderboard: 'social:leaderboard',
  feed: 'social:feed',
  system: 'system',
} as const;

/** TTLs in milliseconds (the contract in the perf task). */
export const cacheTtl = {
  giftCatalog: 60_000,
  config: 60_000,
  discover: 15_000,
  trending: 30_000,
  leaderboard: 30_000,
} as const;

/**
 * Invalidation hooks — called by the write paths.
 *
 * These are deliberately coarse: a new gift/post/follow can change the ordering
 * of every social shelf, and those shelves are cheap to rebuild, so clearing the
 * whole `social:` namespace is both simpler and safer than trying to reason
 * about which individual key a given write perturbs.
 *
 * **Use `invalidatePrefix`, never `delete(key)`.** `cacheRoute` composes keys as
 * `<prefix>|<actor>[|<query>]`, so the stored key for the gift catalog is
 * `gifts:catalog|all`, not `gifts:catalog`. Deleting the bare prefix left the
 * entry in place and served a stale catalog after every purchase — the bug this
 * comment exists to prevent from coming back.
 */
export const invalidate = {
  /** A gift was purchased: catalog popularity + leaderboard shift. */
  gifts(): void {
    cache.invalidatePrefix(cacheKeys.giftCatalog);
    cache.invalidatePrefix('social:');
  },
  /** A post/comment/reaction/repost was created or deleted. */
  posts(): void {
    cache.invalidatePrefix('social:');
  },
  /** A follow/unfollow/repost changed the graph. */
  social(): void {
    cache.invalidatePrefix('social:');
  },
  /** Generic namespace invalidation. */
  prefix(prefix: string): void {
    cache.invalidatePrefix(prefix);
  },
};
