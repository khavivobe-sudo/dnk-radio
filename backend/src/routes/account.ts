/** Account privacy + data-rights routes (`/me/privacy`, `/me/export`, `/me/delete`). */
import { Router } from 'express';
import { z } from 'zod';
import { clientIp, currentUser, accessClaims } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { getPrivacy, updatePrivacy } from '../services/privacy.ts';
import { deleteAccount, exportAccountData } from '../services/accountData.ts';
import { writeAudit } from '../services/audit.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const privacyPatchSchema = z
  .object({
    whoCanSeeProfile: z.enum(['everyone', 'followers']).optional(),
    whoCanMessage: z.enum(['everyone', 'followers', 'nobody']).optional(),
    whoCanInviteToMic: z.enum(['everyone', 'followers', 'nobody']).optional(),
    hideOnlineStatus: z.boolean().optional(),
  })
  .refine((value) => Object.keys(value).length > 0, { message: 'Không có trường nào để cập nhật' });

const deleteSchema = z.object({
  password: z.string().max(200).optional(),
  confirmPhrase: z.string().min(1).max(100),
});

function requestMeta(req: import('express').Request): { ip: string; userAgent: string | null } {
  const userAgent = req.headers['user-agent'];
  return { ip: clientIp(req), userAgent: typeof userAgent === 'string' ? userAgent : null };
}

export function createAccountRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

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
      const user = currentUser(req);
      const result = await updatePrivacy(deps.db, user.id, body);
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
    h(async (req, res) => {
      const user = currentUser(req);
      await writeAudit(deps.db, { actorId: user.id, action: 'account_export', ...requestMeta(req) });
      const data = await exportAccountData(deps.db, user, accessClaims(req)?.sid ?? null);
      res.setHeader('Content-Disposition', `attachment; filename="dnk-radio-export-${user.id}.json"`);
      res.json(data);
    }),
  );

  router.delete(
    '/me/delete',
    auth,
    h(async (req, res) => {
      const body = parse(deleteSchema, bodyOf(req));
      const user = currentUser(req);
      const result = await deleteAccount(deps.db, user, { ...body, ...requestMeta(req) });
      res.json(result);
    }),
  );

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
