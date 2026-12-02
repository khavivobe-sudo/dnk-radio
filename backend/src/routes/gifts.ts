/** Gift catalog + gift sending routes (contract §2.6 / #70, #71). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { giftCatalog, sendGift } from '../services/gifts.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const sendGiftSchema = z.object({
  giftCode: z.string().min(1).max(50),
  receiverId: zUuid.optional().nullable(),
  count: z.number().int().min(1).max(99).optional(),
  comboId: z.string().min(1).max(64).optional().nullable(),
  comboSeq: z.number().int().min(1).max(9_999).optional().nullable(),
});

export function createGiftsRouter(deps: RouteDeps): Router {
  const router = Router();

  router.get(
    '/gifts/catalog',
    h(async (_req, res) => {
      res.json(await giftCatalog(deps.db));
    }),
  );

  router.post(
    '/rooms/:id/gifts',
    requireAuth(deps.db),
    h(async (req, res) => {
      const body = parse(sendGiftSchema, bodyOf(req));
      const headerKey = req.headers['idempotency-key'];
      const idempotencyKey = Array.isArray(headerKey) ? headerKey[0] : headerKey ?? null;
      res.json(await sendGift(deps.db, currentUser(req), param(req, 'id'), body, idempotencyKey));
    }),
  );

  return router;
}
