/** Seats: atomic 1 DJ + 3..8 guest seat state machine with monotonic seat_version (v7.2). */
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, conflict, forbidden, notFound } from '../lib/errors.ts';
import {
  flag,
  loadSeatDtos,
  loadUserPublic,
  mapSeat,
  type SeatDto,
  type SeatRow,
  type UserRow,
} from '../lib/shapes.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { cancelSeatDisconnectGrace, presence } from '../realtime/presence.ts';
import { actorOf, createNotification } from './notifications.ts';
import { canInviteToMic } from './privacy.ts';
import { isListenOnly } from './moderation.ts';
import { isAdmin } from '../lib/roles.ts';
import { updateLiveKitParticipantPermission } from './livekit.ts';
import { assertDecree147ForCoreUgc } from './v6SuperApp.ts';
import {
  ROOM_SEAT_COUNT,
  assertCanTargetModeration,
  assertRoomLive,
  canModerateRoom,
  emitRtcPeers,
  emitSeatUpdate,
  getRoomRowOrThrow,
} from './rooms.ts';

export const DEFAULT_SEAT_INVITE_TTL_MS = 60_000;

export function getSeatInviteTtlMs(): number {
  const raw = process.env.SEAT_INVITE_TTL_MS;
  if (raw !== undefined && raw.trim() !== '') {
    const parsed = Number(raw);
    if (Number.isFinite(parsed) && parsed > 0) return Math.floor(parsed);
  }
  return DEFAULT_SEAT_INVITE_TTL_MS;
}

function validateSeatIndex(raw: number | string, maxSeats = ROOM_SEAT_COUNT): number {
  const index = Number(raw);
  if (!Number.isInteger(index) || index < 0 || index >= maxSeats) {
    throw badRequest(`Ghế phải là số nguyên từ 0 đến ${maxSeats - 1}`);
  }
  return index;
}

async function resolveRoomMaxSeats(db: Db, roomId: string): Promise<number> {
  const row = await db.one<{ c: number }>('SELECT COUNT(1) AS c FROM seats WHERE room_id = ?', [roomId]);
  const existing = Number(row?.c ?? 0);
  return existing > ROOM_SEAT_COUNT ? existing : ROOM_SEAT_COUNT;
}

async function findSeat(db: Db, roomId: string, index: number): Promise<SeatRow | null> {
  return db.one<SeatRow>('SELECT * FROM seats WHERE room_id = ? AND seat_index = ?', [roomId, index]);
}

async function bumpSeatVersion(tx: Db, roomId: string): Promise<number> {
  await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
  const vRow = await tx.one<{ seat_version: number }>('SELECT seat_version FROM rooms WHERE id = ?', [roomId]);
  return Number(vRow?.seat_version ?? 1);
}

async function writeSeat(
  db: Db,
  roomId: string,
  index: number,
  state: 'empty' | 'requested' | 'occupied',
  userId: string | null,
  micMuted = 0,
  opts: { clearHeartbeat?: boolean; stampHeartbeat?: boolean; resetHostMute?: boolean } = {},
): Promise<void> {
  const now = nowMs();
  const existing = await findSeat(db, roomId, index);
  const stampHb = opts.stampHeartbeat ?? false;
  const clearHb = !stampHb && (opts.clearHeartbeat ?? state !== 'occupied');
  const resetHost = opts.resetHostMute ?? state !== 'occupied';
  if (existing) {
    if (stampHb && resetHost) {
      await db.run(
        'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, host_muted = 0, last_heartbeat_at = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [state, userId, micMuted, now, now, roomId, index],
      );
    } else if (stampHb) {
      await db.run(
        'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, last_heartbeat_at = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [state, userId, micMuted, now, now, roomId, index],
      );
    } else if (clearHb && resetHost) {
      await db.run(
        'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [state, userId, micMuted, now, roomId, index],
      );
    } else if (clearHb) {
      await db.run(
        'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [state, userId, micMuted, now, roomId, index],
      );
    } else if (resetHost) {
      await db.run(
        'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, host_muted = 0, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [state, userId, micMuted, now, roomId, index],
      );
    } else {
      await db.run(
        'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [state, userId, micMuted, now, roomId, index],
      );
    }
  } else {
    await db.run(
      'INSERT INTO seats (room_id, seat_index, state, user_id, mic_muted, host_muted, last_heartbeat_at, updated_at) VALUES (?, ?, ?, ?, ?, 0, ?, ?)',
      [roomId, index, state, userId, micMuted, stampHb ? now : null, now],
    );
  }
}

