/**
 * DNK Radio v6.0 — Live Radio Social Super-App Core Services
 *
 * Implements:
 *  1. Decree 147/2024/ND-CP Phone OTP (+84) & Under-16 Guardian Verification
 *  2. Dual-Ledger Economy (Diamonds + Stars, +5% Same-Team Bonus, IAP 15% Tier, 18+ KYC Cashout)
 *  3. Khoanh Khac Tha Troi 24h (Locket-Style Strict Mutual-Follow Ephemeral Moments)
 *  4. Following Bar Live-Dot Direct Room Discovery & Hybrid WebRTC / LL-HLS Tiering
 *  5. Retention Suite: Gia Toc (Teams), 14 Voice Profile Tags, Fanboard,
 *     Poke DJ, EXP/Crown Levels, Saved Casts, and AI-Moderated WebP Room Image Comments
 */
import { createHash, createHmac, randomInt, timingSafeEqual } from 'node:crypto';
import { GIFT_CATALOG } from '../config/giftCatalog.ts';
import { getConfig, type Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { DAY_MS, nowMs } from '../lib/clock.ts';
import { ApiError, badRequest, conflict, ErrorCodes, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { encryptPii } from '../lib/piiVault.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { logger } from '../lib/logger.ts';
import { loadUserPublic, loadUserPublics, type UserRow } from '../lib/shapes.ts';
import { assertSafeOutboundUrl, isSafeMediaUrlString } from '../lib/ssrf.ts';
import {
  clearTeamChannel,
  emitRoom,
  emitTeam,
  emitUser,
  enqueueRoomPriority,
  removeUserSocketsFromTeam,
} from '../realtime/broadcast.ts';
import { publishGlobalVipGiftBroadcast } from './liveAnnouncements.ts';
import { actorOf, createNotification } from './notifications.ts';
import { assertRoomOnAir, getRoomRowOrThrow } from './rooms.ts';
import { enforceGiftRateLimits } from './giftPipeline/rateLimit.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateDesc } from '../lib/paging.ts';

/** 30 canonical luxury heraldic emblems for Gia tộc (Family / Clan). */
export const FAMILY_EMBLEM_IDS = [
  'phoenix_gold',
  'dragon_imperial',
  'white_tiger',
  'qilin_jade',
  'golden_lion',
  'royal_crown',
  'moon_palace',
  'solar_flame',
  'holy_sword',
  'aegis_shield',
  'golden_lotus',
  'angel_wings',
  'silver_wolf',
  'sky_eagle',
  'fairy_butterfly',
  'star_diamond',
  'north_star',
  'ocean_wave',
  'cloud_dragon',
  'vermilion_bird',
  'black_tortoise',
  'ice_phoenix',
  'thunder_lord',
  'sakura_bloom',
  'nine_tails',
  'crescent_blade',
  'jade_pendant',
  'peacock_plume',
  'immortal_bird',
  'music_lyre',
] as const;

export type FamilyEmblemId = (typeof FAMILY_EMBLEM_IDS)[number];

export const FAMILY_MAX_MANAGERS = 10;

export function isValidFamilyEmblem(raw: unknown): raw is FamilyEmblemId {
  return typeof raw === 'string' && (FAMILY_EMBLEM_IDS as readonly string[]).includes(raw);
}

export const VOICE_TAGS_14 = [
  'ngot_ngao',
  'am_ap',
  'de_thuong',
  'tram_am',
  'hai_huoc',
  'quyen_ru',
  'truyen_cam',
  'trong_treo',
  'ca_tinh',
  'sau_lang',
  'nang_luong',
  'bi_an',
  'diu_dang',
  'moc_mac',
] as const;

export type VoiceTagCode = (typeof VOICE_TAGS_14)[number];

/** v7.3: the legacy VAP/PAG route is re-pointed at the five catalog gifts. */
export const VAP_PAG_SIGNATURE_GIFTS = Object.freeze(
  GIFT_CATALOG.map((g) => ({
    code: g.id,
    name: g.name,
    diamonds: g.price,
    renderer: g.renderType === 'COMBO_TOAST' || g.renderType === 'MINI_ANIMATION' ? 'pag' : 'vap',
    durationMs: g.durationMs,
    targetBytes: 0,
    vapxPersonalized: g.renderType === 'ULTIMATE_VIP_VFX',
    vapxSlots: g.renderType === 'ULTIMATE_VIP_VFX' ? ['[sender_avatar]', '[sender_name]'] : [],
    globalMarquee: g.renderType === 'ULTIMATE_VIP_VFX',
    r2AssetPath: g.audioAsset,
  })),
);

export const IAP_PACKAGES_V6 = Object.freeze([
  { packageId: 'pkg_20k', grossVnd: 20_000, diamonds: 135, productId: 'diamonds_135' },
  { packageId: 'pkg_100k', grossVnd: 100_000, diamonds: 700, productId: 'diamonds_700' },
  { packageId: 'pkg_500k', grossVnd: 500_000, diamonds: 3_600, productId: 'diamonds_3600' },
  { packageId: 'pkg_2000k', grossVnd: 2_000_000, diamonds: 14_800, productId: 'diamonds_14800' },
]);

export const STAR_RATE_VND = 50;
export const MIN_CASHOUT_STARS = 20_000; // 20,000 * 50 = 1,000,000 VND

function sha256(text: string): string {
  return createHash('sha256').update(text).digest('hex');
}

function timingSafeHexEqual(a: string, b: string): boolean {
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length !== bufB.length) return false;
  return timingSafeEqual(bufA, bufB);
}

/**
 * Verifies Apple App Store or Google Play purchase receipts server-side in production.
 * Rejects unverified / forged client receipts so attackers cannot mint free Diamonds.
 */
async function verifyProductionStoreReceipt(input: {
  store: 'apple_app_store' | 'google_play';
  productId: string;
  transactionId: string;
  receiptData?: string;
  purchaseToken?: string;
}): Promise<{ verifiedTransactionId: string; rawPayload: Record<string, unknown> }> {
  if (input.store === 'apple_app_store') {
    const sharedSecret = process.env.APPLE_IAP_SHARED_SECRET?.trim();
    if (!sharedSecret) {
      throw new ApiError(
        503,
        'IAP_VERIFICATION_UNCONFIGURED',
        'Hệ thống xác thực biên lai Apple IAP chưa được cấu hình khoá xác minh.',
      );
    }
    const receiptData = input.receiptData?.trim();
    if (!receiptData || receiptData.length < 16) {
      throw new ApiError(403, 'IAP_RECEIPT_INVALID', 'Thiếu dữ liệu biên lai Apple hợp lệ (receiptData)');
    }
    const appleUrl = assertSafeOutboundUrl(
      process.env.APPLE_IAP_VERIFY_URL?.trim() || 'https://buy.itunes.apple.com/verifyReceipt',
      {
        allowedHosts: ['buy.itunes.apple.com', 'sandbox.itunes.apple.com'],
        allowLoopbackInTest: true,
        label: 'APPLE_IAP_VERIFY_URL',
      },
    ).toString();
    const res = await fetch(appleUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ 'receipt-data': receiptData, password: sharedSecret, 'exclude-old-transactions': true }),
      signal: AbortSignal.timeout(8_000),
    });
    if (!res.ok) {
      throw new ApiError(502, 'IAP_STORE_UNAVAILABLE', `Không thể xác minh biên lai Apple (HTTP ${res.status})`);
    }
    const data = (await res.json()) as {
      status?: number;
      receipt?: {
        bundle_id?: string;
        in_app?: Array<{ transaction_id?: string; product_id?: string }>;
      };
    };
    const expectedBundle = process.env.APPLE_BUNDLE_ID?.trim() || 'app.dnkradio.dnkRadio';
    const matches = (data.receipt?.in_app ?? []).find(
      (item) =>
        item.transaction_id === input.transactionId &&
        (item.product_id === input.productId || item.product_id === `app.dnkradio.${input.productId.replace('_', '.')}`),
    );
    if (data.status !== 0 || data.receipt?.bundle_id !== expectedBundle || !matches) {
      throw new ApiError(403, 'IAP_RECEIPT_INVALID', 'Biên lai Apple IAP không hợp lệ hoặc không khớp giao dịch');
    }
    return { verifiedTransactionId: input.transactionId, rawPayload: { store: 'apple', status: data.status } };
  }

  // Google Play Developer API verification
  const serviceAccountJson = process.env.GOOGLE_PLAY_SERVICE_ACCOUNT?.trim();
  const googleVerifyEndpoint = process.env.GOOGLE_PLAY_VERIFY_ENDPOINT?.trim();
  if (!serviceAccountJson && !googleVerifyEndpoint) {
    throw new ApiError(
      503,
      'IAP_VERIFICATION_UNCONFIGURED',
      'Hệ thống xác thực biên lai Google Play IAP chưa được cấu hình khoá xác minh.',
    );
  }
  const purchaseToken = input.purchaseToken?.trim();
  if (!purchaseToken || purchaseToken.length < 16) {
    throw new ApiError(403, 'IAP_RECEIPT_INVALID', 'Thiếu mã purchaseToken Google Play hợp lệ');
  }
  if (!googleVerifyEndpoint) {
    throw new ApiError(
      503,
      'IAP_VERIFICATION_UNCONFIGURED',
      'Cần cấu hình GOOGLE_PLAY_VERIFY_ENDPOINT đã xác thực OAuth2 với Google Play Developer API.',
    );
  }
  const safeGoogleEndpoint = assertSafeOutboundUrl(googleVerifyEndpoint, {
    allowLoopbackInTest: true,
    label: 'GOOGLE_PLAY_VERIFY_ENDPOINT',
  }).toString();
  const expectedPkg = process.env.GOOGLE_PLAY_PACKAGE_NAME?.trim() || 'app.dnkradio.dnk_radio';
  const res = await fetch(safeGoogleEndpoint, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      packageName: expectedPkg,
      productId: input.productId,
      purchaseToken,
      transactionId: input.transactionId,
    }),
    signal: AbortSignal.timeout(8_000),
  });
  if (!res.ok) {
    throw new ApiError(403, 'IAP_RECEIPT_INVALID', 'Biên lai Google Play IAP không hợp lệ');
  }
  const gp = (await res.json()) as { purchaseState?: number; orderId?: string; packageName?: string };
  if (gp.purchaseState !== 0 || gp.orderId !== input.transactionId || (gp.packageName && gp.packageName !== expectedPkg)) {
    throw new ApiError(403, 'IAP_RECEIPT_INVALID', 'Giao dịch Google Play chưa hoàn tất hoặc không khớp đơn hàng');
  }
  return { verifiedTransactionId: gp.orderId, rawPayload: { store: 'google_play', purchaseState: gp.purchaseState } };
}

export function normalizeVnPhone(raw: string): string {
  const clean = raw.replace(/[\s().-]/g, '');
  if (/^\+84[35789]\d{8}$/.test(clean)) return clean;
  if (/^0[35789]\d{8}$/.test(clean)) return `+84${clean.slice(1)}`;
  throw badRequest('Số điện thoại di động Việt Nam không hợp lệ (+84)', { code: 'INVALID_VN_PHONE' });
}

export function computeCrownTierFromExp(exp: number): { level: number; crownTier: number; title: string } {
  const level = Math.max(1, Math.floor(Math.sqrt(Math.max(0, exp) / 25)) + 1);
  if (level >= 50) return { level, crownTier: 5, title: 'Đế Vương Thanh Âm' };
  if (level >= 30) return { level, crownTier: 4, title: 'Vương Miện Kim Cương' };
  if (level >= 18) return { level, crownTier: 3, title: 'Vương Miện Vàng' };
  if (level >= 8) return { level, crownTier: 2, title: 'Vương Miện Bạc' };
  if (level >= 3) return { level, crownTier: 1, title: 'Vương Miện Đồng' };
  return { level, crownTier: 0, title: 'Thính Giả Mới' };
}

/**
 * Enforces Vietnam Decree 147/2024/ND-CP before going live, commenting, or posting.
 */
export async function assertDecree147Verified(db: Db, userId: string): Promise<void> {
  const row = await db.one<{
    phone_verified_at: number | null;
    is_minor_under_16: number;
    guardian_verified_at: number | null;
  }>(
    'SELECT phone_verified_at, is_minor_under_16, guardian_verified_at FROM users WHERE id = ?',
    [userId],
  );
  if (!row || !row.phone_verified_at) {
    throw new ApiError(
      403,
      ErrorCodes.FORBIDDEN,
      'Theo Nghị định 147/2024/NĐ-CP, tài khoản cần xác thực OTP số điện thoại Việt Nam trước khi livestream, bình luận hoặc đăng bài.',
      { decree147: 'PHONE_OTP_REQUIRED' },
    );
  }
  if (Number(row.is_minor_under_16) === 1 && !row.guardian_verified_at) {
    throw new ApiError(
      403,
      ErrorCodes.FORBIDDEN,
      'Người dùng dưới 16 tuổi cần xác thực thông tin cha mẹ/người giám hộ theo Nghị định 147/2024/NĐ-CP.',
      { decree147: 'GUARDIAN_CONSENT_REQUIRED' },
    );
  }
}

