/**
 * Community layer (v3.5.0, additive): discovery, trending, suggested users,
 * activity feed, people-nearby, six-emoji reactions, share counting and the
 * "most loved" leaderboard.
 *
 * Design notes
 * ------------
 *  - **Reuse over rewrite.** Post/comment/save DTOs and the hashtag extractor
 *    come from `services/instagram.ts` + `lib/shapes.ts`; follow/block rules
 *    come from `services/users.ts`; live presence comes from
 *    `realtime/presence.ts`. Nothing here duplicates those rules, so a block or
 *    an archived post behaves exactly like it does on the existing surfaces.
 *  - **One tally, one place.** `post_reactions` is the source of truth; the
 *    denormalised `posts.reaction_counts` JSON is recomputed from it inside the
 *    same transaction, so it can never drift. `posts.like_count` is kept in
 *    sync for the legacy client (and for `explore`'s ranking) — a reaction of
 *    any type counts as one "like" in that column.
 *  - **Discovery is read-only and cheap.** Every list is bounded and batched
 *    (no N+1): one query per collection, then one `loadUserPublics` call.
 */
import type { Db } from '../db/types.ts';
import { DJ_OFFLINE_AFTER_MS } from '../jobs/roomReaper.ts';
import { DAY_MS, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import {
  flag,
  loadPostDtos,
  loadRoomDtos,
  loadUserPublics,
  loadUserRows,
  type PostDto,
  type PostRow,
  type RoomDto,
  type RoomRow,
  type UserPublicDto,
  type UserRow,
} from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { presence } from '../realtime/presence.ts';
import { attachPostMentions } from './mentions.ts';
import { actorOf, createNotification } from './notifications.ts';
import { canViewPost } from './posts.ts';
import { privacyMap } from './privacy.ts';

/** The six reactions the app paints. Order is the on-screen picker order. */
export const REACTION_TYPES = ['like', 'love', 'haha', 'wow', 'sad', 'angry'] as const;

export type ReactionType = (typeof REACTION_TYPES)[number];

export type ReactionCounts = Record<ReactionType, number>;

function isReactionType(value: unknown): value is ReactionType {
  return typeof value === 'string' && (REACTION_TYPES as readonly string[]).includes(value);
}

export function emptyReactionCounts(): ReactionCounts {
  return { like: 0, love: 0, haha: 0, wow: 0, sad: 0, angry: 0 };
}

/** Tolerant parse of `posts.reaction_counts` (legacy rows store `{}`/NULL). */
export function parseReactionCounts(raw: unknown): ReactionCounts {
  const out = emptyReactionCounts();
  if (typeof raw !== 'string' || raw.length === 0) return out;
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return out;
  }
  if (!parsed || typeof parsed !== 'object') return out;
  for (const [key, value] of Object.entries(parsed as Record<string, unknown>)) {
    if (!isReactionType(key)) continue;
    const n = Number(value);
    if (Number.isFinite(n) && n > 0) out[key] = Math.floor(n);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Discover
// ---------------------------------------------------------------------------

export interface TrendingHashtagDto {
  tag: string;
  postCount: number;
  /** Signed change vs the previous window of the same length. */
  delta: number;
  /** `'up' | 'down' | 'flat'` — precomputed so the chip never has to guess. */
  direction: 'up' | 'down' | 'flat';
}

export interface DiscoverStats {
  liveNow: number;
  onlineNow: number;
  postsToday: number;
}

export interface DiscoverResult {
  trendingHashtags: TrendingHashtagDto[];
  suggestedUsers: UserPublicDto[];
  activeRooms: RoomDto[];
  topPosts: PostDto[];
  stats: DiscoverStats;
  /** Present for signed-in viewers: what the bell should show. */
  unreadNotifications: number;
  generatedAt: string;
}

export interface TrendingWindow {
  window: '24h' | '7d';
  limit: number;
  since: number;
  previousSince: number;
}

/**
 * `?window=24h|7d&limit=` → resolved window. Anything unknown falls back to
 * `7d` (the historical `trendingHashtags` behaviour) instead of throwing, so an
 * old client never breaks.
 */
export function resolveTrendingWindow(query: Record<string, unknown>): TrendingWindow {
  const rawWindow = Array.isArray(query.window) ? query.window[0] : query.window;
  const window: '24h' | '7d' = rawWindow === '24h' ? '24h' : '7d';
  const { limit } = parsePageQuery({ limit: query.limit }, 12, 30);
  const span = window === '24h' ? DAY_MS : 7 * DAY_MS;
  const now = nowMs();
  return { window, limit, since: now - span, previousSince: now - 2 * span };
}

/** Hashtags with a signed delta against the previous window of equal length. */
export async function trending(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ window: '24h' | '7d'; since: string; items: TrendingHashtagDto[] }> {
  const resolved = resolveTrendingWindow(query);
  const counts = new Map<string, { current: number; previous: number }>();

  // One query, two windows: CASE WHEN picks which bucket each post falls into.
  const rows = await db.all<{ tag: string; bucket: number; post_count: number }>(
    `SELECT h.tag AS tag,
            CASE WHEN p.created_at >= ? THEN 1 ELSE 0 END AS bucket,
            COUNT(*) AS post_count
       FROM post_hashtags h JOIN posts p ON p.id = h.post_id
      WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ?
        AND COALESCE(p.visibility, 'public') = 'public'
        AND (p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
        ))
      GROUP BY h.tag, bucket`,
    [resolved.since, resolved.previousSince],
  );
  for (const row of rows) {
    const entry = counts.get(row.tag) ?? { current: 0, previous: 0 };
    const n = Number(row.post_count);
    if (Number(row.bucket) === 1) entry.current += n;
    else entry.previous += n;
    counts.set(row.tag, entry);
  }

  const items: TrendingHashtagDto[] = [...counts.entries()]
    .sort((a, b) => {
      if (b[1].current !== a[1].current) return b[1].current - a[1].current;
      return a[0].localeCompare(b[0]);
    })
    .slice(0, resolved.limit)
    .map(([tag, entry]) => {
      const delta = entry.current - entry.previous;
      return {
        tag,
        postCount: entry.current,
        delta,
        direction: delta > 0 ? 'up' : delta < 0 ? 'down' : 'flat',
      };
    });

  return { window: resolved.window, since: new Date(resolved.since).toISOString(), items };
}

/**
 * Users worth following: not me, not already followed, not blocked either way,
 * not banned/deleted, and *recently active* (posted or went live in 30 days).
 * Ranked by a cheap activity score so the rail feels alive.
 */
export async function suggestedUsers(
  db: Db,
  viewerId: string,
  query: Record<string, unknown>,
): Promise<{ items: UserPublicDto[] }> {
  const { limit } = parsePageQuery({ limit: query.limit }, 10, 30);
  const activeSince = nowMs() - 30 * DAY_MS;
  const heartbeatCutoff = nowMs() - DJ_OFFLINE_AFTER_MS;

  // Wrapped in a subquery because PostgreSQL rejects SELECT-list aliases
  // inside ORDER BY expressions (`column "is_live" does not exist`).
  const rows = await db.all<{
    id: string;
    username: string;
    post_count: number;
    follower_count: number;
    last_post_at: number | null;
    is_live: number;
  }>(
    `SELECT *
       FROM (
         SELECT u.id AS id,
                u.username AS username,
                (SELECT COUNT(*) FROM posts p
                  WHERE p.author_id = u.id AND p.deleted = 0 AND p.archived_at IS NULL
                    AND p.created_at >= ?) AS post_count,
                (SELECT COUNT(*) FROM follows f WHERE f.following_id = u.id) AS follower_count,
                (SELECT MAX(p.created_at) FROM posts p
                  WHERE p.author_id = u.id AND p.deleted = 0 AND p.archived_at IS NULL) AS last_post_at,
                (SELECT COUNT(*) FROM rooms r
                  WHERE r.dj_id = u.id AND r.status = 'live'
                    AND r.dj_heartbeat_at IS NOT NULL AND r.dj_heartbeat_at >= ?) AS is_live
           FROM users u
          WHERE u.id <> ?
            AND u.deleted_at IS NULL
            AND u.is_banned = 0
            AND u.id NOT IN (SELECT following_id FROM follows WHERE follower_id = ?)
            AND u.id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)
            AND u.id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)
       ) AS ranked
      ORDER BY (ranked.is_live * 6 + ranked.post_count * 3 + ranked.follower_count) DESC,
               COALESCE(ranked.last_post_at, 0) DESC,
               ranked.username ASC
      LIMIT ?`,
    [activeSince, heartbeatCutoff, viewerId, viewerId, viewerId, viewerId, limit * 4],
  );

  // Keep only users that actually did something recently, then trim to `limit`.
  const active = rows.filter((row) => Number(row.is_live) > 0 || (row.last_post_at ?? 0) >= activeSince || Number(row.post_count) > 0);
  const picked = (active.length > 0 ? active : rows).slice(0, limit);
  const publics = await loadUserPublics(db, picked.map((row) => row.id), viewerId);
  const privacy = await privacyMap(db, picked.map((row) => row.id));

  const viewer = await db.one<{ role: string }>('SELECT role FROM users WHERE id = ?', [viewerId]);
  const viewerRole = viewer?.role ?? 'user';
  const items: UserPublicDto[] = [];
  for (const row of picked) {
    const dto = publics.get(row.id);
    if (!dto) continue;
    // A "followers only" profile is not discoverable by a stranger.
    const settings = privacy.get(row.id);
    if (settings?.whoCanSeeProfile === 'followers' && viewerRole !== 'admin' && viewerRole !== 'superadmin') continue;
    items.push(dto);
  }
  return { items };
}

// ---------------------------------------------------------------------------
// Activity feed
// ---------------------------------------------------------------------------

export interface ActivityActorDto {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
}

export interface ActivityItemDto {
  /** Stable synthetic id (`<kind>:<sourceId>`) — safe for list keys. */
  id: string;
  kind: 'follow' | 'like' | 'reaction' | 'comment' | 'reply' | 'gift' | 'mention';
  actor: ActivityActorDto | null;
  /** Post the activity happened on (null for follows / gifts). */
  postId: string | null;
  commentId: string | null;
  roomId: string | null;
  /** Short human line, already in Vietnamese, e.g. "đã thả ❤️". */
  action: string;
  /** Snippet of the target content, when there is one. */
  excerpt: string;
  /** Gift emoji/name for `gift` items. */
  giftName: string | null;
  giftEmoji: string | null;
  createdAt: string;
  read: boolean;
}

interface ActivityCursor {
  /** Epoch-ms of the last item. */
  t: number;
  /** Tie-breaker: `<kind>:<sourceId>`. */
  id: string;
}

function encodeActivityCursor(cursor: ActivityCursor): string {
  return Buffer.from(JSON.stringify(cursor), 'utf8').toString('base64url');
}

function decodeActivityCursor(raw: string | null): ActivityCursor | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<ActivityCursor>;
    if (typeof parsed.t !== 'number' || typeof parsed.id !== 'string' || !parsed.id) throw new Error('bad');
    return { t: parsed.t, id: parsed.id };
  } catch {
    throw badRequest('cursor không hợp lệ');
  }
}