async function assertNotBannedFromRoom(db: Db, roomId: string, userId: string): Promise<void> {
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, userId]);
  if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
}

export async function requestSeat(
  db: Db,
  roomId: string,
  user: UserRow,
  rawIndex: number | string,
  cfg?: Config,
): Promise<{ seat: SeatDto; seatVersion: number }> {
  await assertDecree147ForCoreUgc(db, user.id, cfg);
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));

  const { row, seatVersion } = await db.tx(async (tx) => {
    const room = await getRoomRowOrThrow(tx, roomId);
    assertRoomLive(room);
    if ((await isListenOnly(tx, roomId)) && user.id !== room.dj_id && !isAdmin(user)) {
      throw forbidden('Phòng đang ở chế độ chỉ nghe, không thể xin lên mic', 'LISTEN_ONLY');
    }
    await assertNotBannedFromRoom(tx, roomId, user.id);

    const seat = await findSeat(tx, roomId, index);
    if (flag(seat?.seat_locked)) {
      throw forbidden('Ghế này đang bị DJ khóa', 'SEAT_LOCKED');
    }

    // Enforce at most ONE pending request per user per room (and block if already seated).
    const existingForUser = await tx.one<SeatRow>(
      "SELECT * FROM seats WHERE room_id = ? AND user_id = ? AND state IN ('occupied', 'requested')",
      [roomId, user.id],
    );
    if (existingForUser?.state === 'occupied') {
      throw conflict('Bạn đang ngồi trên ghế rồi');
    }
    if (existingForUser?.state === 'requested' && Number(existingForUser.seat_index) !== index) {
      throw conflict('Bạn đã gửi yêu cầu lên một ghế khác trong phòng này');
    }

    if (seat?.state === 'occupied') throw conflict('Ghế đã có người ngồi');
    if (seat?.state === 'requested' && seat.user_id !== user.id) throw conflict('Ghế đang được người khác yêu cầu');

    await writeSeat(tx, roomId, index, 'requested', user.id, 0);
    const nextVersion = await bumpSeatVersion(tx, roomId);
    return { row: room, seatVersion: nextVersion };
  }, { immediate: true });

  const seats = await emitSeatUpdate(db, roomId, 'request', user.id, null, index);
  const publicUser = await loadUserPublic(db, user.id);
  emitUser(row.dj_id, 'seat:requested', { roomId, seatIndex: index, user: publicUser });
  // Also push seat:requested to room managers so they can approve requests too.
  const managers = await db
    .all<{ user_id: string }>('SELECT user_id FROM room_managers WHERE room_id = ?', [roomId])
    .catch(() => []);
  for (const mgr of managers) {
    if (mgr.user_id !== row.dj_id) {
      emitUser(mgr.user_id, 'seat:requested', { roomId, seatIndex: index, user: publicUser });
    }
  }
  // DJ also gets a persistent notification row (bell) for the seat request.
  await createNotification(db, {
    userId: row.dj_id,
    type: 'seat_request',
    title: `${actorOf(user).displayName} muốn lên ghế ${index + 1}`,
    body: row.title,
    data: { roomId, seatIndex: index, roomTitle: row.title },
    actor: actorOf(user),
  });
  return { seat: seats[index], seatVersion };
}

