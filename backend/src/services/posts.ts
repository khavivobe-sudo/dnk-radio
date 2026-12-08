/** Social feed, posts, likes and comments. */
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { forbidden, notFound, ApiError, ErrorCodes, conflict } from '../lib/errors.ts';
import { flag, loadCommentDtos, loadPostDtos, type CommentDto, type CommentRow, type PostDto, type PostRow, type UserRow } from '../lib/shapes.ts';
import { badRequest } from '../lib/errors.ts';
import { isAdminRole } from '../lib/roles.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { bouquetTipLines, recordLedgerTxn } from './ledger.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateChatDesc, paginateDesc } from '../lib/paging.ts';
import { uuid } from '../lib/ids.ts';
import { actorOf, createNotification } from './notifications.ts';
import { extractHashtags } from './instagram.ts';
import { attachCommentMentions, attachPostMentions, extractMentionUsernames, notifyMentions } from './mentions.ts';
import { assertOwnMediaUrl } from './media.ts';
import { assertCanPostInCommunity, incrementCommunityPostCount } from './socialCommunities.ts';
import { reactToPost, unreactToPost } from './socialDiscovery.ts';
import { createPoll, normalizeCreatePoll, attachPolls } from './socialPolls.ts';
import { assertDecree147ForCoreUgc } from './v6SuperApp.ts';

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
    conditions.push('p.author_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)');
    conditions.push('p.author_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)');
    conditions.push(
      `(p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c
           WHERE c.id = p.community_id
             AND c.is_public = 0
             AND c.owner_id <> ?
             AND NOT EXISTS (
               SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
             )
        ))`,
    );
    conditions.push(
      `(p.author_id = ? OR NOT EXISTS (
          SELECT 1 FROM community_moderation_queue cmq
           WHERE cmq.post_id = p.id AND cmq.status IN ('pending', 'rejected')
        ))`,
    );
    params.push(viewerId, viewerId, viewerId, viewerId, viewerId, viewerId, viewerId);
  } else {
    conditions.push(
      `(p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c
           WHERE c.id = p.community_id
             AND c.is_public = 0
             AND c.owner_id <> ?
             AND NOT EXISTS (
               SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
             )
        ))`,
    );
    conditions.push(
      `(p.author_id = ? OR NOT EXISTS (
          SELECT 1 FROM community_moderation_queue cmq
           WHERE cmq.post_id = p.id AND cmq.status IN ('pending', 'rejected')
        ))`,
    );
    params.push(viewerId, viewerId, viewerId);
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
  let dtos = (await attachPostMentions(db, await loadPostDtos(db, items, viewerId))) as PostDto[];
  // Following grid/feed must never surface empty locked shells.
  if (filter === 'following') {
    dtos = dtos.filter((dto) => !dto.isLocked);
  }
  // v3.9.0 additive: the feed card renders a poll when the post has one. One
  // extra batched query per page, and the `poll` key only appears when present.
  await attachPolls(db, dtos, viewerId);
  return { items: dtos, nextCursor };
}

