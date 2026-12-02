/**
 * 24h stories (additive). Stories are visible to their author and followers whose
 * profile is viewable; `viewers` are never exposed publicly — the super-admin-only
 * endpoint `GET /insights/story-viewers/:id` reads `story_views`.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin, isGhostUser } from '../lib/roles.ts';
import { loadUserPublic, loadUserPublics, type UserPublicDto, type UserRow } from '../lib/shapes.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { canViewProfile } from './privacy.ts';

export const STORY_TTL_MS = 24 * 60 * 60_000;

export interface StoryDto {
  id: string;
  author: UserPublicDto | null;
  mediaUrl: string;
  caption: string;
  closeFriendsOnly: boolean;
  expiresAt: string;
  createdAt: string;
  viewedByMe: boolean;
}

interface StoryRow {
  id: string;
  author_id: string;
  media_url: string;
  caption: string;
  close_friends_only: number;
  expires_at: number;
  deleted: number;
  created_at: number;
}

const MEDIA_URL_RE = /^(https?:\/\/|\/uploads\/)/;

async function mapStories(db: Db, rows: StoryRow[], viewerId?: string | null): Promise<StoryDto[]> {
  if (rows.length === 0) return [];
  const authors = await loadUserPublics(db, rows.map((row) => row.author_id), viewerId);
  let seen = new Set<string>();
  if (viewerId) {
    const ids = rows.map((row) => `'${row.id}'`).join(',');
    const viewed = await db.all<{ story_id: string }>(
      `SELECT story_id FROM story_views WHERE viewer_id = ? AND story_id IN (${ids})`,
      [viewerId],
    );
    seen = new Set(viewed.map((row) => row.story_id));
  }
  return rows.map((row) => ({
    id: row.id,
    author: authors.get(row.author_id) ?? null,
    mediaUrl: row.media_url,
    caption: row.caption ?? '',
    closeFriendsOnly: Number(row.close_friends_only) === 1,
    expiresAt: iso(row.expires_at) as string,
    createdAt: iso(row.created_at) as string,
    viewedByMe: seen.has(row.id),
  }));
}

async function activeStoryRow(db: Db, storyId: string): Promise<StoryRow> {
  const row = await db.one<StoryRow>('SELECT * FROM stories WHERE id = ? AND deleted = 0', [storyId]);
  if (!row) throw notFound('Không tìm thấy tin');
  if (Number(row.expires_at) <= nowMs()) throw notFound('Không tìm thấy tin');
  return row;
}

async function isFollower(db: Db, followerId: string, authorId: string): Promise<boolean> {
  const row = await db.one('SELECT 1 AS x FROM follows WHERE follower_id = ? AND following_id = ?', [
    followerId,
    authorId,
  ]);
  return Boolean(row);
}

async function canSeeStory(db: Db, viewer: UserRow, row: StoryRow): Promise<boolean> {
  if (Number(row.deleted) === 1) return false;
  if (Number(row.expires_at) <= nowMs()) return false;
  if (row.author_id === viewer.id || isAdmin(viewer)) return true;
  if (Number(row.close_friends_only) === 1) return false; // no close-friends list yet → author-only
  if (!(await isFollower(db, viewer.id, row.author_id))) return false;
  return canViewProfile(db, viewer, row.author_id);
}

export async function createStory(
  db: Db,
  author: UserRow,
  input: { mediaUrl?: unknown; caption?: unknown; closeFriendsOnly?: unknown },
): Promise<{ story: StoryDto }> {
  const mediaUrl = typeof input.mediaUrl === 'string' ? input.mediaUrl.trim() : '';
  if (mediaUrl.length < 1 || mediaUrl.length > 2048) throw badRequest('mediaUrl không hợp lệ');
  if (!MEDIA_URL_RE.test(mediaUrl)) throw badRequest('mediaUrl phải là URL http(s) hoặc /uploads/…');
  const caption = typeof input.caption === 'string' ? input.caption.trim().slice(0, 300) : '';
  const closeFriendsOnly = input.closeFriendsOnly === true;
  const id = uuid();
  const now = nowMs();
  const expiresAt = now + STORY_TTL_MS;
  await db.run(
    `INSERT INTO stories (id, author_id, media_url, caption, close_friends_only, expires_at, deleted, created_at)
     VALUES (?, ?, ?, ?, ?, ?, 0, ?)`,
    [id, author.id, mediaUrl, caption, closeFriendsOnly ? 1 : 0, expiresAt, now],
  );
  const row = await db.one<StoryRow>('SELECT * FROM stories WHERE id = ?', [id]);
  const [story] = await mapStories(db, [row!], author.id);
  const followers = await db.all<{ follower_id: string }>('SELECT follower_id FROM follows WHERE following_id = ?', [
    author.id,
  ]);
  for (const follower of followers) emitUser(follower.follower_id, 'story:new', { story });
  return { story };
}

/** GET /stories/feed — own + followed authors, grouped by author, non-expired only. */
export async function storiesFeed(
  db: Db,
  viewer: UserRow,
): Promise<{ items: Array<{ author: UserPublicDto; stories: StoryDto[] }> }> {
  const now = nowMs();
  const authorRows = await db.all<{ id: string }>(
    `SELECT id FROM users WHERE id = ? OR id IN (SELECT following_id FROM follows WHERE follower_id = ?)`,
    [viewer.id, viewer.id],
  );
  const groups: Array<{ author: UserPublicDto; stories: StoryDto[]; lastAt: number }> = [];
  for (const author of authorRows) {
    const rows = await db.all<StoryRow>(
      'SELECT * FROM stories WHERE author_id = ? AND deleted = 0 AND expires_at > ? ORDER BY created_at ASC',
      [author.id, now],
    );
    if (rows.length === 0) continue;
    if (author.id !== viewer.id && !(await canViewProfile(db, viewer, author.id))) continue;
    const visible = author.id === viewer.id ? rows : rows.filter((row) => Number(row.close_friends_only) !== 1);
    if (visible.length === 0) continue;
    const stories = await mapStories(db, visible, viewer.id);
    if (stories.length === 0) continue;
    const authorPublic = await loadUserPublic(db, author.id, viewer.id);
    if (!authorPublic) continue;
    groups.push({
      author: authorPublic,
      stories,
      lastAt: Math.max(...visible.map((row) => Number(row.created_at))),
    });
  }
  groups.sort((a, b) => b.lastAt - a.lastAt);
  return { items: groups.map((group) => ({ author: group.author, stories: group.stories })) };
}
export async function getStory(db: Db, viewer: UserRow, storyId: string): Promise<{ story: StoryDto }> {
  const row = await activeStoryRow(db, storyId);
  if (!(await canSeeStory(db, viewer, row))) throw notFound('Không tìm thấy tin');
  const [story] = await mapStories(db, [row], viewer.id);
  return { story };
}

