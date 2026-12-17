/**
 * DNK Radio v6.0 Super-App Mobile REST Routes (`/api/v1/v6/*`)
 */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser, currentUserOrNull } from '../lib/http.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import { parse } from '../lib/validate.ts';
import { optionalAuth, requireAuth } from '../middleware/auth.ts';
import { createScopedRateLimit, createUserOtpRateLimit, createUserOtpVerifyRateLimit } from '../middleware/rateLimit.ts';
import { assertCanViewProfile } from '../services/privacy.ts';
import {
  claimDailyFirstRoomExp,
  computeCrownTierFromExp,
  createMoment24h,
  createTeam,
  deleteTeam,
  FAMILY_EMBLEM_IDS,
  getTeamDetail,
  getVoiceTagTallies,
  IAP_PACKAGES_V6,
  inviteToTeam,
  joinTeam,
  kickTeamMember,
  leaveTeam,
  listFanboardMessages,
  listFollowingLiveRooms,
  listMutualFollowMoments24h,
  listMyTeamInvites,
  listTeamMessages,
  listTeams,
  listUserCasts,
  pokeOfflineDj,
  postFanboardMessage,
  requestStarCashout,
  requestVietnamPhoneOtp,
  respondToTeamInvite,
  saveRoomCastReplay,
  sendRoomImageComment,
  sendTeamMessage,
  sendVapPagGiftAtomic,
  setTeamMemberRole,
  submitDjKyc18Plus,
  updateTeamInfo,
  VAP_PAG_SIGNATURE_GIFTS,
  verifyIapAndCreditDiamonds,
  verifyVietnamPhoneOtp,
  VOICE_TAGS_14,
  voteVoiceTag,
} from '../services/v6SuperApp.ts';
import { emitRoom, enqueueRoomPriority } from '../realtime/broadcast.ts';
import { presence } from '../realtime/presence.ts';
import { forbidden, rateLimited } from '../lib/errors.ts';
import { assertRoomLive, getRoomRowOrThrow, isRoomManager } from '../services/rooms.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

interface WordChainBucket {
  tokens: number;
  at: number;
}
const WORD_CHAIN_BURST = 5;
const WORD_CHAIN_REFILL_PER_SEC = 0.5;
const wordChainBuckets = new Map<string, WordChainBucket>();

function consumeWordChainToken(roomId: string, userId: string): { allowed: boolean; retryAfterSec: number } {
  const key = `${roomId}\u0000${userId}`;
  const now = Date.now();
  const bucket = wordChainBuckets.get(key) ?? { tokens: WORD_CHAIN_BURST, at: now };
  const elapsedSec = Math.max(0, (now - bucket.at) / 1000);
  bucket.at = now;
  bucket.tokens = Math.min(WORD_CHAIN_BURST, bucket.tokens + elapsedSec * WORD_CHAIN_REFILL_PER_SEC);
  if (bucket.tokens < 1) {
    wordChainBuckets.set(key, bucket);
    return { allowed: false, retryAfterSec: Math.max(1, Math.ceil((1 - bucket.tokens) / WORD_CHAIN_REFILL_PER_SEC)) };
  }
  bucket.tokens -= 1;
  wordChainBuckets.set(key, bucket);
  if (wordChainBuckets.size > 10_000) wordChainBuckets.clear();
  return { allowed: true, retryAfterSec: 0 };
}

const phoneOtpReqSchema = z.object({
  phone: z.string().min(9).max(20),
  birthYear: z.number().int().min(1930).max(2026).optional(),
  guardianPhone: z.string().min(9).max(20).optional(),
});

const phoneOtpVerifySchema = z.object({
  challengeId: z.string().min(8),
  code: z.string().length(6),
});

function makeSafeMediaUrlSchema(ownOrigin?: string) {
  return z
    .string()
    .min(4)
    .max(2048)
    .refine(
      (val) => isSafeMediaUrlString(val, { allowRelativeUploads: true, allowHttpInDev: false, ownOrigin }),
      'Chỉ chấp nhận URL media https:// công khai hợp lệ hoặc đường dẫn /uploads/ hợp lệ',
    );
}