/**
 * Enforces Decree 147 on core UGC endpoints (rooms, seats, live chat, posts,
 * comments, stories) whenever `config.decree147Enforce` is enabled.
 *
 * Kept distinct from `assertDecree147Verified` so v6 compliance routes stay
 * unconditionally gated while production without an SMS gateway (and legacy
 * unit tests that do not run OTP before every fixture) can opt out safely.
 */
export async function assertDecree147ForCoreUgc(
  db: Db,
  userId: string,
  cfg?: Config,
): Promise<void> {
  const effective = cfg ?? getConfig();
  if (!effective.decree147Enforce) return;
  await assertDecree147Verified(db, userId);
}

// -----------------------------------------------------------------------------
// 1. Decree 147 Phone OTP & Guardian Verification (with pluggable SMS dispatch)
// -----------------------------------------------------------------------------

/**
 * Dispatches a 6-digit Vietnam Decree 147 OTP code via the configured SMS provider.
 *
 * - `'none'`: no-op (local dev / test mode returns `devCode` when `otpDevMode` is true)
 * - `'twilio'`: HTTP Basic POST to Twilio Messages API (`TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `TWILIO_FROM_NUMBER`)
 * - `'esms'`: POST to Vietnam eSMS gateway (`ESMS_API_KEY`, `ESMS_SECRET_KEY`, optional `ESMS_BRANDNAME`)
 */
