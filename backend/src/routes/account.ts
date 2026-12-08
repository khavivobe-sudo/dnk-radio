/** Account privacy + data-rights routes (`/me/privacy`, `/me/export`, `/me/delete`). */
import { Router } from 'express';
import { z } from 'zod';
import { clientIp, currentUser, accessClaims } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { getPrivacy, updatePrivacy } from '../services/privacy.ts';
import { deleteAccount, exportAccountData } from '../services/accountData.ts';
import { writeAudit } from '../services/audit.ts';
import { requireAuth } from '../middleware/auth.ts';
import { createLoginRateLimit, createScopedRateLimit } from '../middleware/rateLimit.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const privacyPatchSchema = z
  .object({
    whoCanSeeProfile: z.enum(['everyone', 'followers']).nullish(),
    whoCanMessage: z.enum(['everyone', 'followers', 'nobody']).nullish(),
    whoCanInviteToMic: z.enum(['everyone', 'followers', 'nobody']).nullish(),
    hideOnlineStatus: z.boolean().nullish(),
  })
  .refine(
    (value) =>
      (value.whoCanSeeProfile !== null && value.whoCanSeeProfile !== undefined) ||
      (value.whoCanMessage !== null && value.whoCanMessage !== undefined) ||
      (value.whoCanInviteToMic !== null && value.whoCanInviteToMic !== undefined) ||
      (value.hideOnlineStatus !== null && value.hideOnlineStatus !== undefined),
    { message: 'Không có trường nào để cập nhật' },
  );

const deleteSchema = z.object({
  password: z.string().max(200).nullish(),
  confirmPhrase: z.string().min(1).max(100),
});

function requestMeta(req: import('express').Request): { ip: string; userAgent: string | null } {
  const userAgent = req.headers['user-agent'];
  return { ip: clientIp(req), userAgent: typeof userAgent === 'string' ? userAgent : null };
}

export function createAccountRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const exportLimit = createScopedRateLimit(deps.config, {
    rpm: 5,
    windowMs: 10 * 60_000,
    scope: 'account_export',
  });
  const deleteLimit = createLoginRateLimit(deps.config);

  router.get(
    '/me/privacy',
    auth,
    h(async (req, res) => {
      res.json(await getPrivacy(deps.db, currentUser(req).id));
    }),
  );

  router.patch(
    '/me/privacy',
    auth,
    h(async (req, res) => {
      const body = parse(privacyPatchSchema, bodyOf(req));
      const patch = {
        ...(body.whoCanSeeProfile !== null && body.whoCanSeeProfile !== undefined ? { whoCanSeeProfile: body.whoCanSeeProfile } : {}),
        ...(body.whoCanMessage !== null && body.whoCanMessage !== undefined ? { whoCanMessage: body.whoCanMessage } : {}),
        ...(body.whoCanInviteToMic !== null && body.whoCanInviteToMic !== undefined ? { whoCanInviteToMic: body.whoCanInviteToMic } : {}),
        ...(body.hideOnlineStatus !== null && body.hideOnlineStatus !== undefined ? { hideOnlineStatus: body.hideOnlineStatus } : {}),
      };
      const user = currentUser(req);
      const result = await updatePrivacy(deps.db, user.id, patch);
      await writeAudit(deps.db, {
        actorId: user.id,
        action: 'privacy_updated',
        ...requestMeta(req),
        metadata: { before: result.before, after: result.after },
      });
      res.json(result.after);
    }),
  );

  router.get(
    '/me/export',
    auth,
    exportLimit,
    h(async (req, res) => {
      const user = currentUser(req);
      await writeAudit(deps.db, { actorId: user.id, action: 'account_export', ...requestMeta(req) });
      const data = await exportAccountData(deps.db, user, accessClaims(req)?.sid ?? null);
      res.setHeader('Content-Disposition', `attachment; filename="dnk-radio-export-${user.id}.json"`);
      res.json(data);
    }),
  );

  const handleDeleteAccount = h(async (req, res) => {
    const body = parse(deleteSchema, bodyOf(req));
    const user = currentUser(req);
    const result = await deleteAccount(deps.db, user, { ...body, ...requestMeta(req) });
    res.json(result);
  });

  router.delete('/me/delete', auth, deleteLimit, handleDeleteAccount);
  router.post('/me/delete', auth, deleteLimit, handleDeleteAccount);

  // Small helper route so clients can deep-link to a session by id if needed.
  router.get(
    '/me/sessions/:id',
    auth,
    h(async (req, res) => {
      const { listSessions } = await import('../services/sessions.ts');
      param(req, 'id');
      const sessions = await listSessions(deps.db, currentUser(req).id, accessClaims(req)?.sid ?? null);
      const session = sessions.items.find((item) => item.id === param(req, 'id'));
      res.status(session ? 200 : 404).json(session ?? { error: { code: 'NOT_FOUND', message: 'Không tìm thấy phiên' } });
    }),
  );

  return router;
}

export { zUuid };