export interface CreatePostInput {
  content: string;
  imageUrls?: string[] | null;
  mood?: string | null;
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
    `SELECT p.* FROM posts p
      WHERE p.author_id = ? AND p.deleted = 0 AND p.archived_at IS NULL
        AND (p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c
           WHERE c.id = p.community_id
             AND c.is_public = 0
             AND c.owner_id <> ?
             AND NOT EXISTS (
               SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
             )
        ))${c.sql}
      ORDER BY p.created_at DESC, p.id DESC LIMIT ?`,
    [authorId, viewerId, viewerId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  return { items: await attachPostMentions(db, await loadPostDtos(db, items, viewerId)), nextCursor };
}

export async function createPost(
  db: Db,
  author: UserRow,
  input: CreatePostInput,
  cfg?: Config,
): Promise<PostDto> {
  await assertDecree147ForCoreUgc(db, author.id, cfg);
  const content = (input.content ?? '').trim();
  // A poll-only post is legitimate: the question is the content. When a poll is
  // attached the caption may be empty, but the poll itself is then required to
  // carry the question (validated below), so the post is never blank.
  const hasPoll = input.poll !== undefined && input.poll !== null;
  if (content.length === 0 && !hasPoll) throw badRequest('Nội dung bài viết phải từ 1-2000 ký tự');
  if (content.length > 2000) throw badRequest('Nội dung bài viết phải từ 1-2000 ký tự');
  const rawImageUrls = Array.isArray(input.imageUrls)
    ? input.imageUrls.filter((url): url is string => typeof url === 'string' && url.trim().length > 0).slice(0, 4)
    : [];
  const imageUrls = rawImageUrls.map((url) => assertOwnMediaUrl(url, cfg));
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
  if (Number(row.deleted ?? 0) !== 0) return false;
  if (Number(row.archived_at ?? 0) > 0 && row.author_id !== viewerId) return false;

  // Private community membership check (anti-IDOR for closed groups).
  if (typeof row.community_id === 'string' && row.community_id.length > 0) {
    const comm = await db.one<{ is_public: number; owner_id: string }>(
      'SELECT is_public, owner_id FROM communities WHERE id = ?',
      [row.community_id],
    );
    if (comm && Number(comm.is_public ?? 1) === 0) {
      if (!viewerId) return false;
      if (comm.owner_id !== viewerId) {
        const member = await db.one(
          'SELECT 1 AS ok FROM community_members WHERE community_id = ? AND user_id = ?',
          [row.community_id, viewerId],
        );
        if (!member) return false;
      }
    }
  }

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

export async function editPost(
  db: Db,
  actor: UserRow,
  postId: string,
  input: { text?: string | null; content?: string | null },
): Promise<PostDto> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  if (row.author_id !== actor.id) throw forbidden('Chỉ tác giả mới có thể chỉnh sửa bài viết này');

  const rawText = input.text ?? input.content;
  if (typeof rawText !== 'string') throw badRequest('Thiếu nội dung bài viết');
  const nextContent = rawText.trim();
  const poll = await db.one<{ post_id: string }>('SELECT post_id FROM post_polls WHERE post_id = ?', [postId]);
  if (nextContent.length === 0 && !poll) throw badRequest('Nội dung bài viết phải từ 1-2000 ký tự');
  if (nextContent.length > 2000) throw badRequest('Nội dung bài viết phải từ 1-2000 ký tự');

  const oldMentions = new Set(extractMentionUsernames(row.content ?? ''));
  const nextTags = extractHashtags(nextContent);
  const now = nowMs();

  await db.tx(
    async (tx) => {
      await tx.run('UPDATE posts SET content = ?, edited_at = ? WHERE id = ?', [nextContent, now, postId]);
      await tx.run('DELETE FROM post_hashtags WHERE post_id = ?', [postId]);
      for (const tag of nextTags) {
        await tx.run(
          'INSERT INTO post_hashtags (post_id, tag) VALUES (?, ?) ON CONFLICT (post_id, tag) DO NOTHING',
          [postId, tag],
        );
      }
    },
    { immediate: true },
  );

  // Notify only newly added @mentions so editing a typo does not re-notify earlier recipients.
  const addedMentions = new Set(
    extractMentionUsernames(nextContent).filter((username) => !oldMentions.has(username)),
  );
  if (addedMentions.size > 0) {
    await notifyMentions(db, {
      text: nextContent,
      author: actor,
      postId,
      onlyUsernames: addedMentions,
    });
  }

  const fresh = await db.one<PostRow>('SELECT * FROM posts WHERE id = ?', [postId]);
  const [dto] = await loadPostDtos(db, [fresh!], actor.id);
  const updated = (await attachPostMentions(db, [dto]))[0]!;
  await attachPolls(db, [updated], actor.id);
  return updated;
}

export async function deletePost(db: Db, actor: UserRow, postId: string): Promise<{ ok: true }> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  // Mobile social routes are strictly author-only (platform takedowns belong to adminPortal).
  if (row.author_id !== actor.id) throw forbidden('Bạn không thể xoá bài viết này');
  await db.run('UPDATE posts SET deleted = 1 WHERE id = ?', [postId]);
  return { ok: true };
}

