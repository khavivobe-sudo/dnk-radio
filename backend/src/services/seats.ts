/** Seats: up to 3 co-hosts per room (request / invite / accept / leave / remove / mic). */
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
import { presence } from '../realtime/presence.ts';
import { actorOf, createNotification } from './notifications.ts';
import { canInviteToMic } from './privacy.ts';
import { isListenOnly } from './moderation.ts';
import { isAdmin } from '../lib/roles.ts';
import { ROOM_SEAT_COUNT, assertRoomLive, emitRtcPeers, emitSeatUpdate, getRoomRowOrThrow } from './rooms.ts';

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

async function writeSeat(
  db: Db,
  roomId: string,
  index: number,
  state: 'empty' | 'requested' | 'occupied',
  userId: string | null,
  micMuted = 0,
): Promise<void> {
  const now = nowMs();
  const existing = await findSeat(db, roomId, index);
  if (existing) {
    await db.run(
      'UPDATE seats SET state = ?, user_id = ?, mic_muted = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
      [state, userId, micMuted, now, roomId, index],
    );
  } else {
    await db.run('INSERT INTO seats (room_id, seat_index, state, user_id, mic_muted, updated_at) VALUES (?, ?, ?, ?, ?, ?)', [
      roomId,
      index,
      state,
      userId,
      micMuted,
      now,
    ]);
  }
}

async function assertNotBannedFromRoom(db: Db, roomId: string, userId: string): Promise<void> {
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, userId]);
  if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
}

export async function requestSeat(db: Db, roomId: string, user: UserRow, rawIndex: number | string): Promise<{ seat: SeatDto }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const row = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(row);
  if ((await isListenOnly(db, roomId)) && user.id !== row.dj_id && !isAdmin(user)) {
    throw forbidden('Phòng đang ở chế độ chỉ nghe, không thể xin lên mic', 'LISTEN_ONLY');
  }
  await assertNotBannedFromRoom(db, roomId, user.id);
  const seat = await findSeat(db, roomId, index);
  if (flag(seat?.seat_locked)) {
    throw forbidden('Ghế này đang bị DJ khóa', 'SEAT_LOCKED');
  }
  if (seat?.state === 'occupied') throw conflict('Ghế đã có người ngồi');
  if (seat?.state === 'requested' && seat.user_id !== user.id) throw conflict('Ghế đang được người khác yêu cầu');
  await writeSeat(db, roomId, index, 'requested', user.id);
  const seats = await emitSeatUpdate(db, roomId, 'request', user.id);
  const publicUser = await loadUserPublic(db, user.id);
  emitUser(row.dj_id, 'seat:requested', { roomId, seatIndex: index, user: publicUser });
  // DJ also gets a persistent notification row (bell) for the seat request.
  await createNotification(db, {
    userId: row.dj_id,
    type: 'seat_request',
    title: `${actorOf(user).displayName} muốn lên ghế ${index + 1}`,
    body: row.title,
    data: { roomId, seatIndex: index, roomTitle: row.title },
    actor: actorOf(user),
  });
  return { seat: seats[index] };
}

export async function inviteSeat(
  db: Db,
  roomId: string,
  dj: UserRow,
  rawIndex: number | string,
  userId: string,
): Promise<{ ok: true }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const row = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(row);
  if (row.dj_id !== dj.id) throw forbidden('Chỉ DJ mới có thể mời ngồi ghế');
  const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  if (target.id === dj.id) throw badRequest('DJ không cần ngồi ghế');
  if (flag(target.is_banned)) throw forbidden('Người dùng này đã bị khóa');
  await assertNotBannedFromRoom(db, roomId, userId);
  if (!(await canInviteToMic(db, dj, target.id))) {
    throw forbidden('Người dùng này đã giới hạn ai được mời lên mic', 'MIC_INVITE_BLOCKED');
  }
  const seat = await findSeat(db, roomId, index);
  if (seat?.state === 'occupied') throw conflict('Ghế đã có người ngồi');
  await db.run(
    'INSERT INTO seat_invites (room_id, seat_index, user_id, invited_by, created_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT (room_id, seat_index, user_id) DO NOTHING',
    [roomId, index, userId, dj.id, nowMs()],
  );
  const by = await loadUserPublic(db, dj.id);
  emitUser(userId, 'seat:invited', { roomId, seatIndex: index, by });
  return { ok: true };
}

