/**
 * @mention parsing + notifications (contract: 03-docs/API_DM_V2.md §5.1).
 *
 * A mention is `@username` where username matches the platform rule
 * `^[a-z0-9_.]{3,20}$`. Up to 10 unique mentions are honoured per item; the
 * author is never notified about their own mention, and neither is anyone who
 * is blocked in either direction.
 *
 * The parsed set is also echoed back as the additive `mentions` field on
 * `PostDto` / `CommentDto` (see `attachPostMentions` / `attachCommentMentions`),
 * so the app can render mention chips without a second round-trip.
 */
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import type { CommentDto, PostDto, PostRow, UserRow } from '../lib/shapes.ts';
import { sendMessage, type DmMessageDto } from './dm.ts';
import { actorOf, createNotification } from './notifications.ts';
import { canViewPost } from './posts.ts';
import { canDirectMessage } from './privacy.ts';

/**
 * Contract §5.1 pattern plus boundaries on BOTH sides, so we never match the
 * middle of another token:
 *  - leading  `(^|[^a-z0-9_.])` → an email or `word@word` yields no mention
 *    ("lien@example.com" must not mention `example`).
 *  - trailing `(?![a-z0-9_.])` → a 21+ char token is not silently truncated into
 *    a prefix that could hit an unrelated real account.
 * Group 2 is the username.
 */
export const MENTION_REGEX = /(^|[^a-z0-9_.])@([a-z0-9_.]{3,20})(?![a-z0-9_.])/gi;
export const MAX_MENTIONS = 10;
const MENTION_BODY_MAX = 120;

export interface MentionDto {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
}

/** A post/comment DTO carrying the additive mentions field. */
export type Mentionable<T> = T & { mentions: MentionDto[] };

/** Extract unique usernames from free text, in order of first appearance. */
export function extractMentionUsernames(text: string): string[] {
  if (!text) return [];
  const found: string[] = [];
  const seen = new Set<string>();
  // Fresh instance per call: `matchAll` clones the regex but inherits its
  // `lastIndex`, so a shared global instance would silently skip matches after
  // any external `.test()`/`.exec()` call.
  const matcher = new RegExp(MENTION_REGEX.source, MENTION_REGEX.flags);
  for (const match of text.matchAll(matcher)) {
    const username = (match[2] ?? '').toLowerCase();
    if (!username || seen.has(username)) continue;
    seen.add(username);
    found.push(username);
    if (found.length >= MAX_MENTIONS) break;
  }
  return found;
}

/**
 * Resolve usernames to existing users (one query, input order preserved).
 * Soft-deleted accounts are ignored. Banned accounts are still resolvable so a
 * mention chip does not silently disappear, but they are never notified.
 */
export async function resolveMentionedUsers(db: Db, usernames: string[]): Promise<UserRow[]> {
  const unique = [...new Set(usernames.filter(Boolean))];
  if (unique.length === 0) return [];
  const placeholders = unique.map(() => '?').join(', ');
  const rows = await db.all<UserRow>(
    `SELECT * FROM users WHERE lower(username) IN (${placeholders}) AND deleted_at IS NULL`,
    unique,
  );
  const byName = new Map(rows.map((row) => [row.username.toLowerCase(), row]));
  return unique.map((name) => byName.get(name)).filter((row): row is UserRow => Boolean(row));
}

export function mentionDto(row: UserRow): MentionDto {
  return {
    id: row.id,
    username: row.username,
    displayName: row.display_name || row.username,
    avatarUrl: row.avatar_url ?? null,
  };
}

/**
 * Batch-resolve the mentions of several texts with a single `users` query.
 * Returns one list per input text (empty list when nothing resolves).
 */
export async function mentionsForTexts(db: Db, texts: string[]): Promise<MentionDto[][]> {
  if (texts.length === 0) return [];
  const namesPerText = texts.map((text) => extractMentionUsernames(text));
  const allNames = [...new Set(namesPerText.flat())];
  if (allNames.length === 0) return texts.map(() => []);
  const users = await resolveMentionedUsers(db, allNames);
  const dtoByName = new Map(users.map((row) => [row.username.toLowerCase(), mentionDto(row)]));
  return namesPerText.map((names) =>
    names.map((name) => dtoByName.get(name)).filter((dto): dto is MentionDto => Boolean(dto)),
  );
}

/** Convenience wrapper for a single text (used by create paths). */
export async function mentionsForText(db: Db, text: string): Promise<MentionDto[]> {
  const [mentions] = await mentionsForTexts(db, [text]);
  return mentions ?? [];
}

/** Attach the `mentions` field to one DTO (mutating, returns the same object). */
export function assignMentions<T extends object>(dto: T, mentions: MentionDto[]): Mentionable<T> {
  return Object.assign(dto as Mentionable<T>, { mentions });
}

