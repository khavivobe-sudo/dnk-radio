/**
 * Dedicated Zero-Trust Admin Portal Router (`/api/v1/admin-portal/*`)
 *
 * Strictly isolated from mobile client JWTs:
 *  - Guarded FIRST by persistent DB Permanent IP Ban Firewall (`admin_ip_bans`):
 *    5 failed login attempts within 5 minutes permanently blocks the offending IP
 *    across BOTH `/admin-portal/*` and `/api/v1/admin-portal/*`.
 *  - Authenticates ONLY against `staff_admins` + 6-digit RFC 6238 TOTP MFA.
 *  - Issues short-lived tokens bound to `aud: 'dnk-admin-portal'`.
 *  - Every state-changing action writes an append-only SHA-256 hash-chained row
 *    into `admin_audit_logs` (protected by DB BEFORE UPDATE/DELETE triggers).
 */
import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { isIP } from 'node:net';
import { Router, type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import { nowMs } from '../lib/clock.ts';
import { ApiError, badRequest, forbidden, notFound, unauthorized } from '../lib/errors.ts';
import { clientIp } from '../lib/http.ts';
import { uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';
import { verifyPassword } from '../lib/password.ts';
import { decryptPii } from '../lib/piiVault.ts';
import { parse } from '../lib/validate.ts';
import { extractVerifiedCfRay } from '../middleware/edgeOriginGuard.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { getFortressTelemetrySnapshot, recordSecurityStrike, unquarantineIp } from '../services/intrusionGuard.ts';
import {
  ADMIN_LOGIN_MAX_FAILURES,
  appendHashChainedAdminAudit,
  checkDistributedAdminBruteForce,
  clearAdminLoginFailures,
  forceStopRoomFromPortal,
  getActiveIpBan,
  getEmergencyLockdownState,
  getLiveHoursReport,
  getLiveMonitor,
  getOnlineConnectionsSnapshot,
  getPortalFinanceWatchdog,
  getPortalGiftsStats,
  getPortalMemberDetail,
  getPortalOverview,
  getSecurityCommandCenter,
  listPortalFeedback,
  listPortalGlobalBroadcasts,
  listPortalIpBans,
  listPortalMembers,
  listPortalReports,
  manualBanPortalIp,
  markAdminPortalSessionRevoked,
  normalizeIp,
  portalBanMember,
  portalForceLogoutMember,
  portalGrantDiamonds,
  portalPublishGlobalBroadcast,
  portalSetMemberVipTier,
  portalUnbanMember,
  recordAdminLoginFailure,
  recordAdminPortalSession,
  resolvePortalReport,
  reviewDiamondCashoutFromPortal,
  revokeAdminPortalSession,
  revokeAllAdminPortalSessions,
  runRedTeamSelfDrill,
  setEmergencyLockdownState,
  touchAdminPortalSessionAsync,
  unbanPortalIp,
  updatePortalFeedbackStatus,
  upsertPortalPrHost,
  verifyAdminAuditLogChain,
} from '../services/adminPortalService.ts';
import { syncMbBankTransactions } from '../services/sieuthicodeMb.ts';
import { escapeTelegramHtml, sendTelegramMessage } from '../services/telegramNotify.ts';
import { generateNodeTotp } from '../services/v6SuperApp.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';
import { isAccessJtiRevoked, revokeAccessJti } from '../services/tokenRevocation.ts';

const ADMIN_JWT_ISSUER = 'dnk-admin-control-plane';
const ADMIN_SESSION_TTL_SEC = 3600;
export const ADMIN_SESSION_MAX_AGE_SEC = 8 * 3600; // NIST SP 800-63B AAL3 absolute session max (8 hours)
// Pre-formatted valid scrypt hash used for constant-time anti-enumeration when staff username does not exist
const DUMMY_STAFF_SCRYPT_HASH = `scrypt$16384$8$1$${'a1'.repeat(16)}$${'b2'.repeat(64)}`;

interface AdminPortalJwtPayload {
  iss: 'dnk-admin-control-plane';
  sub: string;
  aud: 'dnk-admin-portal';
  username: string;
  mfaVerified: true;
  ipHash: string;
  uaHash: string;
  authTime: number;
  jti: string;
  iat: number;
  exp: number;
}

// Server-side JTI revocation store (admin logout / hijack detection immediately invalidates token)
const revokedPortalJtis = new Map<string, number>();
// RFC 6238 §5.2 TOTP replay guard: tracks last used 30s time-step per staff admin (backed by DB column)
const usedTotpSteps = new Map<string, number>();

/** Test seam: clears in-memory TOTP step cache to verify DB-backed persistence across restarts. */
export function resetPortalInMemoryTotpCacheForTest(): void {
  usedTotpSteps.clear();
}

/**
 * Derives the cryptographic IP binding key:
 *  - IPv4: exact normalized IPv4 address (strict host lock)
 *  - IPv6: canonical expanded /64 subscriber prefix so RFC 4941 IPv6 privacy-address
 *    host-part rotations do not cause false founder lockouts while still rejecting
 *    stolen JWT replays from any other /64 network.
 */
export function ipBindingKey(rawIp: string): string {
  const ip = normalizeIp(rawIp).toLowerCase();
  if (isIP(ip) !== 6) return ip;
  const zoneStripped = ip.split('%')[0] ?? ip;
  const halves = zoneStripped.split('::');
  const left = halves[0] ? halves[0].split(':').filter(Boolean) : [];
  const rightRaw = halves.length > 1 && halves[1] ? halves[1].split(':').filter(Boolean) : [];
  // Handle embedded IPv4 tail if any (e.g. 64:ff9b::192.0.2.33)
  const expandHextets = (parts: string[]): string[] => {
    const out: string[] = [];
    for (const part of parts) {
      if (part.includes('.')) {
        const octets = part.split('.').map((n) => Number(n));
        if (octets.length === 4 && octets.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)) {
          out.push(((octets[0] << 8) | octets[1]).toString(16).padStart(4, '0'));
          out.push(((octets[2] << 8) | octets[3]).toString(16).padStart(4, '0'));
          continue;
        }
      }
      out.push(part.padStart(4, '0'));
    }
    return out;
  };
  const leftExp = expandHextets(left);
  const rightExp = expandHextets(rightRaw);
  const missing = Math.max(0, 8 - (leftExp.length + rightExp.length));
  const full = halves.length > 1
    ? [...leftExp, ...Array<string>(missing).fill('0000'), ...rightExp]
    : leftExp;
  if (full.length !== 8) return ip;
  return `${full.slice(0, 4).join(':')}::/64`;
}

export function computeContextHash(secret: string, label: string, rawValue: string): string {
  const normalized = label === 'ip' ? ipBindingKey(rawValue) : rawValue;
  return createHmac('sha256', secret).update(`${label}:${normalized}`).digest('hex').slice(0, 24);
}

function normalizedUa(req: Request): string {
  return String(req.headers['user-agent'] ?? '').trim().slice(0, 256);
}

/**
 * RFC 6238 §5.2 monotonic TOTP replay check: rejects any matched 30s time-step
 * equal to or older than the previously accepted step for that staff account.
 */
export function isTotpStepReplayBlocked(
  matchedStep: number,
  lastUsedStep: number | string | null | undefined,
): boolean {
  if (lastUsedStep === null || lastUsedStep === undefined) return false;
  const parsed = Number(lastUsedStep);
  if (!Number.isFinite(parsed)) return false;
  return matchedStep <= parsed;
}

function extractAuthenticatedCfRay(req: Request, edgeSecret: string): string | null {
  return extractVerifiedCfRay(req.headers, edgeSecret);
}

function pruneRevokedJtis(nowSec: number): void {
  if (revokedPortalJtis.size < 256) return;
  for (const [jti, exp] of revokedPortalJtis) {
    if (exp <= nowSec) revokedPortalJtis.delete(jti);
  }
}

function timingSafeStrEqual(a: string, b: string): boolean {
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length !== bufB.length) return false;
  return timingSafeEqual(bufA, bufB);
}

