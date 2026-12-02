/**
 * DNK Radio v6.0 Super-App Mobile REST Routes (`/api/v1/v6/*`)
 */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { requireAuth } from '../middleware/auth.ts';
import {
  claimDailyFirstRoomExp,
  computeCrownTierFromExp,
  createMoment24h,
  createTeam,
  getVoiceTagTallies,
  IAP_PACKAGES_V6,
  joinTeam,
  listFanboardMessages,
  listFollowingLiveRooms,
  listMutualFollowMoments24h,
  listTeams,
  listUserCasts,
  pokeOfflineDj,
  postFanboardMessage,
  requestStarCashout,
  requestVietnamPhoneOtp,
  saveRoomCastReplay,
  sendRoomImageComment,
  sendVapPagGiftAtomic,
  submitDjKyc18Plus,
  VAP_PAG_SIGNATURE_GIFTS,
  verifyIapAndCreditDiamonds,
  verifyVietnamPhoneOtp,
  VOICE_TAGS_14,
  voteVoiceTag,
} from '../services/v6SuperApp.ts';
import { emitRoom } from '../realtime/broadcast.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

const phoneOtpReqSchema = z.object({
  phone: z.string().min(9).max(20),
  birthYear: z.number().int().min(1930).max(2026).optional(),
  guardianPhone: z.string().min(9).max(20).optional(),
});

const phoneOtpVerifySchema = z.object({
  challengeId: z.string().min(8),
  code: z.string().length(6),
});

const iapVerifySchema = z.object({
  store: z.enum(['apple_app_store', 'google_play']),
  productId: z.string().min(3),
  transactionId: z.string().min(4),
  idempotencyKey: z.string().min(8).max(120),
  attestationToken: z.string().min(12),
  smallBusiness15Pct: z.boolean().optional(),
});

const vapGiftSendSchema = z.object({
  roomId: z.string().min(1),
  receiverId: z.string().min(1),
  giftCode: z.string().min(2),
  count: z.number().int().min(1).max(99).default(1),
  idempotencyKey: z.string().min(8).max(120),
});

const kycSchema = z.object({
  fullName: z.string().min(3).max(120),
  birthYear: z.number().int().min(1930).max(2026),
  citizenIdNumber: z.string().length(12),
});

const cashoutSchema = z.object({
  starsToCashout: z.number().int().min(20_000),
  bankCode: z.string().min(2).max(20),
  bankAccountNumber: z.string().min(6).max(30),
  accountHolderName: z.string().min(3).max(120),
  idempotencyKey: z.string().min(8).max(120),
});

const momentCreateSchema = z.object({
  mediaUrl: z.string().url(),
  r2ObjectKey: z.string().optional(),
  mediaType: z.enum(['webp', 'voice']).optional(),
  durationMs: z.number().int().min(0).max(60_000).optional(),
  caption: z.string().max(280).optional(),
});

const teamCreateSchema = z.object({
  code: z.string().min(2).max(8),
  name: z.string().min(2).max(60),
  badgeLabel: z.string().min(1).max(10),
});

const voiceVoteSchema = z.object({
  voiceTag: z.enum(VOICE_TAGS_14),
});

const fanboardSchema = z.object({
  content: z.string().min(1).max(500),
});

const castSaveSchema = z.object({
  title: z.string().min(2).max(120),
  summaryAi: z.string().max(300).optional(),
  audioUrl: z.string().url(),
  audioR2Key: z.string().optional(),
  durationMs: z.number().int().min(1000),
});

const roomImageCommentSchema = z.object({
  webpUrl: z.string().url(),
  byteSize: z.number().int().min(1).max(250_000),
  caption: z.string().max(120).optional(),
  simulatedNsfwScore: z.number().min(0).max(1).optional(),
});

