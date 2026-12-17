/** Reports, feedback, notifications routes (contract §2.9). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { createFeedback, createReport, REPORT_REASONS, TARGET_TYPES } from '../services/reports.ts';
import {
  deleteNotification,
  deleteNotifications,
  listNotifications,
  markNotificationsRead,
} from '../services/notifications.ts';
import { requireAuth } from '../middleware/auth.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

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

const deleteNotificationsSchema = z
  .object({
    ids: z.array(z.string().min(1).max(100)).max(200).nullish(),
    all: z.boolean().nullish(),
    readOnly: z.boolean().nullish(),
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
      res.json(await createFeedback(deps.db, currentUser(req), body, deps.config));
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

  router.post(
    '/notifications/delete',
    auth,
    h(async (req, res) => {
      const body = parse(deleteNotificationsSchema, bodyOf(req));
      res.json(await deleteNotifications(deps.db, currentUser(req).id, body));
    }),
  );

  router.delete(
    '/notifications',
    auth,
    h(async (req, res) => {
      const q = queryOf(req);
      const scope = typeof q.scope === 'string' ? q.scope.trim().toLowerCase() : '';
      const readOnlyQuery = q.readOnly === 'true' || q.readOnly === '1' || scope === 'read';
      const rawBody = bodyOf(req);
      const parsed = parse(deleteNotificationsSchema, rawBody);
      const readOnly = readOnlyQuery || parsed.readOnly === true;
      const all = scope === 'all' || parsed.all === true || (!readOnly && (!parsed.ids || parsed.ids.length === 0));
      res.json(
        await deleteNotifications(deps.db, currentUser(req).id, {
          all,
          readOnly,
          ids: parsed.ids,
        }),
      );
    }),
  );

  router.delete(
    '/notifications/:id',
    auth,
    h(async (req, res) => {
      res.json(await deleteNotification(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  return router;
}
