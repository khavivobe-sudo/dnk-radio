/** Chat messages: persistence + cursor history. */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { loadChatMessageDtos, type ChatMessageDto, type MessageRow } from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateChatDesc } from '../lib/paging.ts';

export const MESSAGE_PAGE_DEFAULT = 50;
export const JOIN_HISTORY_LIMIT = 30;

export interface CreateMessageInput {
  roomId: string;
  userId: string | null;
  type: 'text' | 'image' | 'voice' | 'system' | 'gift' | 'join';
  text?: string | null;
  imageUrl?: string | null;
  mediaUrl?: string | null;
  durationMs?: number | null;
  clientMsgId?: string | null;
  gift?: { code: string; count: number; receiverId: string } | null;
}

export async function createMessage(db: Db, input: CreateMessageInput): Promise<ChatMessageDto> {
  let text = input.text ?? null;
  if (input.type === 'text') {
    text = (text ?? '').trim();
    if (!text) throw badRequest('Nội dung tin nhắn không được để trống');
    if (text.length > 500) throw badRequest('Tin nhắn tối đa 500 ký tự');
  }
  let mediaUrl: string | null = null;
  let durationMs = 0;
  if (input.type === 'image') {
    mediaUrl = (input.mediaUrl ?? input.imageUrl ?? '').trim() || null;
    if (!mediaUrl) throw badRequest('Thiếu mediaUrl cho tin nhắn ảnh');
    if (mediaUrl.length > 2048) throw badRequest('mediaUrl quá dài');
    input.imageUrl = mediaUrl; // legacy clients still read `imageUrl`
    text = (text ?? '').slice(0, 500) || null;
  }
  if (input.type === 'voice') {
    mediaUrl = (input.mediaUrl ?? '').trim() || null;
    if (!mediaUrl) throw badRequest('Thiếu mediaUrl cho tin nhắn thoại');
    if (mediaUrl.length > 2048) throw badRequest('mediaUrl quá dài');
    const duration = Number(input.durationMs ?? 0);
    if (!Number.isFinite(duration) || duration < 0 || duration > 600_000) throw badRequest('durationMs không hợp lệ');
    durationMs = Math.round(duration);
    text = (text ?? '').slice(0, 500) || null;
  }
  const row: MessageRow = {
    id: uuid(),
    room_id: input.roomId,
    user_id: input.userId,
    type: input.type,
    text,
    image_url: input.imageUrl ?? null,
    media_url: mediaUrl,
    duration_ms: durationMs,
    gift_code: input.gift?.code ?? null,
    gift_count: input.gift?.count ?? null,
    gift_receiver_id: input.gift?.receiverId ?? null,
    client_msg_id: input.clientMsgId ?? null,
    created_at: nowMs(),
  };
  await db.run(
    `INSERT INTO messages (id, room_id, user_id, type, text, image_url, media_url, duration_ms, gift_code, gift_count, gift_receiver_id, client_msg_id, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      row.id,
      row.room_id,
      row.user_id,
      row.type,
      row.text,
      row.image_url,
      row.media_url,
      row.duration_ms,
      row.gift_code,
      row.gift_count,
      row.gift_receiver_id,
      row.client_msg_id,
      row.created_at,
    ],
  );
  const [dto] = await loadChatMessageDtos(db, [row]);
  return dto;
}

/** Page of room messages; `items` are chronological (newest last). */
export async function listRoomMessages(
  db: Db,
  roomId: string,
  query: Record<string, unknown>,
): Promise<{ items: ChatMessageDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, MESSAGE_PAGE_DEFAULT, 100);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<MessageRow>(
    `SELECT * FROM messages WHERE room_id = ?${c.sql} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [roomId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateChatDesc(rows, limit);
  return { items: await loadChatMessageDtos(db, items), nextCursor };
}

/** Latest N messages, chronological (used by room join snapshot). */
export async function recentMessages(db: Db, roomId: string, limit = JOIN_HISTORY_LIMIT): Promise<ChatMessageDto[]> {
  const rows = await db.all<MessageRow>(
    'SELECT * FROM messages WHERE room_id = ? ORDER BY created_at DESC, id DESC LIMIT ?',
    [roomId, Math.min(100, Math.max(1, limit))],
  );
  return loadChatMessageDtos(db, [...rows].reverse());
}

export async function createJoinMessage(db: Db, roomId: string, userId: string): Promise<ChatMessageDto> {
  return createMessage(db, { roomId, userId, type: 'join', text: null });
}

export async function createSystemMessage(db: Db, roomId: string, text: string): Promise<ChatMessageDto> {
  return createMessage(db, { roomId, userId: null, type: 'system', text });
}
