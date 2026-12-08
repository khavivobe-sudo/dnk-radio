/**
 * Instagram layer (additive): explore ranking, hashtags, saves, archive,
 * comment likes. All queries exclude deleted + archived posts.
 */
import { getConfig, type Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { decodeCursor, encodeCursor, parsePageQuery } from '../lib/validate.ts';
import {
  loadCommentDtos,
  loadPostDtos,
  type CommentDto,
  type CommentRow,
  type PostDto,
  type PostRow,
  type UserRow,
} from '../lib/shapes.ts';
import { actorOf, createNotification } from './notifications.ts';
import { attachCommentMentions, attachPostMentions } from './mentions.ts';
import { gridScore, type RankWeights } from './communityGrid.ts';
import { canViewPost } from './posts.ts';

const HASHTAG_RE = /#([\p{L}\p{N}_]{1,50})/gu;

/** `#NhạcCổĐiển #music` → `['nhạccổđiển','music']` (lowercased, deduped, max 20). */
export function extractHashtags(content: string): string[] {
  const tags: string[] = [];
  const seen = new Set<string>();
  for (const match of content.matchAll(HASHTAG_RE)) {
    const tag = match[1].toLowerCase();
    if (!tag || seen.has(tag)) continue;
    seen.add(tag);
    tags.push(tag);
    if (tags.length >= 20) break;
  }
  return tags;
}

export function normalizeTag(raw: string): string {
  const tag = String(raw ?? '')
    .trim()
    .replace(/^#/, '')
    .toLowerCase();
  if (tag.length < 1 || tag.length > 50) throw badRequest('Hashtag không hợp lệ');
  return tag;
}

interface ExploreCursor {
  k: number;
  t: number;
  id: string;
  /** Wall-clock anchor from page 1 so time decay does not shift scores across pages. */
  asOf?: number;
}

function encodeExploreCursor(cursor: ExploreCursor): string {
  return Buffer.from(JSON.stringify(cursor), 'utf8').toString('base64url');
}

function decodeExploreCursor(raw: string | null): ExploreCursor | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<ExploreCursor>;
    if (typeof parsed.k !== 'number' || typeof parsed.id !== 'string' || !parsed.id) {
      throw new Error('bad');
    }
    return {
      k: parsed.k,
      t: typeof parsed.t === 'number' ? parsed.t : 0,
      id: parsed.id,
      ...(typeof parsed.asOf === 'number' && Number.isFinite(parsed.asOf) ? { asOf: parsed.asOf } : {}),
    };
  } catch {
    throw badRequest('cursor không hợp lệ');
  }
}

/**
 * GET /explore — public media posts ranked by time-decayed engagement,
 * excluding blocked authors (both directions), private communities, and
 * posts pending/rejected in community moderation.
 */
