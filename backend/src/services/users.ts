/** Users, social graph (follow / blocks) and profile search. */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { getConfig } from '../config.ts';
import { isReservedUsername, requireText, sanitizeImageUrl, sanitizeText } from '../lib/sanitize.ts';
import { badRequest, conflict, forbidden, notFound } from '../lib/errors.ts';
import { id8, slug } from '../lib/ids.ts';
import {
  loadRoomDtos,
  loadUserPrivate,
  loadUserPublic,
  loadUserPublics,
  loadUserRows,
  type RoomRow,
  type UserPublicDto,
  type UserRow,
} from '../lib/shapes.ts';
import { DJ_OFFLINE_AFTER_MS } from '../jobs/roomReaper.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { actorOf, createNotification, type NotificationActor } from './notifications.ts';
import {
  assertCanViewProfile,
  canViewProfile,
  getPrivacy,
  onlineStatusVisible,
  privacyMap,
  type PrivacyDto,
} from './privacy.ts';

interface ViewerLike {
  id: string;
  role: string;
}

function isAdminViewer(viewer: ViewerLike): boolean {
  return viewer.role === 'admin' || viewer.role === 'superadmin';
}

/** Null out online/last-active fields for users who hide their online status. */
function applyOnlinePrivacy(
  items: UserPublicDto[],
  privacy: Map<string, PrivacyDto>,
  viewer: ViewerLike,
): UserPublicDto[] {
  for (const item of items) {
    const settings = privacy.get(item.id);
    if (!onlineStatusVisible(settings, viewer.id, item.id, viewer.role)) {
      item.isOnline = false;
      item.lastSeenAt = null;
      item.lastLogoutAt = null;
    }
  }
  return items;
}

const USERNAME_RE = /^[a-z0-9_]{3,24}$/;

export function normalizeUsername(raw: string): string {
  return raw.trim().toLowerCase();
}

export function assertUsername(raw: string): string {
  const username = normalizeUsername(raw);
  if (!USERNAME_RE.test(username)) {
    throw badRequest('Tên người dùng phải là 3-24 ký tự a-z, 0-9 hoặc dấu gạch dưới', {
      fields: { username: 'Tên người dùng phải là 3-24 ký tự a-z, 0-9 hoặc dấu gạch dưới' },
    });
  }
  return username;
}

function imagePolicy() {
  const c = getConfig();
  return {
    publicBaseUrl: c.publicBaseUrl,
    r2PublicBaseUrl: c.r2PublicBaseUrl,
    extraHosts: (process.env.AVATAR_HOST_ALLOWLIST ?? '').split(',').map((s) => s.trim()).filter(Boolean),
    isProd: c.isProd,
  };
}

/** Generate a unique username from an email/name seed. */
export async function generateUsername(db: Db, seed: string): Promise<string> {
  let base = slug(seed).replace(/-/g, '_') || 'user';
  if (base.length < 3) base = `${base}_dnk`;
  base = base.slice(0, 20);
  for (let i = 0; i < 20; i += 1) {
    const candidate = i === 0 ? base : `${base}${i}`.slice(0, 24);
    if (isReservedUsername(candidate)) continue;
    const exists = await db.one('SELECT id FROM users WHERE username = ?', [candidate]);
    if (!exists) return candidate;
  }
  return `${base}${Math.random().toString(36).slice(2, 6)}`.slice(0, 24);
}

export async function getUserRow(db: Db, userId: string): Promise<UserRow> {
  const row = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
  if (!row) throw notFound('Không tìm thấy người dùng');
  return row;
}

export async function getMe(db: Db, userId: string) {
  const user = await loadUserPrivate(db, userId);
  if (!user) throw notFound('Không tìm thấy người dùng');
  return user;
}

export interface UpdateProfileInput {
  displayName?: string | null;
  username?: string | null;
  bio?: string | null;
  avatarUrl?: string | null;
  coverUrl?: string | null;
}

