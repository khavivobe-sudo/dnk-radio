/**
 * DJ & Fan Rankings + All-time Top Fans per DJ (v7.2).
 *
 * Calendar period boundaries are evaluated strictly in `Asia/Ho_Chi_Minh`
 * (UTC+7, Vietnam has no DST) and aggregate real `paid_diamonds` across both
 * classic `gift_events` and v6 VAP/PAG `star_ledger` + `ledger_entries`.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { notFound } from '../lib/errors.ts';
import { loadUserPublics, type UserPublicDto } from '../lib/shapes.ts';

export type RankingPeriod = 'day' | 'week' | 'month';

export interface RankingItem {
  rank: number;
  user: UserPublicDto;
  diamonds: number;
  giftCount: number;
}

const VN_OFFSET_MS = 7 * 60 * 60 * 1000;

/**
 * Returns the UTC epoch-ms start of the calendar `day`, ISO `week` (Monday),
 * or `month` containing `atMs` in `Asia/Ho_Chi_Minh` (UTC+7).
 */
export function vnPeriodStartMs(period: RankingPeriod, atMs = nowMs()): number {
  const vn = new Date(atMs + VN_OFFSET_MS);
  const year = vn.getUTCFullYear();
  const month = vn.getUTCMonth();
  const day = vn.getUTCDate();
  if (period === 'day') {
    return Date.UTC(year, month, day) - VN_OFFSET_MS;
  }
  if (period === 'month') {
    return Date.UTC(year, month, 1) - VN_OFFSET_MS;
  }
  // ISO week starts Monday 00:00:00+07:00
  const dow = vn.getUTCDay(); // 0=Sun..6=Sat
  const daysSinceMonday = (dow + 6) % 7;
  return Date.UTC(year, month, day - daysSinceMonday) - VN_OFFSET_MS;
}

function clampLimit(raw: unknown, fallback = 20): number {
  if (raw === undefined || raw === null || raw === '') return fallback;
  const n = Number(raw);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(1, Math.min(100, Math.floor(n)));
}

export function normalizeRankingPeriod(raw: unknown): RankingPeriod {
  if (raw === 'day' || raw === 'week' || raw === 'month') return raw;
  return 'week';
}

const COMBINED_GIFT_FLOW_CTE = `
  WITH gift_flows AS (
    SELECT g.receiver_id AS dj_id,
           g.sender_id AS fan_id,
           CASE WHEN COALESCE(g.paid_diamonds, 0) > 0 THEN g.paid_diamonds ELSE COALESCE(gi.diamonds, 0) * g.count END AS diamonds,
           g.count AS gift_count,
           g.created_at AS created_at
      FROM gift_events g
      LEFT JOIN gifts gi ON gi.code = g.gift_code
    UNION ALL
    SELECT sl.user_id AS dj_id,
           le.user_id AS fan_id,
           (-le.amount) AS diamonds,
           1 AS gift_count,
           sl.created_at AS created_at
      FROM star_ledger sl
      JOIN ledger_entries le ON le.txn_id = sl.txn_id AND le.account = 'user_diamond'
     WHERE sl.account = 'dj_star'
       AND sl.ref_type LIKE 'gift:%'
       AND sl.user_id IS NOT NULL
       AND le.user_id IS NOT NULL
  )
`;

async function hydrateRankingRows(
  db: Db,
  rows: Array<{ user_id: string; diamonds: number; gift_count: number }>,
  viewerId?: string | null,
): Promise<{ items: RankingItem[] }> {
  if (rows.length === 0) return { items: [] };
  const users = await loadUserPublics(
    db,
    rows.map((r) => r.user_id),
    viewerId,
  );
  const items: RankingItem[] = [];
  for (const row of rows) {
    const user = users.get(row.user_id);
    if (!user) continue;
    items.push({
      rank: items.length + 1,
      user,
      diamonds: Number(row.diamonds),
      giftCount: Number(row.gift_count),
    });
  }
  return { items };
}

/** GET /api/v1/rankings/djs?period=day|week|month&limit= */
export async function getDjRankings(
  db: Db,
  opts: { period?: unknown; limit?: unknown; viewerId?: string | null } = {},
): Promise<{ items: RankingItem[] }> {
  const period = normalizeRankingPeriod(opts.period);
  const limit = clampLimit(opts.limit, 20);
  const since = vnPeriodStartMs(period);
  const rows = await db.all<{ user_id: string; diamonds: number; gift_count: number }>(
    `${COMBINED_GIFT_FLOW_CTE}
     SELECT gf.dj_id AS user_id,
            SUM(gf.diamonds) AS diamonds,
            SUM(gf.gift_count) AS gift_count
       FROM gift_flows gf
       JOIN users u ON u.id = gf.dj_id
      WHERE gf.created_at >= ?
        AND u.deleted_at IS NULL
        AND u.is_banned = 0
      GROUP BY gf.dj_id
     HAVING SUM(gf.diamonds) > 0
      ORDER BY diamonds DESC, gift_count DESC, gf.dj_id ASC
      LIMIT ?`,
    [since, limit],
  );
  return hydrateRankingRows(db, rows, opts.viewerId);
}

/** GET /api/v1/rankings/fans?period=day|week|month&limit= */
export async function getFanRankings(
  db: Db,
  opts: { period?: unknown; limit?: unknown; viewerId?: string | null } = {},
): Promise<{ items: RankingItem[] }> {
  const period = normalizeRankingPeriod(opts.period);
  const limit = clampLimit(opts.limit, 20);
  const since = vnPeriodStartMs(period);
  const rows = await db.all<{ user_id: string; diamonds: number; gift_count: number }>(
    `${COMBINED_GIFT_FLOW_CTE}
     SELECT gf.fan_id AS user_id,
            SUM(gf.diamonds) AS diamonds,
            SUM(gf.gift_count) AS gift_count
       FROM gift_flows gf
       JOIN users u ON u.id = gf.fan_id
      WHERE gf.created_at >= ?
        AND u.deleted_at IS NULL
        AND u.is_banned = 0
      GROUP BY gf.fan_id
     HAVING SUM(gf.diamonds) > 0
      ORDER BY diamonds DESC, gift_count DESC, gf.fan_id ASC
      LIMIT ?`,
    [since, limit],
  );
  return hydrateRankingRows(db, rows, opts.viewerId);
}

/** GET /api/v1/users/:id/top-fans?limit= — all-time top supporters of a DJ. */
export async function getUserTopFans(
  db: Db,
  djId: string,
  opts: { limit?: unknown; viewerId?: string | null } = {},
): Promise<{ items: RankingItem[] }> {
  const dj = await db.one<{ id: string }>('SELECT id FROM users WHERE id = ? AND deleted_at IS NULL', [djId]);
  if (!dj) throw notFound('Không tìm thấy người dùng');
  const limit = clampLimit(opts.limit, 20);
  const rows = await db.all<{ user_id: string; diamonds: number; gift_count: number }>(
    `${COMBINED_GIFT_FLOW_CTE}
     SELECT gf.fan_id AS user_id,
            SUM(gf.diamonds) AS diamonds,
            SUM(gf.gift_count) AS gift_count
       FROM gift_flows gf
       JOIN users u ON u.id = gf.fan_id
      WHERE gf.dj_id = ?
        AND u.deleted_at IS NULL
        AND u.is_banned = 0
      GROUP BY gf.fan_id
     HAVING SUM(gf.diamonds) > 0
      ORDER BY diamonds DESC, gift_count DESC, gf.fan_id ASC
      LIMIT ?`,
    [djId, limit],
  );
  return hydrateRankingRows(db, rows, opts.viewerId);
}
