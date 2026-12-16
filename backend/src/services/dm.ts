/**
 * Direct messages — 1:1 and group conversations, media messages, receipts,
 * typing, and the v2 message operations (reactions / reply / edit / unsend /
 * pins / forward / search). Contract: 03-docs/API_DM_V2.md.
 *
 * Additive feature; nothing here changes existing shapes. Messages are emitted to
 * both participants' user rooms (`dm:new`), receipts/typing to the peer, and a
 * `dm` notification is only written when the recipient is NOT actively viewing
 * that conversation (plus per-conversation unread dedupe) — no notification spam.
 */
import { createHash } from 'node:crypto';
import type { Db } from '../db/types.ts';
import { getConfig } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, badRequestCode, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import { decodeCursor, encodeCursor, parsePageQuery } from '../lib/validate.ts';
import { loadUserPublic, loadUserPublics, loadUserRows, type PostRow, type UserPublicDto, type UserRow } from '../lib/shapes.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { actorOf, createNotification } from './notifications.ts';
import { canDirectMessage } from './privacy.ts';
import { findSticker } from './stickers.ts';

export type DmMessageType = 'text' | 'image' | 'voice' | 'sticker';

/** Emoji allowed as message reactions (contract §2.3). */
export const ALLOWED_REACTIONS = ['❤️', '😂', '😮', '😢', '👍', '🔥'] as const;

export const EDIT_WINDOW_MS = 15 * 60 * 1000;
export const UNSEND_WINDOW_MS = 24 * 60 * 60 * 1000;
export const MAX_PINS_PER_CONVERSATION = 20;

export interface DmSenderDto {
  id: string;
  displayName: string;
  avatarUrl: string | null;
}

/** Compact preview of the message a reply points at (contract §2.1). */
export interface DmReplyPreviewDto {
  id: string;
  senderId: string;
  senderName: string | null;
  type: DmMessageType;
  text: string;
  deleted: boolean;
  /** Built-in sticker id when the quoted message is a sticker (v3.5.0). */
  stickerId: string | null;
}

export interface DmReactionDto {
  emoji: string;
  count: number;
  mine: boolean;
}

export interface DmSharedPostAuthorDto {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
}

export interface DmSharedPostPreviewDto {
  id: string;
  imageUrl: string | null;
  text: string;
  author: DmSharedPostAuthorDto | null;
}

export interface DmMessageDto {
  id: string;
  conversationId: string;
  senderId: string;
  sender: DmSenderDto | null;
  type: DmMessageType;
  text: string;
  mediaUrl: string | null;
  durationMs: number;
  createdAt: string;
  // ---- v2 additive fields (always present, may be null/false/[]) ----
  replyToId: string | null;
  replyTo: DmReplyPreviewDto | null;
  forwardedFromId: string | null;
  deletedAt: string | null;
  editedAt: string | null;
  pinned: boolean;
  reactions: DmReactionDto[];
  // ---- v3.5.0 additive: sticker messages ----
  /** Built-in sticker id (services/stickers.ts); null for every other type. */
  stickerId: string | null;
  /** Resolved catalog entry, so the client never ships the catalog itself. */
  sticker: { id: string; name: string; emoji: string } | null;
  // ---- v7.2 additive: shared post preview ----
  sharedPostId: string | null;
  sharedPost: DmSharedPostPreviewDto | null;
  // ---- v8.1 additive: true client-side End-to-End Encryption (X25519 + ChaCha20-Poly1305) ----
  isEncrypted: boolean;
  encryptionAlgo: string | null;
  ciphertext: string | null;
  nonce: string | null;
  senderPublicKey: string | null;
  recipientPublicKey: string | null;
  keyVersion: number;
}

export interface ConversationDto {
  id: string;
  otherUser: UserPublicDto | null;
  lastMessage: DmMessageDto | null;
  unreadCount: number;
  lastActivityAt: string;
  createdAt: string;
  participants: UserPublicDto[];
  // ---- v2 additive fields: group support (contract §3.1) ----
  kind: 'direct' | 'group';
  title: string | null;
  avatarUrl: string | null;
  memberCount: number;
  myRole: 'owner' | 'admin' | 'member';
  /** Additive (v8.1): peer's last read message id in 1:1 chats for initial double-tick hydration. */
  peerLastReadMessageId?: string | null;
}

interface ConversationRow {
  id: string;
  created_at: number;
  updated_at: number;
  last_message_id: string | null;
  last_message_at: number | null;
  kind?: string | null;
  title?: string | null;
  avatar_url?: string | null;
  created_by?: string | null;
}

interface ParticipantRow {
  conversation_id: string;
  user_id: string;
  last_read_message_id: string | null;
  last_read_at: number | null;
  role?: string | null;
  joined_at?: number | null;
  muted?: number | null;
}

interface DmMessageRow {
  id: string;
  conversation_id: string;
  sender_id: string;
  type: string;
  text: string;
  media_url: string | null;
  duration_ms: number;
  created_at: number;
  reply_to_id?: string | null;
  forwarded_from_id?: string | null;
  deleted_at?: number | null;
  edited_at?: number | null;
  sticker_id?: string | null;
  shared_post_id?: string | null;
  is_encrypted?: number | null;
  encryption_algo?: string | null;
  ciphertext?: string | null;
  nonce?: string | null;
  sender_public_key?: string | null;
  recipient_public_key?: string | null;
  key_version?: number | null;
}

// "recipient is viewing this conversation" — set by the socket `dm:open` /
// `dm:typing` events, short TTL so it heals if a client disconnects abruptly.
const ACTIVE_TTL_MS = 90_000;
const activeConversation = new Map<string, { conversationId: string; expiresAt: number }>();

export function markDmActive(userId: string, conversationId: string): void {
  activeConversation.set(userId, { conversationId, expiresAt: nowMs() + ACTIVE_TTL_MS });
}

export function clearDmActive(userId: string, conversationId?: string): void {
  const current = activeConversation.get(userId);
  if (current && (!conversationId || current.conversationId === conversationId)) {
    activeConversation.delete(userId);
  }
}

export function isDmActive(userId: string, conversationId: string): boolean {
  const current = activeConversation.get(userId);
  if (!current) return false;
  if (current.expiresAt < nowMs()) {
    activeConversation.delete(userId);
    return false;
  }
  return current.conversationId === conversationId;
}

export function resetDmActiveForTests(): void {
  activeConversation.clear();
}

function senderDto(user: UserRow): DmSenderDto {
  return {
    id: user.id,
    displayName: user.display_name || user.username,
    avatarUrl: user.avatar_url ?? null,
  };
}

function mapMessage(row: DmMessageRow, sender: DmSenderDto | null): DmMessageDto {
  const deleted = Number(row.deleted_at ?? 0) > 0;
  const rawType = String(row.type ?? 'text');
  const type: DmMessageType =
    rawType === 'image' || rawType === 'voice' || rawType === 'sticker' ? (rawType as DmMessageType) : 'text';
  const stickerId = deleted ? null : (row.sticker_id ?? null);
  const stickerDef = stickerId ? findSticker(stickerId) : null;
  return {
    id: row.id,
    conversationId: row.conversation_id,
    senderId: row.sender_id,
    sender,
    type,
    // A recalled message never leaks its original body/media (contract §2.1).
    text: deleted ? '' : (row.text ?? ''),
    mediaUrl: deleted ? null : (row.media_url ?? null),
    durationMs: deleted ? 0 : Number(row.duration_ms ?? 0),
    createdAt: iso(row.created_at) as string,
    replyToId: row.reply_to_id ?? null,
    replyTo: null,
    forwardedFromId: row.forwarded_from_id ?? null,
    deletedAt: deleted ? (iso(Number(row.deleted_at)) as string) : null,
    editedAt: Number(row.edited_at ?? 0) > 0 ? (iso(Number(row.edited_at)) as string) : null,
    pinned: false,
    reactions: [],
    // A sticker id whose catalog entry was removed still round-trips so old
    // messages keep rendering a placeholder instead of turning into text.
    stickerId: deleted ? null : (stickerId ?? null),
    sticker: stickerId
      ? { id: stickerId, name: stickerDef?.name ?? stickerId, emoji: stickerDef?.emoji ?? '🙂' }
      : null,
    sharedPostId: deleted ? null : (row.shared_post_id ?? null),
    sharedPost: null,
    isEncrypted: deleted ? false : Number(row.is_encrypted ?? 0) === 1,
    encryptionAlgo: deleted ? null : (row.encryption_algo ?? null),
    ciphertext: deleted ? null : (row.ciphertext ?? null),
    nonce: deleted ? null : (row.nonce ?? null),
    senderPublicKey: deleted ? null : (row.sender_public_key ?? null),
    recipientPublicKey: deleted ? null : (row.recipient_public_key ?? null),
    keyVersion: Number(row.key_version ?? 1),
  };
}

function firstPostImageUrl(raw: string | null | undefined): string | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return null;
    const first = parsed.find((u): u is string => typeof u === 'string' && u.trim().length > 0);
    return first ?? null;
  } catch {
    return null;
  }
}

/**
 * Batch-load `sharedPost` previews for a batch of DM messages (no N+1).
 *
 * Enforces post deletion, archive, and `visibility = 'followers'` checks for
 * [viewerId] so a deleted, archived, or locked post never leaks into DM history.
 */
