/**
 * Dedicated Zero-Trust Admin Portal Router (`/api/v1/admin-portal/*`)
 *
 * Strictly isolated from mobile client JWTs:
 *  - Authenticates ONLY against `staff_admins` + 6-digit RFC 6238 TOTP MFA.
 *  - Issues short-lived tokens bound to `aud: 'dnk-admin-portal'`.
 *  - Every state-changing action writes an append-only SHA-256 hash-chained row
 *    into `admin_audit_logs` (protected by DB BEFORE UPDATE/DELETE triggers).
 */
import { createHash, createHmac } from 'node:crypto';
import { Router, type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound, unauthorized } from '../lib/errors.ts';
import { clientIp } from '../lib/http.ts';
import { uuid } from '../lib/ids.ts';
import { verifyPassword } from '../lib/password.ts';
import { LoginThrottle } from '../lib/loginThrottle.ts';
import { rateLimited } from '../lib/errors.ts';
import { logger } from '../lib/logger.ts';
import { parse } from '../lib/validate.ts';
import { generateNodeTotp } from '../services/v6SuperApp.ts';
import { bodyOf, h, param, type RouteDeps } from './helpers.ts';

interface AdminPortalJwtPayload {
  sub: string;
  aud: 'dnk-admin-portal';
  username: string;
  mfaVerified: true;
  exp: number;
}

function signAdminPortalJwt(payload: AdminPortalJwtPayload, secret: string): string {
  const hdr = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');
  const bdy = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const sig = createHmac('sha256', secret).update(`${hdr}.${bdy}`).digest('base64url');
  return `${hdr}.${bdy}.${sig}`;
}

function verifyAdminPortalJwt(token: string, secret: string): AdminPortalJwtPayload {
  const parts = token.split('.');
  if (parts.length !== 3) throw unauthorized('Token quản trị không hợp lệ');
  const expectedSig = createHmac('sha256', secret)
    .update(`${parts[0]}.${parts[1]}`)
    .digest('base64url');
  if (expectedSig !== parts[2]) throw unauthorized('Chữ ký token quản trị không hợp lệ');

  const claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')) as AdminPortalJwtPayload;
  if (claims.aud !== 'dnk-admin-portal' || !claims.mfaVerified) {
    throw forbidden('Token này không thuộc miền Zero-Trust Admin Portal');
  }
  if (claims.exp <= Math.floor(Date.now() / 1000)) {
    throw unauthorized('Phiên quản trị đã hết hạn');
  }
  return claims;
}

async function appendHashChainedAdminAudit(
  db: RouteDeps['db'],
  entry: {
    adminId: string;
    adminUsername: string;
    action: string;
    targetType: string;
    targetId: string;
    reason: string;
    ipAddress: string;
    metadata?: Record<string, unknown>;
  },
): Promise<string> {
  if (entry.reason.trim().length < 3) {
    throw badRequest('Bắt buộc ghi rõ lý do kiểm toán (tối thiểu 3 ký tự)');
  }
  const prev = await db.one<{ entry_hash: string }>(
    'SELECT entry_hash FROM admin_audit_logs ORDER BY created_at DESC LIMIT 1',
  );
  const prevHash = prev?.entry_hash ?? 'GENESIS_AUDIT_HASH';
  const id = `aud_${uuid()}`;
  const createdAt = nowMs();
  const metadataJson = entry.metadata ?? {};

  const canonical = JSON.stringify({
    prevHash,
    id,
    adminId: entry.adminId,
    adminUsername: entry.adminUsername,
    action: entry.action,
    targetType: entry.targetType,
    targetId: entry.targetId,
    reason: entry.reason.trim(),
    ipAddress: entry.ipAddress,
    createdAt,
    metadataJson,
  });

  const entryHash = createHash('sha256').update(canonical).digest('hex');

  await db.run(
    `INSERT INTO admin_audit_logs (
      id, admin_id, admin_username, action, target_type, target_id, reason, ip_address, cf_ray, metadata_json, prev_hash, entry_hash, created_at
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?)`,
    [
      id,
      entry.adminId,
      entry.adminUsername,
      entry.action,
      entry.targetType,
      entry.targetId,
      entry.reason.trim(),
      entry.ipAddress,
      JSON.stringify(metadataJson),
      prevHash,
      entryHash,
      createdAt,
    ],
  );
  return entryHash;
}

const loginSchema = z.object({
  username: z.string().min(3).max(40),
  password: z.string().min(8).max(200),
  totpCode: z.string().length(6),
});

const reviewCashoutSchema = z.object({
  decision: z.enum(['approved', 'rejected']),
  reason: z.string().min(3).max(500),
});

