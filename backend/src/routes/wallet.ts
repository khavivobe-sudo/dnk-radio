/** Wallet routes (MB Bank VietQR, sieuthicode.vn auto-reconcile, 30% buyback cashout). */
import { Router } from 'express';
import { z } from 'zod';
import { clientIp, currentUser } from '../lib/http.ts';
import { ApiError, rateLimited } from '../lib/errors.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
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
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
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
  const mbOrderLimit = createScopedRateLimit(deps.config, { rpm: 20, scope: 'wallet_mb_order' });
  const orderCheckLimit = createScopedRateLimit(deps.config, { rpm: 20, scope: 'wallet_order_check' });
  const cashoutLimit = createScopedRateLimit(deps.config, { rpm: 15, scope: 'wallet_diamond_cashout' });
  // Protect the unauthenticated webhook endpoint from secret brute-force while keeping
  // legitimate payment bursts uninterrupted.
  const webhookBurstLimiter = new RateLimiter(120, 60_000);
  const webhookInvalidSecretLimiter = new RateLimiter(10, 5 * 60_000);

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
    mbOrderLimit,
    h(async (req, res) => {
      const body = parse(mbOrderSchema, bodyOf(req));
      res.json(await createMbBankOrder(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/wallet/orders/:id/check',
    auth,
    orderCheckLimit,
    h(async (req, res) => {
      res.json(await checkMbBankOrder(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.post(
    '/wallet/webhook/sieuthicode',
    h(async (req, res) => {
      const ip = clientIp(req);
      const burst = webhookBurstLimiter.check(ip);
      if (!burst.allowed) {
        res.setHeader('Retry-After', String(burst.retryAfterSec));
        throw rateLimited(burst.retryAfterSec);
      }
      const q = queryOf(req);
      const provided =
        String(req.headers['signature'] ?? '') ||
        String(req.headers['x-webhook-secret'] ?? '') ||
        String(req.headers['x-sieuthicode-secret'] ?? '') ||
        (typeof q.secret === 'string' ? q.secret : '');
      try {
        res.json(await handleSieuthiCodeWebhook(deps.db, provided, req.body));
      } catch (err) {
        if (err instanceof ApiError && err.code === 'INVALID_WEBHOOK_SECRET') {
          const failRl = webhookInvalidSecretLimiter.check(ip);
          if (!failRl.allowed) {
            res.setHeader('Retry-After', String(failRl.retryAfterSec));
            throw rateLimited(failRl.retryAfterSec);
          }
        }
        throw err;
      }
    }),
  );

  router.post(
    '/wallet/diamond-cashout',
    auth,
    cashoutLimit,
    h(async (req, res) => {
      const body = parse(diamondCashoutSchema, bodyOf(req));
      res.json(await requestDiamondCashout(deps.db, currentUser(req), body, deps.config));
    }),
  );

  router.get(
    '/wallet/diamond-cashouts',
    auth,
    h(async (req, res) => {
      res.json(await listMyDiamondCashouts(deps.db, currentUser(req).id, deps.config));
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