async function attachSharedPosts(db: Db, messages: DmMessageDto[], viewerId: string): Promise<void> {
  const postIds = [
    ...new Set(
      messages
        .filter((m) => !m.deletedAt && typeof m.sharedPostId === 'string' && m.sharedPostId.length > 0)
        .map((m) => m.sharedPostId as string),
    ),
  ];
  if (postIds.length === 0) return;

  const placeholders = postIds.map(() => '?').join(', ');
  const postRows = await db.all<PostRow>(
    `SELECT * FROM posts WHERE id IN (${placeholders}) AND deleted = 0 AND archived_at IS NULL`,
    postIds,
  );
  if (postRows.length === 0) return;

  // Check follow edges for any `followers`-only posts in one batch query.
  const followerOnlyAuthors = [
    ...new Set(
      postRows
        .filter((p) => p.visibility === 'followers' && p.author_id !== viewerId)
        .map((p) => p.author_id),
    ),
  ];
  const followed = new Set<string>();
  if (followerOnlyAuthors.length > 0) {
    const fPlaceholders = followerOnlyAuthors.map(() => '?').join(', ');
    const fRows = await db.all<{ following_id: string }>(
      `SELECT following_id FROM follows WHERE follower_id = ? AND following_id IN (${fPlaceholders})`,
      [viewerId, ...followerOnlyAuthors],
    );
    for (const row of fRows) followed.add(row.following_id);
  }

  // Check private communities for any shared community posts in one batch query.
  const commIds = [
    ...new Set(
      postRows
        .map((p) => p.community_id)
        .filter((cid): cid is string => typeof cid === 'string' && cid.length > 0),
    ),
  ];
  const hiddenCommunities = new Set<string>();
  if (commIds.length > 0) {
    const cPh = commIds.map(() => '?').join(', ');
    const privComms = await db.all<{ id: string; owner_id: string }>(
      `SELECT id, owner_id FROM communities WHERE is_public = 0 AND id IN (${cPh})`,
      commIds,
    );
    if (privComms.length > 0) {
      const privIds = privComms.map((c) => c.id);
      const pPh = privIds.map(() => '?').join(', ');
      const mems = await db.all<{ community_id: string }>(
        `SELECT community_id FROM community_members WHERE user_id = ? AND community_id IN (${pPh})`,
        [viewerId, ...privIds],
      );
      const memSet = new Set(mems.map((m) => m.community_id));
      for (const c of privComms) {
        if (c.owner_id !== viewerId && !memSet.has(c.id)) hiddenCommunities.add(c.id);
      }
    }
  }

  const visiblePosts = postRows.filter(
    (p) =>
      (p.visibility !== 'followers' || p.author_id === viewerId || followed.has(p.author_id)) &&
      (!p.community_id || !hiddenCommunities.has(p.community_id)),
  );
  if (visiblePosts.length === 0) return;

  const authorRows = await loadUserRows(
    db,
    visiblePosts.map((p) => p.author_id),
  );
  const previewById = new Map<string, DmSharedPostPreviewDto>();
  for (const post of visiblePosts) {
    const authorRow = authorRows.get(post.author_id);
    const snippet = (post.content ?? '').replace(/\s+/g, ' ').trim();
    previewById.set(post.id, {
      id: post.id,
      imageUrl: firstPostImageUrl(post.image_urls),
      text: snippet.length > 200 ? `${snippet.slice(0, 200)}…` : snippet,
      author: authorRow
        ? {
            id: authorRow.id,
            username: authorRow.username,
            displayName: authorRow.display_name || authorRow.username,
            avatarUrl: authorRow.avatar_url ?? null,
          }
        : null,
    });
  }

  for (const message of messages) {
    if (message.deletedAt || !message.sharedPostId) {
      message.sharedPost = null;
      continue;
    }
    message.sharedPost = previewById.get(message.sharedPostId) ?? null;
  }
}

/** Fill the `replyTo` preview for a batch of messages (one query per call). */
async function attachReplyPreviews(db: Db, messages: DmMessageDto[]): Promise<void> {
  const replyIds = [...new Set(messages.map((m) => m.replyToId).filter((id): id is string => Boolean(id)))];
  if (replyIds.length === 0) return;
  const placeholders = replyIds.map(() => '?').join(', ');
  const rows = await db.all<DmMessageRow>(`SELECT * FROM dm_messages WHERE id IN (${placeholders})`, replyIds);
  const byId = new Map(rows.map((row) => [row.id, row]));
  const senderIds = [...new Set(rows.map((row) => row.sender_id))];
  const senders = senderIds.length > 0 ? await loadUserPublics(db, senderIds) : new Map();
  for (const message of messages) {
    if (!message.replyToId) continue;
    const original = byId.get(message.replyToId);
    if (!original) {
      message.replyTo = {
        id: message.replyToId,
        senderId: '',
        senderName: null,
        type: 'text',
        text: '',
        deleted: true,
        stickerId: null,
      };
      continue;
    }
    const deleted = Number(original.deleted_at ?? 0) > 0;
    const senderPublic = senders.get(original.sender_id);
    const originalType = String(original.type ?? 'text');
    const originalEncrypted = Number(original.is_encrypted ?? 0) === 1;
    message.replyTo = {
      id: original.id,
      senderId: original.sender_id,
      senderName: senderPublic?.displayName ?? null,
      type: (originalType === 'image' || originalType === 'voice' || originalType === 'sticker'
        ? originalType
        : 'text') as DmMessageType,
      text: deleted ? '' : (originalEncrypted ? '🔒 Tin nhắn mã hóa đầu cuối' : (original.text ?? '')),
      deleted,
      stickerId: deleted ? null : (original.sticker_id ?? null),
    };
  }
}

/** Fill `pinned` + `reactions` for a batch of messages. */
async function attachPinsAndReactions(db: Db, messages: DmMessageDto[], viewerId: string): Promise<void> {
  if (messages.length === 0) return;
  const ids = messages.map((m) => m.id);
  const placeholders = ids.map(() => '?').join(', ');

  const pins = await db.all<{ message_id: string }>(
    `SELECT message_id FROM conversation_pins WHERE message_id IN (${placeholders})`,
    ids,
  );
  const pinnedIds = new Set(pins.map((row) => row.message_id));

  const reactionRows = await db.all<{ message_id: string; emoji: string; user_id: string }>(
    `SELECT message_id, emoji, user_id FROM dm_reactions WHERE message_id IN (${placeholders})`,
    ids,
  );
  const grouped = new Map<string, Map<string, { count: number; mine: boolean }>>();
  for (const row of reactionRows) {
    let byEmoji = grouped.get(row.message_id);
    if (!byEmoji) {
      byEmoji = new Map();
      grouped.set(row.message_id, byEmoji);
    }
    const current = byEmoji.get(row.emoji) ?? { count: 0, mine: false };
    current.count += 1;
    if (row.user_id === viewerId) current.mine = true;
    byEmoji.set(row.emoji, current);
  }

  for (const message of messages) {
    message.pinned = pinnedIds.has(message.id);
    const byEmoji = grouped.get(message.id);
    if (byEmoji) {
      message.reactions = [...byEmoji.entries()].map(([emoji, value]) => ({
        emoji,
        count: value.count,
        mine: value.mine,
      }));
    }
  }
}

/** Full DTO enrichment used by every read path. */
async function enrichMessages(db: Db, messages: DmMessageDto[], viewerId: string): Promise<DmMessageDto[]> {
  for (const message of messages) {
    if (message.deletedAt) message.reactions = [];
  }
  await attachReplyPreviews(db, messages);
  await attachPinsAndReactions(db, messages, viewerId);
  await attachSharedPosts(db, messages, viewerId);
  return messages;
}

async function participantsOf(db: Db, conversationId: string): Promise<ParticipantRow[]> {
  return db.all<ParticipantRow>('SELECT * FROM conversation_participants WHERE conversation_id = ?', [conversationId]);
}

/**
 * Assert the viewer belongs to the conversation.
 *
 * Returns `{ self, other, isGroup }`; `other` is `undefined` when the viewer is
 * the only remaining participant (possible after group removals).
 */
async function assertParticipant(
  db: Db,
  conversationId: string,
  userId: string,
): Promise<{ self: ParticipantRow; other: ParticipantRow | undefined; isGroup: boolean }> {
  const participants = await participantsOf(db, conversationId);
  const self = participants.find((row) => row.user_id === userId);
  // Keep the historical FORBIDDEN code: the released mobile client maps it.
  if (!self) throw forbidden('Bạn không phải thành viên của hội thoại này');
  const conversation = await db.one<ConversationRow>('SELECT * FROM conversations WHERE id = ?', [conversationId]);
  const isGroup = conversation?.kind === 'group';
  const other = participants.find((row) => row.user_id !== userId);
  return { self, other, isGroup };
}

async function unreadCount(db: Db, conversationId: string, participant: ParticipantRow): Promise<number> {
  const row = await db.one<{ c: number }>(
    `SELECT COUNT(*) AS c FROM dm_messages
     WHERE conversation_id = ? AND sender_id <> ? AND deleted_at IS NULL
       AND created_at > COALESCE((SELECT created_at FROM dm_messages WHERE id = ?), 0)`,
    [conversationId, participant.user_id, participant.last_read_message_id],
  );
  return Number(row?.c ?? 0);
}