export async function explore(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
  cfg?: Pick<
    Config,
    'communityRankLikes' | 'communityRankComments' | 'communityRankShares' | 'communityRankGravity'
  >,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeExploreCursor(rawCursor);
  const effectiveCfg = cfg ?? getConfig();
  const weights: RankWeights = {
    likes: effectiveCfg.communityRankLikes,
    comments: effectiveCfg.communityRankComments,
    shares: effectiveCfg.communityRankShares,
    gravity: effectiveCfg.communityRankGravity,
  };
  const now = nowMs();
  // Anchor scoring to page 1's timestamp (within 24h) so time decay does not
  // make a just-returned post decay below its own cursor score on page 2.
  const asOf =
    cursor?.asOf !== undefined && cursor.asOf <= now && now - cursor.asOf <= 86_400_000
      ? cursor.asOf
      : now;
  const candidateLimit = Math.min(500, Math.max(150, limit * 10));

  const conditions: string[] = [
    'p.deleted = 0',
    'p.archived_at IS NULL',
    "COALESCE(p.visibility, 'public') = 'public'",
    'p.image_urls IS NOT NULL',
    "p.image_urls <> '[]'",
    "p.image_urls <> ''",
    `(p.community_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
      ))`,
    `NOT EXISTS (
        SELECT 1 FROM community_moderation_queue cmq
         WHERE cmq.post_id = p.id AND cmq.status IN ('pending', 'rejected')
      )`,
  ];
  const params: Array<string | number> = [];
  if (viewerId) {
    conditions.push('p.author_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)');
    conditions.push('p.author_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)');
    params.push(viewerId, viewerId);
  }

  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p
      WHERE ${conditions.join(' AND ')}
      ORDER BY p.created_at DESC, p.id DESC
      LIMIT ?`,
    [...params, candidateLimit],
  );

  const scored = rows
    .map((row) => ({
      row,
      score: gridScore(
        {
          likes: Number(row.like_count ?? 0),
          comments: Number(row.comment_count ?? 0),
          shares: Number(row.share_count ?? 0),
          ageMs: asOf - Number(row.created_at),
        },
        weights,
      ),
    }))
    .sort((a, b) => {
      if (b.score !== a.score) return b.score - a.score;
      const at = Number(a.row.created_at);
      const bt = Number(b.row.created_at);
      if (bt !== at) return bt - at;
      return a.row.id < b.row.id ? 1 : -1;
    });

  let startIndex = 0;
  if (cursor) {
    const after = (entry: (typeof scored)[number]): boolean => {
      if (entry.row.id === cursor.id) return false;
      if (entry.score < cursor.k - 1e-9) return true;
      if (entry.score > cursor.k + 1e-9) return false;
      const at = Number(entry.row.created_at);
      if (at < cursor.t) return true;
      if (at > cursor.t) return false;
      return entry.row.id < cursor.id;
    };
    startIndex = scored.findIndex(after);
    if (startIndex < 0) return { items: [], nextCursor: null };
  }

  const page = scored.slice(startIndex, startIndex + limit);
  if (page.length === 0) return { items: [], nextCursor: null };

  const hydrated = await attachPostMentions(
    db,
    await loadPostDtos(
      db,
      page.map((entry) => entry.row),
      viewerId,
    ),
  );
  const byId = new Map(hydrated.map((dto) => [dto.id, dto]));
  const items: PostDto[] = [];
  for (const entry of page) {
    const dto = byId.get(entry.row.id);
    if (dto && !dto.isLocked) items.push(dto);
  }

  const hasMore = startIndex + limit < scored.length;
  const last = page[page.length - 1];
  const nextCursor =
    hasMore && last
      ? encodeExploreCursor({ k: last.score, t: Number(last.row.created_at), id: last.row.id, asOf })
      : null;

  return { items, nextCursor };
}

/** GET /hashtags/:tag/posts — posts whose caption contained #tag (newest first). */
export async function hashtagPosts(
  db: Db,
  viewerId: string | null,
  rawTag: string,
  query: Record<string, unknown>,
): Promise<{ tag: string; items: PostDto[]; nextCursor: string | null }> {
  const tag = normalizeTag(rawTag);
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const vid = viewerId ?? '';
  const conditions = [
    'p.deleted = 0',
    'p.archived_at IS NULL',
    'h.tag = ?',
    `(p.community_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM communities c
         WHERE c.id = p.community_id AND c.is_public = 0
           AND (? = '' OR (c.owner_id <> ? AND NOT EXISTS (
             SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
           )))
      ))`,
    `(COALESCE(p.visibility, 'public') = 'public'
        OR (? <> '' AND (p.author_id = ? OR EXISTS (
          SELECT 1 FROM follows f WHERE f.follower_id = ? AND f.following_id = p.author_id
        ))))`,
  ];
  const params: Array<string | number> = [tag, vid, vid, vid, vid, vid, vid];
  if (viewerId) {
    conditions.push('p.author_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)');
    conditions.push('p.author_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)');
    params.push(viewerId, viewerId);
  }
  if (cursor) {
    conditions.push('(p.created_at < ? OR (p.created_at = ? AND p.id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p JOIN post_hashtags h ON h.post_id = p.id
     WHERE ${conditions.join(' AND ')} ORDER BY p.created_at DESC, p.id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: Number(last.created_at), id: last.id });
  }
  return { tag, items: await attachPostMentions(db, await loadPostDtos(db, page, viewerId)), nextCursor };
}

/** GET /hashtags/trending — most used tags on public posts from the last 7 days. */
export async function trendingHashtags(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: Array<{ tag: string; postCount: number }> }> {
  const { limit } = parsePageQuery(query, 20, 50);
  const rows = await db.all<{ tag: string; post_count: number }>(
    `SELECT h.tag, COUNT(*) AS post_count
     FROM post_hashtags h JOIN posts p ON p.id = h.post_id
     WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at > ?
       AND COALESCE(p.visibility, 'public') = 'public'
       AND (p.community_id IS NULL OR NOT EXISTS (
         SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
       ))
     GROUP BY h.tag ORDER BY post_count DESC, h.tag ASC LIMIT ?`,
    [nowMs() - 7 * 86_400_000, limit],
  );
  return { items: rows.map((row) => ({ tag: row.tag, postCount: Number(row.post_count) })) };
}

async function loadVisiblePost(db: Db, postId: string): Promise<PostRow> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  return row;
}

/** POST /posts/:id/save — bookmark a post (additive, per-user). */
export async function savePost(db: Db, userId: string, postId: string): Promise<{ ok: true; saved: true }> {
  const post = await loadVisiblePost(db, postId);
  if (Number(post.archived_at ?? 0) > 0 && post.author_id !== userId) throw notFound('Không tìm thấy bài viết');
  if (!(await canViewPost(db, post, userId))) {
    throw forbidden('Bạn không có quyền lưu bài viết riêng tư này');
  }
  await db.run('INSERT INTO post_saves (post_id, user_id, created_at) VALUES (?, ?, ?) ON CONFLICT (post_id, user_id) DO NOTHING', [
    postId,
    userId,
    nowMs(),
  ]);
  return { ok: true, saved: true };
}

export async function unsavePost(db: Db, userId: string, postId: string): Promise<{ ok: true; saved: false }> {
  await db.run('DELETE FROM post_saves WHERE post_id = ? AND user_id = ?', [postId, userId]);
  return { ok: true, saved: false };
}

/** GET /me/saved — my saved posts, most recently saved first. */
export async function listSavedPosts(
  db: Db,
  userId: string,
  query: Record<string, unknown>,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = [
    's.user_id = ?',
    'p.deleted = 0',
    'p.archived_at IS NULL',
    `(p.community_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM communities c
         WHERE c.id = p.community_id AND c.is_public = 0
           AND c.owner_id <> ?
           AND NOT EXISTS (
             SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
           )
      ))`,
    `(COALESCE(p.visibility, 'public') = 'public'
        OR p.author_id = ?
        OR EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = ? AND f.following_id = p.author_id))`,
  ];
  const params: Array<string | number> = [userId, userId, userId, userId, userId];
  if (cursor) {
    conditions.push('(s.created_at < ? OR (s.created_at = ? AND s.post_id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow & { saved_at: number }>(
    `SELECT p.*, s.created_at AS saved_at FROM post_saves s JOIN posts p ON p.id = s.post_id
     WHERE ${conditions.join(' AND ')} ORDER BY s.created_at DESC, s.post_id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: Number(last.saved_at), id: last.id });
  }
  return { items: await attachPostMentions(db, await loadPostDtos(db, page, userId)), nextCursor };
}

