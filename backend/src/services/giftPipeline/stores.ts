/**
 * The in-memory stand-ins for the Redis structures the gift spec assumes.
 *
 * Everything here is a *small* surface with Redis-like semantics, so the
 * pipeline reads the way the specification writes it while the process stays
 * single-binary and dependency-free:
 *
 * | Redis                    | here                                  |
 * |--------------------------|---------------------------------------|
 * | `SET k v EX ttl`         | `ttlStore.set(k, v, ttlMs)`           |
 * | `GET k`                  | `ttlStore.get(k)`                     |
 * | `SETNX k v EX ttl`       | `ttlStore.setIfAbsent(...)`           |
 * | `SADD s member`          | `membership.join(room, user)`         |
 * | `SISMEMBER s member`     | `membership.isMember(room, user)`     |
 * | `ZADD z score member`    | `recentGifts.add(room, eventId, at)`  |
 * | `ZREVRANGE z 0 n-1`      | `recentGifts.list(room, n)`           |
 * | `INCR` + `EXPIRE`        | `comboSeen.firstTime(eventId)`        |
 *
 * **Single-process only.** With more than one API instance each would keep its
 * own copy, which is fine for membership and the recent list (each socket is
 * attached to one instance anyway) and *safe but weaker* for idempotency: the
 * unique index on `gift_transactions(sender_id, idempotency_key)` is what
 * actually prevents a double charge, and it is in the database. Nothing here is
 * load-bearing for correctness of money.
 */
import { TtlCache } from '../../lib/cache.ts';

/** A TTL map with `setIfAbsent`, used for every idempotency/cache key. */
export class TtlStore {
  private readonly cache: TtlCache;

  constructor(maxEntries = 20_000) {
    this.cache = new TtlCache({ maxEntries });
  }

  get<T>(key: string): T | undefined {
    return this.cache.get<T>(key);
  }

  set<T>(key: string, value: T, ttlMs: number): void {
    this.cache.set(key, value, ttlMs);
  }

  /**
   * `SET NX`: stores only when the key is absent (or expired). Returns whether
   * this caller won. The read and the write happen in one synchronous step, so
   * two requests in the same tick cannot both win — that is the whole point of
   * the operation and why it is not composed from `get` + `set` here.
   */
  setIfAbsent<T>(key: string, value: T, ttlMs: number): boolean {
    if (this.cache.get(key) !== undefined) return false;
    this.cache.set(key, value, ttlMs);
    return true;
  }

  delete(key: string): boolean {
    return this.cache.delete(key);
  }

  size(): number {
    return this.cache.size();
  }

  clear(): void {
    this.cache.clear();
  }
}

/** Process-wide idempotency states and short-lived metadata. */
export const ttlStore = new TtlStore();

/**
 * Room membership, mirroring `room_users:{roomId}`.
 *
 * Writes are cheap and authoritative for the live socket path
 * (`realtime/handlers.ts` join/leave). The 5 s TTL the spec asks for is a
 * *fallback read* concern: when there is no entry at all — a fresh process, or
 * a room whose only record is the database — the caller falls back to the DB
 * instead of rejecting the gift. That fallback lives in the validation step,
 * not here, because it needs the database.
 */
export class RoomMembers {
  private readonly rooms = new Map<string, Set<string>>();

  join(roomId: string, userId: string): void {
    let set = this.rooms.get(roomId);
    if (!set) {
      set = new Set();
      this.rooms.set(roomId, set);
    }
    set.add(userId);
  }

  leave(roomId: string, userId: string): void {
    const set = this.rooms.get(roomId);
    if (!set) return;
    set.delete(userId);
    if (set.size === 0) this.rooms.delete(roomId);
  }

  isMember(roomId: string, userId: string): boolean {
    return this.rooms.get(roomId)?.has(userId) ?? false;
  }

  /** `undefined` when the room has no membership record at all (DB fallback). */
  members(roomId: string): string[] | undefined {
    const set = this.rooms.get(roomId);
    return set ? [...set] : undefined;
  }

  clearRoom(roomId: string): void {
    this.rooms.delete(roomId);
  }

  reset(): void {
    this.rooms.clear();
  }
}

export const roomMembers = new RoomMembers();

/**
 * `room:recent:{roomId}` — the newest gift events in a room, newest first.
 *
 * A sorted array with a cap. A `Map` insertion order would be wrong the moment
 * an event arrives with an out-of-order timestamp (a retried publish), and the
 * list is at most 20 entries, so a binary insert is cheaper than a tree.
 */
export class RecentGifts {
  private readonly rooms = new Map<string, Array<{ eventId: string; at: number }>>();
  private readonly maxPerRoom: number;

  constructor(maxPerRoom = 20) {
    this.maxPerRoom = maxPerRoom;
  }

  add(roomId: string, eventId: string, at: number): void {
    let list = this.rooms.get(roomId);
    if (!list) {
      list = [];
      this.rooms.set(roomId, list);
    }
    // Drop a duplicate of the same event (a republish from reconciliation).
    const existing = list.findIndex((entry) => entry.eventId === eventId);
    if (existing >= 0) list.splice(existing, 1);
    let index = list.length;
    while (index > 0 && list[index - 1]!.at < at) index -= 1;
    list.splice(index, 0, { eventId, at });
    if (list.length > this.maxPerRoom) list.length = this.maxPerRoom;
  }

  list(roomId: string, limit = this.maxPerRoom): string[] {
    const list = this.rooms.get(roomId);
    if (!list) return [];
    return list.slice(0, limit).map((entry) => entry.eventId);
  }

  clearRoom(roomId: string): void {
    this.rooms.delete(roomId);
  }

  reset(): void {
    this.rooms.clear();
  }
}

export const recentGifts = new RecentGifts();

/**
 * `combo:{eventId}` with a seen-set — the idempotent combo increment.
 *
 * The counter is keyed by the *event* id, not the (sender, gift) pair, because
 * an event is the unit the client is told about: replaying the same event must
 * not increment twice, and two different events in the same combo must both
 * count. `firstTime` returning false is what turns a replay into a no-op.
 */
export class ComboCounter {
  private readonly counters = new Map<string, { count: number; seen: Set<string> }>();

  /** Increments once per `eventId`; returns the count after the call. */
  bump(eventId: string, roomKey: string): number {
    let entry = this.counters.get(roomKey);
    if (!entry) {
      entry = { count: 0, seen: new Set() };
      this.counters.set(roomKey, entry);
    }
    if (entry.seen.has(eventId)) return entry.count;
    entry.seen.add(eventId);
    entry.count += 1;
    return entry.count;
  }

  /** `false` when this event was already counted (a replay). */
  firstTime(eventId: string, roomKey: string): boolean {
    const entry = this.counters.get(roomKey);
    if (!entry) return true;
    return !entry.seen.has(eventId);
  }

  countFor(roomKey: string): number {
    return this.counters.get(roomKey)?.count ?? 0;
  }

  reset(): void {
    this.counters.clear();
  }
}

export const combos = new ComboCounter();

/** Test seam: wipe every in-memory pipeline structure. */
export function resetGiftPipelineStores(): void {
  ttlStore.clear();
  roomMembers.reset();
  recentGifts.reset();
  combos.reset();
}
