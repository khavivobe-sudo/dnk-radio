/**
 * Sessions = refresh-token rotation families. Listing groups by `family_id`;
 * revoking marks the whole family revoked, so its refresh token(s) really die.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { notFound } from '../lib/errors.ts';
import { flag } from '../lib/shapes.ts';

interface TokenRow {
  id: string;
  user_id: string;
  family_id: string;
  device_id: string | null;
  ip: string | null;
  user_agent: string | null;
  platform: string | null;
  app_version: string | null;
  expires_at: number;
  revoked: number;
  created_at: number;
  last_used_at: number | null;
}

export interface SessionDto {
  id: string;
  deviceId: string | null;
  deviceName: string;
  platform: string | null;
  appVersion: string | null;
  ip: string | null;
  userAgent: string | null;
  createdAt: string;
  lastSeenAt: string;
  current: boolean;
}

function platformLabel(platform: string | null): string {
  switch ((platform ?? '').toLowerCase()) {
    case 'android':
      return 'Android';
    case 'ios':
      return 'iOS';
    case 'web':
      return 'Web';
    default:
      return 'Thiết bị';
  }
}

function deviceName(platform: string | null, deviceId: string | null, appVersion: string | null): string {
  const label = platformLabel(platform);
  const suffix = deviceId ? deviceId.slice(0, 8) : 'unknown';
  return appVersion ? `${label} · ${suffix} · v${appVersion}` : `${label} · ${suffix}`;
}

export async function listSessions(
  db: Db,
  userId: string,
  currentSessionId?: string | null,
): Promise<{ items: SessionDto[]; currentSessionId: string | null }> {
  const rows = await db.all<TokenRow>('SELECT * FROM refresh_tokens WHERE user_id = ? ORDER BY created_at DESC', [
    userId,
  ]);
  const families = new Map<string, TokenRow[]>();
  for (const row of rows) {
    const list = families.get(row.family_id);
    if (list) list.push(row);
    else families.set(row.family_id, [row]);
  }
  const now = nowMs();
  const items: SessionDto[] = [];
  for (const [familyId, tokens] of families) {
    const active = tokens.some((token) => !flag(token.revoked) && Number(token.expires_at) > now);
    if (!active) continue;
    // Newest token holds the freshest metadata.
    const latest = [...tokens].sort((a, b) => Number(b.created_at) - Number(a.created_at))[0];
    const familyStart = Math.min(...tokens.map((token) => Number(token.created_at)));
    const lastSeen = Math.max(
      familyStart,
      ...tokens.map((token) => Number(token.last_used_at ?? token.created_at)),
    );
    items.push({
      id: familyId,
      deviceId: latest.device_id,
      deviceName: deviceName(latest.platform, latest.device_id, latest.app_version),
      platform: latest.platform,
      appVersion: latest.app_version,
      ip: latest.ip,
      userAgent: latest.user_agent ? latest.user_agent.slice(0, 300) : null,
      createdAt: iso(familyStart) as string,
      lastSeenAt: iso(lastSeen) as string,
      current: currentSessionId ? familyId === currentSessionId : false,
    });
  }
  items.sort((a, b) => {
    if (a.current !== b.current) return a.current ? -1 : 1;
    return Date.parse(b.lastSeenAt) - Date.parse(a.lastSeenAt);
  });
  return { items, currentSessionId: currentSessionId ?? null };
}

/** Revoke one session (refresh family). Returns 404 when it is not an active session. */
export async function revokeSession(
  db: Db,
  userId: string,
  sessionId: string,
): Promise<{ ok: true; revoked: string; current: boolean }> {
  const tokens = await db.all<Pick<TokenRow, 'id' | 'revoked' | 'expires_at'>>(
    'SELECT id, revoked, expires_at FROM refresh_tokens WHERE user_id = ? AND family_id = ?',
    [userId, sessionId],
  );
  if (tokens.length === 0) throw notFound('Không tìm thấy phiên đăng nhập');
  const active = tokens.some((token) => !flag(token.revoked) && Number(token.expires_at) > nowMs());
  if (!active) throw notFound('Phiên đăng nhập đã kết thúc');
  await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND family_id = ?', [userId, sessionId]);
  return { ok: true, revoked: sessionId, current: false };
}

/** Revoke every session except the current one. */
export async function revokeOtherSessions(
  db: Db,
  userId: string,
  currentSessionId: string | null | undefined,
): Promise<{ ok: true; revoked: number }> {
  const rows = await db.all<{ family_id: string }>(
    'SELECT DISTINCT family_id FROM refresh_tokens WHERE user_id = ? AND revoked = 0',
    [userId],
  );
  const toRevoke = rows
    .map((row) => row.family_id)
    .filter((familyId) => !currentSessionId || familyId !== currentSessionId);
  for (const familyId of toRevoke) {
    await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND family_id = ?', [userId, familyId]);
  }
  return { ok: true, revoked: toRevoke.length };
}
