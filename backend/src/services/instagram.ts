/**
 * Instagram layer (additive): explore ranking, hashtags, saves, archive,
 * comment likes. All queries exclude deleted + archived posts.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin } from '../lib/roles.ts';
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

/** GET /explore — public (non-archived) posts ranked by like count, cursor paged. */
export async function explore(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = ['deleted = 0', 'archived_at IS NULL'];
  const params: Array<string | number> = [];
  if (cursor) {
    conditions.push('(like_count < ? OR (like_count = ? AND id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT * FROM posts WHERE ${conditions.join(' AND ')} ORDER BY like_count DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: Number(last.like_count), id: last.id });
  }
  return { items: await attachPostMentions(db, await loadPostDtos(db, page, viewerId)), nextCursor };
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
  const conditions = ['p.deleted = 0', 'p.archived_at IS NULL', 'h.tag = ?'];
  const params: Array<string | number> = [tag];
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

/** GET /hashtags/trending — most used tags on posts from the last 7 days. */
export async function trendingHashtags(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: Array<{ tag: string; postCount: number }> }> {
  const { limit } = parsePageQuery(query, 20, 50);
  const rows = await db.all<{ tag: string; post_count: number }>(
    `SELECT h.tag, COUNT(*) AS post_count
     FROM post_hashtags h JOIN posts p ON p.id = h.post_id
     WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at > ?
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
  await loadVisiblePost(db, postId);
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
  const conditions = ['s.user_id = ?', 'p.deleted = 0', 'p.archived_at IS NULL'];
  const params: Array<string | number> = [userId];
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
  if (row.author_id !== actor.id && !isAdmin(actor)) throw forbidden('Bạn không thể lưu trữ bài viết này');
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
