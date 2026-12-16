/**
 * Room reaper — ends abandoned "ghost" live rooms (v3.4.0).
 *
 * The problem this solves is the one the owner reported: the live list filled up
 * with rooms that were marked `live` but had nobody in them. They appeared when a
 * DJ's app was killed (process death, battery, crash, reinstall) without the
 * normal end-of-room path running, and nothing ever cleaned them up because room
 * presence is in-memory and a restart forgets everyone.
 *
 * The fix is a database heartbeat, not a memory check:
 *
 *  * the DJ writes `rooms.dj_heartbeat_at` on join / rtc announce / mic toggle,
 *    throttled to at most once every 30 s;
 *  * `listRooms` hides rooms whose heartbeat is older than [OFFLINE_AFTER_MS];
 *  * this job ends them for good every minute, and once at boot (the boot sweep
 *    is the important one — it clears the backlog a previous run left behind).
 *
 * Everything is idempotent: ending an already-ended room is a no-op, and running
 * two reapers at once is harmless because the UPDATE is conditional on
 * `status = 'live'`.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';
import { clearRoomBatcher, emitRoom } from '../realtime/broadcast.ts';
import { emitLiveEnded, rememberRoomEnded } from '../realtime/liveLifecycle.ts';
import { cancelSeatDisconnectGrace, presence } from '../realtime/presence.ts';
import { clearEphemeralRoom } from '../services/liveChat.ts';
import { deleteLiveKitRoom, updateLiveKitParticipantPermission } from '../services/livekit.ts';

/** How long a DJ may be silent before the room counts as abandoned. */
export const DJ_OFFLINE_AFTER_MS = 120_000;

/**
 * How long a seated guest's `last_heartbeat_at` may go stale while absent from
 * presence before the seat heartbeat reaper frees the seat.
 */
export const SEAT_HEARTBEAT_STALE_MS = 45_000;

/**
 * Hard cap on how long a single live room may run: 5 hours.
 *
 * Why a cap at all: a room that never ends accumulates chat participants, keeps
 * a TURN allocation alive and (on mobile) keeps the DJ's wakelock on. Radio
 * sessions have a natural length; five hours is generous for a marathon show and
 * short enough that a forgotten room cannot run for days.
 *
 * Enforced in two places so it cannot be dodged:
 *  * the reaper ends any `live` room older than this (server truth), and
 *  * `createRoom`/`joinRoom` surface the remaining time to the client.
 */
export const ROOM_MAX_DURATION_MS = 5 * 60 * 60 * 1000;

/** Reaper period. */
export const REAPER_INTERVAL_MS = 60_000;

interface StaleRoomRow {
  id: string;
  title: string;
  dj_id: string | null;
  dj_display_name?: string | null;
  dj_username?: string | null;
}

/**
 * Ends every live room that has been abandoned. Returns the rooms it ended.
 *
 * Exported separately from the timer so tests (and the boot sweep) can call it
 * directly instead of waiting a minute.
 */
