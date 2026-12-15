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
import { Router, type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound, unauthorized } from '../lib/errors.ts';
import { clientIp } from '../lib/http.ts';
import { uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';
import { verifyPassword } from '../lib/password.ts';
import { decryptPii } from '../lib/piiVault.ts';
import { parse } from '../lib/validate.ts';
import { createScopedRateLimit } from '../middleware/rateLimit.ts';
import { getFortressTelemetrySnapshot, recordSecurityStrike, unquarantineIp } from '../services/intrusionGuard.ts';
import {
  ADMIN_LOGIN_MAX_FAILURES,
  appendHashChainedAdminAudit,
  clearAdminLoginFailures,
  forceStopRoomFromPortal,
  getActiveIpBan,
  getLiveHoursReport,
  getLiveMonitor,
  getOnlineConnectionsSnapshot,
  getPortalFinanceWatchdog,
  getPortalGiftsStats,
  getPortalMemberDetail,
  getPortalOverview,
  listPortalFeedback,
  listPortalGlobalBroadcasts,
  listPortalIpBans,
  listPortalMembers,
  listPortalReports,
  manualBanPortalIp,
  normalizeIp,
  portalBanMember,
  portalGrantDiamonds,
  portalPublishGlobalBroadcast,
  portalSetMemberVipTier,
  portalUnbanMember,
  recordAdminLoginFailure,
  resolvePortalReport,
  reviewDiamondCashoutFromPortal,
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

interface AdminPortalJwtPayload {
  sub: string;
  aud: 'dnk-admin-portal';
  username: string;
  mfaVerified: true;
  jti?: string;
  iat?: number;
  exp: number;
}

// Server-side JTI revocation store (admin logout immediately invalidates token)
const revokedPortalJtis = new Map<string, number>();
// RFC 6238 §5.2 TOTP replay guard: tracks last used 30s time-step per staff admin
const usedTotpSteps = new Map<string, number>();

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

function verifyAdminPortalJwt(token: string, secret: string): AdminPortalJwtPayload {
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

  if (claims.aud !== 'dnk-admin-portal' || claims.mfaVerified !== true) {
    throw forbidden('Token này không thuộc miền Zero-Trust Admin Portal');
  }
  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof claims.exp !== 'number' || claims.exp <= nowSec) {
    throw unauthorized('Phiên quản trị đã hết hạn');
  }
  if (claims.jti && revokedPortalJtis.has(claims.jti)) {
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
    rpm: 20,
    keyMode: 'ip',
    scope: 'admin_portal_login',
  });
  const portalWriteLimit = createScopedRateLimit(deps.config, {
    rpm: 60,
    keyMode: 'ip',
    scope: 'admin_portal_write',
    writesOnly: true,
  });

  // Enforce permanent IP ban FIRST on every /admin-portal/* API endpoint.
  router.use('/admin-portal', ipBanGuard, portalWriteLimit);

  router.post(
    '/admin-portal/auth/login',
    portalLoginLimit,
    h(async (req, res) => {
      const ip = normalizeIp(clientIp(req));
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
      }>(
        'SELECT id, username, display_name, password_hash, totp_secret, is_active FROM staff_admins WHERE username = ?',
        [uname],
      );

      if (!staff || Number(staff.is_active) !== 1) {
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

      // RFC 6238 §5.2 TOTP replay prevention (strictly enforced in prod or opt-in env)
      const enforceReplay = deps.config.isProd || process.env.ENFORCE_TOTP_REPLAY === 'true';
      if (enforceReplay) {
        const lastUsed = usedTotpSteps.get(staff.id);
        if (lastUsed !== undefined && matchedStep <= lastUsed) {
          await rejectLogin('Mã TOTP bị dùng lại trong cùng chu kỳ', 'Thông tin xác thực quản trị không hợp lệ');
          return;
        }
        usedTotpSteps.set(staff.id, matchedStep);
      }

      await clearAdminLoginFailures(deps.db, ip);

      const nowSec = Math.floor(now / 1000);
      const exp = nowSec + 3600;
      const accessToken = signAdminPortalJwt(
        {
          sub: staff.id,
          aud: 'dnk-admin-portal',
          username: staff.username,
          mfaVerified: true,
          jti: randomBytes(16).toString('hex'),
          iat: nowSec,
          exp,
        },
        deps.config.adminPortalJwtSecret,
      );

      await appendHashChainedAdminAudit(deps.db, {
        adminId: staff.id,
        adminUsername: staff.username,
        action: 'admin_portal_mfa_login',
        targetType: 'staff_admin',
        targetId: staff.id,
        reason: 'Authenticated via Staff RBAC + TOTP MFA',
        ipAddress: ip,
      });

      res.json({
        accessToken,
        expiresIn: 3600,
        admin: {
          id: staff.id,
          username: staff.username,
          displayName: staff.display_name,
        },
      });
    }),
  );

  // Middleware protecting all authenticated Admin Portal routes
  const requirePortalMfa = async (req: Request, _res: Response, next: NextFunction): Promise<void> => {
    try {
      const hdr = req.headers.authorization ?? '';
      if (!hdr.toLowerCase().startsWith('bearer ')) throw unauthorized();
      let claims: AdminPortalJwtPayload;
      try {
        claims = verifyAdminPortalJwt(hdr.slice(7).trim(), deps.config.adminPortalJwtSecret);
      } catch (verifyErr) {
        recordSecurityStrike(clientIp(req), 'forged_jwt_or_admin_probe', req.path, {
          threshold: deps.config.intrusionQuarantineThreshold,
        });
        throw verifyErr;
      }
      if (claims.jti && (await isAccessJtiRevoked(deps.db, claims.jti))) {
        throw unauthorized('Phiên quản trị đã đăng xuất');
      }
      // Live DB active-staff check ensures disabling a staff account revokes access immediately.
      const staff = await deps.db.one<{ is_active: number }>('SELECT is_active FROM staff_admins WHERE id = ?', [
        claims.sub,
      ]);
      if (!staff || Number(staff.is_active) !== 1) {
        throw unauthorized('Tài khoản quản trị đã bị vô hiệu hóa');
      }
      (req as Request & { staffAdmin?: AdminPortalJwtPayload }).staffAdmin = claims;
      next();
    } catch (err) {
      next(err);
    }
  };

  const staffOf = (req: Request): AdminPortalJwtPayload =>
    (req as Request & { staffAdmin: AdminPortalJwtPayload }).staffAdmin;

  // Immediate server-side session revocation on logout
  router.post(
    '/admin-portal/auth/logout',
    requirePortalMfa,
    h(async (req, res) => {
      const admin = staffOf(req);
      if (admin.jti) {
        pruneRevokedJtis(Math.floor(Date.now() / 1000));
        revokedPortalJtis.set(admin.jti, admin.exp);
        await revokeAccessJti(deps.db, {
          jti: admin.jti,
          userId: admin.sub,
          expiresAtMs: admin.exp * 1000,
        });
      }
      await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: 'admin_portal_logout',
        targetType: 'staff_admin',
        targetId: admin.sub,
        reason: 'Manual Zero-Trust portal logout & JTI revocation',
        ipAddress: normalizeIp(clientIp(req)),
      });
      res.json({ ok: true });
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
      const removed = unquarantineIp(targetIp);
      await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: 'fortress_unquarantine_ip',
        targetType: 'ip_address',
        targetId: targetIp,
        reason: body.reason,
        ipAddress: normalizeIp(clientIp(req)),
      });
      res.json({ ok: true, ip: targetIp, removed });
    }),
  );

  router.post(
    '/admin-portal/rooms/:id/force-stop',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      res.json(await forceStopRoomFromPortal(deps.db, staffOf(req), param(req, 'id'), body.reason, clientIp(req)));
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
      res.json(await portalPublishGlobalBroadcast(deps.db, staffOf(req), body, clientIp(req)));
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
      res.json(await upsertPortalPrHost(deps.db, staffOf(req), param(req, 'userId'), body, clientIp(req)));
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
      res.json(await portalBanMember(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req)));
    }),
  );

  router.post(
    '/admin-portal/members/:id/unban',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(reasonOnlySchema, bodyOf(req));
      res.json(await portalUnbanMember(deps.db, staffOf(req), param(req, 'id'), body.reason, clientIp(req)));
    }),
  );

  router.post(
    '/admin-portal/members/:id/diamonds',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(grantDiamondsSchema, bodyOf(req));
      res.json(await portalGrantDiamonds(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req)));
    }),
  );

  router.post(
    '/admin-portal/members/:id/vip',
    requirePortalMfa,
    h(async (req, res) => {
      const body = parse(setVipTierSchema, bodyOf(req));
      res.json(await portalSetMemberVipTier(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req)));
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
      res.json(await resolvePortalReport(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req)));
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
      res.json(await updatePortalFeedbackStatus(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req)));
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
      res.json(await manualBanPortalIp(deps.db, staffOf(req), body.ip, body.reason, clientIp(req)));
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
      res.json(await unbanPortalIp(deps.db, staffOf(req), decodedIp, body.reason, clientIp(req)));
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
      const admin = staffOf(req);
      const coId = param(req, 'id');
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
      res.json(await reviewDiamondCashoutFromPortal(deps.db, staffOf(req), param(req, 'id'), body, clientIp(req)));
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

  // ---- 8. Immutable Audit Ledger & Decree 147 Compliance (Preserved) ----
  router.get(
    '/admin-portal/audit-logs',
    requirePortalMfa,
    h(async (_req, res) => {
      const rows = await deps.db.all<{
        id: string;
        admin_id: string;
        admin_username: string;
        action: string;
        target_type: string;
        target_id: string;
        reason: string;
        ip_address: string;
        metadata_json: string;
        prev_hash: string;
        entry_hash: string;
        created_at: number;
      }>('SELECT * FROM admin_audit_logs ORDER BY created_at ASC, id ASC LIMIT 300');

      res.json({
        items: rows.map((r, idx) => ({
          seqNo: idx + 1,
          id: r.id,
          adminId: r.admin_id,
          adminUsername: r.admin_username,
          action: r.action,
          targetType: r.target_type,
          targetId: r.target_id,
          reason: r.reason,
          ipAddress: r.ip_address,
          metadataJson: JSON.parse(r.metadata_json || '{}'),
          prevHash: r.prev_hash,
          entryHash: r.entry_hash,
          createdAt: Number(r.created_at),
        })),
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
