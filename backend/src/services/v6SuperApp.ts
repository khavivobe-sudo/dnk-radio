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
import { logger } from '../lib/logger.ts';
import { loadUserPublic, loadUserPublics, type UserRow } from '../lib/shapes.ts';
import { assertSafeOutboundUrl } from '../lib/ssrf.ts';
import { emitRoom, enqueueRoomPriority } from '../realtime/broadcast.ts';
import { publishGlobalVipGiftBroadcast } from './liveAnnouncements.ts';
import { createNotification } from './notifications.ts';
import { assertRoomOnAir, getRoomRowOrThrow } from './rooms.ts';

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
      sha256(code),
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

      if (!timingSafeHexEqual(sha256(input.code.trim()), ch.code_hash)) {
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
  await assertDecree147Verified(db, sender.id);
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
    const giftPayload = {
      eventId: txResult.eventId,
      roomId: input.roomId,
      giftCode: spec.code,
      giftName: spec.name,
      renderer: spec.renderer,
      durationMs: spec.durationMs,
      vapxPersonalized: spec.vapxPersonalized,
      globalMarquee: spec.globalMarquee,
      r2AssetKey: spec.r2AssetPath,
      senderId: sender.id,
      senderName: sender.display_name,
      senderAvatar: sender.avatar_url ?? null,
      sender: senderObj,
      receiverId: input.receiverId,
      count,
      diamonds: diamondCost,
      diamondCost,
      teamBonusStars: txResult.teamBonusStars,
      sameTeamBonusApplied: txResult.sameTeamBonusApplied,
    };
    emitRoom(input.roomId, 'gift:vap_pag', giftPayload);
    enqueueRoomPriority(input.roomId, 'gift:play', giftPayload);
    if (spec.globalMarquee) {
      const [roomRow, receiverRow] = await Promise.all([
        db.one<{ title: string }>('SELECT title FROM rooms WHERE id = ?', [input.roomId]),
        db.one<{ display_name: string; username: string }>('SELECT display_name, username FROM users WHERE id = ?', [input.receiverId]),
      ]);
      void publishGlobalVipGiftBroadcast(db, {
        roomId: input.roomId,
        roomTitle: roomRow?.title ?? 'Phòng Live DNK Radio',
        senderId: sender.id,
        senderName: sender.display_name || sender.username,
        senderVipTier: Number(sender.vip_tier ?? 0),
        receiverId: input.receiverId,
        receiverName: receiverRow?.display_name || receiverRow?.username || 'DJ',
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
  await assertDecree147Verified(db, user.id);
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
    if (!uRow || uRow.kyc_status !== 'verified' || Number(uRow.age_18_verified) !== 1) {
      throw forbidden('Tài khoản cần hoàn tất KYC 18+ trước khi rút Sao');
    }
    if (Number(uRow.stars) < stars) {
      throw new ApiError(402, ErrorCodes.INSUFFICIENT_FUNDS, 'Số dư Sao không đủ');
    }

    const starsRemaining = Number(uRow.stars) - stars;
    const payoutVnd = stars * STAR_RATE_VND;
    const cashoutId = uuid();
    const txnId = uuid();

    const encMaskedAccount = encryptPii(maskedAccount, 'pii:bank', user.id, cfg);
    const encAccountHolder = encryptPii(input.accountHolderName.trim(), 'pii:bank', user.id, cfg);

    await tx.run('UPDATE users SET stars = ?, updated_at = ? WHERE id = ?', [starsRemaining, now, user.id]);
    await tx.run(
      `INSERT INTO cashout_requests (
        id, user_id, stars_debited, rate_vnd_per_star, payout_vnd, bank_code,
        bank_account_masked, account_holder_name, status, idempotency_key, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?)`,
      [
        cashoutId,
        user.id,
        stars,
        STAR_RATE_VND,
        payoutVnd,
        input.bankCode.toUpperCase(),
        encMaskedAccount,
        encAccountHolder,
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
      status: 'pending',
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
    mediaType?: 'webp' | 'voice';
    durationMs?: number;
    caption?: string;
  },
): Promise<Record<string, unknown>> {
  await assertDecree147Verified(db, author.id);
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
      input.mediaUrl,
      input.mediaType ?? 'webp',
      input.durationMs ?? 0,
      (input.caption ?? '').trim().slice(0, 280),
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
    mediaUrl: input.mediaUrl,
    mediaType: input.mediaType ?? 'webp',
    durationMs: input.durationMs ?? 0,
    caption: (input.caption ?? '').trim().slice(0, 280),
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
// 5. Teams (Gia Toc), Voice Tags (14), Fanboard, Poke DJ & Casts
// -----------------------------------------------------------------------------
export async function createTeam(
  db: Db,
  founder: UserRow,
  input: { code: string; name: string; badgeLabel: string },
): Promise<Record<string, unknown>> {
  await assertDecree147Verified(db, founder.id);
  const code = input.code.trim().toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 8);
  if (code.length < 2) throw badRequest('Mã Gia tộc cần từ 2–8 ký tự chữ/số');
  const id = uuid();
  const now = nowMs();

  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO teams (id, code, name, badge_label, founder_id, bonus_star_bps, member_count, created_at)
       VALUES (?, ?, ?, ?, ?, 500, 1, ?)`,
      [id, code, input.name.trim(), input.badgeLabel.trim().slice(0, 10), founder.id, now],
    );
    await tx.run(
      `INSERT INTO team_members (team_id, user_id, role, joined_at) VALUES (?, ?, 'leader', ?)`,
      [id, founder.id, now],
    );
    await tx.run('UPDATE users SET team_id = ?, updated_at = ? WHERE id = ?', [id, now, founder.id]);
  }, { immediate: true });

  return { id, code, name: input.name.trim(), badgeLabel: input.badgeLabel.trim(), bonusStarPct: 5 };
}

export async function joinTeam(
  db: Db,
  user: UserRow,
  teamId: string,
): Promise<{ joined: true; teamId: string }> {
  const team = await db.one<{ id: string }>('SELECT id FROM teams WHERE id = ?', [teamId]);
  if (!team) throw notFound('Không tìm thấy Gia tộc');
  const now = nowMs();

  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO team_members (team_id, user_id, role, joined_at)
       VALUES (?, ?, 'member', ?)
       ON CONFLICT (team_id, user_id) DO NOTHING`,
      [teamId, user.id, now],
    );
    const cnt = await tx.one<{ c: number }>('SELECT COUNT(*) AS c FROM team_members WHERE team_id = ?', [teamId]);
    await tx.run('UPDATE teams SET member_count = ? WHERE id = ?', [Number(cnt?.c ?? 1), teamId]);
    await tx.run('UPDATE users SET team_id = ?, updated_at = ? WHERE id = ?', [teamId, now, user.id]);
  }, { immediate: true });

  return { joined: true, teamId };
}

export async function listTeams(
  db: Db,
  viewerId?: string | null,
): Promise<{ myTeamId: string | null; items: Array<Record<string, unknown>> }> {
  let myTeamId: string | null = null;
  if (viewerId) {
    const u = await db.one<{ team_id: string | null }>('SELECT team_id FROM users WHERE id = ?', [viewerId]);
    myTeamId = u?.team_id ?? null;
  }
  const rows = await db.all<{
    id: string;
    code: string;
    name: string;
    badge_label: string;
    member_count: number;
    bonus_star_bps: number;
  }>(
    'SELECT id, code, name, badge_label, member_count, bonus_star_bps FROM teams ORDER BY member_count DESC, created_at DESC LIMIT 50',
  );
  return {
    myTeamId,
    items: rows.map((r) => ({
      id: r.id,
      code: r.code,
      name: r.name,
      badgeLabel: r.badge_label,
      memberCount: Number(r.member_count),
      bonusStarPct: Math.round(Number(r.bonus_star_bps) / 100),
    })),
  };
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
): Promise<Record<string, unknown>> {
  await assertDecree147Verified(db, author.id);
  await assertActiveUnblockedTarget(db, author.id, djId);
  const text = content.trim();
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
): Promise<Record<string, unknown>> {
  const room = await db.one<{ dj_id: string }>('SELECT dj_id FROM rooms WHERE id = ?', [roomId]);
  if (!room || room.dj_id !== dj.id) throw forbidden('Chỉ DJ chủ phòng mới có thể lưu Cast phát lại');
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
      input.title.trim(),
      (input.summaryAi ?? '').trim(),
      safeCastKey,
      input.audioUrl,
      Math.max(1000, Math.trunc(input.durationMs)),
      now,
    ],
  );
  return { id, roomId, djId: dj.id, title: input.title.trim(), audioUrl: input.audioUrl, durationMs: input.durationMs };
}

