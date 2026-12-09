/**
 * Cloudflare Turnstile Canonical Verification & Per-IP 24h Signup Cap
 *
 * Defends `/api/v1/auth/register` and `/api/v1/auth/login` against bot farms,
 * credential stuffing, and automated account creation:
 *  - Per-IP 24h signup cap (`signup_ip_events`, default 3/IP/24h -> 429 SIGNUP_QUOTA_EXCEEDED)
 *  - Canonical Turnstile `siteverify` (8s timeout, `success === true`, action check,
 *    approved hostname allowlist, single-use token replay rejection, fail-closed whenever
 *    `TURNSTILE_SECRET` is configured).
 */
import { createHash } from 'node:crypto';
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { ApiError } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { recordSecurityStrike } from './intrusionGuard.ts';

const WINDOW_24H_MS = 24 * 60 * 60 * 1000;
const TURNSTILE_VERIFY_URL = 'https://challenges.cloudflare.com/turnstile/v0/siteverify';
const REPLAY_TTL_MS = 10 * 60 * 1000;
const MAX_TURNSTILE_TOKEN_LENGTH = 2048;

// Production hostname allowlist MUST NEVER include localhost or 127.0.0.1.
const PROD_APPROVED_TURNSTILE_HOSTS = new Set([
  'app.dunukha.store',
  'dunukha.store',
  'www.dunukha.store',
  'admin.dunukha.store',
]);

const DEV_APPROVED_TURNSTILE_HOSTS = new Set([
  'localhost',
  '127.0.0.1',
  'example.com',
  'dummy.siteverify.local',
]);

const consumedTokenHashes = new Map<string, number>();

function pruneConsumedTokens(now: number): void {
  if (consumedTokenHashes.size < 2000) return;
  for (const [hash, exp] of consumedTokenHashes) {
    if (exp <= now) consumedTokenHashes.delete(hash);
  }
  while (consumedTokenHashes.size > 20_000) {
    const oldest = consumedTokenHashes.keys().next().value;
    if (oldest === undefined) break;
    consumedTokenHashes.delete(oldest);
  }
}

export function resetTurnstileReplayCache(): void {
  consumedTokenHashes.clear();
}

export interface TurnstileVerifyResult {
  verified: boolean;
  bypassed: boolean;
  hostname?: string;
  action?: string;
}

type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

let customTurnstileFetch: FetchLike | null = null;

/** Test-only hook to mock Cloudflare Turnstile `siteverify` without outbound network. */
export function setTurnstileFetchForTest(impl: FetchLike | null): void {
  customTurnstileFetch = impl;
}

/**
 * Verifies a Cloudflare Turnstile response token canonically (fail-closed when
 * `config.turnstileSecret` is configured).
 */
