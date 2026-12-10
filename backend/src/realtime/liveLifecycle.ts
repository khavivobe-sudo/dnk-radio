/**
 * Live-room lifecycle registry — the single place that announces a room going
 * on air or off air to **every** connected client.
 *
 * ## The bug this exists to fix
 *
 * The owner's report was: "khi tôi live xong tôi tắt live nó vẫn hiện, không
 * mất" — a DJ ends the stream and the room is still on screen.
 *
 * The end path was not broken, it was *narrow*. `endRoomInternal()` emitted
 * `room:ended` to the room channel and to each follower's personal channel, plus
 * a `rooms:changed` nudge. That covers a viewer sitting in the room and a
 * follower with the app open, but it does **not** cover:
 *
 *  * somebody whose socket is mid-reconnect and therefore not in the room
 *    channel at that instant;
 *  * a profile screen rendering `user.isLive` from a DTO it fetched a minute ago
 *    — no event tells it the flag is now wrong;
 *  * the mini-player, which is not a screen at all and subscribes to nothing;
 *  * a second device signed into the same account.
 *
 * So each surface invented its own refresh. Some did, most did not. That is why
 * the room "stays" — not because the server lied, but because it never told the
 * clients that did not happen to be in the right channel.
 *
 * ## The contract
 *
 * One broadcast, to every socket, with the room's new state and a server
 * timestamp:
 *
 * ```jsonc
 * // event: live:state
 * {
 *   "roomId": "…", "djId": "…", "isLive": false,
 *   "reason": "dj_ended" | "admin_stop" | "timeout" | "stale" | "started",
 *   "endedAtMs": 1700000000000, "serverTimeMs": 1700000000000
 * }
 * ```
 *
 * `serverTimeMs` is what makes it safe to apply out of order: a client keeps the
 * highest timestamp it has seen per room and ignores anything older, so a
 * delayed or replayed `isLive: true` can never resurrect a room the server has
 * already ended. Without that, a socket that reconnects and replays buffered
 * frames would flicker the room back to life — which is exactly the class of
 * "realtime looks fine but is subtly wrong" bug that is impossible to reproduce
 * by hand.
 *
 * In addition the DJ's identity state is broadcast as `user:live`, because a
 * profile badge is keyed by *user*, not by room.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';
import { emitBroadcast, emitRoom, emitUser, roomChannel, userChannel } from './broadcast.ts';
import { getIo } from './io.ts';

/** Why a room changed state. Used by the client for the right toast wording. */
export type LiveStateReason = 'started' | 'dj_ended' | 'admin_stop' | 'timeout' | 'stale';

export interface LiveStatePayload {
  roomId: string;
  djId: string;
  isLive: boolean;
  reason: LiveStateReason;
  endedAtMs: number | null;
  serverTimeMs: number;
}

/**
 * In-memory mirror of rooms this process believes are on air.
 *
 * It exists so a hot path (a profile DTO, a lobby row) can ask "is this room
 * live *right now*" without a database round-trip. It is deliberately a cache
 * and never the source of truth: the `rooms` table is. A process restart empties
 * it and the next read re-primes from the database, which is why nothing here is
 * ever allowed to make a decision a restart would change.
 */
const liveRoomIds = new Set<string>();

export function markRoomLive(roomId: string): void {
  liveRoomIds.add(roomId);
}

export function markRoomEnded(roomId: string): void {
  liveRoomIds.delete(roomId);
}

export function isRoomMarkedLive(roomId: string): boolean {
  return liveRoomIds.has(roomId);
}

/** Room ids this process currently believes are on air (diagnostics only). */
export function markedLiveRoomIds(): string[] {
  return [...liveRoomIds];
}

