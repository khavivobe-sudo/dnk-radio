/**
 * Live-room chat is **ephemeral** (v3.4.0, product decision).
 *
 * The owner's requirement, in their own words: "khi thoát ra vô lại live sẽ mất
 * những cmt trước đó từng nhắn; ai vô sau thì thấy những thứ diễn ra từ sau đó".
 *
 * So this module deliberately keeps room chat in RAM only:
 *
 *  - nothing is written to the `messages` table for a live room;
 *  - a join snapshot carries **no history** — only the join line for the person
 *    who just walked in;
 *  - when the last person leaves (or the room ends) the buffer is dropped, so a
 *    later session in the same room starts clean.
 *
 * Why a buffer at all, if nobody reads history? Two operational reasons:
 *
 *  1. **Reconnect grace.** A phone that loses signal for 2 s re-subscribes and
 *     the client can ask for `room:resync` to fill the gap it missed.
 *  2. **Moderation.** A report filed 30 s after a message still needs the text.
 *
 * DM chat is unaffected: direct messages are a different product surface and go
 * through the existing persistence path.
 */
import { getConfig } from '../config.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import type { ChatMessageDto, MessageRow } from '../lib/shapes.ts';

/** Maximum messages kept per room in the reconnect buffer. */
export const EPHEMERAL_BUFFER_MAX = 200;

/** How long an idle room's buffer survives before it is swept. */
export const EPHEMERAL_TTL_MS = 6 * 60 * 60 * 1000;

/** How many messages a `room:resync` may return. */
export const EPHEMERAL_RESYNC_MAX = 80;

export interface EphemeralMessageInput {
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

interface RoomBuffer {
  items: MessageRow[];
  touchedAt: number;
}

const buffers = new Map<string, RoomBuffer>();

function bufferOf(roomId: string): RoomBuffer {
  const existing = buffers.get(roomId);
  if (existing) {
    existing.touchedAt = nowMs();
    return existing;
  }
  const created: RoomBuffer = { items: [], touchedAt: nowMs() };
  buffers.set(roomId, created);
  return created;
}

function isAllowedLiveMediaUrl(raw: string): boolean {
  const ownOrigin =
    (process.env.PUBLIC_BASE_URL ?? '').trim() ||
    (() => {
      try {
        return getConfig().publicBaseUrl;
      } catch {
        return '';
      }
    })();
  return isSafeMediaUrlString(raw, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin });
}

/**
 * Validates and materialises a message **without persisting it**.
 *
 * Validation is intentionally identical to the persistent path: a message that
 * would be rejected there must be rejected here, otherwise the live room would
 * accept content that a later feature (moderation export) cannot handle.
 */
