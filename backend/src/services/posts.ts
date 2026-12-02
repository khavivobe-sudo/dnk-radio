/** Social feed, posts, likes and comments. */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { forbidden, notFound } from '../lib/errors.ts';
import { isAdmin } from '../lib/roles.ts';
import { flag, loadCommentDtos, loadPostDtos, type CommentDto, type CommentRow, type PostDto, type PostRow, type UserRow } from '../lib/shapes.ts';
import { badRequest } from '../lib/errors.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateChatDesc, paginateDesc } from '../lib/paging.ts';
import { uuid } from '../lib/ids.ts';
import { actorOf, createNotification } from './notifications.ts';
import { extractHashtags } from './instagram.ts';
import { attachCommentMentions, attachPostMentions, notifyMentions } from './mentions.ts';
import { assertCanPostInCommunity, incrementCommunityPostCount } from './socialCommunities.ts';
import { createPoll, normalizeCreatePoll, attachPolls } from './socialPolls.ts';

const MOODS = new Set(['happy', 'sad', 'chill', 'love', 'angry', 'neutral']);

function excerpt(text: string, max = 80): string {
  const clean = text.replace(/\s+/g, ' ').trim();
  return clean.length > max ? `${clean.slice(0, max)}…` : clean;
}

export async function feed(
  db: Db,
  viewerId: string,
  query: Record<string, unknown>,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const filter = typeof query.filter === 'string' && query.filter === 'following' ? 'following' : 'all';
  const cursor = decodeCursor(rawCursor);
  const conditions: string[] = ['p.deleted = 0', 'p.archived_at IS NULL'];
  const params: Array<string | number> = [];
  // v5.1.0 — a followers-only post appears in the feed so the reader gets the
  // "Follow to view" card rather than silence; `loadPostDtos` is what withholds
  // the body. Locked rows are therefore *included* here on purpose.
  if (filter === 'following') {
    conditions.push('(p.author_id = ? OR p.author_id IN (SELECT following_id FROM follows WHERE follower_id = ?))');
    params.push(viewerId, viewerId);
  }
  if (cursor) {
    conditions.push('(p.created_at < ? OR (p.created_at = ? AND p.id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p WHERE ${conditions.join(' AND ')} ORDER BY p.created_at DESC, p.id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  const dtos = (await attachPostMentions(db, await loadPostDtos(db, items, viewerId))) as PostDto[];
  // v3.9.0 additive: the feed card renders a poll when the post has one. One
  // extra batched query per page, and the `poll` key only appears when present.
  await attachPolls(db, dtos, viewerId);
  return { items: dtos, nextCursor };
}

export interface CreatePostInput {
  content: string;
  imageUrls?: string[];
  mood?: string;
  /**
   * v3.9.0 additive: attach a poll to the new post. Shape
   * `{ question, options: string[], durationHours? }`; validated + written by
   * `socialPolls.ts`. Absent → the post is created exactly as before.
   */
  poll?: unknown;
  /** v3.9.0 additive: publish into a community (`null`/absent = main feed). */
  communityId?: string | null;
  /**
   * v5.1.0 additive: `public` (default) or `followers`. Absent keeps the exact
   * legacy behaviour — an old client that has never heard of the field writes a
   * public post.
   */
  visibility?: string | null;
}

/** A user's own posts (contract #26). */
export async function listUserPosts(
  db: Db,
  authorId: string,
  viewerId: string,
  query: Record<string, unknown>,
): Promise<{ items: PostDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor, 'created_at');
  const rows = await db.all<PostRow>(
    `SELECT * FROM posts WHERE author_id = ? AND deleted = 0 AND archived_at IS NULL${c.sql} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [authorId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  return { items: await attachPostMentions(db, await loadPostDtos(db, items, viewerId)), nextCursor };
}

export async function createPost(db: Db, author: UserRow, input: CreatePostInput): Promise<PostDto> {
  const content = (input.content ?? '').trim();
  // A poll-only post is legitimate: the question is the content. When a poll is
  // attached the caption may be empty, but the poll itself is then required to
  // carry the question (validated below), so the post is never blank.
  const hasPoll = input.poll !== undefined && input.poll !== null;
  if (content.length === 0 && !hasPoll) throw badRequest('Nội dung bài viết phải từ 1-2000 ký tự');
  if (content.length > 2000) throw badRequest('Nội dung bài viết phải từ 1-2000 ký tự');
  const imageUrls = Array.isArray(input.imageUrls)
    ? input.imageUrls.filter((url): url is string => typeof url === 'string' && url.length > 0).slice(0, 4)
    : [];
  const mood = input.mood && MOODS.has(input.mood) ? input.mood : 'neutral';
  // v5.1.0: an unknown/absent value degrades to `public` rather than throwing —
  // visibility is a distribution choice, not a payload the user can get "wrong".
  const visibility = input.visibility === 'followers' ? 'followers' : 'public';
  // v3.9.0: a community post must come from a member (checked before writing).
  const communityId =
    typeof input.communityId === 'string' && input.communityId.trim().length > 0
      ? (await assertCanPostInCommunity(db, author, input.communityId.trim())).id
      : null;
  // Validate the poll BEFORE inserting the post so a bad payload is a clean 400.
  const pollInput = hasPoll ? normalizeCreatePoll(input.poll) : null;
  const id = uuid();
  const now = nowMs();
  await db.run(
    'INSERT INTO posts (id, author_id, content, mood, image_urls, like_count, comment_count, deleted, community_id, visibility, created_at) VALUES (?, ?, ?, ?, ?, 0, 0, 0, ?, ?, ?)',
    [id, author.id, content, mood, JSON.stringify(imageUrls), communityId, visibility, now],
  );
  if (communityId) await incrementCommunityPostCount(db, communityId);
  if (pollInput) await createPoll(db, id, pollInput);
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ?', [id]);
  const tags = extractHashtags(content);
  if (tags.length > 0) {
    await db.tx(async (tx) => {
      for (const tag of tags) {
        await tx.run('INSERT INTO post_hashtags (post_id, tag) VALUES (?, ?) ON CONFLICT (post_id, tag) DO NOTHING', [id, tag]);
      }
    });
  }
  // @mention notifications (contract §5.1): self/blocked/banned are skipped.
  await notifyMentions(db, { text: content, author, postId: id });
  const [dto] = await loadPostDtos(db, [row!], author.id);
  const created = (await attachPostMentions(db, [dto]))[0]!;
  // Give the client the poll it just created in one round-trip (no extra GET).
  if (pollInput) await attachPolls(db, [created], author.id);
  return created;
}

/**
 * v5.1.0 — can this viewer read a `followers`-only post in full?
 *
 * The author always can. A follower can. Anonymous viewers cannot: they are by
 * definition not in the author's follow graph. Anything else (no follow row)
 * stays locked. One indexed lookup, because `follows` is keyed
 * (follower_id, following_id).
 */
export async function canViewPost(
  db: Db,
  row: PostRow,
  viewerId: string | null | undefined,
): Promise<boolean> {
  if (row.visibility !== 'followers') return true;
  if (!viewerId) return false;
  if (row.author_id === viewerId) return true;
  const follow = await db.one('SELECT 1 AS ok FROM follows WHERE follower_id = ? AND following_id = ?', [
    viewerId,
    row.author_id,
  ]);
  return Boolean(follow);
}

export async function getPost(db: Db, postId: string, viewerId: string): Promise<PostDto> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  // Archived posts are private to their author (and admins) — not a public shape.
  if (Number(row.archived_at ?? 0) > 0 && row.author_id !== viewerId) throw notFound('Không tìm thấy bài viết');
  // v5.1.0: the detail page is the one place that would otherwise hand out the
  // full body of a locked post. The feed already strips it, so refusing here
  // keeps the two surfaces consistent.
  if (!(await canViewPost(db, row, viewerId))) {
    throw forbidden('Bài viết này chỉ dành cho người theo dõi. Hãy theo dõi tác giả để xem.');
  }
  const [dto] = await loadPostDtos(db, [row], viewerId);
  const hydrated = (await attachPostMentions(db, [dto]))[0]!;
  // The detail page is where a poll is most likely to be interacted with, so
  // always ship it (absent key when the post has none).
  await attachPolls(db, [hydrated], viewerId);
  return hydrated;
}

export async function deletePost(db: Db, actor: UserRow, postId: string): Promise<{ ok: true }> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  if (row.author_id !== actor.id && !isAdmin(actor)) throw forbidden('Bạn không thể xoá bài viết này');
  await db.run('UPDATE posts SET deleted = 1 WHERE id = ?', [postId]);
  return { ok: true };
}

export async function likePost(db: Db, userId: string, postId: string): Promise<{ liked: true; likeCount: number }> {
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  const result = await db.tx(async (tx) => {
    const inserted = await tx.run(
      'INSERT INTO post_likes (post_id, user_id, created_at) VALUES (?, ?, ?) ON CONFLICT (post_id, user_id) DO NOTHING',
      [postId, userId, nowMs()],
    );
    if (inserted.changes > 0) {
      await tx.run('UPDATE posts SET like_count = like_count + 1 WHERE id = ?', [postId]);
    }
    const fresh = await tx.one<{ like_count: number }>('SELECT like_count FROM posts WHERE id = ?', [postId]);
    return { likeCount: Number(fresh?.like_count ?? 0), inserted: inserted.changes > 0 };
  });
  if (result.inserted && post.author_id !== userId) {
    const liker = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
    const actor = liker ? actorOf(liker) : null;
    await createNotification(db, {
      userId: post.author_id,
      type: 'like',
      title: `${actor?.displayName ?? 'Ai đó'} đã thích bài viết của bạn`,
      body: excerpt(post.content),
      data: { postId },
      actor,
    });
  }
  return { liked: true, likeCount: result.likeCount };
}

export async function unlikePost(db: Db, userId: string, postId: string): Promise<{ liked: false; likeCount: number }> {
  const post = await db.one<PostRow>('SELECT id FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  const likeCount = await db.tx(async (tx) => {
    const deleted = await tx.run('DELETE FROM post_likes WHERE post_id = ? AND user_id = ?', [postId, userId]);
    if (deleted.changes > 0) {
      await tx.run(
        'UPDATE posts SET like_count = CASE WHEN like_count > 0 THEN like_count - 1 ELSE 0 END WHERE id = ?',
        [postId],
      );
    }
    const fresh = await tx.one<{ like_count: number }>('SELECT like_count FROM posts WHERE id = ?', [postId]);
    return Number(fresh?.like_count ?? 0);
  });
  return { liked: false, likeCount };
}

export async function listComments(
  db: Db,
  postId: string,
  query: Record<string, unknown>,
  viewerId?: string | null,
): Promise<{ items: CommentDto[]; nextCursor: string | null }> {
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  // v5.1.0: a locked post must not leak its conversation either — the captions
  // people wrote underneath would give the hidden body away.
  if (!(await canViewPost(db, post, viewerId))) {
    throw forbidden('Bài viết này chỉ dành cho người theo dõi. Hãy theo dõi tác giả để xem.');
  }
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 100);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<CommentRow>(
    `SELECT * FROM comments WHERE post_id = ? AND parent_id IS NULL AND deleted = 0${c.sql} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [postId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateChatDesc(rows, limit);
  const topDtos = await loadCommentDtos(db, items, viewerId);
  if (topDtos.length > 0) {
    const ids = topDtos.map((dto) => dto.id);
    const placeholders = ids.map(() => '?').join(',');
    const replyRows = await db.all<CommentRow>(
      `SELECT * FROM comments WHERE post_id = ? AND parent_id IN (${placeholders}) AND deleted = 0 ORDER BY created_at ASC, id ASC`,
      [postId, ...ids],
    );
    const replyDtos = await loadCommentDtos(db, replyRows, viewerId);
    const byParent = new Map<string, CommentDto[]>();
    for (const reply of replyDtos) {
      const key = reply.parentId ?? '';
      const list = byParent.get(key) ?? [];
      list.push(reply);
      byParent.set(key, list);
    }
    for (const dto of topDtos) dto.replies = byParent.get(dto.id) ?? [];
  }
  return { items: await attachCommentMentions(db, topDtos), nextCursor };
}

export async function createComment(
  db: Db,
  user: UserRow,
  postId: string,
  content: string,
  parentId?: string | null,
): Promise<CommentDto> {
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  // v5.1.0: commenting is reading. Someone who cannot see the body must not be
  // able to append to its thread (and be notified as a participant).
  if (!(await canViewPost(db, post, user.id))) {
    throw forbidden('Bài viết này chỉ dành cho người theo dõi. Hãy theo dõi tác giả để xem.');
  }
  const text = (content ?? '').trim();
  if (text.length < 1 || text.length > 500) throw badRequest('Bình luận phải từ 1-500 ký tự');
  let parent: CommentRow | null = null;
  if (parentId) {
    parent = await db.one<CommentRow>('SELECT * FROM comments WHERE id = ? AND post_id = ? AND deleted = 0', [
      parentId,
      postId,
    ]);
    if (!parent) throw notFound('Không tìm thấy bình luận để trả lời');
    if (parent.parent_id) throw badRequest('Chỉ hỗ trợ trả lời bình luận 1 cấp');
  }
  const id = uuid();
  const now = nowMs();
  await db.tx(async (tx) => {
    await tx.run(
      'INSERT INTO comments (id, post_id, author_id, content, parent_id, like_count, deleted, created_at) VALUES (?, ?, ?, ?, ?, 0, 0, ?)',
      [id, postId, user.id, text, parent ? parent.id : null, now],
    );
    await tx.run('UPDATE posts SET comment_count = comment_count + 1 WHERE id = ?', [postId]);
  });
  const row = await db.one<CommentRow>('SELECT * FROM comments WHERE id = ?', [id]);
  const [dto] = await loadCommentDtos(db, [row!], user.id);
  if (parent && parent.author_id !== user.id) {
    await createNotification(db, {
      userId: parent.author_id,
      type: 'comment',
      title: `${actorOf(user).displayName} đã trả lời bình luận của bạn`,
      body: excerpt(text, 120),
      data: { postId, commentId: id, parentId: parent.id },
      actor: actorOf(user),
    });
  } else if (!parent && post.author_id !== user.id) {
    await createNotification(db, {
      userId: post.author_id,
      type: 'comment',
      title: `${actorOf(user).displayName} đã bình luận về bài viết của bạn`,
      body: excerpt(text, 120),
      data: { postId, commentId: id },
      actor: actorOf(user),
    });
  }
  // @mention notifications (contract §5.1): self/blocked/banned are skipped.
  await notifyMentions(db, { text, author: user, postId, commentId: id });
  return (await attachCommentMentions(db, [dto]))[0];
}
export async function deleteComment(db: Db, actor: UserRow, commentId: string): Promise<{ ok: true }> {
  const row = await db.one<CommentRow>('SELECT * FROM comments WHERE id = ? AND deleted = 0', [commentId]);
  if (!row) throw notFound('Không tìm thấy bình luận');
  if (row.author_id !== actor.id && !isAdmin(actor)) throw forbidden('Bạn không thể xoá bình luận này');
  await db.tx(async (tx) => {
    await tx.run('UPDATE comments SET deleted = 1 WHERE id = ?', [commentId]);
    // 1-level replies are removed with their parent (count adjusted accordingly).
    const replies = await tx.all<{ id: string }>('SELECT id FROM comments WHERE parent_id = ? AND deleted = 0', [commentId]);
    if (replies.length > 0) {
      await tx.run('UPDATE comments SET deleted = 1 WHERE parent_id = ? AND deleted = 0', [commentId]);
    }
    await tx.run(
      `UPDATE posts SET comment_count = CASE WHEN comment_count > ${1 + replies.length} THEN comment_count - ${1 + replies.length} ELSE 0 END WHERE id = ?`,
      [row.post_id],
    );
  });
  void flag;
  return { ok: true };
}
