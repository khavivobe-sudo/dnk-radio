/**
 * Admin ledger endpoints (contract: 03-docs/API_DM_V2.md §4.4).
 *
 * Both routes are super-admin only. This router is mounted in app.ts BEFORE
 * `createAdminRouter`, because that router applies `router.use('/admin',
 * requireAdmin)` which would answer every /admin/ledger/* request with
 * NOT_ADMIN before our stricter guard could run.
 */
import { Router, type NextFunction, type Request, type Response } from 'express';
import { currentUser } from '../lib/http.ts';
import { forbidden } from '../lib/errors.ts';
import { isSuperadmin } from '../lib/roles.ts';
import { listLedgerEntries, runLedgerAudit } from '../services/ledger.ts';
import { requireAuth } from '../middleware/auth.ts';
import { h, queryOf, type RouteDeps } from './helpers.ts';

/** Super-admin guard (thuyduy / chubosua only). */
function requireSuperadmin(req: Request, _res: Response, next: NextFunction): void {
  try {
    if (!isSuperadmin(currentUser(req))) {
      throw forbidden('Chỉ quản trị viên tối cao mới có thể xem sổ cái');
    }
    next();
  } catch (error) {
    next(error);
  }
}

export function createLedgerRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

  router.get(
    '/admin/ledger/audit',
    auth,
    requireSuperadmin,
    h(async (_req, res) => {
      res.json(await runLedgerAudit(deps.db));
    }),
  );

  router.get(
    '/admin/ledger/entries',
    auth,
    requireSuperadmin,
    h(async (req, res) => {
      const query = queryOf(req) as Record<string, unknown>;
      res.json(
        await listLedgerEntries(deps.db, {
          userId: typeof query.userId === 'string' ? query.userId : null,
          limit: query.limit === undefined ? null : Number(query.limit),
        }),
      );
    }),
  );

  return router;
}
