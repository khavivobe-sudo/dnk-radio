/** Reports, feedback, notifications routes (contract §2.9). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { createFeedback, createReport, REPORT_REASONS, TARGET_TYPES } from '../services/reports.ts';
import { listNotifications, markNotificationsRead } from '../services/notifications.ts';
import { requireAuth } from '../middleware/auth.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { bodyOf, h, queryOf, type RouteDeps } from './helpers.ts';

const reportSchema = z.object({
  targetType: z.enum([...TARGET_TYPES] as [string, ...string[]]),
  targetId: z.string().min(1).max(100),
  reason: z.enum([...REPORT_REASONS] as [string, ...string[]]),
  description: z.string().max(1000).nullish(),
  screenshotUrl: z.string().max(500).nullish(),
});

const feedbackSchema = z.object({
  subject: z.string().min(1).max(200),
  content: z.string().min(1).max(2000),
  contact: z.string().max(200).nullish(),
  screenshotUrl: z.string().max(500).nullish(),
});

const readSchema = z
  .object({
    ids: z.array(z.string().min(1).max(100)).max(200).nullish(),
    all: z.boolean().nullish(),
  })
  .default({});

export function createReportsRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const reportLimit = createScopedRateLimit(deps.config, { rpm: 15, scope: 'reports_feedback' });

  router.post(
    '/reports',
    auth,
    reportLimit,
    h(async (req, res) => {
      const body = parse(reportSchema, bodyOf(req));
      res.json(await createReport(deps.db, deps.config, currentUser(req), body));
    }),
  );

  router.post(
    '/feedback',
    auth,
    reportLimit,
    h(async (req, res) => {
      const body = parse(feedbackSchema, bodyOf(req));
      res.json(await createFeedback(deps.db, currentUser(req), body));
    }),
  );

  router.get(
    '/notifications',
    auth,
    h(async (req, res) => {
      res.json(await listNotifications(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.post(
    '/notifications/read',
    auth,
    h(async (req, res) => {
      const body = parse(readSchema, bodyOf(req));
      res.json(await markNotificationsRead(deps.db, currentUser(req).id, body));
    }),
  );

  return router;
}