export async function updateProfile(db: Db, userId: string, input: UpdateProfileInput) {
  const row = await getUserRow(db, userId);
  const updates: string[] = [];
  const params: Array<string | number | null> = [];

  if (input.displayName !== undefined && input.displayName !== null) {
    const displayName = requireText(input.displayName, 'displayName', 1, 40);
    updates.push('display_name = ?');
    params.push(displayName);
  }
  if (input.username !== undefined && input.username !== null) {
    const username = assertUsername(input.username);
    if (username !== row.username) {
      if (isReservedUsername(username)) throw conflict('Tên người dùng đã tồn tại');
      const taken = await db.one('SELECT id FROM users WHERE username = ? AND id <> ?', [username, userId]);
      if (taken) throw conflict('Tên người dùng đã tồn tại');
      updates.push('username = ?');
      params.push(username);
    }
  }
  if (input.bio !== undefined && input.bio !== null) {
    const bio = sanitizeText(input.bio, { multiline: true });
    if (bio.length > 200) throw badRequest('Tiểu sử tối đa 200 ký tự');
    updates.push('bio = ?');
    params.push(bio);
  }
  if (input.avatarUrl !== undefined) {
    updates.push('avatar_url = ?');
    params.push(sanitizeImageUrl(input.avatarUrl, imagePolicy(), 'avatarUrl'));
  }
  if (input.coverUrl !== undefined) {
    updates.push('cover_url = ?');
    params.push(sanitizeImageUrl(input.coverUrl, imagePolicy(), 'coverUrl'));
  }

  if (updates.length > 0) {
    updates.push('updated_at = ?');
    params.push(nowMs());
    params.push(userId);
    await db.run(`UPDATE users SET ${updates.join(', ')} WHERE id = ?`, params);
  }
  return getMe(db, userId);
}

export async function searchUsers(
  db: Db,
  viewer: ViewerLike,
  query: Record<string, unknown>,
): Promise<{ items: UserPublicDto[] }> {
  const q = typeof query.q === 'string' ? query.q.trim() : '';
  const limitRaw = Number(typeof query.limit === 'string' ? query.limit : 20);
  const limit = Number.isFinite(limitRaw) ? Math.min(50, Math.max(1, Math.floor(limitRaw))) : 20;
  if (q.length === 0) return { items: [] };
  const like = `%${q.toLowerCase()}%`;
  const rows = await db.all<UserRow>(
    `SELECT * FROM users WHERE is_banned = 0 AND deleted_at IS NULL
       AND (LOWER(username) LIKE ? OR LOWER(display_name) LIKE ? OR id LIKE ?)
     ORDER BY CASE WHEN LOWER(username) = ? THEN 0 ELSE 1 END, username LIMIT ?`,
    [like, like, `${id8(q.toLowerCase())}%`, q.toLowerCase(), limit],
  );
  const publics = await loadUserPublics(db, rows.map((r) => r.id), viewer.id, viewer.role);
  const privacy = await privacyMap(db, rows.map((r) => r.id));
  const items: UserPublicDto[] = [];
  for (const row of rows) {
    const dto = publics.get(row.id);
    if (!dto) continue;
    // Followers-only profiles are not discoverable by strangers; admins see all.
    if (!isAdminViewer(viewer) && viewer.id !== row.id) {
      const settings = privacy.get(row.id);
      if (settings?.whoCanSeeProfile === 'followers' && !dto.isFollowing) continue;
    }
    items.push(dto);
  }
  return { items: applyOnlinePrivacy(items, privacy, viewer) };
}

export async function getProfile(db: Db, viewer: ViewerLike, targetId: string) {
  const targetRow = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [targetId]);
  if (!targetRow || targetRow.deleted_at) throw notFound('Không tìm thấy người dùng');
  await assertCanViewProfile(db, viewer, targetId);
  const user = await loadUserPublic(db, targetId, viewer.id, viewer.role);
  if (!user) throw notFound('Không tìm thấy người dùng');
  const [postsCount, privacy] = await Promise.all([
    db.one<{ c: number }>('SELECT COUNT(*) AS c FROM posts WHERE author_id = ? AND deleted = 0', [targetId]),
    getPrivacy(db, targetId),
  ]);
  if (!onlineStatusVisible(privacy, viewer.id, targetId, viewer.role)) {
    user.isOnline = false;
    user.lastSeenAt = null;
    user.lastLogoutAt = null;
  }
  return {
    user,
    isFollowing: user.isFollowing,
    followerCount: user.followerCount,
    followingCount: user.followingCount,
    postsCount: Number(postsCount?.c ?? 0),
  };
}

