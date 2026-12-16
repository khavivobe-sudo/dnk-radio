/** Admin control room: stats, user management, bans, diamond grants, ghost mode. */
import type { Db } from '../db/types.ts';
import { DAY_MS, nowMs } from '../lib/clock.ts';
import { ApiError, badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin, isSuperadmin } from '../lib/roles.ts';
import {
  flag,
  mapUserPrivate,
  userStats,
  type UserPrivateDto,
  type UserRow,
} from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateDesc } from '../lib/paging.ts';
import { adminLiveRooms, adminRoomStats, listRooms } from './rooms.ts';
import { actorOf, createNotification } from './notifications.ts';
import { adminGrantLines, recordLedgerTxn } from './ledger.ts';
import { logger } from '../lib/logger.ts';
import { disconnectUserSockets } from '../realtime/broadcast.ts';

export const ADMIN_MAX_SINGLE_DIAMOND_GRANT = 500_000;
export const ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL = 2_000_000;

let diamondGrantQueue: Promise<unknown> = Promise.resolve();

function serializeDiamondGrant<T>(task: () => Promise<T>): Promise<T> {
  const next = diamondGrantQueue.then(task, task);
  diamondGrantQueue = next.then(
    () => undefined,
    () => undefined,
  );
  return next;
}

export interface AdminStats {
  users: number;
  liveRooms: number;
  listeners: number;
  diamondsInCirculation: number;
  reportsPending: number;
  reportsToday: number;
  giftsToday: number;
  topRooms: unknown[];
}

export async function getStats(db: Db): Promise<AdminStats> {
  const dayStart = Math.floor(nowMs() / DAY_MS) * DAY_MS;
  const users = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM users');
  const roomsStats = await adminRoomStats(db);
  const diamonds = await db.one<{ s: number | null }>(
    'SELECT SUM(diamonds) AS s FROM users WHERE is_unlimited_diamonds = 0',
  );
  const reportsPending = await db.one<{ c: number }>("SELECT COUNT(*) AS c FROM reports WHERE status = 'pending'");
  const reportsToday = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM reports WHERE created_at >= ?', [dayStart]);
  const giftsToday = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM gift_events WHERE created_at >= ?', [dayStart]);
  const top = await listRooms(db, { limit: 5 });
  return {
    users: Number(users?.c ?? 0),
    liveRooms: roomsStats.liveRooms,
    listeners: roomsStats.listeners,
    diamondsInCirculation: Number(diamonds?.s ?? 0),
    reportsPending: Number(reportsPending?.c ?? 0),
    reportsToday: Number(reportsToday?.c ?? 0),
    giftsToday: Number(giftsToday?.c ?? 0),
    topRooms: top.items,
  };
}