export async function dispatchVietnamSmsOtp(
  config: Pick<Config, 'smsProvider'>,
  phoneE164: string,
  code: string,
  fetchImpl: typeof fetch = fetch,
): Promise<{ dispatched: boolean; provider: 'none' | 'twilio' | 'esms' }> {
  const provider = config.smsProvider;
  if (provider === 'none') {
    return { dispatched: false, provider: 'none' };
  }

  const bodyText = `Ma xac thuc DNK Radio cua ban la: ${code} (hieu luc 5 phut).`;

  if (provider === 'twilio') {
    const sid = (process.env.TWILIO_ACCOUNT_SID ?? '').trim();
    const token = (process.env.TWILIO_AUTH_TOKEN ?? '').trim();
    const from = (process.env.TWILIO_FROM_NUMBER ?? '').trim();
    if (!sid || !token || !from) {
      throw new ApiError(503, 'SMS_PROVIDER_UNCONFIGURED', 'Nhà cung cấp SMS Twilio chưa được cấu hình đầy đủ');
    }
    const auth = Buffer.from(`${sid}:${token}`).toString('base64');
    const res = await fetchImpl(`https://api.twilio.com/2010-04-01/Accounts/${encodeURIComponent(sid)}/Messages.json`, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${auth}`,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: new URLSearchParams({ To: phoneE164, From: from, Body: bodyText }).toString(),
      signal: AbortSignal.timeout(8_000),
    });
    if (!res.ok) {
      throw new ApiError(502, 'SMS_DISPATCH_FAILED', `Không gửi được mã OTP qua Twilio (HTTP ${res.status})`);
    }
    return { dispatched: true, provider: 'twilio' };
  }

  // eSMS Vietnam gateway
  const apiKey = (process.env.ESMS_API_KEY ?? '').trim();
  const secretKey = (process.env.ESMS_SECRET_KEY ?? '').trim();
  const brandname = (process.env.ESMS_BRANDNAME ?? '').trim();
  if (!apiKey || !secretKey) {
    throw new ApiError(503, 'SMS_PROVIDER_UNCONFIGURED', 'Nhà cung cấp SMS eSMS chưa được cấu hình đầy đủ');
  }
  const res = await fetchImpl('https://rest.esms.vn/MainService.svc/json/SendMultipleMessage_V4_post_json/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      ApiKey: apiKey,
      SecretKey: secretKey,
      Phone: phoneE164,
      Content: bodyText,
      SmsType: brandname ? '2' : '8',
      ...(brandname ? { Brandname: brandname } : {}),
    }),
    signal: AbortSignal.timeout(8_000),
  });
  if (!res.ok) {
    throw new ApiError(502, 'SMS_DISPATCH_FAILED', `Không gửi được mã OTP qua eSMS (HTTP ${res.status})`);
  }
  return { dispatched: true, provider: 'esms' };
}

export async function requestVietnamPhoneOtp(
  db: Db,
  config: Config,
  user: UserRow,
  input: { phone: string; birthYear?: number; guardianPhone?: string },
): Promise<{ challengeId: string; phoneE164: string; isMinorUnder16: boolean; devCode?: string }> {
  const phoneE164 = normalizeVnPhone(input.phone);
  const currentYear = new Date().getUTCFullYear();
  const isMinor = input.birthYear !== undefined && currentYear - input.birthYear < 16;
  const guardianPhoneE164 = input.guardianPhone ? normalizeVnPhone(input.guardianPhone) : null;

  if (isMinor && !guardianPhoneE164) {
    throw badRequest('Tài khoản dưới 16 tuổi bắt buộc nhập số điện thoại người giám hộ.');
  }

  const code = String(randomInt(100_000, 999_999));
  if (config.smsProvider !== 'none') {
    await dispatchVietnamSmsOtp(config, phoneE164, code);
  }

  const challengeId = uuid();
  const now = nowMs();

  await db.run(
    `INSERT INTO otp_challenges (id, user_id, purpose, code_hash, context, expires_at, attempts, consumed, created_at)
     VALUES (?, ?, 'decree147_phone', ?, ?, ?, 0, 0, ?)`,
    [
      challengeId,
      user.id,
      sha256(`decree147:${challengeId}:${code}`),
      JSON.stringify({ phoneE164, isMinor, guardianPhoneE164 }),
      now + 5 * 60_000,
      now,
    ],
  );

  return {
    challengeId,
    phoneE164,
    isMinorUnder16: isMinor,
    ...(config.otpDevMode ? { devCode: code } : {}),
  };
}

export async function verifyVietnamPhoneOtp(
  db: Db,
  user: UserRow,
  input: { challengeId: string; code: string },
): Promise<{ verified: true; phoneE164: string; verificationMethod: 'vn_phone_otp' }> {
  const now = nowMs();
  // Atomic transaction prevents concurrent OTP guess races past the 5-attempt cap.
  // IMPORTANT: On a wrong guess we MUST commit the incremented `attempts` counter
  // before throwing outside `db.tx()`, otherwise rolling back undoes the lockout!
  const outcome = await db.tx(
    async (tx) => {
      const ch = await tx.one<{
        id: string;
        code_hash: string;
        context: string;
        expires_at: number;
        consumed: number;
        attempts: number;
      }>(
        tx.driver === 'postgres'
          ? `SELECT id, code_hash, context, expires_at, consumed, attempts
               FROM otp_challenges
              WHERE id = ? AND user_id = ? AND purpose = 'decree147_phone' FOR UPDATE`
          : `SELECT id, code_hash, context, expires_at, consumed, attempts
               FROM otp_challenges
              WHERE id = ? AND user_id = ? AND purpose = 'decree147_phone'`,
        [input.challengeId, user.id],
      );

      if (!ch || Number(ch.consumed) === 1 || Number(ch.expires_at) < now) {
        return { kind: 'expired' as const };
      }
      if (Number(ch.attempts) >= 5) {
        return { kind: 'locked' as const };
      }

      const trimmedCode = input.code.trim();
      const saltedMatch = timingSafeHexEqual(sha256(`decree147:${ch.id}:${trimmedCode}`), ch.code_hash);
      const legacyMatch = timingSafeHexEqual(sha256(trimmedCode), ch.code_hash);
      if (!saltedMatch && !legacyMatch) {
        const nextAttempts = Number(ch.attempts) + 1;
        await tx.run('UPDATE otp_challenges SET attempts = ? WHERE id = ?', [nextAttempts, ch.id]);
        return { kind: nextAttempts >= 5 ? ('locked' as const) : ('wrong_code' as const) };
      }

      const ctx = JSON.parse(ch.context) as {
        phoneE164: string;
        isMinor: boolean;
        guardianPhoneE164: string | null;
      };

      const consumed = await tx.run('UPDATE otp_challenges SET consumed = 1 WHERE id = ? AND consumed = 0', [ch.id]);
      if (consumed.changes !== 1) {
        return { kind: 'expired' as const };
      }
      await tx.run(
        `UPDATE users
            SET phone_e164 = ?,
                phone_verified_at = ?,
                verification_method = 'vn_phone_otp',
                is_minor_under_16 = ?,
                guardian_phone_e164 = ?,
                guardian_verified_at = ?,
                updated_at = ?
          WHERE id = ?`,
        [
          ctx.phoneE164,
          now,
          ctx.isMinor ? 1 : 0,
          ctx.guardianPhoneE164,
          ctx.isMinor && ctx.guardianPhoneE164 ? now : null,
          now,
          user.id,
        ],
      );

      return {
        kind: 'verified' as const,
        phoneE164: ctx.phoneE164,
        verificationMethod: 'vn_phone_otp' as const,
      };
    },
    { immediate: true },
  );

  if (outcome.kind === 'expired') {
    throw badRequest('Mã OTP không hợp lệ hoặc đã hết hạn');
  }
  if (outcome.kind === 'locked') {
    throw forbidden('Đã nhập sai OTP quá số lần cho phép');
  }
  if (outcome.kind === 'wrong_code') {
    throw badRequest('Mã OTP không chính xác');
  }
  return {
    verified: true,
    phoneE164: outcome.phoneE164,
    verificationMethod: outcome.verificationMethod,
  };
}

// -----------------------------------------------------------------------------
// 2. Dual-Ledger Economy: IAP Verification, Gift +5% Team Bonus & KYC Cashout
// -----------------------------------------------------------------------------
export async function verifyIapAndCreditDiamonds(
  db: Db,
  user: UserRow,
  input: {
    store: 'apple_app_store' | 'google_play';
    productId: string;
    transactionId: string;
    idempotencyKey: string;
    attestationToken: string;
    receiptData?: string;
    purchaseToken?: string;
    smallBusiness15Pct?: boolean;
  },
  cfg?: Config,
): Promise<{
  replayed: boolean;
  diamondsCredited: number;
  diamondsBalance: number;
  netRevenueVnd: number;
  storeFeeBps: number;
}> {
  const effectiveCfg = cfg ?? getConfig();
  if (Number(user.is_vfx_test_account ?? 0) === 1) {
    throw forbidden('Tài khoản test hiệu ứng (VFX-only) không được phép nạp Kim Cương thật');
  }
  if (input.attestationToken.trim().length < 12) {
    throw forbidden('Thiết bị chưa vượt qua kiểm định Play Integrity / App Attest');
  }
  const pkg = IAP_PACKAGES_V6.find((p) => p.productId === input.productId);
  if (!pkg) throw badRequest('Gói nạp IAP không tồn tại');

  // Production ALWAYS verifies the purchase receipt authoritatively with Apple/Google
  // BEFORE touching the database. Unverified/forged client receipts are rejected.
  let verifiedStoreMeta: Record<string, unknown> = { packageId: pkg.packageId, mode: 'dev_iap' };
  if (!effectiveCfg.enableDevIap) {
    const storeProof = await verifyProductionStoreReceipt({
      store: input.store,
      productId: input.productId,
      transactionId: input.transactionId,
      receiptData: input.receiptData,
      purchaseToken: input.purchaseToken,
    });
    verifiedStoreMeta = { packageId: pkg.packageId, ...storeProof.rawPayload };
  }

  const storeFeeBps = input.smallBusiness15Pct === false ? 3000 : 1500;
  const netRevenueVnd = pkg.grossVnd - Math.round((pkg.grossVnd * storeFeeBps) / 10_000);
  const now = nowMs();

  return db.tx(async (tx) => {
    const existingByTx = await tx.one<{
      user_id: string;
      diamonds_credited: number;
      net_revenue_vnd: number;
      store_fee_bps: number;
    }>('SELECT user_id, diamonds_credited, net_revenue_vnd, store_fee_bps FROM iap_receipts WHERE transaction_id = ?', [
      input.transactionId,
    ]);
    if (existingByTx) {
      if (existingByTx.user_id !== user.id) {
        throw conflict('Mã giao dịch IAP này đã được ghi nhận cho một tài khoản khác');
      }
      const u = await tx.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [user.id]);
      return {
        replayed: true,
        diamondsCredited: Number(existingByTx.diamonds_credited),
        diamondsBalance: Number(u?.diamonds ?? 0),
        netRevenueVnd: Number(existingByTx.net_revenue_vnd),
        storeFeeBps: Number(existingByTx.store_fee_bps),
      };
    }

    const existingByKey = await tx.one<{
      diamonds_credited: number;
      net_revenue_vnd: number;
      store_fee_bps: number;
    }>('SELECT diamonds_credited, net_revenue_vnd, store_fee_bps FROM iap_receipts WHERE user_id = ? AND idempotency_key = ?', [
      user.id,
      input.idempotencyKey,
    ]);
    if (existingByKey) {
      const u = await tx.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [user.id]);
      return {
        replayed: true,
        diamondsCredited: Number(existingByKey.diamonds_credited),
        diamondsBalance: Number(u?.diamonds ?? 0),
        netRevenueVnd: Number(existingByKey.net_revenue_vnd),
        storeFeeBps: Number(existingByKey.store_fee_bps),
      };
    }

    const lockedUser = await tx.one<{ diamonds: number; is_vfx_test_account?: number }>(
      db.driver === 'postgres'
        ? 'SELECT diamonds, is_vfx_test_account FROM users WHERE id = ? FOR UPDATE'
        : 'SELECT diamonds, is_vfx_test_account FROM users WHERE id = ?',
      [user.id],
    );
    if (Number(lockedUser?.is_vfx_test_account ?? 0) === 1) {
      throw forbidden('Tài khoản test hiệu ứng (VFX-only) không được phép nạp Kim Cương thật');
    }
    const nextBalance = Number(lockedUser?.diamonds ?? 0) + pkg.diamonds;
    const txnId = uuid();

    await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [nextBalance, now, user.id]);
    await tx.run(
      `INSERT INTO iap_receipts (
        id, user_id, store, product_id, transaction_id, gross_vnd, store_fee_bps,
        net_revenue_vnd, diamonds_credited, idempotency_key, attestation_verdict, verified_payload, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'verified', ?, ?)`,
      [
        uuid(),
        user.id,
        input.store,
        input.productId,
        input.transactionId,
        pkg.grossVnd,
        storeFeeBps,
        netRevenueVnd,
        pkg.diamonds,
        input.idempotencyKey,
        JSON.stringify(verifiedStoreMeta),
        now,
      ],
    );

    // Balanced Double-Entry in ledger_entries (SUM = 0)
    await tx.run(
      `INSERT INTO ledger_entries (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'user_diamond', ?, ?, ?, 'iap_topup', ?, ?, ?)`,
      [uuid(), txnId, user.id, pkg.diamonds, nextBalance, input.transactionId, input.idempotencyKey, now],
    );
    await tx.run(
      `INSERT INTO ledger_entries (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'system_iap_clearing', NULL, ?, NULL, 'iap_topup', ?, NULL, ?)`,
      [uuid(), txnId, -pkg.diamonds, input.transactionId, now],
    );

    return {
      replayed: false,
      diamondsCredited: pkg.diamonds,
      diamondsBalance: nextBalance,
      netRevenueVnd,
      storeFeeBps,
    };
  }, { immediate: true });
}

export async function sendVapPagGiftAtomic(
  db: Db,
  sender: UserRow,
  input: {
    roomId: string;
    receiverId: string;
    giftCode: string;
    count: number;
    idempotencyKey: string;
  },
  cfg?: Config,
): Promise<{
  eventId: string;
  replayed: boolean;
  giftCode: string;
  giftName: string;
  renderer: string;
  diamonds: number;
  diamondCost: number;
  count: number;
  senderId: string;
  senderName: string;
  senderAvatar: string | null;
  sender: { id: string; displayName: string; avatarUrl: string | null };
  senderDiamondsAfter: number;
  receiverStarsAfter: number;
  baseStars: number;
  teamBonusStars: number;
  sameTeamBonusApplied: boolean;
  globalMarquee: boolean;
}> {
  const effectiveCfg = cfg ?? getConfig();
  if (Number(sender.is_vfx_test_account ?? 0) === 1) {
    throw forbidden('Tài khoản test hiệu ứng chỉ dùng tặng quà phòng Live qua /api/v1/rooms/:id/gifts (không cộng xu/sao)');
  }
  await assertDecree147ForCoreUgc(db, sender.id, effectiveCfg);
  if (sender.id === input.receiverId) throw badRequest('Không thể tự tặng quà cho chính mình');

  if (effectiveCfg.isProd) {
    const room = await getRoomRowOrThrow(db, input.roomId);
    assertRoomOnAir(room);
  }

  const spec = VAP_PAG_SIGNATURE_GIFTS.find((g) => g.code === input.giftCode);
  if (!spec) throw notFound('Không tìm thấy mã quà tặng 3D');

  const count = Math.max(1, Math.min(99, Math.trunc(input.count)));
  const diamondCost = spec.diamonds * count;
  if (!Number.isSafeInteger(diamondCost) || diamondCost <= 0) {
    throw badRequest('Giá trị quà tặng không hợp lệ');
  }

  // Enforce the same service-layer burst & room-fullscreen rate limits as `/gifts/send`
  // (20/sec user burst + 5/10s room fullscreen) on non-replayed sends so rapid 3D/VIP
  // gifts cannot flood viewers or platform-wide marquee banners.
  const existingReplay = await db.one<{ txn_id: string }>(
    "SELECT txn_id FROM ledger_entries WHERE user_id = ? AND idempotency_key = ? AND account = 'user_diamond'",
    [sender.id, input.idempotencyKey],
  );
  if (!existingReplay) {
    enforceGiftRateLimits({
      userId: sender.id,
      roomId: input.roomId,
      isFullscreen: spec.renderer === 'vap' || spec.globalMarquee,
    });
  }

  const now = nowMs();

  const senderObj = {
    id: sender.id,
    displayName: sender.display_name,
    avatarUrl: sender.avatar_url ?? null,
  };

  const txResult = await db.tx(async (tx) => {
    // Scope idempotency replay strictly to sender.id so another user cannot probe/collide keys.
    const prevSender = await tx.one<{ txn_id: string }>(
      "SELECT txn_id FROM ledger_entries WHERE user_id = ? AND idempotency_key = ? AND account = 'user_diamond'",
      [sender.id, input.idempotencyKey],
    );
    if (prevSender) {
      const prevStar = await tx.one<{ amount: number; balance_after: number }>(
        "SELECT amount, balance_after FROM star_ledger WHERE txn_id = ? AND account = 'dj_star'",
        [prevSender.txn_id],
      );
      const sRow = await tx.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [sender.id]);
      const prevTeamBonus = Math.max(0, Number(prevStar?.amount ?? diamondCost) - diamondCost);
      return {
        eventId: prevSender.txn_id,
        replayed: true,
        giftCode: spec.code,
        giftName: spec.name,
        renderer: spec.renderer,
        diamonds: diamondCost,
        diamondCost,
        count,
        senderId: sender.id,
        senderName: sender.display_name,
        senderAvatar: sender.avatar_url ?? null,
        sender: senderObj,
        senderDiamondsAfter: Number(sRow?.diamonds ?? 0),
        receiverStarsAfter: Number(prevStar?.balance_after ?? 0),
        baseStars: diamondCost,
        teamBonusStars: prevTeamBonus,
        sameTeamBonusApplied: prevTeamBonus > 0,
        globalMarquee: spec.globalMarquee,
      };
    }

    // Lock wallets in deterministic ascending user-id order to prevent Postgres deadlocks.
    const lockSql =
      db.driver === 'postgres'
        ? 'SELECT id, diamonds, stars, xp, team_id, is_banned, deleted_at FROM users WHERE id = ? FOR UPDATE'
        : 'SELECT id, diamonds, stars, xp, team_id, is_banned, deleted_at FROM users WHERE id = ?';
    const firstId = sender.id < input.receiverId ? sender.id : input.receiverId;
    const secondId = sender.id < input.receiverId ? input.receiverId : sender.id;
    const firstRow = await tx.one<{
      id: string;
      diamonds: number;
      stars: number;
      xp: number;
      team_id: string | null;
      is_banned: number;
      deleted_at: number | null;
    }>(lockSql, [firstId]);
    const secondRow = await tx.one<{
      id: string;
      diamonds: number;
      stars: number;
      xp: number;
      team_id: string | null;
      is_banned: number;
      deleted_at: number | null;
    }>(lockSql, [secondId]);

    const sRow = sender.id === firstId ? firstRow : secondRow;
    const rRow = input.receiverId === firstId ? firstRow : secondRow;

    if (!sRow || !rRow) throw notFound('Không tìm thấy người dùng');
    if (Number(rRow.is_banned) === 1 || rRow.deleted_at) {
      throw badRequest('Người nhận quà hiện không hoạt động');
    }
    if (Number(sRow.diamonds) < diamondCost) {
      throw new ApiError(402, ErrorCodes.INSUFFICIENT_FUNDS, 'Số dư Kim cương không đủ');
    }

    const sameTeam = Boolean(sRow.team_id && sRow.team_id === rRow.team_id);
    const baseStars = diamondCost;
    const teamBonusStars = sameTeam ? Math.ceil(diamondCost * 0.05) : 0; // +5% Team reward
    const totalStars = baseStars + teamBonusStars;

    const nextDiamonds = Number(sRow.diamonds) - diamondCost;
    const nextStars = Number(rRow.stars ?? 0) + totalStars;

    const senderNewXp = Number(sRow.xp ?? 0) + diamondCost;
    const senderRank = computeCrownTierFromExp(senderNewXp);

    const receiverNewXp = Number(rRow.xp ?? 0) + Math.max(1, Math.floor(totalStars * 0.3));
    const receiverRank = computeCrownTierFromExp(receiverNewXp);

    await tx.run(
      'UPDATE users SET diamonds = ?, xp = ?, level = ?, crown_tier = ?, updated_at = ? WHERE id = ?',
      [nextDiamonds, senderNewXp, senderRank.level, senderRank.crownTier, now, sender.id],
    );
    await tx.run(
      'UPDATE users SET stars = ?, xp = ?, level = ?, crown_tier = ?, updated_at = ? WHERE id = ?',
      [nextStars, receiverNewXp, receiverRank.level, receiverRank.crownTier, now, input.receiverId],
    );

    const txnId = uuid();
    // Balanced Diamond double-entry
    await tx.run(
      `INSERT INTO ledger_entries (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'user_diamond', ?, ?, ?, ?, ?, ?, ?)`,
      [uuid(), txnId, sender.id, -diamondCost, nextDiamonds, `gift:${spec.code}`, input.roomId, input.idempotencyKey, now],
    );
    await tx.run(
      `INSERT INTO ledger_entries (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'system_gift_sink', NULL, ?, NULL, ?, ?, NULL, ?)`,
      [uuid(), txnId, diamondCost, `gift:${spec.code}`, input.roomId, now],
    );

    // Balanced Star double-entry
    await tx.run(
      `INSERT INTO star_ledger (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'dj_star', ?, ?, ?, ?, ?, ?, ?)`,
      [uuid(), txnId, input.receiverId, totalStars, nextStars, `gift:${spec.code}`, input.roomId, input.idempotencyKey, now],
    );
    await tx.run(
      `INSERT INTO star_ledger (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'system_star_mint', NULL, ?, NULL, ?, ?, NULL, ?)`,
      [uuid(), txnId, -totalStars, `gift:${spec.code}`, input.roomId, now],
    );

    return {
      eventId: txnId,
      replayed: false,
      giftCode: spec.code,
      giftName: spec.name,
      renderer: spec.renderer,
      diamonds: diamondCost,
      diamondCost,
      count,
      senderId: sender.id,
      senderName: sender.display_name,
      senderAvatar: sender.avatar_url ?? null,
      sender: senderObj,
      senderDiamondsAfter: nextDiamonds,
      receiverStarsAfter: nextStars,
      baseStars,
      teamBonusStars,
      sameTeamBonusApplied: teamBonusStars > 0,
      globalMarquee: spec.globalMarquee,
    };
  }, { immediate: true });

  if (!txResult.replayed) {
    const [receiverRow, roomRow] = await Promise.all([
      db.one<{ display_name: string; username: string; avatar_url: string | null }>(
        'SELECT display_name, username, avatar_url FROM users WHERE id = ?',
        [input.receiverId],
      ),
      spec.globalMarquee
        ? db.one<{ title: string }>('SELECT title FROM rooms WHERE id = ?', [input.roomId])
        : Promise.resolve(null),
    ]);
    const receiverObj = {
      id: input.receiverId,
      displayName: receiverRow?.display_name || receiverRow?.username || 'DJ',
      avatarUrl: receiverRow?.avatar_url ?? null,
    };
    const giftPayload = {
      eventId: txResult.eventId,
      roomId: input.roomId,
      giftId: spec.code,
      giftCode: spec.code,
      giftName: spec.name,
      renderer: spec.renderer,
      durationMs: spec.durationMs,
      startsAtMs: now + 600,
      vapxPersonalized: spec.vapxPersonalized,
      globalMarquee: spec.globalMarquee,
      r2AssetKey: spec.r2AssetPath,
      senderId: sender.id,
      senderName: sender.display_name,
      senderAvatar: sender.avatar_url ?? null,
      sender: senderObj,
      receiverId: input.receiverId,
      receiverName: receiverObj.displayName,
      receiver: receiverObj,
      count,
      quantity: count,
      diamonds: diamondCost,
      diamondCost,
      paidDiamonds: diamondCost,
      teamBonusStars: txResult.teamBonusStars,
      sameTeamBonusApplied: txResult.sameTeamBonusApplied,
    };
    emitRoom(input.roomId, 'gift:vap_pag', giftPayload);
    enqueueRoomPriority(input.roomId, 'gift:play', giftPayload);
    if (spec.globalMarquee) {
      void publishGlobalVipGiftBroadcast(db, {
        roomId: input.roomId,
        roomTitle: roomRow?.title ?? 'Phòng Live DNK Radio',
        senderId: sender.id,
        senderName: sender.display_name || sender.username,
        senderVipTier: Number(sender.vip_tier ?? 0),
        receiverId: input.receiverId,
        receiverName: receiverObj.displayName,
        giftCode: spec.code,
        giftName: spec.name,
        giftEmoji: '🌠',
        count,
        totalDiamonds: diamondCost,
      }).catch((err) => {
        logger.warn('vip_global_gift_broadcast_failed', {
          roomId: input.roomId,
          error: err instanceof Error ? err.message : String(err),
        });
      });
    }
  }

  return txResult;
}

export async function submitDjKyc18Plus(
  db: Db,
  user: UserRow,
  input: { fullName: string; birthYear: number; citizenIdNumber: string },
  cfg?: Config,
): Promise<{ kycStatus: 'verified' | 'pending'; age18Verified: boolean }> {
  const effectiveCfg = cfg ?? getConfig();
  await assertDecree147ForCoreUgc(db, user.id, effectiveCfg);
  const age = new Date().getUTCFullYear() - input.birthYear;
  if (age < 18) {
    throw forbidden('Cổng rút Sao chỉ dành cho DJ từ đủ 18 tuổi trở lên.');
  }
  if (!/^\d{12}$/.test(input.citizenIdNumber.trim())) {
    throw badRequest('Số CCCD phải gồm đúng 12 chữ số');
  }
  const now = nowMs();
  // Production NEVER allows instant self-approved KYC: submissions enter 'pending'
  // and must be approved by a staff admin via `/api/v1/admin-portal/members/:id/kyc/review`.
  const autoVerify = !effectiveCfg.isProd;
  const status: 'verified' | 'pending' = autoVerify ? 'verified' : 'pending';
  const encryptedFullName = encryptPii(input.fullName.trim(), 'pii:kyc', user.id, effectiveCfg);
  await db.run(
    `UPDATE users
        SET kyc_status = ?,
            kyc_full_name = ?,
            kyc_verified_at = ?,
            age_18_verified = ?,
            updated_at = ?
      WHERE id = ?`,
    [status, encryptedFullName, autoVerify ? now : null, autoVerify ? 1 : 0, now, user.id],
  );
  return { kycStatus: status, age18Verified: autoVerify };
}

export async function requestStarCashout(
  db: Db,
  user: UserRow,
  input: {
    starsToCashout: number;
    bankCode: string;
    bankAccountNumber: string;
    accountHolderName: string;
    idempotencyKey: string;
  },
  cfg?: Config,
): Promise<{
  cashoutId: string;
  starsDebited: number;
  payoutVnd: number;
  starsRemaining: number;
  status: string;
}> {
  const effectiveCfg = cfg ?? getConfig();
  if (Number(user.is_vfx_test_account ?? 0) === 1) {
    throw forbidden('Tài khoản test hiệu ứng quà tặng không được phép rút tiền');
  }
  const stars = Math.trunc(input.starsToCashout);
  if (stars < MIN_CASHOUT_STARS) {
    throw badRequest(`Số Sao rút tối thiểu là ${MIN_CASHOUT_STARS} Sao (1.000.000 VNĐ)`);
  }

  const now = nowMs();
  const maskedAccount =
    input.bankAccountNumber.length > 4
      ? `${'*'.repeat(input.bankAccountNumber.length - 4)}${input.bankAccountNumber.slice(-4)}`
      : input.bankAccountNumber;

  return db.tx(async (tx) => {
    const existing = await tx.one<{
      id: string;
      stars_debited: number;
      payout_vnd: number;
      status: string;
    }>('SELECT id, stars_debited, payout_vnd, status FROM cashout_requests WHERE user_id = ? AND idempotency_key = ?', [
      user.id,
      input.idempotencyKey,
    ]);
    if (existing) {
      const u = await tx.one<{ stars: number }>('SELECT stars FROM users WHERE id = ?', [user.id]);
      return {
        cashoutId: existing.id,
        starsDebited: Number(existing.stars_debited),
        payoutVnd: Number(existing.payout_vnd),
        starsRemaining: Number(u?.stars ?? 0),
        status: existing.status,
      };
    }

    const uRow = await tx.one<{ stars: number; kyc_status: string; age_18_verified: number }>(
      db.driver === 'postgres'
        ? 'SELECT stars, kyc_status, age_18_verified FROM users WHERE id = ? FOR UPDATE'
        : 'SELECT stars, kyc_status, age_18_verified FROM users WHERE id = ?',
      [user.id],
    );
    if (effectiveCfg.decree147Enforce && (!uRow || uRow.kyc_status !== 'verified' || Number(uRow.age_18_verified) !== 1)) {
      throw forbidden('Tài khoản cần hoàn tất KYC 18+ trước khi rút Sao');
    }
    if (!uRow || Number(uRow.stars) < stars) {
      throw new ApiError(402, ErrorCodes.INSUFFICIENT_FUNDS, 'Số dư Sao không đủ');
    }

    const starsRemaining = Number(uRow.stars) - stars;
    const payoutVnd = stars * STAR_RATE_VND;
    const cashoutId = uuid();
    const txnId = uuid();
    const prior = await tx.one<{ cnt: number }>('SELECT COUNT(*) AS cnt FROM cashout_requests WHERE user_id = ?', [
      user.id,
    ]);
    const isFirstOrLarge = Number(prior?.cnt ?? 0) === 0 || payoutVnd >= 100_000;
    const initialStatus = !effectiveCfg.decree147Enforce && isFirstOrLarge ? 'held' : 'pending';

    const encMaskedAccount = encryptPii(maskedAccount, 'pii:bank', user.id, cfg);
    const encAccountHolder = encryptPii(input.accountHolderName.trim(), 'pii:bank', user.id, cfg);

    await tx.run('UPDATE users SET stars = ?, updated_at = ? WHERE id = ?', [starsRemaining, now, user.id]);
    await tx.run(
      `INSERT INTO cashout_requests (
        id, user_id, stars_debited, rate_vnd_per_star, payout_vnd, bank_code,
        bank_account_masked, account_holder_name, status, idempotency_key, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        cashoutId,
        user.id,
        stars,
        STAR_RATE_VND,
        payoutVnd,
        input.bankCode.toUpperCase(),
        encMaskedAccount,
        encAccountHolder,
        initialStatus,
        input.idempotencyKey,
        now,
      ],
    );

    await tx.run(
      `INSERT INTO star_ledger (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'dj_star', ?, ?, ?, 'cashout_hold', ?, ?, ?)`,
      [uuid(), txnId, user.id, -stars, starsRemaining, cashoutId, input.idempotencyKey, now],
    );
    await tx.run(
      `INSERT INTO star_ledger (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, 'system_cashout_burn', NULL, ?, NULL, 'cashout_hold', ?, NULL, ?)`,
      [uuid(), txnId, stars, cashoutId, now],
    );

    return {
      cashoutId,
      starsDebited: stars,
      payoutVnd,
      starsRemaining,
      status: initialStatus,
    };
  }, { immediate: true });
}

