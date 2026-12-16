/**
 * Auth: Google sign-in, dev login, admin login, JWT access tokens and rotating
 * opaque refresh tokens (hashed at rest, family revocation on reuse).
 */
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { DAY_MS, iso, nowMs } from '../lib/clock.ts';
import { ApiError, ErrorCodes, badRequest, forbidden, unauthorized } from '../lib/errors.ts';
import { randomToken, sha256Hex, uuid } from '../lib/ids.ts';
import { signAccessToken } from '../lib/jwt.ts';
import { hashPassword, verifyPassword, assertPasswordStrength } from '../lib/password.ts';
import { flag, loadUserPrivate, type UserPrivateDto, type UserRow } from '../lib/shapes.ts';
import { verifyGoogleIdToken } from '../lib/googleIdToken.ts';
import { generateUsername, normalizeUsername } from './users.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { createNotification } from './notifications.ts';
import { writeAudit, type AuditAction } from './audit.ts';
import {
  createLoginChallenge,
  isTwoFactorEnabled,
  verifyLoginChallengeCode,
  type LoginChallengeResponse,
  type OtpContext,
} from './twoFactor.ts';
import { logger } from '../lib/logger.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import { disconnectUserSockets } from '../realtime/broadcast.ts';
import { getIo } from '../realtime/io.ts';
import { clearHttpUserPresence, isUserOnline, noteLastSeenDbWritten, presenceChannel } from '../realtime/userPresence.ts';
import { isGhostUser } from '../lib/roles.ts';
import { revokeAccessJti } from './tokenRevocation.ts';
import { LoginThrottle } from '../lib/loginThrottle.ts';

const prodLoginThrottle = new LoginThrottle(8, 10, 10 * 60_000, 15 * 60_000);
const prodAdminThrottle = new LoginThrottle(5, 5, 5 * 60_000, 30 * 60_000);

function assertLoginNotThrottled(config: Config, throttle: LoginThrottle, ip: string | undefined, identifier: string): void {
  if (!config.isProd) return;
  const verdict = throttle.check(ip ?? 'unknown', identifier);
  if (!verdict.allowed) {
    throw new ApiError(
      429,
      ErrorCodes.RATE_LIMITED,
      verdict.reason === 'locked'
        ? 'Tài khoản hoặc IP tạm thời bị khóa do nhập sai nhiều lần. Vui lòng thử lại sau.'
        : 'Bạn đang thao tác quá nhanh. Vui lòng chờ một chút.',
      { retryAfterSec: verdict.retryAfterSec },
    );
  }
}

export interface DeviceInput {
  deviceId?: string;
  fingerprint?: string;
  platform?: string;
  appVersion?: string;
  ip?: string;
  userAgent?: string;
}

export type SessionMeta = DeviceInput & { deviceId: string };

export interface AuthResult {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  user: UserPrivateDto;
}

/** Password logins return an OTP challenge when 2FA is enabled. */
export type LoginResult = AuthResult | LoginChallengeResponse;

interface RefreshTokenRow {
  id: string;
  user_id: string;
  token_hash: string;
  family_id: string;
  device_id: string | null;
  ip: string | null;
  user_agent: string | null;
  platform: string | null;
  app_version: string | null;
  expires_at: number;
  revoked: number;
  revoked_reason?: string | null;
  replaced_by: string | null;
  created_at: number;
  last_used_at: number | null;
}

const MAX_ACCOUNTS_PER_DEVICE_PER_DAY = 3;
const MAX_SESSIONS_PER_USER = 5;
const LOCKOUT_WINDOW_MS = 30 * 60_000;
const DUMMY_AUTH_SCRYPT_HASH = `scrypt$16384$8$1$${'a1'.repeat(16)}$${'b2'.repeat(64)}`;
const accountLockouts = new Map<string, { fails: number; firstAt: number; lockedUntil: number }>();

export function resetAccountLockoutsForTest(): void {
  accountLockouts.clear();
}

function accountLockoutThreshold(config: Config): number {
  const raw = Number(process.env.ACCOUNT_LOCKOUT_THRESHOLD);
  if (Number.isFinite(raw) && raw >= 1) return Math.floor(raw);
  return config.isProd ? 10 : 1000;
}

function assertAccountNotLocked(key: string): void {
  const entry = accountLockouts.get(key);
  if (!entry) return;
  const now = nowMs();
  if (entry.lockedUntil > now) {
    throw new ApiError(429, ErrorCodes.RATE_LIMITED, 'Tài khoản tạm khoá 30 phút do đăng nhập sai nhiều lần');
  }
  if (entry.lockedUntil > 0 && entry.lockedUntil <= now) {
    accountLockouts.delete(key);
  }
}

