/** Wallet: diamond balance, transactions, top-up packages & idempotent orders. */
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdminRole } from '../lib/roles.ts';
import {
  flag,
  loadTransactionDtos,
  mapWalletOrder,
  type TransactionRow,
  type UserRow,
  type WalletOrderRow,
} from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateDesc } from '../lib/paging.ts';
import { recordLedgerTxn, topupLines } from './ledger.ts';

export interface WalletPackage {
  id: string;
  name: string;
  diamonds: number;
  bonus: number;
  priceVnd: number;
  priceLabel: string;
  badge?: string;
}

/** Static store catalog (no payment gateway integration in this build). */
export const WALLET_PACKAGES: WalletPackage[] = [
  { id: 'p_60', name: 'Gói Khởi Đầu', diamonds: 60, bonus: 0, priceVnd: 20000, priceLabel: '20.000đ' },
  { id: 'p_300', name: 'Gói Ánh Trăng', diamonds: 300, bonus: 30, priceVnd: 99000, priceLabel: '99.000đ', badge: 'Phổ biến' },
  { id: 'p_600', name: 'Gói Ngân Hà', diamonds: 600, bonus: 80, priceVnd: 199000, priceLabel: '199.000đ' },
  { id: 'p_1500', name: 'Gói Hằng Nga', diamonds: 1500, bonus: 250, priceVnd: 499000, priceLabel: '499.000đ', badge: 'Giá trị nhất' },
  { id: 'p_3000', name: 'Gói Thiên Hà', diamonds: 3000, bonus: 600, priceVnd: 999000, priceLabel: '999.000đ' },
];

const METHODS = new Set(['demo', 'vnpay', 'momo']);

export function listPackages(): { items: WalletPackage[] } {
  return { items: WALLET_PACKAGES };
}

export function findPackage(packageId: string): WalletPackage | undefined {
  return WALLET_PACKAGES.find((p) => p.id === packageId);
}

export async function getWallet(db: Db, user: UserRow) {
  const totals = await db.one<{ topup: number; spent: number }>(
    `SELECT
       COALESCE(SUM(CASE WHEN type = 'topup' THEN amount ELSE 0 END), 0) AS topup,
       COALESCE(SUM(CASE WHEN type = 'gift_sent' THEN -amount ELSE 0 END), 0) AS spent
     FROM transactions WHERE user_id = ?`,
    [user.id],
  );
  const unlimited = flag(user.is_unlimited_diamonds) || isAdminRole(user.role);
  return {
    diamonds: unlimited ? -1 : Number(user.diamonds),
    isUnlimited: unlimited,
    totalTopup: Number(totals?.topup ?? 0),
    totalSpent: Number(totals?.spent ?? 0),
    level: Number(user.level ?? 1),
    xp: Number(user.xp ?? 0),
  };
}