export async function inviteSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  userId: string,
): Promise<{ ok: true; expiresAtMs: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const now = nowMs();
  const expiresAtMs = now + getSeatInviteTtlMs();

  await db.tx(async (tx) => {
    const row = await getRoomRowOrThrow(tx, roomId);
    assertRoomLive(row);
    if (!(await canModerateRoom(tx, row, actor))) {
      throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể mời ngồi ghế');
    }
    const target = await tx.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
    if (!target) throw notFound('Không tìm thấy người dùng');
    if (target.id === row.dj_id) throw badRequest('DJ không cần ngồi ghế');
    if (flag(target.is_banned)) throw forbidden('Người dùng này đã bị khóa');
    await assertNotBannedFromRoom(tx, roomId, userId);
    if (!(await canInviteToMic(tx, actor, target.id))) {
      throw forbidden('Người dùng này đã giới hạn ai được mời lên mic', 'MIC_INVITE_BLOCKED');
    }
    // When live sockets are active in the room, require invitee presence;
    // REST-only test flows without sockets stay permitted if room is live & not banned.
    if (presence.activeSocketCount(roomId) > 0 && !presence.isPresent(roomId, userId)) {
      throw badRequest('Người dùng hiện không có mặt trong phòng');
    }
    const seat = await findSeat(tx, roomId, index);
    if (flag(seat?.seat_locked)) {
      throw forbidden('Ghế này đang bị khóa', 'SEAT_LOCKED');
    }
    if (seat?.state === 'occupied') throw conflict('Ghế đã có người ngồi');
    if (seat?.state === 'requested' && seat.user_id !== userId) {
      throw conflict('Ghế đang được người khác yêu cầu');
    }
    await tx.run(
      `INSERT INTO seat_invites (room_id, seat_index, user_id, invited_by, created_at, expires_at)
       VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT (room_id, seat_index, user_id) DO UPDATE SET
         invited_by = excluded.invited_by,
         created_at = excluded.created_at,
         expires_at = excluded.expires_at`,
      [roomId, index, userId, actor.id, now, expiresAtMs],
    );
    await bumpSeatVersion(tx, roomId);
  }, { immediate: true });

  const by = await loadUserPublic(db, actor.id);
  emitUser(userId, 'seat:invited', { roomId, seatIndex: index, by, expiresAtMs });
  return { ok: true, expiresAtMs };
}