/** POST /posts/:id/archive — hide from feed/explore/profile (author only). */
export async function archivePost(db: Db, actor: UserRow, postId: string): Promise<{ ok: true; archived: true }> {
  const row = await loadVisiblePost(db, postId);
  if (row.author_id !== actor.id) throw forbidden('Bạn không thể lưu trữ bài viết này');
  await db.run('UPDATE posts SET archived_at = ? WHERE id = ?', [nowMs(), postId]);
  return { ok: true, archived: true };
}

/** GET /me/archive — my archived posts (author-only surface). */
export async function listArchivedPosts(
  db: Db,
  userId: string,
  query: Record<string, unknown>,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = ['author_id = ?', 'deleted = 0', 'archived_at IS NOT NULL'];
  const params: Array<string | number> = [userId];
  if (cursor) {
    conditions.push('(created_at < ? OR (created_at = ? AND id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT * FROM posts WHERE ${conditions.join(' AND ')} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: Number(last.created_at), id: last.id });
  }
  return { items: await attachPostMentions(db, await loadPostDtos(db, page, userId)), nextCursor };
}

/** POST /comments/:id/like */
export async function likeComment(
  db: Db,
  actor: UserRow,
  commentId: string,
): Promise<{ liked: true; likeCount: number }> {
  const comment = await db.one<CommentRow>('SELECT * FROM comments WHERE id = ? AND deleted = 0', [commentId]);
  if (!comment) throw notFound('Không tìm thấy bình luận');
  const parentPost = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [comment.post_id]);
  if (!parentPost || (Number(parentPost.archived_at ?? 0) > 0 && parentPost.author_id !== actor.id)) {
    throw notFound('Không tìm thấy bài viết');
  }
  if (!(await canViewPost(db, parentPost, actor.id))) {
    throw forbidden('Bạn không có quyền tương tác với bình luận trên bài viết riêng tư này');
  }
  const result = await db.tx(async (tx) => {
    const inserted = await tx.run(
      'INSERT INTO comment_likes (comment_id, user_id, created_at) VALUES (?, ?, ?) ON CONFLICT (comment_id, user_id) DO NOTHING',
      [commentId, actor.id, nowMs()],
    );
    if (inserted.changes > 0) {
      await tx.run('UPDATE comments SET like_count = like_count + 1 WHERE id = ?', [commentId]);
    }
    const fresh = await tx.one<{ like_count: number }>('SELECT like_count FROM comments WHERE id = ?', [commentId]);
    return { likeCount: Number(fresh?.like_count ?? 0), inserted: inserted.changes > 0 };
  });
  if (result.inserted && comment.author_id !== actor.id) {
    await createNotification(db, {
      userId: comment.author_id,
      type: 'like',
      title: `${actorOf(actor).displayName} đã thích bình luận của bạn`,
      body: comment.content.slice(0, 120),
      data: { commentId, postId: comment.post_id },
      actor: actorOf(actor),
    });
  }
  return { liked: true, likeCount: result.likeCount };
}

