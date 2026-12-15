/** Bearer-token authentication middleware. */
import type { NextFunction, Request, Response } from 'express';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { ApiError, ErrorCodes, unauthorized } from '../lib/errors.ts';
import { flag, type UserRow } from '../lib/shapes.ts';
import { verifyAccessToken } from '../lib/jwt.ts';
import { attachClaims, attachUser, clientIp } from '../lib/http.ts';
import { isGhostUser } from '../lib/roles.ts';
import {
  detectClientPlatform,
  shouldFlushLastSeenDb,
  touchHttpUserPresence,
} from '../realtime/userPresence.ts';
import { isAccessJtiRevoked } from '../services/tokenRevocation.ts';

function extractBearer(req: Request): string | null {
  const header = req.headers.authorization;
  if (typeof header !== 'string' || header.length === 0) return null;
  const [scheme, ...rest] = header.split(' ');
  if (!/^bearer$/i.test(scheme ?? '') || rest.length === 0) return null;
  return rest.join(' ').trim();
}

export async function loadUserForToken(db: Db, token: string): Promise<{ user: UserRow; claims: ReturnType<typeof verifyAccessToken> }> {
  const claims = verifyAccessToken(token);
  const user = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [claims.sub]);
  if (!user) throw unauthorized('Tài khoản không tồn tại');
  if (user.deleted_at) {
    throw new ApiError(403, ErrorCodes.ACCOUNT_DELETED, 'Tài khoản này đã bị xoá');
  }

  // ---- ban enforcement (before the session check) --------------------------
  //
  // A ban must answer `403 ACCOUNT_BANNED`, not a generic `401`: the client shows
  // a different screen for each ("tài khoản bị khoá" vs "hết phiên"), and banning
  // also revokes every refresh-token family — so checking the session first would
  // turn every banned user's request into the less informative 401.
  //
  // Auto-expire temporary bans.
  if (flag(user.is_banned) && user.ban_expires_at && Number(user.ban_expires_at) <= nowMs()) {
    await db.run('UPDATE users SET is_banned = 0, ban_reason = NULL, ban_expires_at = NULL, updated_at = ? WHERE id = ?', [
      nowMs(),
      user.id,
    ]);
    user.is_banned = 0;
    user.ban_reason = null;
    user.ban_expires_at = null;
  }
  if (flag(user.is_banned)) {
    throw new ApiError(403, ErrorCodes.ACCOUNT_BANNED, 'Tài khoản của bạn đã bị khóa', {
      reason: user.ban_reason ?? null,
      until: user.ban_expires_at ? new Date(Number(user.ban_expires_at)).toISOString() : null,
    });
  }

  // ---- v7.0 session revocation -------------------------------------------
  //
  // Access tokens are stateless JWTs, so without this a "revoked" session only
  // lost its *refresh* token: the still-valid access token kept working until it
  // expired (15 minutes), and `DELETE /auth/sessions/:id` therefore did not
  // actually sign the other device out. That is a real security gap — the whole
  // point of the session screen is to kick a device off now.
  //
  // The check is one indexed lookup on the refresh-token family named by the
  // token's `sid`. It is skipped when:
  //   * the token has no `sid` (an older token minted before the claim existed —
  //     refusing those would sign every user out on deploy), or
  //   * the whole family row is gone (a pruned/expired history), because absence
  //     is not evidence of revocation.
  // It rejects only when a family row exists AND is explicitly revoked.
  if (claims.jti && (await isAccessJtiRevoked(db, claims.jti))) {
    throw unauthorized('Phiên đăng nhập đã kết thúc. Vui lòng đăng nhập lại.');
  }

  const sid = typeof claims.sid === 'string' && claims.sid.length > 0 ? claims.sid : null;
  if (sid) {
    // Rotating a refresh token (`refreshSession`) marks the *previous* row in
    // this family `revoked = 1` and inserts a fresh `revoked = 0` row with the
    // SAME `family_id`. A session family is therefore revoked only when it has
    // at least one row AND zero active (`revoked = 0`) rows left — never via
    // `MAX(revoked)`, which falsely killed every session after its first refresh!
    const family = await db.one<{ total: number | string | null; active: number | string | null }>(
      `SELECT COUNT(*) AS total,
              COALESCE(SUM(CASE WHEN revoked = 0 AND expires_at > ? THEN 1 ELSE 0 END), 0) AS active
         FROM refresh_tokens
        WHERE user_id = ? AND family_id = ?`,
      [nowMs(), user.id, sid],
    );
    const total = Number(family?.total ?? 0);
    const active = Number(family?.active ?? 0);
    if (total > 0 && active === 0) {
      const replaced = await db.one<{ x: number }>(
        "SELECT 1 AS x FROM refresh_tokens WHERE family_id = ? AND revoked_reason = 'replaced' LIMIT 1",
        [sid],
      );
      if (replaced) {
        throw new ApiError(401, ErrorCodes.SESSION_REPLACED, 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.');
      }
      throw unauthorized('Phiên đăng nhập đã kết thúc. Vui lòng đăng nhập lại.');
    }
  }

  return { user, claims };
}

function isLogoutPath(req: Request): boolean {
  const url = req.originalUrl || req.url || '';
  return url.includes('/auth/logout');
}

function recordHttpActivity(db: Db, req: Request, user: UserRow): void {
  if (isLogoutPath(req)) return;
  touchHttpUserPresence(user.id, {
    platform: detectClientPlatform({
      headerPlatform: req.headers['x-client-platform'],
      userAgent: req.headers['user-agent'],
      origin: req.headers.origin,
    }),
    isGhost: isGhostUser(user),
    ip: clientIp(req),
  });
  const now = nowMs();
  if (shouldFlushLastSeenDb(user.id, now)) {
    void db.run('UPDATE users SET last_seen_at = ? WHERE id = ?', [now, user.id]).catch(() => undefined);
  }
}

export function requireAuth(db: Db) {
  return async (req: Request, _res: Response, next: NextFunction): Promise<void> => {
    try {
      const token = extractBearer(req);
      if (!token) throw unauthorized();
      const { user, claims } = await loadUserForToken(db, token);
      attachUser(req, user);
      attachClaims(req, claims);
      recordHttpActivity(db, req, user);
      next();
    } catch (err) {
      next(err);
    }
  };
}

/** Attaches the user when a valid token is present, never rejects. */
export function optionalAuth(db: Db) {
  return async (req: Request, _res: Response, next: NextFunction): Promise<void> => {
    try {
      const token = extractBearer(req);
      if (token) {
        const { user, claims } = await loadUserForToken(db, token);
        attachUser(req, user);
        attachClaims(req, claims);
        recordHttpActivity(db, req, user);
      }
    } catch {
      // ignore invalid tokens on public endpoints
    }
    next();
  };
}

export { extractBearer };