export async function verifyTurnstileToken(
  config: Config,
  input: {
    token: string | null | undefined;
    ip: string;
    expectedAction?: string;
  },
): Promise<TurnstileVerifyResult> {
  const secret = config.turnstileSecret.trim();
  if (!secret) {
    return { verified: true, bypassed: true };
  }

  const token = typeof input.token === 'string' ? input.token.trim() : '';
  if (!token || token.length > MAX_TURNSTILE_TOKEN_LENGTH) {
    recordSecurityStrike(input.ip, 'turnstile_fail', `/auth/${input.expectedAction ?? 'verify'}`, {
      threshold: config.intrusionQuarantineThreshold,
    });
    throw new ApiError(403, 'TURNSTILE_REQUIRED', 'Vui lòng hoàn tất xác minh bảo mật Cloudflare Turnstile');
  }

  const now = nowMs();
  const tokenHash = createHash('sha256').update(token, 'utf8').digest('hex');
  const existingExp = consumedTokenHashes.get(tokenHash);
  if (existingExp !== undefined && existingExp > now) {
    recordSecurityStrike(input.ip, 'turnstile_fail', `/auth/${input.expectedAction ?? 'verify'}`, {
      threshold: config.intrusionQuarantineThreshold,
    });
    throw new ApiError(403, 'TURNSTILE_REPLAY', 'Mã xác minh Turnstile đã được sử dụng, vui lòng tải lại thử thách mới');
  }
  consumedTokenHashes.set(tokenHash, now + REPLAY_TTL_MS);
  pruneConsumedTokens(now);

  const fetchImpl: FetchLike =
    !config.isProd && config.env === 'test' && customTurnstileFetch !== null ? customTurnstileFetch : fetch;

  let data: {
    success?: boolean;
    hostname?: string;
    action?: string;
    'error-codes'?: string[];
  };
  try {
    const form = new URLSearchParams();
    form.set('secret', secret);
    form.set('response', token);
    if (input.ip && input.ip !== 'unknown') {
      form.set('remoteip', input.ip);
    }

    const response = await fetchImpl(TURNSTILE_VERIFY_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: form.toString(),
      signal: AbortSignal.timeout(8_000),
    });

    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }
    data = (await response.json()) as typeof data;
  } catch {
    recordSecurityStrike(input.ip, 'turnstile_fail', `/auth/${input.expectedAction ?? 'verify'}`, {
      threshold: config.intrusionQuarantineThreshold,
    });
    throw new ApiError(403, 'TURNSTILE_FAILED', 'Không thể xác minh bảo mật Cloudflare Turnstile, vui lòng thử lại');
  }

  if (data.success !== true) {
    recordSecurityStrike(input.ip, 'turnstile_fail', `/auth/${input.expectedAction ?? 'verify'}`, {
      threshold: config.intrusionQuarantineThreshold,
    });
    throw new ApiError(403, 'TURNSTILE_FAILED', 'Xác minh bảo mật Cloudflare Turnstile thất bại');
  }

  const host = typeof data.hostname === 'string' ? data.hostname.trim().toLowerCase() : '';
  const hostAllowed =
    PROD_APPROVED_TURNSTILE_HOSTS.has(host) ||
    (!config.isProd && DEV_APPROVED_TURNSTILE_HOSTS.has(host));
  if (!hostAllowed) {
    recordSecurityStrike(input.ip, 'turnstile_fail', `/auth/${input.expectedAction ?? 'verify'}`, {
      threshold: config.intrusionQuarantineThreshold,
    });
    throw new ApiError(403, 'TURNSTILE_HOSTNAME_MISMATCH', 'Tên miền xác minh Turnstile không hợp lệ');
  }

  if (input.expectedAction) {
    const actualAction = typeof data.action === 'string' ? data.action.trim() : '';
    if (actualAction !== input.expectedAction) {
      recordSecurityStrike(input.ip, 'turnstile_fail', `/auth/${input.expectedAction}`, {
        threshold: config.intrusionQuarantineThreshold,
      });
      throw new ApiError(403, 'TURNSTILE_ACTION_MISMATCH', 'Hành động xác minh Turnstile không khớp');
    }
  }

  return { verified: true, bypassed: false, hostname: host, action: data.action };
}

/**
 * Enforces max `config.signupIpDailyLimit` registrations per IP in a rolling 24h window.
 */
export async function assertSignupIpQuota(db: Db, config: Config, rawIp: string): Promise<void> {
  const limit = config.signupIpDailyLimit;
  if (limit <= 0) return;

  const ip = (rawIp || 'unknown').trim().slice(0, 64) || 'unknown';
  const now = nowMs();
  const since = now - WINDOW_24H_MS;
  const stats = await db.one<{ c: number | string; oldest_at: number | string | null }>(
    `SELECT COUNT(*) AS c, MIN(created_at) AS oldest_at
       FROM signup_ip_events
      WHERE ip = ? AND created_at >= ?`,
    [ip, since],
  );
  const count = Number(stats?.c ?? 0);
  if (count >= limit) {
    const oldestAt = stats?.oldest_at !== null && stats?.oldest_at !== undefined ? Number(stats.oldest_at) : now;
    const retryAfterSec = Math.max(60, Math.ceil((oldestAt + WINDOW_24H_MS - now) / 1000));
    throw new ApiError(
      429,
      'SIGNUP_QUOTA_EXCEEDED',
      `Địa chỉ IP này đã đạt giới hạn tạo tối đa ${limit} tài khoản mới trong 24 giờ. Vui lòng thử lại sau.`,
      { retryAfterSec, limit, count },
    );
  }
}

/** Persists a successful signup event for IP-level rolling 24h anti-bot tracking. */
export async function recordSignupIpEvent(db: Db, rawIp: string, userId: string): Promise<void> {
  const ip = (rawIp || 'unknown').trim().slice(0, 64) || 'unknown';
  await db.run(
    `INSERT INTO signup_ip_events (id, ip, user_id, created_at)
     VALUES (?, ?, ?, ?)`,
    [uuid(), ip, userId, nowMs()],
  );
}