function recordAccountLoginFailure(config: Config, key: string): void {
  const now = nowMs();
  const limit = accountLockoutThreshold(config);
  const prev = accountLockouts.get(key);
  const fails = prev && now - prev.firstAt < LOCKOUT_WINDOW_MS ? prev.fails + 1 : 1;
  const firstAt = prev && now - prev.firstAt < LOCKOUT_WINDOW_MS ? prev.firstAt : now;
  const lockedUntil = fails >= limit ? now + LOCKOUT_WINDOW_MS : 0;
  accountLockouts.set(key, { fails, firstAt, lockedUntil });
}

function maxAccountsPerIpPerDay(config: Config): number {
  const raw = Number(process.env.MAX_ACCOUNTS_PER_IP_PER_DAY);
  if (Number.isFinite(raw) && raw > 0) return Math.floor(raw);
  return config.isProd ? 5 : 1000;
}

/** Max 5 new accounts per IP per 24h (configurable) — stops mass-registration farms. */
async function assertIpAccountLimit(db: Db, config: Config, ip: string | undefined): Promise<void> {
  if (!ip) return;
  const max = maxAccountsPerIpPerDay(config);
  const row = await db.one<{ n: number }>(
    'SELECT COUNT(*) AS n FROM signup_ips WHERE ip = ? AND created_at >= ?',
    [ip, nowMs() - DAY_MS],
  );
  if (Number(row?.n ?? 0) >= max) {
    logger.warn('signup_ip_limit', { ip, max });
    throw new ApiError(429, ErrorCodes.RATE_LIMITED, 'Mạng này đã đăng ký quá nhiều tài khoản trong 24 giờ. Vui lòng thử lại sau.', {
      maxAccounts: max,
    });
  }
}

async function recordSignup(db: Db, userId: string, ip: string | undefined, deviceId: string, fingerprint?: string): Promise<void> {
  await db.run(
    'INSERT INTO signup_ips (id, ip, user_id, device_id, fingerprint, created_at) VALUES (?, ?, ?, ?, ?, ?)',
    [uuid(), ip ?? 'unknown', userId, deviceId, fingerprint ?? null, nowMs()],
  );
}

/** Keep at most 5 live sessions per user; the oldest login families are signed out. */
async function enforceSessionCap(db: Db, userId: string): Promise<void> {
  const rows = await db.all<{ family_id: string; last: number }>(
    `SELECT family_id, MAX(created_at) AS last FROM refresh_tokens
      WHERE user_id = ? AND revoked = 0 AND expires_at > ?
      GROUP BY family_id ORDER BY last DESC`,
    [userId, nowMs()],
  );
  for (const old of rows.slice(MAX_SESSIONS_PER_USER)) {
    await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE family_id = ?', [old.family_id]);
  }
}

export function assertDeviceId(deviceId: unknown): string {
  if (typeof deviceId !== 'string' || deviceId.trim().length < 3 || deviceId.length > 200) {
    throw badRequest('deviceId là bắt buộc (3-200 ký tự)');
  }
  return deviceId.trim();
}

async function assertDeviceNotBanned(db: Db, deviceId: string): Promise<void> {
  const banned = await db.one('SELECT 1 AS x FROM banned_devices WHERE device_id = ?', [deviceId]);
  if (banned) throw new ApiError(403, ErrorCodes.DEVICE_BLOCKED);
}

async function assertDeviceAccountLimit(db: Db, deviceId: string): Promise<void> {
  const since = nowMs() - DAY_MS;
  const rows = await db.all<{ user_id: string }>(
    'SELECT DISTINCT user_id FROM devices WHERE device_id = ? AND created_at >= ?',
    [deviceId, since],
  );
  if (rows.length >= MAX_ACCOUNTS_PER_DEVICE_PER_DAY) {
    throw new ApiError(
      429,
      ErrorCodes.RATE_LIMITED,
      'Thiết bị này đã đăng ký quá nhiều tài khoản trong 24 giờ',
      { maxAccounts: MAX_ACCOUNTS_PER_DEVICE_PER_DAY },
    );
  }
}

async function recordDevice(
  db: Db,
  userId: string,
  input: DeviceInput,
  deviceId: string,
): Promise<{ isNew: boolean }> {
  const now = nowMs();
  const existing = await db.one('SELECT id FROM devices WHERE user_id = ? AND device_id = ?', [userId, deviceId]);
  await db.run(
    `INSERT INTO devices (id, user_id, device_id, fingerprint, platform, app_version, created_at, last_seen_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT (user_id, device_id) DO UPDATE SET
       last_seen_at = excluded.last_seen_at,
       fingerprint = excluded.fingerprint,
       platform = excluded.platform,
       app_version = excluded.app_version`,
    [uuid(), userId, deviceId, input.fingerprint ?? null, input.platform ?? null, input.appVersion ?? null, now, now],
  );
  await db.run('UPDATE users SET last_seen_at = ? WHERE id = ?', [now, userId]);
  return { isNew: !existing };
}