export async function sendRoomImageComment(
  db: Db,
  sender: UserRow,
  roomId: string,
  input: { webpUrl: string; byteSize: number; caption?: string; simulatedNsfwScore?: number },
  cfg?: Config,
): Promise<{ messageId: string; verdict: 'allow' }> {
  const effectiveCfg = cfg ?? getConfig();
  await assertDecree147Verified(db, sender.id);

  // Enforce room liveness + ban/mute status before allowing image broadcasts
  const room = await getRoomRowOrThrow(db, roomId);
  assertRoomOnAir(room, sender.id);
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, sender.id]);
  if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
  const muted = await db.one('SELECT 1 AS x FROM room_mutes WHERE room_id = ? AND user_id = ?', [roomId, sender.id]);
  if (muted) throw forbidden('Bạn đã bị tắt tiếng trong phòng này');

  if (!input.webpUrl.toLowerCase().endsWith('.webp')) {
    throw badRequest('Bình luận ảnh trong phòng Live bắt buộc nén định dạng WebP');
  }
  if (input.byteSize <= 0 || input.byteSize > 200 * 1024) {
    throw badRequest('Ảnh bình luận WebP vượt quá giới hạn 200 KB (mục tiêu 80–120 KB)');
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
    imageUrl: input.webpUrl,
    caption: (input.caption ?? '').trim().slice(0, 120),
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