export function createAdminPortalRouter(deps: RouteDeps): Router {
  const router = Router();
  const throttle = new LoginThrottle(5, 10);

  router.post(
    '/admin-portal/auth/login',
    h(async (req, res) => {
      const body = parse(loginSchema, bodyOf(req));
      const ip = clientIp(req);
      const uname = body.username.trim().toLowerCase();
      const verdict = throttle.check(ip, uname);
      if (!verdict.allowed) {
        logger.warn('admin_portal_login_blocked', { ip, username: uname, reason: verdict.reason });
        res.setHeader('Retry-After', String(verdict.retryAfterSec));
        throw rateLimited(verdict.retryAfterSec);
      }
      const failed = (): never => {
        const n = throttle.fail(ip, uname);
        logger.warn('admin_portal_login_failed', { ip, username: uname, recentFailures: n });
        throw unauthorized('Thông tin xác thực quản trị không hợp lệ');
      };
      const staff = await deps.db.one<{
        id: string;
        username: string;
        display_name: string;
        password_hash: string;
        totp_secret: string;
        is_active: number;
      }>('SELECT id, username, display_name, password_hash, totp_secret, is_active FROM staff_admins WHERE username = ?', [
        body.username.trim().toLowerCase(),
      ]);

      if (!staff || Number(staff.is_active) !== 1) {
        failed();
      }

      const pwOk = await verifyPassword(body.password, staff!.password_hash);
      if (!pwOk) {
        failed();
      }

      // Verify 6-digit RFC 6238 TOTP MFA (+/- 1 step window)
      const now = Date.now();
      const validCodes = [
        generateNodeTotp(staff.totp_secret, now - 30_000),
        generateNodeTotp(staff.totp_secret, now),
        generateNodeTotp(staff.totp_secret, now + 30_000),
      ];
      if (!validCodes.includes(body.totpCode.trim())) {
        const n = throttle.fail(ip, uname);
        logger.warn('admin_portal_totp_failed', { ip, username: uname, recentFailures: n });
        throw unauthorized('Mã xác thực hai lớp (TOTP MFA) không chính xác');
      }
      throttle.success(uname);

      const exp = Math.floor(now / 1000) + 3600;
      const accessToken = signAdminPortalJwt(
        {
          sub: staff.id,
          aud: 'dnk-admin-portal',
          username: staff.username,
          mfaVerified: true,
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
        ipAddress: clientIp(req),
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
  const requirePortalMfa = (req: Request, _res: Response, next: NextFunction): void => {
    try {
      const hdr = req.headers.authorization ?? '';
      if (!hdr.toLowerCase().startsWith('bearer ')) throw unauthorized();
      (req as Request & { staffAdmin?: AdminPortalJwtPayload }).staffAdmin = verifyAdminPortalJwt(
        hdr.slice(7).trim(),
        deps.config.adminPortalJwtSecret,
      );
      next();
    } catch (err) {
      next(err);
    }
  };

  router.get(
    '/admin-portal/overview',
    requirePortalMfa,
    h(async (_req, res) => {
      const verifiedPhone = await deps.db.one<{ c: number }>(
        'SELECT COUNT(*) AS c FROM users WHERE phone_verified_at IS NOT NULL',
      );
      const liveRooms = await deps.db.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM rooms WHERE status = 'live'",
      );
      const pendingCo = await deps.db.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM cashout_requests WHERE status = 'pending'",
      );
      const pendingRep = await deps.db.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM reports WHERE status = 'pending'",
      );
      const dSum = await deps.db.one<{ s: number }>('SELECT COALESCE(SUM(amount), 0) AS s FROM ledger_entries');
      const sSum = await deps.db.one<{ s: number }>('SELECT COALESCE(SUM(amount), 0) AS s FROM star_ledger');

      res.json({
        verifiedPhoneUsers: Number(verifiedPhone?.c ?? 0),
        liveRooms: Number(liveRooms?.c ?? 0),
        pendingCashouts: Number(pendingCo?.c ?? 0),
        pendingReports: Number(pendingRep?.c ?? 0),
        ledgerBalanced: Number(dSum?.s ?? 0) === 0 && Number(sSum?.s ?? 0) === 0,
      });
    }),
  );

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
        status: string;
        review_reason: string | null;
        created_at: number;
      }>(
        `SELECT c.id, c.user_id, u.username, u.kyc_status, c.stars_debited, c.payout_vnd,
                c.bank_code, c.bank_account_masked, c.status, c.review_reason, c.created_at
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
          bankAccountMasked: r.bank_account_masked,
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
      const admin = (req as Request & { staffAdmin: AdminPortalJwtPayload }).staffAdmin;
      const coId = param(req, 'id');
      const now = nowMs();

      await deps.db.tx(async (tx) => {
        const co = await tx.one<{ id: string; user_id: string; stars_debited: number; status: string }>(
          'SELECT id, user_id, stars_debited, status FROM cashout_requests WHERE id = ?',
          [coId],
        );
        if (!co) throw notFound('Không tìm thấy lệnh rút Sao');
        if (co.status !== 'pending') throw badRequest('Lệnh rút này đã được xử lý');

        await tx.run(
          `UPDATE cashout_requests
              SET status = ?, reviewed_by_admin_id = ?, review_reason = ?, reviewed_at = ?
            WHERE id = ?`,
          [body.decision, admin.sub, body.reason.trim(), now, coId],
        );

        // Refund Stars atomically if rejected
        if (body.decision === 'rejected') {
          const uRow = await tx.one<{ stars: number }>('SELECT stars FROM users WHERE id = ?', [co.user_id]);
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
      }, { immediate: true });

      const entryHash = await appendHashChainedAdminAudit(deps.db, {
        adminId: admin.sub,
        adminUsername: admin.username,
        action: `cashout_${body.decision}`,
        targetType: 'cashout_request',
        targetId: coId,
        reason: body.reason,
        ipAddress: clientIp(req),
      });

      res.json({ ok: true, decision: body.decision, auditHash: entryHash });
    }),
  );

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
      }>('SELECT * FROM admin_audit_logs ORDER BY created_at ASC LIMIT 200');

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