export async function acceptSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  requestedUserId?: string | null,
  cfg?: Config,
): Promise<{ seats: SeatDto[]; seatVersion: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));

  // Verify authorization & Decree 147 before entering the write transaction so
  // unauthorized callers receive 403 FORBIDDEN rather than a target compliance error.
  const preRoom = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(preRoom);
  if (requestedUserId) {
    if (!(await canModerateRoom(db, preRoom, actor))) {
      throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể chấp nhận yêu cầu ngồi ghế');
    }
    await assertDecree147ForCoreUgc(db, requestedUserId, cfg);
  } else {
    if (preRoom.dj_id === actor.id) throw badRequest('DJ cần truyền userId để chấp nhận yêu cầu ngồi ghế');
    await assertDecree147ForCoreUgc(db, actor.id, cfg);
  }

  const { seatedUserId, seatVersion } = await db.tx(async (tx) => {
    const now = nowMs();
    const row = await getRoomRowOrThrow(tx, roomId);
    assertRoomLive(row);
    const seat = await findSeat(tx, roomId, index);
    if (flag(seat?.seat_locked)) {
      throw forbidden('Ghế này đang bị khóa', 'SEAT_LOCKED');
    }

    let guestId: string;
    if (requestedUserId) {
      if (!(await canModerateRoom(tx, row, actor))) {
        throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể chấp nhận yêu cầu ngồi ghế');
      }
      const target = await tx.one<UserRow>('SELECT * FROM users WHERE id = ?', [requestedUserId]);
      if (!target) throw notFound('Không tìm thấy người dùng');
      if (seat?.state === 'occupied') throw conflict('Ghế đã có người ngồi');
      if (seat?.state === 'requested' && seat.user_id !== requestedUserId) {
        throw conflict('Ghế đang được người khác yêu cầu');
      }
      const isDirectRequest = seat?.state === 'requested' && seat.user_id === requestedUserId;
      let queueEntryId: string | null = null;
      if (!isDirectRequest) {
        const seatIsFree = (!seat || seat.state === 'empty') && !flag(seat?.seat_locked);
        if (seatIsFree) {
          const queued = await tx.one<{ id: string }>(
            "SELECT id FROM room_queue WHERE room_id = ? AND user_id = ? AND status IN ('waiting', 'approved') LIMIT 1",
            [roomId, requestedUserId],
          );
          if (queued) queueEntryId = queued.id;
        }
      }
      if (!isDirectRequest && !queueEntryId) {
        throw conflict('Không có yêu cầu ngồi ghế này');
      }
      await assertNotBannedFromRoom(tx, roomId, requestedUserId);
      // Vacate any other occupied/requested seat held by this user in this room to prevent duplicates.
      await tx.run(
        "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND user_id = ? AND seat_index != ? AND state IN ('occupied', 'requested')",
        [now, roomId, requestedUserId, index],
      );
      await writeSeat(tx, roomId, index, 'occupied', requestedUserId, 0, { stampHeartbeat: true, resetHostMute: true });
      if (queueEntryId) {
        await tx.run(
          "UPDATE room_queue SET status = 'approved', seat_index = ?, updated_at = ? WHERE id = ?",
          [index, now, queueEntryId],
        );
      }
      guestId = requestedUserId;
    } else {
      if (row.dj_id === actor.id) throw badRequest('DJ cần truyền userId để chấp nhận yêu cầu ngồi ghế');
      const invite = await tx.one<{ expires_at: number | null }>(
        'SELECT expires_at FROM seat_invites WHERE room_id = ? AND seat_index = ? AND user_id = ?',
        [roomId, index, actor.id],
      );
      if (!invite) throw forbidden('Bạn chưa được mời ngồi ghế này');
      if (invite.expires_at !== null && Number(invite.expires_at) < now) {
        await tx.run('DELETE FROM seat_invites WHERE room_id = ? AND seat_index = ? AND user_id = ?', [
          roomId,
          index,
          actor.id,
        ]);
        throw conflict('Lời mời lên ghế đã hết hạn', 'INVITE_EXPIRED');
      }
      if (seat?.state === 'occupied' && seat.user_id !== actor.id) throw conflict('Ghế đã có người ngồi');
      if (seat?.state === 'requested' && seat.user_id !== actor.id) {
        throw conflict('Ghế đang được người khác yêu cầu');
      }
      await assertNotBannedFromRoom(tx, roomId, actor.id);
      await tx.run(
        "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND user_id = ? AND seat_index != ? AND state IN ('occupied', 'requested')",
        [now, roomId, actor.id, index],
      );
      await writeSeat(tx, roomId, index, 'occupied', actor.id, 0, { stampHeartbeat: true, resetHostMute: true });
      await tx.run('DELETE FROM seat_invites WHERE room_id = ? AND seat_index = ? AND user_id = ?', [
        roomId,
        index,
        actor.id,
      ]);
      guestId = actor.id;
    }

    const nextVersion = await bumpSeatVersion(tx, roomId);
    return { seatedUserId: guestId, seatVersion: nextVersion };
  }, { immediate: true });

  cancelSeatDisconnectGrace(roomId, seatedUserId);
  await updateLiveKitParticipantPermission(roomId, seatedUserId, true);
  const seats = await emitSeatUpdate(db, roomId, 'accept', seatedUserId, null, index);
  await emitRtcPeers(db, roomId);
  return { seats, seatVersion };
}

