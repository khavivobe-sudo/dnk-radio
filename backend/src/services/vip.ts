/**
 * VIP membership economy (`v8.0.0` — 10 Recharge Tiers).
 *
 * Exact Founder Specification (1,000 VNĐ = 1 Kim Cương):
 *  VIP 1  :     10 💎 (10.000đ)
 *  VIP 2  :     50 💎 (50.000đ)
 *  VIP 3  :    100 💎 (100.000đ)
 *  VIP 4  :    200 💎 (200.000đ)
 *  VIP 5  :    500 💎 (500.000đ)
 *  VIP 6  :  1.000 💎 (1.000.000đ)
 *  VIP 7  :  2.000 💎 (2.000.000đ)
 *  VIP 8  :  5.000 💎 (5.000.000đ)
 *  VIP 9  : 10.000 💎 (10.000.000đ)
 *  VIP 10 : 20.000 💎 (20.000.000đ)
 *
 * Anti-Exploit Design:
 *  - VIP tier grows ONLY from verified recharged diamonds (`vip_recharged_diamonds`),
 *    NEVER from wash-trading gifts back and forth.
 *  - `discountPct = 0` across all tiers so VIP prestige can never create a
 *    buyback/gift arbitrage money-printing loop.
 *  - Public API omits raw VND/diamond threshold numbers (per founder rule: show
 *    only the user's current VIP badge & how many diamonds they have recharged).
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';
import { emitUser } from '../realtime/broadcast.ts';

export interface VipTierDef {
  level: number;
  code: string;
  name: string;
  /** Internal threshold in recharged diamonds (1 💎 = 1,000 VNĐ). Not advertised publicly as a price list. */
  minPoints: number;
  /** Always 0 in v8.0 to prevent discount/cashout arbitrage. */
  discountPct: number;
  /** Signature primary badge color (`#RRGGBB`) — distinct for every VIP 1..10. */
  color: string;
  /** Secondary shimmer accent (`#RRGGBB`) for iridescent live-radio chat badges. */
  accentColor: string;
  /** Short Vietnamese perk line for live radio chat prestige. */
  perk: string;
}

export const VIP_TIERS: VipTierDef[] = [
  { level: 0, code: 'member', name: 'Thành viên', minPoints: 0, discountPct: 0, color: '#8A8F98', accentColor: '#B4B9C2', perk: 'Tham gia toàn bộ phòng Live Radio công khai' },
  { level: 1, code: 'vip1', name: 'VIP 1', minPoints: 10, discountPct: 0, color: '#34D399', accentColor: '#A7F3D0', perk: 'Huy hiệu Bó Hoa Ngọc Bích óng ánh khi bình luận Live Radio' },
  { level: 2, code: 'vip2', name: 'VIP 2', minPoints: 50, discountPct: 0, color: '#38BDF8', accentColor: '#BAE6FD', perk: 'Huy hiệu Bó Hoa Thanh Lam phát sáng khi bình luận Live Radio' },
  { level: 3, code: 'vip3', name: 'VIP 3', minPoints: 100, discountPct: 0, color: '#818CF8', accentColor: '#C7D2FE', perk: 'Huy hiệu Bó Hoa Bạch Nguyệt tím biếc nổi bật trong phòng Live' },
  { level: 4, code: 'vip4', name: 'VIP 4', minPoints: 200, discountPct: 0, color: '#F472B6', accentColor: '#FBCFE8', perk: 'Huy hiệu Bó Hoa Hồng Liên lấp lánh ưu tiên hiển thị chat Live' },
  { level: 5, code: 'vip5', name: 'VIP 5', minPoints: 500, discountPct: 0, color: '#FACC15', accentColor: '#FEF08A', perk: 'Huy hiệu Bó Hoa Hoàng Kim ánh vàng rực rỡ khi bình luận Live' },
  { level: 6, code: 'vip6', name: 'VIP 6', minPoints: 1_000, discountPct: 0, color: '#FB923C', accentColor: '#FED7AA', perk: 'Huy hiệu Bó Hoa Hổ Phách rực sáng + hào quang vào phòng Live' },
  { level: 7, code: 'vip7', name: 'VIP 7', minPoints: 2_000, discountPct: 0, color: '#F87171', accentColor: '#FECACA', perk: 'Huy hiệu Bó Hoa Chu Tước đỏ thẫm óng ánh toàn phòng Live' },
  { level: 8, code: 'vip8', name: 'VIP 8', minPoints: 5_000, discountPct: 0, color: '#E879F9', accentColor: '#F5D0FE', perk: 'Huy hiệu Bó Hoa Phượng Hoàng rực rỡ + ưu tiên nổi bật' },
  { level: 9, code: 'vip9', name: 'VIP 9', minPoints: 10_000, discountPct: 0, color: '#2DD4BF', accentColor: '#99F6E4', perk: 'Huy hiệu Bó Hoa Tử Vi Đế hào quang ngọc lục bảo sang trọng' },
  { level: 10, code: 'vip10', name: 'VIP 10', minPoints: 20_000, discountPct: 0, color: '#FFD700', accentColor: '#FFF3B0', perk: 'Huy hiệu Bó Hoa Chí Tôn Hoàng Đế đỉnh cao óng ánh nhất DNK Radio' },
];