const iapVerifySchema = z.object({
  store: z.enum(['apple_app_store', 'google_play']),
  productId: z.string().min(3).max(120),
  transactionId: z.string().min(4).max(200),
  idempotencyKey: z.string().min(8).max(120),
  attestationToken: z.string().min(12).max(4096),
  receiptData: z.string().min(16).max(65_536).optional(),
  purchaseToken: z.string().min(16).max(4096).optional(),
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

const teamCreateSchema = z.object({
  name: z.string().trim().min(2).max(48),
  emblemId: z.enum(FAMILY_EMBLEM_IDS).optional(),
  motto: z.string().max(200).optional(),
  // Optional legacy fields retained for backward compatibility with older tests/clients
  code: z.string().min(2).max(8).optional(),
  badgeLabel: z.string().min(1).max(10).optional(),
});

const teamUpdateSchema = z.object({
  name: z.string().trim().min(2).max(48).optional(),
  emblemId: z.enum(FAMILY_EMBLEM_IDS).optional(),
  motto: z.string().max(200).optional(),
});

const teamRoleSchema = z.object({
  role: z.enum(['manager', 'member']),
});

const teamInviteSchema = z
  .object({
    userId: z.string().min(1).max(64).optional(),
    username: z.string().min(1).max(64).optional(),
  })
  .refine((v) => Boolean(v.userId || v.username), 'Cần cung cấp userId hoặc username để mời');

const teamInviteRespondSchema = z.object({
  action: z.enum(['accept', 'decline']),
});

const teamMessageSchema = z.object({
  content: z.string().trim().min(1).max(1000),
});

const voiceVoteSchema = z.object({
  voiceTag: z.enum(VOICE_TAGS_14),
});

const fanboardSchema = z.object({
  content: z.string().min(1).max(500),
});

export function createV6SuperAppRouter(deps: RouteDeps): Router {
  const zSafeMediaUrl = makeSafeMediaUrlSchema(deps.config.publicBaseUrl);
  const momentCreateSchema = z.object({
    mediaUrl: zSafeMediaUrl,
    r2ObjectKey: z.string().max(300).optional(),
    mediaType: z.enum(['webp', 'image', 'voice']).optional(),
    durationMs: z.number().int().min(0).max(60_000).optional(),
    caption: z.string().max(280).optional(),
  });
  const castSaveSchema = z.object({
    title: z.string().min(2).max(120),
    summaryAi: z.string().max(300).optional(),
    audioUrl: zSafeMediaUrl,
    audioR2Key: z.string().max(300).optional(),
    durationMs: z.number().int().min(1000),
  });
  const roomImageCommentSchema = z.object({
    webpUrl: zSafeMediaUrl,
    byteSize: z.number().int().min(1).max(6 * 1024 * 1024),
    caption: z.string().max(120).optional(),
    simulatedNsfwScore: z.number().min(0).max(1).optional(),
  });
  const router = Router();
  const auth = requireAuth(deps.db);
  const maybeAuth = optionalAuth(deps.db);
  const phoneOtpLimit = createUserOtpRateLimit(deps.config);
  const phoneOtpVerifyLimit = createUserOtpVerifyRateLimit(deps.config);
  const iapLimit = createScopedRateLimit(deps.config, { rpm: 15, scope: 'v6_iap_verify' });
  const kycLimit = createScopedRateLimit(deps.config, { rpm: 10, scope: 'v6_kyc_submit' });
  const starCashoutLimit = createScopedRateLimit(deps.config, { rpm: 10, scope: 'v6_star_cashout' });
  const imgCommentLimit = createScopedRateLimit(deps.config, { rpm: 20, scope: 'v6_room_image_comment' });
  const teamChatLimit = createScopedRateLimit(deps.config, { rpm: 60, scope: 'v6_team_chat' });
  const teamInviteLimit = createScopedRateLimit(deps.config, { rpm: 25, scope: 'v6_team_invite' });

  // Public catalogs
  router.get('/v6/gifts/vap-pag-catalog', (_req, res) => {
    res.json({ items: VAP_PAG_SIGNATURE_GIFTS });
  });

  router.get('/v6/wallet/iap-packages', (_req, res) => {
    res.json({ items: IAP_PACKAGES_V6, starCashoutRateVnd: 50, minCashoutStars: 20_000 });
  });

  // Decree 147 Phone OTP (rate-limited per verified account + IP ceiling against SMS bombing & brute-force)
  router.post(
    '/v6/auth/phone-otp/request',
    auth,
    phoneOtpLimit,
    h(async (req, res) => {
      const body = parse(phoneOtpReqSchema, bodyOf(req));
      res.json(await requestVietnamPhoneOtp(deps.db, deps.config, currentUser(req), body));
    }),
  );

  router.post(
    '/v6/auth/phone-otp/verify',
    auth,
    phoneOtpVerifyLimit,
    h(async (req, res) => {
      const body = parse(phoneOtpVerifySchema, bodyOf(req));
      res.json(await verifyVietnamPhoneOtp(deps.db, currentUser(req), body));
    }),
  );

  // Dual-Ledger Economy: IAP, VAP/PAG Gift (+5% Team Bonus), KYC 18+ & Star Cashout
  router.post(
    '/v6/wallet/iap/verify',
    auth,
    iapLimit,
    h(async (req, res) => {
      const body = parse(iapVerifySchema, bodyOf(req));
      res.json(await verifyIapAndCreditDiamonds(deps.db, currentUser(req), body, deps.config));
    }),
  );

  router.post(
    '/v6/gifts/vap-pag/send',
    auth,
    h(async (req, res) => {
      const body = parse(vapGiftSendSchema, bodyOf(req));
      res.json(await sendVapPagGiftAtomic(deps.db, currentUser(req), body, deps.config));
    }),
  );

  router.post(
    '/v6/wallet/kyc/submit',
    auth,
    kycLimit,
    h(async (req, res) => {
      const body = parse(kycSchema, bodyOf(req));
      res.json(await submitDjKyc18Plus(deps.db, currentUser(req), body, deps.config));
    }),
  );

  router.post(
    '/v6/wallet/stars/cashout',
    auth,
    starCashoutLimit,
    h(async (req, res) => {
      const body = parse(cashoutSchema, bodyOf(req));
      res.json(await requestStarCashout(deps.db, currentUser(req), body, deps.config));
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
      res.status(201).json(await createMoment24h(deps.db, currentUser(req), body, deps.config));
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
      res.json(await listTeams(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.post(
    '/v6/teams',
    auth,
    h(async (req, res) => {
      const body = parse(teamCreateSchema, bodyOf(req));
      res.status(201).json(await createTeam(deps.db, currentUser(req), body, deps.config));
    }),
  );

  // Literal invite paths MUST come before `/v6/teams/:id`
  router.get(
    '/v6/teams/invites/mine',
    auth,
    h(async (req, res) => {
      res.json(await listMyTeamInvites(deps.db, currentUser(req).id));
    }),
  );

  router.post(
    '/v6/teams/invites/:inviteId/respond',
    auth,
    h(async (req, res) => {
      const body = parse(teamInviteRespondSchema, bodyOf(req));
      res.json(await respondToTeamInvite(deps.db, currentUser(req), param(req, 'inviteId'), body.action));
    }),
  );

  router.get(
    '/v6/teams/:id',
    auth,
    h(async (req, res) => {
      const u = currentUser(req);
      res.json(await getTeamDetail(deps.db, u.id, param(req, 'id'), u.role));
    }),
  );

  router.patch(
    '/v6/teams/:id',
    auth,
    h(async (req, res) => {
      const body = parse(teamUpdateSchema, bodyOf(req));
      res.json(await updateTeamInfo(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.delete(
    '/v6/teams/:id',
    auth,
    h(async (req, res) => {
      res.json(await deleteTeam(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/v6/teams/:id/join',
    auth,
    h(async (req, res) => {
      res.json(await joinTeam(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/v6/teams/:id/leave',
    auth,
    h(async (req, res) => {
      res.json(await leaveTeam(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/v6/teams/:id/members/:userId/role',
    auth,
    h(async (req, res) => {
      const body = parse(teamRoleSchema, bodyOf(req));
      res.json(
        await setTeamMemberRole(deps.db, currentUser(req), param(req, 'id'), param(req, 'userId'), body.role),
      );
    }),
  );

  router.delete(
    '/v6/teams/:id/members/:userId',
    auth,
    h(async (req, res) => {
      res.json(await kickTeamMember(deps.db, currentUser(req), param(req, 'id'), param(req, 'userId')));
    }),
  );

  router.post(
    '/v6/teams/:id/invites',
    auth,
    teamInviteLimit,
    h(async (req, res) => {
      const body = parse(teamInviteSchema, bodyOf(req));
      res.status(201).json(await inviteToTeam(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.get(
    '/v6/teams/:id/messages',
    auth,
    h(async (req, res) => {
      res.json(await listTeamMessages(deps.db, currentUser(req).id, param(req, 'id'), queryOf(req)));
    }),
  );

  router.post(
    '/v6/teams/:id/messages',
    auth,
    teamChatLimit,
    h(async (req, res) => {
      const body = parse(teamMessageSchema, bodyOf(req));
      res.status(201).json(await sendTeamMessage(deps.db, currentUser(req), param(req, 'id'), body.content));
    }),
  );

  router.get(
    '/v6/users/:id/voice-tags',
    maybeAuth,
    h(async (req, res) => {
      const targetId = param(req, 'id');
      const viewer = currentUserOrNull(req);
      await assertCanViewProfile(deps.db, viewer ? { id: viewer.id, role: viewer.role } : { id: '', role: 'guest' }, targetId);
      res.json(await getVoiceTagTallies(deps.db, targetId));
    }),
  );

  router.get(
    '/v6/users/:id/casts',
    maybeAuth,
    h(async (req, res) => {
      const targetId = param(req, 'id');
      const viewer = currentUserOrNull(req);
      await assertCanViewProfile(deps.db, viewer ? { id: viewer.id, role: viewer.role } : { id: '', role: 'guest' }, targetId);
      res.json(await listUserCasts(deps.db, targetId));
    }),
  );

  router.post(
    '/v6/rooms/:id/soundboard',
    auth,
    h(async (req, res) => {
      const schema = z.object({
        fxCode: z
          .string()
          .trim()
          .regex(/^[a-zA-Z0-9_-]{2,40}$/, 'Mã hiệu ứng không hợp lệ'),
      });
      const body = parse(schema, bodyOf(req));
      const u = currentUser(req);
      const roomId = param(req, 'id');
      const room = await getRoomRowOrThrow(deps.db, roomId);
      assertRoomLive(room);
      const banned = await deps.db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [
        roomId,
        u.id,
      ]);
      if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');

      const isHost = room.dj_id === u.id;
      const isMgr = isHost ? false : await isRoomManager(deps.db, roomId, u.id);
      const isSeated =
        isHost || isMgr
          ? false
          : Boolean(
              await deps.db.one(
                "SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
                [roomId, u.id],
              ),
            );
      if (!isHost && !isMgr && !isSeated) {
        throw forbidden('Chỉ DJ, quản trị phòng hoặc khách đang ngồi ghế mới được phát hiệu ứng Soundboard');
      }

      const payload = { roomId, fxCode: body.fxCode, djId: u.id };
      emitRoom(roomId, 'soundboard:fx', payload);
      enqueueRoomPriority(roomId, 'soundboard:fx', payload);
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
      const roomId = param(req, 'id');
      const room = await getRoomRowOrThrow(deps.db, roomId);
      assertRoomLive(room);
      const banned = await deps.db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [
        roomId,
        u.id,
      ]);
      if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');

      const isHost = room.dj_id === u.id;
      const isMgr = isHost ? false : await isRoomManager(deps.db, roomId, u.id);
      const isSeated =
        isHost || isMgr
          ? false
          : Boolean(
              await deps.db.one(
                "SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
                [roomId, u.id],
              ),
            );
      const isPresent = isHost || isMgr || isSeated || presence.isPresent(roomId, u.id);
      if (!isPresent) {
        throw forbidden('Bạn cần vào phòng trước khi tham gia trò chơi Nối từ');
      }

      const cleanPhrase = body.phrase
        .replace(/<[^>]*>/g, '')
        .replace(/[\u0000-\u001F\u007F\u200E\u200F\u202A-\u202E\u2066-\u2069<>]/g, '')
        .trim();
      const words = cleanPhrase.split(/\s+/).filter(Boolean);
      if (words.length !== 2) {
        res.status(400).json({ error: { code: 'VALIDATION', message: 'Cụm từ nối chữ phải gồm đúng 2 tiếng' } });
        return;
      }

      const rate = consumeWordChainToken(roomId, u.id);
      if (!rate.allowed) {
        throw rateLimited(rate.retryAfterSec);
      }

      presence.touch(roomId, u.id);
      const payload = {
        roomId,
        phrase: words.join(' '),
        userId: u.id,
        displayName: u.display_name,
        ts: Date.now(),
      };
      emitRoom(roomId, 'minigame:word_chain', payload);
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
    maybeAuth,
    h(async (req, res) => {
      const targetId = param(req, 'id');
      const viewer = currentUserOrNull(req);
      await assertCanViewProfile(deps.db, viewer ? { id: viewer.id, role: viewer.role } : { id: '', role: 'guest' }, targetId);
      res.json(await listFanboardMessages(deps.db, targetId));
    }),
  );

  router.post(
    '/v6/users/:id/fanboard',
    auth,
    h(async (req, res) => {
      const body = parse(fanboardSchema, bodyOf(req));
      res.status(201).json(await postFanboardMessage(deps.db, currentUser(req), param(req, 'id'), body.content, deps.config));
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
      res.status(201).json(await saveRoomCastReplay(deps.db, currentUser(req), param(req, 'id'), body, deps.config));
    }),
  );

  router.post(
    '/v6/rooms/:id/image-comment',
    auth,
    imgCommentLimit,
    h(async (req, res) => {
      const body = parse(roomImageCommentSchema, bodyOf(req));
      res.status(201).json(await sendRoomImageComment(deps.db, currentUser(req), param(req, 'id'), body, deps.config));
    }),
  );

  return router;
}