function signAdminPortalJwt(payload: AdminPortalJwtPayload, secret: string): string {
  const hdr = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');
  const bdy = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const sig = createHmac('sha256', secret).update(`${hdr}.${bdy}`).digest('base64url');
  return `${hdr}.${bdy}.${sig}`;
}

export function verifyAdminPortalJwt(token: string, secret: string): AdminPortalJwtPayload {
  if (typeof token !== 'string' || token.length < 20) throw unauthorized('Token quản trị không hợp lệ');
  const parts = token.split('.');
  if (parts.length !== 3) throw unauthorized('Token quản trị không hợp lệ');

  let header: { alg?: string; typ?: string };
  let claims: AdminPortalJwtPayload;
  try {
    header = JSON.parse(Buffer.from(parts[0], 'base64url').toString('utf8')) as { alg?: string; typ?: string };
    claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')) as AdminPortalJwtPayload;
  } catch {
    throw unauthorized('Token quản trị không hợp lệ');
  }
  if (header.alg !== 'HS256') throw unauthorized('Thuật toán token quản trị không hợp lệ');

  const expectedSig = createHmac('sha256', secret)
    .update(`${parts[0]}.${parts[1]}`)
    .digest('base64url');
  if (!timingSafeStrEqual(expectedSig, parts[2])) {
    throw unauthorized('Chữ ký token quản trị không hợp lệ');
  }

  if (
    claims.iss !== ADMIN_JWT_ISSUER ||
    claims.aud !== 'dnk-admin-portal' ||
    claims.mfaVerified !== true ||
    typeof claims.sub !== 'string' ||
    claims.sub.length === 0 ||
    typeof claims.username !== 'string' ||
    claims.username.length === 0 ||
    typeof claims.jti !== 'string' ||
    claims.jti.length < 16 ||
    typeof claims.ipHash !== 'string' ||
    typeof claims.uaHash !== 'string' ||
    typeof claims.authTime !== 'number' ||
    !Number.isFinite(claims.authTime)
  ) {
    throw forbidden('Token này không thuộc miền Zero-Trust Admin Portal');
  }
  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof claims.exp !== 'number' || claims.exp <= nowSec) {
    throw unauthorized('Phiên quản trị đã hết hạn');
  }
  if (revokedPortalJtis.has(claims.jti)) {
    throw unauthorized('Phiên quản trị đã đăng xuất');
  }
  return claims;
}

const loginSchema = z.object({
  username: z.string().min(1).max(60),
  password: z.string().min(1).max(200),
  totpCode: z.string().min(1).max(16),
});

const reviewCashoutSchema = z.object({
  decision: z.enum(['approved', 'rejected']),
  reason: z.string().min(3).max(500),
});

const reasonOnlySchema = z.object({
  reason: z.string().min(3).max(500),
});

const prHostSchema = z.object({
  isActive: z.boolean(),
  tierLabel: z.string().max(80).optional(),
  hourlyRateVnd: z.number().min(0).max(50_000_000).optional(),
  targetHoursDaily: z.number().min(0).max(24).optional(),
  notes: z.string().max(500).optional(),
  reason: z.string().min(3).max(500),
});

const banMemberSchema = z.object({
  reason: z.string().min(3).max(500),
  permanent: z.boolean().optional(),
  days: z.number().int().min(1).max(3650).optional(),
});

const grantDiamondsSchema = z.object({
  amount: z.number().int().min(-1_000_000).max(1_000_000).refine((v) => v !== 0, 'Số kim cương phải khác 0'),
  reason: z.string().min(3).max(500),
});

const setVipTierSchema = z.object({
  vipTier: z.number().int().min(0).max(10),
  reason: z.string().min(3).max(500),
});

const portalGlobalBroadcastSchema = z.object({
  message: z.string().trim().min(1, 'Nội dung thông báo không được trống').max(280, 'Tối đa 280 ký tự'),
  durationMs: z.number().int().min(5000).max(30000).optional(),
  style: z.enum(['imperial_gold', 'royal_crimson', 'celestial_sakura']).optional(),
});

const resolveReportSchema = z.object({
  status: z.enum(['resolved', 'dismissed']),
  action: z.enum(['none', 'warn', 'ban_user', 'stop_room', 'delete_post']).optional(),
  reason: z.string().min(3).max(500),
});

const feedbackStatusSchema = z.object({
  status: z.enum(['open', 'reviewing', 'resolved', 'dismissed']),
  adminNote: z.string().min(3).max(1000),
  notifyUser: z.boolean().optional(),
});

const kycReviewSchema = z.object({
  decision: z
    .enum(['verified', 'approved', 'approve', 'rejected', 'reject'])
    .transform((v): 'verified' | 'rejected' => (v === 'rejected' || v === 'reject' ? 'rejected' : 'verified')),
  reason: z.string().min(3).max(500),
});

const manualIpBanSchema = z.object({
  ip: z.string().min(3).max(64),
  reason: z.string().min(3).max(500),
});

const panicRevokeAllSchema = z.object({
  totpCode: z.string().trim().regex(/^\d{6}$/, 'Bắt buộc nhập mã TOTP 6 chữ số để xác thực Step-Up'),
  reason: z.string().trim().min(3).max(500),
  includeSelf: z.boolean().optional(),
});

const emergencyLockdownSchema = z.object({
  totpCode: z.string().trim().regex(/^\d{6}$/, 'Bắt buộc nhập mã TOTP 6 chữ số để xác thực Step-Up'),
  freezeDiamondGrants: z.boolean(),
  freezeCashouts: z.boolean(),
  freezeLegacyAdminWrites: z.boolean(),
  reason: z.string().trim().min(3).max(500),
});

/** Reusable Express middleware rejecting permanently banned IPs before touching auth or UI. */
export function createAdminIpBanMiddleware(db: RouteDeps['db'], htmlMode = false) {
  return async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const ip = normalizeIp(clientIp(req));
      const ban = await getActiveIpBan(db, ip);
      if (ban) {
        logger.warn('admin_portal_banned_ip_rejected', { ip, path: req.originalUrl });
        if (htmlMode) {
          res
            .status(403)
            .setHeader('Content-Type', 'text/html; charset=utf-8')
            .setHeader('X-Frame-Options', 'DENY')
            .setHeader('X-Content-Type-Options', 'nosniff')
            .setHeader('Cache-Control', 'no-store')
            .setHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'")
            .send(
              `<!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="robots" content="noindex,nofollow"><title>403 — Truy cập bị từ chối</title></head><body style="background:#08070d;color:#f5ede0;font-family:system-ui,sans-serif;display:grid;place-items:center;min-height:100vh;margin:0"><div style="max-width:460px;padding:28px;border-radius:16px;border:1px solid rgba(255,95,118,.4);background:#12101a;text-align:center"><h1 style="color:#ff7b8e;margin-top:0">403 · IP ĐÃ BỊ CHẶN VĨNH VIỄN</h1><p style="color:#c8c0b4;line-height:1.6">Địa chỉ IP này đã bị tường lửa cổng quản trị DNK Radio khóa vĩnh viễn do nhập sai thông tin xác thực quá giới hạn an toàn.</p></div></body></html>`,
            );
          return;
        }
        res.status(403).json({
          error: {
            code: 'IP_PERMANENTLY_BANNED',
            message: 'Địa chỉ IP này đã bị chặn vĩnh viễn khỏi cổng quản trị DNK Radio.',
          },
        });
        return;
      }
      next();
    } catch (err) {
      next(err);
    }
  };
}

