/** Admin control room routes (contract §2.10) — 👑 only. */
import { Router } from 'express';
import { z } from 'zod';
import { clientIp, currentUser } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { banUser, getStats, grantDiamonds, listLiveRooms, listUsers, setGhostMode, unbanUser } from '../services/admin.ts';
import { adminGetReport, adminListReports, listFeedback, resolveReport } from '../services/reports.ts';
import { listAudit, writeAudit } from '../services/audit.ts';
import { requireAuth } from '../middleware/auth.ts';
import { requireAdmin } from '../middleware/admin.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const resolveSchema = z.object({
  status: z.enum(['resolved', 'dismissed']),
  action: z.enum(['warn', 'ban_user', 'stop_room', 'delete_post', 'none']).optional(),
  note: z.string().max(1000).optional(),
});

const banSchema = z.object({
  reason: z.string().min(1).max(500),
  permanent: z.boolean().optional(),
  days: z.number().int().min(1).max(3650).optional(),
});

const grantSchema = z.object({
  amount: z.number().int().min(-1_000_000).max(1_000_000),
  note: z.string().max(200).optional(),
});

const ghostSchema = z.object({ enabled: z.boolean() });

function metaOf(req: import('express').Request): { ip: string; userAgent: string | null } {
  const userAgent = req.headers['user-agent'];
  return { ip: clientIp(req), userAgent: typeof userAgent === 'string' ? userAgent : null };
}

export function createAdminRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  router.use('/admin', auth, requireAdmin);

  router.get(
    '/admin/audit',
    h(async (req, res) => {
      res.json(await listAudit(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/admin/stats',
    h(async (_req, res) => {
      res.json(await getStats(deps.db));
    }),
  );

  router.get(
    '/admin/reports',
    h(async (req, res) => {
      res.json(await adminListReports(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/admin/reports/:id',
    h(async (req, res) => {
      res.json(await adminGetReport(deps.db, param(req, 'id')));
    }),
  );

  router.post(
    '/admin/reports/:id/resolve',
    h(async (req, res) => {
      const body = parse(resolveSchema, bodyOf(req));
      res.json(await resolveReport(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.get(
    '/admin/feedback',
    h(async (req, res) => {
      res.json(await listFeedback(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/admin/users',
    h(async (req, res) => {
      res.json(await listUsers(deps.db, queryOf(req)));
    }),
  );

  router.post(
    '/admin/users/:id/ban',
    h(async (req, res) => {
      const body = parse(banSchema, bodyOf(req));
      const actor = currentUser(req);
      const result = await banUser(deps.db, actor, param(req, 'id'), body);
      await writeAudit(deps.db, {
        actorId: actor.id,
        action: 'admin_ban',
        targetType: 'user',
        targetId: param(req, 'id'),
        ...metaOf(req),
        metadata: { permanent: body.permanent !== false, days: body.days ?? null, reason: body.reason },
      });
      res.json(result);
    }),
  );

  router.post(
    '/admin/users/:id/unban',
    h(async (req, res) => {
      const actor = currentUser(req);
      const result = await unbanUser(deps.db, actor, param(req, 'id'));
      await writeAudit(deps.db, {
        actorId: actor.id,
        action: 'admin_unban',
        targetType: 'user',
        targetId: param(req, 'id'),
        ...metaOf(req),
      });
      res.json(result);
    }),
  );

  router.post(
    '/admin/users/:id/diamonds',
    h(async (req, res) => {
      const body = parse(grantSchema, bodyOf(req));
      const actor = currentUser(req);
      const result = await grantDiamonds(deps.db, actor, param(req, 'id'), body);
      await writeAudit(deps.db, {
        actorId: actor.id,
        action: 'admin_diamond_grant',
        targetType: 'user',
        targetId: param(req, 'id'),
        ...metaOf(req),
        metadata: { amount: body.amount, note: body.note ?? null },
      });
      res.json(result);
    }),
  );

  router.post(
    '/admin/ghost-mode',
    h(async (req, res) => {
      const body = parse(ghostSchema, bodyOf(req));
      res.json(await setGhostMode(deps.db, currentUser(req), body.enabled));
    }),
  );

  router.get(
    '/admin/live-rooms',
    h(async (_req, res) => {
      res.json(await listLiveRooms(deps.db));
    }),
  );

  return router;
}

export { zUuid };