function excerptOf(text: string | null | undefined, max = 90): string {
  const clean = String(text ?? '').replace(/\s+/g, ' ').trim();
  return clean.length > max ? `${clean.slice(0, max)}…` : clean;
}

const REACTION_GLYPH: Record<ReactionType, string> = {
  like: '👍',
  love: '❤️',
  haha: '😆',
  wow: '😮',
  sad: '😢',
  angry: '😠',
};

/**
 * `GET /social/activity` — everything that happened *to me*: new followers,
 * likes/reactions on my posts, comments and replies, gifts I received, and
 * mentions. Assembled from the existing tables (no new write path), newest
 * first, with a stable `(createdAt, id)` cursor.
 */
export async function activityFeed(
  db: Db,
  viewerId: string,
  query: Record<string, unknown>,
): Promise<{ items: ActivityItemDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeActivityCursor(rawCursor);
  // Fetch `limit + 1` per source, then merge — cheap and always enough to fill
  // one page because every source is already DESC ordered.
  const fetchN = limit + 1;

  const [followRows, reactionRows, commentRows, giftRows, mentionRows] = await Promise.all([
    db.all<{ follower_id: string; created_at: number }>(
      'SELECT follower_id, created_at FROM follows WHERE following_id = ? ORDER BY created_at DESC LIMIT ?',
      [viewerId, fetchN],
    ),
    db.all<{ post_id: string; user_id: string; type: string; created_at: number; content: string }>(
      `SELECT r.post_id, r.user_id, r.type, r.created_at, p.content
         FROM post_reactions r JOIN posts p ON p.id = r.post_id
        WHERE p.author_id = ? AND p.deleted = 0 AND r.user_id <> ?
        ORDER BY r.created_at DESC LIMIT ?`,
      [viewerId, viewerId, fetchN],
    ),
    db.all<{
      id: string;
      post_id: string;
      author_id: string;
      content: string;
      parent_id: string | null;
      created_at: number;
      post_author: string;
    }>(
      `SELECT c.id, c.post_id, c.author_id, c.content, c.parent_id, c.created_at, p.author_id AS post_author
         FROM comments c JOIN posts p ON p.id = c.post_id
        WHERE c.deleted = 0 AND c.author_id <> ? AND p.deleted = 0
          AND (p.author_id = ? OR c.parent_id IN (SELECT id FROM comments WHERE author_id = ? AND deleted = 0))
        ORDER BY c.created_at DESC LIMIT ?`,
      [viewerId, viewerId, viewerId, fetchN],
    ),
    db.all<{ id: string; sender_id: string; gift_code: string; count: number; room_id: string; created_at: number }>(
      `SELECT id, sender_id, gift_code, count, room_id, created_at FROM gift_events
        WHERE receiver_id = ? AND sender_id <> ? ORDER BY created_at DESC LIMIT ?`,
      [viewerId, viewerId, fetchN],
    ),
    db.all<{ id: string; user_id: string; title: string; body: string; data: string; created_at: number }>(
      `SELECT id, user_id, title, body, data, created_at FROM notifications
        WHERE user_id = ? AND type = 'mention' ORDER BY created_at DESC LIMIT ?`,
      [viewerId, fetchN],
    ),
  ]);

  const giftCodes = [...new Set(giftRows.map((row) => row.gift_code))];
  const giftDefs = new Map<string, { name: string; emoji: string }>();
  if (giftCodes.length > 0) {
    const placeholders = giftCodes.map(() => '?').join(',');
    const rows = await db.all<{ code: string; name: string; emoji: string }>(
      `SELECT code, name, emoji FROM gifts WHERE code IN (${placeholders})`,
      giftCodes,
    );
    for (const row of rows) giftDefs.set(row.code, { name: row.name, emoji: row.emoji ?? '🎁' });
  }

  const actorIds = [
    ...followRows.map((row) => row.follower_id),
    ...reactionRows.map((row) => row.user_id),
    ...commentRows.map((row) => row.author_id),
    ...giftRows.map((row) => row.sender_id),
  ];
  const actors = await loadUserRows(db, actorIds);
  const actorDto = (id: string): ActivityActorDto | null => {
    const row = actors.get(id);
    if (!row) return null;
    return {
      id: row.id,
      username: row.username,
      displayName: row.display_name || row.username,
      avatarUrl: row.avatar_url ?? null,
    };
  };

  const items: ActivityItemDto[] = [];

  for (const row of followRows) {
    items.push({
      id: `follow:${row.follower_id}:${row.created_at}`,
      kind: 'follow',
      actor: actorDto(row.follower_id),
      postId: null,
      commentId: null,
      roomId: null,
      action: 'đã theo dõi bạn',
      excerpt: '',
      giftName: null,
      giftEmoji: null,
      createdAt: new Date(row.created_at).toISOString(),
      read: true,
    });
  }

  for (const row of reactionRows) {
    const type = isReactionType(row.type) ? row.type : 'like';
    items.push({
      id: `reaction:${row.post_id}:${row.user_id}:${row.created_at}`,
      kind: 'reaction',
      actor: actorDto(row.user_id),
      postId: row.post_id,
      commentId: null,
      roomId: null,
      action: `đã thả ${REACTION_GLYPH[type]} "${type}" lên bài viết của bạn`,
      excerpt: excerptOf(row.content),
      giftName: null,
      giftEmoji: null,
      createdAt: new Date(row.created_at).toISOString(),
      read: true,
    });
  }

  for (const row of commentRows) {
    const isReply = Boolean(row.parent_id);
    items.push({
      id: `comment:${row.id}`,
      kind: isReply ? 'reply' : 'comment',
      actor: actorDto(row.author_id),
      postId: row.post_id,
      commentId: row.id,
      roomId: null,
      action: isReply ? 'đã trả lời bình luận của bạn' : 'đã bình luận về bài viết của bạn',
      excerpt: excerptOf(row.content),
      giftName: null,
      giftEmoji: null,
      createdAt: new Date(row.created_at).toISOString(),
      read: true,
    });
  }

  for (const row of giftRows) {
    const def = giftDefs.get(row.gift_code);
    items.push({
      id: `gift:${row.id}`,
      kind: 'gift',
      actor: actorDto(row.sender_id),
      postId: null,
      commentId: null,
      roomId: row.room_id,
      action: `đã tặng bạn ${Number(row.count) > 1 ? `${row.count}× ` : ''}${def?.name ?? row.gift_code}`,
      excerpt: '',
      giftName: def?.name ?? row.gift_code,
      giftEmoji: def?.emoji ?? '🎁',
      createdAt: new Date(row.created_at).toISOString(),
      read: true,
    });
  }

  for (const row of mentionRows) {
    let data: Record<string, unknown> = {};
    try {
      data = JSON.parse(row.data) as Record<string, unknown>;
    } catch {
      data = {};
    }
    const actorRaw = data.actor as { id?: string } | undefined;
    items.push({
      id: `mention:${row.id}`,
      kind: 'mention',
      actor: actorRaw?.id ? actorDto(actorRaw.id) : null,
      postId: typeof data.postId === 'string' ? data.postId : null,
      commentId: typeof data.commentId === 'string' ? data.commentId : null,
      roomId: null,
      action: 'đã nhắc đến bạn',
      excerpt: excerptOf(row.body || row.title),
      giftName: null,
      giftEmoji: null,
      createdAt: new Date(row.created_at).toISOString(),
      read: true,
    });
  }

  items.sort((a, b) => {
    const ta = Date.parse(a.createdAt);
    const tb = Date.parse(b.createdAt);
    if (tb !== ta) return tb - ta;
    return a.id < b.id ? 1 : a.id > b.id ? -1 : 0;
  });

  // Cursor filter: strictly "older than (t, id)".
  const filtered = cursor
    ? items.filter((item) => {
        const t = Date.parse(item.createdAt);
        if (t < cursor.t) return true;
        if (t === cursor.t && item.id < cursor.id) return true;
        return false;
      })
    : items;

  const pageItems = filtered.slice(0, limit);
  let nextCursor: string | null = null;
  if (filtered.length > limit) {
    const last = pageItems[pageItems.length - 1];
    nextCursor = encodeActivityCursor({ t: Date.parse(last.createdAt), id: last.id });
  }
  return { items: pageItems, nextCursor };
}

