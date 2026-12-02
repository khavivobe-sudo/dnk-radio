/**
 * BƯỚC 0 — validation before anything is charged.
 *
 * Each check here is one the spec lists, in the spec's order, and each one is
 * placed *before* the balance lock on purpose: a request that cannot possibly
 * succeed should never hold a row lock, and a cheap rejection keeps the
 * expensive path (two `FOR UPDATE` locks, half a dozen writes) for requests that
 * will actually commit.
 *
 * Two of the checks read a cache (`gift:meta`, `room_users`) and both have the
 * same failure rule: **a cache miss falls back to the database, it never
 * rejects**. A cold process must behave exactly like a warm one.
 */
import type { Db } from '../../db/types.ts';
import { flag } from '../../lib/shapes.ts';
import type { GiftRow, RoomRow, UserRow } from '../../lib/shapes.ts';
import { badRequest, notFound } from '../../lib/errors.ts';
import { presence } from '../../realtime/presence.ts';
import { giftMetaKey, roomUsersKey, TTL } from './keys.ts';
import { roomMembers, ttlStore } from './stores.ts';

/** What the pipeline needs to know about a gift, cached under `gift:meta:{code}`. */
export interface GiftMeta {
  code: string;
  name: string;
  emoji: string;
  rarity: string;
  diamonds: number;
  durationMs: number;
  /**
   * Whether the gift takes over the whole screen.
   *
   * There is no `is_fullscreen` column, and adding one would mean a migration
   * for a value that is already implied: every gift that renders at full size
   * in the app is the `legendary` tier. Deriving it here keeps the flag in one
   * place instead of letting each call site decide.
   */
  isFullscreen: boolean;
}

function toMeta(row: GiftRow): GiftMeta {
  const rarity = row.rarity ?? 'common';
  return {
    code: row.code,
    name: row.name,
    emoji: row.emoji ?? '',
    rarity,
    diamonds: Number(row.diamonds),
    durationMs: Number(row.duration_ms ?? 4000),
    // Medium (`epic`) and Luxury (`legendary`) occupy the Serial Heavy Channel & room fullscreen limiter.
    // Small Tier (`common`, `rare`) bypasses fullscreen rate-limiting for rapid-fire Combo bursts.
    isFullscreen: rarity === 'legendary' || rarity === 'epic',
  };
}

/**
 * `gift:meta:{code}` — 10 min TTL.
 *
 * Price is in here, so the TTL is a deliberate trade-off: a typo in the price
 * takes at most ten minutes to correct, while a gift sent in a combo costs one
 * map lookup instead of one query per tap.
 */
export async function giftMeta(db: Db, code: string): Promise<GiftMeta> {
  const key = giftMetaKey(code);
  const cached = ttlStore.get<GiftMeta>(key);
  if (cached) return cached;
  const row = await db.one<GiftRow>('SELECT * FROM gifts WHERE code = ? AND enabled = 1', [code]);
  if (!row) throw notFound('Không tìm thấy món quà này');
  const meta = toMeta(row);
  ttlStore.set(key, meta, TTL.giftMeta);
  return meta;
}

/** Invalidate one gift's metadata (admin price/name edit). */
export function invalidateGiftMeta(code: string): void {
  ttlStore.delete(giftMetaKey(code));
}

/**
 * `room_users:{roomId}` — is the receiver in the room?
 *
 * Three sources, in order of freshness and cost:
 *
 *  1. the live membership set, filled by socket join/leave — authoritative;
 *  2. `presence`, which also covers a user who joined over REST and never
 *     opened a socket;
 *  3. the database — the receiver is the room's DJ and the DJ is always
 *     considered present in their own room.
 *
 * The room's DJ is special-cased before all three: a gift to the host is the
 * normal case, and the host of a live room is by definition there.
 */
export async function assertReceiverInRoom(
  db: Db,
  room: RoomRow,
  receiverId: string,
): Promise<void> {
  if (receiverId === room.dj_id) return;
  if (roomMembers.isMember(room.id, receiverId)) return;
  if (presence.isPresent(room.id, receiverId)) return;

  // Fall back to the persisted room membership. `seats` is the only durable
  // record of who is "in" a room; a viewer who never sat down and whose socket
  // record was lost by a restart is genuinely not in the room any more.
  const seat = await db.one<{ user_id: string | null }>(
    'SELECT user_id FROM seats WHERE room_id = ? AND user_id = ? LIMIT 1',
    [room.id, receiverId],
  );
  if (seat) return;
  throw badRequest('Người nhận không ở trong phòng này');
}

/** Self-gifting is never allowed, for anyone, including admins. */
export function assertNotSelfGift(senderId: string, receiverId: string): void {
  if (senderId === receiverId) throw badRequest('Không thể tự tặng quà cho chính mình');
}

/** A banned receiver cannot be given diamonds (the credit would be unusable). */
export function assertReceiverActive(receiver: UserRow): void {
  if (flag(receiver.is_banned)) throw badRequest('Người nhận quà đã bị khóa');
}

/** Keep the room-membership mirror in step with the socket layer. */
export function noteRoomMember(roomId: string, userId: string): void {
  roomMembers.join(roomId, userId);
}

export function forgetRoomMember(roomId: string, userId: string): void {
  roomMembers.leave(roomId, userId);
}

/** Exposed for the diagnostics endpoint: the key the validation step would read. */
export function roomMembersKeys(roomId: string): { key: string; ttlMs: number } {
  return { key: roomUsersKey(roomId), ttlMs: TTL.roomUsers };
}