export async function leaveSeat(
  db: Db,
  roomId: string,
  user: UserRow,
  rawIndex: number | string,
): Promise<{ seats: SeatDto[]; seatVersion?: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const result = await db.tx(async (tx) => {
    await getRoomRowOrThrow(tx, roomId);
    const seat = await findSeat(tx, roomId, index);
    if (!seat || seat.user_id !== user.id || seat.state !== 'occupied') {
      return { changed: false, seatVersion: undefined as number | undefined };
    }
    await writeSeat(tx, roomId, index, 'empty', null, 0);
    await tx.run(
      "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status = 'approved'",
      [nowMs(), roomId, user.id],
    );
    const seatVersion = await bumpSeatVersion(tx, roomId);
    return { changed: true, seatVersion };
  }, { immediate: true });

  if (!result.changed) {
    return { seats: await loadSeatDtos(db, roomId) };
  }
  cancelSeatDisconnectGrace(roomId, user.id);
  presence.setLiveMic(roomId, user.id, false);
  await updateLiveKitParticipantPermission(roomId, user.id, false);
  const seats = await emitSeatUpdate(db, roomId, 'leave', user.id, null, index);
  await emitRtcPeers(db, roomId);
  return { seats, seatVersion: result.seatVersion };
}

export async function removeSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
): Promise<{ seats: SeatDto[]; seatVersion?: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const result = await db.tx(async (tx) => {
    const row = await getRoomRowOrThrow(tx, roomId);
    if (!(await canModerateRoom(tx, row, actor))) {
      throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể gỡ người khỏi ghế');
    }
    const seat = await findSeat(tx, roomId, index);
    const removedUserId = seat?.user_id ?? null;
    const prevState = seat?.state ?? 'empty';
    // Removing an already-empty seat is a clean no-op: never emit a false "DJ đã rời ghế" toast.
    if (!seat || prevState === 'empty' || !removedUserId) {
      return { changed: false, removedUserId: null as string | null, prevState, seatVersion: undefined as number | undefined };
    }
    await assertCanTargetModeration(tx, row, actor, removedUserId);
    await writeSeat(tx, roomId, index, 'empty', null, 0);
    await tx.run(
      "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status = 'approved'",
      [nowMs(), roomId, removedUserId],
    );
    const seatVersion = await bumpSeatVersion(tx, roomId);
    return { changed: true, removedUserId, prevState, seatVersion };
  }, { immediate: true });

  if (!result.changed) {
    return { seats: await loadSeatDtos(db, roomId) };
  }
  if (result.removedUserId) {
    cancelSeatDisconnectGrace(roomId, result.removedUserId);
    presence.setLiveMic(roomId, result.removedUserId, false);
    if (result.prevState === 'occupied') {
      await updateLiveKitParticipantPermission(roomId, result.removedUserId, false);
    }
  }
  // Declining a pending request uses 'cancel' so it doesn't announce "X đã rời ghế".
  const reason = result.prevState === 'occupied' ? 'remove' : 'cancel';
  const seats = await emitSeatUpdate(db, roomId, reason, result.removedUserId, null, index);
  if (result.removedUserId && result.prevState === 'occupied') {
    emitUser(result.removedUserId, 'seat:removed', {
      roomId,
      seatIndex: index,
      by: { id: actor.id, username: actor.username },
    });
  }
  await emitRtcPeers(db, roomId);
  return { seats, seatVersion: result.seatVersion };
}

export async function setSeatMic(
  db: Db,
  roomId: string,
  user: UserRow,
  rawIndex: number | string,
  muted: boolean,
): Promise<{ seat: SeatDto; seatVersion: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const seatVersion = await db.tx(async (tx) => {
    await getRoomRowOrThrow(tx, roomId);
    const seat = await findSeat(tx, roomId, index);
    if (!seat || seat.state !== 'occupied' || seat.user_id !== user.id) {
      throw forbidden('Bạn không ngồi ở ghế này');
    }
    if (!muted && flag(seat.host_muted)) {
      throw forbidden('DJ đang tạm khóa micro ghế này', 'HOST_MUTED');
    }
    await writeSeat(tx, roomId, index, 'occupied', user.id, muted ? 1 : 0, {
      clearHeartbeat: false,
      resetHostMute: false,
    });
    return bumpSeatVersion(tx, roomId);
  }, { immediate: true });

  presence.setLiveMic(roomId, user.id, !muted, !muted);
  const seats = await emitSeatUpdate(db, roomId, 'mic', user.id, null, index);
  await emitRtcPeers(db, roomId);
  return { seat: seats[index], seatVersion };
}