export async function sweepStaleRooms(db: Db): Promise<StaleRoomRow[]> {
  const now = nowMs();
  const heartbeatCutoff = now - DJ_OFFLINE_AFTER_MS;

  // A room is stale when EITHER:
  //  * its DJ has not proven presence for 2 minutes (NULL counts: those rows
  //    predate the heartbeat column and are exactly the abandoned backlog), OR
  //  * it has been on air longer than the hard cap.
  //
  // There used to be a third predicate comparing `started_at` against a
  // 15-minute "idle" cutoff. `started_at` is when the show began, not when it
  // was last active, so that predicate ended **every** room fifteen minutes in
  // regardless of how alive the DJ was — and made the 5-hour cap unreachable.
  // Idleness is already covered: a DJ who stops proving presence stops
  // heartbeating, and the heartbeat cutoff above catches that in two minutes.
  const maxAgeCutoff = now - ROOM_MAX_DURATION_MS;
  const stale = await db.all<StaleRoomRow>(
    `SELECT r.id, r.title, r.dj_id, u.display_name AS dj_display_name, u.username AS dj_username
       FROM rooms r
       LEFT JOIN users u ON u.id = r.dj_id
      WHERE r.status = 'live'
        AND (
          r.dj_heartbeat_at IS NULL
          OR r.dj_heartbeat_at < ?
          OR (r.started_at IS NOT NULL AND r.started_at < ?)
        )`,
    [heartbeatCutoff, maxAgeCutoff],
  );
  if (stale.length === 0) return [];

  for (const room of stale) {
    await db.run(
      "UPDATE rooms SET status = 'ended', ended_at = ?, end_reason = 'timeout' WHERE id = ? AND status = 'live'",
      [now, room.id],
    );
    // Clear seats, invites, room music, presence, ephemeral chat, and micro-batcher state
    // so reaped rooms leak zero DB or RAM state.
    await db
      .run(
        "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ?",
        [now, room.id],
      )
      .catch(() => undefined);
    await db.run('DELETE FROM seat_invites WHERE room_id = ?', [room.id]).catch(() => undefined);
    const musicDel = await db.run('DELETE FROM room_music WHERE room_id = ?', [room.id]).catch(() => ({ changes: 0 }));
    if (musicDel.changes > 0) {
      try {
        emitRoom(room.id, 'room:music_stop', {
          roomId: room.id,
          reason: 'dj_gone',
          byUserId: room.dj_id ?? null,
          serverTimeMs: now,
        });
      } catch {
        // best effort
      }
    }
    presence.clear(room.id);
    void deleteLiveKitRoom(room.id);
    clearEphemeralRoom(room.id);
    clearRoomBatcher(room.id);

    // A room that hit the 5 h cap is a different story from an abandoned one, so
    // log it distinctly — otherwise "my room ended" is impossible to diagnose.
    const ageRow = await db.one<{ started_at: number | null }>(
      'SELECT started_at FROM rooms WHERE id = ?',
      [room.id],
    ).catch(() => null);
    const ageMs = ageRow?.started_at ? now - Number(ageRow.started_at) : 0;
    if (ageMs >= ROOM_MAX_DURATION_MS) {
      logger.info('room_reaper_max_duration', { roomId: room.id, ageHours: +(ageMs / 3600000).toFixed(2) });
    }
  }

  // Tell anyone still listening that the room is over, so their UI closes
  // instead of showing a dead room. Best-effort: no io in tests is fine.
  for (const room of stale) {
    try {
      // One call covers every surface: `live:state` + `user:live` reach every
      // socket (lobby, profile badges, Discover, mini-player) and `room:ended`
      // reaches the room channel. The reaper used to emit only the room-channel
      // event plus a generic `rooms:changed`, which left the DJ's own profile
      // badge and the mini-player still asserting the room was live.
      const djName = (room.dj_display_name ?? room.dj_username ?? '').trim() || undefined;
      emitLiveEnded({
        roomId: room.id,
        djId: room.dj_id ?? '',
        djName,
        title: room.title,
        reason: 'timeout',
        endedAtMs: now,
        message: djName
          ? `Phòng Live của ${djName} đã tự động kết thúc`
          : 'Phòng Live đã tự động kết thúc',
      });
      rememberRoomEnded(room.id);
    } catch {
      // ignore — announcements must never fail the sweep
    }
  }

  logger.info('room_reaper_ended_rooms', {
    count: stale.length,
    rooms: stale.map((room) => room.id),
  });
  await sweepStaleSeats(db).catch(() => 0);
  return stale;
}

/**
 * Seat heartbeat reaper (v7.2): frees occupied seats in live rooms whose
 * `last_heartbeat_at` is set and older than `staleAfterMs` (default 45 s) AND
 * whose occupant is no longer present in `presence`.
 */