/**
 * Rooms this process has already announced as ended.
 *
 * A DTO read (`userStats`) queries the `rooms` table and the mirror separately,
 * so in the window between `UPDATE rooms SET status='ended'` and the next read a
 * row can still be observed as `live`. Remembering the ended set closes that
 * race without a second query — and it is exactly the window in which a profile
 * would otherwise still paint the red LIVE badge right after the DJ ended.
 *
 * Bounded by a TTL and by a hard size cap: an unbounded map inside a long-lived
 * process is a slow memory leak, and a room id only needs to be remembered long
 * enough for the lobby to refetch.
 */
const recentEndedRoomIds = new Map<string, number>();
const RECENT_ENDED_TTL_MS = 10 * 60 * 1000;
const RECENT_ENDED_MAX = 5000;

export function rememberRoomEnded(roomId: string): void {
  markRoomEnded(roomId);
  recentEndedRoomIds.set(roomId, nowMs());
  if (recentEndedRoomIds.size > RECENT_ENDED_MAX) {
    const cutoff = nowMs() - RECENT_ENDED_TTL_MS;
    for (const [id, at] of recentEndedRoomIds) {
      if (at < cutoff) recentEndedRoomIds.delete(id);
    }
  }
}

export function forgetRoomEnded(roomId: string): void {
  recentEndedRoomIds.delete(roomId);
}

export function isRoomKnownEnded(roomId: string): boolean {
  const at = recentEndedRoomIds.get(roomId);
  if (at === undefined) return false;
  if (nowMs() - at > RECENT_ENDED_TTL_MS) {
    recentEndedRoomIds.delete(roomId);
    return false;
  }
  return true;
}

/** Clear the mirror — used by tests and by a full shutdown. */
export function resetLiveLifecycle(): void {
  liveRoomIds.clear();
  recentEndedRoomIds.clear();
}

/**
 * The genesis event: a DJ started streaming.
 *
 * Only `live:state` + `rooms:changed` are broadcast globally. The per-follower
 * `room:started` fan-out stays in `rooms.ts` because it also writes notification
 * rows; this function is strictly the "tell everyone the lobby changed" half.
 */
export function emitLiveStarted(payload: {
  roomId: string;
  djId: string;
  dj?: unknown;
  title?: string;
}): void {
  markRoomLive(payload.roomId);
  const serverTimeMs = nowMs();
  const state: LiveStatePayload = {
    roomId: payload.roomId,
    djId: payload.djId,
    isLive: true,
    reason: 'started',
    endedAtMs: null,
    serverTimeMs,
  };
  emitBroadcast('live:state', state);
  emitBroadcast('user:live', {
    userId: payload.djId,
    isLive: true,
    liveRoomId: payload.roomId,
    roomId: payload.roomId,
    serverTimeMs,
  });
  emitBroadcast('rooms:changed', { roomId: payload.roomId, reason: 'started', serverTimeMs });
}

/**
 * The terminal event: a room stopped being on air, for any reason.
 *
 * Emits the global trio (`live:state`, `user:live`, `rooms:changed`) plus the two
 * targeted events the existing UI already understands (`room:ended` on the room
 * channel so an in-room viewer sees the recap, and `room:ended` on the DJ's
 * personal channel so their own device closes the host screen even if it is not
 * currently in the room channel).
 *
 * Deliberately does **not** touch the database: the caller owns the transaction
 * and calls this only after the row is already `ended`. That ordering matters —
 * a client that reacts by refetching must never see the room still `live`.
 */
