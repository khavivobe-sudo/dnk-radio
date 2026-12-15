/**
 * Direct messages: 1:1 + group conversations, media messages, receipts, typing,
 * and the v2 message operations (reactions / edit / unsend / pins / search).
 *
 * Contract: 03-docs/API_DM_V2.md §2.
 * Ordering note (§6.1): `/conversations/search` MUST be registered before
 * `/conversations/:id`, otherwise Express matches "search" as an id.
 */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import {
  editMessage,
  forwardMessages,
  getConversationDetail,
  getE2eeBackup,
  getE2eePublicKey,
  getE2eePublicKeysBatch,
  getOrCreateConversation,
  listConversations,
  listMessages,
  listPinnedMessages,
  markRead,
  pinMessage,
  putE2eeBackup,
  reactToMessage,
  reactToMessageById,
  registerE2eePublicKey,
  searchAllMessages,
  searchConversationMessages,
  searchMessages,
  sendMessage,
  unpinMessage,
  unreactToMessage,
  unreactToMessageById,
  unsendMessage,
} from '../services/dm.ts';
import { requireAuth } from '../middleware/auth.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const createSchema = z.object({ userId: zUuid });

const sendSchema = z.object({
  type: z.enum(['text', 'image', 'voice', 'sticker']).nullish(),
  text: z.string().max(4000).nullish(),
  mediaUrl: z.string().max(2048).nullish(),
  durationMs: z.number().int().min(0).max(600_000).nullish(),
  replyToId: zUuid.nullish(),
  forwardFromId: zUuid.nullish(),
  /** Built-in sticker id (v3.5.0); required when `type: 'sticker'`. */
  stickerId: z.string().min(1).max(64).nullish(),
  /** v8.1 client-side E2EE zero-knowledge ciphertext fields. */
  isEncrypted: z.boolean().optional(),
  encryptionAlgo: z.string().max(64).nullish(),
  ciphertext: z.string().max(16_000).nullish(),
  nonce: z.string().max(64).nullish(),
  senderPublicKey: z.string().max(128).nullish(),
  recipientPublicKey: z.string().max(128).nullish(),
  keyVersion: z.number().int().min(1).max(10_000).optional(),
});

const e2eeBackupSchema = z.object({
  backup: z.string().min(1).max(16_384),
});

const e2eeKeySchema = z.object({
  publicKey: z.string().min(32).max(128),
  algorithm: z.string().max(64).optional(),
});

const e2eeBatchSchema = z.object({
  userIds: z.array(zUuid).min(1).max(100),
});

const forwardSchema = z.object({
  messageIds: z.array(zUuid).min(1).max(20),
  targetConversationIds: z.array(zUuid).min(1).max(10),
});

const readSchema = z.object({
  messageId: zUuid.nullish(),
  lastReadMessageId: zUuid.nullish(),
});

const reactSchema = z.object({ emoji: z.string().min(1).max(16) });
const editSchema = z.object({
  text: z.string().max(4000).optional().default(''),
  isEncrypted: z.boolean().optional(),
  encryptionAlgo: z.string().max(64).nullish(),
  ciphertext: z.string().max(16_000).nullish(),
  nonce: z.string().max(64).nullish(),
  senderPublicKey: z.string().max(128).nullish(),
  recipientPublicKey: z.string().max(128).nullish(),
});
const reactionBodySchema = z.object({ emoji: z.string().min(1).max(16) });

