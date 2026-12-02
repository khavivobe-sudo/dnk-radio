/**
 * Hidden insights — data that only the two super-admins may see.
 *
 * Every reader in this service is mounted behind `requireSuperAdmin`; the write
 * helpers are best-effort hooks called from normal read paths and never add
 * fields to public responses.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { notFound } from '../lib/errors.ts';
import { isGhostUser } from '../lib/roles.ts';
import {
  loadUserPublics,
  mapNotification,
  type NotificationDto,
  type NotificationRow,
  type UserPublicDto,
} from '../lib/shapes.ts';
import { presence } from '../realtime/presence.ts';

interface VisitorUserRow {
  role: string;
  ghost_mode: number | null;
}

export interface ProfileVisitorDto {
  user: UserPublicDto | null;
  visitedAt: string | null;
}

export interface PostViewerDto {
  user: UserPublicDto | null;
  viewedAt: string | null;
}

export interface RoomInsightsDto {
  roomId: string;
  peakListeners: number;
  currentListeners: number;
  uniqueViewers: number;
  lurkers: UserPublicDto[];
  ghostCount: number;
}

export type HiddenNotificationDto = NotificationDto & { user: UserPublicDto | null };

/**
 * Records “X viewed Y's profile”. Ghost admins are deliberately NOT recorded —
 * a ghost must stay invisible even to the super-admin insight panels.
 */
export async function recordProfileVisit(db: Db, profileId: string, visitorId: string): Promise<void> {
  if (!profileId || !visitorId || profileId === visitorId) return;
  try {
    const visitor = await db.one<VisitorUserRow>('SELECT role, ghost_mode FROM users WHERE id = ?', [visitorId]);
    if (!visitor || isGhostUser(visitor)) return;
    await db.run(
      `INSERT INTO profile_visits (profile_id, visitor_id, visited_at) VALUES (?, ?, ?)
       ON CONFLICT (profile_id, visitor_id) DO UPDATE SET visited_at = excluded.visited_at`,
      [profileId, visitorId, nowMs()],
    );
  } catch {
    // Insight tracking must never break the normal request path.
  }
}

/** Records “X opened post Y”. Ghost admins are not recorded (same rule). */
export async function recordPostView(db: Db, postId: string, viewerId: string): Promise<void> {
  if (!postId || !viewerId) return;
  try {
    const viewer = await db.one<VisitorUserRow>('SELECT role, ghost_mode FROM users WHERE id = ?', [viewerId]);
    if (!viewer || isGhostUser(viewer)) return;
    await db.run(
      `INSERT INTO post_views (post_id, viewer_id, viewed_at) VALUES (?, ?, ?)
       ON CONFLICT (post_id, viewer_id) DO UPDATE SET viewed_at = excluded.viewed_at`,
      [postId, viewerId, nowMs()],
    );
  } catch {
    // best effort
  }
}

/** Who visited this profile (most recent first). Super-admin only. */
export async function listProfileVisitors(
  db: Db,
  profileId: string,
  limit = 20,
): Promise<{ items: ProfileVisitorDto[] }> {
  const rows = await db.all<{ visitor_id: string; visited_at: number }>(
    `SELECT visitor_id, visited_at FROM profile_visits
     WHERE profile_id = ? ORDER BY visited_at DESC LIMIT ?`,
    [profileId, limit],
  );
  if (rows.length === 0) return { items: [] };
  const users = await loadUserPublics(db, rows.map((row) => row.visitor_id));
  return {
    items: rows.map((row) => ({
      user: users.get(row.visitor_id) ?? null,
      visitedAt: iso(Number(row.visited_at)),
    })),
  };
}

/** Who opened this post (the app's “who viewed the tin” surface). Super-admin only. */
export async function listPostViewers(
  db: Db,
  postId: string,
  limit = 20,
): Promise<{ items: PostViewerDto[]; viewerCount: number }> {
  const rows = await db.all<{ viewer_id: string; viewed_at: number }>(
    `SELECT viewer_id, viewed_at FROM post_views
     WHERE post_id = ? ORDER BY viewed_at DESC LIMIT ?`,
    [postId, limit],
  );
  const total = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM post_views WHERE post_id = ?', [postId]);
  const users = rows.length > 0 ? await loadUserPublics(db, rows.map((row) => row.viewer_id)) : new Map();
  return {
    items: rows.map((row) => ({
      user: users.get(row.viewer_id) ?? null,
      viewedAt: iso(Number(row.viewed_at)),
    })),
    viewerCount: Number(total?.c ?? 0),
  };
}

/**
 * Room analytics: real peak (maintained by the rooms service), current listeners
 * from the presence registry, real unique joiners (persisted join messages) and
 * “lurkers” = present viewers who never spoke in the room. `ghostCount` is the
 * number of ghost admins currently inside (never their identities).
 */
export async function roomInsights(db: Db, roomId: string): Promise<RoomInsightsDto> {
  const room = await db.one<{ id: string; peak_listeners: number; status: string }>(
    'SELECT id, peak_listeners, status FROM rooms WHERE id = ?',
    [roomId],
  );
  if (!room) throw notFound('Không tìm thấy phòng');

  const viewerIds = presence.userIds(roomId);
  const currentListeners = presence.count(roomId);

  const joinRows = await db.all<{ user_id: string }>(
    `SELECT DISTINCT user_id FROM messages
     WHERE room_id = ? AND type = 'join' AND user_id IS NOT NULL`,
    [roomId],
  );
  const chatRows = await db.all<{ user_id: string }>(
    `SELECT DISTINCT user_id FROM messages
     WHERE room_id = ? AND user_id IS NOT NULL AND type NOT IN ('join', 'system')`,
    [roomId],
  );
  const seatRows = await db.all<{ user_id: string }>(
    'SELECT user_id FROM seats WHERE room_id = ? AND user_id IS NOT NULL',
    [roomId],
  );
  const chatters = new Set(chatRows.map((row) => row.user_id));
  const seats = new Set(seatRows.map((row) => row.user_id));
  const lurkerIds = viewerIds.filter((id) => !chatters.has(id) && !seats.has(id));
  const lurkers = lurkerIds.length > 0 ? await loadUserPublics(db, lurkerIds) : new Map();

  return {
    roomId,
    peakListeners: Number(room.peak_listeners ?? 0),
    currentListeners,
    uniqueViewers: joinRows.length,
    lurkers: lurkerIds
      .map((id) => lurkers.get(id))
      .filter((user): user is UserPublicDto => Boolean(user)),
    ghostCount: presence.ghostCount(roomId),
  };
}

/** Recent notifications across ALL accounts — the hidden/debug inbox. */
export async function listHiddenNotifications(
  db: Db,
  limit = 20,
): Promise<{ items: HiddenNotificationDto[] }> {
  const rows = await db.all<NotificationRow>(
    'SELECT * FROM notifications ORDER BY created_at DESC LIMIT ?',
    [limit],
  );
  if (rows.length === 0) return { items: [] };
  const users = await loadUserPublics(db, [...new Set(rows.map((row) => row.user_id))]);
  return {
    items: rows.map((row) => ({
      ...mapNotification(row),
      user: users.get(row.user_id) ?? null,
    })),
  };
}