// ---------------------------------------------------------------------------
// People nearby
// ---------------------------------------------------------------------------

export interface PeopleNearbyResult {
  online: UserPublicDto[];
  rooms: RoomDto[];
  onlineNow: number;
}

/**
 * `GET /social/people-nearby` — who is online right now (from the in-memory
 * presence store) plus every room currently live. Presence is authoritative and
 * ephemeral: it only knows about rooms, never about "app is open but idle".
 */
export async function peopleNearby(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<PeopleNearbyResult> {
  const { limit } = parsePageQuery({ limit: query.limit }, 12, 30);
  const liveRooms = await db.all<RoomRow>(
    `SELECT * FROM rooms
      WHERE status = 'live'
        AND dj_heartbeat_at IS NOT NULL
        AND dj_heartbeat_at >= ?
      ORDER BY score DESC, started_at DESC LIMIT ?`,
    [nowMs() - DJ_OFFLINE_AFTER_MS, limit],
  );

  // Union of every visible viewer across live rooms, plus DJs.
  const ids = new Set<string>();
  for (const room of liveRooms) {
    ids.add(room.dj_id);
    for (const id of presence.userIds(room.id)) ids.add(id);
  }
  if (viewerId) ids.delete(viewerId);
  const candidateIds = [...ids].slice(0, limit * 3);
  const publics = await loadUserPublics(db, candidateIds, viewerId);
  const online = candidateIds
    .map((id) => publics.get(id))
    .filter((dto): dto is UserPublicDto => Boolean(dto));

  return {
    online,
    rooms: await loadRoomDtos(db, liveRooms, viewerId),
    onlineNow: new Set([...presenceUserIds(liveRooms)]).size,
  };
}

function presenceUserIds(rooms: RoomRow[]): string[] {
  const out: string[] = [];
  for (const room of rooms) out.push(...presence.userIds(room.id));
  return out;
}

// ---------------------------------------------------------------------------
// Reactions
// ---------------------------------------------------------------------------

export interface ReactionAvatarDto {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
  vipTier: number;
  type: ReactionType;
  createdAt?: number;
}

export interface ReactionStateDto {
  counts: ReactionCounts;
  mine: ReactionType | null;
  /** Sum of every emoji — the number shown next to the heart. */
  total: number;
  /** Legacy `likeCount` kept in sync (one per reacting user). */
  likeCount: number;
  /** Reacting users (most recent first), enriched for both stacked avatars and the full "Who liked" sheet. */
  avatars: ReactionAvatarDto[];
  /** Alias for `avatars` for explicit clarity on the likers list UI. */
  users?: ReactionAvatarDto[];
  /** True when additional likers exist beyond `offset + limit`. */
  hasMore?: boolean;
}

async function loadPostRowForReaction(db: Db, postId: string, viewerId?: string | null): Promise<PostRow> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  if (Number(row.archived_at ?? 0) > 0 && row.author_id !== viewerId) throw notFound('Không tìm thấy bài viết');
  if (!(await canViewPost(db, row, viewerId))) {
    throw forbidden('Bạn không có quyền truy cập bài viết riêng tư này');
  }
  return row;
}

