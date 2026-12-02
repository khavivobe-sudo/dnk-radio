/**
 * VIP membership economy (v3).
 *
 * The tier is a pure function of `users.vip_points`, which only ever grows from
 * real spending (gifts). Storing the derived tier on the user row keeps list /
 * room payloads cheap: every user DTO can advertise its badge without a join.
 *
 * Points are awarded inside the same transaction that moves diamonds, so a
 * rolled-back gift can never mint VIP points. Side effects (socket pushes) run
 * only after the caller's transaction commits.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';
import { emitUser } from '../realtime/broadcast.ts';

export interface VipTierDef {
  level: number;
  code: string;
  name: string;
  minPoints: number;
  /** Gift price discount in percent (0-12). */
  discountPct: number;
  /** Badge colour used by the Flutter client (`#RRGGBB`). */
  color: string;
  /** Short Vietnamese perk line rendered under the tier name. */
  perk: string;
}

export const VIP_TIERS: VipTierDef[] = [
  { level: 0, code: 'member', name: 'Thành viên', minPoints: 0, discountPct: 0, color: '#8A8F98', perk: 'Mở khoá toàn bộ phòng công khai' },
  { level: 1, code: 'bronze', name: 'Đồng', minPoints: 5_000, discountPct: 2, color: '#C77B4A', perk: 'Giảm 2% giá quà · huy hiệu Đồng' },
  { level: 2, code: 'silver', name: 'Bạc', minPoints: 20_000, discountPct: 4, color: '#B9C2CF', perk: 'Giảm 4% giá quà · hiệu ứng vào phòng' },
  { level: 3, code: 'gold', name: 'Vàng', minPoints: 60_000, discountPct: 6, color: '#E0B355', perk: 'Giảm 6% giá quà · khung tên vàng' },
  { level: 4, code: 'platinum', name: 'Bạch Kim', minPoints: 150_000, discountPct: 8, color: '#7FE3D4', perk: 'Giảm 8% giá quà · vào phòng VIP' },
  { level: 5, code: 'diamond', name: 'Kim Cương', minPoints: 400_000, discountPct: 10, color: '#7FB2FF', perk: 'Giảm 10% giá quà · quà độc quyền' },
  { level: 6, code: 'legend', name: 'Huyền Thoại', minPoints: 1_000_000, discountPct: 12, color: '#FF6FAE', perk: 'Giảm 12% giá quà · hiệu ứng Huyền Thoại' },
];

export interface VipProfileDto {
  points: number;
  tier: VipTierDef;
  nextTier: VipTierDef | null;
  pointsToNext: number;
  progressPct: number;
  discountPct: number;
  lifetimeSpent: number;
}

export interface VipTransition {
  userId: string;
  pointsBefore: number;
  pointsAfter: number;
  tierBefore: number;
  tierAfter: number;
  upgraded: boolean;
  profile: VipProfileDto;
}

export function tierForPoints(points: number): VipTierDef {
  const safe = Math.max(0, Math.trunc(Number(points) || 0));
  let found = VIP_TIERS[0];
  for (const tier of VIP_TIERS) {
    if (safe >= tier.minPoints) found = tier;
  }
  return found;
}

function clampPct(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(0, Math.min(100, Math.round(value * 10) / 10));
}

export function vipProfileFor(points: number, lifetimeSpent = points): VipProfileDto {
  const safePoints = Math.max(0, Math.trunc(Number(points) || 0));
  const tier = tierForPoints(safePoints);
  const nextTier = VIP_TIERS.find((item) => item.level === tier.level + 1) ?? null;
  const span = nextTier ? nextTier.minPoints - tier.minPoints : 0;
  const done = nextTier ? safePoints - tier.minPoints : span;
  const progressPct = nextTier && span > 0 ? clampPct((done / span) * 100) : 100;
  return {
    points: safePoints,
    tier,
    nextTier,
    pointsToNext: nextTier ? Math.max(0, nextTier.minPoints - safePoints) : 0,
    progressPct,
    discountPct: tier.discountPct,
    lifetimeSpent: Math.max(0, Math.trunc(Number(lifetimeSpent) || 0)),
  };
}

export async function loadVipProfile(db: Db, userId: string): Promise<VipProfileDto> {
  const row = await db.one<{ vip_points: number | null; vip_lifetime_spent: number | null }>(
    'SELECT vip_points, vip_lifetime_spent FROM users WHERE id = ?',
    [userId],
  );
  if (!row) return vipProfileFor(0);
  return vipProfileFor(Number(row.vip_points ?? 0), Number(row.vip_lifetime_spent ?? row.vip_points ?? 0));
}

/**
 * Award VIP points. MUST be called with a transaction handle by money paths.
 * Never throws when the row is missing (deleted account edge case) — returns null.
 */
