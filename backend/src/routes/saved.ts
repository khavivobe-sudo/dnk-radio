/**
 * Saved-post collections (v3.6.0): named shelves over the existing bookmark
 * table. Mounted at `/api/v1/saved` by `app.ts`.
 *
 * Every route requires auth — a collection is always someone's private shelf,
 * and there is no public read shape. The mounted prefix plus the relative paths
 * here produce the documented contract:
 *
 *  * `GET    /api/v1/saved/collections`              → my shelves
 *  * `POST   /api/v1/saved/collections`              → create `{name}`
 *  * `PATCH  /api/v1/saved/collections/:id`          → rename `{name}`
 *  * `DELETE /api/v1/saved/collections/:id`          → delete shelf
 *  * `GET    /api/v1/saved/collections/:id/items`    → shelf posts (cursor paged)
 *  * `POST   /api/v1/saved/collections/:id/items`    → file `{postId}`
 *  * `DELETE /api/v1/saved/collections/:id/items/:postId` → unfile
 */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { requireAuth } from '../middleware/auth.ts';
import {
  addToCollection,
  collectionItems,
  createCollection,
  deleteCollection,
  listCollections,
  removeFromCollection,
  renameCollection,
} from '../services/savedCollections.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const nameSchema = z.object({
  name: z.string().min(1).max(60),
});

const fileSchema = z.object({
  postId: z.string().min(1).max(80),
});

export function createSavedRouter(deps: RouteDeps): Router {
  const router = Router();
  // The shelf routes live under their own `/saved` segment so the module can be
  // mounted directly (`api.use(createSavedRouter(deps))` in app.ts) without the
  // caller having to remember a prefix — the full contract is visible here.
  const auth = requireAuth(deps.db);

  router.get(
    '/saved/collections',
    auth,
    h(async (req, res) => {
      res.json(await listCollections(deps.db, currentUser(req).id));
    }),
  );

  router.post(
    '/saved/collections',
    auth,
    h(async (req, res) => {
      const body = parse(nameSchema, bodyOf(req));
      res.json(await createCollection(deps.db, currentUser(req).id, body));
    }),
  );

  router.patch(
    '/saved/collections/:id',
    auth,
    h(async (req, res) => {
      const body = parse(nameSchema, bodyOf(req));
      res.json(await renameCollection(deps.db, currentUser(req).id, param(req, 'id'), body));
    }),
  );

  router.delete(
    '/saved/collections/:id',
    auth,
    h(async (req, res) => {
      res.json(await deleteCollection(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.get(
    '/saved/collections/:id/items',
    auth,
    h(async (req, res) => {
      res.json(await collectionItems(deps.db, currentUser(req).id, param(req, 'id'), queryOf(req)));
    }),
  );

  router.post(
    '/saved/collections/:id/items',
    auth,
    h(async (req, res) => {
      const body = parse(fileSchema, bodyOf(req));
      res.json(await addToCollection(deps.db, currentUser(req).id, param(req, 'id'), body));
    }),
  );

  router.delete(
    '/saved/collections/:id/items/:postId',
    auth,
    h(async (req, res) => {
      res.json(
        await removeFromCollection(
          deps.db,
          currentUser(req).id,
          param(req, 'id'),
          param(req, 'postId'),
        ),
      );
    }),
  );

  return router;
}
