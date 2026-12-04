/** DJ room moderation: lock chat / listen-only mode (additive). */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { forbidden } from '../lib/errors.ts';
import { isAdmin } from '../lib/roles.ts';
import type { RoomRow, UserRow } from '../lib/shapes.ts';
import { emitRoom, enqueueRoomPriority } from '../realtime/broadcast.ts';
import { assertRoomLive, canModerateRoom, getRoomRowOrThrow } from './rooms.ts';

export interface ModerationDto {
  chatLocked: boolean;
  listenOnly: boolean;
  updatedAt: string | null;
}

interface ModerationRow {
  room_id: string;
  chat_locked: number;
  listen_only: number;
  updated_by: string | null;
  updated_at: number;
}

const DEFAULT: ModerationDto = { chatLocked: false, listenOnly: false, updatedAt: null };

function mapRow(row: ModerationRow | null | undefined): ModerationDto {
  if (!row) return { ...DEFAULT };
  return {
    chatLocked: Number(row.chat_locked) === 1,
    listenOnly: Number(row.listen_only) === 1,
    updatedAt: iso(row.updated_at),
  };
}

export async function getModeration(db: Db, roomId: string): Promise<ModerationDto> {
  const row = await db.one<ModerationRow>('SELECT * FROM room_moderation WHERE room_id = ?', [roomId]);
  return mapRow(row);
}

export async function isChatLocked(db: Db, roomId: string): Promise<boolean> {
  const row = await db.one<{ chat_locked: number }>('SELECT chat_locked FROM room_moderation WHERE room_id = ?', [roomId]);
  return Number(row?.chat_locked ?? 0) === 1;
}

export async function isListenOnly(db: Db, roomId: string): Promise<boolean> {
  const row = await db.one<{ listen_only: number }>('SELECT listen_only FROM room_moderation WHERE room_id = ?', [roomId]);
  return Number(row?.listen_only ?? 0) === 1;
}

export async function assertCanModerate(db: Db, room: RoomRow, actor: UserRow): Promise<void> {
  if (!(await canModerateRoom(db, room, actor)) && !isAdmin(actor)) {
    throw forbidden('Chỉ DJ, quản trị phòng hoặc quản trị viên mới có thể kiểm duyệt phòng');
  }
}

export async function setModeration(
  db: Db,
  actor: UserRow,
  roomId: string,
  patch: { chatLocked?: boolean; listenOnly?: boolean },
): Promise<ModerationDto> {
  const room = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(room);
  await assertCanModerate(db, room, actor);
  const before = await getModeration(db, roomId);
  const next: ModerationDto = {
    chatLocked: patch.chatLocked ?? before.chatLocked,
    listenOnly: patch.listenOnly ?? before.listenOnly,
    updatedAt: null,
  };
  const now = nowMs();
  await db.run(
    `INSERT INTO room_moderation (room_id, chat_locked, listen_only, updated_by, updated_at)
     VALUES (?, ?, ?, ?, ?)
     ON CONFLICT (room_id) DO UPDATE SET
       chat_locked = excluded.chat_locked,
       listen_only = excluded.listen_only,
       updated_by = excluded.updated_by,
       updated_at = excluded.updated_at`,
    [roomId, next.chatLocked ? 1 : 0, next.listenOnly ? 1 : 0, actor.id, now],
  );
  const dto = { ...next, updatedAt: iso(now) };
  const payload = { roomId, chatLocked: dto.chatLocked, listenOnly: dto.listenOnly };
  emitRoom(roomId, 'moderation:update', payload);
  enqueueRoomPriority(roomId, 'moderation:update', payload);
  return dto;
}
