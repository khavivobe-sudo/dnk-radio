/** Instagram-layer routes: stories, explore/hashtags, saves, archive, comment likes. */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser, currentUserOrNull } from '../lib/http.ts';
import { parse, parsePageQuery } from '../lib/validate.ts';
import { requireAuth, optionalAuth } from '../middleware/auth.ts';
import {
  archivePost,
  explore,
  hashtagPosts,
  likeComment,
  listArchivedPosts,
  listSavedPosts,
  savePost,
  trendingHashtags,
  unlikeComment,
  unsavePost,
} from '../services/instagram.ts';
import {
  createStory,
  deleteStory,
  getStory,
  getStoryViewersForAuthor,
  storiesFeed,
  viewStory,
} from '../services/stories.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const storySchema = z.object({
  mediaUrl: z.string().min(1).max(2048),
  caption: z.string().max(300).nullish(),
  closeFriendsOnly: z.boolean().nullish(),
});

export function createInstagramRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const maybeAuth = optionalAuth(deps.db);

  // ---- stories (24h) ------------------------------------------------------
  router.post(
    '/stories',
    auth,
    h(async (req, res) => {
      const body = parse(storySchema, bodyOf(req));
      res.json(await createStory(deps.db, currentUser(req), body, deps.config));
    }),
  );

  router.get(
    '/stories/feed',
    auth,
    h(async (req, res) => {
      res.json(await storiesFeed(deps.db, currentUser(req)));
    }),
  );

  router.get(
    '/stories/:id/viewers',
    auth,
    h(async (req, res) => {
      const { limit } = parsePageQuery(queryOf(req), 100, 200);
      res.json(await getStoryViewersForAuthor(deps.db, currentUser(req), param(req, 'id'), limit));
    }),
  );

  router.get(
    '/stories/:id',
    auth,
    h(async (req, res) => {
      res.json(await getStory(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/stories/:id/view',
    auth,
    h(async (req, res) => {
      res.json(await viewStory(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.delete(
    '/stories/:id',
    auth,
    h(async (req, res) => {
      res.json(await deleteStory(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  // ---- explore + hashtags -------------------------------------------------
  router.get(
    '/explore',
    maybeAuth,
    h(async (req, res) => {
      res.json(await explore(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req), deps.config));
    }),
  );

  router.get(
    '/hashtags/trending',
    h(async (req, res) => {
      res.json(await trendingHashtags(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/hashtags/:tag/posts',
    maybeAuth,
    h(async (req, res) => {
      res.json(await hashtagPosts(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'tag'), queryOf(req)));
    }),
  );

  // ---- saved + archive ----------------------------------------------------
  router.post(
    '/posts/:id/save',
    auth,
    h(async (req, res) => {
      res.json(await savePost(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.delete(
    '/posts/:id/save',
    auth,
    h(async (req, res) => {
      res.json(await unsavePost(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.get(
    '/me/saved',
    auth,
    h(async (req, res) => {
      res.json(await listSavedPosts(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.post(
    '/posts/:id/archive',
    auth,
    h(async (req, res) => {
      res.json(await archivePost(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.get(
    '/me/archive',
    auth,
    h(async (req, res) => {
      res.json(await listArchivedPosts(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  // ---- comment likes ------------------------------------------------------
  router.post(
    '/comments/:id/like',
    auth,
    h(async (req, res) => {
      res.json(await likeComment(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.delete(
    '/comments/:id/like',
    auth,
    h(async (req, res) => {
      res.json(await unlikeComment(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  return router;
}
