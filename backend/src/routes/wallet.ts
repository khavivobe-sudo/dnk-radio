/** Wallet routes (contract §2.6 / #72-#76). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { WALLET_PACKAGES, getOrder, getWallet, listPackages, listTransactions, topup } from '../services/wallet.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const topupSchema = z.object({
  packageId: z.string().min(1).max(50),
  method: z.enum(['demo', 'vnpay', 'momo']),
  idempotencyKey: z.string().min(3).max(120),
});

export function createWalletRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

  router.get(
    '/wallet',
    auth,
    h(async (req, res) => {
      res.json(await getWallet(deps.db, currentUser(req)));
    }),
  );

  router.get(
    '/wallet/transactions',
    auth,
    h(async (req, res) => {
      res.json(await listTransactions(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.get('/wallet/packages', (_req, res) => {
    res.json(listPackages());
  });

  router.get('/wallet/topup-options', (_req, res) => {
    res.json({
      demoTopupEnabled: deps.config.enableDemoTopup,
      packages: WALLET_PACKAGES,
    });
  });

  router.post(
    '/wallet/topup',
    auth,
    h(async (req, res) => {
      const body = parse(topupSchema, bodyOf(req));
      res.json(await topup(deps.db, deps.config, currentUser(req), body));
    }),
  );

  router.get(
    '/wallet/orders/:id',
    auth,
    h(async (req, res) => {
      res.json(await getOrder(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  return router;
}
