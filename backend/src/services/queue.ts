/** Per-room speaking queue (additive): one active entry per user per room. */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { conflict, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin } from '../lib/roles.ts';
import {
  loadSeatDtos,
  loadUserPublics,
  type RoomRow,
  type UserPublicDto,
  type UserRow,
} from '../lib/shapes.ts';
import { emitRoom, emitUser } from '../realtime/broadcast.ts';
import { createNotification } from './notifications.ts';
import { isListenOnly } from './moderation.ts';
import { assertRoomLive, canModerateRoom, emitRtcPeers, emitSeatUpdate, getRoomRowOrThrow } from './rooms.ts';

export interface QueueEntryDto {
  id: string;
  user: UserPublicDto | null;
  position: number;
  status: string;
  seatIndex: number | null;
}

interface QueueRow {
  id: string;
  room_id: string;
  user_id: string;
  status: string;
  seat_index: number | null;
  created_at: number;
  updated_at: number;
}

const ACTIVE_STATUSES = ['waiting', 'approved'];

async function queueItems(db: Db, roomId: string, viewerId?: string | null): Promise<QueueEntryDto[]> {
  const rows = await db.all<QueueRow>(
    "SELECT * FROM room_queue WHERE room_id = ? AND status = 'waiting' ORDER BY created_at ASC",
    [roomId],
  );
  const users = await loadUserPublics(db, rows.map((row) => row.user_id), viewerId);
  return rows.map((row, index) => ({
    id: row.id,
    user: users.get(row.user_id) ?? null,
    position: index + 1,
    status: row.status,
    seatIndex: row.seat_index === null ? null : Number(row.seat_index),
  }));
}

async function emitQueueUpdate(db: Db, roomId: string): Promise<QueueEntryDto[]> {
  const items = await queueItems(db, roomId);
  emitRoom(roomId, 'queue:update', { roomId, items });
  return items;
}

export async function listQueue(db: Db, roomId: string, viewerId?: string | null): Promise<{ items: QueueEntryDto[] }> {
  await getRoomRowOrThrow(db, roomId);
  return { items: await queueItems(db, roomId, viewerId) };
}

export async function joinQueue(
  db: Db,
  user: UserRow,
  roomId: string,
): Promise<{ entry: QueueEntryDto; position: number; items: QueueEntryDto[] }> {
  const room = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(room);
  if (await isListenOnly(db, roomId)) {
    if (user.id !== room.dj_id && !isAdmin(user)) {
      throw forbidden('Phòng đang ở chế độ chỉ nghe, không thể xin lên mic', 'LISTEN_ONLY');
    }
  }
  const seated = await db.one("SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'", [
    roomId,
    user.id,
  ]);
  if (seated) throw conflict('Bạn đang ngồi trên ghế rồi');
  const now = nowMs();
  const existing = await db.one<QueueRow>('SELECT * FROM room_queue WHERE room_id = ? AND user_id = ?', [
    roomId,
    user.id,
  ]);
  let entryId: string;
  if (existing && ACTIVE_STATUSES.includes(existing.status)) {
    entryId = existing.id;
  } else if (existing) {
    await db.run("UPDATE room_queue SET status = 'waiting', seat_index = NULL, created_at = ?, updated_at = ? WHERE id = ?", [
      now,
      now,
      existing.id,
    ]);
    entryId = existing.id;
  } else {
    entryId = uuid();
    await db.run(
      "INSERT INTO room_queue (id, room_id, user_id, status, seat_index, created_at, updated_at) VALUES (?, ?, ?, 'waiting', NULL, ?, ?)",
      [entryId, roomId, user.id, now, now],
    );
  }
  const items = await emitQueueUpdate(db, roomId);
  const entry = items.find((item) => item.id === entryId);
  const index = entry ? entry.position : 0;
  return { entry: entry ?? { id: entryId, user: null, position: index, status: 'waiting', seatIndex: null }, position: index, items };
}