export function createDmRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const searchLimit = createScopedRateLimit(deps.config, { rpm: 40, scope: 'dm_search' });
  const e2eeLimit = createScopedRateLimit(deps.config, { rpm: 30, scope: 'e2ee_keys' });

  // ---- conversations ----

  router.get(
    '/conversations',
    auth,
    h(async (req, res) => {
      res.json(await listConversations(deps.db, currentUser(req).id));
    }),
  );

  // Search MUST stay above `/conversations/:id` (contract §6.1).
  router.get(
    '/conversations/search',
    auth,
    searchLimit,
    h(async (req, res) => {
      const q = String((queryOf(req) as Record<string, unknown>).q ?? '');
      res.json(await searchMessages(deps.db, currentUser(req).id, q));
    }),
  );

  router.post(
    '/conversations',
    auth,
    h(async (req, res) => {
      const body = parse(createSchema, bodyOf(req));
      res.json(await getOrCreateConversation(deps.db, currentUser(req), body.userId));
    }),
  );

  router.get(
    '/conversations/:id',
    auth,
    h(async (req, res) => {
      res.json(await getConversationDetail(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.get(
    '/conversations/:id/messages',
    auth,
    h(async (req, res) => {
      res.json(await listMessages(deps.db, currentUser(req).id, param(req, 'id'), queryOf(req)));
    }),
  );

  // Per-conversation search. Registered BEFORE `/conversations/:id/messages`
  // would matter only if the paths collided; they do not, but keeping search
  // above the message-mutation block documents the intent (contract §6.1).
  router.get(
    '/conversations/:id/search',
    auth,
    searchLimit,
    h(async (req, res) => {
      res.json(await searchConversationMessages(deps.db, currentUser(req).id, param(req, 'id'), queryOf(req)));
    }),
  );

  router.post(
    '/conversations/:id/messages',
    auth,
    h(async (req, res) => {
      const body = parse(sendSchema, bodyOf(req));
      res.json(await sendMessage(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  // Batch forward. Registered BEFORE `/conversations/:id/messages/:messageId/*`
  // so the literal `forward` segment is never parsed as a message id.
  router.post(
    '/conversations/:id/messages/forward',
    auth,
    h(async (req, res) => {
      const body = parse(forwardSchema, bodyOf(req));
      res.json(await forwardMessages(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.patch(
    '/conversations/:id/read',
    auth,
    h(async (req, res) => {
      const body = parse(readSchema, bodyOf(req));
      const messageId = body.messageId ?? body.lastReadMessageId ?? null;
      res.json(await markRead(deps.db, currentUser(req), param(req, 'id'), messageId));
    }),
  );

  // ---- v2: per-message operations ----

  router.post(
    '/conversations/:id/messages/:messageId/reactions',
    auth,
    h(async (req, res) => {
      const body = parse(reactSchema, bodyOf(req));
      res.json(await reactToMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId'), body.emoji));
    }),
  );

  router.delete(
    '/conversations/:id/messages/:messageId/reactions',
    auth,
    h(async (req, res) => {
      const raw = (queryOf(req) as Record<string, unknown>).emoji;
      const emoji = typeof raw === 'string' && raw.length > 0 ? raw : null;
      res.json(await unreactToMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId'), emoji));
    }),
  );

  router.patch(
    '/conversations/:id/messages/:messageId',
    auth,
    h(async (req, res) => {
      const body = parse(editSchema, bodyOf(req));
      res.json(
        await editMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId'), body.text, {
          isEncrypted: body.isEncrypted,
          encryptionAlgo: body.encryptionAlgo,
          ciphertext: body.ciphertext,
          nonce: body.nonce,
          senderPublicKey: body.senderPublicKey,
          recipientPublicKey: body.recipientPublicKey,
        }),
      );
    }),
  );

  router.delete(
    '/conversations/:id/messages/:messageId',
    auth,
    h(async (req, res) => {
      res.json(await unsendMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId')));
    }),
  );

  router.post(
    '/conversations/:id/messages/:messageId/pin',
    auth,
    h(async (req, res) => {
      res.json(await pinMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId')));
    }),
  );

  router.delete(
    '/conversations/:id/messages/:messageId/pin',
    auth,
    h(async (req, res) => {
      res.json(await unpinMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId')));
    }),
  );

  router.get(
    '/conversations/:id/pins',
    auth,
    h(async (req, res) => {
      res.json(await listPinnedMessages(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  // ---------------------------------------------------------------------------
  // v3.5.0 — conversation-agnostic message routes.
  //
  // A Telegram-style UI knows a message id from a search hit / pinned sheet /
  // notification without remembering which thread it came from. These paths are
  // mounted on the DM router (not a new router) so the auth middleware and the
  // error envelope stay identical to every other DM call.
  // ---------------------------------------------------------------------------

  // Global message search: every conversation the viewer belongs to.
  router.get(
    '/messages/search',
    auth,
    searchLimit,
    h(async (req, res) => {
      res.json(await searchAllMessages(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.post(
    '/messages/:messageId/reaction',
    auth,
    h(async (req, res) => {
      const body = parse(reactionBodySchema, bodyOf(req));
      res.json(await reactToMessageById(deps.db, currentUser(req), param(req, 'messageId'), body.emoji));
    }),
  );

  router.delete(
    '/messages/:messageId/reaction',
    auth,
    h(async (req, res) => {
      const raw = (queryOf(req) as Record<string, unknown>).emoji;
      const emoji = typeof raw === 'string' && raw.length > 0 ? raw : null;
      res.json(await unreactToMessageById(deps.db, currentUser(req), param(req, 'messageId'), emoji));
    }),
  );

  // ---- v8.1: Client-side E2EE Public Key Directory ----
  router.put(
    '/e2ee/keys',
    auth,
    e2eeLimit,
    h(async (req, res) => {
      const body = parse(e2eeKeySchema, bodyOf(req));
      res.json(await registerE2eePublicKey(deps.db, currentUser(req).id, body));
    }),
  );

  router.post(
    '/e2ee/keys/batch',
    auth,
    e2eeLimit,
    h(async (req, res) => {
      const body = parse(e2eeBatchSchema, bodyOf(req));
      res.json(await getE2eePublicKeysBatch(deps.db, body.userIds));
    }),
  );

  router.get(
    '/e2ee/backup',
    auth,
    e2eeLimit,
    h(async (req, res) => {
      res.json(await getE2eeBackup(deps.db, currentUser(req).id));
    }),
  );

  router.put(
    '/e2ee/backup',
    auth,
    e2eeLimit,
    h(async (req, res) => {
      const body = parse(e2eeBackupSchema, bodyOf(req));
      res.json(await putE2eeBackup(deps.db, currentUser(req).id, body.backup));
    }),
  );

  router.get(
    '/e2ee/keys/:userId',
    auth,
    h(async (req, res) => {
      res.json(await getE2eePublicKey(deps.db, param(req, 'userId')));
    }),
  );

  return router;
}