async function createRefreshToken(
  db: Db,
  config: Config,
  userId: string,
  meta: Partial<DeviceInput>,
  familyId?: string,
): Promise<{ token: string; id: string }> {
  const token = `rt_${randomToken(32)}`;
  const id = uuid();
  const now = nowMs();
  await db.run(
    `INSERT INTO refresh_tokens
       (id, user_id, token_hash, family_id, device_id, ip, user_agent, platform, app_version, expires_at, revoked, replaced_by, created_at, last_used_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NULL, ?, NULL)`,
    [
      id,
      userId,
      sha256Hex(token),
      familyId ?? id,
      meta.deviceId ?? null,
      meta.ip ?? null,
      String(meta.userAgent ?? '').slice(0, 500) || null,
      meta.platform ?? null,
      meta.appVersion ?? null,
      now + config.refreshTtlDays * DAY_MS,
      now,
    ],
  );
  return { token, id };
}

async function issueSessionWithId(
  db: Db,
  config: Config,
  user: UserRow,
  meta: Partial<DeviceInput>,
): Promise<{ result: AuthResult; sessionId: string }> {
  const refresh = await createRefreshToken(db, config, user.id, meta);
  const access = signAccessToken(
    { id: user.id, role: user.role, username: user.username },
    { deviceId: meta.deviceId ?? undefined, sessionId: refresh.id },
  );
  const privateUser = await loadUserPrivate(db, user.id);
  if (!privateUser) throw unauthorized();
  return {
    sessionId: refresh.id,
    result: {
      accessToken: access.token,
      refreshToken: refresh.token,
      expiresIn: access.expiresIn,
      user: privateUser,
    },
  };
}

export async function issueSession(
  db: Db,
  config: Config,
  user: UserRow,
  meta: Partial<DeviceInput>,
): Promise<AuthResult> {
  return (await issueSessionWithId(db, config, user, meta)).result;
}

function platformLabel(platform: string | undefined): string {
  switch ((platform ?? '').toLowerCase()) {
    case 'android':
      return 'Android';
    case 'ios':
      return 'iOS';
    case 'web':
      return 'Web';
    default:
      return 'Thiết bị mới';
  }
}

/**
 * Record the device, issue the session, write the audit row and (for a device
 * seen for the first time) create the “đăng nhập mới từ thiết bị lạ” alert.
 */
async function completeLogin(
  db: Db,
  config: Config,
  user: UserRow,
  meta: SessionMeta,
  auditAction: AuditAction,
): Promise<AuthResult> {
  const { isNew } = await recordDevice(db, user.id, meta, meta.deviceId);
  const { result, sessionId } = await issueSessionWithId(db, config, user, meta);
  if (config.singleActiveSession) {
    await db.run(
      "UPDATE refresh_tokens SET revoked = 1, revoked_reason = 'replaced' WHERE user_id = ? AND family_id <> ? AND revoked = 0",
      [user.id, sessionId],
    );
    disconnectUserSockets(user.id, { exceptSessionId: sessionId, reason: 'session_replaced' });
  } else {
    await enforceSessionCap(db, user.id);
  }
  await writeAudit(db, {
    actorId: user.id,
    action: auditAction,
    ip: meta.ip ?? null,
    userAgent: meta.userAgent ?? null,
    metadata: {
      deviceId: meta.deviceId,
      platform: meta.platform ?? null,
      appVersion: meta.appVersion ?? null,
      newDevice: isNew,
    },
  });
  if (isNew) {
    await createNotification(db, {
      userId: user.id,
      type: 'login',
      title: 'Đăng nhập mới từ thiết bị lạ',
      body: `${platformLabel(meta.platform)} · ${meta.ip ?? 'không rõ IP'}`,
      data: {
        deviceId: meta.deviceId,
        platform: meta.platform ?? null,
        appVersion: meta.appVersion ?? null,
        ip: meta.ip ?? null,
        at: iso(nowMs()),
      },
    });
  }
  return result;
}

/** Password step succeeded — return an OTP challenge instead of tokens when 2FA is on. */
async function maybeTwoFactorChallenge(
  db: Db,
  config: Config,
  user: UserRow,
  meta: SessionMeta,
): Promise<LoginChallengeResponse | null> {
  if (!(await isTwoFactorEnabled(db, user.id))) return null;
  const context: OtpContext = {
    deviceId: meta.deviceId,
    fingerprint: meta.fingerprint,
    platform: meta.platform,
    appVersion: meta.appVersion,
    ip: meta.ip,
    userAgent: meta.userAgent,
  };
  const challenge = await createLoginChallenge(db, config, user, context);
  await writeAudit(db, {
    actorId: user.id,
    action: 'login_2fa_challenge',
    ip: meta.ip ?? null,
    userAgent: meta.userAgent ?? null,
    metadata: { challengeId: challenge.challengeId, deviceId: meta.deviceId },
  });
  return challenge;
}