export function createEphemeralMessage(input: EphemeralMessageInput): MessageRow {
  let text = input.text ?? null;
  if (input.type === 'text') {
    const rawTrimmed = (text ?? '').trim();
    if (!rawTrimmed) throw badRequest('Nội dung tin nhắn không được để trống');
    if (rawTrimmed.length > 500) throw badRequest('Tin nhắn tối đa 500 ký tự');
    text = sanitizeText(rawTrimmed, { multiline: true });
    if (!text) throw badRequest('Nội dung tin nhắn không được để trống');
  }
  let mediaUrl: string | null = null;
  let durationMs = 0;
  if (input.type === 'image') {
    mediaUrl = (input.mediaUrl ?? input.imageUrl ?? '').trim() || null;
    if (!mediaUrl) throw badRequest('Thiếu mediaUrl cho tin nhắn ảnh');
    if (mediaUrl.length > 2048) throw badRequest('mediaUrl quá dài');
    if (!isAllowedLiveMediaUrl(mediaUrl)) {
      throw badRequest('mediaUrl phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/…');
    }
    input.imageUrl = mediaUrl;
    text = text ? sanitizeText(text, { multiline: true }).slice(0, 500) || null : null;
  }
  if (input.type === 'voice') {
    mediaUrl = (input.mediaUrl ?? '').trim() || null;
    if (!mediaUrl) throw badRequest('Thiếu mediaUrl cho tin nhắn thoại');
    if (mediaUrl.length > 2048) throw badRequest('mediaUrl quá dài');
    if (!isAllowedLiveMediaUrl(mediaUrl)) {
      throw badRequest('mediaUrl phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/…');
    }
    const duration = Number(input.durationMs ?? 0);
    if (!Number.isFinite(duration) || duration < 0 || duration > 600_000) {
      throw badRequest('durationMs không hợp lệ');
    }
    durationMs = Math.round(duration);
    text = text ? sanitizeText(text, { multiline: true }).slice(0, 500) || null : null;
  }
  return {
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
}

/** Adds a message row to the room's reconnect buffer (ring, oldest dropped). */
export function pushEphemeral(roomId: string, row: MessageRow): void {
  const buffer = bufferOf(roomId);
  buffer.items.push(row);
  if (buffer.items.length > EPHEMERAL_BUFFER_MAX) {
    buffer.items.splice(0, buffer.items.length - EPHEMERAL_BUFFER_MAX);
  }
}

/**
 * Messages created in [roomId] strictly after [afterMs], for reconnect fill-in.
 *
 * Never used for a join snapshot: a person who walks in must see an empty chat,
 * which is the whole point of the feature.
 */
export function ephemeralSince(roomId: string, afterMs: number): MessageRow[] {
  const buffer = buffers.get(roomId);
  if (!buffer) return [];
  const from = Math.max(0, Math.min(afterMs, nowMs()));
  return buffer.items.filter((row) => row.created_at > from).slice(-EPHEMERAL_RESYNC_MAX);
}

/** Drops a room's buffer (room ended, or everyone left). */
export function clearEphemeralRoom(roomId: string): void {
  buffers.delete(roomId);
}

/** Test seam. */
export function clearAllEphemeral(): void {
  buffers.clear();
}

/** Number of buffered messages (diagnostics/tests). */
export function ephemeralCount(roomId: string): number {
  return buffers.get(roomId)?.items.length ?? 0;
}

export interface EphemeralJoinActivity {
  id: string;
  roomId: string;
  userId: string;
  createdAt: number;
}

/**
 * Join activity across every live room, newest first.
 *
 * The courtyard ticker (`/rooms/now`) used to read join rows from the `messages`
 * table. Join lines are live chat, so since v3.4.0 they only exist here — this
 * accessor is what keeps the ticker showing real activity instead of silently
 * going quiet.
 */
export function ephemeralJoinActivity(limit = 50): EphemeralJoinActivity[] {
  const out: EphemeralJoinActivity[] = [];
  for (const [roomId, buffer] of buffers) {
    for (const row of buffer.items) {
      if (row.type !== 'join' || !row.user_id) continue;
      out.push({ id: row.id, roomId, userId: row.user_id, createdAt: row.created_at });
    }
  }
  out.sort((a, b) => b.createdAt - a.createdAt);
  return out.slice(0, Math.max(1, limit));
}

/**
 * Converts buffered rows to DTOs **without** touching the database.
 *
 * `loadChatMessageDtos` in shapes.ts resolves author profiles and gift defs with
 * queries, which is right for persisted history but wrong here: an ephemeral
 * message must not cost a round-trip, and the author's profile is already in
 * memory on the socket. The caller passes the data it already has.
 */
export interface EphemeralAuthor {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
}

export interface EphemeralGiftDef {
  code: string;
  name: string;
}

export function ephemeralDtos(
  rows: MessageRow[],
  author: EphemeralAuthor | null,
  giftDefs: Map<string, EphemeralGiftDef>,
  receiver: EphemeralAuthor | null,
): ChatMessageDto[] {
  return rows.map((row) => ephemeralDto(row, author, giftDefs, receiver));
}

export function ephemeralDto(
  row: MessageRow,
  author: EphemeralAuthor | null,
  giftDefs: Map<string, EphemeralGiftDef>,
  receiver: EphemeralAuthor | null,
): ChatMessageDto {
  const giftRow = row.gift_code ? giftDefs.get(row.gift_code) : null;
  return {
    id: row.id,
    roomId: row.room_id,
    type: row.type,
    text: row.text ?? null,
    imageUrl: row.image_url ?? null,
    mediaUrl: row.media_url ?? row.image_url ?? null,
    durationMs: Number(row.duration_ms ?? 0),
    user: author
      ? {
          id: author.id,
          username: author.username,
          displayName: author.displayName,
          avatarUrl: author.avatarUrl,
        }
      : null,
    gift: giftRow
      ? {
          code: giftRow.code,
          name: giftRow.name,
          count: Number(row.gift_count ?? 1),
          receiver:
            row.gift_receiver_id === author?.id ? author : null,
        }
      : null,
    createdAt: new Date(Number(row.created_at)).toISOString(),
  };
}

// ---------------------------------------------------------------- TTL sweep
let sweepTimer: NodeJS.Timeout | null = null;

function ensureSweep(): void {
  if (sweepTimer) return;
  sweepTimer = setInterval(() => {
    const cutoff = nowMs() - EPHEMERAL_TTL_MS;
    for (const [roomId, buffer] of buffers) {
      if (buffer.touchedAt < cutoff) buffers.delete(roomId);
    }
  }, 10 * 60 * 1000);
  sweepTimer.unref?.();
}

ensureSweep();