async function conversationDto(db: Db, row: ConversationRow, viewerId: string): Promise<ConversationDto> {
  const participants = await participantsOf(db, row.id);
  const users = await loadUserPublics(db, participants.map((part) => part.user_id), viewerId);
  const other = participants.find((part) => part.user_id !== viewerId);
  const selfPart = participants.find((part) => part.user_id === viewerId);
  const lastMessageRow = row.last_message_id
    ? await db.one<DmMessageRow>('SELECT * FROM dm_messages WHERE id = ?', [row.last_message_id])
    : null;
  let lastMessage: DmMessageDto | null = null;
  if (lastMessageRow) {
    const sender = await loadUserPublic(db, lastMessageRow.sender_id, viewerId);
    lastMessage = mapMessage(
      lastMessageRow,
      sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null,
    );
    await enrichMessages(db, [lastMessage], viewerId);
  }
  const kind: 'direct' | 'group' = row.kind === 'group' ? 'group' : 'direct';
  const role = (selfPart?.role ?? 'member') as string;
  return {
    id: row.id,
    otherUser: kind === 'group' ? null : other ? users.get(other.user_id) ?? null : null,
    lastMessage,
    unreadCount: selfPart ? await unreadCount(db, row.id, selfPart) : 0,
    lastActivityAt: iso(row.last_message_at ?? row.updated_at) as string,
    createdAt: iso(row.created_at) as string,
    participants: participants.map((part) => users.get(part.user_id)).filter(Boolean) as UserPublicDto[],
    kind,
    title: row.title ?? null,
    avatarUrl: row.avatar_url ?? null,
    memberCount: participants.length,
    myRole: role === 'owner' || role === 'admin' ? role : 'member',
    peerLastReadMessageId: kind === 'group' ? null : (other?.last_read_message_id ?? null),
  };
}

async function findConversationBetween(db: Db, a: string, b: string): Promise<ConversationRow | null> {
  return db.one<ConversationRow>(
    `SELECT c.* FROM conversations c
     JOIN conversation_participants p1 ON p1.conversation_id = c.id AND p1.user_id = ?
     JOIN conversation_participants p2 ON p2.conversation_id = c.id AND p2.user_id = ?
     WHERE COALESCE(c.kind, 'direct') = 'direct'
       AND (SELECT COUNT(*) FROM conversation_participants p WHERE p.conversation_id = c.id) = 2
     ORDER BY c.created_at ASC LIMIT 1`,
    [a, b],
  );
}

/** GET /conversations — most recent activity first, with batch-loaded participants, last messages & unread counts (zero N+1). */
export async function listConversations(db: Db, viewerId: string): Promise<{ items: ConversationDto[] }> {
  const rows = await db.all<ConversationRow>(
    `SELECT c.* FROM conversations c
     JOIN conversation_participants p ON p.conversation_id = c.id AND p.user_id = ?
     ORDER BY COALESCE(c.last_message_at, c.updated_at) DESC, c.created_at DESC
     LIMIT 200`,
    [viewerId],
  );
  if (rows.length === 0) return { items: [] };

  const convIds = rows.map((r) => r.id);
  const convPh = convIds.map(() => '?').join(', ');

  // 1. Batch-load all participants across all conversations
  const allParts = await db.all<ParticipantRow>(
    `SELECT * FROM conversation_participants WHERE conversation_id IN (${convPh})`,
    convIds,
  );
  const partsByConv = new Map<string, ParticipantRow[]>();
  const userIds = new Set<string>();
  for (const p of allParts) {
    let arr = partsByConv.get(p.conversation_id);
    if (!arr) {
      arr = [];
      partsByConv.set(p.conversation_id, arr);
    }
    arr.push(p);
    userIds.add(p.user_id);
  }

  // 2. Batch-load last messages + unread counts in parallel
  const lastMsgIds = [...new Set(rows.map((r) => r.last_message_id).filter((id): id is string => Boolean(id)))];
  const [lastMsgRows, unreadRows] = await Promise.all([
    lastMsgIds.length > 0
      ? db.all<DmMessageRow>(
          `SELECT * FROM dm_messages WHERE id IN (${lastMsgIds.map(() => '?').join(', ')})`,
          lastMsgIds,
        )
      : Promise.resolve([] as DmMessageRow[]),
    db.all<{ conversation_id: string; c: number }>(
      `SELECT m.conversation_id, COUNT(*) AS c
         FROM dm_messages m
         JOIN conversation_participants p
           ON p.conversation_id = m.conversation_id AND p.user_id = ?
         LEFT JOIN dm_messages lm ON lm.id = p.last_read_message_id
        WHERE m.conversation_id IN (${convPh})
          AND m.sender_id <> ?
          AND m.deleted_at IS NULL
          AND m.created_at > COALESCE(lm.created_at, 0)
        GROUP BY m.conversation_id`,
      [viewerId, ...convIds, viewerId],
    ),
  ]);

  for (const m of lastMsgRows) userIds.add(m.sender_id);
  const users = await loadUserPublics(db, [...userIds], viewerId);

  const lastMsgById = new Map<string, DmMessageDto>();
  const lastMsgDtos: DmMessageDto[] = [];
  for (const m of lastMsgRows) {
    const sender = users.get(m.sender_id);
    const dto = mapMessage(m, sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null);
    lastMsgById.set(m.id, dto);
    lastMsgDtos.push(dto);
  }
  if (lastMsgDtos.length > 0) {
    await enrichMessages(db, lastMsgDtos, viewerId);
  }

  const unreadByConv = new Map(unreadRows.map((r) => [r.conversation_id, Number(r.c ?? 0)]));

  const items: ConversationDto[] = rows.map((row) => {
    const participants = partsByConv.get(row.id) ?? [];
    const other = participants.find((part) => part.user_id !== viewerId);
    const selfPart = participants.find((part) => part.user_id === viewerId);
    const kind: 'direct' | 'group' = row.kind === 'group' ? 'group' : 'direct';
    const role = (selfPart?.role ?? 'member') as string;
    return {
      id: row.id,
      otherUser: kind === 'group' ? null : other ? users.get(other.user_id) ?? null : null,
      lastMessage: row.last_message_id ? lastMsgById.get(row.last_message_id) ?? null : null,
      unreadCount: unreadByConv.get(row.id) ?? 0,
      lastActivityAt: iso(row.last_message_at ?? row.updated_at) as string,
      createdAt: iso(row.created_at) as string,
      participants: participants.map((part) => users.get(part.user_id)).filter(Boolean) as UserPublicDto[],
      kind,
      title: row.title ?? null,
      avatarUrl: row.avatar_url ?? null,
      memberCount: participants.length,
      myRole: role === 'owner' || role === 'admin' ? role : 'member',
      peerLastReadMessageId: kind === 'group' ? null : (other?.last_read_message_id ?? null),
    };
  });

  return { items };
}

/** POST /conversations {userId} — get-or-create a 1:1 conversation. */
export async function getOrCreateConversation(
  db: Db,
  me: UserRow,
  otherId: string,
): Promise<{ conversation: ConversationDto; created: boolean }> {
  if (!otherId || otherId === me.id) throw badRequest('Không thể tạo hội thoại với chính mình');
  const other = await db.one('SELECT id FROM users WHERE id = ? AND deleted_at IS NULL', [otherId]);
  if (!other) throw notFound('Không tìm thấy người dùng');
  const existing = await findConversationBetween(db, me.id, otherId);
  if (existing) return { conversation: await conversationDto(db, existing, me.id), created: false };
  const id = uuid();
  const now = nowMs();
  await db.tx(async (tx) => {
    await tx.run('INSERT INTO conversations (id, created_at, updated_at, last_message_id, last_message_at) VALUES (?, ?, ?, NULL, NULL)', [
      id,
      now,
      now,
    ]);
    await tx.run(
      'INSERT INTO conversation_participants (conversation_id, user_id, last_read_message_id, last_read_at) VALUES (?, ?, NULL, 0)',
      [id, me.id],
    );
    await tx.run(
      'INSERT INTO conversation_participants (conversation_id, user_id, last_read_message_id, last_read_at) VALUES (?, ?, NULL, 0)',
      [id, otherId],
    );
  });
  const row = await db.one<ConversationRow>('SELECT * FROM conversations WHERE id = ?', [id]);
  return { conversation: await conversationDto(db, row!, me.id), created: true };
}

/** GET /conversations/:id — detail with participants. */
export async function getConversationDetail(
  db: Db,
  viewerId: string,
  conversationId: string,
): Promise<{ conversation: ConversationDto }> {
  const row = await db.one<ConversationRow>('SELECT * FROM conversations WHERE id = ?', [conversationId]);
  if (!row) throw notFound('Không tìm thấy hội thoại');
  await assertParticipant(db, conversationId, viewerId);
  return { conversation: await conversationDto(db, row, viewerId) };
}