function ensureNotDeleted(user: UserRow): void {
  if (user.deleted_at) {
    throw new ApiError(403, ErrorCodes.ACCOUNT_DELETED);
  }
}

function ensureNotBanned(user: UserRow): void {
  ensureNotDeleted(user);
  if (flag(user.is_banned)) {
    throw new ApiError(403, ErrorCodes.ACCOUNT_BANNED, 'Tài khoản của bạn đã bị khóa', {
      reason: user.ban_reason ?? null,
      until: user.ban_expires_at ?? null,
    });
  }
}

async function findUserByEmail(db: Db, email: string): Promise<UserRow | null> {
  return db.one<UserRow>('SELECT * FROM users WHERE email = ?', [email.toLowerCase()]);
}

async function createUser(
  db: Db,
  input: {
    email: string;
    displayName?: string;
    provider: 'google' | 'admin' | 'email';
    usernameSeed?: string;
    passwordHash?: string | null;
  },
): Promise<UserRow> {
  const now = nowMs();
  const username = await generateUsername(db, input.usernameSeed ?? input.email.split('@')[0] ?? 'user');
  const displayName = (sanitizeText(input.displayName ?? '') || username).slice(0, 40);
  const id = uuid();
  await db.run(
    `INSERT INTO users (id, username, email, display_name, bio, avatar_url, cover_url, role, provider,
      password_hash, diamonds, coins, is_unlimited_diamonds, ghost_mode, is_banned, ban_reason, ban_expires_at,
      level, xp, created_at, last_seen_at, updated_at)
     VALUES (?, ?, ?, ?, '', NULL, NULL, 'user', ?, ?, 0, 0, 0, 0, 0, NULL, NULL, 1, 0, ?, ?, ?)`,
    [
      id,
      username,
      input.email.toLowerCase(),
      displayName,
      input.provider,
      input.passwordHash ?? null,
      now,
      now,
      now,
    ],
  );
  const row = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [id]);
  if (!row) throw new ApiError(500, ErrorCodes.INTERNAL, 'Không thể tạo người dùng');
  return row;
}

// ---------------------------------------------------------------------------
// Google
// ---------------------------------------------------------------------------

export async function loginWithGoogle(
  db: Db,
  config: Config,
  input: { idToken: string; deviceId: string; fingerprint?: string; platform?: string; appVersion?: string; ip?: string; userAgent?: string },
): Promise<AuthResult> {
  const deviceId = assertDeviceId(input.deviceId);
  await assertDeviceNotBanned(db, deviceId);
  const payload = await verifyGoogleIdToken(input.idToken);

  let user = await findUserByEmail(db, payload.email);
  if (!user) {
    await assertDeviceAccountLimit(db, deviceId);
    await assertIpAccountLimit(db, config, input.ip);
    user = await createUser(db, {
      email: payload.email,
      displayName: payload.name,
      provider: 'google',
      usernameSeed: payload.email.split('@')[0],
    });
    await recordSignup(db, user.id, input.ip, deviceId, input.fingerprint);
    if (payload.picture && isSafeMediaUrlString(payload.picture, { allowRelativeUploads: false, allowHttpInDev: false })) {
      await db.run('UPDATE users SET avatar_url = ? WHERE id = ?', [payload.picture.slice(0, 500), user.id]);
    }
    logger.info('user_registered', { userId: user.id, provider: 'google' });
  }
  ensureNotBanned(user);
  return completeLogin(db, config, user, { ...input, deviceId }, 'google_login');
}

// ---------------------------------------------------------------------------
// Dev login (QA harness) — gated by ENABLE_DEV_LOGIN
// ---------------------------------------------------------------------------

export async function devLogin(
  db: Db,
  config: Config,
  input: {
    email: string;
    displayName?: string;
    deviceId: string;
    fingerprint?: string;
    platform?: string;
    appVersion?: string;
    ip?: string;
    userAgent?: string;
  },
): Promise<AuthResult> {
  const deviceId = assertDeviceId(input.deviceId);
  await assertDeviceNotBanned(db, deviceId);
  const email = input.email.trim().toLowerCase();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) throw badRequest('Email không hợp lệ');

  let user = await findUserByEmail(db, email);
  if (!user) {
    await assertDeviceAccountLimit(db, deviceId);
    user = await createUser(db, { email, displayName: input.displayName, provider: 'google' });
    logger.info('user_registered', { userId: user.id, provider: 'dev-login' });
  }
  ensureNotBanned(user);
  if (input.displayName && input.displayName.trim() && user.display_name !== input.displayName.trim()) {
    await db.run('UPDATE users SET display_name = ? WHERE id = ?', [(sanitizeText(input.displayName) || user.username).slice(0, 40), user.id]);
    user = (await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [user.id]))!;
  }
  return completeLogin(db, config, user, { ...input, deviceId }, 'dev_login');
}

