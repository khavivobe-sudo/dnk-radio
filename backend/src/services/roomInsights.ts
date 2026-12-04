/** Room insights: gift leaderboard + ended-room history (additive). */
import type { Db } from '../db/types.ts';
import { iso } from '../lib/clock.ts';
import { notFound } from '../lib/errors.ts';
import { loadRoomDtos, loadUserPublics, loadUserRows, type UserPublicDto } from '../lib/shapes.ts';
import { decodeCursor, encodeCursor, parsePageQuery } from '../lib/validate.ts';

export interface GiftLeaderboardItem {
  rank: number;
  user: UserPublicDto | null;
  diamonds: number;
  count: number;
}

/** GET /rooms/:id/gift-leaderboard — top gift senders in a room (real gift_events). */
export async function giftLeaderboard(
  db: Db,
  roomId: string,
  limitRaw: unknown,
): Promise<{ items: GiftLeaderboardItem[] }> {
  const room = await db.one('SELECT id FROM rooms WHERE id = ?', [roomId]);
  if (!room) throw notFound('Không tìm thấy phòng');
  let limit = 10;
  if (limitRaw !== undefined && limitRaw !== '') {
    const parsed = Number(limitRaw);
    if (Number.isFinite(parsed)) limit = Math.min(50, Math.max(1, Math.floor(parsed)));
  }
  const rows = await db.all<{ sender_id: string; diamonds: number; count: number }>(
    `SELECT g.sender_id,
            SUM(CASE WHEN COALESCE(g.paid_diamonds, 0) > 0 THEN g.paid_diamonds ELSE COALESCE(gi.diamonds, 0) * g.count END) AS diamonds,
            SUM(g.count) AS count
     FROM gift_events g
     LEFT JOIN gifts gi ON gi.code = g.gift_code
     WHERE g.room_id = ?
     GROUP BY g.sender_id
     ORDER BY diamonds DESC, count DESC
     LIMIT ?`,
    [roomId, limit],
  );
  const users = await loadUserPublics(db, rows.map((row) => row.sender_id));
  return {
    items: rows.map((row, index) => ({
      rank: index + 1,
      user: users.get(row.sender_id) ?? null,
      diamonds: Number(row.diamonds),
      count: Number(row.count),
    })),
  };
}

export interface RoomHistoryItem {
  id: string;
  title: string;
  topic: string;
  dj: { id: string; username: string; displayName: string; avatarUrl: string | null } | null;
  startedAt: string | null;
  endedAt: string | null;
  likeTotal: number;
  giftDiamondTotal: number;
  score: number;
  coverUrl: string | null;
}

interface HistoryRow {
  id: string;
  dj_id: string;
  title: string;
  topic: string;
  cover_url: string | null;
  status: string;
  peak_listeners: number;
  like_total: number;
  gift_diamond_total: number;
  score: number;
  started_at: number;
  ended_at: number | null;
}

/** GET /rooms/history — ended rooms, newest first, cursor paginated (public). */
export async function roomHistory(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: RoomHistoryItem[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = ["status = 'ended'"];
  const params: Array<string | number> = [];
  if (cursor) {
    conditions.push('(ended_at < ? OR (ended_at = ? AND id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<HistoryRow>(
    `SELECT * FROM rooms WHERE ${conditions.join(' AND ')} ORDER BY ended_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const end = rows.length > limit ? limit : rows.length;
  const pageRows = rows.slice(0, end);
  const djs = await loadUserRows(db, pageRows.map((row) => row.dj_id));
  const items = pageRows.map((row) => {
    const dj = djs.get(row.dj_id);
    return {
      id: row.id,
      title: row.title,
      topic: row.topic ?? '',
      dj: dj
        ? { id: dj.id, username: dj.username, displayName: dj.display_name, avatarUrl: dj.avatar_url ?? null }
        : null,
      startedAt: iso(row.started_at),
      endedAt: iso(row.ended_at),
      likeTotal: Number(row.like_total),
      giftDiamondTotal: Number(row.gift_diamond_total),
      score: Number(row.score),
      coverUrl: row.cover_url ?? null,
    };
  });
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = pageRows[pageRows.length - 1];
    nextCursor = encodeCursor({ k: Number(last.ended_at ?? last.started_at), id: last.id });
  }
  void loadRoomDtos;
  return { items, nextCursor };
}
