/** Gift catalog + gift sending routes (contract §2.6 / #70, #71). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { giftCatalog, giftSendResponse, sendGift } from '../services/gifts.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const sendGiftSchema = z.object({
  giftCode: z.string().min(1).max(50),
  receiverId: zUuid.optional().nullable(),
  count: z.number().int().min(1).max(99).optional(),
  comboId: z.string().min(1).max(64).optional().nullable(),
  comboSeq: z.number().int().min(1).max(9_999).optional().nullable(),
});

const sendGiftV73Schema = z.object({
  roomId: z.string().min(1).max(64),
  receiverId: zUuid.optional().nullable(),
  giftId: z.string().min(1).max(64),
  quantity: z.number().int().min(1).max(99).optional(),
  clientRequestId: z.string().min(1).max(120).optional().nullable(),
});

export function createGiftsRouter(deps: RouteDeps): Router {
  const router = Router();

  router.get(
    '/gifts/catalog',
    h(async (_req, res) => {
      res.json(await giftCatalog(deps.db));
    }),
  );

  router.get(
    '/gifts',
    h(async (_req, res) => {
      res.json(await giftCatalog(deps.db));
    }),
  );

  // v7.3: the canonical send endpoint (senderId = token user).
  router.post(
    '/gifts/send',
    requireAuth(deps.db),
    h(async (req, res) => {
      const body = parse(sendGiftV73Schema, bodyOf(req));
      const headerKey = req.headers['idempotency-key'];
      const key = body.clientRequestId ?? (Array.isArray(headerKey) ? headerKey[0] : headerKey ?? null);
      const result = await sendGift(
        deps.db,
        currentUser(req),
        body.roomId,
        { giftCode: body.giftId, receiverId: body.receiverId ?? null, count: body.quantity ?? 1 },
        key,
      );
      res.json(giftSendResponse(result));
    }),
  );

  router.post(
    '/rooms/:id/gifts',
    requireAuth(deps.db),
    h(async (req, res) => {
      const body = parse(sendGiftSchema, bodyOf(req));
      const headerKey = req.headers['idempotency-key'];
      const idempotencyKey = Array.isArray(headerKey) ? headerKey[0] : headerKey ?? null;
      res.json(giftSendResponse(await sendGift(deps.db, currentUser(req), param(req, 'id'), body, idempotencyKey)));
    }),
  );

  return router;
}