export interface PublicVipTierDto {
  level: number;
  code: string;
  name: string;
  color: string;
  accentColor: string;
  perk: string;
}

export function publicVipTiers(): PublicVipTierDto[] {
  return VIP_TIERS.map(({ level, code, name, color, accentColor, perk }) => ({
    level,
    code,
    name,
    color,
    accentColor,
    perk,
  }));
}

export interface VipProfileDto {
  points: number;
  rechargedDiamonds: number;
  tier: PublicVipTierDto;
  nextTier: PublicVipTierDto | null;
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

export function tierForPoints(rechargedDiamonds: number): VipTierDef {
  const safe = Math.max(0, Math.trunc(Number(rechargedDiamonds) || 0));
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

function toPublicTier(t: VipTierDef): PublicVipTierDto {
  return { level: t.level, code: t.code, name: t.name, color: t.color, accentColor: t.accentColor, perk: t.perk };
}

export function vipProfileFor(rechargedDiamonds: number, lifetimeSpent = 0, explicitTier = 0): VipProfileDto {
  const safePoints = Math.max(0, Math.trunc(Number(rechargedDiamonds) || 0));
  const computedTier = tierForPoints(safePoints);
  const clampedExplicit = Math.max(0, Math.min(10, Math.trunc(Number(explicitTier) || 0)));
  const tier =
    clampedExplicit > computedTier.level
      ? (VIP_TIERS.find((item) => item.level === clampedExplicit) ?? computedTier)
      : computedTier;
  const nextTier = VIP_TIERS.find((item) => item.level === tier.level + 1) ?? null;
  const span = nextTier ? nextTier.minPoints - tier.minPoints : 0;
  const done = nextTier ? Math.max(0, safePoints - tier.minPoints) : span;
  const progressPct = nextTier && span > 0 ? clampPct((done / span) * 100) : 100;
  return {
    points: Math.max(safePoints, tier.minPoints),
    rechargedDiamonds: safePoints,
    tier: toPublicTier(tier),
    nextTier: nextTier ? toPublicTier(nextTier) : null,
    progressPct,
    discountPct: 0,
    lifetimeSpent: Math.max(0, Math.trunc(Number(lifetimeSpent) || 0)),
  };
}

export async function loadVipProfile(db: Db, userId: string): Promise<VipProfileDto> {
  const row = await db.one<{
    vip_recharged_diamonds: number | null;
    vip_points: number | null;
    vip_tier: number | null;
    vip_lifetime_spent: number | null;
  }>(
    'SELECT vip_recharged_diamonds, vip_points, vip_tier, vip_lifetime_spent FROM users WHERE id = ?',
    [userId],
  );
  if (!row) return vipProfileFor(0, 0, 0);
  const recharged = Math.max(0, Number(row.vip_recharged_diamonds ?? 0));
  return vipProfileFor(recharged, Number(row.vip_lifetime_spent ?? 0), Number(row.vip_tier ?? 0));
}

/**
 * Credits verified recharged diamonds toward the user's 10-tier VIP level.
 * MUST be called inside the same atomic SQL transaction that credits the top-up!
 */
export async function awardVipRechargeDiamonds(
  db: Db,
  userId: string,
  creditedDiamonds: number,
  reason = 'mb_bank_topup',
): Promise<VipTransition | null> {
  const delta = Math.max(0, Math.trunc(Number(creditedDiamonds) || 0));
  if (delta === 0) return null;
  const row = await db.one<{
    vip_recharged_diamonds: number | null;
    vip_tier: number | null;
    vip_lifetime_spent: number | null;
  }>('SELECT vip_recharged_diamonds, vip_tier, vip_lifetime_spent FROM users WHERE id = ?', [userId]);
  if (!row) return null;

  const before = Math.max(0, Number(row.vip_recharged_diamonds ?? 0));
  const after = before + delta;
  const tierBefore = Number(row.vip_tier ?? tierForPoints(before).level);
  const tierAfter = Math.max(tierBefore, tierForPoints(after).level);
  const now = nowMs();

  await db.run(
    `UPDATE users
        SET vip_recharged_diamonds = ?,
            vip_points = ?,
            vip_tier = ?,
            vip_since = COALESCE(vip_since, ?),
            updated_at = ?
      WHERE id = ?`,
    [after, after, tierAfter, tierAfter > 0 && tierBefore === 0 ? now : null, now, userId],
  );

  if (tierAfter !== tierBefore) {
    await db.run(
      `INSERT INTO vip_events (id, user_id, points_before, points_after, tier_before, tier_after, reason, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [uuid(), userId, before, after, tierBefore, tierAfter, reason, now],
    );
  }

  return {
    userId,
    pointsBefore: before,
    pointsAfter: after,
    tierBefore,
    tierAfter,
    upgraded: tierAfter > tierBefore,
    profile: vipProfileFor(after, Number(row.vip_lifetime_spent ?? 0), tierAfter),
  };
}

/**
 * Tracks lifetime gift spending ONLY (does NOT inflate VIP tier — anti-wash-trading!).
 */
export async function awardVipPoints(db: Db, userId: string, delta: number): Promise<VipTransition | null> {
  const spentDelta = Math.max(0, Math.trunc(Number(delta) || 0));
  if (spentDelta === 0) return null;
  await db.run(
    'UPDATE users SET vip_lifetime_spent = COALESCE(vip_lifetime_spent, 0) + ?, updated_at = ? WHERE id = ?',
    [spentDelta, nowMs(), userId],
  );
  return null;
}

/** Push the new badge to the owner after transaction commits. */
export function publishVipTransition(transition: VipTransition | null, _roomId?: string): void {
  if (!transition) return;
  emitUser(transition.userId, 'vip:update', {
    userId: transition.userId,
    points: transition.pointsAfter,
    rechargedDiamonds: transition.pointsAfter,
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

/** Top supporters ranked by verified recharged diamonds (all) or real gift spend (week/month). */
export async function vipLeaderboard(
  db: Db,
  period: VipLeaderboardPeriod = 'all',
  limit = 50,
): Promise<VipLeaderboardEntry[]> {
  const capped = Math.max(1, Math.min(100, Math.trunc(limit)));
  if (period === 'all') {
    const rows = await db.all<{
      id: string;
      username: string;
      display_name: string;
      avatar_url: string | null;
      vip_tier: number | null;
      vip_recharged_diamonds: number | null;
    }>(
      `SELECT id, username, display_name, avatar_url, vip_tier, vip_recharged_diamonds
         FROM users
        WHERE deleted_at IS NULL
          AND is_banned = 0
          AND COALESCE(is_unlimited_diamonds, 0) = 0
          AND COALESCE(is_vfx_test_account, 0) = 0
          AND COALESCE(vip_recharged_diamonds, 0) > 0
        ORDER BY vip_recharged_diamonds DESC, id ASC
        LIMIT ?`,
      [capped],
    );
    return rows.map((row, index) => {
      const recharged = Number(row.vip_recharged_diamonds ?? 0);
      return {
        rank: index + 1,
        user: {
          id: row.id,
          username: row.username,
          displayName: row.display_name,
          avatarUrl: row.avatar_url ?? null,
          vipTier: Number(row.vip_tier ?? tierForPoints(recharged).level),
          vipPoints: recharged,
        },
        points: recharged,
      };
    });
  }
  const since = nowMs() - (period === 'week' ? 7 : 30) * 24 * 60 * 60 * 1000;
  const rows = await db.all<{
    id: string;
    username: string;
    display_name: string;
    avatar_url: string | null;
    vip_tier: number | null;
    vip_recharged_diamonds: number | null;
    period_points: number;
  }>(
    `SELECT u.id, u.username, u.display_name, u.avatar_url, u.vip_tier, u.vip_recharged_diamonds,
            SUM(-t.amount) AS period_points
       FROM transactions t
       JOIN users u ON u.id = t.user_id
      WHERE t.type = 'gift_sent'
        AND t.created_at >= ?
        AND u.deleted_at IS NULL
        AND u.is_banned = 0
        AND COALESCE(u.is_unlimited_diamonds, 0) = 0
        AND COALESCE(u.is_vfx_test_account, 0) = 0
      GROUP BY u.id, u.username, u.display_name, u.avatar_url, u.vip_tier, u.vip_recharged_diamonds
      HAVING SUM(-t.amount) > 0
      ORDER BY period_points DESC, u.id ASC
      LIMIT ?`,
    [since, capped],
  );
  return rows.map((row, index) => {
    const recharged = Number(row.vip_recharged_diamonds ?? 0);
    return {
      rank: index + 1,
      user: {
        id: row.id,
        username: row.username,
        displayName: row.display_name,
        avatarUrl: row.avatar_url ?? null,
        vipTier: Number(row.vip_tier ?? tierForPoints(recharged).level),
        vipPoints: recharged,
      },
      points: Number(row.period_points ?? 0),
    };
  });
}
