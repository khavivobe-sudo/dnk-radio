/**
 * Hidden-insight routes — super-admin ONLY (thuyduy / chubosua).
 *
 * Mounted after `requireAuth` + `requireSuperAdmin`: plain users AND ordinary
 * `admin` accounts get `403 FORBIDDEN`; a missing token stays `401`.
 * Nothing here is reachable from a public shape — these routes only read.
 */
import { Router, type Request } from 'express';
import { z } from 'zod';
import { parse, parsePageQuery, zUuid } from '../lib/validate.ts';
import { requireAuth } from '../middleware/auth.ts';
import { requireSuperAdmin } from '../middleware/admin.ts';
import {
  listHiddenNotifications,
  listPostViewers,
  listProfileVisitors,
  roomInsights,
} from '../services/insights.ts';
import { h, param, queryOf, type RouteDeps } from './helpers.ts';
import { storyViewers } from '../services/stories.ts';

const idSchema = z.object({ id: zUuid });

function idOf(req: Request, name: string): string {
  return parse(idSchema, { id: param(req, name) }).id;
}

export function createInsightsRouter(deps: RouteDeps): Router {
  const router = Router();
  router.use('/insights', requireAuth(deps.db), requireSuperAdmin);

  router.get(
    '/insights/profile-visitors/:userId',
    h(async (req, res) => {
      const userId = idOf(req, 'userId');
      const page = parsePageQuery(queryOf(req), 20, 100);
      res.json(await listProfileVisitors(deps.db, userId, page.limit));
    }),
  );

  router.get(
    '/insights/post-viewers/:postId',
    h(async (req, res) => {
      const postId = idOf(req, 'postId');
      const page = parsePageQuery(queryOf(req), 20, 100);
      res.json(await listPostViewers(deps.db, postId, page.limit));
    }),
  );

  router.get(
    '/insights/rooms/:roomId',
    h(async (req, res) => {
      const roomId = idOf(req, 'roomId');
      res.json(await roomInsights(deps.db, roomId));
    }),
  );

  router.get(
    '/insights/story-viewers/:storyId',
    h(async (req, res) => {
      const storyId = idOf(req, 'storyId');
      const page = parsePageQuery(queryOf(req), 20, 100);
      res.json(await storyViewers(deps.db, storyId, page.limit));
    }),
  );

  router.get(
    '/insights/hidden-notifications',
    h(async (req, res) => {
      const page = parsePageQuery(queryOf(req), 20, 100);
      res.json(await listHiddenNotifications(deps.db, page.limit));
    }),
  );

  return router;
}
