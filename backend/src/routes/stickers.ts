/**
 * Sticker catalog routes (v3.5.0 R1).
 *
 * `GET /stickers` is public like `/gifts/catalog`: the picker needs the catalog
 * before a user has necessarily signed in (e.g. the onboarding preview), and the
 * list is static product config — there is nothing per-user to leak.
 */
import { Router } from 'express';
import { stickerCatalog } from '../services/stickers.ts';
import { h, type RouteDeps } from './helpers.ts';

export function createStickersRouter(_deps: RouteDeps): Router {
  const router = Router();

  router.get(
    '/stickers',
    h(async (_req, res) => {
      res.json(stickerCatalog());
    }),
  );

  return router;
}