export async function listTransactions(
  db: Db,
  userId: string,
  query: Record<string, unknown>,
): Promise<{ items: Awaited<ReturnType<typeof loadTransactionDtos>>; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<TransactionRow>(
    `SELECT * FROM transactions WHERE user_id = ?${c.sql} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [userId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  return { items: await loadTransactionDtos(db, items), nextCursor };
}

function lockUserSql(db: Db): string {
  return db.driver === 'postgres' ? 'SELECT * FROM users WHERE id = ? FOR UPDATE' : 'SELECT * FROM users WHERE id = ?';
}

export interface TopupInput {
  packageId: string;
  method: string;
  idempotencyKey: string;
}

export async function topup(
  db: Db,
  config: Config,
  user: UserRow,
  input: TopupInput,
): Promise<{ order: ReturnType<typeof mapWalletOrder>; balance: number }> {
  const pkg = findPackage(String(input.packageId));
  if (!pkg) throw notFound('Không tìm thấy gói kim cương');
  const method = String(input.method ?? 'demo');
  if (!METHODS.has(method)) throw badRequest('Phương thức thanh toán không hợp lệ');
  if (method === 'demo' && !config.enableDemoTopup) {
    throw forbidden('Nạp thử nghiệm (demo) đã bị tắt trên môi trường này', 'DEMO_TOPUP_DISABLED');
  }
  const key = String(input.idempotencyKey ?? '').trim();
  if (key.length < 3 || key.length > 120) throw badRequest('idempotencyKey là bắt buộc (3-120 ký tự)');

  const existing = await db.one<WalletOrderRow>('SELECT * FROM wallet_orders WHERE user_id = ? AND idempotency_key = ?', [
    user.id,
    key,
  ]);
  if (existing) {
    const fresh = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [user.id]);
    const unlimited = flag(fresh?.is_unlimited_diamonds) || isAdminRole(fresh?.role ?? 'user');
    return { order: mapWalletOrder(existing), balance: unlimited ? -1 : Number(fresh?.diamonds ?? 0) };
  }

  const orderId = uuid();
  const now = nowMs();
  const totalDiamonds = pkg.diamonds + pkg.bonus;
  const completed = method === 'demo';
  const orderRow: WalletOrderRow = {
    id: orderId,
    user_id: user.id,
    package_id: pkg.id,
    diamonds: totalDiamonds,
    amount_vnd: pkg.priceVnd,
    method,
    status: completed ? 'completed' : 'pending',
    idempotency_key: key,
    payment_url: completed ? null : `${config.publicBaseUrl}/api/v1/wallet/orders/${orderId}`,
    created_at: now,
    completed_at: completed ? now : null,
  };

  try {
    const balance = await db.tx(async (tx) => {
      await tx.run(
        `INSERT INTO wallet_orders (id, user_id, package_id, diamonds, amount_vnd, method, status, idempotency_key, payment_url, created_at, completed_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          orderRow.id,
          orderRow.user_id,
          orderRow.package_id,
          orderRow.diamonds,
          orderRow.amount_vnd,
          orderRow.method,
          orderRow.status,
          orderRow.idempotency_key,
          orderRow.payment_url,
          orderRow.created_at,
          orderRow.completed_at,
        ],
      );
      const inside = await tx.one<UserRow>(lockUserSql(tx), [user.id]);
      if (!inside) throw notFound('Không tìm thấy người dùng');
      const unlimited = flag(inside.is_unlimited_diamonds) || isAdminRole(inside.role);
      if (!completed) return unlimited ? -1 : Number(inside.diamonds);

      const newBalance = Number(inside.diamonds) + totalDiamonds;
      await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [newBalance, now, user.id]);
      await tx.run(
        `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
         VALUES (?, ?, 'topup', ?, ?, 'diamond', ?, NULL, NULL, NULL, ?)`,
        [uuid(), user.id, totalDiamonds, newBalance, `Nạp ${pkg.name}`, now],
      );
      // ---- double-entry journal: user_diamond +N / iap_clearing −N ----
      // Idempotency key is the order id so a replayed order can never double-post.
      await recordLedgerTxn(tx, {
        txnId: orderRow.id,
        refType: 'topup',
        refId: orderRow.id,
        idempotencyKey: `topup:${orderRow.id}`,
        lines: topupLines(totalDiamonds, user.id, newBalance),
      });
      return unlimited ? -1 : newBalance;
    });
    return { order: mapWalletOrder(orderRow), balance };
  } catch (err) {
    // Concurrent duplicate request won the unique index — replay that order.
    const raced = await db.one<WalletOrderRow>('SELECT * FROM wallet_orders WHERE user_id = ? AND idempotency_key = ?', [
      user.id,
      key,
    ]);
    if (raced) {
      const fresh = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [user.id]);
      const unlimited = flag(fresh?.is_unlimited_diamonds) || isAdminRole(fresh?.role ?? 'user');
      return { order: mapWalletOrder(raced), balance: unlimited ? -1 : Number(fresh?.diamonds ?? 0) };
    }
    throw err;
  }
}

export async function getOrder(
  db: Db,
  userId: string,
  orderId: string,
): Promise<{ order: ReturnType<typeof mapWalletOrder> }> {
  const row = await db.one<WalletOrderRow>('SELECT * FROM wallet_orders WHERE id = ? AND user_id = ?', [orderId, userId]);
  if (!row) throw notFound('Không tìm thấy đơn hàng');
  return { order: mapWalletOrder(row) };
}
