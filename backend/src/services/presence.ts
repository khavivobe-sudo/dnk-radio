/**
 * REAL presence summary + courtyard activity feed.
 *
 * Nothing here is fabricated: counts come from the in-memory realtime presence
 * registry (the same registry that powers `/rooms/:id/viewers`) joined with the
 * live rooms in the database. Ghost admins are invisible by design and are
 * therefore never counted (the registry already excludes ghost/hidden entries).
 */
import type { Db } from '../db/types.ts';
import { DJ_OFFLINE_AFTER_MS } from '../jobs/roomReaper.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { loadUserPublics, type UserRow } from '../lib/shapes.ts';
import { presence } from '../realtime/presence.ts';
import { ephemeralJoinActivity } from './liveChat.ts';

export interface PresenceRoomEntry {
  roomId: string;
  listeners: number;
  /** 1 for every live room — a room on air always has exactly one DJ. */
  djs: number;
}

export interface PresenceSummary {
  /** Real users currently inside rooms (listeners + DJs on air). */
  inRooms: number;
  /** Visible listeners inside live rooms (ghosts/DJ excluded). */
  listeners: number;
  /** DJs currently on air = live rooms. */
  djs: number;
  /** Distinct real users online (listeners ∪ live DJs, duplicates removed). */
  totalOnline: number;
  rooms: PresenceRoomEntry[];
  sampledAt: string;
}

/** GET /api/v1/presence — cheap (one SQL query + in-memory counts). */
export async function buildPresenceSummary(db: Db): Promise<PresenceSummary> {
  const liveRooms = await db.all<{ id: string; dj_id: string }>(
    `SELECT id, dj_id FROM rooms
      WHERE status = 'live'
        AND dj_heartbeat_at IS NOT NULL
        AND dj_heartbeat_at >= ?
      ORDER BY started_at DESC`,
    [nowMs() - DJ_OFFLINE_AFTER_MS],
  );

  const distinctUsers = new Set<string>();
  let listeners = 0;
  const rooms: PresenceRoomEntry[] = [];
  for (const room of liveRooms) {
    const roomListeners = presence.count(room.id);
    listeners += roomListeners;
    for (const userId of presence.userIds(room.id)) distinctUsers.add(userId);
    // The DJ of a live room is a real person on air, even though the registry
    // hides them from the listener list.
    distinctUsers.add(room.dj_id);
    rooms.push({ roomId: room.id, listeners: roomListeners, djs: 1 });
  }

  const djs = rooms.length;
  return {
    inRooms: listeners + djs,
    listeners,
    djs,
    totalOnline: distinctUsers.size,
    rooms,
    sampledAt: iso(nowMs()) as string,
  };
}

// ---------------------------------------------------------------------------
// Courtyard "now" ticker — the latest real events, straight from the tables.
// ---------------------------------------------------------------------------

export type RoomNowType = 'gift' | 'room_start' | 'join';

export interface RoomNowActor {
  id: string;
  displayName: string;
  avatarUrl: string | null;
}

export interface RoomNowItem {
  id: string;
  type: RoomNowType;
  at: string;
  roomId: string | null;
  roomTitle: string | null;
  actor: RoomNowActor | null;
  /** Pre-rendered Vietnamese line for the ticker (client may re-render from type/data). */
  text: string;
  gift: { code: string; name: string } | null;
}

export interface RoomNowPage {
  items: RoomNowItem[];
  sampledAt: string;
}

const NOW_LIMIT = 10;

function actorFrom(users: Map<string, { id: string; displayName: string; avatarUrl: string | null }>, id: string | null | undefined): RoomNowActor | null {
  if (!id) return null;
  const user = users.get(id);
  if (!user) return { id, displayName: 'Ai đó', avatarUrl: null };
  return { id: user.id, displayName: user.displayName, avatarUrl: user.avatarUrl };
}

interface GiftRow {
  id: string;
  created_at: number;
  room_id: string;
  room_title: string | null;
  sender_id: string;
  gift_code: string;
  gift_name: string | null;
}

interface RoomStartRow {
  id: string;
  status: string;
  started_at: number;
  title: string;
  dj_id: string;
}

interface JoinRow {
  id: string;
  created_at: number;
  room_id: string;
  room_title: string | null;
  user_id: string;
}

/**
 * Recent join activity for the courtyard ticker.
 *
 * v3.4.0 — live chat (including its join lines) is ephemeral: it lives in the
 * realtime buffer and never reaches the `messages` table. The ticker therefore
 * merges:
 *   1. join rows from the in-memory buffer (fresh activity, this process);
 *   2. persisted join rows (pre-v3.4.0 history on an upgraded database).
 *
 * Room titles come from one small query for only the rooms involved.
 */