async function assertFollowTarget(db: Db, viewerId: string, targetId: string): Promise<UserRow> {
  if (viewerId === targetId) throw badRequest('Không thể tự theo dõi chính mình');
  const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [targetId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  const blocked = await isBlockedEitherWay(db, viewerId, targetId);
  if (blocked) throw forbidden('Không thể theo dõi người dùng này');
  return target;
}

/** Follower/following counts of a user (target profile counts). */
async function followCounts(db: Db, userId: string): Promise<{ followerCount: number; followingCount: number }> {
  const [followers, following] = await Promise.all([
    db.one<{ c: number }>('SELECT COUNT(*) AS c FROM follows WHERE following_id = ?', [userId]),
    db.one<{ c: number }>('SELECT COUNT(*) AS c FROM follows WHERE follower_id = ?', [userId]),
  ]);
  return { followerCount: Number(followers?.c ?? 0), followingCount: Number(following?.c ?? 0) };
}

async function viewerActor(db: Db, viewerId: string): Promise<NotificationActor | null> {
  const row = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [viewerId]);
  return row ? actorOf(row) : null;
}

export async function followUser(db: Db, viewerId: string, targetId: string) {
  const target = await assertFollowTarget(db, viewerId, targetId);
  const now = nowMs();
  const actor = await viewerActor(db, viewerId);
  const inserted = await db.run(
    'INSERT INTO follows (follower_id, following_id, created_at) VALUES (?, ?, ?) ON CONFLICT (follower_id, following_id) DO NOTHING',
    [viewerId, targetId, now],
  );
  const counts = await followCounts(db, targetId);
  if (inserted.changes > 0) {
    await createNotification(db, {
      userId: targetId,
      type: 'follow',
      title: `${actor?.displayName ?? 'Ai đó'} đã theo dõi bạn`,
      body: 'Nhấn để xem hồ sơ của họ.',
      data: { userId: viewerId },
      actor,
    });
    // Live sidebar/rail refresh for the target (badge + follower count).
    emitUser(targetId, 'follow:new', {
      actor,
      follower: actor,
      isFollowing: true,
      followerCount: counts.followerCount,
    });
  }
  void target;
  return {
    following: true as const,
    isFollowing: true as const,
    followerCount: counts.followerCount,
    followingCount: counts.followingCount,
    actor,
  };
}