export async function sweepStaleSeats(db: Db, staleAfterMs = SEAT_HEARTBEAT_STALE_MS): Promise<number> {
  const now = nowMs();
  const cutoff = now - Math.max(0, staleAfterMs);
  let candidates: Array<{ room_id: string; seat_index: number; user_id: string }> = [];
  try {
    candidates = await db.all<{ room_id: string; seat_index: number; user_id: string }>(
      `SELECT s.room_id, s.seat_index, s.user_id
         FROM seats s
         JOIN rooms r ON r.id = s.room_id
        WHERE r.status = 'live'
          AND s.state = 'occupied'
          AND s.user_id IS NOT NULL
          AND s.last_heartbeat_at IS NOT NULL
          AND s.last_heartbeat_at < ?`,
      [cutoff],
    );
  } catch {
    return 0;
  }
  if (candidates.length === 0) return 0;

  let freed = 0;
  let roomHelpers: {
    emitSeatUpdate: (db: Db, roomId: string, reason: string, actorId: string | null) => Promise<unknown>;
    emitRtcPeers: (db: Db, roomId: string) => Promise<void>;
  } | null = null;

  for (const row of candidates) {
    if (presence.isPresent(row.room_id, row.user_id)) continue;
    const changed = await db.tx(async (tx) => {
      const res = await tx.run(
        `UPDATE seats
            SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ?
          WHERE room_id = ? AND seat_index = ? AND state = 'occupied' AND user_id = ?
            AND last_heartbeat_at IS NOT NULL AND last_heartbeat_at < ?`,
        [now, row.room_id, row.seat_index, row.user_id, cutoff],
      );
      if (res.changes > 0) {
        await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [row.room_id]);
        await tx.run(
          "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status = 'approved'",
          [now, row.room_id, row.user_id],
        );
      }
      return res.changes;
    }, { immediate: true });

    if (changed > 0) {
      freed += 1;
      cancelSeatDisconnectGrace(row.room_id, row.user_id);
      void updateLiveKitParticipantPermission(row.room_id, row.user_id, false);
      try {
        roomHelpers ??= await import('../services/rooms.ts');
        await roomHelpers.emitSeatUpdate(db, row.room_id, 'leave', row.user_id);
        await roomHelpers.emitRtcPeers(db, row.room_id);
      } catch {
        // best effort
      }
    }
  }

  if (freed > 0) {
    logger.info('seat_reaper_freed_seats', { count: freed });
  }
  return freed;
}

let reaperTimer: NodeJS.Timeout | null = null;

/**
 * Start a dedicated interval timer for the sweep.
 *
 * **Superseded by `jobs/scheduler.ts` (v3.9.0).** The runtime now registers the
 * sweep as the `room_reaper` job so it gets the scheduler's overlap guard, timeout
 * and jitter for free. This function is kept only so an out-of-tree caller (or an
 * older bootstrap) keeps working; new code should call `registerJob({ name:
 * 'room_reaper', … })` instead.
 *
 * Skipped entirely under `NODE_ENV=test`: unit tests drive `sweepStaleRooms`
 * directly and a background timer would make their rooms disappear mid-test.
 */
export function startRoomReaper(db: Db): void {
  if (process.env.NODE_ENV === 'test') return;
  if (reaperTimer) return;
  reaperTimer = setInterval(() => {
    void sweepStaleRooms(db).catch((err) => {
      logger.warn('room_reaper_failed', {
        error: err instanceof Error ? err.message : 'unknown',
      });
    });
  }, REAPER_INTERVAL_MS);
  reaperTimer.unref?.();
  logger.info('room_reaper_started', { intervalMs: REAPER_INTERVAL_MS });
}

/** Stops the timer (runtime shutdown / tests). */
export function stopRoomReaper(): void {
  if (!reaperTimer) return;
  clearInterval(reaperTimer);
  reaperTimer = null;
}