/** Add the `mentions` field to a batch of post DTOs (one extra query total). */
export async function attachPostMentions(db: Db, dtos: PostDto[]): Promise<PostDto[]> {
  if (dtos.length === 0) return dtos;
  const lists = await mentionsForTexts(
    db,
    dtos.map((dto) => dto.content),
  );
  dtos.forEach((dto, index) => assignMentions(dto, lists[index] ?? []));
  return dtos;
}

/** Add the `mentions` field to a batch of comment DTOs, replies included. */
export async function attachCommentMentions(db: Db, dtos: CommentDto[]): Promise<CommentDto[]> {
  if (dtos.length === 0) return dtos;
  const all: CommentDto[] = [];
  for (const dto of dtos) {
    all.push(dto);
    for (const reply of dto.replies ?? []) all.push(reply);
  }
  const lists = await mentionsForTexts(
    db,
    all.map((dto) => dto.content),
  );
  all.forEach((dto, index) => assignMentions(dto, lists[index] ?? []));
  return dtos;
}

/**
 * Create `mention` notifications for a post caption or a comment body.
 *
 * `mentioned` = every user that RESOLVED to a real account in the text —
 * including the author and blocked users — because it feeds the public
 * `mentions` DTO field ("who was mentioned"). `notified` is the stricter set
 * that actually received a notification (excludes self, blocked, banned).
 */
export async function notifyMentions(
  db: Db,
  params: {
    text: string;
    author: UserRow;
    postId?: string | null;
    commentId?: string | null;
    /** Optional allowlist of lowercased usernames (e.g., only newly added mentions on edit). */
    onlyUsernames?: ReadonlySet<string>;
  },
): Promise<{ notified: UserRow[]; mentioned: MentionDto[] }> {
  const usernames = extractMentionUsernames(params.text);
  if (usernames.length === 0) return { notified: [], mentioned: [] };

  const candidates = await resolveMentionedUsers(db, usernames);
  const authorName = params.author.display_name || params.author.username;
  const body =
    params.text.length > MENTION_BODY_MAX ? `${params.text.slice(0, MENTION_BODY_MAX)}…` : params.text;
  const notified: UserRow[] = [];

  for (const target of candidates) {
    if (params.onlyUsernames && !params.onlyUsernames.has(target.username.toLowerCase())) continue;
    if (target.id === params.author.id) continue;
    if (Number(target.is_banned ?? 0) !== 0) continue;

    // A block in either direction suppresses the mention notification.
    const blocked = await db.one(
      'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
      [params.author.id, target.id, target.id, params.author.id],
    );
    if (blocked) continue;

    await createNotification(db, {
      userId: target.id,
      type: 'mention',
      title: `${authorName} đã nhắc đến bạn`,
      body,
      data: {
        postId: params.postId ?? null,
        commentId: params.commentId ?? null,
        actorId: params.author.id,
      },
      actor: actorOf(params.author),
    });
    notified.push(target);
  }

  return { notified, mentioned: candidates.map(mentionDto) };
}

// ===========================================================================
// Share a post into DM conversations (contract §5.2)
// ===========================================================================

export const MAX_SHARE_TARGETS = 10;
const SHARE_CAPTION_MAX = 120;

export interface PostShareDto {
  conversationId: string;
  message: DmMessageDto;
}

export interface SharePostResult {
  shareUrl: string;
  shareCount: number;
  sharedTo: PostShareDto[];
}

/** Compact single-line caption used as the DM message body. */
function shareCaption(content: string): string {
  const clean = (content ?? '').replace(/\s+/g, ' ').trim();
  return clean.length > SHARE_CAPTION_MAX ? `${clean.slice(0, SHARE_CAPTION_MAX)}…` : clean;
}

function firstImageUrl(imageUrlsJson: string): string | null {
  try {
    const parsed = JSON.parse(imageUrlsJson) as unknown;
    if (!Array.isArray(parsed)) return null;
    const first = parsed.find((url): url is string => typeof url === 'string' && url.length > 0);
    return first ?? null;
  } catch {
    return null;
  }
}

/**
 * Assert the viewer may send into this conversation, mirroring the exact checks
 * `sendMessage` performs: exists, participant, direct (1:1), not blocked either
 * way, and the peer's `whoCanMessage` privacy allows it.
 *
 * Running this for every target up-front keeps a rejected share atomic: nothing
 * is written (no DM message, no share row) when any target is invalid.
 */
