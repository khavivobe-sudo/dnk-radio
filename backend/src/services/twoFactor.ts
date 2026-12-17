/**
 * Email OTP two-factor authentication.
 *
 * - 6-digit codes, 5-minute expiry, max 5 verification attempts per challenge.
 * - Challenges are per-purpose (login / enable / disable) and per-user capped to
 *   5 codes / 10 minutes (anti email-bombing).
 * - Delivery: this build has no mail dependency. Codes are emitted through the
 *   structured logger for a real deployment to plug an email provider, and are
 *   returned as `devCode` only when `OTP_DEV_MODE=true` (dev/test default).
 * - Enabling 2FA returns 10 one-time recovery codes (stored hashed).
 */
import { randomInt, timingSafeEqual } from 'node:crypto';
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { ApiError, ErrorCodes, rateLimited, unauthorized } from '../lib/errors.ts';
import { sha256Hex, uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';
import type { UserRow } from '../lib/shapes.ts';

export const OTP_TTL_MS = 5 * 60_000;
export const OTP_MAX_ATTEMPTS = 5;
export const RECOVERY_CODE_COUNT = 10;
const RECOVERY_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
/** Per-user challenge creation cap inside a 10-minute window. */
const MAX_CODES_PER_10_MIN = 5;

export type OtpPurpose = 'login' | 'enable' | 'disable';

export interface OtpContext {
  deviceId?: string;
  fingerprint?: string;
  platform?: string;
  appVersion?: string;
  ip?: string;
  userAgent?: string;
}

export interface TwoFactorStatusDto {
  enabled: boolean;
  enabledAt: string | null;
  recoveryCodesRemaining: number;
}

interface ChallengeRow {
  id: string;
  user_id: string;
  purpose: string;
  code_hash: string;
  context: string;
  expires_at: number;
  attempts: number;
  consumed: number;
  created_at: number;
}

function normalizeOtp(raw: unknown): string {
  return String(raw ?? '').trim();
}

function normalizeRecovery(raw: string): string {
  return raw.toUpperCase().replace(/[^A-Z0-9]/g, '');
}

function otpHash(challengeId: string, code: string): string {
  return sha256Hex(`otp:${challengeId}:${code}`);
}

function recoveryHash(userId: string, code: string): string {
  return sha256Hex(`recovery:${userId}:${normalizeRecovery(code)}`);
}

function legacyRecoveryHash(code: string): string {
  return sha256Hex(`recovery:${normalizeRecovery(code)}`);
}

function safeHexEqual(a: string, b: string): boolean {
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length !== bufB.length) return false;
  return timingSafeEqual(bufA, bufB);
}

export function generateOtp(): string {
  return String(randomInt(0, 1_000_000)).padStart(6, '0');
}

export function generateRecoveryCodes(): string[] {
  const codes: string[] = [];
  for (let i = 0; i < RECOVERY_CODE_COUNT; i += 1) {
    let code = '';
    for (let j = 0; j < 8; j += 1) code += RECOVERY_ALPHABET[randomInt(0, RECOVERY_ALPHABET.length)];
    codes.push(`${code.slice(0, 4)}-${code.slice(4)}`);
  }
  return codes;
}

export function maskEmail(email: string | null | undefined): string {
  if (!email || !email.includes('@')) return 'email đã đăng ký';
  const [local, domain] = email.split('@');
  const head = local.slice(0, 1);
  return `${head}${'*'.repeat(Math.max(2, Math.min(6, local.length - 1)))}@${domain}`;
}

interface OtpDelivery {
  devCode?: string;
}

/** "Send" the OTP. Replace this with a real email provider in production. */
function deliverOtp(config: Config, user: UserRow, purpose: OtpPurpose, code: string): OtpDelivery {
  const masked = maskEmail(user.email);
  logger.info('otp_sent', { userId: user.id, email: masked, purpose, expiresInSec: OTP_TTL_MS / 1000 });
  if (config.otpDevMode) {
    logger.debug('otp_dev_code', { userId: user.id, purpose, code });
    return { devCode: code };
  }
  return {};
}

async function assertOtpRequestAllowed(db: Db, userId: string, purpose: OtpPurpose): Promise<void> {
  const since = nowMs() - 10 * 60_000;
  const row = await db.one<{ c: number }>(
    'SELECT COUNT(*) AS c FROM otp_challenges WHERE user_id = ? AND purpose = ? AND created_at >= ?',
    [userId, purpose, since],
  );
  if (Number(row?.c ?? 0) >= MAX_CODES_PER_10_MIN) {
    throw new ApiError(429, ErrorCodes.RATE_LIMITED, 'Bạn đã yêu cầu quá nhiều mã, vui lòng thử lại sau');
  }
}