export async function acceptSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  requestedUserId?: string | null,
): Promise<{ seats: SeatDto[] }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const row = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(row);
  const seat = await findSeat(db, roomId, index);

  let seatedUserId: string;
  if (requestedUserId) {
    if (row.dj_id !== actor.id) throw forbidden('Chỉ DJ mới có thể chấp nhận yêu cầu ngồi ghế');
    const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [requestedUserId]);
    if (!target) throw notFound('Không tìm thấy người dùng');
    const isDirectRequest = seat?.state === 'requested' && seat.user_id === requestedUserId;
    let queueEntryId: string | null = null;
    if (!isDirectRequest) {
      const seatIsFree = (!seat || seat.state === 'empty') && !flag(seat?.seat_locked);
      if (seatIsFree) {
        const queued = await db.one<{ id: string }>(
          "SELECT id FROM room_queue WHERE room_id = ? AND user_id = ? AND status IN ('waiting', 'approved') LIMIT 1",
          [roomId, requestedUserId],
        );
        if (queued) queueEntryId = queued.id;
      }
    }
    if (!isDirectRequest && !queueEntryId) {
      throw conflict('Không có yêu cầu ngồi ghế này');
    }
    await assertNotBannedFromRoom(db, roomId, requestedUserId);
    // If the guest already occupies another seat in this room, vacate it first to prevent duplicate seating.
    await db.run(
      "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, updated_at = ? WHERE room_id = ? AND user_id = ? AND seat_index != ? AND state = 'occupied'",
      [nowMs(), roomId, requestedUserId, index],
    );
    await writeSeat(db, roomId, index, 'occupied', requestedUserId, 0);
    if (queueEntryId) {
      await db.run(
        "UPDATE room_queue SET status = 'approved', seat_index = ?, updated_at = ? WHERE id = ?",
        [index, nowMs(), queueEntryId],
      );
    }
    seatedUserId = requestedUserId;
  } else {
    if (row.dj_id === actor.id) throw badRequest('DJ cần truyền userId để chấp nhận yêu cầu ngồi ghế');
    const invite = await db.one(
      'SELECT 1 AS x FROM seat_invites WHERE room_id = ? AND seat_index = ? AND user_id = ?',
      [roomId, index, actor.id],
    );
    if (!invite) throw forbidden('Bạn chưa được mời ngồi ghế này');
    if (seat?.state === 'occupied' && seat.user_id !== actor.id) throw conflict('Ghế đã có người ngồi');
    await assertNotBannedFromRoom(db, roomId, actor.id);
    await db.run(
      "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, updated_at = ? WHERE room_id = ? AND user_id = ? AND seat_index != ? AND state = 'occupied'",
      [nowMs(), roomId, actor.id, index],
    );
    await writeSeat(db, roomId, index, 'occupied', actor.id, 0);
    await db.run('DELETE FROM seat_invites WHERE room_id = ? AND seat_index = ? AND user_id = ?', [roomId, index, actor.id]);
    seatedUserId = actor.id;
  }
  const seats = await emitSeatUpdate(db, roomId, 'accept', seatedUserId);
  await emitRtcPeers(db, roomId);
  return { seats };
}

export async function leaveSeat(
  db: Db,
  roomId: string,
  user: UserRow,
  rawIndex: number | string,
): Promise<{ seats: SeatDto[] }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  await getRoomRowOrThrow(db, roomId);
  const seat = await findSeat(db, roomId, index);
  if (!seat || seat.user_id !== user.id || seat.state !== 'occupied') {
    return { seats: await loadSeatDtos(db, roomId) };
  }
  await writeSeat(db, roomId, index, 'empty', null, 0);
  presence.setLiveMic(roomId, user.id, false);
  await db.run(
    "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status = 'approved'",
    [nowMs(), roomId, user.id],
  );
  const seats = await emitSeatUpdate(db, roomId, 'leave', user.id);
  await emitRtcPeers(db, roomId);
  return { seats };
}

export async function removeSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
): Promise<{ seats: SeatDto[] }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const row = await getRoomRowOrThrow(db, roomId);
  if (row.dj_id !== actor.id) throw forbidden('Chỉ DJ mới có thể gỡ người khỏi ghế');
  const seat = await findSeat(db, roomId, index);
  const removedUserId = seat?.user_id ?? null;
  await writeSeat(db, roomId, index, 'empty', null, 0);
  if (removedUserId) {
    presence.setLiveMic(roomId, removedUserId, false);
    await db.run(
      "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status = 'approved'",
      [nowMs(), roomId, removedUserId],
    );
  }
  const seats = await emitSeatUpdate(db, roomId, 'remove', removedUserId ?? actor.id);
  if (removedUserId) emitUser(removedUserId, 'seat:removed', { roomId, seatIndex: index, by: { id: actor.id, username: actor.username } });
  await emitRtcPeers(db, roomId);
  return { seats };
}