export async function leaveQueue(db: Db, user: UserRow, roomId: string): Promise<{ ok: true; items: QueueEntryDto[] }> {
  await getRoomRowOrThrow(db, roomId);
  await db.run("UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status IN ('waiting','approved')", [
    nowMs(),
    roomId,
    user.id,
  ]);
  const items = await emitQueueUpdate(db, roomId);
  return { ok: true, items };
}

async function loadEntry(db: Db, entryId: string): Promise<{ entry: QueueRow; room: RoomRow }> {
  const entry = await db.one<QueueRow>('SELECT * FROM room_queue WHERE id = ?', [entryId]);
  if (!entry) throw notFound('Không tìm thấy lượt trong hàng đợi');
  const room = await getRoomRowOrThrow(db, entry.room_id);
  return { entry, room };
}

async function assertCanManageQueue(db: Db, room: RoomRow, actor: UserRow): Promise<void> {
  if (!(await canModerateRoom(db, room, actor)) && !isAdmin(actor)) {
    throw forbidden('Chỉ DJ, quản trị phòng hoặc quản trị viên mới có thể duyệt hàng đợi');
  }
}

export async function approveQueueEntry(
  db: Db,
  actor: UserRow,
  entryId: string,
): Promise<{ items: QueueEntryDto[]; seatIndex: number; userId: string }> {
  const { entry, room } = await loadEntry(db, entryId);
  assertRoomLive(room);
  await assertCanManageQueue(db, room, actor);
  const seatIndex = await db.tx(async (tx) => {
    const freshEntry = await tx.one<QueueRow>('SELECT * FROM room_queue WHERE id = ?', [entryId]);
    if (!freshEntry || freshEntry.status !== 'waiting') throw conflict('Lượt này không còn trong hàng đợi');
    const freeSeat = await tx.one<{ seat_index: number }>(
      "SELECT seat_index FROM seats WHERE room_id = ? AND state = 'empty' AND COALESCE(seat_locked, 0) = 0 ORDER BY seat_index ASC LIMIT 1",
      [room.id],
    );
    if (!freeSeat) throw conflict('Không còn ghế trống');
    const idx = Number(freeSeat.seat_index);
    const now = nowMs();
    await tx.run(
      "UPDATE seats SET state = 'occupied', user_id = ?, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ?",
      [entry.user_id, now, room.id, idx],
    );
    await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [room.id]);
    await tx.run("UPDATE room_queue SET status = 'approved', seat_index = ?, updated_at = ? WHERE id = ?", [
      idx,
      now,
      entry.id,
    ]);
    return idx;
  }, { immediate: true });
  await emitSeatUpdate(db, room.id, 'queue_approved', entry.user_id, null, seatIndex);
  const payload = { roomId: room.id, userId: entry.user_id, seatIndex };
  emitRoom(room.id, 'queue:approved', payload);
  emitUser(entry.user_id, 'queue:approved', payload);
  await emitRtcPeers(db, room.id);
  await createNotification(db, {
    userId: entry.user_id,
    type: 'queue_approved',
    title: 'Bạn đã được duyệt lên mic',
    body: `Ghế ${seatIndex + 1} trong ${room.title}`,
    data: { roomId: room.id, seatIndex },
    actor: null,
  });
  const items = await emitQueueUpdate(db, room.id);
  return { items, seatIndex, userId: entry.user_id };
}

export async function skipQueueEntry(
  db: Db,
  actor: UserRow,
  entryId: string,
): Promise<{ items: QueueEntryDto[]; userId: string }> {
  const { entry, room } = await loadEntry(db, entryId);
  assertRoomLive(room);
  await assertCanManageQueue(db, room, actor);
  if (entry.status !== 'waiting') throw conflict('Lượt này không còn trong hàng đợi');
  await db.run("UPDATE room_queue SET status = 'skipped', updated_at = ? WHERE id = ?", [nowMs(), entry.id]);
  const payload = { roomId: room.id, userId: entry.user_id };
  emitRoom(room.id, 'queue:skipped', payload);
  emitUser(entry.user_id, 'queue:skipped', payload);
  const items = await emitQueueUpdate(db, room.id);
  return { items, userId: entry.user_id };
}
