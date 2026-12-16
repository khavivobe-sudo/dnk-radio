/** Auth routes: Google/email login, 2FA OTP, sessions, refresh, logout, password. */
import { Router, type Request } from 'express';
import { z } from 'zod';
import { ApiError, notFound } from '../lib/errors.ts';
import { accessClaims, clientIp, currentUser } from '../lib/http.ts';
import { logger } from '../lib/logger.ts';
import { parse } from '../lib/validate.ts';
import { appendHashChainedAdminAudit, getEmergencyLockdownState, normalizeIp } from '../services/adminPortalService.ts';
import {
  changeAdminPassword,
  changeOwnPassword,
  devLogin,
  issueSession,
  loginAdmin,
  loginWithGoogle,
  loginWithPassword,
  logout,
  refreshSession,
  registerWithPassword,
  verifyTwoFactorLogin,
} from '../services/auth.ts';
import { listSessions, revokeOtherSessions, revokeSession } from '../services/sessions.ts';
import { disconnectUserSockets } from '../realtime/broadcast.ts';
import {
  disableTwoFactor,
  enableTwoFactor,
  requestOtpForAuthenticatedUser,
  twoFactorStatus,
  verifyOtpForPurpose,
  type OtpPurpose,
} from '../services/twoFactor.ts';
import { writeAudit } from '../services/audit.ts';
import { assertSignupIpQuota, recordSignupIpEvent, verifyTurnstileToken } from '../services/turnstile.ts';
import { getMe } from '../services/users.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';
import { extractVerifiedCfRay } from '../middleware/edgeOriginGuard.ts';
import { requireAuth } from '../middleware/auth.ts';
import { requireAdmin } from '../middleware/admin.ts';
import {
  createAuthRateLimit,
  createLoginRateLimit,
  createOtpRateLimit,
  createOtpVerifyRateLimit,
} from '../middleware/rateLimit.ts';

const deviceFields = {
  deviceId: z.string().min(3).max(200),
  fingerprint: z.string().max(500).optional(),
  platform: z.enum(['android', 'ios', 'web']).optional(),
  appVersion: z.string().max(50).optional(),
};

const googleSchema = z.object({
  idToken: z.string().min(1).max(20000),
  ...deviceFields,
});

const devLoginSchema = z.object({
  email: z.string().min(3).max(200),
  displayName: z.string().max(40).optional(),
  ...deviceFields,
});

const adminLoginSchema = z.object({
  username: z.string().min(1).max(100),
  password: z.string().min(1).max(200),
  cfTurnstileToken: z.string().max(2048).optional(),
  ...deviceFields,
});

// Ordinary users: email + password (works without a Google Cloud project).
const registerSchema = z.object({
  email: z.string().min(5).max(200),
  password: z.string().min(8).max(200),
  displayName: z.string().max(40).optional(),
  cfTurnstileToken: z.string().max(2048).optional(),
  ...deviceFields,
});

// One form for everyone: an email OR a username (the 2 super-admins use username).
const passwordLoginSchema = z.object({
  identifier: z.string().min(1).max(200),
  password: z.string().min(1).max(200),
  cfTurnstileToken: z.string().max(2048).optional(),
  ...deviceFields,
});

const refreshSchema = z.object({ refreshToken: z.string().min(10) });
const logoutSchema = z.object({ refreshToken: z.string().min(10).optional() }).default({});
const changePasswordSchema = z.object({
  currentPassword: z.string().min(1).max(200),
  newPassword: z.string().min(8).max(200),
});
const twoFactorRequestSchema = z.object({ purpose: z.enum(['enable', 'disable']).optional() }).default({});
const twoFactorConfirmSchema = z.object({ code: z.string().min(4).max(32) });
const twoFactorDisableSchema = z.object({
  password: z.string().max(200).optional(),
  code: z.string().min(4).max(32),
});
const verify2faSchema = z.object({
  challengeId: z.string().min(8).max(100),
  code: z.string().min(4).max(32),
});

function requestMeta(req: Request): { ip: string; userAgent: string | null; deviceId?: string } {
  const userAgent = req.headers['user-agent'];
  return { ip: clientIp(req), userAgent: typeof userAgent === 'string' ? userAgent : null };
}

function extractCfRay(req: Request, edgeSecret: string): string | null {
  return extractVerifiedCfRay(req.headers, edgeSecret);
}