// ---------------------------------------------------------------------------
// Admin password login
// ---------------------------------------------------------------------------

export async function loginAdmin(
  db: Db,
  config: Config,
  input: {
    username: string;
    password: string;
    deviceId: string;
    fingerprint?: string;
    platform?: string;
    appVersion?: string;
    ip?: string;
    userAgent?: string;
  },
): Promise<LoginResult> {
  const deviceId = assertDeviceId(input.deviceId);
  await assertDeviceNotBanned(db, deviceId);
  const username = normalizeUsername(input.username);
  assertLoginNotThrottled(config, prodAdminThrottle, input.ip, username);
  const meta: SessionMeta = { ...input, deviceId };
  const user = await db.one<UserRow>('SELECT * FROM users WHERE username = ?', [username]);
  if (!user || (user.role !== 'admin' && user.role !== 'superadmin') || !user.password_hash) {
    await verifyPassword(input.password, DUMMY_AUTH_SCRYPT_HASH);
    if (config.isProd) prodAdminThrottle.fail(input.ip ?? 'unknown', username);
    await writeAudit(db, {
      action: 'login_failed',
      ip: input.ip ?? null,
      userAgent: input.userAgent ?? null,
      metadata: { flow: 'admin_login', username, deviceId },
    });
    throw unauthorized('Sai tên đăng nhập hoặc mật khẩu');
  }
  const ok = await verifyPassword(input.password, user.password_hash);
  if (!ok) {
    if (config.isProd) prodAdminThrottle.fail(input.ip ?? 'unknown', username);
    logger.warn('admin_login_failed', { username });
    await writeAudit(db, {
      actorId: user.id,
      action: 'login_failed',
      ip: input.ip ?? null,
      userAgent: input.userAgent ?? null,
      metadata: { flow: 'admin_login', username, deviceId },
    });
    throw unauthorized('Sai tên đăng nhập hoặc mật khẩu');
  }
  if (config.isProd) prodAdminThrottle.success(username);
  ensureNotBanned(user);
  const challenge = await maybeTwoFactorChallenge(db, config, user, meta);
  if (challenge) return challenge;
  logger.info('admin_login', { userId: user.id, username: user.username });
  return completeLogin(db, config, user, meta, 'admin_login');
}

// ---------------------------------------------------------------------------
// Email + password (ordinary users — works without a Google Cloud project)
// ---------------------------------------------------------------------------

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

export async function registerWithPassword(
  db: Db,
  config: Config,
  input: {
    email: string;
    password: string;
    displayName?: string;
    deviceId: string;
    fingerprint?: string;
    platform?: string;
    appVersion?: string;
    ip?: string;
    userAgent?: string;
  },
): Promise<AuthResult> {
  const deviceId = assertDeviceId(input.deviceId);
  await assertDeviceNotBanned(db, deviceId);
  const email = input.email.trim().toLowerCase();
  if (!EMAIL_RE.test(email)) {
    throw badRequest('Email không hợp lệ', { fields: { email: 'Email không hợp lệ' } });
  }
  assertPasswordStrength(input.password);

  const existing = await findUserByEmail(db, email);
  if (existing) {
    throw new ApiError(409, ErrorCodes.CONFLICT, 'Email này đã được đăng ký. Hãy đăng nhập hoặc dùng Google.', {
      fields: { email: 'Email đã được đăng ký' },
    });
  }

  await assertDeviceAccountLimit(db, deviceId);
  await assertIpAccountLimit(db, config, input.ip);
  const passwordHash = await hashPassword(input.password);
  const user = await createUser(db, {
    email,
    displayName: input.displayName,
    provider: 'email',
    passwordHash,
  });
  await recordSignup(db, user.id, input.ip, deviceId, input.fingerprint);
  logger.info('user_registered', { userId: user.id, provider: 'email' });
  return completeLogin(db, config, user, { ...input, deviceId }, 'login');
}

/**
 * Single sign-in form for everyone: pass an email address **or** a username.
 * The two seeded super-admins (`thuyduy`, `chubosua`) simply use their username
 * here — that is what makes them "special" without exposing a separate admin UI.
 */