export async function unfollowUser(db: Db, viewerId: string, targetId: string) {
  if (viewerId === targetId) throw badRequest('Không thể bỏ theo dõi chính mình');
  const target = await db.one('SELECT id FROM users WHERE id = ?', [targetId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  const actor = await viewerActor(db, viewerId);
  const removed = await db.run('DELETE FROM follows WHERE follower_id = ? AND following_id = ?', [viewerId, targetId]);
  const counts = await followCounts(db, targetId);
  if (removed.changes > 0) {
    // No bell notification for an unfollow (privacy), but a live count/rail event.
    emitUser(targetId, 'follow:removed', {
      actor,
      followerId: viewerId,
      isFollowing: false,
      followerCount: counts.followerCount,
    });
  }
  return {
    following: false as const,
    isFollowing: false as const,
    followerCount: counts.followerCount,
    followingCount: counts.followingCount,
  };
}

export async function listFollowers(
  db: Db,
  targetId: string,
  viewer: ViewerLike,
  limit = 100,
): Promise<{ items: UserPublicDto[] }> {
  await assertCanViewProfile(db, viewer, targetId);
  const rows = await db.all<{ follower_id: string }>(
    'SELECT follower_id FROM follows WHERE following_id = ? ORDER BY created_at DESC LIMIT ?',
    [targetId, Math.min(200, Math.max(1, limit))],
  );
  const ids = rows.map((row) => row.follower_id);
  const [publics, privacy] = await Promise.all([
    loadUserPublics(db, ids, viewer.id, viewer.role),
    privacyMap(db, ids),
  ]);
  const items = rows.map((row) => publics.get(row.follower_id)!).filter(Boolean);
  return { items: applyOnlinePrivacy(items, privacy, viewer) };
}

export async function listFollowing(
  db: Db,
  targetId: string,
  viewer: ViewerLike,
  limit = 100,
): Promise<{ items: UserPublicDto[] }> {
  await assertCanViewProfile(db, viewer, targetId);
  const rows = await db.all<{ following_id: string }>(
    'SELECT following_id FROM follows WHERE follower_id = ? ORDER BY created_at DESC LIMIT ?',
    [targetId, Math.min(200, Math.max(1, limit))],
  );
  const ids = rows.map((row) => row.following_id);
  const [publics, privacy] = await Promise.all([
    loadUserPublics(db, ids, viewer.id, viewer.role),
    privacyMap(db, ids),
  ]);
  const items = rows.map((row) => publics.get(row.following_id)!).filter(Boolean);
  return { items: applyOnlinePrivacy(items, privacy, viewer) };
}

/** "Follow Live" rail — DJs I follow that are currently live (with room summary). */
export async function followingLive(
  db: Db,
  viewerId: string,
  limit = 50,
): Promise<{
  items: Array<{
    user: UserPublicDto;
    roomId: string;
    roomTitle: string;
    coverUrl: string | null;
    room: Awaited<ReturnType<typeof loadRoomDtos>>[number];
  }>;
}> {
  // Same ghost filter as `listRooms`: a room whose DJ stopped proving presence
  // more than 2 minutes ago must not appear in the "following, live now" rail
  // either. Without it a killed app kept showing up here long after `listRooms`
  // had already hidden the same room.
  const roomRows = await db.all<RoomRow>(
    `SELECT r.*
     FROM follows f JOIN rooms r ON r.dj_id = f.following_id AND r.status = 'live'
     WHERE f.follower_id = ?
       AND r.dj_id IN (SELECT id FROM users WHERE deleted_at IS NULL)
       AND r.dj_heartbeat_at IS NOT NULL
       AND r.dj_heartbeat_at >= ?
     ORDER BY r.started_at DESC LIMIT ?`,
    [viewerId, nowMs() - DJ_OFFLINE_AFTER_MS, Math.min(100, Math.max(1, limit))],
  );
  if (roomRows.length === 0) return { items: [] };
  const djIds = roomRows.map((row) => row.dj_id);
  const [publics, rooms, privacy] = await Promise.all([
    loadUserPublics(db, djIds, viewerId),
    loadRoomDtos(db, roomRows, viewerId),
    privacyMap(db, djIds),
  ]);
  const roomById = new Map(rooms.map((room) => [room.id, room]));
  return {
    items: roomRows.map((row) => {
      const user = publics.get(row.dj_id)!;
      const settings = privacy.get(row.dj_id);
      if (!onlineStatusVisible(settings, viewerId, row.dj_id)) {
        user.isOnline = false;
        user.lastSeenAt = null;
        user.lastLogoutAt = null;
      }
      return {
        user,
        roomId: row.id,
        roomTitle: row.title,
        coverUrl: row.cover_url ?? null,
        room: roomById.get(row.id)!,
      };
    }),
  };
}

export async function isBlockedEitherWay(db: Db, a: string, b: string): Promise<boolean> {
  const row = await db.one(
    `SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)`,
    [a, b, b, a],
  );
  return Boolean(row);
}

export async function listBlocks(db: Db, viewerId: string): Promise<{ items: UserPublicDto[] }> {
  const rows = await db.all<{ blocked_id: string }>(
    'SELECT blocked_id FROM blocks WHERE blocker_id = ? ORDER BY created_at DESC',
    [viewerId],
  );
  const publics = await loadUserPublics(db, rows.map((r) => r.blocked_id), viewerId);
  return { items: rows.map((r) => publics.get(r.blocked_id)!).filter(Boolean) };
}

export async function blockUser(db: Db, viewerId: string, targetId: string): Promise<{ blocked: true }> {
  if (viewerId === targetId) throw badRequest('Không thể tự chặn chính mình');
  const target = await db.one('SELECT id FROM users WHERE id = ?', [targetId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  await db.run('INSERT INTO blocks (blocker_id, blocked_id, created_at) VALUES (?, ?, ?) ON CONFLICT (blocker_id, blocked_id) DO NOTHING', [
    viewerId,
    targetId,
    nowMs(),
  ]);
  // Blocking also severs the follow edges.
  await db.run('DELETE FROM follows WHERE follower_id = ? AND following_id = ?', [viewerId, targetId]);
  await db.run('DELETE FROM follows WHERE follower_id = ? AND following_id = ?', [targetId, viewerId]);
  return { blocked: true };
}

export async function unblockUser(db: Db, viewerId: string, targetId: string): Promise<{ blocked: false }> {
  await db.run('DELETE FROM blocks WHERE blocker_id = ? AND blocked_id = ?', [viewerId, targetId]);
  return { blocked: false };
}
