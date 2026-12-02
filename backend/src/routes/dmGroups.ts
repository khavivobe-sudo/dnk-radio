/**
 * Group conversation routes (contract: 03-docs/API_DM_V2.md §3.2).
 *
 * Mounted BEFORE the DM router so `/conversations/groups` is matched literally
 * instead of being swallowed by `/conversations/:id`.
 */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { addMembers, createGroup, removeMember, updateGroup } from '../services/dmGroups.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const createSchema = z.object({
  title: z.string().min(1).max(60),
  participantIds: z.array(zUuid).min(1).max(49),
  avatarUrl: z.string().max(2048).optional(),
});

const updateSchema = z.object({
  title: z.string().min(1).max(60).optional(),
  avatarUrl: z.string().max(2048).nullable().optional(),
});

const addMembersSchema = z.object({ userIds: z.array(zUuid).min(1).max(20) });

export function createDmGroupsRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

  router.post(
    '/conversations/groups',
    auth,
    h(async (req, res) => {
      const body = parse(createSchema, bodyOf(req));
      res.status(201).json(await createGroup(deps.db, currentUser(req), body));
    }),
  );

  router.patch(
    '/conversations/:id',
    auth,
    h(async (req, res) => {
      const body = parse(updateSchema, bodyOf(req));
      res.json(await updateGroup(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.post(
    '/conversations/:id/members',
    auth,
    h(async (req, res) => {
      const body = parse(addMembersSchema, bodyOf(req));
      res.json(await addMembers(deps.db, currentUser(req), param(req, 'id'), body.userIds));
    }),
  );

  router.delete(
    '/conversations/:id/members/:userId',
    auth,
    h(async (req, res) => {
      res.json(await removeMember(deps.db, currentUser(req), param(req, 'id'), param(req, 'userId')));
    }),
  );

  return router;
}