export async function loginWithPassword(
  db: Db,
  config: Config,
  input: {
    identifier: string;
    password: string;
    deviceId: string;
    fingerprint?: string;
    platform?: string;
    appVersion?: string;
    ip?: string;
    userAgent?: string;
  },
): Promise<LoginResult> {
  const deviceId = assertDeviceId(input.deviceId);
  await assertDeviceNotBanned(db, deviceId);
  const raw = input.identifier.trim();
  if (!raw) throw badRequest('Vui lòng nhập email hoặc tên đăng nhập');
  // Support `@username` handles cleanly (the app displays usernames as `@handle`
  // everywhere). Only treat as an email lookup when `@` appears after index 0.
  const handleWithoutAt = raw.startsWith('@') && !raw.slice(1).includes('@') ? raw.slice(1) : null;
  const isEmailLookup = handleWithoutAt === null && raw.includes('@');
  const lookupKey = isEmailLookup ? raw.toLowerCase() : normalizeUsername(handleWithoutAt ?? raw);
  if (!lookupKey) throw badRequest('Vui lòng nhập email hoặc tên đăng nhập');
  assertAccountNotLocked(lookupKey);
  assertLoginNotThrottled(config, prodLoginThrottle, input.ip, lookupKey);
  const meta: SessionMeta = { ...input, deviceId };

  const user = isEmailLookup
    ? await findUserByEmail(db, raw)
    : await db.one<UserRow>('SELECT * FROM users WHERE username = ?', [lookupKey]);

  if (!user || !user.password_hash) {
    await verifyPassword(input.password, DUMMY_AUTH_SCRYPT_HASH);
    if (config.isProd) prodLoginThrottle.fail(input.ip ?? 'unknown', lookupKey);
    await writeAudit(db, {
      action: 'login_failed',
      ip: input.ip ?? null,
      userAgent: input.userAgent ?? null,
      metadata: { flow: 'password_login', identifier: raw.slice(0, 200), deviceId },
    });
    // Same message for "unknown user" and "wrong password" (no account probing).
    throw unauthorized('Sai email/tên đăng nhập hoặc mật khẩu');
  }
  const ok = await verifyPassword(input.password, user.password_hash);
  if (!ok) {
    recordAccountLoginFailure(config, lookupKey);
    if (config.isProd) prodLoginThrottle.fail(input.ip ?? 'unknown', lookupKey);
    logger.warn('password_login_failed', { userId: user.id });
    await writeAudit(db, {
      actorId: user.id,
      action: 'login_failed',
      ip: input.ip ?? null,
      userAgent: input.userAgent ?? null,
      metadata: { flow: 'password_login', deviceId },
    });
    throw unauthorized('Sai email/tên đăng nhập hoặc mật khẩu');
  }
  accountLockouts.delete(lookupKey);
  if (config.isProd) prodLoginThrottle.success(lookupKey);
  ensureNotBanned(user);
  const challenge = await maybeTwoFactorChallenge(db, config, user, meta);
  if (challenge) return challenge;
  logger.info('password_login', { userId: user.id, role: user.role });
  return completeLogin(db, config, user, meta, 'login');
}

/**
 * Second step of a 2FA login: verify the OTP/recovery code and issue the session
 * using the device context captured during the password step.
 */
export async function verifyTwoFactorLogin(
  db: Db,
  config: Config,
  input: { challengeId: string; code: string; ip?: string; userAgent?: string },
): Promise<AuthResult> {
  try {
    const { user, context } = await verifyLoginChallengeCode(db, input.challengeId, input.code);
    ensureNotBanned(user);
    const meta: SessionMeta = {
      deviceId: context.deviceId ?? `2fa-${user.id.slice(0, 8)}`,
      fingerprint: context.fingerprint,
      platform: context.platform,
      appVersion: context.appVersion,
      ip: context.ip ?? input.ip,
      userAgent: context.userAgent ?? input.userAgent,
    };
    const result = await completeLogin(db, config, user, meta, 'login_2fa_success');
    logger.info('login_2fa_success', { userId: user.id });
    return result;
  } catch (err) {
    await writeAudit(db, {
      action: 'login_2fa_failed',
      ip: input.ip ?? null,
      userAgent: input.userAgent ?? null,
      metadata: { challengeId: input.challengeId, code: (err as { code?: string })?.code ?? 'ERROR' },
    });
    throw err;
  }
}

// ---------------------------------------------------------------------------
// Change own password (works for ANY account that has a password)
// ---------------------------------------------------------------------------

export async function changeOwnPassword(
  db: Db,
  userId: string,
  input: { currentPassword: string; newPassword: string },
  meta: { ip?: string; userAgent?: string } = {},
): Promise<{ ok: true }> {
  const user = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
  if (!user) throw unauthorized();
  ensureNotDeleted(user);
  if (!user.password_hash) {
    throw badRequest('Tài khoản này đăng nhập bằng Google, chưa có mật khẩu để đổi');
  }
  const ok = await verifyPassword(input.currentPassword, user.password_hash);
  if (!ok) {
    throw badRequest('Mật khẩu hiện tại không đúng', {
      fields: { currentPassword: 'Mật khẩu hiện tại không đúng' },
    });
  }
  assertPasswordStrength(input.newPassword);
  if (input.currentPassword === input.newPassword) {
    throw badRequest('Mật khẩu mới phải khác mật khẩu hiện tại');
  }
  const passwordHash = await hashPassword(input.newPassword);
  await db.run('UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?', [
    passwordHash,
    nowMs(),
    userId,
  ]);
  // Every other device must sign in again; the caller gets a fresh session.
  await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND revoked = 0', [userId]);
  await writeAudit(db, {
    actorId: userId,
    action: 'password_changed',
    ip: meta.ip ?? null,
    userAgent: meta.userAgent ?? null,
  });
  logger.info('password_changed', { userId });
  disconnectUserSockets(userId, { reason: 'password_changed' });
  return { ok: true };
}
// ---------------------------------------------------------------------------
// Refresh / logout
// ---------------------------------------------------------------------------

