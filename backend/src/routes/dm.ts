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
  getOrCreateConversation,
  listConversations,
  listMessages,
  listPinnedMessages,
  markRead,
  pinMessage,
  reactToMessage,
  reactToMessageById,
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
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const createSchema = z.object({ userId: zUuid });

const sendSchema = z.object({
  type: z.enum(['text', 'image', 'voice', 'sticker']).optional(),
  text: z.string().max(4000).optional(),
  mediaUrl: z.string().max(2048).optional(),
  durationMs: z.number().int().min(0).max(600_000).optional(),
  replyToId: zUuid.optional(),
  forwardFromId: zUuid.optional(),
  /** Built-in sticker id (v3.5.0); required when `type: 'sticker'`. */
  stickerId: z.string().min(1).max(64).optional(),
});

const forwardSchema = z.object({
  messageIds: z.array(zUuid).min(1).max(20),
  targetConversationIds: z.array(zUuid).min(1).max(10),
});

const readSchema = z.object({
  messageId: zUuid.optional(),
  lastReadMessageId: zUuid.optional(),
});

const reactSchema = z.object({ emoji: z.string().min(1).max(16) });
const editSchema = z.object({ text: z.string().max(4000) });
const reactionBodySchema = z.object({ emoji: z.string().min(1).max(16) });

export function createDmRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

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
      res.json(await editMessage(deps.db, currentUser(req), param(req, 'id'), param(req, 'messageId'), body.text));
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

  return router;
}
