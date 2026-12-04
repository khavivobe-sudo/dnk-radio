/** Seat routes (contract §2.5). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse, zUuid } from '../lib/validate.ts';
import {
  acceptSeat,
  heartbeatSeat,
  inviteSeat,
  leaveSeat,
  removeSeat,
  requestSeat,
  setSeatHostMute,
  setSeatLock,
  setSeatMic,
} from '../services/seats.ts';
import { requireAuth } from '../middleware/auth.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const inviteSchema = z.object({ userId: zUuid });
const acceptSchema = z.object({ userId: zUuid.nullish() }).default({});
const micSchema = z.object({ muted: z.boolean() });
const lockSchema = z.object({ locked: z.boolean() });

export function createSeatsRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

  router.post(
    '/rooms/:id/seats/:index/request',
    auth,
    h(async (req, res) => {
      res.json(await requestSeat(deps.db, param(req, 'id'), currentUser(req), param(req, 'index'), deps.config));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/invite',
    auth,
    h(async (req, res) => {
      const body = parse(inviteSchema, bodyOf(req));
      res.json(await inviteSeat(deps.db, param(req, 'id'), currentUser(req), param(req, 'index'), body.userId));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/accept',
    auth,
    h(async (req, res) => {
      const body = parse(acceptSchema, bodyOf(req));
      res.json(
        await acceptSeat(
          deps.db,
          param(req, 'id'),
          currentUser(req),
          param(req, 'index'),
          body.userId ?? null,
          deps.config,
        ),
      );
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/leave',
    auth,
    h(async (req, res) => {
      res.json(await leaveSeat(deps.db, param(req, 'id'), currentUser(req), param(req, 'index')));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/remove',
    auth,
    h(async (req, res) => {
      res.json(await removeSeat(deps.db, param(req, 'id'), currentUser(req), param(req, 'index')));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/mic',
    auth,
    h(async (req, res) => {
      const body = parse(micSchema, bodyOf(req));
      res.json(await setSeatMic(deps.db, param(req, 'id'), currentUser(req), param(req, 'index'), body.muted));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/lock',
    auth,
    h(async (req, res) => {
      const body = parse(lockSchema, bodyOf(req));
      res.json(await setSeatLock(deps.db, param(req, 'id'), currentUser(req), param(req, 'index'), body.locked));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/host-mute',
    auth,
    h(async (req, res) => {
      const body = parse(micSchema, bodyOf(req));
      res.json(await setSeatHostMute(deps.db, param(req, 'id'), currentUser(req), param(req, 'index'), body.muted));
    }),
  );

  router.post(
    '/rooms/:id/seats/:index/heartbeat',
    auth,
    h(async (req, res) => {
      res.json(await heartbeatSeat(deps.db, param(req, 'id'), currentUser(req), param(req, 'index')));
    }),
  );

  return router;
}