export async function refreshSession(
  db: Db,
  config: Config,
  refreshToken: string,
  meta: { ip?: string; userAgent?: string } = {},
): Promise<{ accessToken: string; refreshToken: string; expiresIn: number }> {
  if (typeof refreshToken !== 'string' || refreshToken.length < 10) throw unauthorized('Refresh token không hợp lệ');
  const tokenHash = sha256Hex(refreshToken);
  const now = nowMs();

  // Atomic rotation inside immediate/locked transaction prevents concurrent
  // double-refresh race conditions from minting two live token chains.
  // NOTE: On reuse detection we MUST return `{ reused: true }` rather than
  // throwing inside `db.tx`, otherwise the rollback would undo the family-wide
  // revocation!
  const outcome = await db.tx(
    async (tx) => {
      const lockSql =
        tx.driver === 'postgres'
          ? 'SELECT * FROM refresh_tokens WHERE token_hash = ? FOR UPDATE'
          : 'SELECT * FROM refresh_tokens WHERE token_hash = ?';
      const row = await tx.one<RefreshTokenRow>(lockSql, [tokenHash]);
      if (!row) throw unauthorized('Refresh token không hợp lệ');
      if (flag(row.revoked)) {
        if (row.revoked_reason === 'replaced') {
          return { replaced: true as const };
        }
        // Token reuse => assume theft, revoke the whole rotation family & commit.
        await tx.run('UPDATE refresh_tokens SET revoked = 1 WHERE family_id = ?', [row.family_id]);
        logger.warn('refresh_token_reuse', { userId: row.user_id, familyId: row.family_id });
        return { replaced: false as const, reused: true as const };
      }
      if (row.expires_at <= now) throw unauthorized('Refresh token đã hết hạn');

      const user = await tx.one<UserRow>('SELECT * FROM users WHERE id = ?', [row.user_id]);
      if (!user) throw unauthorized();
      ensureNotBanned(user);

      const freshIp = meta.ip && meta.ip !== 'unknown' ? meta.ip : (row.ip ?? undefined);
      const freshUa = meta.userAgent && meta.userAgent.length > 0 ? meta.userAgent : (row.user_agent ?? undefined);
      const created = await createRefreshToken(
        tx,
        config,
        user.id,
        {
          deviceId: row.device_id ?? undefined,
          ip: freshIp,
          userAgent: freshUa,
          platform: row.platform ?? undefined,
          appVersion: row.app_version ?? undefined,
        },
        row.family_id,
      );
      const updated = await tx.run(
        'UPDATE refresh_tokens SET revoked = 1, replaced_by = ?, last_used_at = ? WHERE id = ? AND revoked = 0',
        [created.id, now, row.id],
      );
      if (updated.changes !== 1) {
        await tx.run('UPDATE refresh_tokens SET revoked = 1 WHERE family_id = ?', [row.family_id]);
        logger.warn('refresh_token_reuse', { userId: row.user_id, familyId: row.family_id });
        return { replaced: false as const, reused: true as const };
      }
      await tx.run('UPDATE users SET last_seen_at = ? WHERE id = ?', [now, user.id]);
      await tx.run('UPDATE refresh_tokens SET last_used_at = ? WHERE id = ?', [now, created.id]);
      return { replaced: false as const, reused: false as const, row, user, rotated: created };
    },
    { immediate: true },
  );

  if (outcome.replaced) {
    throw new ApiError(401, ErrorCodes.SESSION_REPLACED, 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.');
  }
  if (outcome.reused) {
    throw unauthorized('Refresh token đã được sử dụng lại, vui lòng đăng nhập lại');
  }

  const access = signAccessToken(
    { id: outcome.user.id, role: outcome.user.role, username: outcome.user.username },
    { deviceId: outcome.row.device_id ?? undefined, sessionId: outcome.row.family_id },
  );
  return { accessToken: access.token, refreshToken: outcome.rotated.token, expiresIn: access.expiresIn };
}

export async function logout(
  db: Db,
  userId: string,
  refreshToken?: string,
  meta: { ip?: string; userAgent?: string; sessionId?: string; jti?: string; exp?: number } = {},
): Promise<{ ok: true; loggedOutAt: string }> {
  const at = nowMs();
  // Always persist the active access token's JTI server-side so replaying it
  // immediately returns 401 on BOTH HTTP and Socket.IO (even if refreshToken is omitted).
  if (typeof meta.jti === 'string' && meta.jti.length > 0) {
    const expiresAtMs = typeof meta.exp === 'number' && Number.isFinite(meta.exp)
      ? meta.exp * 1000
      : at + 3_600_000;
    await revokeAccessJti(db, { jti: meta.jti, userId, expiresAtMs });
  }
  let revokedAnyFamily = false;
  if (typeof refreshToken === 'string' && refreshToken.length > 0) {
    const row = await db.one<RefreshTokenRow>('SELECT * FROM refresh_tokens WHERE token_hash = ? AND user_id = ?', [
      sha256Hex(refreshToken),
      userId,
    ]);
    if (row) {
      await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE family_id = ?', [row.family_id]);
      revokedAnyFamily = true;
    }
  }
  if (typeof meta.sessionId === 'string' && meta.sessionId.length > 0) {
    await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND family_id = ?', [
      userId,
      meta.sessionId,
    ]);
    revokedAnyFamily = true;
  }
  if (!revokedAnyFamily) {
    await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND revoked = 0', [userId]);
  }
  // Persist exact logout / last-active timestamp so offline duration counts accurately from logout.
  await db.run('UPDATE users SET last_seen_at = ?, last_logout_at = ?, updated_at = ? WHERE id = ?', [
    at,
    at,
    at,
    userId,
  ]);
  clearHttpUserPresence(userId);
  noteLastSeenDbWritten(userId, at);
  // Immediately sever any live Socket.IO session tied to this logged-out session.
  disconnectUserSockets(userId, { sessionId: meta.sessionId ?? null, reason: 'logout' });
  // Notify presence watchers immediately (even for HTTP-only sessions that had no open socket).
  if (!isUserOnline(userId)) {
    const uRow = await db.one<{ role: string; ghost_mode: number }>('SELECT role, ghost_mode FROM users WHERE id = ?', [
      userId,
    ]);
    if (uRow && !isGhostUser(uRow)) {
      getIo()?.to(presenceChannel(userId)).emit('user:presence', {
        userId,
        online: false,
        lastSeenAt: at,
        lastLogoutAt: at,
        serverTimeMs: at,
      });
    }
  }
  await writeAudit(db, {
    actorId: userId,
    action: 'logout',
    ip: meta.ip ?? null,
    userAgent: meta.userAgent ?? null,
    metadata: meta.sessionId ? { sessionId: meta.sessionId, loggedOutAt: at } : { loggedOutAt: at },
  });
  return { ok: true, loggedOutAt: new Date(at).toISOString() };
}

