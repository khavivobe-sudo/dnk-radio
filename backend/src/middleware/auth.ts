/** Bearer-token authentication middleware. */
import type { NextFunction, Request, Response } from 'express';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { ApiError, ErrorCodes, unauthorized } from '../lib/errors.ts';
import { flag, type UserRow } from '../lib/shapes.ts';
import { verifyAccessToken } from '../lib/jwt.ts';
import { attachClaims, attachUser } from '../lib/http.ts';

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
  const sid = typeof claims.sid === 'string' && claims.sid.length > 0 ? claims.sid : null;
  if (sid) {
    const family = await db.one<{ revoked: number | boolean | null }>(
      `SELECT MAX(CASE WHEN revoked = 1 THEN 1 ELSE 0 END) AS revoked
         FROM refresh_tokens
        WHERE user_id = ? AND family_id = ?`,
      [user.id, sid],
    );
    if (family && (family.revoked === 1 || family.revoked === true)) {
      throw unauthorized('Phiên đăng nhập đã kết thúc. Vui lòng đăng nhập lại.');
    }
  }

  return { user, claims };
}

export function requireAuth(db: Db) {
  return async (req: Request, _res: Response, next: NextFunction): Promise<void> => {
    try {
      const token = extractBearer(req);
      if (!token) throw unauthorized();
      const { user, claims } = await loadUserForToken(db, token);
      attachUser(req, user);
      attachClaims(req, claims);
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
      }
    } catch {
      // ignore invalid tokens on public endpoints
    }
    next();
  };
}

export { extractBearer };