/** GET /conversations/:id/messages — newest-first, cursor paginated. */
export async function listMessages(
  db: Db,
  viewerId: string,
  conversationId: string,
  query: Record<string, unknown>,
): Promise<{ items: DmMessageDto[]; nextCursor: string | null }> {
  await assertParticipant(db, conversationId, viewerId);
  const { limit, cursor: rawCursor } = parsePageQuery(query, 30, 100);
  const cursor = decodeCursor(rawCursor);
  const conditions = ['conversation_id = ?'];
  const params: Array<string | number> = [conversationId];
  if (cursor) {
    conditions.push('(created_at < ? OR (created_at = ? AND id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<DmMessageRow>(
    `SELECT * FROM dm_messages WHERE ${conditions.join(' AND ')} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const end = rows.length > limit ? limit : rows.length;
  const page = rows.slice(0, end);
  const senders = await loadUserPublics(db, [...new Set(page.map((row) => row.sender_id))]);
  const items = page.map((row) => {
    const sender = senders.get(row.sender_id);
    return mapMessage(row, sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null);
  });
  await enrichMessages(db, items, viewerId);
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: last.created_at, id: last.id });
  }
  return { items, nextCursor };
}

function previewFor(type: DmMessageType, text: string, isEncrypted = false): string {
  if (isEncrypted) return '🔒 Tin nhắn được mã hóa đầu cuối';
  if (type === 'image') return text || '📷 Đã gửi một ảnh';
  if (type === 'voice') return text || '🎤 Đã gửi tin nhắn thoại';
  if (type === 'sticker') return text || '🙂 Đã gửi một nhãn dán';
  return text.length > 90 ? `${text.slice(0, 90)}…` : text;
}

async function hasUnreadDmNotification(db: Db, userId: string, conversationId: string): Promise<boolean> {
  const row = await db.one(
    "SELECT 1 AS x FROM notifications WHERE user_id = ? AND type = 'dm' AND read = 0 AND data LIKE ? LIMIT 1",
    [userId, `%"conversationId":"${conversationId}"%`],
  );
  return Boolean(row);
}

export function validateBase64ByteLength(raw: string, expectedBytes: number, fieldName: string): Buffer {
  const cleaned = raw.trim();
  if (!/^[A-Za-z0-9+/=_-]+$/.test(cleaned)) {
    throw badRequest(`${fieldName} không đúng định dạng base64`);
  }
  const normalized = cleaned.replace(/-/g, '+').replace(/_/g, '/');
  const buf = Buffer.from(normalized, 'base64');
  if (buf.length !== expectedBytes) {
    throw badRequest(`${fieldName} phải có độ dài chính xác ${expectedBytes} byte`);
  }
  return buf;
}

/** POST /conversations/:id/messages — text / image / voice / sticker + optional client-side E2EE + realtime fan-out. */
export async function sendMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  input: {
    type?: unknown;
    text?: unknown;
    mediaUrl?: unknown;
    durationMs?: unknown;
    replyToId?: unknown;
    forwardFromId?: unknown;
    /** Built-in sticker id (v3.5.0); only meaningful with `type: 'sticker'`. */
    stickerId?: unknown;
    /** Shared post id (v7.2); stored on `dm_messages.shared_post_id`. */
    sharedPostId?: unknown;
    /** v8.1 client-side E2EE fields (zero-knowledge ciphertext relay). */
    isEncrypted?: unknown;
    encryptionAlgo?: unknown;
    ciphertext?: unknown;
    nonce?: unknown;
    senderPublicKey?: unknown;
    recipientPublicKey?: unknown;
    keyVersion?: unknown;
  },
): Promise<{ message: DmMessageDto }> {
  const { isGroup } = await assertParticipant(db, conversationId, me.id);
  const participants = await participantsOf(db, conversationId);
  const otherParticipants = participants.filter((part) => part.user_id !== me.id);

  // Block list wins for 1:1 conversations. A group is not silenced by one
  // pairwise block — that would let a single user mute a whole room.
  if (!isGroup) {
    const otherId = otherParticipants[0]?.user_id;
    if (otherId) {
      const blocked = await db.one(
        'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
        [me.id, otherId, otherId, me.id],
      );
      if (blocked) throw forbidden('Bạn không thể nhắn tin với người dùng này', 'BLOCKED');
      if (!(await canDirectMessage(db, me, otherId))) {
        throw forbidden('Người dùng này đã giới hạn ai được nhắn tin cho họ', 'MESSAGE_BLOCKED');
      }
    }
  }

  // ---- forward: copy the source message content (contract §2.2) ----
  const forwardFrom = typeof input.forwardFromId === 'string' ? input.forwardFromId.trim() : '';
  let forwardedFromId: string | null = null;
  const rawSharedPostId = typeof input.sharedPostId === 'string' ? input.sharedPostId.trim() : '';
  let sharedPostId: string | null = rawSharedPostId.length > 0 ? rawSharedPostId : null;
  let type: DmMessageType =
    input.type === 'image'
      ? 'image'
      : input.type === 'voice'
        ? 'voice'
        : input.type === 'sticker'
          ? 'sticker'
          : 'text';
  let text = typeof input.text === 'string' ? input.text.trim() : '';
  let mediaUrl = typeof input.mediaUrl === 'string' ? input.mediaUrl.trim() : '';
  let durationMs = 0;
  let stickerId = typeof input.stickerId === 'string' ? input.stickerId.trim() : '';

  if (forwardFrom) {
    const source = await db.one<DmMessageRow>('SELECT * FROM dm_messages WHERE id = ?', [forwardFrom]);
    if (source) {
      // Forwarding an existing DM message: copy its content verbatim.
      if (Number(source.deleted_at ?? 0) > 0) {
        throw notFound('Không tìm thấy tin nhắn để chuyển tiếp', 'MESSAGE_NOT_FOUND');
      }
      if (Number(source.is_encrypted ?? 0) === 1) {
        throw badRequest('Tin nhắn mã hóa đầu cuối cần được mã hóa lại trên thiết bị khi chuyển tiếp');
      }
      // The forwarder must be able to read the source conversation.
      try {
        await assertParticipant(db, source.conversation_id, me.id);
      } catch {
        throw forbidden('Bạn không có quyền chuyển tiếp tin nhắn này', 'NOT_PARTICIPANT');
      }
      forwardedFromId = source.id;
      const sourceType = String(source.type ?? 'text');
      type = (sourceType === 'image' || sourceType === 'voice' || sourceType === 'sticker'
        ? sourceType
        : 'text') as DmMessageType;
      text = source.text ?? '';
      mediaUrl = source.media_url ?? '';
      durationMs = Number(source.duration_ms ?? 0);
      stickerId = source.sticker_id ?? '';
      if (!sharedPostId && source.shared_post_id) sharedPostId = source.shared_post_id;
    } else {
      // Not a DM message — treat it as a shared post (contract §5.2). Enforce
      // deletion, archive, followers-only, and private-community visibility.
      const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [forwardFrom]);
      if (!post || (Number(post.archived_at ?? 0) > 0 && post.author_id !== me.id)) {
        throw notFound('Không tìm thấy nội dung để chuyển tiếp', 'MESSAGE_NOT_FOUND');
      }
      if (post.visibility === 'followers' && post.author_id !== me.id) {
        const follows = await db.one('SELECT 1 AS x FROM follows WHERE follower_id = ? AND following_id = ?', [
          me.id,
          post.author_id,
        ]);
        if (!follows) throw forbidden('Bạn không có quyền chuyển tiếp bài viết riêng tư này', 'FORBIDDEN');
      }
      if (post.community_id) {
        const comm = await db.one<{ is_public: number; owner_id: string }>(
          'SELECT is_public, owner_id FROM communities WHERE id = ?',
          [post.community_id],
        );
        if (comm && Number(comm.is_public ?? 1) === 0 && comm.owner_id !== me.id) {
          const member = await db.one(
            'SELECT 1 AS x FROM community_members WHERE community_id = ? AND user_id = ?',
            [post.community_id, me.id],
          );
          if (!member) throw forbidden('Bạn không có quyền chuyển tiếp bài viết trong nhóm riêng tư này', 'FORBIDDEN');
        }
      }
      forwardedFromId = post.id;
      sharedPostId = post.id;
    }
  }

  // ---- reply: must point inside the same conversation ----
  const replyToId = typeof input.replyToId === 'string' ? input.replyToId.trim() : '';
  if (replyToId) {
    const target = await db.one<{ id: string }>('SELECT id FROM dm_messages WHERE id = ? AND conversation_id = ?', [
      replyToId,
      conversationId,
    ]);
    if (!target) throw notFound('Không tìm thấy tin nhắn được trả lời', 'MESSAGE_NOT_FOUND');
  }

  // ---- sticker: must exist in the built-in catalog (v3.5.0) ----
  if (type === 'sticker') {
    const sticker = findSticker(stickerId);
    if (!sticker) throw badRequest('Nhãn dán không hợp lệ', { stickerId });
    // The sticker's own emoji doubles as the plain-text fallback, so a push
    // notification and an old client still show something meaningful.
    if (text.length === 0) text = sticker.emoji;
  } else {
    stickerId = '';
  }

  const isEncrypted = input.isEncrypted === true;
  let encryptionAlgo: string | null = null;
  let ciphertext: string | null = null;
  let nonce: string | null = null;
  let senderPublicKey: string | null = null;
  let recipientPublicKey: string | null = null;
  let keyVersion = 1;

  if (isEncrypted) {
    if (isGroup) {
      throw badRequest('Mã hóa đầu cuối 1:1 chỉ áp dụng cho hội thoại riêng tư');
    }
    const rawCipher = typeof input.ciphertext === 'string' ? input.ciphertext.trim() : '';
    const rawNonce = typeof input.nonce === 'string' ? input.nonce.trim() : '';
    const rawPub = typeof input.senderPublicKey === 'string' ? input.senderPublicKey.trim() : '';
    const rawRecPub = typeof input.recipientPublicKey === 'string' ? input.recipientPublicKey.trim() : '';
    if (rawCipher.length < 24 || rawCipher.length > 16_000) {
      throw badRequest('Bản mã E2EE không hợp lệ');
    }
    validateBase64ByteLength(rawNonce, 12, 'nonce');
    validateBase64ByteLength(rawPub, 32, 'senderPublicKey');
    if (rawRecPub.length > 0) {
      validateBase64ByteLength(rawRecPub, 32, 'recipientPublicKey');
      recipientPublicKey = rawRecPub;
    }
    const rawAlgo = typeof input.encryptionAlgo === 'string' ? input.encryptionAlgo.trim() : 'x25519-chacha20poly1305-v1';
    encryptionAlgo = rawAlgo.slice(0, 64) || 'x25519-chacha20poly1305-v1';
    ciphertext = rawCipher;
    nonce = rawNonce;
    senderPublicKey = rawPub;
    const kv = Number(input.keyVersion ?? 1);
    keyVersion = Number.isInteger(kv) && kv >= 1 && kv <= 10_000 ? kv : 1;
    // Zero-knowledge guarantee: NEVER persist plaintext alongside an encrypted payload.
    text = '';
  }

  if (text.length > 4000) throw badRequest('Tin nhắn tối đa 4000 ký tự');
  // A sticker carries no media: its art ships inside the app bundle.
  if (type !== 'text' && type !== 'sticker' && mediaUrl.length === 0) {
    throw badRequest('Tin nhắn đính kèm cần có mediaUrl');
  }
  if (mediaUrl.length > 2048) throw badRequest('mediaUrl quá dài');
  if (mediaUrl.length > 0) {
    const ownOrigin = (() => {
      try {
        return getConfig().publicBaseUrl;
      } catch {
        return undefined;
      }
    })();
    if (!isSafeMediaUrlString(mediaUrl, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin })) {
      throw badRequest('mediaUrl phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/');
    }
  }
  if (type === 'text' && !isEncrypted && text.length === 0) throw badRequest('Tin nhắn văn bản không được rỗng');
  if (input.durationMs !== undefined && input.durationMs !== null && !forwardFrom) {
    const parsed = Number(input.durationMs);
    if (!Number.isFinite(parsed) || parsed < 0 || parsed > 600_000) throw badRequest('durationMs không hợp lệ');
    durationMs = Math.round(parsed);
  }

  const messageId = uuid();
  const now = nowMs();
  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO dm_messages
         (id, conversation_id, sender_id, type, text, media_url, duration_ms, created_at, reply_to_id, forwarded_from_id, sticker_id, shared_post_id, is_encrypted, encryption_algo, ciphertext, nonce, sender_public_key, recipient_public_key, key_version)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        messageId,
        conversationId,
        me.id,
        type,
        text,
        mediaUrl.length > 0 ? mediaUrl : null,
        durationMs,
        now,
        replyToId || null,
        forwardedFromId,
        stickerId || null,
        sharedPostId,
        isEncrypted ? 1 : 0,
        encryptionAlgo,
        ciphertext,
        nonce,
        senderPublicKey,
        recipientPublicKey,
        keyVersion,
      ],
    );
    await tx.run('UPDATE conversations SET last_message_id = ?, last_message_at = ?, updated_at = ? WHERE id = ?', [
      messageId,
      now,
      now,
      conversationId,
    ]);
  });
  const row = await db.one<DmMessageRow>('SELECT * FROM dm_messages WHERE id = ?', [messageId]);
  const dto = mapMessage(row!, senderDto(me));
  await enrichMessages(db, [dto], me.id);

  // Every participant gets dm:new (sender included → multi-device sync).
  // Re-evaluate sharedPost visibility per recipient if a followers-only post was shared.
  for (const participant of participants) {
    let payloadMessage = dto;
    if (participant.user_id !== me.id && dto.sharedPostId) {
      const cloned: DmMessageDto = { ...dto, sharedPost: null };
      await attachSharedPosts(db, [cloned], participant.user_id);
      payloadMessage = cloned;
    }
    emitUser(participant.user_id, 'dm:new', { conversationId, message: payloadMessage });
  }
  markDmActive(me.id, conversationId);

  // Notification only when the peer is not viewing this conversation, and at
  // most one unread DM notification per conversation (no spam).
  for (const participant of otherParticipants) {
    if (isDmActive(participant.user_id, conversationId)) continue;
    if (await hasUnreadDmNotification(db, participant.user_id, conversationId)) continue;
    await createNotification(db, {
      userId: participant.user_id,
      type: 'dm',
      title: (isGroup ? (await groupTitleFor(db, conversationId)) : null) ?? (me.display_name || me.username),
      body: previewFor(type, text, isEncrypted),
      data: { conversationId, messageId, senderId: me.id, messageType: type, mediaUrl: mediaUrl || null, isEncrypted },
      actor: actorOf(me),
    });
  }

  return { message: dto };
}

async function groupTitleFor(db: Db, conversationId: string): Promise<string | null> {
  const row = await db.one<{ title: string | null }>('SELECT title FROM conversations WHERE id = ?', [conversationId]);
  return row?.title ?? null;
}

/** PATCH /conversations/:id/read — receipt up to a message id. */
export async function markRead(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string | null,
): Promise<{ ok: true; conversationId: string; lastReadMessageId: string | null; readAt: string; unreadCount: number }> {
  const { self } = await assertParticipant(db, conversationId, me.id);
  let targetId = self.last_read_message_id;
  const latest = await db.one<{ id: string; created_at: number }>(
    'SELECT id, created_at FROM dm_messages WHERE conversation_id = ? ORDER BY created_at DESC, id DESC LIMIT 1',
    [conversationId],
  );
  if (messageId) {
    const exists = await db.one<{ id: string }>('SELECT id FROM dm_messages WHERE id = ? AND conversation_id = ?', [
      messageId,
      conversationId,
    ]);
    if (!exists) throw notFound('Không tìm thấy tin nhắn');
    targetId = exists.id;
  } else if (latest) {
    targetId = latest.id;
  }
  const now = nowMs();
  await db.run(
    'UPDATE conversation_participants SET last_read_message_id = ?, last_read_at = ? WHERE conversation_id = ? AND user_id = ?',
    [targetId, now, conversationId, me.id],
  );
  const readAt = iso(now) as string;
  const participants = await participantsOf(db, conversationId);
  for (const participant of participants) {
    emitUser(participant.user_id, 'dm:read', { conversationId, userId: me.id, lastReadMessageId: targetId, readAt });
  }
  // v3.5.0 alias (`message:read`) — one fan-out point, no duplicate logic.
  emitMessageRead(
    participants.map((part) => part.user_id),
    me.id,
    { conversationId, lastReadMessageId: targetId, readAt },
  );
  markDmActive(me.id, conversationId);
  return { ok: true, conversationId, lastReadMessageId: targetId, readAt, unreadCount: 0 };
}

/** Socket `dm:typing` — fan out to the other participants (validated). */
export async function setDmTyping(
  db: Db,
  me: UserRow,
  conversationId: string,
  isTyping: boolean,
): Promise<{ conversationId: string; userId: string; isTyping: boolean }> {
  await assertParticipant(db, conversationId, me.id);
  if (isTyping) markDmActive(me.id, conversationId);
  const payload = { conversationId, userId: me.id, isTyping };
  const participants = await participantsOf(db, conversationId);
  for (const participant of participants) {
    if (participant.user_id !== me.id) emitUser(participant.user_id, 'dm:typing', payload);
  }
  // v3.5.0 alias (`message:typing`).
  emitMessageTyping(
    participants.map((part) => part.user_id),
    me.id,
    { conversationId, isTyping },
  );
  return payload;
}

// ===========================================================================
// DM v2 — message operations (contract: 03-docs/API_DM_V2.md §2)
// ===========================================================================

/** Load one message inside a conversation + assert membership. */
async function loadMessageForViewer(
  db: Db,
  viewerId: string,
  conversationId: string,
  messageId: string,
): Promise<{ row: DmMessageRow; dto: DmMessageDto }> {
  await assertParticipant(db, conversationId, viewerId);
  const row = await db.one<DmMessageRow>('SELECT * FROM dm_messages WHERE id = ? AND conversation_id = ?', [
    messageId,
    conversationId,
  ]);
  if (!row) throw notFound('Không tìm thấy tin nhắn', 'MESSAGE_NOT_FOUND');
  const sender = await loadUserPublic(db, row.sender_id, viewerId);
  const dto = mapMessage(
    row,
    sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null,
  );
  await enrichMessages(db, [dto], viewerId);
  return { row, dto };
}

async function emitDmUpdate(db: Db, conversationId: string, message: DmMessageDto): Promise<void> {
  const participantIds = (await participantsOf(db, conversationId)).map((part) => part.user_id);
  for (const participantId of participantIds) {
    emitUser(participantId, 'dm:update', { conversationId, message });
  }
  // v3.5.0 alias: `message:reaction` carries the aggregated rows directly so a
  // client can patch chips without re-reading the whole message DTO.
  emitMessageReaction(participantIds, conversationId, message);
}

function isSuperAdminUser(user: UserRow): boolean {
  const role = String(user.role ?? '');
  return role === 'superadmin' || role === 'super_admin';
}

/** POST /conversations/:id/messages/:messageId/reactions */
export async function reactToMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string,
  emoji: string,
): Promise<{ message: DmMessageDto }> {
  if (!(ALLOWED_REACTIONS as readonly string[]).includes(emoji)) {
    throw badRequest('Cảm xúc không hợp lệ');
  }
  const { row } = await loadMessageForViewer(db, me.id, conversationId, messageId);
  if (Number(row.deleted_at ?? 0) > 0) throw notFound('Không tìm thấy tin nhắn', 'MESSAGE_NOT_FOUND');

  // One reaction per user per message: replace any existing reaction.
  await db.tx(async (tx) => {
    await tx.run('DELETE FROM dm_reactions WHERE message_id = ? AND user_id = ?', [messageId, me.id]);
    await tx.run('INSERT INTO dm_reactions (message_id, user_id, emoji, created_at) VALUES (?, ?, ?, ?)', [
      messageId,
      me.id,
      emoji,
      nowMs(),
    ]);
  });
  const fresh = await loadMessageForViewer(db, me.id, conversationId, messageId);
  await emitDmUpdate(db, conversationId, fresh.dto);
  return { message: fresh.dto };
}

/** DELETE /conversations/:id/messages/:messageId/reactions?emoji= */
export async function unreactToMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string,
  emoji: string | null,
): Promise<{ message: DmMessageDto }> {
  await loadMessageForViewer(db, me.id, conversationId, messageId);
  if (emoji) {
    await db.run('DELETE FROM dm_reactions WHERE message_id = ? AND user_id = ? AND emoji = ?', [
      messageId,
      me.id,
      emoji,
    ]);
  } else {
    await db.run('DELETE FROM dm_reactions WHERE message_id = ? AND user_id = ?', [messageId, me.id]);
  }
  const fresh = await loadMessageForViewer(db, me.id, conversationId, messageId);
  await emitDmUpdate(db, conversationId, fresh.dto);
  return { message: fresh.dto };
}

/** PATCH /conversations/:id/messages/:messageId — edit own text (or E2EE ciphertext) within 15 min. */
export async function editMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string,
  text: string,
  encrypted?: { isEncrypted?: boolean; ciphertext?: string | null; nonce?: string | null; senderPublicKey?: string | null; recipientPublicKey?: string | null; encryptionAlgo?: string | null },
): Promise<{ message: DmMessageDto }> {
  const { isGroup } = await assertParticipant(db, conversationId, me.id);
  const { row } = await loadMessageForViewer(db, me.id, conversationId, messageId);
  if (row.sender_id !== me.id && !isSuperAdminUser(me)) {
    throw forbidden('Bạn chỉ có thể sửa tin nhắn của mình', 'NOT_MESSAGE_OWNER');
  }
  if (Number(row.deleted_at ?? 0) > 0) throw notFound('Không tìm thấy tin nhắn', 'MESSAGE_NOT_FOUND');
  if (String(row.type) !== 'text') throw badRequest('Chỉ có thể sửa tin nhắn văn bản');
  if (nowMs() - Number(row.created_at) > EDIT_WINDOW_MS) {
    throw badRequestCode('Đã quá 15 phút, không thể sửa tin nhắn', 'EDIT_WINDOW_EXPIRED');
  }

  if (encrypted?.isEncrypted) {
    if (isGroup) {
      throw badRequest('Mã hóa đầu cuối 1:1 chỉ áp dụng cho hội thoại riêng tư');
    }
    const cipher = String(encrypted.ciphertext ?? '').trim();
    const nonceVal = String(encrypted.nonce ?? '').trim();
    const pubVal = String(encrypted.senderPublicKey ?? '').trim();
    const recValRaw = String(encrypted.recipientPublicKey ?? '').trim();
    if (cipher.length < 24 || cipher.length > 16_000) throw badRequest('Bản mã E2EE không hợp lệ');
    validateBase64ByteLength(nonceVal, 12, 'nonce');
    validateBase64ByteLength(pubVal, 32, 'senderPublicKey');
    let recVal: string | null = null;
    if (recValRaw.length > 0) {
      validateBase64ByteLength(recValRaw, 32, 'recipientPublicKey');
      recVal = recValRaw;
    }
    await db.run(
      `UPDATE dm_messages
          SET text = '', is_encrypted = 1, encryption_algo = ?, ciphertext = ?, nonce = ?, sender_public_key = ?, recipient_public_key = COALESCE(?, recipient_public_key), edited_at = ?
        WHERE id = ?`,
      [encrypted.encryptionAlgo || row.encryption_algo || 'x25519-chacha20poly1305-v1', cipher, nonceVal, pubVal, recVal, nowMs(), messageId],
    );
  } else {
    if (Number(row.is_encrypted ?? 0) === 1) {
      throw badRequest('Tin nhắn đã mã hóa đầu cuối chỉ có thể chỉnh sửa bằng bản mã E2EE');
    }
    const trimmed = String(text ?? '').trim();
    if (trimmed.length === 0) throw badRequest('Nội dung tin nhắn không được rỗng');
    if (trimmed.length > 4000) throw badRequest('Tin nhắn tối đa 4000 ký tự');
    await db.run('UPDATE dm_messages SET text = ?, edited_at = ? WHERE id = ?', [trimmed, nowMs(), messageId]);
  }
  const fresh = await loadMessageForViewer(db, me.id, conversationId, messageId);
  await emitDmUpdate(db, conversationId, fresh.dto);
  return { message: fresh.dto };
}

/** DELETE /conversations/:id/messages/:messageId — recall within 24 h. */
export async function unsendMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string,
): Promise<{ ok: true; message: DmMessageDto }> {
  const { row } = await loadMessageForViewer(db, me.id, conversationId, messageId);
  if (row.sender_id !== me.id && !isSuperAdminUser(me)) {
    throw forbidden('Bạn chỉ có thể thu hồi tin nhắn của mình', 'NOT_MESSAGE_OWNER');
  }
  if (Number(row.deleted_at ?? 0) > 0) {
    const already = await loadMessageForViewer(db, me.id, conversationId, messageId);
    return { ok: true, message: already.dto };
  }
  if (nowMs() - Number(row.created_at) > UNSEND_WINDOW_MS) {
    throw badRequestCode('Đã quá 24 giờ, không thể thu hồi tin nhắn', 'UNSEND_WINDOW_EXPIRED');
  }
  await db.tx(async (tx) => {
    await tx.run(
      'UPDATE dm_messages SET deleted_at = ?, text = ?, ciphertext = NULL, nonce = NULL, sender_public_key = NULL, recipient_public_key = NULL WHERE id = ?',
      [nowMs(), '', messageId],
    );
    await tx.run('DELETE FROM dm_reactions WHERE message_id = ?', [messageId]);
    await tx.run('DELETE FROM conversation_pins WHERE message_id = ?', [messageId]);
    const conversation = await tx.one<ConversationRow>('SELECT * FROM conversations WHERE id = ?', [conversationId]);
    if (conversation?.last_message_id === messageId) {
      const previous = await tx.one<DmMessageRow>(
        'SELECT * FROM dm_messages WHERE conversation_id = ? AND deleted_at IS NULL ORDER BY created_at DESC, id DESC LIMIT 1',
        [conversationId],
      );
      await tx.run('UPDATE conversations SET last_message_id = ?, last_message_at = ? WHERE id = ?', [
        previous?.id ?? null,
        previous?.created_at ?? null,
        conversationId,
      ]);
    }
  });
  const fresh = await loadMessageForViewer(db, me.id, conversationId, messageId);
  await emitDmUpdate(db, conversationId, fresh.dto);
  return { ok: true, message: fresh.dto };
}

/** POST /conversations/:id/messages/:messageId/pin */
export async function pinMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string,
): Promise<{ ok: true; pinned: true; message: DmMessageDto }> {
  const { row } = await loadMessageForViewer(db, me.id, conversationId, messageId);
  if (Number(row.deleted_at ?? 0) > 0) throw notFound('Không tìm thấy tin nhắn', 'MESSAGE_NOT_FOUND');
  const already = await db.one('SELECT 1 AS x FROM conversation_pins WHERE conversation_id = ? AND message_id = ?', [
    conversationId,
    messageId,
  ]);
  if (!already) {
    const existing = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM conversation_pins WHERE conversation_id = ?', [
      conversationId,
    ]);
    if (Number(existing?.c ?? 0) >= MAX_PINS_PER_CONVERSATION) {
      throw badRequest(`Chỉ có thể ghim tối đa ${MAX_PINS_PER_CONVERSATION} tin nhắn`);
    }
  }
  await db.run(
    `INSERT INTO conversation_pins (conversation_id, message_id, pinned_by, pinned_at)
     VALUES (?, ?, ?, ?)
     ON CONFLICT (conversation_id, message_id) DO UPDATE SET pinned_by = excluded.pinned_by, pinned_at = excluded.pinned_at`,
    [conversationId, messageId, me.id, nowMs()],
  );
  const fresh = await loadMessageForViewer(db, me.id, conversationId, messageId);
  await emitDmUpdate(db, conversationId, fresh.dto);
  return { ok: true, pinned: true, message: fresh.dto };
}

/** DELETE /conversations/:id/messages/:messageId/pin */
export async function unpinMessage(
  db: Db,
  me: UserRow,
  conversationId: string,
  messageId: string,
): Promise<{ ok: true; pinned: false; message: DmMessageDto }> {
  await loadMessageForViewer(db, me.id, conversationId, messageId);
  await db.run('DELETE FROM conversation_pins WHERE conversation_id = ? AND message_id = ?', [
    conversationId,
    messageId,
  ]);
  const fresh = await loadMessageForViewer(db, me.id, conversationId, messageId);
  await emitDmUpdate(db, conversationId, fresh.dto);
  return { ok: true, pinned: false, message: fresh.dto };
}

/** GET /conversations/:id/pins — newest-pinned first, max 20. */
export async function listPinnedMessages(
  db: Db,
  viewerId: string,
  conversationId: string,
): Promise<{ items: DmMessageDto[] }> {
  await assertParticipant(db, conversationId, viewerId);
  const rows = await db.all<DmMessageRow>(
    `SELECT m.* FROM dm_messages m
     JOIN conversation_pins p ON p.message_id = m.id AND p.conversation_id = m.conversation_id
     WHERE m.conversation_id = ? AND m.deleted_at IS NULL
     ORDER BY p.pinned_at DESC LIMIT ?`,
    [conversationId, MAX_PINS_PER_CONVERSATION],
  );
  const senders = await loadUserPublics(db, [...new Set(rows.map((row) => row.sender_id))]);
  const items = rows.map((row) => {
    const sender = senders.get(row.sender_id);
    return mapMessage(row, sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null);
  });
  await enrichMessages(db, items, viewerId);
  return { items };
}

/** GET /conversations/search?q= — search the viewer's conversations. */
export async function searchMessages(
  db: Db,
  viewerId: string,
  rawQuery: string,
): Promise<{ items: Array<{ conversation: ConversationDto; messages: DmMessageDto[] }> }> {
  const q = String(rawQuery ?? '').trim();
  if (q.length < 2) throw badRequest('Từ khoá tìm kiếm phải có ít nhất 2 ký tự');
  if (q.length > 100) throw badRequest('Từ khoá tìm kiếm quá dài');

  const conversations = await db.all<ConversationRow>(
    `SELECT c.* FROM conversations c
     JOIN conversation_participants p ON p.conversation_id = c.id AND p.user_id = ?
     ORDER BY COALESCE(c.last_message_at, c.updated_at) DESC LIMIT 200`,
    [viewerId],
  );
  const like = likePattern(q);
  const items: Array<{ conversation: ConversationDto; messages: DmMessageDto[] }> = [];
  for (const conversation of conversations) {
    const rows = await db.all<DmMessageRow>(
      `SELECT * FROM dm_messages
       WHERE conversation_id = ? AND deleted_at IS NULL AND COALESCE(is_encrypted, 0) = 0 AND type = 'text' AND text LIKE ? ESCAPE '!'
       ORDER BY created_at DESC, id DESC LIMIT 5`,
      [conversation.id, like],
    );
    if (rows.length === 0) continue;
    const senders = await loadUserPublics(db, [...new Set(rows.map((row) => row.sender_id))]);
    const messages = rows.map((row) => {
      const sender = senders.get(row.sender_id);
      return mapMessage(row, sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null);
    });
    await enrichMessages(db, messages, viewerId);
    items.push({ conversation: await conversationDto(db, conversation, viewerId), messages });
    if (items.length >= 20) break;
  }
  return { items };
}

// ===========================================================================
// v3.5.0 — Telegram-grade additions
//   · scoped search (one conversation / every conversation)
//   · batch multi-conversation forward
//   · generic `/messages/:id/reaction` alias
//   · `message:typing` / `message:read` realtime aliases
// ===========================================================================

/** Hard caps so a hostile client cannot ask the server to fan out forever. */
export const MAX_FORWARD_MESSAGES = 20;
export const MAX_FORWARD_TARGETS = 10;
export const SEARCH_PAGE_DEFAULT = 20;
export const SEARCH_PAGE_MAX = 50;

/** Clamp + validate a search term exactly like the global search does. */
function normaliseSearchTerm(rawQuery: unknown): string {
  const q = String(rawQuery ?? '').trim();
  if (q.length < 2) throw badRequest('Từ khoá tìm kiếm phải có ít nhất 2 ký tự');
  if (q.length > 100) throw badRequest('Từ khoá tìm kiếm quá dài');
  return q;
}

/**
 * Escape the LIKE wildcards so a user searching for a literal `%` or `_` does not
 * turn the query into a wildcard. `!` is the escape character (declared with
 * `ESCAPE '!'` at every call site — SQLite and PostgreSQL both accept it).
 */
function likePattern(q: string): string {
  return `%${q.replace(/!/g, '!!').replace(/%/g, '!%').replace(/_/g, '!_')}%`;
}

function mapRowsWithSenders(rows: DmMessageRow[], senders: Map<string, UserPublicDto>): DmMessageDto[] {
  return rows.map((row) => {
    const sender = senders.get(row.sender_id);
    return mapMessage(row, sender ? { id: sender.id, displayName: sender.displayName, avatarUrl: sender.avatarUrl } : null);
  });
}

/**
 * GET /conversations/:id/search?q=&limit=&cursor=
 *
 * Newest-first, cursor paginated search **inside one conversation**. Search
 * covers text bodies only: a sticker has no searchable body, and media captions
 * are already stored in `text`.
 */
export async function searchConversationMessages(
  db: Db,
  viewerId: string,
  conversationId: string,
  query: Record<string, unknown>,
): Promise<{ items: DmMessageDto[]; nextCursor: string | null; total: number }> {
  await assertParticipant(db, conversationId, viewerId);
  const q = normaliseSearchTerm(query.q);
  const { limit: rawLimit, cursor: rawCursor } = parsePageQuery(query, SEARCH_PAGE_DEFAULT, SEARCH_PAGE_MAX);
  const limit = Math.max(1, Math.min(SEARCH_PAGE_MAX, rawLimit));
  const cursor = decodeCursor(rawCursor);
  const conditions = [
    'conversation_id = ?',
    'deleted_at IS NULL',
    'COALESCE(is_encrypted, 0) = 0',
    'type = ?',
    "text LIKE ? ESCAPE '!'",
  ];
  const params: Array<string | number> = [conversationId, 'text', likePattern(q)];
  if (cursor) {
    conditions.push('(created_at < ? OR (created_at = ? AND id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<DmMessageRow>(
    `SELECT * FROM dm_messages WHERE ${conditions.join(' AND ')}
     ORDER BY created_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  const senders = await loadUserPublics(db, [...new Set(page.map((row) => row.sender_id))]);
  const items = mapRowsWithSenders(page, senders);
  await enrichMessages(db, items, viewerId);
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: last.created_at, id: last.id });
  }
  const countRow = await db.one<{ c: number }>(
    `SELECT COUNT(*) AS c FROM dm_messages
     WHERE conversation_id = ? AND deleted_at IS NULL AND COALESCE(is_encrypted, 0) = 0 AND type = 'text' AND text LIKE ? ESCAPE '!'`,
    [conversationId, likePattern(q)],
  );
  return { items, nextCursor, total: Number(countRow?.c ?? 0) };
}