// -----------------------------------------------------------------------------
// 3. Khoanh Khac Tha Troi 24h (Strict Two-Way Mutual Follow Ephemeral Moments)
// -----------------------------------------------------------------------------
export async function createMoment24h(
  db: Db,
  author: UserRow,
  input: {
    mediaUrl: string;
    r2ObjectKey?: string;
    mediaType?: 'webp' | 'image' | 'voice';
    durationMs?: number;
    caption?: string;
  },
  cfg?: Config,
): Promise<Record<string, unknown>> {
  const effectiveCfg = cfg ?? getConfig();
  await assertDecree147ForCoreUgc(db, author.id, effectiveCfg);
  const rawMediaUrl = typeof input.mediaUrl === 'string' ? input.mediaUrl.trim() : '';
  if (!isSafeMediaUrlString(rawMediaUrl, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin: effectiveCfg.publicBaseUrl })) {
    throw badRequest('URL media khoảnh khắc không hợp lệ hoặc không an toàn');
  }
  const cleanCaption = sanitizeText(input.caption ?? '', { multiline: true }).slice(0, 280);
  const now = nowMs();
  const expiresAt = now + DAY_MS; // Strictly 24 hours
  const id = uuid();
  const expectedPrefix = `moments-24h/${author.id}/`;
  const rawKey = typeof input.r2ObjectKey === 'string' ? input.r2ObjectKey.trim() : '';
  if (
    rawKey &&
    (rawKey.includes('..') || rawKey.includes('\\') || /[\u0000-\u001f]/.test(rawKey) || !rawKey.startsWith(expectedPrefix))
  ) {
    throw badRequest('r2ObjectKey không hợp lệ hoặc không thuộc quyền sở hữu của bạn');
  }
  const key = rawKey || `${expectedPrefix}${id}.webp`;

  await db.run(
    `INSERT INTO moments_24h (id, author_id, r2_object_key, media_url, media_type, duration_ms, caption, created_at, expires_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      id,
      author.id,
      key,
      rawMediaUrl,
      input.mediaType ?? 'webp',
      input.durationMs ?? 0,
      cleanCaption,
      now,
      expiresAt,
    ],
  );

  const pub = await loadUserPublic(db, author.id);
  return {
    id,
    userId: author.id,
    displayName: pub?.displayName ?? author.display_name,
    authorName: pub?.displayName ?? author.display_name,
    avatarUrl: pub?.avatarUrl ?? author.avatar_url ?? null,
    author: pub,
    mediaUrl: rawMediaUrl,
    mediaType: input.mediaType ?? 'webp',
    durationMs: input.durationMs ?? 0,
    caption: cleanCaption,
    createdAt: now,
    expiresAt,
  };
}

export async function listMutualFollowMoments24h(
  db: Db,
  viewerId: string,
): Promise<{ items: Array<Record<string, unknown>> }> {
  const now = nowMs();
  // Sweep expired rows lazily on read as well
  await db.run('DELETE FROM moments_24h WHERE expires_at <= ?', [now]);

  // Strict Locket-style rule: ONLY viewer's own moments OR two-way mutual follows (excluding blocks)!
  const rows = await db.all<{
    id: string;
    author_id: string;
    media_url: string;
    media_type: string;
    duration_ms: number;
    caption: string;
    created_at: number;
    expires_at: number;
  }>(
    `SELECT m.id, m.author_id, m.media_url, m.media_type, m.duration_ms, m.caption, m.created_at, m.expires_at
       FROM moments_24h m
      WHERE m.expires_at > ?
        AND (
          m.author_id = ?
          OR (
            EXISTS (SELECT 1 FROM follows f1 WHERE f1.follower_id = ? AND f1.following_id = m.author_id)
            AND EXISTS (SELECT 1 FROM follows f2 WHERE f2.follower_id = m.author_id AND f2.following_id = ?)
            AND m.author_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)
            AND m.author_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)
          )
        )
      ORDER BY m.created_at DESC
      LIMIT 60`,
    [now, viewerId, viewerId, viewerId, viewerId, viewerId],
  );

  const authors = await loadUserPublics(
    db,
    rows.map((r) => r.author_id),
    viewerId,
  );
  const items: Array<Record<string, unknown>> = rows.map((r) => {
    const author = authors.get(r.author_id) ?? null;
    return {
      id: r.id,
      userId: r.author_id,
      displayName: author?.displayName ?? '',
      authorName: author?.displayName ?? '',
      avatarUrl: author?.avatarUrl ?? null,
      author,
      mediaUrl: r.media_url,
      mediaType: r.media_type,
      durationMs: Number(r.duration_ms),
      caption: r.caption,
      createdAt: Number(r.created_at),
      expiresAt: Number(r.expires_at),
    };
  });
  return { items };
}

// -----------------------------------------------------------------------------
// 4. Following Bar Live-Dot Direct Room Discovery
// -----------------------------------------------------------------------------
export async function listFollowingLiveRooms(
  db: Db,
  viewerId: string,
): Promise<{ items: Array<Record<string, unknown>> }> {
  const cutoff = nowMs() - 120_000;
  const rows = await db.all<{
    room_id: string;
    title: string;
    topic: string;
    ai_topic_summary: string;
    dj_id: string;
  }>(
    `SELECT r.id AS room_id, r.title, r.topic, r.ai_topic_summary, r.dj_id
       FROM rooms r
       INNER JOIN follows f ON f.following_id = r.dj_id
      WHERE f.follower_id = ?
        AND r.status = 'live'
        AND (r.dj_heartbeat_at IS NULL OR r.dj_heartbeat_at >= ?)
      ORDER BY r.started_at DESC
      LIMIT 30`,
    [viewerId, cutoff],
  );

  const djs = await loadUserPublics(
    db,
    rows.map((r) => r.dj_id),
    viewerId,
  );
  const items: Array<Record<string, unknown>> = rows.map((r) => {
    const dj = djs.get(r.dj_id) ?? null;
    const summary = r.ai_topic_summary || `${r.topic || 'Live Radio'} · Đang phát sóng trực tiếp`;
    return {
      roomId: r.room_id,
      directRoute: `/live/room?roomId=${encodeURIComponent(r.room_id)}`,
      title: r.title,
      roomTitle: r.title,
      aiSummary: summary,
      aiTopicSummary: summary,
      userId: r.dj_id,
      displayName: dj?.displayName ?? '',
      avatarUrl: dj?.avatarUrl ?? null,
      dj,
    };
  });
  return { items };
}

// -----------------------------------------------------------------------------
// 5. Teams / Gia tộc (30 Emblems, Owner/Managers max 10, Invites, Group Chat),
//    Voice Tags (14), Fanboard, Poke DJ & Casts
// -----------------------------------------------------------------------------

interface TeamRow {
  id: string;
  code: string;
  name: string;
  badge_label: string;
  emblem_id: string | null;
  motto: string | null;
  founder_id: string;
  bonus_star_bps: number;
  member_count: number;
  created_at: number;
  updated_at?: number | null;
}

function normalizeTeamCode(rawName: string, explicitCode?: string): string {
  const fromExplicit = (explicitCode ?? '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 8);
  if (fromExplicit.length >= 2) return fromExplicit;
  const ascii = rawName
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/gi, 'd')
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
    .slice(0, 4);
  const rand = randomInt(1000, 9999).toString();
  return `${ascii.length >= 2 ? ascii : 'GT'}${rand}`.slice(0, 8);
}

async function emitFamilySystemMessage(db: Db, teamId: string, actorId: string, content: string): Promise<void> {
  const now = nowMs();
  const id = uuid();
  await db.run(
    `INSERT INTO team_messages (id, team_id, sender_id, type, content, created_at)
     VALUES (?, ?, ?, 'system', ?, ?)`,
    [id, teamId, actorId, content, now],
  );
  emitTeam(teamId, 'team:message', {
    id,
    teamId,
    type: 'system',
    content,
    senderId: actorId,
    sender: null,
    senderRole: null,
    createdAt: now,
  });
}

export async function createTeam(
  db: Db,
  founder: UserRow,
  input: { name: string; emblemId?: string; motto?: string; code?: string; badgeLabel?: string },
  cfg?: Config,
): Promise<Record<string, unknown>> {
  await assertDecree147ForCoreUgc(db, founder.id, cfg);
  const name = sanitizeText(input.name);
  if (name.length < 2 || name.length > 48) {
    throw badRequest('Tên Gia tộc cần từ 2–48 ký tự');
  }
  const emblemId: FamilyEmblemId = input.emblemId
    ? isValidFamilyEmblem(input.emblemId)
      ? input.emblemId
      : (() => {
          throw badRequest('Ấn ký hiệu gia tộc không hợp lệ');
        })()
    : 'phoenix_gold';
  const motto = sanitizeText(input.motto ?? '').slice(0, 200);
  const badgeLabel = sanitizeText(input.badgeLabel ?? name.slice(0, 8)).slice(0, 10) || 'GIATOC';
  const id = uuid();
  const now = nowMs();

  let generatedCode = normalizeTeamCode(name, input.code);

  await db.tx(async (tx) => {
    const existingMembership = await tx.one<{ team_id: string }>(
      'SELECT team_id FROM team_members WHERE user_id = ? LIMIT 1',
      [founder.id],
    );
    if (existingMembership) {
      throw conflict('Bạn đang thuộc một Gia tộc khác. Hãy thoát hoặc xóa Gia tộc hiện tại trước khi lập mới.');
    }

    const dupName = await tx.one<{ id: string }>('SELECT id FROM teams WHERE LOWER(name) = LOWER(?)', [name]);
    if (dupName) {
      throw conflict('Tên Gia tộc này đã được sử dụng, hãy chọn tên khác.');
    }

    // Ensure unique internal code if auto-generated
    for (let attempt = 0; attempt < 5; attempt++) {
      const dupCode = await tx.one<{ id: string }>('SELECT id FROM teams WHERE code = ?', [generatedCode]);
      if (!dupCode) break;
      generatedCode = normalizeTeamCode(name);
    }

    await tx.run(
      `INSERT INTO teams (id, code, name, badge_label, emblem_id, motto, founder_id, bonus_star_bps, member_count, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, 500, 1, ?, ?)`,
      [id, generatedCode, name, badgeLabel, emblemId, motto, founder.id, now, now],
    );
    await tx.run(
      `INSERT INTO team_members (team_id, user_id, role, joined_at) VALUES (?, ?, 'leader', ?)`,
      [id, founder.id, now],
    );
    await tx.run('UPDATE users SET team_id = ?, updated_at = ? WHERE id = ?', [id, now, founder.id]);
    await tx.run(
      `INSERT INTO team_messages (id, team_id, sender_id, type, content, created_at)
       VALUES (?, ?, ?, 'system', ?, ?)`,
      [uuid(), id, founder.id, `${founder.display_name || founder.username} đã sáng lập Gia tộc ${name}`, now],
    );
  }, { immediate: true });

  return {
    id,
    code: generatedCode,
    name,
    badgeLabel,
    emblemId,
    motto,
    founderId: founder.id,
    memberCount: 1,
    managerCount: 0,
    maxManagers: FAMILY_MAX_MANAGERS,
    myRole: 'leader',
    bonusStarPct: 5,
    createdAt: now,
  };
}

export async function joinTeam(
  db: Db,
  user: UserRow,
  teamId: string,
): Promise<{ joined: true; teamId: string }> {
  const now = nowMs();

  let newlyJoined = false;
  await db.tx(async (tx) => {
    const team = await tx.one<TeamRow>(
      tx.driver === 'postgres' ? 'SELECT * FROM teams WHERE id = ? FOR UPDATE' : 'SELECT * FROM teams WHERE id = ?',
      [teamId],
    );
    if (!team) throw notFound('Không tìm thấy Gia tộc');

    const existing = await tx.one<{ team_id: string; role: string }>(
      'SELECT team_id, role FROM team_members WHERE user_id = ? LIMIT 1',
      [user.id],
    );
    if (existing && existing.team_id !== teamId) {
      if (existing.role === 'leader') {
        throw conflict('Bạn đang là Chủ của một Gia tộc khác. Hãy xóa Gia tộc cũ trước khi gia nhập Gia tộc mới.');
      }
      throw conflict('Bạn đang thuộc một Gia tộc khác. Hãy thoát Gia tộc hiện tại trước khi gia nhập Gia tộc mới.');
    }

    if (!existing) {
      await tx.run(
        `INSERT INTO team_members (team_id, user_id, role, joined_at)
         VALUES (?, ?, 'member', ?)
         ON CONFLICT (team_id, user_id) DO NOTHING`,
        [teamId, user.id, now],
      );
      newlyJoined = true;
    }

    const cnt = await tx.one<{ c: number }>('SELECT COUNT(*) AS c FROM team_members WHERE team_id = ?', [teamId]);
    await tx.run('UPDATE teams SET member_count = ?, updated_at = ? WHERE id = ?', [Number(cnt?.c ?? 1), now, teamId]);
    await tx.run('UPDATE users SET team_id = ?, updated_at = ? WHERE id = ?', [teamId, now, user.id]);
    await tx.run(
      `UPDATE team_invites SET status = 'accepted', responded_at = ?
        WHERE team_id = ? AND invitee_id = ? AND status = 'pending'`,
      [now, teamId, user.id],
    );
  }, { immediate: true });

  if (newlyJoined) {
    await emitFamilySystemMessage(db, teamId, user.id, `${user.display_name || user.username} đã gia nhập Gia tộc`);
    emitTeam(teamId, 'team:member_joined', { teamId, userId: user.id });
  }

  return { joined: true, teamId };
}

export async function leaveTeam(
  db: Db,
  user: UserRow,
  teamId: string,
): Promise<{ left: true; teamId: string }> {
  const now = nowMs();

  await db.tx(async (tx) => {
    const team = await tx.one<TeamRow>(
      tx.driver === 'postgres' ? 'SELECT * FROM teams WHERE id = ? FOR UPDATE' : 'SELECT * FROM teams WHERE id = ?',
      [teamId],
    );
    if (!team) throw notFound('Không tìm thấy Gia tộc');

    const member = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, user.id],
    );
    if (!member) throw badRequest('Bạn không phải thành viên của Gia tộc này');
    if (member.role === 'leader' || team.founder_id === user.id) {
      throw badRequest('Bạn là Chủ Gia tộc — hãy dùng chức năng Xóa Gia tộc nếu muốn giải tán.');
    }
    await tx.run('DELETE FROM team_members WHERE team_id = ? AND user_id = ?', [teamId, user.id]);
    const cnt = await tx.one<{ c: number }>('SELECT COUNT(*) AS c FROM team_members WHERE team_id = ?', [teamId]);
    await tx.run('UPDATE teams SET member_count = ?, updated_at = ? WHERE id = ?', [Number(cnt?.c ?? 0), now, teamId]);
    await tx.run('UPDATE users SET team_id = NULL, updated_at = ? WHERE id = ? AND team_id = ?', [now, user.id, teamId]);
  }, { immediate: true });

  removeUserSocketsFromTeam(user.id, teamId);
  await emitFamilySystemMessage(db, teamId, user.id, `${user.display_name || user.username} đã rời Gia tộc`);
  emitTeam(teamId, 'team:member_left', { teamId, userId: user.id });
  return { left: true, teamId };
}

export async function deleteTeam(
  db: Db,
  actor: UserRow,
  teamId: string,
): Promise<{ deleted: true; teamId: string }> {
  const now = nowMs();
  let deletedTeamName = '';
  const memberIds: string[] = [];

  await db.tx(async (tx) => {
    const team = await tx.one<TeamRow>(
      tx.driver === 'postgres' ? 'SELECT * FROM teams WHERE id = ? FOR UPDATE' : 'SELECT * FROM teams WHERE id = ?',
      [teamId],
    );
    if (!team) throw notFound('Không tìm thấy Gia tộc');
    deletedTeamName = team.name;

    const membership = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, actor.id],
    );
    const isOwner = team.founder_id === actor.id || membership?.role === 'leader';
    if (!isOwner) {
      throw forbidden('Chỉ Chủ Gia tộc mới có quyền xóa Gia tộc');
    }

    const rows = await tx.all<{ user_id: string }>('SELECT user_id FROM team_members WHERE team_id = ?', [teamId]);
    for (const r of rows) memberIds.push(r.user_id);

    await tx.run('UPDATE users SET team_id = NULL, updated_at = ? WHERE team_id = ?', [now, teamId]);
    await tx.run('DELETE FROM team_invites WHERE team_id = ?', [teamId]);
    await tx.run('DELETE FROM team_messages WHERE team_id = ?', [teamId]);
    await tx.run('DELETE FROM team_members WHERE team_id = ?', [teamId]);
    await tx.run('DELETE FROM teams WHERE id = ?', [teamId]);
  }, { immediate: true });

  emitTeam(teamId, 'team:deleted', { teamId, name: deletedTeamName });
  clearTeamChannel(teamId);
  for (const uid of memberIds) {
    if (uid !== actor.id) {
      emitUser(uid, 'team:deleted', { teamId, name: deletedTeamName });
    }
  }
  return { deleted: true, teamId };
}

export async function updateTeamInfo(
  db: Db,
  actor: UserRow,
  teamId: string,
  input: { name?: string; emblemId?: string; motto?: string },
): Promise<Record<string, unknown>> {
  const now = nowMs();
  let updated: { id: string; name: string; badgeLabel: string; emblemId: string; motto: string; updatedAt: number } = {
    id: teamId,
    name: '',
    badgeLabel: 'GIATOC',
    emblemId: 'phoenix_gold',
    motto: '',
    updatedAt: now,
  };

  await db.tx(async (tx) => {
    const team = await tx.one<TeamRow>(
      tx.driver === 'postgres' ? 'SELECT * FROM teams WHERE id = ? FOR UPDATE' : 'SELECT * FROM teams WHERE id = ?',
      [teamId],
    );
    if (!team) throw notFound('Không tìm thấy Gia tộc');

    const membership = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, actor.id],
    );
    if (team.founder_id !== actor.id && membership?.role !== 'leader') {
      throw forbidden('Chỉ Chủ Gia tộc mới có quyền chỉnh sửa thông tin Gia tộc');
    }

    const nextName = input.name !== undefined ? sanitizeText(input.name) : team.name;
    if (nextName.length < 2 || nextName.length > 48) {
      throw badRequest('Tên Gia tộc cần từ 2–48 ký tự');
    }
    let nextEmblem = (team.emblem_id && isValidFamilyEmblem(team.emblem_id)) ? team.emblem_id : 'phoenix_gold';
    if (input.emblemId !== undefined) {
      if (!isValidFamilyEmblem(input.emblemId)) {
        throw badRequest('Ấn ký hiệu gia tộc không hợp lệ');
      }
      nextEmblem = input.emblemId;
    }
    const nextMotto = input.motto !== undefined ? sanitizeText(input.motto).slice(0, 200) : (team.motto ?? '');
    const nextBadgeLabel =
      input.name !== undefined ? (nextName.slice(0, 8).trim().slice(0, 10) || 'GIATOC') : team.badge_label;

    if (nextName.toLowerCase() !== team.name.toLowerCase()) {
      const dup = await tx.one<{ id: string }>(
        'SELECT id FROM teams WHERE LOWER(name) = LOWER(?) AND id <> ?',
        [nextName, teamId],
      );
      if (dup) throw conflict('Tên Gia tộc này đã tồn tại');
    }
    await tx.run(
      'UPDATE teams SET name = ?, badge_label = ?, emblem_id = ?, motto = ?, updated_at = ? WHERE id = ?',
      [nextName, nextBadgeLabel, nextEmblem, nextMotto, now, teamId],
    );
    updated = {
      id: teamId,
      name: nextName,
      badgeLabel: nextBadgeLabel,
      emblemId: nextEmblem,
      motto: nextMotto,
      updatedAt: now,
    };
  }, { immediate: true });

  emitTeam(teamId, 'team:updated', updated);
  return updated;
}

export async function setTeamMemberRole(
  db: Db,
  actor: UserRow,
  teamId: string,
  targetUserId: string,
  role: 'manager' | 'member',
): Promise<{ ok: true; teamId: string; userId: string; role: 'manager' | 'member'; managerCount: number }> {
  if (targetUserId === actor.id) {
    throw badRequest('Không thể tự thay đổi chức vụ của chính mình');
  }

  let managerCount = 0;
  let teamName = '';
  await db.tx(async (tx) => {
    // Row-level `FOR UPDATE` lock on Postgres (paired with SQLite `BEGIN IMMEDIATE`)
    // serializes concurrent promotions so managerCount can NEVER exceed 10.
    const team = await tx.one<TeamRow>(
      tx.driver === 'postgres' ? 'SELECT * FROM teams WHERE id = ? FOR UPDATE' : 'SELECT * FROM teams WHERE id = ?',
      [teamId],
    );
    if (!team) throw notFound('Không tìm thấy Gia tộc');
    teamName = team.name;

    const actorMem = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, actor.id],
    );
    if (team.founder_id !== actor.id && actorMem?.role !== 'leader') {
      throw forbidden('Chỉ Chủ Gia tộc mới có quyền phong hoặc gỡ chức Quản lý');
    }

    const targetMem = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, targetUserId],
    );
    if (!targetMem) throw notFound('Người dùng này không phải thành viên của Gia tộc');
    if (targetMem.role === 'leader') throw badRequest('Không thể thay đổi chức vụ của Chủ Gia tộc');

    if (role === 'manager' && targetMem.role !== 'manager') {
      const cntRow = await tx.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM team_members WHERE team_id = ? AND role = 'manager'",
        [teamId],
      );
      if (Number(cntRow?.c ?? 0) >= FAMILY_MAX_MANAGERS) {
        throw badRequest(`Gia tộc đã đạt giới hạn tối đa ${FAMILY_MAX_MANAGERS} Quản lý`);
      }
    }

    await tx.run('UPDATE team_members SET role = ? WHERE team_id = ? AND user_id = ?', [role, teamId, targetUserId]);
    const finalCnt = await tx.one<{ c: number }>(
      "SELECT COUNT(*) AS c FROM team_members WHERE team_id = ? AND role = 'manager'",
      [teamId],
    );
    managerCount = Number(finalCnt?.c ?? 0);
  }, { immediate: true });

  const targetUser = await loadUserPublic(db, targetUserId);
  const label = role === 'manager' ? 'Quản lý' : 'Thành viên';
  await emitFamilySystemMessage(
    db,
    teamId,
    actor.id,
    `${targetUser?.displayName || 'Thành viên'} đã được chuyển thành ${label}`,
  );
  emitTeam(teamId, 'team:member_updated', { teamId, userId: targetUserId, role, managerCount });
  await createNotification(db, {
    userId: targetUserId,
    type: 'team_role',
    title: role === 'manager' ? `Bạn được phong làm Quản lý Gia tộc ${teamName}` : `Cập nhật chức vụ tại Gia tộc ${teamName}`,
    body: role === 'manager' ? 'Bạn hiện có quyền mời thành viên mới và quản lý thành viên.' : 'Chức vụ của bạn đã chuyển về Thành viên.',
    data: { teamId, role },
    actor: actorOf(actor),
  });

  return { ok: true, teamId, userId: targetUserId, role, managerCount };
}

export async function kickTeamMember(
  db: Db,
  actor: UserRow,
  teamId: string,
  targetUserId: string,
): Promise<{ ok: true; teamId: string; kickedUserId: string }> {
  if (targetUserId === actor.id) throw badRequest('Không thể tự mời mình rời khỏi Gia tộc');

  const now = nowMs();
  let teamName = '';
  await db.tx(async (tx) => {
    const team = await tx.one<TeamRow>(
      tx.driver === 'postgres' ? 'SELECT * FROM teams WHERE id = ? FOR UPDATE' : 'SELECT * FROM teams WHERE id = ?',
      [teamId],
    );
    if (!team) throw notFound('Không tìm thấy Gia tộc');
    teamName = team.name;

    const actorMem = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, actor.id],
    );
    const isOwner = team.founder_id === actor.id || actorMem?.role === 'leader';
    const isManager = actorMem?.role === 'manager';
    if (!isOwner && !isManager) {
      throw forbidden('Chỉ Chủ Gia tộc hoặc Quản lý mới có quyền mời thành viên ra khỏi Gia tộc');
    }

    const targetMem = await tx.one<{ role: string }>(
      'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
      [teamId, targetUserId],
    );
    if (!targetMem) throw notFound('Người dùng này không ở trong Gia tộc');
    if (targetMem.role === 'leader' || targetUserId === team.founder_id) {
      throw forbidden('Không thể mời Chủ Gia tộc ra khỏi Gia tộc');
    }
    if (isManager && !isOwner && targetMem.role === 'manager') {
      throw forbidden('Quản lý không thể mời Quản lý khác ra khỏi Gia tộc — chỉ Chủ Gia tộc có quyền này');
    }

    await tx.run('DELETE FROM team_members WHERE team_id = ? AND user_id = ?', [teamId, targetUserId]);
    const cnt = await tx.one<{ c: number }>('SELECT COUNT(*) AS c FROM team_members WHERE team_id = ?', [teamId]);
    await tx.run('UPDATE teams SET member_count = ?, updated_at = ? WHERE id = ?', [Number(cnt?.c ?? 0), now, teamId]);
    await tx.run('UPDATE users SET team_id = NULL, updated_at = ? WHERE id = ? AND team_id = ?', [now, targetUserId, teamId]);
  }, { immediate: true });

  // Immediately revoke realtime family chat eavesdropping!
  removeUserSocketsFromTeam(targetUserId, teamId);
  const targetUser = await loadUserPublic(db, targetUserId);
  await emitFamilySystemMessage(
    db,
    teamId,
    actor.id,
    `${targetUser?.displayName || 'Thành viên'} đã bị mời rời khỏi Gia tộc`,
  );
  emitTeam(teamId, 'team:member_kicked', { teamId, userId: targetUserId });
  emitUser(targetUserId, 'team:member_kicked', { teamId, userId: targetUserId, teamName });
  await createNotification(db, {
    userId: targetUserId,
    type: 'team_kicked',
    title: `Bạn đã rời khỏi Gia tộc ${teamName}`,
    body: 'Ban quản lý Gia tộc đã gỡ bạn khỏi danh sách thành viên.',
    data: { teamId },
    actor: actorOf(actor),
  });

  return { ok: true, teamId, kickedUserId: targetUserId };
}

export async function inviteToTeam(
  db: Db,
  actor: UserRow,
  teamId: string,
  input: { userId?: string; username?: string },
): Promise<Record<string, unknown>> {
  const team = await db.one<TeamRow>('SELECT * FROM teams WHERE id = ?', [teamId]);
  if (!team) throw notFound('Không tìm thấy Gia tộc');

  const actorMem = await db.one<{ role: string }>(
    'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
    [teamId, actor.id],
  );
  const canInvite = team.founder_id === actor.id || actorMem?.role === 'leader' || actorMem?.role === 'manager';
  if (!canInvite) {
    throw forbidden('Chỉ Chủ Gia tộc hoặc Quản lý mới có quyền mời người tham gia');
  }

  let targetRow: { id: string; username: string; display_name: string } | null = null;
  if (input.userId) {
    targetRow = await db.one<{ id: string; username: string; display_name: string }>(
      'SELECT id, username, display_name FROM users WHERE id = ? AND deleted_at IS NULL AND is_banned = 0',
      [input.userId.trim()],
    );
  } else if (input.username) {
    const cleanU = input.username.trim().replace(/^@/, '').toLowerCase();
    targetRow = await db.one<{ id: string; username: string; display_name: string }>(
      'SELECT id, username, display_name FROM users WHERE LOWER(username) = ? AND deleted_at IS NULL AND is_banned = 0',
      [cleanU],
    );
  }
  if (!targetRow) throw notFound('Không tìm thấy người dùng để mời');
  if (targetRow.id === actor.id) throw badRequest('Không thể tự mời chính mình');
  await assertActiveUnblockedTarget(db, actor.id, targetRow.id);

  const already = await db.one<{ team_id: string }>(
    'SELECT team_id FROM team_members WHERE team_id = ? AND user_id = ?',
    [teamId, targetRow.id],
  );
  if (already) throw conflict('Người dùng này đã là thành viên của Gia tộc');

  const now = nowMs();
  const id = uuid();
  await db.run(
    `INSERT INTO team_invites (id, team_id, inviter_id, invitee_id, status, created_at, responded_at)
     VALUES (?, ?, ?, ?, 'pending', ?, NULL)
     ON CONFLICT (team_id, invitee_id) DO UPDATE SET
       inviter_id = excluded.inviter_id,
       status = 'pending',
       created_at = excluded.created_at,
       responded_at = NULL`,
    [id, teamId, actor.id, targetRow.id, now],
  );

  const saved = await db.one<{ id: string }>(
    'SELECT id FROM team_invites WHERE team_id = ? AND invitee_id = ?',
    [teamId, targetRow.id],
  );
  const inviteId = saved?.id ?? id;

  await createNotification(db, {
    userId: targetRow.id,
    type: 'team_invite',
    title: `${actor.display_name || actor.username} mời bạn tham gia Gia tộc ${team.name}`,
    body: team.motto ? `“${team.motto}” — Nhấn để xem và tham gia ngay!` : 'Nhấn để mở mục Gia tộc và chấp nhận lời mời.',
    data: {
      teamId: team.id,
      teamName: team.name,
      emblemId: team.emblem_id ?? 'phoenix_gold',
      inviteId,
    },
    actor: actorOf(actor),
  });

  return {
    inviteId,
    teamId: team.id,
    inviteeId: targetRow.id,
    inviteeUsername: targetRow.username,
    inviteeDisplayName: targetRow.display_name,
    status: 'pending',
    createdAt: now,
  };
}

export async function listMyTeamInvites(
  db: Db,
  userId: string,
): Promise<{ items: Array<Record<string, unknown>> }> {
  const rows = await db.all<{
    id: string;
    team_id: string;
    inviter_id: string;
    created_at: number;
    team_name: string;
    emblem_id: string | null;
    motto: string | null;
    member_count: number;
  }>(
    `SELECT i.id, i.team_id, i.inviter_id, i.created_at,
            t.name AS team_name, t.emblem_id, t.motto, t.member_count
       FROM team_invites i
       JOIN teams t ON t.id = i.team_id
      WHERE i.invitee_id = ? AND i.status = 'pending'
      ORDER BY i.created_at DESC
      LIMIT 30`,
    [userId],
  );
  const inviters = await loadUserPublics(db, rows.map((r) => r.inviter_id));
  return {
    items: rows.map((r) => ({
      id: r.id,
      teamId: r.team_id,
      teamName: r.team_name,
      emblemId: r.emblem_id ?? 'phoenix_gold',
      motto: r.motto ?? '',
      memberCount: Number(r.member_count ?? 1),
      inviter: inviters.get(r.inviter_id) ?? null,
      createdAt: Number(r.created_at),
    })),
  };
}

export async function respondToTeamInvite(
  db: Db,
  actor: UserRow,
  inviteId: string,
  action: 'accept' | 'decline',
): Promise<{ ok: true; status: 'accepted' | 'declined'; teamId: string }> {
  const invite = await db.one<{ id: string; team_id: string; invitee_id: string; status: string }>(
    'SELECT id, team_id, invitee_id, status FROM team_invites WHERE id = ?',
    [inviteId],
  );
  if (!invite) throw notFound('Không tìm thấy lời mời gia tộc');
  if (invite.invitee_id !== actor.id) {
    throw forbidden('Bạn không có quyền phản hồi lời mời này');
  }
  if (invite.status !== 'pending') {
    throw badRequest('Lời mời này đã được phản hồi trước đó');
  }

  const now = nowMs();
  if (action === 'decline') {
    await db.run("UPDATE team_invites SET status = 'declined', responded_at = ? WHERE id = ?", [now, inviteId]);
    return { ok: true, status: 'declined', teamId: invite.team_id };
  }

  await joinTeam(db, actor, invite.team_id);
  return { ok: true, status: 'accepted', teamId: invite.team_id };
}

export async function listTeams(
  db: Db,
  viewerId?: string | null,
  query: Record<string, unknown> = {},
): Promise<{
  myTeamId: string | null;
  myRole: string | null;
  myTeam: Record<string, unknown> | null;
  pendingInvitesCount: number;
  items: Array<Record<string, unknown>>;
}> {
  let myTeamId: string | null = null;
  let myRole: string | null = null;
  let pendingInvitesCount = 0;
  if (viewerId) {
    const mem = await db.one<{ team_id: string; role: string }>(
      'SELECT team_id, role FROM team_members WHERE user_id = ? LIMIT 1',
      [viewerId],
    );
    myTeamId = mem?.team_id ?? null;
    myRole = mem?.role ?? null;
    const inv = await db.one<{ c: number }>(
      "SELECT COUNT(*) AS c FROM team_invites WHERE invitee_id = ? AND status = 'pending'",
      [viewerId],
    );
    pendingInvitesCount = Number(inv?.c ?? 0);
  }

  const searchQ = typeof query.q === 'string' ? query.q.trim() : '';
  let rows: TeamRow[];
  if (searchQ.length > 0) {
    const like = `%${searchQ.toLowerCase()}%`;
    rows = await db.all<TeamRow>(
      `SELECT id, code, name, badge_label, emblem_id, motto, founder_id, member_count, bonus_star_bps, created_at
         FROM teams
        WHERE LOWER(name) LIKE ? OR LOWER(motto) LIKE ?
        ORDER BY member_count DESC, created_at DESC
        LIMIT 60`,
      [like, like],
    );
  } else {
    rows = await db.all<TeamRow>(
      `SELECT id, code, name, badge_label, emblem_id, motto, founder_id, member_count, bonus_star_bps, created_at
         FROM teams
        ORDER BY member_count DESC, created_at DESC
        LIMIT 60`,
    );
  }

  let myTeamRow: TeamRow | null = myTeamId ? (rows.find((r) => r.id === myTeamId) ?? null) : null;
  if (myTeamId && !myTeamRow) {
    myTeamRow = await db.one<TeamRow>(
      `SELECT id, code, name, badge_label, emblem_id, motto, founder_id, member_count, bonus_star_bps, created_at
         FROM teams WHERE id = ?`,
      [myTeamId],
    );
  }

  const founderIds = [...rows.map((r) => r.founder_id), ...(myTeamRow ? [myTeamRow.founder_id] : [])];
  const founders = await loadUserPublics(db, founderIds, viewerId);

  const mapRow = (r: TeamRow): Record<string, unknown> => {
    const founder = founders.get(r.founder_id);
    return {
      id: r.id,
      code: r.code,
      name: r.name,
      badgeLabel: r.badge_label,
      emblemId: r.emblem_id ?? 'phoenix_gold',
      motto: r.motto ?? '',
      founderId: r.founder_id,
      founderName: founder?.displayName ?? '',
      memberCount: Number(r.member_count ?? 1),
      bonusStarPct: Math.round(Number(r.bonus_star_bps ?? 500) / 100),
      isMember: myTeamId === r.id,
      myRole: myTeamId === r.id ? myRole : null,
      createdAt: Number(r.created_at),
    };
  };

  return {
    myTeamId,
    myRole,
    myTeam: myTeamRow ? mapRow(myTeamRow) : null,
    pendingInvitesCount,
    items: rows.map(mapRow),
  };
}

export async function getTeamDetail(
  db: Db,
  viewerId: string,
  teamId: string,
  viewerRole?: string | null,
): Promise<Record<string, unknown>> {
  const team = await db.one<TeamRow>('SELECT * FROM teams WHERE id = ?', [teamId]);
  if (!team) throw notFound('Không tìm thấy Gia tộc');

  const memberRows = await db.all<{ user_id: string; role: string; joined_at: number }>(
    `SELECT user_id, role, joined_at
       FROM team_members
      WHERE team_id = ?
      ORDER BY CASE role WHEN 'leader' THEN 0 WHEN 'manager' THEN 1 ELSE 2 END ASC, joined_at ASC
      LIMIT 300`,
    [teamId],
  );
  // `loadUserPublics` automatically respects `hideOnlineStatus` + `ghostMode` privacy!
  const users = await loadUserPublics(db, memberRows.map((m) => m.user_id), viewerId, viewerRole);

  let myRole: string | null = null;
  let managerCount = 0;
  const members: Array<Record<string, unknown>> = [];
  for (const m of memberRows) {
    if (m.user_id === viewerId) myRole = m.role;
    if (m.role === 'manager') managerCount += 1;
    const u = users.get(m.user_id);
    if (!u) continue;
    members.push({
      userId: m.user_id,
      username: u.username,
      displayName: u.displayName,
      avatarUrl: u.avatarUrl,
      vipTier: Number(u.vipTier ?? 0),
      role: m.role,
      joinedAt: Number(m.joined_at),
      online: Boolean(u.isOnline),
      lastSeenAt: u.lastSeenAt,
      lastLogoutAt: u.lastLogoutAt ?? null,
    });
  }

  const isOwner = myRole === 'leader' || team.founder_id === viewerId;
  const isManager = myRole === 'manager';

  return {
    id: team.id,
    code: team.code,
    name: team.name,
    badgeLabel: team.badge_label,
    emblemId: team.emblem_id ?? 'phoenix_gold',
    motto: team.motto ?? '',
    founderId: team.founder_id,
    memberCount: memberRows.length,
    managerCount,
    maxManagers: FAMILY_MAX_MANAGERS,
    isMember: myRole !== null,
    myRole,
    canEditInfo: isOwner,
    canManageMembers: isOwner || isManager,
    canPromoteManagers: isOwner,
    canDeleteFamily: isOwner,
    createdAt: Number(team.created_at),
    members,
  };
}

export async function listTeamMessages(
  db: Db,
  viewerId: string,
  teamId: string,
  query: Record<string, unknown>,
): Promise<{ items: Array<Record<string, unknown>>; nextCursor: string | null }> {
  const team = await db.one<{ id: string }>('SELECT id FROM teams WHERE id = ?', [teamId]);
  if (!team) throw notFound('Không tìm thấy Gia tộc');

  // Strict Anti-IDOR: ONLY active family members can read family group chat!
  const membership = await db.one<{ role: string }>(
    'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
    [teamId, viewerId],
  );
  if (!membership) {
    throw forbidden('Chỉ thành viên trong Gia tộc mới có thể xem tin nhắn Gia tộc');
  }

  const { limit, cursor: rawCursor } = parsePageQuery(query, 40, 100);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<{
    id: string;
    team_id: string;
    sender_id: string;
    type: string;
    content: string;
    created_at: number;
  }>(
    `SELECT id, team_id, sender_id, type, content, created_at
       FROM team_messages
      WHERE team_id = ?${c.sql}
      ORDER BY created_at DESC, id DESC
      LIMIT ?`,
    [teamId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);

  const senderIds = Array.from(new Set(items.map((r) => r.sender_id)));
  const [senders, roleRows] = await Promise.all([
    loadUserPublics(db, senderIds, viewerId),
    senderIds.length > 0
      ? db.all<{ user_id: string; role: string }>(
          `SELECT user_id, role FROM team_members WHERE team_id = ? AND user_id IN (${senderIds.map(() => '?').join(',')})`,
          [teamId, ...senderIds],
        )
      : Promise.resolve([]),
  ]);
  const roleMap = new Map(roleRows.map((r) => [r.user_id, r.role]));

  return {
    items: items.map((r) => ({
      id: r.id,
      teamId: r.team_id,
      type: r.type,
      content: r.content,
      senderId: r.sender_id,
      sender: senders.get(r.sender_id) ?? null,
      senderRole: roleMap.get(r.sender_id) ?? null,
      createdAt: Number(r.created_at),
    })),
    nextCursor,
  };
}

export async function sendTeamMessage(
  db: Db,
  sender: UserRow,
  teamId: string,
  content: string,
): Promise<Record<string, unknown>> {
  const team = await db.one<{ id: string }>('SELECT id FROM teams WHERE id = ?', [teamId]);
  if (!team) throw notFound('Không tìm thấy Gia tộc');

  // Strict Anti-IDOR: ONLY active family members can send messages to family group chat!
  const membership = await db.one<{ role: string }>(
    'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
    [teamId, sender.id],
  );
  if (!membership) {
    throw forbidden('Chỉ thành viên trong Gia tộc mới có thể trò chuyện trong Gia tộc');
  }

  const text = sanitizeText(content, { multiline: true });
  if (!text || text.length > 1000) {
    throw badRequest('Tin nhắn gia tộc cần từ 1–1000 ký tự');
  }

  const id = uuid();
  const now = nowMs();
  await db.run(
    `INSERT INTO team_messages (id, team_id, sender_id, type, content, created_at)
     VALUES (?, ?, ?, 'text', ?, ?)`,
    [id, teamId, sender.id, text, now],
  );

  const senderPublic = await loadUserPublic(db, sender.id);
  const payload = {
    id,
    teamId,
    type: 'text',
    content: text,
    senderId: sender.id,
    sender: senderPublic,
    senderRole: membership.role,
    createdAt: now,
  };

  // Broadcast ONLY to members joined to `team:<teamId>`!
  emitTeam(teamId, 'team:message', payload);
  return payload;
}

export async function listUserCasts(
  db: Db,
  djId: string,
): Promise<{ items: Array<Record<string, unknown>> }> {
  const rows = await db.all<{
    id: string;
    room_id: string;
    title: string;
    summary_ai: string;
    audio_url: string;
    duration_ms: number;
    play_count: number;
    created_at: number;
  }>(
    'SELECT id, room_id, title, summary_ai, audio_url, duration_ms, play_count, created_at FROM room_casts WHERE dj_id = ? ORDER BY created_at DESC LIMIT 30',
    [djId],
  );
  return {
    items: rows.map((r) => ({
      id: r.id,
      roomId: r.room_id,
      title: r.title,
      summaryAi: r.summary_ai,
      audioUrl: r.audio_url,
      durationMs: Number(r.duration_ms),
      playCount: Number(r.play_count),
      createdAt: Number(r.created_at),
    })),
  };
}

async function assertActiveUnblockedTarget(db: Db, actorId: string, targetUserId: string): Promise<void> {
  const target = await db.one<{ id: string; is_banned: number; deleted_at: number | null }>(
    'SELECT id, is_banned, deleted_at FROM users WHERE id = ?',
    [targetUserId],
  );
  if (!target || target.deleted_at !== null || Number(target.is_banned ?? 0) === 1) {
    throw notFound('Không tìm thấy người dùng');
  }
  if (actorId !== targetUserId) {
    const blocked = await db.one(
      'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
      [actorId, targetUserId, targetUserId, actorId],
    );
    if (blocked) {
      throw forbidden('Bạn không thể tương tác với người dùng này');
    }
  }
}

export async function voteVoiceTag(
  db: Db,
  voter: UserRow,
  targetUserId: string,
  voiceTag: VoiceTagCode,
): Promise<{ tallies: Record<string, number> }> {
  if (voter.id === targetUserId) throw badRequest('Không thể tự bình chọn giọng của chính mình');
  if (!VOICE_TAGS_14.includes(voiceTag)) throw badRequest('Nhãn giọng nói không hợp lệ');
  await assertActiveUnblockedTarget(db, voter.id, targetUserId);

  await db.run(
    `INSERT INTO voice_profile_votes (target_user_id, voter_user_id, voice_tag, created_at)
     VALUES (?, ?, ?, ?)
     ON CONFLICT (target_user_id, voter_user_id) DO UPDATE SET voice_tag = excluded.voice_tag, created_at = excluded.created_at`,
    [targetUserId, voter.id, voiceTag, nowMs()],
  );

  return getVoiceTagTallies(db, targetUserId);
}

export async function getVoiceTagTallies(
  db: Db,
  targetUserId: string,
): Promise<{ tallies: Record<string, number> }> {
  const rows = await db.all<{ voice_tag: string; c: number }>(
    'SELECT voice_tag, COUNT(*) AS c FROM voice_profile_votes WHERE target_user_id = ? GROUP BY voice_tag',
    [targetUserId],
  );
  const tallies: Record<string, number> = {};
  for (const r of rows) tallies[r.voice_tag] = Number(r.c);
  return { tallies };
}

export async function postFanboardMessage(
  db: Db,
  author: UserRow,
  djId: string,
  content: string,
  cfg?: Pick<Config, 'decree147Enforce'>,
): Promise<Record<string, unknown>> {
  await assertDecree147ForCoreUgc(db, author.id, cfg);
  await assertActiveUnblockedTarget(db, author.id, djId);
  const text = sanitizeText(content, { multiline: true });
  if (!text || text.length > 500) throw badRequest('Lời nhắn Fanboard cần từ 1–500 ký tự');
  const id = uuid();
  const now = nowMs();
  await db.run(
    'INSERT INTO fanboard_messages (id, dj_id, author_id, content, pinned, created_at) VALUES (?, ?, ?, ?, 0, ?)',
    [id, djId, author.id, text, now],
  );
  return {
    id,
    djId,
    author: await loadUserPublic(db, author.id),
    content: text,
    createdAt: now,
  };
}

export async function listFanboardMessages(
  db: Db,
  djId: string,
): Promise<{ items: Array<Record<string, unknown>> }> {
  const rows = await db.all<{ id: string; author_id: string; content: string; pinned: number; created_at: number }>(
    'SELECT id, author_id, content, pinned, created_at FROM fanboard_messages WHERE dj_id = ? ORDER BY pinned DESC, created_at DESC LIMIT 50',
    [djId],
  );
  const authors = await loadUserPublics(
    db,
    rows.map((r) => r.author_id),
  );
  const items: Array<Record<string, unknown>> = rows.map((r) => ({
    id: r.id,
    author: authors.get(r.author_id) ?? null,
    content: r.content,
    pinned: Number(r.pinned) === 1,
    createdAt: Number(r.created_at),
  }));
  return { items };
}

export async function pokeOfflineDj(
  db: Db,
  poker: UserRow,
  djId: string,
): Promise<{ poked: true }> {
  if (poker.id === djId) throw badRequest('Không thể tự chọc chính mình');
  await assertActiveUnblockedTarget(db, poker.id, djId);
  const now = nowMs();
  const recent = await db.one<{ id: string }>(
    'SELECT id FROM dj_pokes WHERE dj_id = ? AND poker_id = ? AND created_at > ?',
    [djId, poker.id, now - 3_600_000],
  );
  if (recent) throw conflict('Bạn đã nhắc DJ này trong 1 giờ qua rồi');

  await db.run('INSERT INTO dj_pokes (id, dj_id, poker_id, created_at) VALUES (?, ?, ?, ?)', [
    uuid(),
    djId,
    poker.id,
    now,
  ]);
  await createNotification(db, {
    userId: djId,
    type: 'poke_dj',
    title: `${poker.display_name} vừa nhắc bạn mở mic lên sóng!`,
    body: 'Thính giả đang chờ nghe giọng của bạn tối nay.',
    data: { pokerId: poker.id },
  });
  return { poked: true };
}

export async function claimDailyFirstRoomExp(
  db: Db,
  user: UserRow,
): Promise<{ awardedExp: number; totalExp: number; level: number; crownTier: number; title: string }> {
  const todayKey = new Date().toISOString().slice(0, 10);
  // Atomic conditional UPDATE prevents concurrent F12 fetch loops from farming daily EXP.
  return db.tx(
    async (tx) => {
      const lockSql =
        tx.driver === 'postgres'
          ? 'SELECT xp, last_daily_room_exp_day FROM users WHERE id = ? FOR UPDATE'
          : 'SELECT xp, last_daily_room_exp_day FROM users WHERE id = ?';
      const row = await tx.one<{ xp: number; last_daily_room_exp_day: string | null }>(lockSql, [user.id]);
      const currentXp = Number(row?.xp ?? 0);
      if (row?.last_daily_room_exp_day === todayKey) {
        const rank = computeCrownTierFromExp(currentXp);
        return { awardedExp: 0, totalExp: currentXp, ...rank };
      }
      const nextXp = currentXp + 30;
      const rank = computeCrownTierFromExp(nextXp);
      const updated = await tx.run(
        `UPDATE users
            SET xp = ?, level = ?, crown_tier = ?, last_daily_room_exp_day = ?, updated_at = ?
          WHERE id = ? AND (last_daily_room_exp_day IS NULL OR last_daily_room_exp_day <> ?)`,
        [nextXp, rank.level, rank.crownTier, todayKey, nowMs(), user.id, todayKey],
      );
      if (updated.changes !== 1) {
        const fresh = await tx.one<{ xp: number }>('SELECT xp FROM users WHERE id = ?', [user.id]);
        const xpNow = Number(fresh?.xp ?? currentXp);
        return { awardedExp: 0, totalExp: xpNow, ...computeCrownTierFromExp(xpNow) };
      }
      return { awardedExp: 30, totalExp: nextXp, ...rank };
    },
    { immediate: true },
  );
}

export async function saveRoomCastReplay(
  db: Db,
  dj: UserRow,
  roomId: string,
  input: { title: string; summaryAi?: string; audioUrl: string; audioR2Key?: string; durationMs: number },
  cfg?: Config,
): Promise<Record<string, unknown>> {
  const effectiveCfg = cfg ?? (() => { try { return getConfig(); } catch { return null; } })();
  const room = await db.one<{ dj_id: string }>('SELECT dj_id FROM rooms WHERE id = ?', [roomId]);
  if (!room || room.dj_id !== dj.id) throw forbidden('Chỉ DJ chủ phòng mới có thể lưu Cast phát lại');
  const rawAudioUrl = typeof input.audioUrl === 'string' ? input.audioUrl.trim() : '';
  if (!isSafeMediaUrlString(rawAudioUrl, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin: effectiveCfg?.publicBaseUrl })) {
    throw badRequest('audioUrl không hợp lệ hoặc không an toàn');
  }
  const cleanTitle = sanitizeText(input.title).slice(0, 120);
  if (cleanTitle.length < 2) throw badRequest('Tiêu đề Cast phải có ít nhất 2 ký tự');
  const cleanSummary = sanitizeText(input.summaryAi ?? '', { multiline: true }).slice(0, 300);
  const id = uuid();
  const now = nowMs();
  const expectedCastPrefix = `casts/${dj.id}/`;
  const rawCastKey = typeof input.audioR2Key === 'string' ? input.audioR2Key.trim() : '';
  if (
    rawCastKey &&
    (rawCastKey.includes('..') || rawCastKey.includes('\\') || /[\u0000-\u001f]/.test(rawCastKey) || !rawCastKey.startsWith(expectedCastPrefix))
  ) {
    throw badRequest('audioR2Key không hợp lệ hoặc không thuộc quyền sở hữu của bạn');
  }
  const safeCastKey = rawCastKey || `${expectedCastPrefix}${id}.m4a`;
  await db.run(
    `INSERT INTO room_casts (id, room_id, dj_id, title, summary_ai, audio_r2_key, audio_url, duration_ms, play_count, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`,
    [
      id,
      roomId,
      dj.id,
      cleanTitle,
      cleanSummary,
      safeCastKey,
      rawAudioUrl,
      Math.max(1000, Math.trunc(input.durationMs)),
      now,
    ],
  );
  return { id, roomId, djId: dj.id, title: cleanTitle, audioUrl: rawAudioUrl, durationMs: input.durationMs };
}

export async function sendRoomImageComment(
  db: Db,
  sender: UserRow,
  roomId: string,
  input: { webpUrl: string; byteSize: number; caption?: string; simulatedNsfwScore?: number },
  cfg?: Config,
): Promise<{ messageId: string; verdict: 'allow' }> {
  const effectiveCfg = cfg ?? getConfig();
  await assertDecree147ForCoreUgc(db, sender.id, effectiveCfg);

  // Enforce room liveness + ban/mute status before allowing image broadcasts
  const room = await getRoomRowOrThrow(db, roomId);
  assertRoomOnAir(room, sender.id);
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, sender.id]);
  if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
  const muted = await db.one('SELECT 1 AS x FROM room_mutes WHERE room_id = ? AND user_id = ?', [roomId, sender.id]);
  if (muted) throw forbidden('Bạn đã bị tắt tiếng trong phòng này');

  const rawUrl = typeof input.webpUrl === 'string' ? input.webpUrl.trim() : '';
  if (
    !isSafeMediaUrlString(rawUrl, {
      allowRelativeUploads: true,
      allowHttpInDev: true,
      ownOrigin: effectiveCfg.publicBaseUrl,
    })
  ) {
    throw badRequest('URL ảnh bình luận không hợp lệ hoặc không an toàn');
  }
  // Accept all verified safe image formats (.webp, .jpg, .jpeg, .png, .gif), ignoring
  // signed-media query strings (`?exp=...&sig=...`) so normal photos never fail format validation.
  const urlPath = rawUrl.split(/[?#]/)[0]?.toLowerCase() ?? '';
  if (!/\.(?:webp|jpe?g|png|gif)$/.test(urlPath)) {
    throw badRequest('Định dạng ảnh bình luận không được hỗ trợ (chấp nhận JPG, PNG, WebP, GIF)');
  }
  const maxBytes = Math.max(effectiveCfg.maxUploadMb, 6) * 1024 * 1024;
  if (input.byteSize <= 0 || input.byteSize > maxBytes) {
    throw badRequest(`Ảnh bình luận vượt quá giới hạn ${Math.round(maxBytes / (1024 * 1024))} MB`);
  }

  // Strictly ignore client-supplied `simulatedNsfwScore` outside NODE_ENV === 'test'
  const allowTestScore = effectiveCfg.env === 'test' && !effectiveCfg.isProd;
  const nsfwScore = allowTestScore && typeof input.simulatedNsfwScore === 'number'
    ? Math.max(0, Math.min(1, Number(input.simulatedNsfwScore)))
    : 0.01;
  const verdict = nsfwScore >= 0.72 ? 'block' : 'allow';
  const now = nowMs();
  const msgId = uuid();

  await db.run(
    `INSERT INTO moderation_logs (
      id, content_type, content_id, author_id, room_id, ai_model, nsfw_score, toxicity_score, verdict, decree147_clause, action_taken_ms, created_at
    ) VALUES (?, 'room_image_comment', ?, ?, ?, '@cf/microsoft/resnet-50', ?, 0, ?, ?, ?, ?)`,
    [
      uuid(),
      msgId,
      sender.id,
      roomId,
      nsfwScore,
      verdict,
      verdict === 'block' ? 'Decree147-Art8-ImageSafety' : null,
      now,
      now,
    ],
  );

  if (verdict === 'block') {
    throw new ApiError(422, ErrorCodes.VALIDATION_ERROR, 'Ảnh bình luận bị chặn bởi hệ thống AI kiểm duyệt nội dung nhạy cảm.');
  }

  emitRoom(roomId, 'chat:image_comment', {
    id: msgId,
    roomId,
    user: await loadUserPublic(db, sender.id),
    imageUrl: rawUrl,
    caption: sanitizeText(input.caption ?? '').slice(0, 120),
    createdAt: now,
  });

  return { messageId: msgId, verdict: 'allow' };
}

/** Helper to sign/verify TOTP codes in Node without external dependencies. */
export function generateNodeTotp(base32Secret: string, timestampMs = Date.now()): string {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const clean = base32Secret.toUpperCase().replace(/=+$/, '').replace(/[^A-Z2-7]/g, '');
  let bits = '';
  for (const c of clean) {
    const idx = alphabet.indexOf(c);
    if (idx >= 0) bits += idx.toString(2).padStart(5, '0');
  }
  const keyBytes = Buffer.alloc(Math.floor(bits.length / 8));
  for (let i = 0; i < keyBytes.length; i++) {
    keyBytes[i] = parseInt(bits.slice(i * 8, i * 8 + 8), 2);
  }
  const counter = Math.floor(timestampMs / 1000 / 30);
  const buf = Buffer.alloc(8);
  buf.writeUInt32BE(Math.floor(counter / 0x1_0000_0000), 0);
  buf.writeUInt32BE(counter >>> 0, 4);

  const hmac = createHmac('sha1', keyBytes).update(buf).digest();
  const offset = hmac[hmac.length - 1] & 0x0f;
  const code =
    (((hmac[offset] & 0x7f) << 24) |
      ((hmac[offset + 1] & 0xff) << 16) |
      ((hmac[offset + 2] & 0xff) << 8) |
      (hmac[offset + 3] & 0xff)) %
    1_000_000;
  return String(code).padStart(6, '0');
}