async function assertShareTarget(db: Db, me: UserRow, conversationId: string): Promise<void> {
  const conversation = await db.one<{ id: string; kind: string | null }>(
    'SELECT id, kind FROM conversations WHERE id = ?',
    [conversationId],
  );
  if (!conversation) throw notFound('Không tìm thấy hội thoại');
  if (conversation.kind === 'group') {
    throw forbidden('Chỉ có thể chia sẻ bài viết vào hội thoại 1:1', 'NOT_DIRECT_CONVERSATION');
  }
  const participants = await db.all<{ user_id: string }>(
    'SELECT user_id FROM conversation_participants WHERE conversation_id = ?',
    [conversationId],
  );
  const isParticipant = participants.some((row) => row.user_id === me.id);
  // Keep the historical FORBIDDEN code: the released mobile client maps it.
  if (!isParticipant) throw forbidden('Bạn không phải thành viên của hội thoại này');

  const otherId = participants.find((row) => row.user_id !== me.id)?.user_id;
  if (!otherId) return;
  const blocked = await db.one(
    'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
    [me.id, otherId, otherId, me.id],
  );
  if (blocked) throw forbidden('Bạn không thể nhắn tin với người dùng này', 'BLOCKED');
  if (!(await canDirectMessage(db, me, otherId))) {
    throw forbidden('Người dùng này đã giới hạn ai được nhắn tin cho họ', 'MESSAGE_BLOCKED');
  }
}

/**
 * `POST /posts/:id/share` — count the share and fan the post out into 1:1 DMs.
 *
 * `shareCount` counts `channel='link'` rows only, so it grows by exactly 1 per
 * call regardless of how many conversations the post was shared into (DM rows
 * use `channel='dm'` purely as an audit trail of the fan-out).
 */
export async function sharePost(
  db: Db,
  config: Config,
  me: UserRow,
  postId: string,
  rawConversationIds: unknown,
): Promise<SharePostResult> {
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post) throw notFound('Không tìm thấy bài viết');
  // Archived posts are private to their author — same rule as getPost().
  if (Number(post.archived_at ?? 0) > 0 && post.author_id !== me.id) throw notFound('Không tìm thấy bài viết');
  if (!(await canViewPost(db, post, me.id))) {
    throw forbidden('Bạn không có quyền chia sẻ bài viết riêng tư này');
  }

  const raw = Array.isArray(rawConversationIds) ? rawConversationIds : [];
  const conversationIds = [...new Set(raw.map((id) => String(id ?? '').trim()).filter(Boolean))];
  if (conversationIds.length > MAX_SHARE_TARGETS) {
    throw badRequest(`Chỉ có thể chia sẻ tới tối đa ${MAX_SHARE_TARGETS} hội thoại mỗi lần`);
  }

  // Validate every target BEFORE writing anything, so a 403/404/blocked share
  // leaves no DM message and no share row behind.
  for (const conversationId of conversationIds) {
    await assertShareTarget(db, me, conversationId);
  }

  const shareUrl = `${config.publicBaseUrl}/p/${post.id}`;
  const caption = shareCaption(post.content);
  const text = caption.length > 0 ? `${caption}\n${shareUrl}` : shareUrl;
  const firstImage = firstImageUrl(post.image_urls ?? '[]');
  const mediaUrl = firstImage && firstImage.length <= 2048 && /^(https?:\/\/|\/uploads\/)/.test(firstImage)
    ? firstImage
    : undefined;

  // Send through the real DM pipeline: block/privacy rules, notifications and
  // the `dm:new` realtime fan-out all apply. `sharedPostId` (and legacy
  // `forwardFromId`) carry the post id so clients render a post preview card.
  const sharedTo: PostShareDto[] = [];
  for (const conversationId of conversationIds) {
    const sent = await sendMessage(db, me, conversationId, {
      type: 'text',
      text,
      mediaUrl,
      forwardFromId: post.id,
      sharedPostId: post.id,
    });
    sharedTo.push({ conversationId, message: sent.message });
  }

  const now = nowMs();
  const shareCount = await db.tx(
    async (tx) => {
      await tx.run(
        'INSERT INTO post_shares (id, post_id, user_id, channel, conversation_id, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        [uuid(), post.id, me.id, 'link', null, now],
      );
      for (const target of sharedTo) {
        await tx.run(
          'INSERT INTO post_shares (id, post_id, user_id, channel, conversation_id, created_at) VALUES (?, ?, ?, ?, ?, ?)',
          [uuid(), post.id, me.id, 'dm', target.conversationId, now],
        );
      }
      await tx.run('UPDATE posts SET share_count = COALESCE(share_count, 0) + 1 WHERE id = ?', [post.id]);
      const row = await tx.one<{ share_count: number }>('SELECT share_count FROM posts WHERE id = ?', [post.id]);
      return Number(row?.share_count ?? 0);
    },
    { immediate: true },
  );

  return { shareUrl, shareCount, sharedTo };
}

export type { DmMessageDto };