async function loadRecentJoins(db: Db, cap: number): Promise<JoinRow[]> {
  const fromBuffer: JoinRow[] = [];
  for (const entry of ephemeralJoinActivity()) {
    fromBuffer.push({
      id: entry.id,
      created_at: entry.createdAt,
      room_id: entry.roomId,
      room_title: null, // filled in below
      user_id: entry.userId,
    });
  }
  const persisted = await db.all<Omit<JoinRow, 'room_title'>>(
    `SELECT id, created_at, room_id, user_id FROM messages
      WHERE type = 'join' AND user_id IS NOT NULL
      ORDER BY created_at DESC LIMIT ?`,
    [cap],
  );
  const merged = [...fromBuffer, ...persisted.map((row) => ({ ...row, room_title: null as string | null }))]
    .sort((a, b) => b.created_at - a.created_at)
    .slice(0, cap);
  if (merged.length === 0) return merged;

  const roomIds = [...new Set(merged.map((row) => row.room_id))];
  const placeholders = roomIds.map(() => '?').join(',');
  const titles = await db.all<{ id: string; title: string }>(
    `SELECT id, title FROM rooms WHERE id IN (${placeholders})`,
    roomIds,
  );
  const titleById = new Map(titles.map((row) => [row.id, row.title]));
  for (const row of merged) row.room_title = titleById.get(row.room_id) ?? null;
  return merged;
}

/**
 * GET /api/v1/rooms/now — last <=10 real activity rows (gift / room start /
 * join) merged newest-first. Empty DB → `{ items: [], ... }`, never synthetic.
 */
export async function buildRoomNow(db: Db, limit = NOW_LIMIT): Promise<RoomNowPage> {
  const cap = Math.min(50, Math.max(1, Math.floor(limit) || NOW_LIMIT));
  const [gifts, roomStarts] = await Promise.all([
    db.all<GiftRow>(
      `SELECT g.id, g.created_at, g.room_id, r.title AS room_title, g.sender_id, g.gift_code, gi.name AS gift_name
       FROM gift_events g
       LEFT JOIN rooms r ON r.id = g.room_id
       LEFT JOIN gifts gi ON gi.code = g.gift_code
       ORDER BY g.created_at DESC LIMIT ?`,
      [cap],
    ),
    db.all<RoomStartRow>(
      `SELECT id, status, started_at, title, dj_id FROM rooms ORDER BY started_at DESC LIMIT ?`,
      [cap],
    ),
  ]);
  // v3.4.0 — join lines are ephemeral now (they are live chat), so the courtyard
  // ticker must read them from the in-memory buffer instead of the `messages`
  // table. Falls back to the table so historical join rows from before this
  // version still show up on an upgraded database.
  const joins = await loadRecentJoins(db, cap);

  const actorIds: string[] = [
    ...gifts.map((row) => row.sender_id),
    ...roomStarts.map((row) => row.dj_id),
    ...joins.map((row) => row.user_id),
  ];
  const users = actorIds.length > 0 ? await loadUserPublics(db, actorIds) : new Map();

  const items: RoomNowItem[] = [];
  for (const row of gifts) {
    const actor = actorFrom(users, row.sender_id);
    const giftName = row.gift_name ?? row.gift_code;
    items.push({
      id: row.id,
      type: 'gift',
      at: iso(row.created_at) as string,
      roomId: row.room_id,
      roomTitle: row.room_title,
      actor,
      text: `${actor?.displayName ?? 'Ai đó'} vừa tặng ${giftName}${row.room_title ? ` trong ${row.room_title}` : ''}`,
      gift: { code: row.gift_code, name: giftName },
    });
  }
  for (const row of roomStarts) {
    const actor = actorFrom(users, row.dj_id);
    items.push({
      id: row.id,
      type: 'room_start',
      at: iso(row.started_at) as string,
      roomId: row.id,
      roomTitle: row.title,
      actor,
      text: `${actor?.displayName ?? 'Ai đó'} vừa mở phòng ${row.title}`,
      gift: null,
    });
  }
  for (const row of joins) {
    const actor = actorFrom(users, row.user_id);
    items.push({
      id: row.id,
      type: 'join',
      at: iso(row.created_at) as string,
      roomId: row.room_id,
      roomTitle: row.room_title,
      actor,
      text: `${actor?.displayName ?? 'Ai đó'} vừa ghé vào ${row.room_title ?? 'một phòng'}`,
      gift: null,
    });
  }

  items.sort((a, b) => Date.parse(b.at) - Date.parse(a.at));
  return { items: items.slice(0, cap), sampledAt: iso(nowMs()) as string };
}

/** Test seam: expose the actor shape without importing lib/types elsewhere. */
export type RoomNowUserRow = UserRow;