/**
 * GET /messages/search?q= — search across **every** conversation the viewer
 * belongs to, newest first, flat (no per-conversation grouping).
 *
 * This is what the in-chat search bar escalates to when the user taps "tìm
 * trong tất cả hội thoại", and what the global search page can consume.
 */
export async function searchAllMessages(
  db: Db,
  viewerId: string,
  query: Record<string, unknown>,
): Promise<{
  items: Array<{ message: DmMessageDto; conversation: ConversationDto }>;
  nextCursor: string | null;
}> {
  const q = normaliseSearchTerm(query.q);
  const { limit: rawLimit, cursor: rawCursor } = parsePageQuery(query, SEARCH_PAGE_DEFAULT, SEARCH_PAGE_MAX);
  const limit = Math.max(1, Math.min(SEARCH_PAGE_MAX, rawLimit));
  const cursor = decodeCursor(rawCursor);
  const conditions = [
    'm.deleted_at IS NULL',
    'COALESCE(m.is_encrypted, 0) = 0',
    "m.type = 'text'",
    "m.text LIKE ? ESCAPE '!'",
    // Membership is resolved in SQL so a user can never probe another thread.
    'm.conversation_id IN (SELECT conversation_id FROM conversation_participants WHERE user_id = ?)',
  ];
  const params: Array<string | number> = [likePattern(q), viewerId];
  if (cursor) {
    conditions.push('(m.created_at < ? OR (m.created_at = ? AND m.id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<DmMessageRow>(
    `SELECT m.* FROM dm_messages m WHERE ${conditions.join(' AND ')}
     ORDER BY m.created_at DESC, m.id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  const senders = await loadUserPublics(db, [...new Set(page.map((row) => row.sender_id))]);
  const messages = mapRowsWithSenders(page, senders);
  await enrichMessages(db, messages, viewerId);

  // One conversation lookup per distinct thread, reused across hits.
  const conversationIds = [...new Set(page.map((row) => row.conversation_id))];
  const conversationCache = new Map<string, ConversationDto>();
  for (const id of conversationIds) {
    const row = await db.one<ConversationRow>('SELECT * FROM conversations WHERE id = ?', [id]);
    if (row) conversationCache.set(id, await conversationDto(db, row, viewerId));
  }
  const items = page
    .map((row, index) => {
      const conversation = conversationCache.get(row.conversation_id);
      const message = messages[index];
      if (!conversation || !message) return null;
      return { message, conversation };
    })
    .filter((entry): entry is { message: DmMessageDto; conversation: ConversationDto } => entry !== null);

  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: last.created_at, id: last.id });
  }
  return { items, nextCursor };
}

export interface BatchForwardResultItem {
  conversationId: string;
  ok: boolean;
  messages: DmMessageDto[];
  error: string | null;
}

/**
 * POST /conversations/:id/messages/forward
 * body `{ messageIds: string[], targetConversationIds: string[] }`
 *
 * Copies the selected messages into one or more target conversations. Sources
 * are read from `:id` (the thread the user is looking at), so the caller cannot
 * smuggle ids from a thread they cannot read. Every target is validated
 * independently: one bad target never rolls back the ones that succeeded, which
 * is what a multi-select forward sheet needs to report per-row results.
 */
export async function forwardMessages(
  db: Db,
  me: UserRow,
  sourceConversationId: string,
  input: { messageIds?: unknown; targetConversationIds?: unknown },
): Promise<{ ok: true; results: BatchForwardResultItem[]; totalCreated: number }> {
  await assertParticipant(db, sourceConversationId, me.id);

  const rawIds = Array.isArray(input.messageIds) ? input.messageIds : [];
  const messageIds = [...new Set(rawIds.filter((id): id is string => typeof id === 'string' && id.trim().length > 0).map((id) => id.trim()))];
  if (messageIds.length === 0) throw badRequest('Cần chọn ít nhất một tin nhắn để chuyển tiếp');
  if (messageIds.length > MAX_FORWARD_MESSAGES) {
    throw badRequest(`Chỉ có thể chuyển tiếp tối đa ${MAX_FORWARD_MESSAGES} tin nhắn mỗi lần`);
  }

  const rawTargets = Array.isArray(input.targetConversationIds) ? input.targetConversationIds : [];
  const targetIds = [
    ...new Set(rawTargets.filter((id): id is string => typeof id === 'string' && id.trim().length > 0).map((id) => id.trim())),
  ];
  if (targetIds.length === 0) throw badRequest('Cần chọn ít nhất một hội thoại đích');
  if (targetIds.length > MAX_FORWARD_TARGETS) {
    throw badRequest(`Chỉ có thể chuyển tiếp tới tối đa ${MAX_FORWARD_TARGETS} hội thoại mỗi lần`);
  }

  // Load + order the sources (oldest first so the copy keeps the original order).
  const placeholders = messageIds.map(() => '?').join(', ');
  const sourceRows = await db.all<DmMessageRow>(
    `SELECT * FROM dm_messages WHERE id IN (${placeholders}) AND conversation_id = ? ORDER BY created_at ASC, id ASC`,
    [...messageIds, sourceConversationId],
  );
  if (sourceRows.length === 0) throw notFound('Không tìm thấy tin nhắn để chuyển tiếp', 'MESSAGE_NOT_FOUND');
  const readable = sourceRows.filter((row) => Number(row.deleted_at ?? 0) === 0);
  if (readable.length === 0) throw notFound('Không tìm thấy tin nhắn để chuyển tiếp', 'MESSAGE_NOT_FOUND');

  const results: BatchForwardResultItem[] = [];
  let totalCreated = 0;
  for (const targetId of targetIds) {
    try {
      // The target must be a conversation the sender belongs to.
      await assertParticipant(db, targetId, me.id);
      const created: DmMessageDto[] = [];
      for (const source of readable) {
        // Reuse the single-message forward path so validation, notification
        // dedupe and `dm:new` fan-out stay in exactly one place.
        const { message } = await sendMessage(db, me, targetId, { forwardFromId: source.id });
        created.push(message);
      }
      totalCreated += created.length;
      results.push({ conversationId: targetId, ok: true, messages: created, error: null });
    } catch (error) {
      const apiError = error as { code?: string; message?: string };
      results.push({
        conversationId: targetId,
        ok: false,
        messages: [],
        error: apiError?.code ?? 'INTERNAL',
      });
    }
  }
  if (totalCreated === 0) {
    // Nothing was forwarded: surface the first failure instead of a silent 200.
    const firstError = results.find((item) => !item.ok);
    throw forbidden('Không thể chuyển tiếp tới hội thoại đã chọn', firstError?.error ?? 'FORBIDDEN');
  }
  return { ok: true, results, totalCreated };
}

/**
 * POST /messages/:id/reaction — conversation-agnostic alias of the v2 route.
 *
 * Telegram-style clients know the message id but not always which thread it came
 * from (a pinned sheet, a search hit, a notification tap). The message row tells
 * us the conversation, so the caller only has to send the emoji.
 */
export async function reactToMessageById(
  db: Db,
  me: UserRow,
  messageId: string,
  emoji: string,
): Promise<{ message: DmMessageDto; conversationId: string }> {
  const row = await db.one<DmMessageRow>('SELECT * FROM dm_messages WHERE id = ?', [messageId]);
  if (!row) throw notFound('Không tìm thấy tin nhắn', 'MESSAGE_NOT_FOUND');
  const { message } = await reactToMessage(db, me, row.conversation_id, messageId, emoji);
  return { message, conversationId: row.conversation_id };
}

/** DELETE /messages/:id/reaction?emoji= — alias counterpart of the above. */
export async function unreactToMessageById(
  db: Db,
  me: UserRow,
  messageId: string,
  emoji: string | null,
): Promise<{ message: DmMessageDto; conversationId: string }> {
  const row = await db.one<DmMessageRow>('SELECT * FROM dm_messages WHERE id = ?', [messageId]);
  if (!row) throw notFound('Không tìm thấy tin nhắn', 'MESSAGE_NOT_FOUND');
  const { message } = await unreactToMessage(db, me, row.conversation_id, messageId, emoji);
  return { message, conversationId: row.conversation_id };
}

/**
 * Realtime aliases (v3.5.0).
 *
 * The v2 surface emits `dm:typing` / `dm:read` / `dm:update`. Modern chat UIs
 * listen on `message:*`. Rather than double-emitting from every call site (and
 * risking one path forgetting an alias), the two helpers below are the single
 * fan-out point for the aliases, and the v2 emitters call them.
 */
export function emitMessageTyping(
  participantIds: string[],
  senderId: string,
  payload: { conversationId: string; isTyping: boolean },
): void {
  const typingPayload = {
    conversationId: payload.conversationId,
    userId: senderId,
    typing: payload.isTyping,
    isTyping: payload.isTyping,
    serverTimeMs: nowMs(),
  };
  for (const participantId of participantIds) {
    if (participantId === senderId) continue;
    emitUser(participantId, 'message:typing', typingPayload);
  }
}

export function emitMessageRead(
  participantIds: string[],
  userId: string,
  payload: { conversationId: string; lastReadMessageId: string | null; readAt: string },
): void {
  const readPayload = {
    conversationId: payload.conversationId,
    userId,
    lastReadMessageId: payload.lastReadMessageId,
    readAt: payload.readAt,
    serverTimeMs: nowMs(),
  };
  for (const participantId of participantIds) {
    emitUser(participantId, 'message:read', readPayload);
  }
}

/** Alias fan-out for reaction changes: `message:reaction` alongside `dm:update`. */
export function emitMessageReaction(
  participantIds: string[],
  conversationId: string,
  message: DmMessageDto,
): void {
  const payload = {
    conversationId,
    messageId: message.id,
    reactions: message.reactions,
    message,
    serverTimeMs: nowMs(),
  };
  for (const participantId of participantIds) {
    emitUser(participantId, 'message:reaction', payload);
  }
}

// ===========================================================================
// v8.1: Client-side End-to-End Encryption (E2EE) Public Key Directory
// ===========================================================================

export interface UserE2eeKeyDto {
  userId: string;
  publicKey: string;
  keyFingerprint: string;
  algorithm: string;
  keyVersion: number;
  updatedAt: string;
}

export async function registerE2eePublicKey(
  db: Db,
  userId: string,
  input: { publicKey: string; algorithm?: string | null },
): Promise<{ key: UserE2eeKeyDto }> {
  const rawBytes = validateBase64ByteLength(input.publicKey, 32, 'publicKey');
  if (rawBytes.every((b) => b === 0)) {
    throw badRequest('Khoá công khai E2EE không hợp lệ');
  }
  const normalizedPub = rawBytes.toString('base64');
  const fingerprint = createHash('sha256').update(rawBytes).digest('hex').toUpperCase();
  const algorithm = (input.algorithm?.trim() || 'x25519-chacha20poly1305-v1').slice(0, 64);
  const now = nowMs();

  const existing = await db.one<{ identity_public_key: string; key_version: number }>(
    'SELECT identity_public_key, key_version FROM user_e2ee_keys WHERE user_id = ?',
    [userId],
  );
  const nextVersion = existing
    ? existing.identity_public_key === normalizedPub
      ? Number(existing.key_version ?? 1)
      : Number(existing.key_version ?? 1) + 1
    : 1;

  await db.run(
    `INSERT INTO user_e2ee_keys (user_id, identity_public_key, key_fingerprint, algorithm, key_version, updated_at)
     VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT (user_id) DO UPDATE SET
       identity_public_key = excluded.identity_public_key,
       key_fingerprint = excluded.key_fingerprint,
       algorithm = excluded.algorithm,
       key_version = excluded.key_version,
       updated_at = excluded.updated_at`,
    [userId, normalizedPub, fingerprint, algorithm, nextVersion, now],
  );

  return {
    key: {
      userId,
      publicKey: normalizedPub,
      keyFingerprint: fingerprint,
      algorithm,
      keyVersion: nextVersion,
      updatedAt: iso(now) as string,
    },
  };
}

export async function getE2eePublicKey(db: Db, targetUserId: string): Promise<{ key: UserE2eeKeyDto | null }> {
  const row = await db.one<{
    user_id: string;
    identity_public_key: string;
    key_fingerprint: string;
    algorithm: string;
    key_version: number;
    updated_at: number;
  }>('SELECT * FROM user_e2ee_keys WHERE user_id = ?', [targetUserId]);
  if (!row) return { key: null };
  return {
    key: {
      userId: row.user_id,
      publicKey: row.identity_public_key,
      keyFingerprint: row.key_fingerprint,
      algorithm: row.algorithm,
      keyVersion: Number(row.key_version ?? 1),
      updatedAt: iso(Number(row.updated_at)) as string,
    },
  };
}

export async function getE2eePublicKeysBatch(
  db: Db,
  userIds: string[],
): Promise<{ keys: Record<string, UserE2eeKeyDto> }> {
  const unique = [...new Set(userIds.filter((id) => typeof id === 'string' && id.trim().length > 0))].slice(0, 100);
  if (unique.length === 0) return { keys: {} };
  const ph = unique.map(() => '?').join(', ');
  const rows = await db.all<{
    user_id: string;
    identity_public_key: string;
    key_fingerprint: string;
    algorithm: string;
    key_version: number;
    updated_at: number;
  }>(`SELECT * FROM user_e2ee_keys WHERE user_id IN (${ph})`, unique);
  const keys: Record<string, UserE2eeKeyDto> = {};
  for (const row of rows) {
    keys[row.user_id] = {
      userId: row.user_id,
      publicKey: row.identity_public_key,
      keyFingerprint: row.key_fingerprint,
      algorithm: row.algorithm,
      keyVersion: Number(row.key_version ?? 1),
      updatedAt: iso(Number(row.updated_at)) as string,
    };
  }
  return { keys };
}

export async function getE2eeBackup(db: Db, userId: string): Promise<{ backup: string | null }> {
  const row = await db.one<{ backup: string }>('SELECT backup FROM user_e2ee_backups WHERE user_id = ?', [userId]);
  return { backup: row?.backup ?? null };
}

export async function putE2eeBackup(
  db: Db,
  userId: string,
  rawBackup: string,
): Promise<{ ok: true; updatedAt: string }> {
  const backup = String(rawBackup ?? '').trim();
  if (backup.length === 0 || backup.length > 16_384) {
    throw badRequest('Gói sao lưu khoá E2EE không hợp lệ');
  }
  const now = nowMs();
  await db.run(
    `INSERT INTO user_e2ee_backups (user_id, backup, updated_at)
     VALUES (?, ?, ?)
     ON CONFLICT (user_id) DO UPDATE SET
       backup = excluded.backup,
       updated_at = excluded.updated_at`,
    [userId, backup, now],
  );
  return { ok: true, updatedAt: iso(now) as string };
}