export async function setSeatMic(
  db: Db,
  roomId: string,
  user: UserRow,
  rawIndex: number | string,
  muted: boolean,
): Promise<{ seat: SeatDto }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  await getRoomRowOrThrow(db, roomId);
  const seat = await findSeat(db, roomId, index);
  if (!seat || seat.state !== 'occupied' || seat.user_id !== user.id) {
    throw forbidden('Bạn không ngồi ở ghế này');
  }
  if (!muted && flag(seat.host_muted)) {
    throw forbidden('DJ đang tạm khóa micro ghế này', 'HOST_MUTED');
  }
  await writeSeat(db, roomId, index, 'occupied', user.id, muted ? 1 : 0);
  presence.setLiveMic(roomId, user.id, !muted, !muted);
  const seats = await emitSeatUpdate(db, roomId, 'mic', user.id);
  await emitRtcPeers(db, roomId);
  return { seat: seats[index] };
}

export async function setSeatLock(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  locked: boolean,
): Promise<{ seats: SeatDto[]; seatVersion: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const row = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(row);
  if (row.dj_id !== actor.id) throw forbidden('Chỉ DJ mới có thể khóa hoặc mở khóa ghế');
  const now = nowMs();
  const seat = await findSeat(db, roomId, index);
  if (seat) {
    // Locking an empty/requested seat clears any pending request; occupied seat stays occupied until DJ removes them.
    const nextState = locked && seat.state === 'requested' ? 'empty' : seat.state;
    const nextUser = locked && seat.state === 'requested' ? null : seat.user_id;
    await db.run(
      'UPDATE seats SET seat_locked = ?, state = ?, user_id = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
      [locked ? 1 : 0, nextState, nextUser, now, roomId, index],
    );
  } else {
    await db.run(
      "INSERT INTO seats (room_id, seat_index, state, user_id, mic_muted, seat_locked, updated_at) VALUES (?, ?, 'empty', NULL, 0, ?, ?)",
      [roomId, index, locked ? 1 : 0, now],
    );
  }
  await db.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
  const vRow = await db.one<{ seat_version: number }>('SELECT seat_version FROM rooms WHERE id = ?', [roomId]);
  const seats = await emitSeatUpdate(db, roomId, locked ? 'lock' : 'unlock', actor.id);
  return { seats, seatVersion: Number(vRow?.seat_version ?? 1) };
}

export async function setSeatHostMute(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
  muted: boolean,
): Promise<{ seats: SeatDto[]; seatVersion: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const row = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(row);
  if (row.dj_id !== actor.id) throw forbidden('Chỉ DJ mới có thể điều khiển micro khách mời');
  const seat = await findSeat(db, roomId, index);
  if (!seat || seat.state !== 'occupied' || !seat.user_id) {
    throw badRequest('Ghế này hiện chưa có khách ngồi');
  }
  const now = nowMs();
  await db.run(
    'UPDATE seats SET host_muted = ?, mic_muted = ?, updated_at = ? WHERE room_id = ? AND seat_index = ?',
    [muted ? 1 : 0, muted ? 1 : seat.mic_muted, now, roomId, index],
  );
  await db.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
  if (muted) {
    presence.setLiveMic(roomId, seat.user_id, false);
  }
  const vRow = await db.one<{ seat_version: number }>('SELECT seat_version FROM rooms WHERE id = ?', [roomId]);
  const seats = await emitSeatUpdate(db, roomId, muted ? 'host_mute' : 'host_unmute', seat.user_id);
  emitUser(seat.user_id, 'seat:host_muted', { roomId, seatIndex: index, muted });
  await emitRtcPeers(db, roomId);
  return { seats, seatVersion: Number(vRow?.seat_version ?? 1) };
}

export async function heartbeatSeat(
  db: Db,
  roomId: string,
  actor: UserRow,
  rawIndex: number | string,
): Promise<{ ok: true; ts: number }> {
  const index = validateSeatIndex(rawIndex, await resolveRoomMaxSeats(db, roomId));
  const now = nowMs();
  await db.run(
    "UPDATE seats SET last_heartbeat_at = ? WHERE room_id = ? AND seat_index = ? AND user_id = ? AND state = 'occupied'",
    [now, roomId, index, actor.id],
  );
  return { ok: true, ts: now };
}

export function mapSeatSafe(row: SeatRow | null, user = null): SeatDto | null {
  return row ? mapSeat(row, user) : null;
}