async function createChallenge(
  db: Db,
  config: Config,
  user: UserRow,
  purpose: OtpPurpose,
  context: OtpContext,
): Promise<{ challengeId: string; devCode?: string; expiresAt: number }> {
  await assertOtpRequestAllowed(db, user.id, purpose);
  const now = nowMs();
  // A new code invalidates older unused codes of the same purpose.
  await db.run('UPDATE otp_challenges SET consumed = 1 WHERE user_id = ? AND purpose = ? AND consumed = 0', [
    user.id,
    purpose,
  ]);
  const code = generateOtp();
  const id = uuid();
  const expiresAt = now + OTP_TTL_MS;
  await db.run(
    `INSERT INTO otp_challenges (id, user_id, purpose, code_hash, context, expires_at, attempts, consumed, created_at)
     VALUES (?, ?, ?, ?, ?, ?, 0, 0, ?)`,
    [id, user.id, purpose, otpHash(id, code), JSON.stringify(context ?? {}), expiresAt, now],
  );
  const delivery = deliverOtp(config, user, purpose, code);
  return { challengeId: id, devCode: delivery.devCode, expiresAt };
}

// ---------------------------------------------------------------------------
// Status
// ---------------------------------------------------------------------------

export async function twoFactorStatus(db: Db, userId: string): Promise<TwoFactorStatusDto> {
  const row = await db.one<{ enabled: number; enabled_at: number | null }>(
    'SELECT enabled, enabled_at FROM two_factor WHERE user_id = ?',
    [userId],
  );
  const recovery = await db.one<{ c: number }>(
    'SELECT COUNT(*) AS c FROM recovery_codes WHERE user_id = ? AND used_at IS NULL',
    [userId],
  );
  return {
    enabled: Number(row?.enabled ?? 0) === 1,
    enabledAt: iso(row?.enabled_at ?? null),
    recoveryCodesRemaining: Number(recovery?.c ?? 0),
  };
}

export async function isTwoFactorEnabled(db: Db, userId: string): Promise<boolean> {
  const row = await db.one<{ enabled: number }>('SELECT enabled FROM two_factor WHERE user_id = ?', [userId]);
  return Number(row?.enabled ?? 0) === 1;
}

// ---------------------------------------------------------------------------
// Login challenge
// ---------------------------------------------------------------------------

export interface LoginChallengeResponse {
  requires2fa: true;
  challengeId: string;
  method: 'email';
  expiresInSec: number;
  maskedEmail: string;
  devCode?: string;
}

export async function createLoginChallenge(
  db: Db,
  config: Config,
  user: UserRow,
  context: OtpContext,
): Promise<LoginChallengeResponse> {
  const challenge = await createChallenge(db, config, user, 'login', context);
  const response: LoginChallengeResponse = {
    requires2fa: true,
    challengeId: challenge.challengeId,
    method: 'email',
    expiresInSec: OTP_TTL_MS / 1000,
    maskedEmail: maskEmail(user.email),
  };
  if (challenge.devCode) response.devCode = challenge.devCode;
  return response;
}

async function loadChallenge(db: Db, challengeId: string): Promise<ChallengeRow> {
  const row = await db.one<ChallengeRow>('SELECT * FROM otp_challenges WHERE id = ?', [challengeId]);
  if (!row) throw new ApiError(400, ErrorCodes.OTP_INVALID);
  return row;
}

function assertChallengeUsable(row: ChallengeRow): void {
  if (Number(row.consumed) === 1) throw new ApiError(400, ErrorCodes.OTP_INVALID);
  if (Number(row.expires_at) <= nowMs()) throw new ApiError(400, ErrorCodes.OTP_EXPIRED);
  if (Number(row.attempts) >= OTP_MAX_ATTEMPTS) {
    throw new ApiError(429, ErrorCodes.OTP_ATTEMPTS_EXCEEDED);
  }
}

async function registerWrongAttempt(db: Db, row: ChallengeRow): Promise<never> {
  const attempts = Number(row.attempts) + 1;
  await db.run('UPDATE otp_challenges SET attempts = ? WHERE id = ?', [attempts, row.id]);
  if (attempts >= OTP_MAX_ATTEMPTS) throw new ApiError(429, ErrorCodes.OTP_ATTEMPTS_EXCEEDED);
  throw new ApiError(400, ErrorCodes.OTP_INVALID);
}

/**
 * Verify the code for a login challenge. Returns the user + the device context
 * captured when the password step succeeded.
 */