async function reactionRowsFor(db: Db, postId: string): Promise<Array<{ user_id: string; type: string; created_at: number }>> {
  const [rxRows, legacyRows] = await Promise.all([
    db.all<{ user_id: string; type: string; created_at: number }>(
      'SELECT user_id, type, created_at FROM post_reactions WHERE post_id = ? ORDER BY created_at DESC',
      [postId],
    ),
    db.all<{ user_id: string; created_at: number }>(
      'SELECT user_id, created_at FROM post_likes WHERE post_id = ? ORDER BY created_at DESC',
      [postId],
    ),
  ]);
  if (legacyRows.length === 0) return rxRows;
  const seen = new Set(rxRows.map((r) => r.user_id));
  const merged = [...rxRows];
  for (const row of legacyRows) {
    if (seen.has(row.user_id)) continue;
    seen.add(row.user_id);
    merged.push({ user_id: row.user_id, type: 'like', created_at: Number(row.created_at ?? 0) });
  }
  merged.sort((a, b) => Number(b.created_at ?? 0) - Number(a.created_at ?? 0));
  return merged;
}

function countsFromRows(rows: Array<{ type: string }>): ReactionCounts {
  const counts = emptyReactionCounts();
  for (const row of rows) if (isReactionType(row.type)) counts[row.type] += 1;
  return counts;
}

/** `GET /social/posts/:id/reactions` */
export async function postReactions(
  db: Db,
  viewerId: string | null,
  postId: string,
  query: Record<string, unknown>,
): Promise<ReactionStateDto> {
  await loadPostRowForReaction(db, postId, viewerId);
  let rows = await reactionRowsFor(db, postId);

  // Respect bi-directional block rules so blocked accounts never leak into liker lists.
  if (viewerId && rows.length > 0) {
    const blockedRows = await db.all<{ blocker_id: string; blocked_id: string }>(
      'SELECT blocker_id, blocked_id FROM blocks WHERE blocker_id = ? OR blocked_id = ?',
      [viewerId, viewerId],
    );
    if (blockedRows.length > 0) {
      const blockedSet = new Set<string>();
      for (const b of blockedRows) {
        if (b.blocker_id === viewerId) blockedSet.add(b.blocked_id);
        else blockedSet.add(b.blocker_id);
      }
      rows = rows.filter((r) => !blockedSet.has(r.user_id));
    }
  }

  const counts = countsFromRows(rows);
  const mineRow = viewerId ? rows.find((row) => row.user_id === viewerId) : undefined;
  const mine = mineRow && isReactionType(mineRow.type) ? mineRow.type : null;

  const rawLimit = Number(query?.limit ?? 50);
  const limit = Number.isFinite(rawLimit) ? Math.max(1, Math.min(200, Math.trunc(rawLimit))) : 50;
  const rawOffset = Number(query?.offset ?? 0);
  const offset = Number.isFinite(rawOffset) ? Math.max(0, Math.trunc(rawOffset)) : 0;

  const avatarRows = rows.slice(offset, offset + limit);
  const hasMore = offset + avatarRows.length < rows.length;
  const users = await loadUserPublics(db, avatarRows.map((row) => row.user_id), viewerId);
  const avatars: ReactionAvatarDto[] = [];
  for (const row of avatarRows) {
    const user = users.get(row.user_id);
    if (!user) continue;
    avatars.push({
      id: user.id,
      username: user.username,
      displayName: user.displayName,
      avatarUrl: user.avatarUrl,
      vipTier: Number(user.vipTier ?? 0),
      type: isReactionType(row.type) ? row.type : 'like',
      createdAt: Number(row.created_at ?? 0),
    });
  }

  const total = Object.values(counts).reduce((sum, n) => sum + n, 0);
  return { counts, mine, total, likeCount: total, avatars, users: avatars, hasMore };
}

/**
 * Copy any legacy `post_likes` rows for `postId` into `post_reactions` inside
 * the active transaction so unified tallies never lose pre-existing likes.
 */
async function backfillPostLikesInTx(tx: Db, postId: string): Promise<void> {
  if (tx.driver === 'postgres') {
    await tx.run(
      `INSERT INTO post_reactions (post_id, user_id, type, created_at)
       SELECT post_id, user_id, 'like', created_at
         FROM post_likes
        WHERE post_id = ?
       ON CONFLICT (post_id, user_id) DO NOTHING`,
      [postId],
    );
  } else {
    await tx.run(
      `INSERT OR IGNORE INTO post_reactions (post_id, user_id, type, created_at)
       SELECT post_id, user_id, 'like', created_at
         FROM post_likes
        WHERE post_id = ?`,
      [postId],
    );
  }
}

/**
 * Recompute `posts.reaction_counts` + `posts.like_count` from `post_reactions`
 * strictly inside the caller's write transaction so concurrent reactions never
 * race and `post_likes` is never wiped.
 */