// ---------------------------------------------------------------------------
// Password change (admins)
// ---------------------------------------------------------------------------

export async function changeAdminPassword(
  db: Db,
  userId: string,
  input: { currentPassword: string; newPassword: string },
  meta: { ip?: string; userAgent?: string } = {},
): Promise<{ ok: true }> {
  const user = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
  if (!user) throw unauthorized();
  ensureNotDeleted(user);
  if (!user.password_hash) throw badRequest('Tài khoản này không đăng nhập bằng mật khẩu');
  const ok = await verifyPassword(input.currentPassword, user.password_hash);
  if (!ok) throw badRequest('Mật khẩu hiện tại không đúng', { fields: { currentPassword: 'Mật khẩu hiện tại không đúng' } });
  assertPasswordStrength(input.newPassword);
  if (input.currentPassword === input.newPassword) throw badRequest('Mật khẩu mới phải khác mật khẩu hiện tại');
  const passwordHash = await hashPassword(input.newPassword);
  await db.run('UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?', [passwordHash, nowMs(), userId]);
  // Force re-login on all devices.
  await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND revoked = 0', [userId]);
  disconnectUserSockets(userId, { reason: 'admin_password_changed' });
  await writeAudit(db, {
    actorId: userId,
    action: 'password_changed',
    ip: meta.ip ?? null,
    userAgent: meta.userAgent ?? null,
    metadata: { scope: 'admin' },
  });
  logger.info('admin_password_changed', { userId });
  return { ok: true };
}

/** Ban / unban helpers used by the admin control room. */
export async function setBannedDevice(db: Db, deviceId: string, reason: string): Promise<void> {
  await db.run('INSERT INTO banned_devices (device_id, reason, created_at) VALUES (?, ?, ?) ON CONFLICT (device_id) DO NOTHING', [
    deviceId,
    reason,
    nowMs(),
  ]);
}

export async function revokeAllSessions(db: Db, userId: string): Promise<void> {
  await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND revoked = 0', [userId]);
  disconnectUserSockets(userId, { reason: 'sessions_revoked' });
}

export { forbidden };
