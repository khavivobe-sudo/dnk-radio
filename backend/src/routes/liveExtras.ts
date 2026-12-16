/** Additive live-room feature routes: queue, moderation, schedule, insights. */
import { Router } from 'express';
import { z } from 'zod';
import { clientIp, currentUser } from '../lib/http.ts';
import { ApiError, forbidden, rateLimited } from '../lib/errors.ts';
import { isAdminRole } from '../lib/roles.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
import { parse } from '../lib/validate.ts';
import { extractVerifiedCfRay } from '../middleware/edgeOriginGuard.ts';
import { appendHashChainedAdminAudit, getEmergencyLockdownState, normalizeIp } from '../services/adminPortalService.ts';
import { writeAudit } from '../services/audit.ts';
import { listActiveGlobalBroadcasts, publishAdminGlobalBroadcast } from '../services/liveAnnouncements.ts';
import { getModeration, setModeration } from '../services/moderation.ts';
import { approveQueueEntry, joinQueue, leaveQueue, listQueue, skipQueueEntry } from '../services/queue.ts';
import {
  cancelSchedule,
  createSchedule,
  listSchedule,
  listUpcomingSchedules,
  toggleScheduleReminder,
} from '../services/schedule.ts';
import { giftLeaderboard, roomHistory } from '../services/roomInsights.ts';
import {
  controlRoomMusic,
  currentRoomMusic,
  setRoomMusic,
  stopRoomMusic,
} from '../services/roomMusic.ts';
import { listUserPosts } from '../services/posts.ts';
import { requireAuth, optionalAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const moderationSchema = z
  .object({
    chatLocked: z.boolean().nullish(),
    listenOnly: z.boolean().nullish(),
  })
  .refine(
    (value) =>
      (value.chatLocked !== null && value.chatLocked !== undefined) ||
      (value.listenOnly !== null && value.listenOnly !== undefined),
    {
    message: 'Không có trường nào để cập nhật',
  });

const scheduleSchema = z.object({
  title: z.string().min(1).max(80),
  scheduledAt: z.string().min(10).max(60),
  topic: z.string().max(60).nullish(),
  category: z.string().max(40).nullish(),
  coverUrl: z.string().max(500).nullish(),
  maxListeners: z.number().int().min(2).max(10000).nullish(),
});

// ---- v3.5.0: room background music ---------------------------------------
// `title` / `durationMs` are optional: when the app could not decode a duration
// (some Android FLAC/OGG pickers report none) the server still accepts the
// track and simply reports `durationMs: 0`, which the player bar renders as a
// live (indeterminate) progress line instead of hiding the controls.
const musicSetSchema = z.object({
  mediaUrl: z.string().min(1).max(2048),
  title: z.string().min(1).max(120).nullish(),
  durationMs: z.number().int().min(0).max(4 * 60 * 60 * 1000).nullish(),
});

const musicControlSchema = z.object({
  action: z.enum(['play', 'pause', 'resume', 'seek', 'volume']),
  positionMs: z.number().int().min(0).nullish(),
  volume: z.number().min(0).max(1).nullish(),
});

const globalBroadcastSchema = z.object({
  message: z.string().trim().min(1, 'Nội dung thông báo không được trống').max(280, 'Tối đa 280 ký tự'),
  durationMs: z.number().int().min(5000).max(30000).optional(),
  style: z.enum(['imperial_gold', 'royal_crimson', 'celestial_sakura']).optional(),
});

const globalBroadcastLimiter = new RateLimiter(3, 15_000);

export function createLiveExtrasRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const maybeAuth = optionalAuth(deps.db);

  // ---- history & schedule (public reads) ---------------------------------
  router.get(
    '/rooms/history',
    h(async (req, res) => {
      res.json(await roomHistory(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/rooms/schedule/upcoming',
    maybeAuth,
    h(async (req, res) => {
      const viewer = (req as { user?: { id: string } }).user ?? null;
      res.json(await listUpcomingSchedules(deps.db, queryOf(req).limit, viewer?.id));
    }),
  );

  router.get(
    '/rooms/schedule',
    maybeAuth,
    h(async (req, res) => {
      const viewer = (req as { user?: { id: string } }).user ?? null;
      res.json(await listSchedule(deps.db, viewer?.id));
    }),
  );

  router.post(
    '/rooms/schedule',
    auth,
    h(async (req, res) => {
      const body = parse(scheduleSchema, bodyOf(req));
      res.json(await createSchedule(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/rooms/schedule/:id/remind',
    auth,
    h(async (req, res) => {
      res.json(await toggleScheduleReminder(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.delete(
    '/rooms/schedule/:id',
    auth,
    h(async (req, res) => {
      res.json(await cancelSchedule(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  // ---- gift leaderboard ---------------------------------------------------
  router.get(
    '/rooms/:id/gift-leaderboard',
    maybeAuth,
    h(async (req, res) => {
      res.json(await giftLeaderboard(deps.db, param(req, 'id'), queryOf(req).limit));
    }),
  );

  // ---- room background music (v3.5.0) -------------------------------------
  // Anyone may read the current track (a listener opening the room needs it);
  // only the DJ may change it.
  router.get(
    '/rooms/:id/music',
    maybeAuth,
    h(async (req, res) => {
      res.json({ track: await currentRoomMusic(deps.db, param(req, 'id')) });
    }),
  );

  router.post(
    '/rooms/:id/music',
    auth,
    h(async (req, res) => {
      const body = parse(musicSetSchema, bodyOf(req));
      res.json({ track: await setRoomMusic(deps.db, param(req, 'id'), currentUser(req), body) });
    }),
  );

  router.patch(
    '/rooms/:id/music',
    auth,
    h(async (req, res) => {
      const body = parse(musicControlSchema, bodyOf(req));
      res.json({ track: await controlRoomMusic(deps.db, param(req, 'id'), currentUser(req), body) });
    }),
  );

  router.delete(
    '/rooms/:id/music',
    auth,
    h(async (req, res) => {
      res.json(await stopRoomMusic(deps.db, param(req, 'id'), currentUser(req)));
    }),
  );

  // ---- moderation ---------------------------------------------------------
  router.get(
    '/rooms/:id/moderation',
    auth,
    h(async (req, res) => {
      res.json(await getModeration(deps.db, param(req, 'id')));
    }),
  );

  router.post(
    '/rooms/:id/moderate',
    auth,
    h(async (req, res) => {
      const body = parse(moderationSchema, bodyOf(req));
      res.json(
        await setModeration(deps.db, currentUser(req), param(req, 'id'), {
          chatLocked: body.chatLocked ?? undefined,
          listenOnly: body.listenOnly ?? undefined,
        }),
      );
    }),
  );

  // ---- speaking queue -----------------------------------------------------
  router.get(
    '/rooms/:id/queue',
    auth,
    h(async (req, res) => {
      res.json(await listQueue(deps.db, param(req, 'id'), currentUser(req).id));
    }),
  );

  router.post(
    '/rooms/:id/queue',
    auth,
    h(async (req, res) => {
      res.json(await joinQueue(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.delete(
    '/rooms/:id/queue',
    auth,
    h(async (req, res) => {
      res.json(await leaveQueue(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/rooms/queue/:entryId/approve',
    auth,
    h(async (req, res) => {
      res.json(await approveQueueEntry(deps.db, currentUser(req), param(req, 'entryId')));
    }),
  );

  router.post(
    '/rooms/queue/:entryId/skip',
    auth,
    h(async (req, res) => {
      res.json(await skipQueueEntry(deps.db, currentUser(req), param(req, 'entryId')));
    }),
  );

  // ---- v8.1: Admin 15s Server-Wide Live Broadcast & Active Broadcasts ----
  router.get(
    '/live/global-broadcasts/active',
    maybeAuth,
    h(async (_req, res) => {
      res.json({ items: listActiveGlobalBroadcasts() });
    }),
  );

  router.post(
    '/live/global-broadcast',
    auth,
    h(async (req, res) => {
      const actor = currentUser(req);
      if (!isAdminRole(actor.role)) {
        throw forbidden('Chỉ tài khoản quản trị mới có quyền phát thông báo toàn phòng live');
      }
      const lockdown = await getEmergencyLockdownState(deps.db);
      if (lockdown.freezeLegacyAdminWrites) {
        throw new ApiError(
          503,
          'EMERGENCY_LOCKDOWN_ACTIVE',
          'Phát thông báo toàn phòng live qua API phụ đang bị khóa bởi Chế độ Đóng băng Khẩn cấp (DEFCON Lockdown) — chỉ thao tác qua Zero-Trust Admin Portal (TOTP 2FA).',
        );
      }
      const rl = globalBroadcastLimiter.check(actor.id);
      if (!rl.allowed) {
        throw rateLimited(rl.retryAfterSec);
      }
      const body = parse(globalBroadcastSchema, bodyOf(req));
      const broadcast = await publishAdminGlobalBroadcast(deps.db, {
        senderId: actor.id,
        senderName: actor.display_name || actor.username,
        message: body.message,
        durationMs: body.durationMs ?? 15_000,
        style: body.style ?? 'imperial_gold',
      });
      const auditHash = await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: 'global_live_broadcast',
        targetType: 'global_broadcast',
        targetId: broadcast.id,
        reason: `Admin 15s Global Live Broadcast: ${broadcast.message.slice(0, 120)}`,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractVerifiedCfRay(req.headers, deps.config.edgeOriginSecret),
        metadata: {
          message: broadcast.message,
          durationMs: broadcast.durationMs,
          style: broadcast.style,
          source: 'admin_live_route',
        },
      });
      await writeAudit(deps.db, {
        actorId: actor.id,
        action: 'admin_global_broadcast',
        targetType: 'global_broadcast',
        targetId: broadcast.id,
        ip: clientIp(req),
        metadata: {
          message: broadcast.message,
          durationMs: broadcast.durationMs,
          style: broadcast.style,
          auditHash,
        },
      });
      res.json({ ok: true, broadcast, auditHash });
    }),
  );

  return router;
}

export { listUserPosts };