export async function viewStory(
  db: Db,
  viewer: UserRow,
  storyId: string,
): Promise<{ ok: true; viewedAt: string }> {
  const row = await activeStoryRow(db, storyId);
  if (!(await canSeeStory(db, viewer, row))) throw notFound('Không tìm thấy tin');
  const now = nowMs();
  // Ghost admins stay invisible even in the super-admin viewer list.
  if (!isGhostUser(viewer)) {
    await db.run(
      `INSERT INTO story_views (story_id, viewer_id, viewed_at) VALUES (?, ?, ?)
       ON CONFLICT (story_id, viewer_id) DO UPDATE SET viewed_at = excluded.viewed_at`,
      [storyId, viewer.id, now],
    );
  }
  return { ok: true, viewedAt: iso(now) as string };
}

export async function deleteStory(db: Db, actor: UserRow, storyId: string): Promise<{ ok: true }> {
  const row = await db.one<StoryRow>('SELECT * FROM stories WHERE id = ? AND deleted = 0', [storyId]);
  if (!row) throw notFound('Không tìm thấy tin');
  if (row.author_id !== actor.id && !isAdmin(actor)) throw forbidden('Bạn không thể xoá tin này');
  await db.run('UPDATE stories SET deleted = 1 WHERE id = ?', [storyId]);
  return { ok: true };
}

/** Super-admin-only insight: who viewed a story. Never exposed in public shapes. */
export async function storyViewers(
  db: Db,
  storyId: string,
  limit = 100,
): Promise<{ items: Array<{ user: UserPublicDto | null; viewedAt: string | null }>; viewerCount: number }> {
  const story = await db.one('SELECT id FROM stories WHERE id = ?', [storyId]);
  if (!story) throw notFound('Không tìm thấy tin');
  const rows = await db.all<{ viewer_id: string; viewed_at: number }>(
    'SELECT viewer_id, viewed_at FROM story_views WHERE story_id = ? ORDER BY viewed_at DESC LIMIT ?',
    [storyId, limit],
  );
  const total = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM story_views WHERE story_id = ?', [storyId]);
  const users = rows.length > 0 ? await loadUserPublics(db, rows.map((row) => row.viewer_id)) : new Map();
  return {
    items: rows.map((row) => ({ user: users.get(row.viewer_id) ?? null, viewedAt: iso(row.viewed_at) })),
    viewerCount: Number(total?.c ?? 0),
  };
}
