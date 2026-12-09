/**
 * Persistent Per-User 24h Upload Quota (`upload_quota_events`)
 *
 * Prevents storage & egress free-riding / abuse across server restarts and
 * multi-instance Railway replicas (SQLite + PostgreSQL safe):
 *   - Regular users : max 30 MB / 24h AND max 20 uploads / 24h
 *   - VIP 3+ / DJs  : max 80 MB / 24h AND max 60 uploads / 24h
 *   - Admin / Super : exempt
 */
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { ApiError } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';

const WINDOW_24H_MS = 24 * 60 * 60 * 1000;

export interface UploadQuotaPolicy {
  exempt: boolean;
  tier: 'admin' | 'vip_or_dj' | 'regular';
  maxBytes24h: number;
  maxUploads24h: number;
}

export async function resolveUploadQuotaPolicy(
  db: Db,
  config: Config,
  userId: string,
): Promise<UploadQuotaPolicy> {
  const user = await db.one<{ role: string | null; vip_tier: number | null }>(
    'SELECT role, vip_tier FROM users WHERE id = ?',
    [userId],
  );
  const role = String(user?.role ?? 'user').toLowerCase();
  if (role === 'admin' || role === 'superadmin') {
    return {
      exempt: true,
      tier: 'admin',
      maxBytes24h: Number.MAX_SAFE_INTEGER,
      maxUploads24h: Number.MAX_SAFE_INTEGER,
    };
  }

  const vipTier = Number(user?.vip_tier ?? 0);
  let isDj = false;
  if (vipTier < 3) {
    const djRoom = await db.one<{ x: number }>('SELECT 1 AS x FROM rooms WHERE dj_id = ? LIMIT 1', [userId]);
    isDj = Boolean(djRoom);
  }

  if (vipTier >= 3 || isDj) {
    return {
      exempt: false,
      tier: 'vip_or_dj',
      maxBytes24h: config.uploadQuotaVipMb * 1024 * 1024,
      maxUploads24h: config.uploadQuotaVipCount,
    };
  }

  return {
    exempt: false,
    tier: 'regular',
    maxBytes24h: config.uploadQuotaRegularMb * 1024 * 1024,
    maxUploads24h: config.uploadQuotaRegularCount,
  };
}

/**
 * Enforces the persistent 24h rolling upload byte & count quota before persisting an upload.
 * Throws `429 UPLOAD_QUOTA_EXCEEDED` with `Retry-After` seconds on breach.
 */
export async function assertPersistentUploadQuota(
  db: Db,
  config: Config,
  userId: string,
  incomingBytes: number,
): Promise<UploadQuotaPolicy> {
  const policy = await resolveUploadQuotaPolicy(db, config, userId);
  if (policy.exempt) return policy;

  const now = nowMs();
  const since = now - WINDOW_24H_MS;
  const stats = await db.one<{ total_bytes: number | string; total_count: number | string; oldest_at: number | string | null }>(
    `SELECT COALESCE(SUM(bytes), 0) AS total_bytes,
            COUNT(*) AS total_count,
            MIN(created_at) AS oldest_at
       FROM upload_quota_events
      WHERE user_id = ? AND created_at >= ?`,
    [userId, since],
  );

  const usedBytes = Number(stats?.total_bytes ?? 0);
  const usedCount = Number(stats?.total_count ?? 0);
  const oldestAt = stats?.oldest_at !== null && stats?.oldest_at !== undefined ? Number(stats.oldest_at) : now;
  const retryAfterSec = Math.max(60, Math.ceil((oldestAt + WINDOW_24H_MS - now) / 1000));

  if (usedCount + 1 > policy.maxUploads24h || usedBytes + incomingBytes > policy.maxBytes24h) {
    throw new ApiError(
      429,
      'UPLOAD_QUOTA_EXCEEDED',
      `Bạn đã vượt hạn mức tải lên trong 24 giờ (${Math.round(policy.maxBytes24h / (1024 * 1024))} MB / ${policy.maxUploads24h} tệp). Vui lòng thử lại sau.`,
      {
        retryAfterSec,
        tier: policy.tier,
        usedBytes,
        maxBytes24h: policy.maxBytes24h,
        usedCount,
        maxUploads24h: policy.maxUploads24h,
      },
    );
  }

  return policy;
}

/** Records a completed upload into `upload_quota_events` and opportunistically prunes rows > 7 days old. */
export async function recordUploadQuotaEvent(
  db: Db,
  userId: string,
  bytes: number,
  purpose: string,
): Promise<void> {
  const now = nowMs();
  await db.run(
    `INSERT INTO upload_quota_events (id, user_id, bytes, purpose, created_at)
     VALUES (?, ?, ?, ?, ?)`,
    [uuid(), userId, Math.max(0, Math.floor(bytes)), purpose.slice(0, 40), now],
  );
  // Cheap probabilistic prune of rows older than 7 days
  if (Math.random() < 0.02) {
    await db.run('DELETE FROM upload_quota_events WHERE created_at < ?', [now - 7 * WINDOW_24H_MS]).catch(() => undefined);
  }
}