export function createAdminPortalRouter(deps: RouteDeps): Router {
  const router = Router();
  const ipBanGuard = createAdminIpBanMiddleware(deps.db, false);
  const portalLoginLimit = createScopedRateLimit(deps.config, {
    rpm: 15,
    keyMode: 'ip',
    scope: 'admin_portal_login',
  });
  const portalWriteLimit = createScopedRateLimit(deps.config, {
    rpm: 60,
    keyMode: 'ip',
    scope: 'admin_portal_write',
    writesOnly: true,
  });
  const portalReadLimit = createScopedRateLimit(deps.config, {
    rpm: 180,
    keyMode: 'ip',
    scope: 'admin_portal_read',
  });

  // Enforce permanent IP ban FIRST on every /admin-portal/* API endpoint.
  router.use('/admin-portal', ipBanGuard, portalReadLimit, portalWriteLimit);

  router.post(
    '/admin-portal/auth/login',
    portalLoginLimit,
    h(async (req, res) => {
      const ip = normalizeIp(clientIp(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const rawBody = bodyOf(req);
      const parsed = loginSchema.safeParse(rawBody);
      if (!parsed.success) {
        const failRes = await recordAdminLoginFailure(
          deps.db,
          ip,
          String((rawBody as Record<string, unknown>)?.username ?? 'invalid_payload'),
          'Dữ liệu đăng nhập không hợp lệ',
        );
        if (failRes.permanentlyBanned) {
          res.status(403).json({
            error: {
              code: 'IP_PERMANENTLY_BANNED',
              message: `IP của bạn đã bị chặn vĩnh viễn do nhập sai quá ${ADMIN_LOGIN_MAX_FAILURES} lần trong 5 phút.`,
            },
          });
          return;
        }
        throw unauthorized('Thông tin xác thực quản trị không hợp lệ');
      }

      const body = parsed.data;
      const uname = body.username.trim().toLowerCase();

      // Distributed multi-IP botnet shield: stops rotating proxy networks from stuffing 4 tries/IP
      const dist = await checkDistributedAdminBruteForce(deps.db, uname, ip);
      if (dist.underAttack) {
        recordSecurityStrike(ip, 'distributed_admin_bruteforce', req.path, {
          threshold: deps.config.intrusionQuarantineThreshold,
        });
        logger.warn('admin_portal_distributed_bruteforce_blocked', {
          ip,
          username: uname,
          distinctIps: dist.distinctIps,
          totalFailures: dist.totalFailures,
        });
        void sendTelegramMessage(
          [
            '🚨 <b>DNK RADIO — PHÁT HIỆN BOTNET ĐA IP DÒ MẬT KHẨU ADMIN</b>',
            `• Tài khoản mục tiêu: <code>${escapeTelegramHtml(uname)}</code>`,
            `• Số IP khác nhau: <b>${dist.distinctIps} IP</b> · Tổng lỗi (15p): <b>${dist.totalFailures}</b>`,
            `• IP chặn mới nhất: <code>${escapeTelegramHtml(ip)}</code>`,
          ].join('\n'),
        ).catch(() => undefined);
        res.setHeader('Retry-After', '900');
        res.status(429).json({
          error: {
            code: 'ADMIN_ACCOUNT_UNDER_ATTACK',
            message:
              'Tài khoản quản trị đang chịu tấn công dò mật khẩu phân tán từ nhiều IP — tạm khóa 15 phút để bảo vệ (IP trong danh sách khôi phục vẫn được phép truy cập).',
          },
        });
        return;
      }

      const rejectLogin = async (reason: string, publicMsg: string): Promise<void> => {
        const failRes = await recordAdminLoginFailure(deps.db, ip, uname, reason);
        logger.warn('admin_portal_login_failed', {
          ip,
          username: uname,
          recentFailures: failRes.recentFailures,
          permanentlyBanned: failRes.permanentlyBanned,
        });
        if (failRes.permanentlyBanned) {
          res.status(403).json({
            error: {
              code: 'IP_PERMANENTLY_BANNED',
              message: `IP của bạn đã bị chặn vĩnh viễn do nhập sai quá ${ADMIN_LOGIN_MAX_FAILURES} lần trong 5 phút.`,
            },
          });
          return;
        }
        res.status(401).json({
          error: {
            code: 'UNAUTHORIZED',
            message: `${publicMsg} (Còn ${failRes.remainingBeforeBan}/${ADMIN_LOGIN_MAX_FAILURES} lần thử trong 5 phút trước khi chặn IP vĩnh viễn).`,
          },
        });
      };

      const staff = await deps.db.one<{
        id: string;
        username: string;
        display_name: string;
        password_hash: string;
        totp_secret: string;
        is_active: number;
        last_totp_step: number | string | null;
      }>(
        'SELECT id, username, display_name, password_hash, totp_secret, is_active, last_totp_step FROM staff_admins WHERE username = ?',
        [uname],
      );

      if (!staff || Number(staff.is_active) !== 1) {
        // Constant-time anti-enumeration: burn equivalent scrypt CPU so invalid usernames match valid timing
        await verifyPassword(body.password, DUMMY_STAFF_SCRYPT_HASH);
        await rejectLogin('Tài khoản staff_admin không tồn tại hoặc bị tắt', 'Thông tin xác thực quản trị không hợp lệ');
        return;
      }

      const pwOk = await verifyPassword(body.password, staff.password_hash);
      if (!pwOk) {
        await rejectLogin('Sai mật khẩu quản trị', 'Thông tin xác thực quản trị không hợp lệ');
        return;
      }

      const totpClean = body.totpCode.trim();
      const now = Date.now();
      const baseStep = Math.floor(now / 1000 / 30);
      let matchedStep: number | null = null;
      if (/^\d{6}$/.test(totpClean)) {
        for (const drift of [-1, 0, 1]) {
          const candidate = generateNodeTotp(staff.totp_secret, (baseStep + drift) * 30_000);
          if (timingSafeStrEqual(candidate, totpClean)) {
            matchedStep = baseStep + drift;
          }
        }
      }
      // Unified error message prevents password-guessing oracle across password vs TOTP.
      if (matchedStep === null) {
        await rejectLogin('Sai mã TOTP 2FA', 'Thông tin xác thực quản trị không hợp lệ');
        return;
      }

      // Atomic RFC 6238 §5.2 persistent TOTP replay prevention (eliminates concurrent TOCTOU
      // race across parallel logins / multi-replica Railway instances & survives restarts).
      const enforceReplay = deps.config.isProd || process.env.ENFORCE_TOTP_REPLAY === 'true';
      if (enforceReplay) {
        const memLastStep = usedTotpSteps.get(staff.id);
        const dbLastStep =
          staff.last_totp_step !== null && staff.last_totp_step !== undefined
            ? Number(staff.last_totp_step)
            : undefined;
        const lastUsed =
          dbLastStep !== undefined && memLastStep !== undefined
            ? Math.max(dbLastStep, memLastStep)
            : (dbLastStep ?? memLastStep);
        if (isTotpStepReplayBlocked(matchedStep, lastUsed)) {
          await rejectLogin('Mã TOTP bị dùng lại trong cùng chu kỳ', 'Thông tin xác thực quản trị không hợp lệ');
          return;
        }
        const claimUpd = await deps.db.run(
          `UPDATE staff_admins
              SET last_login_at = ?, last_login_ip = ?, last_totp_step = ?, updated_at = ?
            WHERE id = ? AND (last_totp_step IS NULL OR last_totp_step < ?)`,
          [now, ip, matchedStep, now, staff.id, matchedStep],
        );
        if (claimUpd.changes !== 1) {
          await rejectLogin('Mã TOTP bị dùng lại đồng thời (race)', 'Thông tin xác thực quản trị không hợp lệ');
          return;
        }
        usedTotpSteps.set(staff.id, matchedStep);
      } else {
        await deps.db.run(
          'UPDATE staff_admins SET last_login_at = ?, last_login_ip = ?, last_totp_step = ?, updated_at = ? WHERE id = ?',
          [now, ip, matchedStep, now, staff.id],
        );
      }

      await clearAdminLoginFailures(deps.db, ip);

      const nowSec = Math.floor(now / 1000);
      const exp = nowSec + ADMIN_SESSION_TTL_SEC;
      const maxSessionExp = nowSec + ADMIN_SESSION_MAX_AGE_SEC;
      const jti = randomBytes(16).toString('hex');
      const ua = normalizedUa(req);
      const accessToken = signAdminPortalJwt(
        {
          iss: ADMIN_JWT_ISSUER,
          sub: staff.id,
          aud: 'dnk-admin-portal',
          username: staff.username,
          mfaVerified: true,
          ipHash: computeContextHash(deps.config.adminPortalJwtSecret, 'ip', ip),
          uaHash: computeContextHash(deps.config.adminPortalJwtSecret, 'ua', ua),
          authTime: nowSec,
          jti,
          iat: nowSec,
          exp,
        },
        deps.config.adminPortalJwtSecret,
      );

      await recordAdminPortalSession(deps.db, {
        jti,
        adminId: staff.id,
        adminUsername: staff.username,
        ipAddress: ip,
        userAgent: ua,
        cfRay,
        expiresAtMs: exp * 1000,
      });

      await appendHashChainedAdminAudit(deps.db, {
        adminId: staff.id,
        adminUsername: staff.username,
        action: 'admin_portal_mfa_login',
        targetType: 'staff_admin',
        targetId: staff.id,
        reason: 'Authenticated via Staff RBAC + TOTP MFA (IP+UA Bound)',
        ipAddress: ip,
        cfRay,
      });

      res.json({
        accessToken,
        expiresIn: ADMIN_SESSION_TTL_SEC,
        expiresAt: exp * 1000,
        maxSessionExpiresAt: maxSessionExp * 1000,
        sessionJti: jti,
        admin: {
          id: staff.id,
          username: staff.username,
          displayName: staff.display_name,
        },
      });
    }),
  );

  // Middleware protecting all authenticated Admin Portal routes (with IP+UA Cryptographic Binding)
  const requirePortalMfa = async (req: Request, _res: Response, next: NextFunction): Promise<void> => {
    try {
      const hdr = req.headers.authorization ?? '';
      if (!hdr.toLowerCase().startsWith('bearer ')) throw unauthorized();
      let claims: AdminPortalJwtPayload;
      try {
        claims = verifyAdminPortalJwt(hdr.slice(7).trim(), deps.config.adminPortalJwtSecret);
      } catch (verifyErr) {
        const msg = verifyErr instanceof Error ? verifyErr.message : '';
        const isExpiredOrLoggedOut =
          msg === 'Phiên quản trị đã hết hạn' || msg === 'Phiên quản trị đã đăng xuất';
        if (!isExpiredOrLoggedOut) {
          recordSecurityStrike(clientIp(req), 'forged_jwt_or_admin_probe', req.path, {
            threshold: deps.config.intrusionQuarantineThreshold,
          });
        }
        throw verifyErr;
      }
      if (await isAccessJtiRevoked(deps.db, claims.jti)) {
        throw unauthorized('Phiên quản trị đã đăng xuất');
      }

      // Cryptographic IP + User-Agent context binding: immediately neutralize stolen JWT replays
      const reqIp = normalizeIp(clientIp(req));
      const reqUa = normalizedUa(req);
      const expectedIpHash = computeContextHash(deps.config.adminPortalJwtSecret, 'ip', reqIp);
      const expectedUaHash = computeContextHash(deps.config.adminPortalJwtSecret, 'ua', reqUa);
      const ipMatched = timingSafeStrEqual(claims.ipHash, expectedIpHash);
      const uaMatched = timingSafeStrEqual(claims.uaHash, expectedUaHash);
      if (!ipMatched || !uaMatched) {
        // Synchronous deduplication: if a browser switches networks (Wi-Fi -> 4G) while
        // firing 4 parallel requests, claim the JTI synchronously BEFORE any `await` so
        // revocation, APT strike (+6), SHA-256 audit, and Telegram alert execute ONCE
        // instead of amplifying into a 24-point false self-quarantine.
        const firstDetection = !revokedPortalJtis.has(claims.jti);
        pruneRevokedJtis(Math.floor(Date.now() / 1000));
        revokedPortalJtis.set(claims.jti, claims.exp);
        if (firstDetection) {
          const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
          await revokeAccessJti(deps.db, {
            jti: claims.jti,
            userId: claims.sub,
            expiresAtMs: claims.exp * 1000,
          });
          await markAdminPortalSessionRevoked(
            deps.db,
            claims.jti,
            !ipMatched ? `hijack_ip_mismatch:${reqIp}` : 'hijack_ua_mismatch',
          );
          recordSecurityStrike(reqIp, 'admin_session_hijack', req.path, {
            threshold: deps.config.intrusionQuarantineThreshold,
          });
          await appendHashChainedAdminAudit(deps.db, {
            adminId: claims.sub,
            adminUsername: claims.username,
            action: 'admin_session_hijack_blocked',
            targetType: 'admin_session',
            targetId: claims.jti.slice(0, 16),
            reason: !ipMatched
              ? 'Tự động hủy phiên: Token Admin bị phát lại từ địa chỉ IP khác!'
              : 'Tự động hủy phiên: Token Admin bị phát lại từ trình duyệt / thiết bị khác!',
            ipAddress: reqIp,
            cfRay,
            metadata: { ipMatched, uaMatched, path: req.path },
          }).catch(() => undefined);
          void sendTelegramMessage(
            [
              '🚨 <b>DNK RADIO — PHÁT HIỆN ĐÁNH CẮP TOKEN ADMIN & ĐÃ HỦY TỨC THÌ</b>',
              `• Tài khoản: <code>${escapeTelegramHtml(claims.username)}</code>`,
              `• IP phát lại: <code>${escapeTelegramHtml(reqIp)}</code>`,
              `• Lý do: ${!ipMatched ? 'Sai địa chỉ IP ràng buộc' : 'Sai dấu vân tay thiết bị (User-Agent)'}`,
            ].join('\n'),
          ).catch(() => undefined);
        }
        throw new ApiError(
          401,
          'SESSION_CONTEXT_MISMATCH',
          'Phát hiện bất thường ngữ cảnh phiên (IP/Thiết bị thay đổi) — Token quản trị đã bị hủy vĩnh viễn để bảo vệ hệ thống!',
        );
      }

      // Live DB active-staff check ensures disabling a staff account revokes access immediately.
      const staff = await deps.db.one<{ is_active: number }>('SELECT is_active FROM staff_admins WHERE id = ?', [
        claims.sub,
      ]);
      if (!staff || Number(staff.is_active) !== 1) {
        throw unauthorized('Tài khoản quản trị đã bị vô hiệu hóa');
      }
      touchAdminPortalSessionAsync(deps.db, claims.jti);
      (req as Request & { staffAdmin?: AdminPortalJwtPayload }).staffAdmin = claims;
      next();
    } catch (err) {
      next(err);
    }
  };

  /** Step-Up 6-digit TOTP verifier with atomic RFC 6238 §5.2 replay protection & failure audit. */
  const verifyStepUpTotp = async (req: Request, admin: AdminPortalJwtPayload, totpCode: string): Promise<void> => {
    const reqIp = normalizeIp(clientIp(req));
    const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
    const staff = await deps.db.one<{ totp_secret: string; is_active: number; last_totp_step: number | string | null }>(
      'SELECT totp_secret, is_active, last_totp_step FROM staff_admins WHERE id = ?',
      [admin.sub],
    );
    if (!staff || Number(staff.is_active) !== 1) {
      throw unauthorized('Tài khoản quản trị đã bị vô hiệu hóa');
    }
    const clean = totpCode.trim();
    const now = Date.now();
    const baseStep = Math.floor(now / 1000 / 30);
    let matchedStep: number | null = null;
    if (/^\d{6}$/.test(clean)) {
      for (const drift of [-1, 0, 1]) {
        const candidate = generateNodeTotp(staff.totp_secret, (baseStep + drift) * 30_000);
        if (timingSafeStrEqual(candidate, clean)) matchedStep = baseStep + drift;
      }
    }
    if (matchedStep === null) {
      recordSecurityStrike(reqIp, 'step_up_mfa_fail', req.path, {
        threshold: deps.config.intrusionQuarantineThreshold,
      });
      await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: 'step_up_mfa_failed',
        targetType: 'security_control_plane',
        targetId: req.path.slice(0, 80),
        reason: 'Xác thực Step-Up TOTP 6 chữ số thất bại (sai mã)',
        ipAddress: reqIp,
        cfRay,
        metadata: { path: req.path },
      }).catch(() => undefined);
      throw new ApiError(403, 'STEP_UP_MFA_FAILED', 'Mã TOTP xác thực Step-Up 6 chữ số không chính xác');
    }

    const enforceReplay = deps.config.isProd || process.env.ENFORCE_TOTP_REPLAY === 'true';
    if (enforceReplay) {
      const memLastStep = usedTotpSteps.get(admin.sub);
      const dbLastStep =
        staff.last_totp_step !== null && staff.last_totp_step !== undefined
          ? Number(staff.last_totp_step)
          : undefined;
      const lastUsed =
        dbLastStep !== undefined && memLastStep !== undefined
          ? Math.max(dbLastStep, memLastStep)
          : (dbLastStep ?? memLastStep);
      if (isTotpStepReplayBlocked(matchedStep, lastUsed)) {
        recordSecurityStrike(reqIp, 'step_up_mfa_fail', req.path, {
          threshold: deps.config.intrusionQuarantineThreshold,
        });
        await appendHashChainedAdminAudit(deps.db, {
          adminId: admin.sub,
          adminUsername: admin.username,
          action: 'step_up_mfa_replay_blocked',
          targetType: 'security_control_plane',
          targetId: req.path.slice(0, 80),
          reason: 'Chặn phát lại mã Step-Up TOTP trong cùng chu kỳ 30 giây (RFC 6238 §5.2)',
          ipAddress: reqIp,
          cfRay,
          metadata: { path: req.path },
        }).catch(() => undefined);
        throw new ApiError(
          403,
          'STEP_UP_TOTP_REPLAYED',
          'Mã TOTP này đã được sử dụng trong chu kỳ 30 giây hiện tại — vui lòng chờ mã 6 số mới để xác thực Step-Up.',
        );
      }
      const claimUpd = await deps.db.run(
        `UPDATE staff_admins
            SET last_totp_step = ?, updated_at = ?
          WHERE id = ? AND (last_totp_step IS NULL OR last_totp_step < ?)`,
        [matchedStep, now, admin.sub, matchedStep],
      );
      if (claimUpd.changes !== 1) {
        throw new ApiError(
          403,
          'STEP_UP_TOTP_REPLAYED',
          'Mã TOTP này đã được sử dụng trong chu kỳ 30 giây hiện tại — vui lòng chờ mã 6 số mới để xác thực Step-Up.',
        );
      }
      usedTotpSteps.set(admin.sub, matchedStep);
    }
  };

  const staffOf = (req: Request): AdminPortalJwtPayload =>
    (req as Request & { staffAdmin: AdminPortalJwtPayload }).staffAdmin;

  // Sliding Zero-Trust session rotation (enforces NIST AAL3 8h absolute max lifetime + one-time JTI rotation)
  router.post(
    '/admin-portal/auth/refresh',
    requirePortalMfa,
    h(async (req, res) => {
      const admin = staffOf(req);
      const ip = normalizeIp(clientIp(req));
      const ua = normalizedUa(req);
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const now = Date.now();
      const nowSec = Math.floor(now / 1000);
      const maxSessionExp = admin.authTime + ADMIN_SESSION_MAX_AGE_SEC;
      if (nowSec >= maxSessionExp) {
        pruneRevokedJtis(nowSec);
        revokedPortalJtis.set(admin.jti, admin.exp);
        await revokeAccessJti(deps.db, {
          jti: admin.jti,
          userId: admin.sub,
          expiresAtMs: admin.exp * 1000,
        });
        await markAdminPortalSessionRevoked(deps.db, admin.jti, 'max_lifetime_reached');
        throw new ApiError(
          401,
          'SESSION_MAX_LIFETIME_REACHED',
          'Phiên quản trị đã đạt giới hạn tối đa 8 giờ — bắt buộc xác thực lại mật khẩu & TOTP 2FA.',
        );
      }
      const exp = Math.min(nowSec + ADMIN_SESSION_TTL_SEC, maxSessionExp);
      const remainingTtl = Math.max(1, exp - nowSec);
      const nextJti = randomBytes(16).toString('hex');

      // Revoke old JTI immediately (one-time rotation)
      pruneRevokedJtis(nowSec);
      revokedPortalJtis.set(admin.jti, admin.exp);
      await revokeAccessJti(deps.db, {
        jti: admin.jti,
        userId: admin.sub,
        expiresAtMs: admin.exp * 1000,
      });
      await markAdminPortalSessionRevoked(deps.db, admin.jti, 'rotated_refresh');

      const accessToken = signAdminPortalJwt(
        {
          iss: ADMIN_JWT_ISSUER,
          sub: admin.sub,
          aud: 'dnk-admin-portal',
          username: admin.username,
          mfaVerified: true,
          ipHash: computeContextHash(deps.config.adminPortalJwtSecret, 'ip', ip),
          uaHash: computeContextHash(deps.config.adminPortalJwtSecret, 'ua', ua),
          authTime: admin.authTime,
          jti: nextJti,
          iat: nowSec,
          exp,
        },
        deps.config.adminPortalJwtSecret,
      );

      await recordAdminPortalSession(deps.db, {
        jti: nextJti,
        adminId: admin.sub,
        adminUsername: admin.username,
        ipAddress: ip,
        userAgent: ua,
        cfRay,
        expiresAtMs: exp * 1000,
      });

      res.json({
        accessToken,
        expiresIn: remainingTtl,
        expiresAt: exp * 1000,
        maxSessionExpiresAt: maxSessionExp * 1000,
        sessionJti: nextJti,
      });
    }),
  );

  // Immediate server-side session revocation on logout
  router.post(
    '/admin-portal/auth/logout',
    requirePortalMfa,
    h(async (req, res) => {
      const admin = staffOf(req);
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      pruneRevokedJtis(Math.floor(Date.now() / 1000));
      revokedPortalJtis.set(admin.jti, admin.exp);
      await revokeAccessJti(deps.db, {
        jti: admin.jti,
        userId: admin.sub,
        expiresAtMs: admin.exp * 1000,
      });
      await markAdminPortalSessionRevoked(deps.db, admin.jti, 'manual_logout');
      await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: 'admin_portal_logout',
        targetType: 'staff_admin',
        targetId: admin.sub,
        reason: 'Manual Zero-Trust portal logout & JTI revocation',
        ipAddress: normalizeIp(clientIp(req)),
        cfRay,
      });
      res.json({ ok: true });
    }),
  );

  // ---- 0. v9.0 Zero-Trust SOC Command Center, Admin Sessions & Emergency DEFCON Lockdown ----
  router.get(
    '/admin-portal/security/command-center',
    requirePortalMfa,
    h(async (req, res) => {
      const admin = staffOf(req);
      res.json(await getSecurityCommandCenter(deps.db, deps.config, admin.jti));
    }),
  );

  router.post(
    '/admin-portal/security/redteam-drill',
    requirePortalMfa,
    h(async (req, res) => {
      const admin = staffOf(req);
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(
        await runRedTeamSelfDrill(
          deps.db,
          deps.config,
          admin,
          {
            verifyPortalJwt: verifyAdminPortalJwt,
            computeContextHash,
            ipBindingKey,
            isTotpStepReplayBlocked,
          },
          clientIp(req),
          cfRay,
        ),
      );
    }),
  );

  router.post(
    '/admin-portal/security/sessions/:jti/revoke',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      const admin = staffOf(req);
      const targetJti = param(req, 'jti');
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const result = await revokeAdminPortalSession(deps.db, admin, targetJti, body.reason, clientIp(req), cfRay);
      revokedPortalJtis.set(result.jti, Math.floor(Date.now() / 1000) + ADMIN_SESSION_TTL_SEC);
      res.json(result);
    }),
  );

  router.post(
    '/admin-portal/security/sessions/revoke-all',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(panicRevokeAllSchema, bodyOf(req));
      const admin = staffOf(req);
      await verifyStepUpTotp(req, admin, body.totpCode);
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const result = await revokeAllAdminPortalSessions(
        deps.db,
        admin,
        { exceptJti: body.includeSelf ? null : admin.jti, reason: body.reason },
        clientIp(req),
        cfRay,
      );
      const expFallback = Math.floor(Date.now() / 1000) + ADMIN_SESSION_TTL_SEC;
      for (const revokedJti of result.revokedJtis) {
        revokedPortalJtis.set(revokedJti, expFallback);
      }
      res.json({ ok: true, revokedCount: result.revokedCount, auditHash: result.auditHash });
    }),
  );

  router.post(
    '/admin-portal/security/lockdown',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(emergencyLockdownSchema, bodyOf(req));
      const admin = staffOf(req);
      await verifyStepUpTotp(req, admin, body.totpCode);
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(
        await setEmergencyLockdownState(
          deps.db,
          admin,
          {
            freezeDiamondGrants: body.freezeDiamondGrants,
            freezeCashouts: body.freezeCashouts,
            freezeLegacyAdminWrites: body.freezeLegacyAdminWrites,
            reason: body.reason,
          },
          clientIp(req),
          cfRay,
        ),
      );
    }),
  );

  // ---- 1. Overview & Live Operations Monitor ----
  router.get(
    '/admin-portal/overview',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await getPortalOverview(deps.db));
    }),
  );

  router.get(
    '/admin-portal/live-monitor',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await getLiveMonitor(deps.db));
    }),
  );

  router.get(
    '/admin-portal/online-connections',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await getOnlineConnectionsSnapshot(deps.db));
    }),
  );

  // ---- 1C. Operation Fortress Security & Anti-Leech Telemetry ----
  router.get(
    '/admin-portal/security-fortress',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await getFortressTelemetrySnapshot(deps.db, deps.config));
    }),
  );

  router.post(
    '/admin-portal/security-fortress/unquarantine',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(manualIpBanSchema, bodyOf(req));
      const admin = staffOf(req);
      const targetIp = normalizeIp(body.ip);
      if (!targetIp || targetIp === 'unknown' || isIP(targetIp) === 0) {
        throw badRequest('Địa chỉ IP không hợp lệ (chỉ chấp nhận IPv4 hoặc IPv6 chuẩn)');
      }
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const removed = unquarantineIp(targetIp);
      await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: 'fortress_unquarantine_ip',
        targetType: 'ip_address',
        targetId: targetIp,
        reason: body.reason,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay,
      });
      res.json({ ok: true, ip: targetIp, removed });
    }),
  );

  router.post(
    '/admin-portal/rooms/:id/force-stop',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await forceStopRoomFromPortal(deps.db, staffOf(req), param(req, 'id'), body.reason, clientIp(req), cfRay));
    }),
  );

  // ---- 1B. v8.1: Admin 15s Server-Wide Live Broadcasts ----
  router.get(
    '/admin-portal/broadcasts/global',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await listPortalGlobalBroadcasts(deps.db));
    }),
  );

  router.post(
    '/admin-portal/broadcasts/global',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(portalGlobalBroadcastSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await portalPublishGlobalBroadcast(deps.db, staffOf(req), body, clientIp(req), cfRay));
    }),
  );

  // ---- 2. Live Hours Attendance & Launch PR Host Payroll ----
  router.get(
    '/admin-portal/live-hours',
    requirePortalMfa,
    h(async (req, res) => {
      const q = queryOf(req);
      res.json(
        await getLiveHoursReport(deps.db, {
          from: typeof q.from === 'string' ? q.from : undefined,
          to: typeof q.to === 'string' ? q.to : undefined,
          q: typeof q.q === 'string' ? q.q : undefined,
          prOnly: q.prOnly === 'true' || q.prOnly === '1',
        }),
      );
    }),
  );

  router.put(
    '/admin-portal/pr-hosts/:userId',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(prHostSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await upsertPortalPrHost(deps.db, staffOf(req), param(req, 'userId'), body, clientIp(req), cfRay));
    }),
  );

  // ---- 3. Full Member Directory & Deep Inspector ----
  router.get(
    '/admin-portal/members',
    requirePortalMfa,
    h(async (req, res) => {
      const q = queryOf(req);
      res.json(
        await listPortalMembers(deps.db, {
          q: typeof q.q === 'string' ? q.q : undefined,
          filter: typeof q.filter === 'string' ? q.filter : undefined,
          sort: typeof q.sort === 'string' ? q.sort : undefined,
          limit: q.limit !== null && q.limit !== undefined ? Number(q.limit) : undefined,
          offset: q.offset !== null && q.offset !== undefined ? Number(q.offset) : undefined,
        }),
      );
    }),
  );

  router.get(
    '/admin-portal/members/:id',
    requirePortalMfa,
    h(async (req, res) => {
      res.json(await getPortalMemberDetail(deps.db, param(req, 'id'), deps.config));
    }),
  );

  router.post(
    '/admin-portal/members/:id/ban',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(banMemberSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await portalBanMember(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req), cfRay));
    }),
  );

  router.post(
    '/admin-portal/members/:id/unban',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await portalUnbanMember(deps.db, staffOf(req), param(req, 'id'), body.reason, clientIp(req), cfRay));
    }),
  );

  router.post(
    '/admin-portal/members/:id/diamonds',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(grantDiamondsSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await portalGrantDiamonds(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req), cfRay));
    }),
  );

  router.post(
    '/admin-portal/members/:id/force-logout',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await portalForceLogoutMember(deps.db, staffOf(req), param(req, 'id'), body.reason, clientIp(req), cfRay));
    }),
  );

  router.post(
    '/admin-portal/members/:id/vip',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(setVipTierSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await portalSetMemberVipTier(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req), cfRay));
    }),
  );

  // Manual Staff Admin review for DJ 18+ KYC submissions (prevents self-approved fake KYC in prod)
  router.post(
    '/admin-portal/members/:id/kyc/review',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(kycReviewSchema, bodyOf(req));
      const admin = staffOf(req);
      const targetId = param(req, 'id');
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const now = nowMs();
      const target = await deps.db.one<{ id: string }>('SELECT id FROM users WHERE id = ?', [targetId]);
      if (!target) throw notFound('Không tìm thấy thành viên');

      const verified = body.decision === 'verified';
      await deps.db.run(
        `UPDATE users
            SET kyc_status = ?,
                age_18_verified = ?,
                kyc_verified_at = ?,
                updated_at = ?
          WHERE id = ?`,
        [body.decision, verified ? 1 : 0, verified ? now : null, now, targetId],
      );
      const auditHash = await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: `kyc_${body.decision}`,
        targetType: 'user',
        targetId,
        reason: body.reason,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay,
      });
      res.json({ ok: true, kycStatus: body.decision, age18Verified: verified, auditHash });
    }),
  );

  // ---- 4. Reports & User Feedback Inbox ----
  router.get(
    '/admin-portal/reports',
    requirePortalMfa,
    h(async (req, res) => {
      const q = queryOf(req);
      res.json(
        await listPortalReports(deps.db, {
          status: typeof q.status === 'string' ? q.status : undefined,
          targetType: typeof q.targetType === 'string' ? q.targetType : undefined,
          limit: q.limit !== null && q.limit !== undefined ? Number(q.limit) : undefined,
        }),
      );
    }),
  );

  router.post(
    '/admin-portal/reports/:id/resolve',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(resolveReportSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await resolvePortalReport(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req), cfRay));
    }),
  );

  router.get(
    '/admin-portal/feedback',
    requirePortalMfa,
    h(async (req, res) => {
      const q = queryOf(req);
      res.json(
        await listPortalFeedback(deps.db, {
          status: typeof q.status === 'string' ? q.status : undefined,
          limit: q.limit !== null && q.limit !== undefined ? Number(q.limit) : undefined,
        }),
      );
    }),
  );

  router.post(
    '/admin-portal/feedback/:id/status',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(feedbackStatusSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await updatePortalFeedbackStatus(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req), cfRay));
    }),
  );

  // ---- 5. Permanent IP Firewall Console ----
  router.get(
    '/admin-portal/ip-bans',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await listPortalIpBans(deps.db));
    }),
  );

  router.post(
    '/admin-portal/ip-bans',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(manualIpBanSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await manualBanPortalIp(deps.db, staffOf(req), body.ip, body.reason, clientIp(req), cfRay));
    }),
  );

  router.post(
    '/admin-portal/ip-bans/:ip/unban',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      let decodedIp: string;
      try {
        decodedIp = decodeURIComponent(param(req, 'ip'));
      } catch {
        throw badRequest('Địa chỉ IP không hợp lệ');
      }
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await unbanPortalIp(deps.db, staffOf(req), decodedIp, body.reason, clientIp(req), cfRay));
    }),
  );

  // ---- 6. Real App Gift Telemetry ----
  router.get(
    '/admin-portal/gifts-stats',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await getPortalGiftsStats(deps.db));
    }),
  );

  // ---- 7. Cashout Approvals (Preserved) ----
  router.get(
    '/admin-portal/cashouts',
    requirePortalMfa,
    h(async (_req, res) => {
      const rows = await deps.db.all<{
        id: string;
        user_id: string;
        username: string;
        kyc_status: string;
        stars_debited: number;
        payout_vnd: number;
        bank_code: string;
        bank_account_masked: string;
        account_holder_name: string | null;
        status: string;
        review_reason: string | null;
        created_at: number;
      }>(
        `SELECT c.id, c.user_id, u.username, u.kyc_status, c.stars_debited, c.payout_vnd,
                c.bank_code, c.bank_account_masked, c.account_holder_name, c.status, c.review_reason, c.created_at
           FROM cashout_requests c
           LEFT JOIN users u ON u.id = c.user_id
          ORDER BY c.created_at DESC
          LIMIT 100`,
      );
      res.json({
        items: rows.map((r) => ({
          id: r.id,
          userId: r.user_id,
          username: r.username,
          kycVerified: r.kyc_status === 'verified',
          starsDebited: Number(r.stars_debited),
          payoutVnd: Number(r.payout_vnd),
          bankCode: r.bank_code,
          bankAccountMasked: decryptPii(r.bank_account_masked, 'pii:bank', r.user_id, deps.config) ?? r.bank_account_masked,
          accountHolderName: decryptPii(r.account_holder_name, 'pii:bank', r.user_id, deps.config) ?? r.account_holder_name,
          status: r.status,
          reviewReason: r.review_reason,
          createdAt: Number(r.created_at),
        })),
      });
    }),
  );

  router.post(
    '/admin-portal/cashouts/:id/review',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reviewCashoutSchema, bodyOf(req));
      if (body.decision === 'approved') {
        const lockdown = await getEmergencyLockdownState(deps.db);
        if (lockdown.freezeCashouts) {
          throw new ApiError(
            503,
            'EMERGENCY_LOCKDOWN_ACTIVE',
            'Hệ thống đang bật ĐÓNG BĂNG KHẨN CẤP duyệt chi rút Sao DJ (DEFCON Lockdown).',
          );
        }
      }
      const admin = staffOf(req);
      const coId = param(req, 'id');
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      const now = nowMs();

      await deps.db.tx(
        async (tx) => {
          const coLockSql =
            tx.driver === 'postgres'
              ? 'SELECT id, user_id, stars_debited, status FROM cashout_requests WHERE id = ? FOR UPDATE'
              : 'SELECT id, user_id, stars_debited, status FROM cashout_requests WHERE id = ?';
          const co = await tx.one<{ id: string; user_id: string; stars_debited: number; status: string }>(
            coLockSql,
            [coId],
          );
          if (!co) throw notFound('Không tìm thấy lệnh rút Sao');
          if (co.status !== 'pending' && co.status !== 'held') {
            throw badRequest('Lệnh rút này đã được xử lý');
          }

          const upd = await tx.run(
            `UPDATE cashout_requests
                SET status = ?, reviewed_by_admin_id = ?, review_reason = ?, reviewed_at = ?
              WHERE id = ? AND status IN ('pending', 'held')`,
            [body.decision, admin.sub, body.reason.trim(), now, coId],
          );
          if (upd.changes !== 1) {
            throw badRequest('Lệnh rút này đã được xử lý');
          }

          if (body.decision === 'rejected') {
            const userLockSql =
              tx.driver === 'postgres'
                ? 'SELECT stars FROM users WHERE id = ? FOR UPDATE'
                : 'SELECT stars FROM users WHERE id = ?';
            const uRow = await tx.one<{ stars: number }>(userLockSql, [co.user_id]);
            const nextStars = Number(uRow?.stars ?? 0) + Number(co.stars_debited);
            const txnId = uuid();
            await tx.run('UPDATE users SET stars = ?, updated_at = ? WHERE id = ?', [nextStars, now, co.user_id]);
            await tx.run(
              `INSERT INTO star_ledger (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
               VALUES (?, ?, 'dj_star', ?, ?, ?, 'cashout_refund', ?, NULL, ?)`,
              [uuid(), txnId, co.user_id, Number(co.stars_debited), nextStars, coId, now],
            );
            await tx.run(
              `INSERT INTO star_ledger (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
               VALUES (?, ?, 'system_cashout_burn', NULL, ?, NULL, 'cashout_refund', ?, NULL, ?)`,
              [uuid(), txnId, -Number(co.stars_debited), coId, now],
            );
          }
        },
        { immediate: true },
      );

      const entryHash = await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: `cashout_${body.decision}`,
        targetType: 'cashout_request',
        targetId: coId,
        reason: body.reason,
        ipAddress: normalizeIp(clientIp(req)),
        cfRay,
      });

      res.json({ ok: true, decision: body.decision, auditHash: entryHash });
    }),
  );

  // ---- 7B. v8.0.0 Finance Watchdog, Whale/Anomaly Monitor & 30% Diamond Buyback Approvals ----
  router.get(
    '/admin-portal/finance-watchdog',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await getPortalFinanceWatchdog(deps.db, deps.config));
    }),
  );

  router.post(
    '/admin-portal/diamond-cashouts/:id/review',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reviewCashoutSchema, bodyOf(req));
      const cfRay = extractAuthenticatedCfRay(req, deps.config.edgeOriginSecret);
      res.json(await reviewDiamondCashoutFromPortal(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req), cfRay));
    }),
  );

  router.post(
    '/admin-portal/finance/sync-mb',
    requirePortalMfa,
    h(async (_req, res) => {
      const result = await syncMbBankTransactions(deps.db, { minIntervalMs: 0 });
      res.json(result);
    }),
  );

  router.post(
    '/admin-portal/finance/test-telegram',
    requirePortalMfa,
    h(async (req, res) => {
      const admin = staffOf(req);
      const totalRow = await deps.db.one<{ s: number }>(
        'SELECT COALESCE(SUM(diamonds), 0) AS s FROM users WHERE COALESCE(is_unlimited_diamonds, 0) = 0 AND deleted_at IS NULL',
      );
      const totalDiamonds = Number(totalRow?.s ?? 0);
      const sent = await sendTelegramMessage(
        [
          `✅ <b>DNK RADIO — KẾT NỐI TELEGRAM THÀNH CÔNG</b>`,
          `• Kích hoạt bởi: <code>${escapeTelegramHtml(admin.username)}</code>`,
          `• Tổng Kim Cương lưu thông hiện tại: <b>${totalDiamonds.toLocaleString('vi-VN')} 💎</b> (~${(totalDiamonds * 1000).toLocaleString('vi-VN')} VNĐ)`,
          `• Thời gian: ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}`,
        ].join('\n'),
      );
      res.json(sent);
    }),
  );

  // ---- 8. Immutable Audit Ledger & Decree 147 Compliance (Latest Contiguous Window) ----
  router.get(
    '/admin-portal/audit-logs',
    requirePortalMfa,
    h(async (req, res) => {
      const q = queryOf(req);
      const limit = Math.max(1, Math.min(500, Number(q.limit ?? 300) || 300));
      const totalRow = await deps.db.one<{ c: number | string }>('SELECT COUNT(*) AS c FROM admin_audit_logs');
      const totalCount = Number(totalRow?.c ?? 0);

      // Fetch the LATEST contiguous `limit` rows and re-order chronologically ASC so:
      //  1. Recent entries are NEVER truncated behind row #300.
      //  2. Adjacent `prevHash -> entryHash` links remain 100% contiguous for Web Crypto verification.
      const rows = await deps.db.all<{
        id: string;
        admin_id: string;
        admin_username: string;
        action: string;
        target_type: string;
        target_id: string;
        reason: string;
        ip_address: string;
        cf_ray: string | null;
        metadata_json: string;
        prev_hash: string;
        entry_hash: string;
        created_at: number;
      }>(
        `SELECT * FROM (
           SELECT id, admin_id, admin_username, action, target_type, target_id,
                  reason, ip_address, cf_ray, metadata_json, prev_hash, entry_hash, created_at
             FROM admin_audit_logs
            ORDER BY created_at DESC, id DESC
            LIMIT ?
         ) AS recent_audits
         ORDER BY created_at ASC, id ASC`,
        [limit],
      );

      const windowStartSeqNo = Math.max(1, totalCount - rows.length + 1);
      res.json({
        totalCount,
        windowStartSeqNo,
        limit,
        items: rows.map((r, idx) => {
          let metadataJson: unknown = {};
          try {
            metadataJson = JSON.parse(r.metadata_json || '{}');
          } catch {
            metadataJson = { _corruptMetadataJson: true };
          }
          return {
            seqNo: windowStartSeqNo + idx,
            id: r.id,
            adminId: r.admin_id,
            adminUsername: r.admin_username,
            action: r.action,
            targetType: r.target_type,
            targetId: r.target_id,
            reason: r.reason,
            ipAddress: r.ip_address,
            cfRay: r.cf_ray ?? null,
            metadataJson,
            prevHash: r.prev_hash,
            entryHash: r.entry_hash,
            createdAt: Number(r.created_at),
          };
        }),
      });
    }),
  );

  router.get(
    '/admin-portal/audit-logs/verify',
    requirePortalMfa,
    h(async (_req, res) => {
      res.json(await verifyAdminAuditLogChain(deps.db));
    }),
  );

  router.get(
    '/admin-portal/compliance/decree147-report',
    requirePortalMfa,
    h(async (_req, res) => {
      const totalUsers = await deps.db.one<{ c: number }>('SELECT COUNT(*) AS c FROM users');
      const verifiedPhone = await deps.db.one<{ c: number }>(
        'SELECT COUNT(*) AS c FROM users WHERE phone_verified_at IS NOT NULL',
      );
      const minorsConsented = await deps.db.one<{ c: number }>(
        'SELECT COUNT(*) AS c FROM users WHERE is_minor_under_16 = 1 AND guardian_verified_at IS NOT NULL',
      );
      const aiBlocked = await deps.db.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM moderation_logs WHERE verdict = 'block'",
      );
      const resolvedReports = await deps.db.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM reports WHERE status = 'resolved'",
      );

      res.json({
        regulation: 'Nghị định 147/2024/NĐ-CP & Quyết định 874/QĐ-BTTTT',
        reportingDeadline: 'Trước ngày 25/11 hằng năm',
        generatedAtIso: new Date().toISOString(),
        metrics: {
          totalAccounts: Number(totalUsers?.c ?? 0),
          verifiedVietnamPhoneAccounts: Number(verifiedPhone?.c ?? 0),
          minorsWithVerifiedGuardian: Number(minorsConsented?.c ?? 0),
          aiAutoBlockedViolations: Number(aiBlocked?.c ?? 0),
          humanResolvedReports: Number(resolvedReports?.c ?? 0),
        },
      });
    }),
  );

  return router;
}
