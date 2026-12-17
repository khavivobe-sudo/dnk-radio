/** Rooms & live routes (contract §2.4). */
import { Router, type Request } from 'express';
import { z } from 'zod';
import { ApiError } from '../lib/errors.ts';
import { clientIp, currentUser } from '../lib/http.ts';
import { logger } from '../lib/logger.ts';
import { parse, zUuid } from '../lib/validate.ts';
import { appendHashChainedAdminAudit, getEmergencyLockdownState, normalizeIp } from '../services/adminPortalService.ts';
import {
  addRoomManager,
  adminStopRoom,
  createRoom,
  endRoom,
  getMessages,
  getRoom,
  getViewers,
  joinRoom,
  kickFromRoom,
  leaderboard,
  leaveRoom,
  listRooms,
  muteUserInRoom,
  removeRoomManager,
  sendHearts,
  setRoomJoinNotice,
  updateRoomCover,
} from '../services/rooms.ts';
import { extractVerifiedCfRay } from '../middleware/edgeOriginGuard.ts';
import { requireAuth, optionalAuth } from '../middleware/auth.ts';
import { requireAdmin } from '../middleware/admin.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const createRoomSchema = z.object({
  title: z.string().min(1).max(80),
  topic: z.string().max(60).nullish(),
  coverUrl: z.string().max(500).nullish(),
  coverScale: z.number().min(0.65).max(1.0).nullish(),
  maxListeners: z.number().int().min(2).max(10000).nullish(),
  guestSeatCount: z.number().int().min(3).max(8).nullish(),
  audioMode: z.enum(['speech_mono', 'dj_music_stereo']).nullish(),
  tags: z.array(z.string().max(24)).max(5).nullish(),
});

const updateCoverSchema = z
  .object({
    coverUrl: z.string().max(500).nullish(),
    coverScale: z.number().min(0.65).max(1.0).nullish(),
  })
  .refine((v) => v.coverUrl !== undefined || v.coverScale !== undefined, {
    message: 'Cần truyền coverUrl hoặc coverScale',
  });

const endRoomSchema = z.object({ reason: z.string().max(500).nullish() }).default({});
const forceStopSchema = z.object({ reason: z.string().min(1).max(500) });
const kickSchema = z.object({
  userId: zUuid,
  ban: z.boolean().nullish(),
  reason: z.string().max(500).nullish(),
});
const muteSchema = z.object({ userId: zUuid, muted: z.boolean() });
const noticeSchema = z.object({ announceJoin: z.boolean() });
const heartsSchema = z.object({ count: z.number().int().min(1).max(50) });

function extractCfRay(req: Request, edgeSecret: string): string | null {
  return extractVerifiedCfRay(req.headers, edgeSecret);
}

