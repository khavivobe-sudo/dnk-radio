/** Wallet routes (MB Bank VietQR, sieuthicode.vn auto-reconcile, 30% buyback cashout). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import {
  checkMbBankOrder,
  createMbBankOrder,
  getOrder,
  getTopupOptions,
  getWallet,
  handleSieuthiCodeWebhook,
  listMyDiamondCashouts,
  listPackages,
  listTransactions,
  requestDiamondCashout,
  topup,
} from '../services/wallet.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const topupSchema = z.object({
  packageId: z.string().min(1).max(50),
  method: z.enum(['demo', 'mb_bank', 'vnpay', 'momo']),
  idempotencyKey: z.string().min(3).max(120),
});

const mbOrderSchema = z.object({
  packageId: z.string().min(1).max(50).nullish(),
  amountVnd: z.coerce.number().int().min(10_000).max(50_000_000).nullish(),
  idempotencyKey: z.string().min(3).max(120),
});

const diamondCashoutSchema = z.object({
  diamonds: z.coerce.number().int().min(50).max(500_000),
  bankName: z.string().trim().min(2).max(80),
  bankAccountNumber: z.string().trim().min(6).max(32),
  accountHolderName: z.string().trim().min(2).max(100),
  note: z.string().max(400).nullish(),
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
    res.json(getTopupOptions(deps.config));
  });

  router.post(
    '/wallet/mb-order',
    auth,
    h(async (req, res) => {
      const body = parse(mbOrderSchema, bodyOf(req));
      res.json(await createMbBankOrder(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/wallet/orders/:id/check',
    auth,
    h(async (req, res) => {
      res.json(await checkMbBankOrder(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.post(
    '/wallet/webhook/sieuthicode',
    h(async (req, res) => {
      const q = queryOf(req);
      const provided =
        String(req.headers['signature'] ?? '') ||
        String(req.headers['x-webhook-secret'] ?? '') ||
        String(req.headers['x-sieuthicode-secret'] ?? '') ||
        (typeof q.secret === 'string' ? q.secret : '');
      res.json(await handleSieuthiCodeWebhook(deps.db, provided, req.body));
    }),
  );

  router.post(
    '/wallet/diamond-cashout',
    auth,
    h(async (req, res) => {
      const body = parse(diamondCashoutSchema, bodyOf(req));
      res.json(await requestDiamondCashout(deps.db, currentUser(req), body));
    }),
  );

  router.get(
    '/wallet/diamond-cashouts',
    auth,
    h(async (req, res) => {
      res.json(await listMyDiamondCashouts(deps.db, currentUser(req).id));
    }),
  );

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