/** DELETE /comments/:id/like */
export async function unlikeComment(
  db: Db,
  userId: string,
  commentId: string,
): Promise<{ liked: false; likeCount: number }> {
  const comment = await db.one('SELECT id FROM comments WHERE id = ? AND deleted = 0', [commentId]);
  if (!comment) throw notFound('Không tìm thấy bình luận');
  const likeCount = await db.tx(async (tx) => {
    const removed = await tx.run('DELETE FROM comment_likes WHERE comment_id = ? AND user_id = ?', [commentId, userId]);
    if (removed.changes > 0) {
      await tx.run(
        'UPDATE comments SET like_count = CASE WHEN like_count > 0 THEN like_count - 1 ELSE 0 END WHERE id = ?',
        [commentId],
      );
    }
    const fresh = await tx.one<{ like_count: number }>('SELECT like_count FROM comments WHERE id = ?', [commentId]);
    return Number(fresh?.like_count ?? 0);
  });
  return { liked: false, likeCount };
}

export interface CommentListResult {
  items: CommentDto[];
  nextCursor: string | null;
}

export async function loadCommentLikeState(
  db: Db,
  rows: CommentRow[],
  viewerId?: string | null,
): Promise<CommentDto[]> {
  return attachCommentMentions(db, await loadCommentDtos(db, rows, viewerId));
}

void uuid;
