/**
 * Reposts + quote-posts (v3.9.0, additive).
 *
 * A repost is a *new post row* that points at the original through
 * `posts.repost_of_id`; a quote-post is the same thing plus `posts.quote_text`.
 * Modelling it this way (instead of a join table) means the timeline, the feed,
 * the hashtag pages and the moderation tools all keep working unchanged: a
 * repost is just a post whose payload happens to embed another post.
 *
 * Rules
 * -----
 *  - You cannot repost your own post, a deleted post, an archived post, or a
 *    post you already reposted without a quote — the plain repost is idempotent
 *    (returns the existing row) instead of growing the table.
 *  - A quote-post may repeat (people quote the same post with different
 *    commentary), but `quote_text` is capped and runs through the same mention
 *    notifier as a normal post.
 *  - The original author is notified once per repost (`repost` notification),
 *    skipped for self-reposts and blocked pairs — exactly like likes/comments.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { loadPostDtos, type PostDto, type PostRow, type UserPublicDto, type UserRow } from '../lib/shapes.ts';
import { descCursorClause } from '../lib/paging.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { attachPostMentions, notifyMentions } from './mentions.ts';
import { actorOf, createNotification } from './notifications.ts';
import { canViewPost } from './posts.ts';

export const MAX_QUOTE_LENGTH = 500;

export interface RepostResult {
  post: PostDto;
  /** `true` when a brand-new row was written, `false` on an idempotent replay. */
  created: boolean;
  /** Total reposts+quotes of the original post, after this call. */
  repostCount: number;
}

function normalizeQuote(raw: unknown): string | null {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== 'string') return null;
  const text = raw.trim();
  if (text.length === 0) return null;
  if (text.length > MAX_QUOTE_LENGTH) throw badRequest(`Trích dẫn tối đa ${MAX_QUOTE_LENGTH} ký tự`);
  return text;
}

async function loadVisiblePost(db: Db, postId: string, viewerId?: string | null): Promise<PostRow> {
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!row) throw notFound('Không tìm thấy bài viết');
  if (Number(row.archived_at ?? 0) > 0 && row.author_id !== viewerId) throw notFound('Không tìm thấy bài viết');
  if (!(await canViewPost(db, row, viewerId))) {
    throw forbidden('Bạn không có quyền truy cập bài viết riêng tư này');
  }
  return row;
}

/** Count of repost/quote rows pointing at one original post. */
export async function repostCount(db: Db, originalId: string): Promise<number> {
  const row = await db.one<{ c: number }>(
    'SELECT COUNT(*) AS c FROM posts WHERE repost_of_id = ? AND deleted = 0',
    [originalId],
  );
  return Number(row?.c ?? 0);
}

/**
 * Create a repost (plain) or a quote-post (when `quote` is non-empty).
 *
 * Plain reposts are idempotent: calling twice without a quote returns the row
 * that already exists, so a double-tap on the button never duplicates a
 * timeline entry.
 */
export async function repostPost(
  db: Db,
  actor: UserRow,
  originalId: string,
  rawQuote: unknown,
): Promise<RepostResult> {
  const original = await loadVisiblePost(db, originalId, actor.id);
  if (original.author_id === actor.id) throw badRequest('Không thể đăng lại bài của chính mình');

  // Blocked either way → cannot amplify the other person's post.
  const blocked = await db.one(
    'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
    [actor.id, original.author_id, original.author_id, actor.id],
  );
  if (blocked) throw forbidden('Bạn không thể đăng lại bài viết này');

  const quote = normalizeQuote(rawQuote);
  const now = nowMs();

  if (quote === null) {
    const existing = await db.one<PostRow>(
      'SELECT * FROM posts WHERE author_id = ? AND repost_of_id = ? AND quote_text IS NULL AND deleted = 0',
      [actor.id, originalId],
    );
    if (existing) {
      return {
        post: await decorateRepost(db, existing, originalId, actor.id),
        created: false,
        repostCount: await repostCount(db, originalId),
      };
    }
  }

  const id = uuid();
  await db.run(
    `INSERT INTO posts (id, author_id, content, mood, image_urls, like_count, comment_count, deleted, repost_of_id, quote_text, created_at)
     VALUES (?, ?, '', 'neutral', '[]', 0, 0, 0, ?, ?, ?)`,
    [id, actor.id, originalId, quote, now],
  );
  const row = await db.one<PostRow>('SELECT * FROM posts WHERE id = ?', [id]);
  if (!row) throw notFound('Không tìm thấy bài viết');

  // A quote with @mentions must notify them, exactly like a normal post.
  if (quote) await notifyMentions(db, { text: quote, author: actor, postId: id });

  if (original.author_id !== actor.id) {
    await createNotification(db, {
      userId: original.author_id,
      type: 'repost',
      title: quote
        ? `${actorOf(actor).displayName} đã trích dẫn bài viết của bạn`
        : `${actorOf(actor).displayName} đã đăng lại bài viết của bạn`,
      body: (quote ?? original.content ?? '').replace(/\s+/g, ' ').trim().slice(0, 120),
      data: {
        postId: id,
        originalPostId: originalId,
        quote: quote ?? null,
        actorId: actor.id,
      },
      actor: actorOf(actor),
    });
  }

  return {
    post: await decorateRepost(db, row, originalId, actor.id),
    created: true,
    repostCount: await repostCount(db, originalId),
  };
}