export function createV6SuperAppRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

  // Public catalogs
  router.get('/v6/gifts/vap-pag-catalog', (_req, res) => {
    res.json({ items: VAP_PAG_SIGNATURE_GIFTS });
  });

  router.get('/v6/wallet/iap-packages', (_req, res) => {
    res.json({ items: IAP_PACKAGES_V6, starCashoutRateVnd: 50, minCashoutStars: 20_000 });
  });

  // Decree 147 Phone OTP
  router.post(
    '/v6/auth/phone-otp/request',
    auth,
    h(async (req, res) => {
      const body = parse(phoneOtpReqSchema, bodyOf(req));
      res.json(await requestVietnamPhoneOtp(deps.db, deps.config, currentUser(req), body));
    }),
  );

  router.post(
    '/v6/auth/phone-otp/verify',
    auth,
    h(async (req, res) => {
      const body = parse(phoneOtpVerifySchema, bodyOf(req));
      res.json(await verifyVietnamPhoneOtp(deps.db, currentUser(req), body));
    }),
  );

  // Dual-Ledger Economy: IAP, VAP/PAG Gift (+5% Team Bonus), KYC 18+ & Star Cashout
  router.post(
    '/v6/wallet/iap/verify',
    auth,
    h(async (req, res) => {
      const body = parse(iapVerifySchema, bodyOf(req));
      res.json(await verifyIapAndCreditDiamonds(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/v6/gifts/vap-pag/send',
    auth,
    h(async (req, res) => {
      const body = parse(vapGiftSendSchema, bodyOf(req));
      res.json(await sendVapPagGiftAtomic(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/v6/wallet/kyc/submit',
    auth,
    h(async (req, res) => {
      const body = parse(kycSchema, bodyOf(req));
      res.json(await submitDjKyc18Plus(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/v6/wallet/stars/cashout',
    auth,
    h(async (req, res) => {
      const body = parse(cashoutSchema, bodyOf(req));
      res.json(await requestStarCashout(deps.db, currentUser(req), body));
    }),
  );

  router.get(
    '/v6/wallet/dual-ledger',
    auth,
    h(async (req, res) => {
      const u = currentUser(req);
      const row = await deps.db.one<{
        diamonds: number;
        stars: number;
        kyc_status: string;
        age_18_verified: number;
        phone_verified_at: number | null;
      }>('SELECT diamonds, stars, kyc_status, age_18_verified, phone_verified_at FROM users WHERE id = ?', [u.id]);
      const cashouts = await deps.db.all(
        'SELECT id, stars_debited AS starsDebited, payout_vnd AS payoutVnd, status, created_at AS createdAt FROM cashout_requests WHERE user_id = ? ORDER BY created_at DESC LIMIT 20',
        [u.id],
      );
      res.json({
        diamonds: Number(row?.diamonds ?? 0),
        stars: Number(row?.stars ?? 0),
        estimatedVnd: Number(row?.stars ?? 0) * 50,
        kycStatus: row?.kyc_status ?? 'unverified',
        age18Verified: Number(row?.age_18_verified ?? 0) === 1,
        phoneVerified: Boolean(row?.phone_verified_at),
        cashouts,
      });
    }),
  );

  // Khoanh Khac Tha Troi 24h (Mutual-Follow Only)
  router.post(
    '/v6/moments-24h',
    auth,
    h(async (req, res) => {
      const body = parse(momentCreateSchema, bodyOf(req));
      res.status(201).json(await createMoment24h(deps.db, currentUser(req), body));
    }),
  );

  router.get(
    '/v6/moments-24h/feed',
    auth,
    h(async (req, res) => {
      res.json(await listMutualFollowMoments24h(deps.db, currentUser(req).id));
    }),
  );

  // Following Bar Live-Dot Direct Room Discovery
  router.get(
    '/v6/presence/following-live',
    auth,
    h(async (req, res) => {
      res.json(await listFollowingLiveRooms(deps.db, currentUser(req).id));
    }),
  );

  // Teams (Gia Toc), Voice Tags, Fanboard, Poke DJ, Daily EXP & Saved Casts
  router.get(
    '/v6/me/compliance',
    auth,
    h(async (req, res) => {
      const u = currentUser(req);
      const row = await deps.db.one<{
        phone_e164: string | null;
        phone_verified_at: number | null;
        is_minor_under_16: number;
        guardian_verified_at: number | null;
        team_id: string | null;
        xp: number;
        stars: number;
      }>(
        'SELECT phone_e164, phone_verified_at, is_minor_under_16, guardian_verified_at, team_id, xp, stars FROM users WHERE id = ?',
        [u.id],
      );
      const rank = computeCrownTierFromExp(Number(row?.xp ?? 0));
      res.json({
        phoneE164: row?.phone_e164 ?? null,
        phoneVerified: Boolean(row?.phone_verified_at),
        isMinorUnder16: Number(row?.is_minor_under_16 ?? 0) === 1,
        guardianVerified: Boolean(row?.guardian_verified_at),
        teamId: row?.team_id ?? null,
        expPoints: Number(row?.xp ?? 0),
        stars: Number(row?.stars ?? 0),
        ...rank,
      });
    }),
  );

  router.get(
    '/v6/teams',
    auth,
    h(async (req, res) => {
      res.json(await listTeams(deps.db, currentUser(req).id));
    }),
  );

  router.post(
    '/v6/teams',
    auth,
    h(async (req, res) => {
      const body = parse(teamCreateSchema, bodyOf(req));
      res.status(201).json(await createTeam(deps.db, currentUser(req), body));
    }),
  );

  router.post(
    '/v6/teams/:id/join',
    auth,
    h(async (req, res) => {
      res.json(await joinTeam(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.get(
    '/v6/users/:id/voice-tags',
    h(async (req, res) => {
      res.json(await getVoiceTagTallies(deps.db, param(req, 'id')));
    }),
  );

  router.get(
    '/v6/users/:id/casts',
    h(async (req, res) => {
      res.json(await listUserCasts(deps.db, param(req, 'id')));
    }),
  );

  router.post(
    '/v6/rooms/:id/soundboard',
    auth,
    h(async (req, res) => {
      const schema = z.object({ fxCode: z.string().min(2).max(40) });
      const body = parse(schema, bodyOf(req));
      const u = currentUser(req);
      emitRoom(param(req, 'id'), 'soundboard:fx', { fxCode: body.fxCode, djId: u.id });
      res.json({ ok: true, fxCode: body.fxCode });
    }),
  );

  router.post(
    '/v6/rooms/:id/minigame/word-chain',
    auth,
    h(async (req, res) => {
      const schema = z.object({ phrase: z.string().min(3).max(60) });
      const body = parse(schema, bodyOf(req));
      const u = currentUser(req);
      const words = body.phrase.trim().split(/\s+/);
      if (words.length !== 2) {
        res.status(400).json({ error: { code: 'VALIDATION', message: 'Cụm từ nối chữ phải gồm đúng 2 tiếng' } });
        return;
      }
      const payload = {
        phrase: body.phrase.trim(),
        userId: u.id,
        displayName: u.display_name,
        ts: Date.now(),
      };
      emitRoom(param(req, 'id'), 'minigame:word_chain', payload);
      res.json(payload);
    }),
  );

  router.post(
    '/v6/users/:id/voice-tags/vote',
    auth,
    h(async (req, res) => {
      const body = parse(voiceVoteSchema, bodyOf(req));
      res.json(await voteVoiceTag(deps.db, currentUser(req), param(req, 'id'), body.voiceTag));
    }),
  );

  router.get(
    '/v6/users/:id/fanboard',
    h(async (req, res) => {
      res.json(await listFanboardMessages(deps.db, param(req, 'id')));
    }),
  );

  router.post(
    '/v6/users/:id/fanboard',
    auth,
    h(async (req, res) => {
      const body = parse(fanboardSchema, bodyOf(req));
      res.status(201).json(await postFanboardMessage(deps.db, currentUser(req), param(req, 'id'), body.content));
    }),
  );

  router.post(
    '/v6/users/:id/poke',
    auth,
    h(async (req, res) => {
      res.json(await pokeOfflineDj(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/v6/gamification/daily-room-checkin',
    auth,
    h(async (req, res) => {
      res.json(await claimDailyFirstRoomExp(deps.db, currentUser(req)));
    }),
  );

  router.post(
    '/v6/rooms/:id/casts',
    auth,
    h(async (req, res) => {
      const body = parse(castSaveSchema, bodyOf(req));
      res.status(201).json(await saveRoomCastReplay(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.post(
    '/v6/rooms/:id/image-comment',
    auth,
    h(async (req, res) => {
      const body = parse(roomImageCommentSchema, bodyOf(req));
      res.status(201).json(await sendRoomImageComment(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  return router;
}