export async function verifyLoginChallengeCode(
  db: Db,
  challengeId: string,
  rawCode: unknown,
): Promise<{ user: UserRow; context: OtpContext }> {
  const row = await loadChallenge(db, challengeId);
  if (row.purpose !== 'login') throw new ApiError(400, ErrorCodes.OTP_INVALID);
  assertChallengeUsable(row);
  const code = normalizeOtp(rawCode);
  if (!code) throw new ApiError(400, ErrorCodes.OTP_INVALID);

  const isOtp = /^\d{6}$/.test(code);
  const matchHash = isOtp ? otpHash(row.id, code) : recoveryHash(row.user_id, code);
  let matched = safeHexEqual(matchHash, row.code_hash);
  if (!matched && !isOtp) {
    const recovery = await db.one<{ code_hash: string }>(
      'SELECT code_hash FROM recovery_codes WHERE user_id = ? AND code_hash IN (?, ?) AND used_at IS NULL LIMIT 1',
      [row.user_id, recoveryHash(row.user_id, code), legacyRecoveryHash(code)],
    );
    if (recovery) {
      await db.run('UPDATE recovery_codes SET used_at = ? WHERE user_id = ? AND code_hash = ?', [
        nowMs(),
        row.user_id,
        recovery.code_hash,
      ]);
      matched = true;
    }
  }
  if (!matched) await registerWrongAttempt(db, row);

  await db.run('UPDATE otp_challenges SET consumed = 1 WHERE id = ?', [row.id]);
  const user = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [row.user_id]);
  if (!user) throw unauthorized();
  let context: OtpContext = {};
  try {
    context = JSON.parse(row.context) as OtpContext;
  } catch {
    context = {};
  }
  return { user, context };
}

// ---------------------------------------------------------------------------
// Request / verify for enabling & disabling 2FA (authenticated user)
// ---------------------------------------------------------------------------

export async function requestOtpForAuthenticatedUser(
  db: Db,
  config: Config,
  user: UserRow,
  purpose: OtpPurpose,
  context: OtpContext,
): Promise<{ ok: true; purpose: OtpPurpose; expiresInSec: number; maskedEmail: string; devCode?: string }> {
  if (purpose === 'login') throw new ApiError(400, ErrorCodes.VALIDATION_ERROR, 'purpose không hợp lệ');
  const challenge = await createChallenge(db, config, user, purpose, context);
  const response: { ok: true; purpose: OtpPurpose; expiresInSec: number; maskedEmail: string; devCode?: string } = {
    ok: true,
    purpose,
    expiresInSec: OTP_TTL_MS / 1000,
    maskedEmail: maskEmail(user.email),
  };
  if (challenge.devCode) response.devCode = challenge.devCode;
  return response;
}

export async function verifyOtpForPurpose(
  db: Db,
  userId: string,
  purpose: Exclude<OtpPurpose, 'login'>,
  rawCode: unknown,
): Promise<void> {
  const row = await db.one<ChallengeRow>(
    'SELECT * FROM otp_challenges WHERE user_id = ? AND purpose = ? AND consumed = 0 ORDER BY created_at DESC LIMIT 1',
    [userId, purpose],
  );
  if (!row) throw new ApiError(400, ErrorCodes.OTP_INVALID);
  assertChallengeUsable(row);
  const code = normalizeOtp(rawCode);
  if (!/^\d{6}$/.test(code) || !safeHexEqual(otpHash(row.id, code), row.code_hash)) {
    await registerWrongAttempt(db, row);
  }
  await db.run('UPDATE otp_challenges SET consumed = 1 WHERE id = ?', [row.id]);
}

export async function enableTwoFactor(db: Db, userId: string): Promise<{ recoveryCodes: string[] }> {
  const now = nowMs();
  const codes = generateRecoveryCodes();
  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO two_factor (user_id, enabled, enabled_at, updated_at) VALUES (?, 1, ?, ?)
       ON CONFLICT (user_id) DO UPDATE SET enabled = 1, enabled_at = excluded.enabled_at, updated_at = excluded.updated_at`,
      [userId, now, now],
    );
    await tx.run('DELETE FROM recovery_codes WHERE user_id = ?', [userId]);
    for (const code of codes) {
      await tx.run('INSERT INTO recovery_codes (user_id, code_hash, used_at, created_at) VALUES (?, ?, NULL, ?)', [
        userId,
        recoveryHash(userId, code),
        now,
      ]);
    }
    await tx.run('UPDATE otp_challenges SET consumed = 1 WHERE user_id = ? AND purpose = ?', [userId, 'enable']);
  });
  logger.info('2fa_enabled', { userId });
  return { recoveryCodes: codes };
}

export async function disableTwoFactor(db: Db, userId: string): Promise<void> {
  const now = nowMs();
  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO two_factor (user_id, enabled, enabled_at, updated_at) VALUES (?, 0, NULL, ?)
       ON CONFLICT (user_id) DO UPDATE SET enabled = 0, enabled_at = NULL, updated_at = excluded.updated_at`,
      [userId, now],
    );
    await tx.run('DELETE FROM recovery_codes WHERE user_id = ?', [userId]);
    await tx.run('UPDATE otp_challenges SET consumed = 1 WHERE user_id = ?', [userId]);
  });
  logger.info('2fa_disabled', { userId });
}
