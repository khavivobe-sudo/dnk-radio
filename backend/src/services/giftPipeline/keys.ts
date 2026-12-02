/**
 * Key builders + TTLs for the gift pipeline.
 *
 * The specification this implements is written against Redis and names its keys
 * (`room_users:{roomId}`, `gift:meta:{giftId}`, `idem:{userId}:{key}`, …). This
 * backend has no Redis — four runtime dependencies, and the policy is not to add
 * a fifth — so every one of those structures lives in process memory instead
 * (see `stores.ts`). The *names* are kept identical anyway: any future move to
 * Redis becomes a swap of the store implementation, and a log line that says
 * `idem:u1:abc` means the same thing in both worlds.
 *
 * TTLs are read from the spec and are deliberately conservative where the spec
 * gives a range.
 */

/** `room_users:{roomId}` — who is in the room right now (membership set). */
export function roomUsersKey(roomId: string): string {
  return `room_users:${roomId}`;
}

/** `gift:meta:{giftCode}` — catalog row (price, duration, fullscreen flag). */
export function giftMetaKey(giftCode: string): string {
  return `gift:meta:${giftCode}`;
}

/** `idem:{userId}:{key}` — idempotency state for one client request key. */
export function idemKey(userId: string, key: string): string {
  return `idem:${userId}:${key}`;
}

/** `combo:{eventId}` — dedup set for the idempotent combo increment. */
export function comboKey(eventId: string): string {
  return `combo:${eventId}`;
}

/** `room:recent:{roomId}` — the last N gift events, for the courtyard ticker. */
export function recentGiftsKey(roomId: string): string {
  return `room:recent:${roomId}`;
}

/** `rate:user:{userId}` — 20 gifts/second per sender. */
export function rateUserKey(userId: string): string {
  return `rate:user:${userId}`;
}

/** `rate:fullscreen:{roomId}` — 5 full-screen gifts / 10 s per room. */
export function rateFullscreenKey(roomId: string): string {
  return `rate:fullscreen:${roomId}`;
}

/** Pub/Sub topic a gift is published on (here: the Socket.IO room channel). */
export function giftTopic(roomId: string): string {
  return `gift:${roomId}`;
}

export const TTL = {
  /** Room membership fallback when the in-memory set has no entry. */
  roomUsers: 5_000,
  /** Gift catalog metadata. */
  giftMeta: 10 * 60_000,
  /**
   * A request that passed rate limiting but has not committed yet. Long enough
   * to cover a slow DB transaction, short enough that a crashed process does not
   * wedge a key for a human-noticeable time: after 30 s the key is free again.
   */
  idemProcessing: 30_000,
  /** A committed-but-not-yet-published outbox row: replays 409 until PUBLISHED. */
  idemCommitted: 10 * 60_000,
  /** A finished request. Replays return the stored response verbatim. */
  idemSuccess: 24 * 60 * 60_000,
  /** A failed request. Reproduced (not retried) so a client sees the same error. */
  idemFailed: 60_000,
  /** Combo dedup window. Bounded because the event id is never reused after. */
  comboSeen: 5 * 60_000,
  /** Courtyard "recent gifts" list. */
  recentGifts: 60_000,
} as const;

/** Sliding-window rate limits (spec §BƯỚC 1). */
export const RATE = {
  /** 20 gifts per second per sender. */
  userLimit: 20,
  userWindowMs: 1_000,
  /** 5 full-screen gifts per 10 seconds per room. */
  fullscreenLimit: 5,
  fullscreenWindowMs: 10_000,
} as const;

/** How many gift events `room:recent:{roomId}` keeps. */
export const RECENT_GIFTS_MAX = 20;