export async function setSeatLock(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  locked: boolean,
): Promise<{ seats: SeatDto[]; seatVersion: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const seatVersion = await db.tx(async (tx) => {
    const row = await getRoomRowOrThrow(tx, roomId);
    assertRoomLive(row);
    if (!(await canModerateRoom(tx, row, actor))) {
      throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể khóa hoặc mở khóa ghế');
    }
    const now = nowMs();
    const seat = await findSeat(tx, roomId, index);
    if (seat) {
      // Locking an empty/requested seat clears any pending request; occupied seat stays occupied until removed.
      const nextState = locked && seat.state === 'requested' ? 'empty' : seat.state;
      const nextUser = locked && seat.state === 'requested' ? null : seat.user_id;
      await tx.run(
        'UPDATE seats SET seat_locked = ?, state = ?, user_id = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
        [locked ? 1 : 0, nextState, nextUser, now, roomId, index],
      );
    } else {
      await tx.run(
        "INSERT INTO seats (room_id, seat_index, state, user_id, mic_muted, seat_locked, updated_at) VALUES (?, ?, 'empty', NULL, 0, ?, ?)",
        [roomId, index, locked ? 1 : 0, now],
      );
    }
    return bumpSeatVersion(tx, roomId);
  }, { immediate: true });

  const seats = await emitSeatUpdate(db, roomId, locked ? 'lock' : 'unlock', actor.id, null, index);
  return { seats, seatVersion };
}

export async function setSeatHostMute(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  muted: boolean,
): Promise<{ seats: SeatDto[]; seatVersion: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const { targetUserId, seatVersion } = await db.tx(async (tx) => {
    const row = await getRoomRowOrThrow(tx, roomId);
    assertRoomLive(row);
    if (!(await canModerateRoom(tx, row, actor))) {
      throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể điều khiển micro khách mời');
    }
    const seat = await findSeat(tx, roomId, index);
    if (!seat || seat.state !== 'occupied' || !seat.user_id) {
      throw badRequest('Ghế này hiện chưa có khách ngồi');
    }
    await assertCanTargetModeration(tx, row, actor, seat.user_id);
    const now = nowMs();
    await tx.run(
      'UPDATE seats SET host_muted = ?, mic_muted = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
      [muted ? 1 : 0, muted ? 1 : seat.mic_muted, now, roomId, index],
    );
    const nextVersion = await bumpSeatVersion(tx, roomId);
    return { targetUserId: seat.user_id, seatVersion: nextVersion };
  }, { immediate: true });

  if (muted) {
    presence.setLiveMic(roomId, targetUserId, false);
  }
  await updateLiveKitParticipantPermission(roomId, targetUserId, !muted);
  const seats = await emitSeatUpdate(db, roomId, muted ? 'host_mute' : 'host_unmute', targetUserId, null, index);
  emitUser(targetUserId, 'seat:host_muted', { roomId, seatIndex: index, muted });
  await emitRtcPeers(db, roomId);
  return { seats, seatVersion };
}

export async function heartbeatSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
): Promise<{ ok: true; ts: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const now = nowMs();
  presence.touch(roomId, actor.id);
  await db.run(
    "UPDATE seats SET last_heartbeat_at = ? WHERE room_id = ? AND seat_index = ? AND user_id = ? AND state = 'occupied'",
    [now, roomId, index, actor.id],
  );
  return { ok: true, ts: now };
}

export function mapSeatSafe(row: SeatRow | null, user = null): SeatDto | null {
  return row ? mapSeat(row, user) : null;
}