export async function awardVipPoints(db: Db, userId: string, delta: number): Promise<VipTransition | null> {
  const pointsDelta = Math.max(0, Math.trunc(Number(delta) || 0));
  if (pointsDelta === 0) return null;
  const row = await db.one<{ vip_points: number | null; vip_tier: number | null; vip_lifetime_spent: number | null }>(
    'SELECT vip_points, vip_tier, vip_lifetime_spent FROM users WHERE id = ?',
    [userId],
  );
  if (!row) return null;
  const before = Math.max(0, Number(row.vip_points ?? 0));
  const after = before + pointsDelta;
  const tierBefore = Number(row.vip_tier ?? tierForPoints(before).level);
  const tierAfter = tierForPoints(after).level;
  const now = nowMs();
  await db.run(
    `UPDATE users
       SET vip_points = ?, vip_tier = ?, vip_lifetime_spent = ?, vip_since = COALESCE(vip_since, ?), updated_at = ?
     WHERE id = ?`,
    [after, tierAfter, Number(row.vip_lifetime_spent ?? before) + pointsDelta, tierAfter > 0 && tierBefore === 0 ? now : null, now, userId],
  );
  if (tierAfter !== tierBefore) {
    await db.run(
      `INSERT INTO vip_events (id, user_id, points_before, points_after, tier_before, tier_after, reason, created_at)
       VALUES (?, ?, ?, ?, ?, ?, 'gift_spend', ?)`,
      [uuid(), userId, before, after, tierBefore, tierAfter, now],
    );
  }
  return {
    userId,
    pointsBefore: before,
    pointsAfter: after,
    tierBefore,
    tierAfter,
    upgraded: tierAfter > tierBefore,
    profile: vipProfileFor(after, Number(row.vip_lifetime_spent ?? before) + pointsDelta),
  };
}

/** Push the new badge to the owner + anyone watching the room. Safe after commit. */
export function publishVipTransition(transition: VipTransition | null, roomId?: string): void {
  if (!transition) return;
  emitUser(transition.userId, 'vip:update', {
    userId: transition.userId,
    points: transition.pointsAfter,
    tier: transition.tierAfter,
    upgraded: transition.upgraded,
    profile: transition.profile,
  });
}

export type VipLeaderboardPeriod = 'all' | 'week' | 'month';

export interface VipLeaderboardEntry {
  rank: number;
  user: {
    id: string;
    username: string;
    displayName: string;
    avatarUrl: string | null;
    vipTier: number;
    vipPoints: number;
  };
  points: number;
}

/** Top spenders. `all` reads the denormalised column; periods sum the ledger rows. */
export async function vipLeaderboard(db: Db, period: VipLeaderboardPeriod = 'all', limit = 50): Promise<VipLeaderboardEntry[]> {
  const capped = Math.max(1, Math.min(100, Math.trunc(limit)));
  if (period === 'all') {
    const rows = await db.all<{
      id: string;
      username: string;
      display_name: string;
      avatar_url: string | null;
      vip_tier: number | null;
      vip_points: number | null;
    }>(
      `SELECT id, username, display_name, avatar_url, vip_tier, vip_points
         FROM users
        WHERE deleted_at IS NULL AND is_banned = 0 AND vip_points > 0
        ORDER BY vip_points DESC, id ASC
        LIMIT ?`,
      [capped],
    );
    return rows.map((row, index) => ({
      rank: index + 1,
      user: {
        id: row.id,
        username: row.username,
        displayName: row.display_name,
        avatarUrl: row.avatar_url ?? null,
        vipTier: Number(row.vip_tier ?? tierForPoints(Number(row.vip_points ?? 0)).level),
        vipPoints: Number(row.vip_points ?? 0),
      },
      points: Number(row.vip_points ?? 0),
    }));
  }
  const since = nowMs() - (period === 'week' ? 7 : 30) * 24 * 60 * 60 * 1000;
  const rows = await db.all<{
    id: string;
    username: string;
    display_name: string;
    avatar_url: string | null;
    vip_tier: number | null;
    vip_points: number | null;
    period_points: number;
  }>(
    `SELECT u.id, u.username, u.display_name, u.avatar_url, u.vip_tier, u.vip_points,
            SUM(-t.amount) AS period_points
       FROM transactions t
       JOIN users u ON u.id = t.user_id
      WHERE t.type = 'gift_sent' AND t.created_at >= ? AND u.deleted_at IS NULL AND u.is_banned = 0
      GROUP BY u.id, u.username, u.display_name, u.avatar_url, u.vip_tier, u.vip_points
      HAVING SUM(-t.amount) > 0
      ORDER BY period_points DESC, u.id ASC
      LIMIT ?`,
    [since, capped],
  );
  return rows.map((row, index) => ({
    rank: index + 1,
    user: {
      id: row.id,
      username: row.username,
      displayName: row.display_name,
      avatarUrl: row.avatar_url ?? null,
      vipTier: Number(row.vip_tier ?? tierForPoints(Number(row.vip_points ?? 0)).level),
      vipPoints: Number(row.vip_points ?? 0),
    },
    points: Number(row.period_points ?? 0),
  }));
}