export async function likePost(db: Db, userId: string, postId: string): Promise<{ liked: true; likeCount: number }> {
  const actor = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
  if (!actor) throw notFound('Không tìm thấy người dùng');
  const state = await reactToPost(db, actor, postId, 'like');
  return { liked: true, likeCount: state.likeCount };
}

export async function unlikePost(db: Db, userId: string, postId: string): Promise<{ liked: false; likeCount: number }> {
  const state = await unreactToPost(db, userId, postId);
  return { liked: false, likeCount: state.likeCount };
}

export async function listComments(
  db: Db,
  postId: string,
  query: Record<string, unknown>,
  viewerId?: string | null,
): Promise<{ items: CommentDto[]; nextCursor: string | null }> {
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  if (Number(post.archived_at ?? 0) > 0 && post.author_id !== viewerId) throw notFound('Không tìm thấy bài viết');
  // v5.1.0: a locked or private-community post must not leak its conversation either.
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
  cfg?: Config,
): Promise<CommentDto> {
  await assertDecree147ForCoreUgc(db, user.id, cfg);
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  if (Number(post.archived_at ?? 0) > 0 && post.author_id !== user.id) throw notFound('Không tìm thấy bài viết');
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
  // Mobile social routes are strictly author-only (platform takedowns belong to adminPortal).
  if (row.author_id !== actor.id) throw forbidden('Bạn không thể xoá bình luận này');
  await db.tx(async (tx) => {
    await tx.run('UPDATE comments SET deleted = 1 WHERE id = ?', [commentId]);
    // 1-level replies are removed with their parent (count adjusted accordingly).
    const replies = await tx.all<{ id: string }>('SELECT id FROM comments WHERE parent_id = ? AND deleted = 0', [commentId]);
    if (replies.length > 0) {
      await tx.run('UPDATE comments SET deleted = 1 WHERE parent_id = ? AND deleted = 0', [commentId]);
    }
    const decrement = 1 + replies.length;
    await tx.run(
      'UPDATE posts SET comment_count = CASE WHEN comment_count > ? THEN comment_count - ? ELSE 0 END WHERE id = ?',
      [decrement, decrement, row.post_id],
    );
  });
  void flag;
  return { ok: true };
}

/**
 * v8.0.0 — 1 💎 (1,000 VNĐ) non-refundable Bouquet Tip inside post comments.
 * Strictly 1 time per user per post (`PRIMARY KEY (post_id, sender_id)`), zero
 * untip/refund path so balances can never be gamed.
 */
