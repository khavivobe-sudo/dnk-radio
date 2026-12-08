/**
 * Persistent server-side access-token JTI revocation store (SQLite + PostgreSQL)
 * with a bounded in-memory fast-path cache.
 *
 * Ensures that calling `POST /api/v1/auth/logout`, `POST /api/v1/admin-portal/auth/logout`,
 * or changing passwords immediately invalidates the active access JWT across BOTH
 * HTTP routes and Socket.IO handshakes — even across process restarts or when the
 * caller omits `refreshToken` from the logout request body.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';

const MAX_CACHE_ENTRIES = 10_000;
const revokedCache = new Map<string, number>();

function pruneCache(now: number): void {
  if (revokedCache.size < 256) return;
  for (const [jti, expMs] of revokedCache) {
    if (expMs <= now) revokedCache.delete(jti);
  }
  while (revokedCache.size > MAX_CACHE_ENTRIES) {
    const oldestKey = revokedCache.keys().next().value;
    if (!oldestKey) break;
    revokedCache.delete(oldestKey);
  }
}

export async function revokeAccessJti(
  db: Db,
  input: { jti: string; userId: string; expiresAtMs: number },
): Promise<void> {
  const jti = typeof input.jti === 'string' ? input.jti.trim() : '';
  if (!jti) return;
  const now = nowMs();
  const expiresAtMs =
    Number.isFinite(input.expiresAtMs) && input.expiresAtMs > now
      ? Math.floor(input.expiresAtMs)
      : now + 3_600_000;

  pruneCache(now);
  revokedCache.set(jti, expiresAtMs);

  try {
    await db.run(
      `INSERT INTO revoked_access_tokens (jti, user_id, expires_at, revoked_at)
       VALUES (?, ?, ?, ?)
       ON CONFLICT (jti) DO UPDATE SET expires_at = excluded.expires_at, revoked_at = excluded.revoked_at`,
      [jti, input.userId, expiresAtMs, now],
    );
  } catch (err) {
    logger.warn('revoke_access_jti_persist_failed', {
      userId: input.userId,
      error: err instanceof Error ? err.message : String(err),
    });
  }
}

export async function isAccessJtiRevoked(db: Db, jti: string | null | undefined): Promise<boolean> {
  if (typeof jti !== 'string' || jti.length === 0) return false;
  const now = nowMs();
  const cachedExp = revokedCache.get(jti);
  if (cachedExp !== undefined) {
    if (cachedExp > now) return true;
    revokedCache.delete(jti);
  }

  try {
    const row = await db.one<{ expires_at: number | string }>(
      'SELECT expires_at FROM revoked_access_tokens WHERE jti = ?',
      [jti],
    );
    if (!row) return false;
    const expMs = Number(row.expires_at);
    if (Number.isFinite(expMs) && expMs > now) {
      pruneCache(now);
      revokedCache.set(jti, expMs);
      return true;
    }
    return false;
  } catch (err) {
    logger.warn('check_revoked_jti_failed', {
      error: err instanceof Error ? err.message : String(err),
    });
    return false;
  }
}

export async function pruneExpiredRevokedTokens(db: Db): Promise<number> {
  const now = nowMs();
  pruneCache(now);
  try {
    const res = await db.run('DELETE FROM revoked_access_tokens WHERE expires_at <= ?', [now]);
    return res.changes;
  } catch {
    return 0;
  }
}

/** Test seam. */
export function resetRevokedTokenCache(): void {
  revokedCache.clear();
}