export function createAuthRouter(deps: RouteDeps): Router {
  const router = Router();
  const authLimit = createAuthRateLimit(deps.config);
  const loginLimit = createLoginRateLimit(deps.config);
  const otpLimit = createOtpRateLimit(deps.config);
  const otpVerifyLimit = createOtpVerifyRateLimit(deps.config);
  const auth = requireAuth(deps.db);

  router.post(
    '/auth/google',
    authLimit,
    h(async (req, res) => {
      const body = parse(googleSchema, bodyOf(req));
      res.json(await loginWithGoogle(deps.db, deps.config, { ...body, ...requestMeta(req) }));
    }),
  );

  router.post(
    '/auth/dev-login',
    authLimit,
    h(async (req, res) => {
      if (!deps.config.enableDevLogin) throw notFound('Not found');
      const body = parse(devLoginSchema, bodyOf(req));
      res.json(await devLogin(deps.db, deps.config, { ...body, ...requestMeta(req) }));
    }),
  );

  router.post(
    '/auth/admin/login',
    authLimit,
    h(async (req, res) => {
      const body = parse(adminLoginSchema, bodyOf(req));
      const meta = requestMeta(req);
      await verifyTurnstileToken(deps.config, {
        token: body.cfTurnstileToken,
        ip: meta.ip,
        expectedAction: 'admin_login',
      });
      // May return {requires2fa:true, challengeId,…} when the admin has 2FA on.
      res.json(await loginAdmin(deps.db, deps.config, { ...body, ...meta }));
    }),
  );

  // Public non-secret auth security configuration (Cloudflare Turnstile widget state)
  router.get('/auth/security-config', (_req, res) => {
    const turnstileEnabled = Boolean(deps.config.turnstileSecret && deps.config.turnstileSiteKey);
    res.setHeader('Cache-Control', 'no-store');
    res.json({
      turnstileEnabled,
      turnstileSiteKey: deps.config.turnstileSiteKey,
    });
  });

  // ---- email + password (the public, Google-less path) --------------------
  router.post(
    '/auth/register',
    loginLimit,
    h(async (req, res) => {
      const body = parse(registerSchema, bodyOf(req));
      const meta = requestMeta(req);
      await verifyTurnstileToken(deps.config, {
        token: body.cfTurnstileToken,
        ip: meta.ip,
        expectedAction: 'register',
      });
      await assertSignupIpQuota(deps.db, deps.config, meta.ip);
      const session = await registerWithPassword(deps.db, deps.config, { ...body, ...meta });
      await recordSignupIpEvent(deps.db, meta.ip, session.user.id);
      res.json(session);
    }),
  );

  router.post(
    '/auth/login',
    loginLimit,
    h(async (req, res) => {
      const body = parse(passwordLoginSchema, bodyOf(req));
      const meta = requestMeta(req);
      await verifyTurnstileToken(deps.config, {
        token: body.cfTurnstileToken,
        ip: meta.ip,
        expectedAction: 'login',
      });
      // May return {requires2fa:true, challengeId,…} when 2FA is enabled.
      res.json(await loginWithPassword(deps.db, deps.config, { ...body, ...meta }));
    }),
  );

  // ---- 2FA (email OTP) ---------------------------------------------------
  router.post(
    '/auth/2fa/request',
    auth,
    otpLimit,
    h(async (req, res) => {
      const body = parse(twoFactorRequestSchema, bodyOf(req));
      const purpose = (body.purpose ?? 'enable') as Exclude<OtpPurpose, 'login'>;
      const user = currentUser(req);
      const result = await requestOtpForAuthenticatedUser(deps.db, deps.config, user, purpose, {
        deviceId: accessClaims(req)?.deviceId,
        ...requestMeta(req),
      });
      res.json(result);
    }),
  );

  router.post(
    '/auth/2fa/confirm',
    auth,
    otpVerifyLimit,
    h(async (req, res) => {
      const body = parse(twoFactorConfirmSchema, bodyOf(req));
      const user = currentUser(req);
      await verifyOtpForPurpose(deps.db, user.id, 'enable', body.code);
      const result = await enableTwoFactor(deps.db, user.id);
      await writeAudit(deps.db, {
        actorId: user.id,
        action: '2fa_enabled',
        ...requestMeta(req),
        metadata: { recoveryCodes: result.recoveryCodes.length },
      });
      res.json({ ok: true, twoFactorEnabled: true, recoveryCodes: result.recoveryCodes });
    }),
  );

  router.post(
    '/auth/2fa/disable',
    auth,
    otpVerifyLimit,
    h(async (req, res) => {
      const body = parse(twoFactorDisableSchema, bodyOf(req));
      const user = currentUser(req);
      // Bank-grade: a password must be provided when the account has one.
      if (user.password_hash) {
        const { verifyPassword } = await import('../lib/password.ts');
        const ok = await verifyPassword(body.password ?? '', user.password_hash);
        if (!ok) {
          const { badRequest } = await import('../lib/errors.ts');
          throw badRequest('Mật khẩu không đúng', { fields: { password: 'Mật khẩu không đúng' } });
        }
      }
      await verifyOtpForPurpose(deps.db, user.id, 'disable', body.code);
      await disableTwoFactor(deps.db, user.id);
      await writeAudit(deps.db, { actorId: user.id, action: '2fa_disabled', ...requestMeta(req) });
      res.json({ ok: true, twoFactorEnabled: false });
    }),
  );

  router.get(
    '/auth/2fa/status',
    auth,
    h(async (req, res) => {
      res.json(await twoFactorStatus(deps.db, currentUser(req).id));
    }),
  );

  // Public second step of a password login (no bearer token yet).
  router.post(
    '/auth/2fa/verify',
    otpVerifyLimit,
    h(async (req, res) => {
      const body = parse(verify2faSchema, bodyOf(req));
      res.json(await verifyTwoFactorLogin(deps.db, deps.config, { ...body, ...requestMeta(req) }));
    }),
  );

  // ---- sessions ----------------------------------------------------------
  router.get(
    '/auth/sessions',
    auth,
    h(async (req, res) => {
      res.json(await listSessions(deps.db, currentUser(req).id, accessClaims(req)?.sid ?? null));
    }),
  );

  router.delete(
    '/auth/sessions/:id',
    auth,
    h(async (req, res) => {
      const user = currentUser(req);
      const sessionId = param(req, 'id');
      const revoked = await revokeSession(deps.db, user.id, sessionId);
      disconnectUserSockets(user.id, { sessionId, reason: 'session_revoked' });
      await writeAudit(deps.db, {
        actorId: user.id,
        action: 'session_revoked',
        targetType: 'session',
        targetId: sessionId,
        ...requestMeta(req),
        metadata: { current: accessClaims(req)?.sid === sessionId },
      });
      res.json({ ...revoked, current: accessClaims(req)?.sid === sessionId });
    }),
  );

  router.delete(
    '/auth/sessions',
    auth,
    h(async (req, res) => {
      const user = currentUser(req);
      const currentSessionId = accessClaims(req)?.sid ?? null;
      const result = await revokeOtherSessions(deps.db, user.id, currentSessionId);
      disconnectUserSockets(user.id, { exceptSessionId: currentSessionId, reason: 'sessions_revoked' });
      await writeAudit(deps.db, {
        actorId: user.id,
        action: 'sessions_revoked',
        ...requestMeta(req),
        metadata: { revoked: result.revoked },
      });
      res.json(result);
    }),
  );

  // Change own password (any account that has one — admins included).
  router.post(
    '/auth/password',
    auth,
    loginLimit,
    h(async (req, res) => {
      const body = parse(changePasswordSchema, bodyOf(req));
      const user = currentUser(req);
      res.json(await changeOwnPassword(deps.db, user.id, body, requestMeta(req)));
    }),
  );

  router.post(
    '/auth/refresh',
    loginLimit,
    h(async (req, res) => {
      const body = parse(refreshSchema, bodyOf(req));
      const meta = requestMeta(req);
      res.json(
        await refreshSession(deps.db, deps.config, body.refreshToken, {
          ip: meta.ip,
          userAgent: meta.userAgent ?? undefined,
        }),
      );
    }),
  );

  router.get(
    '/auth/me',
    auth,
    h(async (req, res) => {
      res.json(await getMe(deps.db, currentUser(req).id));
    }),
  );

  router.post(
    '/auth/logout',
    auth,
    h(async (req, res) => {
      const body = parse(logoutSchema, bodyOf(req));
      const claims = accessClaims(req);
      res.json(
        await logout(deps.db, currentUser(req).id, body.refreshToken, {
          ...requestMeta(req),
          sessionId: claims?.sid,
          jti: claims?.jti,
          exp: claims?.exp,
        }),
      );
    }),
  );

  router.post(
    '/auth/admin/change-password',
    auth,
    requireAdmin,
    loginLimit,
    h(async (req, res) => {
      const lockdown = await getEmergencyLockdownState(deps.db);
      if (lockdown.freezeLegacyAdminWrites) {
        throw new ApiError(
          503,
          'EMERGENCY_LOCKDOWN_ACTIVE',
          'Đổi mật khẩu quản trị qua API phụ đang bị khóa bởi Chế độ Đóng băng Khẩn cấp (DEFCON Lockdown).',
        );
      }
      const body = parse(changePasswordSchema, bodyOf(req));
      const actor = currentUser(req);
      const result = await changeAdminPassword(deps.db, actor.id, body, requestMeta(req));
      await appendHashChainedAdminAudit(deps.db, {
        adminId: actor.id,
        adminUsername: actor.username,
        action: 'legacy_admin_change_password',
        targetType: 'user',
        targetId: actor.id,
        reason: 'Legacy admin API password change',
        ipAddress: normalizeIp(clientIp(req)),
        cfRay: extractCfRay(req, deps.config.edgeOriginSecret),
        metadata: { source: 'legacy_auth_admin_change_password' },
      }).catch((err) => logger.warn('legacy_admin_audit_mirror_failed', { err: String(err) }));
      res.json(result);
    }),
  );

  // Convenience: re-login with the freshly issued session (used by admin clients).
  router.post(
    '/auth/session/refresh',
    loginLimit,
    h(async (req, res) => {
      const body = parse(refreshSchema, bodyOf(req));
      const meta = requestMeta(req);
      res.json(
        await refreshSession(deps.db, deps.config, body.refreshToken, {
          ip: meta.ip,
          userAgent: meta.userAgent ?? undefined,
        }),
      );
    }),
  );

  return router;
}

export { issueSession };