export async function sendPostBouquetTip(
  db: Db,
  sender: UserRow,
  postId: string,
  idempotencyKey?: string | null,
  cfg?: Config,
): Promise<{
  ok: true;
  postId: string;
  bouquetCount: number;
  viewerSentBouquet: true;
  balance: number;
  comment: CommentDto | null;
}> {
  await assertDecree147ForCoreUgc(db, sender.id, cfg);
  if (flag(sender.is_banned)) throw forbidden('Tài khoản đang bị tạm khóa');
  if (flag(sender.is_vfx_test_account)) {
    throw forbidden('Tài khoản test hiệu ứng chỉ dùng tặng quà phòng Live (không cộng xu Cộng đồng)');
  }
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  if (Number(post.archived_at ?? 0) > 0 && post.author_id !== sender.id) throw notFound('Không tìm thấy bài viết');
  if (!(await canViewPost(db, post, sender.id))) {
    throw forbidden('Bài viết này chỉ dành cho người theo dõi. Hãy theo dõi tác giả để xem.');
  }
  if (post.author_id === sender.id) {
    throw badRequest('Bạn không thể tự gửi Bóa Hoa cho bài viết của chính mình');
  }

  const cleanKey = typeof idempotencyKey === 'string' && idempotencyKey.trim()
    ? idempotencyKey.trim().slice(0, 120)
    : `bouquet:${postId}:${sender.id}`;
  const now = nowMs();
  const BOUQUET_COST = 1;

  let senderBalanceAfter = Number(sender.diamonds ?? 0);
  let authorBalanceAfter = 0;
  let authorUnlimited = false;
  let senderUnlimited = false;
  let commentId = uuid();
  let replayed = false;

  try {
    await db.tx(
      async (tx) => {
        const already = await tx.one<{ comment_id: string | null; idempotency_key: string | null }>(
          'SELECT comment_id, idempotency_key FROM post_bouquet_tips WHERE post_id = ? AND sender_id = ?',
          [postId, sender.id],
        );
        if (already) {
          if (already.idempotency_key && already.idempotency_key === cleanKey) {
            replayed = true;
            commentId = already.comment_id ?? commentId;
            const freshSender = await tx.one<UserRow>('SELECT * FROM users WHERE id = ?', [sender.id]);
            senderUnlimited = flag(freshSender?.is_unlimited_diamonds) || isAdminRole(freshSender?.role ?? 'user');
            senderBalanceAfter = senderUnlimited ? -1 : Number(freshSender?.diamonds ?? 0);
            return;
          }
          throw conflict('Bạn đã gửi Bóa Hoa cho bài viết này rồi (mỗi bài viết chỉ tặng 1 lần)');
        }

        const lockSql = tx.driver === 'postgres' ? 'SELECT * FROM users WHERE id = ? FOR UPDATE' : 'SELECT * FROM users WHERE id = ?';
        const firstId = sender.id < post.author_id ? sender.id : post.author_id;
        const secondId = sender.id < post.author_id ? post.author_id : sender.id;
        const firstRow = await tx.one<UserRow>(lockSql, [firstId]);
        const secondRow = await tx.one<UserRow>(lockSql, [secondId]);
        const senderInside = sender.id === firstId ? firstRow : secondRow;
        const authorInside = post.author_id === firstId ? firstRow : secondRow;
        if (!senderInside || !authorInside) throw notFound('Không tìm thấy tài khoản');
        if (flag(authorInside.is_vfx_test_account)) {
          throw forbidden('Không thể tặng Bóa Hoa cho tài khoản test hiệu ứng');
        }

        senderUnlimited = flag(senderInside.is_unlimited_diamonds) || isAdminRole(senderInside.role);
        authorUnlimited = flag(authorInside.is_unlimited_diamonds) || isAdminRole(authorInside.role);

        const senderBal = Number(senderInside.diamonds ?? 0);
        if (!senderUnlimited && senderBal < BOUQUET_COST) {
          throw new ApiError(402, ErrorCodes.INSUFFICIENT_COINS, 'Số dư không đủ (cần 1 Kim Cương để gửi Bóa Hoa)', {
            required: BOUQUET_COST,
            balance: senderBal,
          });
        }

        senderBalanceAfter = senderUnlimited ? -1 : senderBal - BOUQUET_COST;
        authorBalanceAfter = authorUnlimited ? Number(authorInside.diamonds ?? 0) : Number(authorInside.diamonds ?? 0) + BOUQUET_COST;

        if (!senderUnlimited) {
          await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [senderBalanceAfter, now, sender.id]);
        }
        if (!authorUnlimited) {
          await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [authorBalanceAfter, now, post.author_id]);
        }

        const tipCommentText = '💐 Đã gửi tặng 1 Bóa Hoa Tri Ân ❤️';
        await tx.run(
          'INSERT INTO comments (id, post_id, author_id, content, parent_id, like_count, deleted, created_at) VALUES (?, ?, ?, ?, NULL, 0, 0, ?)',
          [commentId, postId, sender.id, tipCommentText, now],
        );
        await tx.run('UPDATE posts SET comment_count = comment_count + 1 WHERE id = ?', [postId]);

        await tx.run(
          `INSERT INTO post_bouquet_tips (post_id, sender_id, author_id, diamonds, comment_id, idempotency_key, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
          [postId, sender.id, post.author_id, BOUQUET_COST, commentId, cleanKey, now],
        );

        const txnId = uuid();
        await tx.run(
          `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
           VALUES (?, ?, 'bouquet_tip_sent', ?, ?, 'diamond', ?, NULL, ?, NULL, ?)`,
          [uuid(), sender.id, -BOUQUET_COST, senderBalanceAfter, 'Tặng 1 Bóa Hoa bình luận bài viết', post.author_id, now],
        );
        if (!authorUnlimited) {
          await tx.run(
            `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
             VALUES (?, ?, 'bouquet_tip_received', ?, ?, 'diamond', ?, NULL, ?, NULL, ?)`,
            [
              uuid(),
              post.author_id,
              BOUQUET_COST,
              authorBalanceAfter,
              `Nhận 1 Bóa Hoa Tri Ân từ ${sender.display_name || sender.username}`,
              sender.id,
              now,
            ],
          );
          await recordLedgerTxn(tx, {
            txnId,
            refType: 'gift_sent',
            refId: postId,
            idempotencyKey: `post_bouquet:${postId}:${sender.id}`,
            lines: bouquetTipLines({
              diamonds: BOUQUET_COST,
              senderId: sender.id,
              authorId: post.author_id,
              senderBalanceAfter: senderUnlimited ? null : senderBalanceAfter,
              authorBalanceAfter,
              fromPromoCredit: senderUnlimited,
            }),
          });
        } else if (!senderUnlimited) {
          await recordLedgerTxn(tx, {
            txnId,
            refType: 'gift_sent',
            refId: postId,
            idempotencyKey: `post_bouquet:${postId}:${sender.id}`,
            lines: [
              { account: 'user_diamond', userId: sender.id, amount: -BOUQUET_COST, balanceAfter: senderBalanceAfter },
              { account: 'platform_revenue', userId: null, amount: BOUQUET_COST },
            ],
          });
        }
      },
      { immediate: true },
    );
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    if (/UNIQUE|duplicate key/i.test(msg)) {
      throw conflict('Bạn đã gửi Bóa Hoa cho bài viết này rồi (mỗi bài viết chỉ tặng 1 lần)');
    }
    throw err;
  }

  const countRow = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM post_bouquet_tips WHERE post_id = ?', [postId]);
  const commentRow = await db.one<CommentRow>('SELECT * FROM comments WHERE id = ?', [commentId]);
  const commentDto = commentRow ? (await loadCommentDtos(db, [commentRow], sender.id))[0] ?? null : null;

  if (!replayed) {
    emitUser(sender.id, 'wallet:update', { diamonds: senderBalanceAfter });
    if (!authorUnlimited) {
      emitUser(post.author_id, 'wallet:update', { diamonds: authorBalanceAfter });
    }
    await createNotification(db, {
      userId: post.author_id,
      type: 'gift',
      title: `${actorOf(sender).displayName} đã tặng bạn 1 Bóa Hoa 💐 (+1 💎)`,
      body: excerpt(post.content || 'Bài viết cộng đồng', 100),
      data: { postId, commentId, diamonds: BOUQUET_COST },
      actor: actorOf(sender),
    }).catch(() => undefined);
  }

  return {
    ok: true,
    postId,
    bouquetCount: Number(countRow?.c ?? 1),
    viewerSentBouquet: true,
    balance: senderBalanceAfter,
    comment: commentDto,
  };
}