export async function listUsers(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: UserPrivateDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 100);
  const cursor = decodeCursor(rawCursor);
  const conditions: string[] = ['1 = 1'];
  const params: Array<string | number> = [];
  const q = typeof query.q === 'string' ? query.q.trim() : '';
  if (q) {
    conditions.push('(LOWER(username) LIKE ? OR LOWER(display_name) LIKE ? OR LOWER(COALESCE(email, \'\')) LIKE ?)');
    params.push(`%${q.toLowerCase()}%`, `%${q.toLowerCase()}%`, `%${q.toLowerCase()}%`);
  }
  const c = descCursorClause(cursor);
  if (c.sql) {
    conditions.push(c.sql.replace(/^ AND /, ''));
    params.push(...c.params);
  }
  const rows = await db.all<UserRow>(
    `SELECT * FROM users WHERE ${conditions.join(' AND ')} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  const stats = await userStats(db, items.map((r) => r.id));
  return { items: items.map((row) => mapUserPrivate(row, stats.get(row.id))), nextCursor };
}

export interface BanInput {
  reason: string;
  permanent?: boolean;
  days?: number;
}

export async function banUser(
  db: Db,
  actor: UserRow,
  targetId: string,
  input: BanInput,
): Promise<{ ok: true }> {
  const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [targetId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  if (target.id === actor.id) throw badRequest('Không thể tự khoá tài khoản của mình');
  if (isAdmin(target) && !isSuperadmin(actor)) throw forbidden('Chỉ superadmin mới có thể khoá tài khoản quản trị');
  const reason = String(input.reason ?? '').trim();
  if (reason.length < 1 || reason.length > 500) throw badRequest('Lý do khoá phải từ 1-500 ký tự');
  const permanent = input.permanent !== false;
  const days = Number.isFinite(input.days) ? Math.min(3650, Math.max(1, Number(input.days))) : 7;
  const now = nowMs();
  const banExpiresAt = permanent ? null : now + days * DAY_MS;
  await db.run('UPDATE users SET is_banned = 1, ban_reason = ?, ban_expires_at = ?, updated_at = ? WHERE id = ?', [
    reason,
    banExpiresAt,
    now,
    targetId,
  ]);
  await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND revoked = 0', [targetId]);
  // Immediately sever any active Socket.IO sessions for the banned user.
  disconnectUserSockets(targetId, { reason: 'account_banned' });
  await createNotification(db, {
    userId: targetId,
    type: 'admin',
    title: 'Tài khoản của bạn đã bị khóa',
    body: reason,
    data: { permanent, days: permanent ? null : days, by: actor.username, action: 'ban_user' },
    actor: actorOf(actor),
  });
  logger.info('admin_ban_user', { actor: actor.username, targetId, permanent });
  return { ok: true };
}

export async function unbanUser(db: Db, actor: UserRow, targetId: string): Promise<{ ok: true }> {
  const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [targetId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  await db.run('UPDATE users SET is_banned = 0, ban_reason = NULL, ban_expires_at = NULL, updated_at = ? WHERE id = ?', [
    nowMs(),
    targetId,
  ]);
  await createNotification(db, {
    userId: targetId,
    type: 'admin',
    title: 'Tài khoản của bạn đã được mở khóa',
    body: 'Bạn có thể tiếp tục sử dụng DNK Radio.',
    data: { by: actor.username, action: 'unban' },
    actor: actorOf(actor),
  });
  return { ok: true };
}

export async function grantDiamonds(
  db: Db,
  actor: UserRow,
  targetId: string,
  input: { amount: number; note?: string },
): Promise<{ balance: number }> {
  const amount = Number(input.amount);
  if (!Number.isInteger(amount) || amount === 0 || Math.abs(amount) > 1_000_000) {
    throw badRequest('amount phải là số nguyên khác 0, tối đa 1.000.000');
  }
  if (amount > 0) {
    try {
      const lockRow = await db.one<{ value_json: string }>(
        "SELECT value_json FROM admin_security_state WHERE key = 'emergency_lockdown'",
      );
      if (lockRow) {
        const parsed = JSON.parse(lockRow.value_json || '{}') as { freezeDiamondGrants?: boolean };
        if (parsed.freezeDiamondGrants === true) {
          throw new ApiError(
            503,
            'EMERGENCY_LOCKDOWN_ACTIVE',
            'Hệ thống đang bật ĐÓNG BĂNG KHẨN CẤP cấp phát Kim Cương (DEFCON Lockdown).',
          );
        }
      }
    } catch (err) {
      if (err instanceof ApiError) throw err;
    }
  }
  // Financial circuit breaker: enforced across BOTH legacy `/admin/users/:id/diamonds`
  // AND Zero-Trust `/admin-portal/members/:id/diamonds` so a compromised admin token
  // can never bypass single-grant or rolling 24h mint caps.
  if (amount > ADMIN_MAX_SINGLE_DIAMOND_GRANT) {
    throw forbidden(
      `Vượt hạn mức an toàn tối đa ${ADMIN_MAX_SINGLE_DIAMOND_GRANT.toLocaleString('en-US')} Kim Cương cho mỗi lần cấp phát`,
    );
  }
  const note = (input.note ?? '').slice(0, 200);
  const grantId = uuid();
  const result = await serializeDiamondGrant(async () => {
    const now = nowMs();
    if (amount > 0) {
      const since = now - DAY_MS;
      const sumRow = await db.one<{ total: number | string | null }>(
        "SELECT COALESCE(SUM(amount), 0) AS total FROM transactions WHERE type = 'admin_grant' AND amount > 0 AND created_at >= ?",
        [since],
      );
      const granted24h = Number(sumRow?.total ?? 0);
      if (granted24h + amount > ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL) {
        throw forbidden(
          `Đã chạm cầu chì bảo vệ kinh tế 24h (${ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL.toLocaleString('en-US')} Kim Cương/ngày)`,
        );
      }
    }
    return db.tx(
      async (tx) => {
        const lockSql = tx.driver === 'postgres' ? 'SELECT * FROM users WHERE id = ? FOR UPDATE' : 'SELECT * FROM users WHERE id = ?';
        const target = await tx.one<UserRow>(lockSql, [targetId]);
        if (!target) throw notFound('Không tìm thấy người dùng');
        if (flag(target.is_vfx_test_account) && amount > 0) {
          throw forbidden('Tài khoản test hiệu ứng (VFX-only) không được phép cộng Kim Cương thật');
        }
        const unlimited = flag(target.is_unlimited_diamonds) || isAdmin(target);
        const beforeBalance = Number(target.diamonds);
        const newBalance = Math.max(0, beforeBalance + amount);
        const actualDelta = unlimited ? amount : newBalance - beforeBalance;
        if (!unlimited) {
          await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [newBalance, now, targetId]);
        }
        await tx.run(
          `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
           VALUES (?, ?, 'admin_grant', ?, ?, 'diamond', ?, NULL, NULL, NULL, ?)`,
          [
            grantId,
            targetId,
            actualDelta,
            unlimited ? -1 : newBalance,
            note ? `Quản trị viên tặng kim cương: ${note}` : `Quản trị viên tặng kim cương`,
            now,
          ],
        );
        // ---- double-entry journal: user_diamond +N / promo_credit −N ----
        // Admin grants are promotional credit, never revenue.
        if (!unlimited && actualDelta !== 0) {
          await recordLedgerTxn(tx, {
            txnId: grantId,
            refType: 'admin_grant',
            refId: grantId,
            lines: adminGrantLines(actualDelta, targetId, newBalance),
          });
        }
        return unlimited ? -1 : newBalance;
      },
      { immediate: true },
    );
  });
  await createNotification(db, {
    userId: targetId,
    type: 'admin',
    title: amount > 0 ? `Bạn được tặng ${amount} kim cương` : `Kim cương bị trừ ${Math.abs(amount)}`,
    body: note || 'Từ ban quản trị DNK Radio.',
    data: { amount, by: actor.username, action: 'grant_diamonds' },
    actor: actorOf(actor),
  });
  logger.info('admin_grant_diamonds', { actor: actor.username, targetId, amount });
  return { balance: result };
}

export async function setGhostMode(db: Db, admin: UserRow, enabled: boolean): Promise<{ ghostMode: boolean }> {
  if (!isAdmin(admin)) throw forbidden('Chỉ quản trị viên mới có thể bật chế độ ẩn');
  await db.run('UPDATE users SET ghost_mode = ?, updated_at = ? WHERE id = ?', [enabled ? 1 : 0, nowMs(), admin.id]);
  logger.info('admin_ghost_mode', { admin: admin.username, enabled });
  return { ghostMode: enabled };
}

export async function listLiveRooms(db: Db): Promise<{ items: unknown[] }> {
  return adminLiveRooms(db);
}

export { adminRoomStats };