export function createRoomsRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const maybeAuth = optionalAuth(deps.db);

  router.get(
    '/rooms',
    maybeAuth,
    h(async (req, res) => {
      const viewer = (req as { user?: { id: string } }).user ?? null;
      res.json(await listRooms(deps.db, queryOf(req), viewer?.id));
    }),
  );

  router.get(
    '/rooms/leaderboard',
    h(async (req, res) => {
      res.json(await leaderboard(deps.db, queryOf(req)));
    }),
  );

  router.post(
    '/rooms',
    auth,
    h(async (req, res) => {
      const body = parse(createRoomSchema, bodyOf(req));
      res.json(
        await createRoom(
          deps.db,
          currentUser(req),
          {
            title: body.title,
            topic: body.topic ?? undefined,
            coverUrl: body.coverUrl ?? null,
            coverScale: body.coverScale ?? undefined,
            maxListeners: body.maxListeners ?? undefined,
            guestSeatCount: body.guestSeatCount ?? undefined,
            audioMode: body.audioMode ?? undefined,
            tags: body.tags ?? undefined,
          },
          deps.config,
        ),
      );
    }),
  );

  router.get(
    '/rooms/:id',
    auth,
    h(async (req, res) => {
      res.json(await getRoom(deps.db, param(req, 'id'), currentUser(req)));
    }),
  );

  router.post(
    '/rooms/:id/join',
    auth,
    h(async (req, res) => {
      res.json(await joinRoom(deps.db, deps.config, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/rooms/:id/leave',
    auth,
    h(async (req, res) => {
      res.json(await leaveRoom(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/rooms/:id/end',
    auth,
    h(async (req, res) => {
      const body = parse(endRoomSchema, bodyOf(req));
      res.json(await endRoom(deps.db, currentUser(req), param(req, 'id'), body.reason ?? undefined));
    }),
  );

  router.post(
    '/rooms/:id/admin-stop',
    auth,
    requireAdmin,
    h(async (req, res) => {
      const lockdown = await getEmergencyLockdownState(deps.db);
      if (lockdown.freezeLegacyAdminWrites) {
        throw new ApiError(
          503,
          'EMERGENCY_LOCKDOWN_ACTIVE',
          'API quản trị phụ đang bị khóa bởi Chế độ Đóng băng Khẩn cấp — chỉ dừng phòng qua Zero-Trust Admin Portal (TOTP 2FA).',
        );
      }
      const body = parse(forceStopSchema, bodyOf(req));
      const actor = currentUser(req);
      const roomId = param(req, 'id');
      const result = await adminStopRoom(deps.db, actor, roomId, body.reason);
      await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: 'legacy_admin_force_stop_room',
        targetType: 'room',
        targetId: roomId,
        reason: body.reason.trim().length >= 3 ? body.reason.trim() : `Force stop room (${body.reason})`,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractCfRay(req, deps.config.edgeOriginSecret),
        metadata: { source: 'legacy_rooms_admin_stop' },
      }).catch((err) => logger.warn('legacy_admin_audit_mirror_failed', { err: String(err) }));
      res.json(result);
    }),
  );

  router.post(
    '/rooms/:id/kick',
    auth,
    h(async (req, res) => {
      const body = parse(kickSchema, bodyOf(req));
      res.json(
        await kickFromRoom(deps.db, currentUser(req), param(req, 'id'), {
          userId: body.userId,
          ban: body.ban ?? false,
          reason: body.reason ?? null,
        }),
      );
    }),
  );

  router.post(
    '/rooms/:id/mute-user',
    auth,
    h(async (req, res) => {
      const body = parse(muteSchema, bodyOf(req));
      res.json(await muteUserInRoom(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  // Room managers (DJ only, max 3 per room).
  router.post(
    '/rooms/:id/managers/:userId',
    auth,
    h(async (req, res) => {
      res.json(await addRoomManager(deps.db, currentUser(req), param(req, 'id'), param(req, 'userId')));
    }),
  );

  router.delete(
    '/rooms/:id/managers/:userId',
    auth,
    h(async (req, res) => {
      res.json(await removeRoomManager(deps.db, currentUser(req), param(req, 'id'), param(req, 'userId')));
    }),
  );

  // Admin/DJ only. Ordinary viewers get 403 from the service.
  router.patch(
    '/rooms/:id/notice',
    auth,
    h(async (req, res) => {
      const body = parse(noticeSchema, bodyOf(req));
      res.json(await setRoomJoinNotice(deps.db, currentUser(req), param(req, 'id'), body.announceJoin));
    }),
  );

  // DJ only: update live room 2:3 coverUrl and/or display coverScale (0.65..1.0).
  router.patch(
    '/rooms/:id/cover',
    auth,
    h(async (req, res) => {
      const body = parse(updateCoverSchema, bodyOf(req));
      res.json(
        await updateRoomCover(
          deps.db,
          currentUser(req),
          param(req, 'id'),
          { coverUrl: body.coverUrl, coverScale: body.coverScale },
          deps.config,
        ),
      );
    }),
  );

  router.get(
    '/rooms/:id/messages',
    auth,
    h(async (req, res) => {
      res.json(await getMessages(deps.db, param(req, 'id'), queryOf(req), currentUser(req).id));
    }),
  );

  router.post(
    '/rooms/:id/hearts',
    auth,
    h(async (req, res) => {
      const body = parse(heartsSchema, bodyOf(req));
      res.json(await sendHearts(deps.db, currentUser(req), param(req, 'id'), body.count));
    }),
  );

  router.get(
    '/rooms/:id/viewers',
    auth,
    h(async (req, res) => {
      res.json(await getViewers(deps.db, param(req, 'id'), currentUser(req).id));
    }),
  );

  return router;
}