async function syncReactionTallyTx(tx: Db, postId: string): Promise<ReactionCounts> {
  const rows = await tx.all<{ type: string }>(
    'SELECT type FROM post_reactions WHERE post_id = ?',
    [postId],
  );
  const counts = countsFromRows(rows);
  const total = Object.values(counts).reduce((sum, n) => sum + n, 0);
  await tx.run('UPDATE posts SET reaction_counts = ?, like_count = ? WHERE id = ?', [
    JSON.stringify(counts),
    total,
    postId,
  ]);
  return counts;
}

/**
 * `POST /social/posts/:id/reaction` — set/replace my reaction.
 *
 * Switching `like → love` is an UPDATE (one row per user), so the tally can
 * never double count; `post_reactions`, `post_likes`, `posts.reaction_counts`,
 * and `posts.like_count` are kept strictly in sync inside a single immediate
 * transaction.
 */
export async function reactToPost(
  db: Db,
  actor: UserRow,
  postId: string,
  type: unknown,
): Promise<ReactionStateDto & { changedFrom: ReactionType | null }> {
  if (!isReactionType(type)) {
    throw badRequest(`Cảm xúc phải là một trong: ${REACTION_TYPES.join(', ')}`);
  }
  const post = await loadPostRowForReaction(db, postId, actor.id);
  const now = nowMs();

  const { previous } = await db.tx(
    async (tx) => {
      if (tx.driver === 'postgres') {
        await tx.one('SELECT id FROM posts WHERE id = ? FOR UPDATE', [postId]);
      }
      await backfillPostLikesInTx(tx, postId);
      const existing = await tx.one<{ type: string }>(
        'SELECT type FROM post_reactions WHERE post_id = ? AND user_id = ?',
        [postId, actor.id],
      );
      const prev = existing && isReactionType(existing.type) ? existing.type : null;

      await tx.run(
        `INSERT INTO post_reactions (post_id, user_id, type, created_at) VALUES (?, ?, ?, ?)
         ON CONFLICT (post_id, user_id) DO UPDATE SET type = excluded.type, created_at = excluded.created_at`,
        [postId, actor.id, type, now],
      );
      await tx.run(
        'INSERT INTO post_likes (post_id, user_id, created_at) VALUES (?, ?, ?) ON CONFLICT (post_id, user_id) DO NOTHING',
        [postId, actor.id, now],
      );
      await syncReactionTallyTx(tx, postId);
      return { previous: prev };
    },
    { immediate: true },
  );

  // A brand-new reaction notifies the author; switching emoji does not spam.
  if (previous === null && post.author_id !== actor.id) {
    await createNotification(db, {
      userId: post.author_id,
      type: 'like',
      title: `${actorOf(actor).displayName} đã thả ${REACTION_GLYPH[type]} lên bài viết của bạn`,
      body: excerptOf(post.content, 120),
      data: { postId, reaction: type },
      actor: actorOf(actor),
    });
  }

  const state = await postReactions(db, actor.id, postId, {});
  return { ...state, changedFrom: previous };
}

/** `DELETE /social/posts/:id/reaction` — remove my reaction entirely. */
export async function unreactToPost(
  db: Db,
  userId: string,
  postId: string,
): Promise<ReactionStateDto> {
  await loadPostRowForReaction(db, postId, userId);
  await db.tx(
    async (tx) => {
      if (tx.driver === 'postgres') {
        await tx.one('SELECT id FROM posts WHERE id = ? FOR UPDATE', [postId]);
      }
      await backfillPostLikesInTx(tx, postId);
      await tx.run('DELETE FROM post_reactions WHERE post_id = ? AND user_id = ?', [postId, userId]);
      await tx.run('DELETE FROM post_likes WHERE post_id = ? AND user_id = ?', [postId, userId]);
      await syncReactionTallyTx(tx, postId);
    },
    { immediate: true },
  );
  return postReactions(db, userId, postId, {});
}

/**
 * Total reactions for a set of posts (one query) — used by the feed so each
 * card can paint its reaction bar without a request per card.
 */
export async function loadReactionSummaries(
  db: Db,
  postIds: string[],
  viewerId?: string | null,
): Promise<
  Map<
    string,
    { counts: ReactionCounts; mine: ReactionType | null; total: number; shareCount: number; saved: boolean }
  >
> {
  const out = new Map<
    string,
    { counts: ReactionCounts; mine: ReactionType | null; total: number; shareCount: number; saved: boolean }
  >();
  const unique = [...new Set(postIds.filter(Boolean))].slice(0, 100);
  if (unique.length === 0) return out;
  const placeholders = unique.map(() => '?').join(',');
  const [rows, shareRows, savedRows] = await Promise.all([
    db.all<{ post_id: string; user_id: string; type: string }>(
      `SELECT post_id, user_id, type FROM post_reactions WHERE post_id IN (${placeholders})`,
      unique,
    ),
    db.all<{ post_id: string; c: number }>(
      `SELECT id AS post_id, COALESCE(share_count, 0) AS c FROM posts WHERE id IN (${placeholders})`,
      unique,
    ),
    viewerId
      ? db.all<{ post_id: string }>(
          `SELECT post_id FROM post_saves WHERE user_id = ? AND post_id IN (${placeholders})`,
          [viewerId, ...unique],
        )
      : Promise.resolve([] as Array<{ post_id: string }>),
  ]);
  const shareByPost = new Map(shareRows.map((row) => [row.post_id, Number(row.c)]));
  const savedSet = new Set(savedRows.map((row) => row.post_id));

  for (const postId of unique) {
    out.set(postId, {
      counts: emptyReactionCounts(),
      mine: null,
      total: 0,
      shareCount: shareByPost.get(postId) ?? 0,
      saved: savedSet.has(postId),
    });
  }
  for (const row of rows) {
    const entry = out.get(row.post_id);
    if (!entry) continue;
    if (isReactionType(row.type)) entry.counts[row.type] += 1;
    entry.total += 1;
    if (viewerId && row.user_id === viewerId && isReactionType(row.type)) entry.mine = row.type;
  }
  return out;
}

/**
 * `GET /social/reactions?postIds=a,b,c` — batch hydration for a whole feed page.
 *
 * Purely additive convenience over `/social/posts/:id/reactions`: the app would
 * otherwise fire one request per visible card. Unknown ids are simply absent
 * from the result (never an error), and at most 100 ids are honoured.
 */