/** Load one repost row as a DTO that embeds the original post (quote included). */
async function decorateRepost(
  db: Db,
  row: PostRow,
  originalId: string,
  viewerId: string,
): Promise<PostDto> {
  const [dto] = await loadPostDtos(db, [row], viewerId);
  const hydrated = (await attachPostMentions(db, [dto!]))[0]!;
  const originalRow = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [originalId]);
  const decorated = hydrated as PostDto & {
    repostOf?: PostDto;
    quoteText?: string | null;
    repostCount?: number;
  };
  if (originalRow) {
    const [originalDto] = await loadPostDtos(db, [originalRow], viewerId);
    if (originalDto) decorated.repostOf = (await attachPostMentions(db, [originalDto]))[0]!;
  }
  decorated.quoteText = (row as PostRow & { quote_text?: string | null }).quote_text ?? null;
  // `repostCount` is about the ORIGINAL post (how many people reposted it), not
  // about this row — a repost of a repost is not a thing in this product.
  decorated.repostCount = await repostCount(db, originalId);
  return decorated;
}

async function loadActorPublic(db: Db, userId: string): Promise<UserPublicDto | null> {
  const row = await db.one<UserPublicDto>(
    'SELECT id, username, display_name, avatar_url FROM users WHERE id = ?',
    [userId],
  );
  return row ?? null;
}

/**
 * `GET /social/posts/:id/reposts` — who reposted/quoted this post, newest first.
 * Returns the repost rows themselves (each carries `original` embedded by the
 * caller), which is what a "X người đã đăng lại" sheet needs.
 */
export async function listReposts(
  db: Db,
  viewerId: string | null,
  originalId: string,
  query: Record<string, unknown>,
): Promise<{ originalId: string; items: PostDto[]; nextCursor: string | null }> {
  await loadVisiblePost(db, originalId, viewerId);
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<PostRow>(
    `SELECT * FROM posts WHERE repost_of_id = ? AND deleted = 0${c.sql}
      ORDER BY created_at DESC, id DESC LIMIT ?`,
    [originalId, ...c.params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1]!;
    nextCursor = Buffer.from(JSON.stringify({ k: Number(last.created_at), id: last.id }), 'utf8').toString('base64url');
  }
  const dtos = await attachPostMentions(db, await loadPostDtos(db, page, viewerId));
  return { originalId, items: dtos, nextCursor };
}

/**
 * `GET /social/tags/:userId/posts` — posts that @mention this user.
 *
 * Mentions live only in the post text (there is no `post_mentions` table), so
 * this resolves the user's username first and then matches the same boundaries
 * `MENTION_REGEX` uses. The `LIKE` is only a cheap pre-filter; the exact match is
 * re-checked in JS so `@an` never matches `@anh`.
 */
export async function postsMentioningUser(
  db: Db,
  viewerId: string | null,
  targetUserId: string,
  query: Record<string, unknown>,
): Promise<{ user: UserPublicDto | null; items: PostDto[]; nextCursor: string | null }> {
  const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ? AND deleted_at IS NULL', [targetUserId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  const username = target.username.toLowerCase();
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const vid = viewerId ?? '';
  const conditions = [
    'p.deleted = 0',
    'p.archived_at IS NULL',
    'lower(p.content) LIKE ?',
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
  const params: Array<string | number> = [`%@${username}%`, vid, vid, vid, vid, vid, vid];
  if (cursor) {
    conditions.push('(p.created_at < ? OR (p.created_at = ? AND p.id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p WHERE ${conditions.join(' AND ')} ORDER BY p.created_at DESC, p.id DESC LIMIT ?`,
    [...params, Math.min(50, Math.max(1, limit)) * 3],
  );
  const matcher = new RegExp(`(^|[^a-z0-9_.])@${username.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?![a-z0-9_.])`, 'i');
  const matched = rows.filter((row) => matcher.test(row.content ?? ''));
  const page = matched.slice(0, limit);
  let nextCursor: string | null = null;
  if (matched.length > limit) {
    const last = page[page.length - 1]!;
    nextCursor = Buffer.from(JSON.stringify({ k: Number(last.created_at), id: last.id }), 'utf8').toString('base64url');
  }
  const [user] = await Promise.all([loadActorPublic(db, targetUserId)]);
  return {
    user,
    items: await attachPostMentions(db, await loadPostDtos(db, page, viewerId)),
    nextCursor,
  };
}
