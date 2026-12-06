/** VIP membership API (v3) + DJ & Fan Rankings (v7.2). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { optionalAuth, requireAuth } from '../middleware/auth.ts';
import { loadVipProfile, publicVipTiers, vipLeaderboard, vipProfileFor } from '../services/vip.ts';
import { getDjRankings, getFanRankings, getUserTopFans } from '../services/rankings.ts';
import { h, param, queryOf, type RouteDeps } from './helpers.ts';

const leaderboardQuery = z.object({
  period: z.enum(['all', 'week', 'month']).optional(),
  limit: z.coerce.number().int().min(1).max(100).optional(),
});

const rankingsQuery = z.object({
  period: z.enum(['day', 'week', 'month']).optional(),
  limit: z.coerce.number().int().min(1).max(100).optional(),
});

export function createVipRouter(deps: RouteDeps): Router {
  const router = Router();
  const maybeAuth = optionalAuth(deps.db);

  router.get(
    '/rankings/djs',
    maybeAuth,
    h(async (req, res) => {
      const query = parse(rankingsQuery, queryOf(req));
      const viewer = (req as { user?: { id: string } }).user ?? null;
      res.json(await getDjRankings(deps.db, { period: query.period, limit: query.limit, viewerId: viewer?.id }));
    }),
  );

  router.get(
    '/rankings/fans',
    maybeAuth,
    h(async (req, res) => {
      const query = parse(rankingsQuery, queryOf(req));
      const viewer = (req as { user?: { id: string } }).user ?? null;
      res.json(await getFanRankings(deps.db, { period: query.period, limit: query.limit, viewerId: viewer?.id }));
    }),
  );

  router.get(
    '/users/:id/top-fans',
    maybeAuth,
    h(async (req, res) => {
      const viewer = (req as { user?: { id: string } }).user ?? null;
      res.json(await getUserTopFans(deps.db, param(req, 'id'), { limit: queryOf(req).limit, viewerId: viewer?.id }));
    }),
  );

  router.get(
    '/vip/tiers',
    h(async (_req, res) => {
      res.json({ tiers: publicVipTiers() });
    }),
  );

  router.get(
    '/vip/me',
    requireAuth(deps.db),
    h(async (req, res) => {
      const user = currentUser(req);
      const profile = await loadVipProfile(deps.db, user.id);
      const history = await deps.db.all<{
        id: string;
        points_before: number;
        points_after: number;
        tier_before: number;
        tier_after: number;
        reason: string;
        created_at: number;
      }>(
        `SELECT id, points_before, points_after, tier_before, tier_after, reason, created_at
           FROM vip_events WHERE user_id = ? ORDER BY created_at DESC LIMIT 20`,
        [user.id],
      );
      res.json({
        profile,
        tiers: publicVipTiers(),
        history: history.map((row) => ({
          id: row.id,
          pointsBefore: Number(row.points_before),
          pointsAfter: Number(row.points_after),
          tierBefore: Number(row.tier_before),
          tierAfter: Number(row.tier_after),
          reason: row.reason,
          createdAt: new Date(Number(row.created_at)).toISOString(),
        })),
      });
    }),
  );

  router.get(
    '/vip/leaderboard',
    h(async (req, res) => {
      const query = parse(leaderboardQuery, req.query);
      const entries = await vipLeaderboard(deps.db, query.period ?? 'all', query.limit ?? 50);
      res.json({ period: query.period ?? 'all', entries, serverTimeMs: Date.now() });
    }),
  );

  router.get(
    '/vip/preview/:points',
    h(async (req, res) => {
      const points = Number(req.params.points ?? 0);
      res.json(vipProfileFor(Number.isFinite(points) ? points : 0));
    }),
  );

  return router;
}