export async function batchReactionSummaries(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<{
  items: Record<
    string,
    { counts: ReactionCounts; mine: ReactionType | null; total: number; shareCount: number; saved: boolean }
  >;
}> {
  const raw = Array.isArray(query.postIds) ? query.postIds.join(',') : String(query.postIds ?? '');
  const postIds = raw
    .split(',')
    .map((id) => id.trim())
    .filter(Boolean)
    .slice(0, 100);
  const map = await loadReactionSummaries(db, postIds, viewerId);
  return { items: Object.fromEntries(map) };
}

// ---------------------------------------------------------------------------
// Share
// ---------------------------------------------------------------------------

export interface ShareResult {
  shareUrl: string;
  shareCount: number;
  channel: string;
}

const SHARE_CHANNELS = new Set(['dm', 'link', 'feed', 'story', 'copy']);

/**
 * `POST /social/posts/:id/share` — count one share and hand back the URL.
 *
 * Writes to `post_shares` (the audit trail the existing share endpoint already
 * uses, `channel='link'` counting) **and** bumps `posts.share_count`, which is
 * what the post card reads.
 */
export async function sharePostToChannel(
  db: Db,
  config: { publicBaseUrl: string },
  actor: UserRow,
  postId: string,
  channel: unknown,
): Promise<ShareResult> {
  const post = await loadPostRowForReaction(db, postId, actor.id);
  const resolvedChannel = typeof channel === 'string' && SHARE_CHANNELS.has(channel) ? channel : 'link';
  const shareUrl = `${config.publicBaseUrl}/p/${post.id}`;
  const now = nowMs();
  const shareCount = await db.tx(
    async (tx) => {
      await tx.run(
        'INSERT INTO post_shares (id, post_id, user_id, channel, conversation_id, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        [uuid(), post.id, actor.id, resolvedChannel === 'copy' ? 'link' : resolvedChannel, null, now],
      );
      await tx.run('UPDATE posts SET share_count = COALESCE(share_count, 0) + 1 WHERE id = ?', [post.id]);
      const row = await tx.one<{ share_count: number }>('SELECT share_count FROM posts WHERE id = ?', [post.id]);
      return Number(row?.share_count ?? 0);
    },
    { immediate: true },
  );
  return { shareUrl, shareCount, channel: resolvedChannel };
}

// ---------------------------------------------------------------------------
// Leaderboard
// ---------------------------------------------------------------------------

export interface SocialLeaderboardEntry {
  rank: number;
  user: UserPublicDto;
  score: number;
  reactions: number;
  comments: number;
  giftsReceived: number;
  posts: number;
}

/**
 * `GET /social/leaderboard?period=week` — "most loved" people, i.e. the users
 * whose *content* collected the most affection in the window.
 */
export async function socialLeaderboard(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<{ period: string; since: string | null; items: SocialLeaderboardEntry[] }> {
  const rawPeriod = Array.isArray(query.period) ? query.period[0] : query.period;
  const period = rawPeriod === 'day' || rawPeriod === 'all' ? rawPeriod : 'week';
  const { limit } = parsePageQuery({ limit: query.limit }, 10, 50);
  const now = nowMs();
  const since = period === 'day' ? now - DAY_MS : period === 'week' ? now - 7 * DAY_MS : 0;
  const sinceParams = since > 0 ? [since] : [];

  // Every query below filters on an explicit table alias — `created_at` exists
  // on both sides of each join, so an unqualified column is ambiguous on SQLite.
  const reactionRows = await db.all<{ author_id: string; c: number }>(
    `SELECT p.author_id AS author_id, COUNT(*) AS c
       FROM post_reactions r JOIN posts p ON p.id = r.post_id
      WHERE p.deleted = 0${since > 0 ? ' AND r.created_at >= ?' : ''}
      GROUP BY p.author_id`,
    sinceParams,
  );
  const commentRows = await db.all<{ author_id: string; c: number }>(
    `SELECT p.author_id AS author_id, COUNT(*) AS c
       FROM comments c JOIN posts p ON p.id = c.post_id
      WHERE c.deleted = 0 AND p.deleted = 0${since > 0 ? ' AND c.created_at >= ?' : ''}
      GROUP BY p.author_id`,
    sinceParams,
  );
  const giftRows = await db.all<{ receiver_id: string; c: number }>(
    `SELECT receiver_id, COUNT(*) AS c FROM gift_events
      WHERE 1 = 1${since > 0 ? ' AND created_at >= ?' : ''}
      GROUP BY receiver_id`,
    sinceParams,
  );
  const postRows = await db.all<{ author_id: string; c: number }>(
    `SELECT author_id, COUNT(*) AS c FROM posts
      WHERE deleted = 0 AND archived_at IS NULL${since > 0 ? ' AND created_at >= ?' : ''}
      GROUP BY author_id`,
    sinceParams,
  );

  const score = new Map<string, { reactions: number; comments: number; giftsReceived: number; posts: number }>();
  const ensure = (id: string) => {
    const entry = score.get(id) ?? { reactions: 0, comments: 0, giftsReceived: 0, posts: 0 };
    score.set(id, entry);
    return entry;
  };
  for (const row of reactionRows) ensure(row.author_id).reactions += Number(row.c);
  for (const row of commentRows) ensure(row.author_id).comments += Number(row.c);
  for (const row of giftRows) ensure(row.receiver_id).giftsReceived += Number(row.c);
  for (const row of postRows) ensure(row.author_id).posts += Number(row.c);

  const ranked = [...score.entries()]
    .map(([id, entry]) => ({
      id,
      ...entry,
      total: entry.reactions * 3 + entry.comments * 2 + entry.giftsReceived * 5 + entry.posts,
    }))
    .filter((entry) => entry.total > 0)
    .sort((a, b) => b.total - a.total || a.id.localeCompare(b.id))
    .slice(0, limit);

  const publics = await loadUserPublics(db, ranked.map((entry) => entry.id), viewerId);
  const items: SocialLeaderboardEntry[] = [];
  for (const entry of ranked) {
    const user = publics.get(entry.id);
    if (!user || user.isBanned) continue;
    items.push({
      rank: items.length + 1,
      user,
      score: entry.total,
      reactions: entry.reactions,
      comments: entry.comments,
      giftsReceived: entry.giftsReceived,
      posts: entry.posts,
    });
  }
  return { period, since: since > 0 ? new Date(since).toISOString() : null, items };
}

// ---------------------------------------------------------------------------
// Discover aggregate
// ---------------------------------------------------------------------------

/** One round-trip for the Discover page: hashtags + people + rooms + posts. */
export async function discover(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<DiscoverResult> {
  const tagLimit = (() => {
    const { limit } = parsePageQuery({ limit: query.limit }, 12, 30);
    return limit;
  })();
  const [tags, liveRooms] = await Promise.all([
    trending(db, { limit: tagLimit, window: query.window }).catch(() => ({ window: '7d' as const, since: '', items: [] })),
    db.all<RoomRow>(
      `SELECT * FROM rooms
        WHERE status = 'live'
          AND dj_heartbeat_at IS NOT NULL
          AND dj_heartbeat_at >= ?
        ORDER BY score DESC, started_at DESC LIMIT 6`,
      [nowMs() - DJ_OFFLINE_AFTER_MS],
    ),
  ]);

  const activeRooms = await loadRoomDtos(db, liveRooms, viewerId);

  // Top posts: most reactions in the last 7 days, falling back to newest when
  // nobody has reacted yet (a brand-new community must not look empty).
  const topRows = await db.all<PostRow>(
    `SELECT p.* FROM posts p
      WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ?
        AND COALESCE(p.visibility, 'public') = 'public'
        AND (p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
        ))
      ORDER BY p.like_count DESC, p.comment_count DESC, p.created_at DESC LIMIT 9`,
    [nowMs() - 7 * DAY_MS],
  );
  const fallbackRows =
    topRows.length > 0
      ? topRows
      : await db.all<PostRow>(
          `SELECT p.* FROM posts p
            WHERE p.deleted = 0 AND p.archived_at IS NULL
              AND COALESCE(p.visibility, 'public') = 'public'
              AND (p.community_id IS NULL OR NOT EXISTS (
                SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
              ))
            ORDER BY p.created_at DESC LIMIT 9`,
        );
  const topPosts = await attachPostMentions(db, await loadPostDtos(db, fallbackRows, viewerId));

  const [liveNowRow, postsTodayRow, unreadRow] = await Promise.all([
    db.one<{ c: number }>(
      `SELECT COUNT(*) AS c FROM rooms
        WHERE status = 'live' AND dj_heartbeat_at IS NOT NULL AND dj_heartbeat_at >= ?`,
      [nowMs() - DJ_OFFLINE_AFTER_MS],
    ),
    db.one<{ c: number }>(
      'SELECT COUNT(*) AS c FROM posts WHERE deleted = 0 AND created_at >= ?',
      [startOfTodayMs()],
    ),
    viewerId
      ? db.one<{ c: number }>('SELECT COUNT(*) AS c FROM notifications WHERE user_id = ? AND read = 0', [viewerId])
      : Promise.resolve({ c: 0 }),
  ]);

  const onlineNow = new Set([...presenceUserIds(liveRooms)]).size;

  const suggested = viewerId
    ? await suggestedUsers(db, viewerId, { limit: 10 }).catch(() => ({ items: [] as UserPublicDto[] }))
    : { items: [] as UserPublicDto[] };

  return {
    trendingHashtags: tags.items,
    suggestedUsers: suggested.items,
    activeRooms,
    topPosts,
    stats: {
      liveNow: Number(liveNowRow?.c ?? 0),
      onlineNow,
      postsToday: Number(postsTodayRow?.c ?? 0),
    },
    unreadNotifications: Number(unreadRow?.c ?? 0),
    generatedAt: new Date(nowMs()).toISOString(),
  };
}

/** Epoch-ms of local midnight — "bài hôm nay" is a local-day metric. */
function startOfTodayMs(): number {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
}

// ---------------------------------------------------------------------------
// Feed tabs ("Thịnh hành" + enriched post payloads)
// ---------------------------------------------------------------------------

/**
 * `GET /social/trending-posts` — the "Thịnh hành" feed tab: public posts ranked
 * by engagement in the last 7 days.
 */
export async function trendingPosts(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = [
    'p.deleted = 0',
    'p.archived_at IS NULL',
    'p.created_at >= ?',
    "COALESCE(p.visibility, 'public') = 'public'",
    `(p.community_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
      ))`,
  ];
  const params: Array<string | number> = [nowMs() - 7 * DAY_MS];
  if (cursor) {
    conditions.push('(p.like_count < ? OR (p.like_count = ? AND p.id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p WHERE ${conditions.join(' AND ')}
      ORDER BY p.like_count DESC, p.comment_count DESC, p.created_at DESC, p.id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = Buffer.from(JSON.stringify({ k: Number(last.like_count), id: last.id }), 'utf8').toString('base64url');
  }
  return { items: await attachPostMentions(db, await loadPostDtos(db, page, viewerId)), nextCursor };
}

// ---------------------------------------------------------------------------
// Hashtag pages (v3.6.0, additive)
// ---------------------------------------------------------------------------
//
// The existing `GET /hashtags/:tag/posts` (instagram.ts) already answers "which
// posts carry this tag". A hashtag *page* needs three things that query cannot
// give cheaply:
//
//  * `postCount` — the true size of the tag, not just the current page;
//  * `topPosts`  — the all-time best performers (the page's "Hàng đầu" tab);
//  * `relatedTags` — tags that co-occur with this one, i.e. the same community;
//
// plus a type-ahead (`GET /social/hashtags?q=`) for the composer and the search
// bar. Everything is bounded and batched: one count, one page, one co-occurrence
// query. Nothing here writes.

/** Max tags returned by the type-ahead. */
export const HASHTAG_SUGGEST_LIMIT = 10;

/** Max co-occurring tags reported for a hashtag page. */
export const RELATED_HASHTAG_LIMIT = 8;

export interface HashtagPageDto {
  tag: string;
  postCount: number;
  /** Posts ranked by likes over the last 30 days — the "Hàng đầu" tab seed. */
  topPosts: PostDto[];
  /** Tags that appear on the same posts, most frequent first. */
  relatedTags: Array<{ tag: string; postCount: number }>;
}

/**
 * `GET /social/hashtags/:tag` — the hashtag page payload.
 *
 * `postCount` counts every live post carrying the tag (all time), while
 * `topPosts` ranks only the last 30 days so a veteran tag still surfaces fresh
 * material instead of the same 2024 winners. Both exclude deleted/archived rows
 * exactly like every other read surface.
 */
export async function hashtagPage(
  db: Db,
  viewerId: string | null,
  rawTag: string,
  query: Record<string, unknown>,
): Promise<HashtagPageDto> {
  const tag = normalizeHashtagTag(rawTag);
  const { limit } = parsePageQuery(query, 12, 30);

  const publicPostFilter = `AND COALESCE(p.visibility, 'public') = 'public'
      AND (p.community_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
      ))`;

  const total = await db.one<{ c: number }>(
    `SELECT COUNT(*) AS c FROM post_hashtags h JOIN posts p ON p.id = h.post_id
      WHERE h.tag = ? AND p.deleted = 0 AND p.archived_at IS NULL ${publicPostFilter}`,
    [tag],
  );

  const topRows = await db.all<PostRow>(
    `SELECT p.* FROM posts p JOIN post_hashtags h ON h.post_id = p.id
      WHERE h.tag = ? AND p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ? ${publicPostFilter}
      ORDER BY p.like_count DESC, p.comment_count DESC, p.created_at DESC, p.id DESC
      LIMIT ?`,
    [tag, nowMs() - 30 * DAY_MS, limit],
  );

  // Co-occurrence: other tags on the same posts. `<> ?` drops the tag itself so
  // a page never lists "#jazz" under "#jazz".
  const relatedRows = await db.all<{ tag: string; post_count: number }>(
    `SELECT other.tag AS tag, COUNT(*) AS post_count
       FROM post_hashtags mine
       JOIN post_hashtags other ON other.post_id = mine.post_id AND other.tag <> mine.tag
       JOIN posts p ON p.id = mine.post_id
      WHERE mine.tag = ? AND p.deleted = 0 AND p.archived_at IS NULL ${publicPostFilter}
      GROUP BY other.tag
      ORDER BY post_count DESC, other.tag ASC
      LIMIT ?`,
    [tag, RELATED_HASHTAG_LIMIT],
  );

  return {
    tag,
    postCount: Number(total?.c ?? 0),
    topPosts: await attachPostMentions(db, await loadPostDtos(db, topRows, viewerId)),
    relatedTags: relatedRows.map((row) => ({ tag: row.tag, postCount: Number(row.post_count) })),
  };
}

/**
 * `GET /social/hashtags?q=` — type-ahead over tags actually used by live posts.
 *
 * Prefix matches rank above substring matches (typing `#ja` should suggest
 * `jazz` before `jazzfest2024`), then by post count, so the suggestion list is
 * both predictable and popular. An empty query returns the trending tags, which
 * is what a freshly-focused composer should show.
 */
export async function suggestHashtags(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ q: string; items: Array<{ tag: string; postCount: number }> }> {
  const q = normalizeHashtagQuery(query);
  if (q.length === 0) {
    const hot = await db.all<{ tag: string; post_count: number }>(
      `SELECT h.tag AS tag, COUNT(*) AS post_count
         FROM post_hashtags h JOIN posts p ON p.id = h.post_id
        WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ?
        GROUP BY h.tag ORDER BY post_count DESC, h.tag ASC LIMIT ?`,
      [nowMs() - 7 * DAY_MS, HASHTAG_SUGGEST_LIMIT],
    );
    return {
      q,
      items: hot.map((row) => ({ tag: row.tag, postCount: Number(row.post_count) })),
    };
  }

  // `LIKE` is case-insensitive for ASCII on both drivers; tags are stored
  // lowercased, and the query is lowercased too, so `%` + escaped input works.
  const needle = `%${q.replace(/[%_\\]/g, (ch) => `\\${ch}`)}%`;
  const rows = await db.all<{ tag: string; post_count: number; started: number }>(
    `SELECT h.tag AS tag, COUNT(*) AS post_count,
            CASE WHEN h.tag LIKE ? THEN 1 ELSE 0 END AS started
       FROM post_hashtags h JOIN posts p ON p.id = h.post_id
      WHERE p.deleted = 0 AND p.archived_at IS NULL AND h.tag LIKE ? ESCAPE '\\'
      GROUP BY h.tag, started
      ORDER BY started DESC, post_count DESC, h.tag ASC
      LIMIT ?`,
    [`${q.replace(/[%_\\]/g, (ch) => `\\${ch}`)}%`, needle, HASHTAG_SUGGEST_LIMIT],
  );
  return {
    q,
    items: rows.map((row) => ({ tag: row.tag, postCount: Number(row.post_count) })),
  };
}

/** `#Jazz` / `  jazz ` → `jazz`; rejects empty or absurdly long input. */
export function normalizeHashtagTag(raw: unknown): string {
  const tag = String(raw ?? '')
    .trim()
    .replace(/^#/, '')
    .toLowerCase();
  if (tag.length < 1 || tag.length > 50) throw badRequest('Hashtag không hợp lệ');
  return tag;
}

/** Free-text query for the type-ahead: lowercased, `#` stripped, capped at 50. */
export function normalizeHashtagQuery(query: Record<string, unknown>): string {
  const raw = Array.isArray(query.q) ? query.q[0] : query.q;
  return String(raw ?? '')
    .trim()
    .replace(/^#/, '')
    .toLowerCase()
    .slice(0, 50);
}

// ---------------------------------------------------------------------------
// Trending v2 (v3.6.0, additive)
// ---------------------------------------------------------------------------
/**
 * `GET /social/trending-v2` — one call for the whole Explore header.
 *
 * The v1 `/trending` only returns hashtags. The client's trending tab also wants
 * the posts and people behind those tags, plus the music currently being played
 * in live rooms (the "sounds" shelf). Composing all four here keeps Explore to a
 * single round-trip instead of four.
 *
 * Every sub-list is best-effort: a missing table (old database) yields an empty
 * list rather than failing the whole response.
 */
export async function trendingV2(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<{
  window: '24h' | '7d';
  hashtags: TrendingHashtagDto[];
  posts: PostDto[];
  users: UserPublicDto[];
  sounds: Array<{ url: string; title: string; roomId: string | null; roomTitle: string | null }>;
}> {
  const resolved = resolveTrendingWindow(query);
  const trend = await trending(db, query);

  const postRows = await db.all<PostRow>(
    `SELECT p.* FROM posts p
      WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ?
        AND COALESCE(p.visibility, 'public') = 'public'
        AND (p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
        ))
      ORDER BY p.like_count DESC, p.comment_count DESC, p.created_at DESC, p.id DESC
      LIMIT ?`,
    [resolved.since, resolved.limit],
  );

  // People: recently active authors, ranked by the engagement their posts earned
  // in the window. Bounded by the same limit so the sheet stays one screen.
  const userRows = await db.all<{ author_id: string; score: number }>(
    `SELECT author_id, SUM(like_count + comment_count) AS score
       FROM posts
      WHERE deleted = 0 AND archived_at IS NULL AND created_at >= ?
      GROUP BY author_id
      ORDER BY score DESC, author_id ASC
      LIMIT ?`,
    [resolved.since, resolved.limit],
  );
  const userMap = userRows.length > 0
    ? await loadUserPublics(db, userRows.map((row) => row.author_id), viewerId)
    : new Map<string, UserPublicDto>();
  const users = userRows
    .map((row) => userMap.get(row.author_id))
    .filter((user): user is UserPublicDto => Boolean(user));

  // Sounds: what live rooms are playing right now. `room_music` is the single
  // source of truth (see migrations), and a room without a track simply has no
  // row, so this can never throw on an old database.
  let sounds: Array<{ url: string; title: string; roomId: string | null; roomTitle: string | null }> = [];
  try {
    const soundRows = await db.all<{ url: string; title: string; room_id: string | null; room_title: string | null }>(
      `SELECT m.url AS url, m.title AS title, m.room_id AS room_id, r.title AS room_title
         FROM room_music m LEFT JOIN rooms r ON r.id = m.room_id
        WHERE m.playing = 1
        ORDER BY m.updated_at DESC
        LIMIT ?`,
      [resolved.limit],
    );
    sounds = soundRows.map((row) => ({
      url: row.url,
      title: row.title,
      roomId: row.room_id ?? null,
      roomTitle: row.room_title ?? null,
    }));
  } catch {
    // Older database without `room_music`: the shelf is simply absent.
  }

  return {
    window: resolved.window,
    hashtags: trend.items,
    posts: await attachPostMentions(db, await loadPostDtos(db, postRows, viewerId)),
    users,
    sounds,
  };
}

// ---------------------------------------------------------------------------
// Helpers re-exported for the routes layer
// ---------------------------------------------------------------------------

export { REACTION_GLYPH };
