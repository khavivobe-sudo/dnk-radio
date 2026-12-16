/** Admin control room routes (contract §2.10) — 👑 only. */
import { Router, type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import { ApiError } from '../lib/errors.ts';
import { clientIp, currentUser } from '../lib/http.ts';
import { logger } from '../lib/logger.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { banUser, getStats, grantDiamonds, listLiveRooms, listUsers, setGhostMode, unbanUser } from '../services/admin.ts';
import { appendHashChainedAdminAudit, getEmergencyLockdownState, normalizeIp } from '../services/adminPortalService.ts';
import { adminGetReport, adminListReports, listFeedback, resolveReport } from '../services/reports.ts';
import { listAudit, writeAudit } from '../services/audit.ts';
import { verifyEdgeOriginProofHeader } from '../middleware/edgeOriginGuard.ts';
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

function extractCfRay(req: Request, edgeSecret: string): string | null {
  const proof = verifyEdgeOriginProofHeader(req.headers, edgeSecret);
  const candidate =
    proof.armed && proof.valid
      ? String(req.headers['x-dnk-cf-ray'] ?? req.headers['cf-ray'] ?? '').trim()
      : String(req.headers['cf-ray'] ?? '').trim();
  return /^[a-zA-Z0-9-]{4,48}$/.test(candidate) ? candidate : null;
}

export function createAdminRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const blockWhenLegacyFrozen = async (req: Request, _res: Response, next: NextFunction): Promise<void> => {
    try {
      if (req.method !== 'GET' && req.method !== 'HEAD') {
        const lockdown = await getEmergencyLockdownState(deps.db);
        if (lockdown.freezeLegacyAdminWrites) {
          throw new ApiError(
            503,
            'EMERGENCY_LOCKDOWN_ACTIVE',
            'API quản trị phụ (/api/v1/admin/*) đang bị khóa bởi Chế độ Đóng băng Khẩn cấp — chỉ thao tác qua Zero-Trust Admin Portal (TOTP 2FA).',
          );
        }
      }
      next();
    } catch (err) {
      next(err);
    }
  };
  router.use('/admin', auth, requireAdmin, blockWhenLegacyFrozen);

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
      const actor = currentUser(req);
      const reportId = param(req, 'id');
      const result = await resolveReport(deps.db, actor, reportId, body);
      const noteText = body.note && body.note.trim().length >= 3
        ? body.note.trim()
        : `Legacy admin report ${body.status} (${body.action ?? 'none'})`;
      await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: `legacy_admin_report_${body.status}`,
        targetType: 'report',
        targetId: reportId,
        reason: noteText,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractCfRay(req, deps.config.edgeOriginSecret),
        metadata: { action: body.action ?? 'none', source: 'legacy_admin_api' },
      }).catch((err) => logger.warn('legacy_admin_audit_mirror_failed', { err: String(err) }));
      res.json(result);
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
      await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: 'legacy_admin_ban_user',
        targetType: 'user',
        targetId: param(req, 'id'),
        reason: body.reason.trim().length >= 3 ? body.reason.trim() : `Ban user (${body.reason})`,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractCfRay(req, deps.config.edgeOriginSecret),
        metadata: { permanent: body.permanent !== false, days: body.days ?? null, source: 'legacy_admin_api' },
      }).catch((err) => logger.warn('legacy_admin_audit_mirror_failed', { err: String(err) }));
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
      await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: 'legacy_admin_unban_user',
        targetType: 'user',
        targetId: param(req, 'id'),
        reason: 'Legacy admin API unban user',
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractCfRay(req, deps.config.edgeOriginSecret),
        metadata: { source: 'legacy_admin_api' },
      }).catch((err) => logger.warn('legacy_admin_audit_mirror_failed', { err: String(err) }));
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
      const reasonText =
        body.note && body.note.trim().length >= 3
          ? body.note.trim()
          : `Legacy admin diamond adjustment (${body.amount > 0 ? '+' : ''}${body.amount})`;
      await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: body.amount > 0 ? 'legacy_admin_grant_diamonds' : 'legacy_admin_deduct_diamonds',
        targetType: 'user',
        targetId: param(req, 'id'),
        reason: reasonText,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractCfRay(req, deps.config.edgeOriginSecret),
        metadata: { amount: body.amount, balanceAfter: result.balance, source: 'legacy_admin_api' },
      }).catch((err) => logger.warn('legacy_admin_audit_mirror_failed', { err: String(err) }));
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