export function emitLiveEnded(payload: {
  roomId: string;
  djId: string;
  djName?: string | null;
  title?: string | null;
  reason: LiveStateReason;
  endedAtMs?: number | null;
  message?: string;
  stoppedByAdmin?: boolean;
}): LiveStatePayload {
  markRoomEnded(payload.roomId);
  const serverTimeMs = nowMs();
  const endedAtMs = payload.endedAtMs ?? serverTimeMs;
  const state: LiveStatePayload = {
    roomId: payload.roomId,
    djId: payload.djId,
    isLive: false,
    reason: payload.reason,
    endedAtMs,
    serverTimeMs,
  };

  // 1. Targeted `room:ended` FIRST so viewers currently inside the room immediately
  // receive the rich DJ-closed notification (djName, title, reason, message) before
  // global `live:state` listeners update lobby lists or collapsed mini-players.
  const endedPayload = {
    roomId: payload.roomId,
    djId: payload.djId,
    djName: payload.djName ?? null,
    title: payload.title ?? null,
    reason: payload.reason,
    stoppedByAdmin: payload.stoppedByAdmin ?? payload.reason === 'admin_stop',
    message: payload.message ?? null,
    endedAtMs,
    serverTimeMs,
  };
  emitRoom(payload.roomId, 'room:ended', endedPayload);
  emitUser(payload.djId, 'room:ended', endedPayload);

  // 2. Global: every socket in the app, regardless of channel membership.
  emitBroadcast('live:state', state);
  // 3. Identity: a profile badge is keyed by user, not by room.
  emitBroadcast('user:live', {
    userId: payload.djId,
    isLive: false,
    liveRoomId: null,
    roomId: payload.roomId,
    serverTimeMs,
  });
  // 4. Lobby: "the list you are staring at is stale".
  emitBroadcast('rooms:changed', { roomId: payload.roomId, reason: 'ended', serverTimeMs });

  return state;
}

/**
 * A DJ's transport died but the room is not formally over yet.
 *
 * This is the *soft* transition: the room is hidden from every list immediately
 * (its heartbeat is backdated), but the row stays `live` for the grace window so
 * a phone switching Wi-Fi → 4G does not lose the session. Clients are told
 * `isLive: false` with reason `stale` and will un-hide it if the DJ comes back
 * and a fresh `live:state: true` arrives — the monotonic timestamp makes that
 * safe.
 */
export function emitLiveStale(payload: { roomId: string; djId: string }): void {
  const serverTimeMs = nowMs();
  emitBroadcast('live:state', {
    roomId: payload.roomId,
    djId: payload.djId,
    isLive: false,
    reason: 'stale',
    endedAtMs: null,
    serverTimeMs,
  } satisfies LiveStatePayload);
  emitBroadcast('rooms:changed', { roomId: payload.roomId, reason: 'stale', serverTimeMs });
}

/**
 * Force a socket-level correction for one room when the registry and the
 * database disagree (a reaper sweep that ended rows this process never saw go
 * live, for example). Cheap, idempotent, and safe to call from anywhere.
 */
export function reconcileRoomMirror(roomId: string, isLive: boolean): void {
  if (isLive) markRoomLive(roomId);
  else markRoomEnded(roomId);
}

/**
 * Emit `live:state` to every socket and also directly into a room channel, for
 * the case where the Io server was started after the room went live and the
 * room channel has subscribers the global broadcast already covered — this is
 * only used to repair, never on the happy path.
 */
export function replayLiveState(roomId: string, djId: string, isLive: boolean): void {
  try {
    const io = getIo();
    if (!io) return;
    const state: LiveStatePayload = {
      roomId,
      djId,
      isLive,
      reason: isLive ? 'started' : 'stale',
      endedAtMs: isLive ? null : nowMs(),
      serverTimeMs: nowMs(),
    };
    io.to(roomChannel(roomId)).to(userChannel(djId)).emit('live:state', state);
  } catch (error) {
    logger.warn('live_state_replay_failed', { roomId, error: (error as Error).message });
  }
}

/** Best-effort helper for the reaper: read `dj_id` for a set of room ids. */
export async function djIdsForRooms(db: Db, roomIds: string[]): Promise<Map<string, string>> {
  const out = new Map<string, string>();
  if (roomIds.length === 0) return out;
  const placeholders = roomIds.map(() => '?').join(',');
  const rows = await db.all<{ id: string; dj_id: string | null }>(
    `SELECT id, dj_id FROM rooms WHERE id IN (${placeholders})`,
    roomIds,
  );
  for (const row of rows) {
    if (row.dj_id) out.set(row.id, row.dj_id);
  }
  return out;
}
