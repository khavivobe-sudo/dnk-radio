/** Users & social graph routes (contract §2.3). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import {
  blockUser,
  followUser,
  followingLive,
  getProfile,
  getMe,
  listBlocks,
  listFollowers,
  listFollowing,
  searchUsers,
  unfollowUser,
  unblockUser,
  updateProfile,
} from '../services/users.ts';
import { listUserPosts } from '../services/posts.ts';
import { recordProfileVisit } from '../services/insights.ts';
import { assertCanViewProfile } from '../services/privacy.ts';
import { requireAuth } from '../middleware/auth.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const profileSchema = z
  .object({
    displayName: z.string().min(1).max(40).nullish(),
    username: z.string().min(3).max(24).nullish(),
    bio: z.string().max(200).nullish(),
    avatarUrl: z.string().max(500).nullish(),
    coverUrl: z.string().max(500).nullish(),
  })
  .refine(
    (value) =>
      (value.displayName !== undefined && value.displayName !== null) ||
      (value.username !== undefined && value.username !== null) ||
      (value.bio !== undefined && value.bio !== null) ||
      value.avatarUrl !== undefined ||
      value.coverUrl !== undefined,
    { message: 'Không có trường nào để cập nhật' },
  );

export function createUsersRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const searchLimit = createScopedRateLimit(deps.config, { rpm: 40, scope: 'users_search' });

  router.get(
    '/users/me',
    auth,
    h(async (req, res) => {
      res.json(await getMe(deps.db, currentUser(req).id));
    }),
  );

  router.patch(
    '/users/me',
    auth,
    h(async (req, res) => {
      const body = parse(profileSchema, bodyOf(req));
      res.json(await updateProfile(deps.db, currentUser(req).id, body));
    }),
  );

  router.get(
    '/users/search',
    auth,
    searchLimit,
    h(async (req, res) => {
      res.json(await searchUsers(deps.db, currentUser(req), queryOf(req)));
    }),
  );

  router.get(
    '/users/following/live',
    auth,
    h(async (req, res) => {
      res.json(await followingLive(deps.db, currentUser(req).id));
    }),
  );

  router.get(
    '/users/:id',
    auth,
    h(async (req, res) => {
      const viewer = currentUser(req);
      const profile = await getProfile(deps.db, viewer, param(req, 'id'));
      // Hidden insight (super-admins only): who visited this profile.
      await recordProfileVisit(deps.db, param(req, 'id'), viewer.id);
      res.json(profile);
    }),
  );

  router.get(
    '/users/:id/posts',
    auth,
    h(async (req, res) => {
      const user = currentUser(req);
      await assertCanViewProfile(deps.db, user, param(req, 'id'));
      res.json(await listUserPosts(deps.db, param(req, 'id'), user.id, queryOf(req)));
    }),
  );

  router.post(
    '/users/:id/follow',
    auth,
    h(async (req, res) => {
      res.json(await followUser(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.delete(
    '/users/:id/follow',
    auth,
    h(async (req, res) => {
      res.json(await unfollowUser(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.get(
    '/users/:id/followers',
    auth,
    h(async (req, res) => {
      res.json(await listFollowers(deps.db, param(req, 'id'), currentUser(req)));
    }),
  );

  router.get(
    '/users/:id/following',
    auth,
    h(async (req, res) => {
      res.json(await listFollowing(deps.db, param(req, 'id'), currentUser(req)));
    }),
  );

  router.get(
    '/blocks',
    auth,
    h(async (req, res) => {
      res.json(await listBlocks(deps.db, currentUser(req).id));
    }),
  );

  router.post(
    '/blocks/:userId',
    auth,
    h(async (req, res) => {
      res.json(await blockUser(deps.db, currentUser(req).id, param(req, 'userId')));
    }),
  );

  router.delete(
    '/blocks/:userId',
    auth,
    h(async (req, res) => {
      res.json(await unblockUser(deps.db, currentUser(req).id, param(req, 'userId')));
    }),
  );

  return router;
}
