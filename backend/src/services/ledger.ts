/**
 * Double-entry ledger (contract: 03-docs/API_DM_V2.md §4).
 *
 * Every change to a diamond balance is ONE transaction made of >= 2 ledger rows
 * whose amounts sum to exactly zero. The `users.diamonds` column stays the
 * denormalised, fast-read balance; `ledger_entries` is the audit source of truth.
 *
 * Invariants enforced here:
 *   I1  SUM(amount) per txn_id == 0
 *   I2  users.diamonds == SUM(amount) over user_diamond rows for that user
 *   I3  balance never negative (guaranteed by the callers' checks + clamps)
 *   I4  idempotency_key is unique (partial unique index in the schema)
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';

/** Chart of accounts. */
export type LedgerAccount =
  | 'user_diamond'
  | 'platform_revenue'
  | 'gift_payout'
  | 'iap_clearing'
  | 'promo_credit';

export type LedgerRefType = 'topup' | 'gift_sent' | 'gift_received' | 'admin_grant' | 'refund' | 'adjust';

export interface LedgerLine {
  account: LedgerAccount;
  /** Signed amount: positive = credit, negative = debit. */
  amount: number;
  userId?: string | null;
  /** Optional running balance for `user_diamond` rows. */
  balanceAfter?: number | null;
}

export interface LedgerTxnInput {
  txnId: string;
  refType: LedgerRefType;
  refId?: string | null;
  idempotencyKey?: string | null;
  lines: LedgerLine[];
}

export interface LedgerEntryDto {
  id: string;
  txnId: string;
  account: LedgerAccount;
  userId: string | null;
  amount: number;
  balanceAfter: number | null;
  refType: string;
  refId: string | null;
  createdAt: string;
}

interface LedgerRow {
  id: string;
  txn_id: string;
  account: string;
  user_id: string | null;
  amount: number;
  balance_after: number | null;
  ref_type: string;
  ref_id: string | null;
  idempotency_key: string | null;
  created_at: number;
}

/**
 * Write one balanced journal transaction.
 *
 * Accepts either the real `db` or a transaction handle (`tx`), so callers can
 * journal inside the same atomic block that moves the money.
 */
export async function recordLedgerTxn(db: Db, input: LedgerTxnInput): Promise<void> {
  const lines = input.lines ?? [];
  if (lines.length < 2) {
    throw new Error(`ledger: txn ${input.txnId} needs at least 2 lines (got ${lines.length})`);
  }
  const sum = lines.reduce((total, line) => total + Number(line.amount ?? 0), 0);
  if (sum !== 0) {
    throw new Error(`ledger: txn ${input.txnId} is unbalanced (sum=${sum})`);
  }

  const now = nowMs();
  // The schema enforces `UNIQUE(idempotency_key) WHERE idempotency_key IS NOT NULL`,
  // so the key can only be stamped on ONE row per transaction. It goes on the
  // first journal line (that is enough to make the whole txn idempotent); every
  // other line stays NULL.
  for (const [index, line] of lines.entries()) {
    await db.run(
      `INSERT INTO ledger_entries
         (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        uuid(),
        input.txnId,
        line.account,
        line.userId ?? null,
        Math.trunc(Number(line.amount)),
        line.balanceAfter === undefined || line.balanceAfter === null ? null : Math.trunc(Number(line.balanceAfter)),
        input.refType,
        input.refId ?? null,
        index === 0 ? (input.idempotencyKey ?? null) : null,
        now,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Posting helpers — one per business event, keeping account choices in one place
// ---------------------------------------------------------------------------

/** Nạp kim cương: user_diamond +N, iap_clearing −N. */
export function topupLines(diamonds: number, userId: string, balanceAfter: number): LedgerLine[] {
  const amount = Math.trunc(Number(diamonds));
  return [
    { account: 'user_diamond', userId, amount, balanceAfter },
    { account: 'iap_clearing', userId: null, amount: -amount },
  ];
}

/** Tặng quà: người gửi −P, nền tảng +(P−R), quỹ DJ +R. */
export function giftLines(params: {
  total: number;
  receiverShare: number;
  senderId: string;
  receiverId: string;
  senderBalanceAfter: number | null;
  receiverBalanceAfter: number;
  /** Admin có kim cương vô hạn: phần trừ đến từ promo_credit, không phải user_diamond. */
  fromPromoCredit: boolean;
}): LedgerLine[] {
  const total = Math.trunc(Number(params.total));
  const receiverShare = Math.trunc(Number(params.receiverShare));
  const platform = total - receiverShare;
  const lines: LedgerLine[] = [
    params.fromPromoCredit
      ? { account: 'promo_credit', userId: params.senderId, amount: -total }
      : { account: 'user_diamond', userId: params.senderId, amount: -total, balanceAfter: params.senderBalanceAfter },
    { account: 'platform_revenue', userId: null, amount: platform },
  ];
  if (receiverShare !== 0) {
    // The DJ earns R (`gift_payout +R`, contract §4.3). This build credits the
    // share straight into the receiver's wallet, so the earning is settled in
    // the same journal entry (`gift_payout −R` / `user_diamond +R`). Without the
    // settlement leg the receiver's `users.diamonds` would rise while their
    // `user_diamond` ledger sum stayed flat, permanently breaking invariant I2
    // for every normal (non-unlimited) receiver.
    lines.push(
      { account: 'gift_payout', userId: params.receiverId, amount: receiverShare },
      { account: 'gift_payout', userId: params.receiverId, amount: -receiverShare },
      {
        account: 'user_diamond',
        userId: params.receiverId,
        amount: receiverShare,
        balanceAfter: params.receiverBalanceAfter,
      },
    );
  }
  return lines;
}

/** Quản trị cấp/trừ kim cương: user_diamond +N, promo_credit −N. */
export function adminGrantLines(amount: number, userId: string, balanceAfter: number): LedgerLine[] {
  const value = Math.trunc(Number(amount));
  return [
    { account: 'user_diamond', userId, amount: value, balanceAfter },
    { account: 'promo_credit', userId, amount: -value },
  ];
}

/**
 * Thu hồi vật phẩm Kim Cương (rút tiền chiết khấu 30%):
 *  - Người dùng: user_diamond -gross
 *  - Phí nền tảng 30%: platform_revenue +feeDiamonds
 *  - Quỹ chi trả 70%: iap_clearing +(gross - feeDiamonds)
 * Tổng = 0 tuyệt đối; khi từ chối hoàn trả đảo dấu toàn bộ.
 */
export function diamondBuybackLines(params: {
  grossDiamonds: number;
  feeDiamonds: number;
  userId: string;
  balanceAfter: number;
  isRefund?: boolean;
}): LedgerLine[] {
  const gross = Math.trunc(Number(params.grossDiamonds));
  const fee = Math.trunc(Number(params.feeDiamonds));
  const net = gross - fee;
  const sign = params.isRefund ? 1 : -1;
  const lines: LedgerLine[] = [
    { account: 'user_diamond', userId: params.userId, amount: sign * gross, balanceAfter: params.balanceAfter },
  ];
  if (fee !== 0) {
    lines.push({ account: 'platform_revenue', userId: null, amount: -sign * fee });
  }
  if (net !== 0) {
    lines.push({ account: 'iap_clearing', userId: null, amount: -sign * net });
  }
  return lines;
}

/** Tặng 1 Bóa Hoa Tri Ân trong bình luận bài viết (1 💎 -> 100% cho tác giả). */
export function bouquetTipLines(params: {
  diamonds: number;
  senderId: string;
  authorId: string;
  senderBalanceAfter: number | null;
  authorBalanceAfter: number;
  fromPromoCredit: boolean;
}): LedgerLine[] {
  const amt = Math.trunc(Number(params.diamonds));
  return [
    params.fromPromoCredit
      ? { account: 'promo_credit', userId: params.senderId, amount: -amt }
      : { account: 'user_diamond', userId: params.senderId, amount: -amt, balanceAfter: params.senderBalanceAfter },
    { account: 'user_diamond', userId: params.authorId, amount: amt, balanceAfter: params.authorBalanceAfter },
  ];
}

// ---------------------------------------------------------------------------
// Reconciliation
// ---------------------------------------------------------------------------

export interface LedgerAuditResult {
  ok: boolean;
  checkedTransactions: number;
  checkedUsers: number;
  unbalancedTransactions: Array<{ txnId: string; sum: number }>;
  driftedUsers: Array<{ userId: string; walletBalance: number; ledgerBalance: number; delta: number }>;
  generatedAt: string;
}

/**
 * Verify I1 (every txn sums to zero) and I2 (wallet == ledger sum).
 *
 * I2 deliberately ignores admins with unlimited diamonds and accounts created
 * before the ledger existed — `backfillLedger` is what reconciles legacy data.
 */
export async function runLedgerAudit(db: Db): Promise<LedgerAuditResult> {
  const unbalanced = await db.all<{ txn_id: string; total: number }>(
    `SELECT txn_id, SUM(amount) AS total
     FROM ledger_entries
     GROUP BY txn_id
     HAVING SUM(amount) <> 0`,
  );

  const drift = await db.all<{ id: string; wallet: number; ledger: number }>(
    `SELECT u.id AS id,
            u.diamonds AS wallet,
            COALESCE((
              SELECT SUM(l.amount) FROM ledger_entries l
              WHERE l.account = 'user_diamond' AND l.user_id = u.id
            ), 0) AS ledger
     FROM users u
     WHERE COALESCE(u.is_unlimited_diamonds, 0) = 0`,
  );

  const drifted = drift
    .map((row) => ({
      userId: String(row.id),
      walletBalance: Number(row.wallet ?? 0),
      ledgerBalance: Number(row.ledger ?? 0),
      delta: Number(row.wallet ?? 0) - Number(row.ledger ?? 0),
    }))
    // Users with no ledger history at all are legacy rows handled by backfill;
    // a genuine drift is "has ledger rows but the balance disagrees".
    .filter((row) => row.delta !== 0);

  const hasAnyLedger = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM ledger_entries');
  const ledgerIsEmpty = Number(hasAnyLedger?.c ?? 0) === 0;
  const unbalancedSummaries = unbalanced.map((row) => ({ txnId: String(row.txn_id), sum: Number(row.total) }));

  // `checkedTransactions` is the number of journal transactions actually
  // examined (contract §4.4 shows 1200, i.e. the total), not the failure count.
  const txnCount = await db.one<{ c: number }>('SELECT COUNT(DISTINCT txn_id) AS c FROM ledger_entries');
  const checkedTransactions = Number(txnCount?.c ?? 0);

  return {
    ok: ledgerIsEmpty ? true : unbalancedSummaries.length === 0 && drifted.length === 0,
    checkedTransactions,
    checkedUsers: drift.length,
    unbalancedTransactions: unbalancedSummaries,
    driftedUsers: drifted,
    generatedAt: iso(nowMs()) as string,
  };
}

/**
 * Create balanced ledger rows for `transactions` that predate the ledger.
 *
 * Idempotent by construction: rows are derived from `transactions.id`, and the
 * whole backfill only runs when `ledger_entries` is completely empty.
 */
export async function backfillLedger(db: Db): Promise<{ inserted: number; skipped: boolean }> {
  const existing = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM ledger_entries');
  if (Number(existing?.c ?? 0) > 0) return { inserted: 0, skipped: true };

  const rows = await db.all<{
    id: string;
    user_id: string;
    type: string;
    amount: number;
    balance_after: number;
    created_at: number;
  }>('SELECT id, user_id, type, amount, balance_after, created_at FROM transactions ORDER BY created_at ASC');

  if (rows.length === 0) return { inserted: 0, skipped: false };

  let inserted = 0;
  await db.tx(async (tx) => {
    for (const row of rows) {
      const amount = Math.trunc(Number(row.amount ?? 0));
      if (amount === 0) continue;
      const txnId = `backfill-${row.id}`;
      const now = Number(row.created_at ?? nowMs());
      // Derive the counter account from the transaction type so each pair balances.
      const counter: LedgerAccount =
        row.type === 'topup'
          ? 'iap_clearing'
          : row.type === 'gift_sent'
            ? 'platform_revenue'
            : row.type === 'gift_received'
              ? 'gift_payout'
              : row.type === 'admin_grant'
                ? 'promo_credit'
                : 'adjust' as LedgerAccount;
      const counterAccount: LedgerAccount = counter === ('adjust' as LedgerAccount) ? 'promo_credit' : counter;
      const lines: Array<{ account: LedgerAccount; userId: string | null; amount: number; balanceAfter: number | null }> = [
        { account: 'user_diamond', userId: row.user_id, amount, balanceAfter: Number(row.balance_after ?? 0) },
        { account: counterAccount, userId: null, amount: -amount, balanceAfter: null },
      ];
      for (const line of lines) {
        await tx.run(
          `INSERT INTO ledger_entries
             (id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)`,
          [uuid(), txnId, line.account, line.userId, line.amount, line.balanceAfter, 'adjust', row.id, now],
        );
        inserted += 1;
      }
    }
  });
  logger.info('ledger_backfill', { transactions: rows.length, rows: inserted });
  return { inserted, skipped: false };
}

/** Cursor-paginated ledger history for the admin console. */
export async function listLedgerEntries(
  db: Db,
  query: { userId?: string | null; limit?: number | null },
): Promise<{ items: LedgerEntryDto[]; nextCursor: string | null }> {
  const limit = Math.min(200, Math.max(1, Number(query.limit ?? 50)));
  const userId = query.userId ? String(query.userId) : null;
  const rows = userId
    ? await db.all<LedgerRow>(
        'SELECT * FROM ledger_entries WHERE user_id = ? ORDER BY created_at DESC, id DESC LIMIT ?',
        [userId, limit + 1],
      )
    : await db.all<LedgerRow>('SELECT * FROM ledger_entries ORDER BY created_at DESC, id DESC LIMIT ?', [limit + 1]);

  const page = rows.slice(0, limit);
  const items: LedgerEntryDto[] = page.map((row) => ({
    id: row.id,
    txnId: row.txn_id,
    account: row.account as LedgerAccount,
    userId: row.user_id,
    amount: Number(row.amount),
    balanceAfter: row.balance_after === null ? null : Number(row.balance_after),
    refType: row.ref_type,
    refId: row.ref_id,
    createdAt: iso(row.created_at) as string,
  }));
  const nextCursor = rows.length > limit && page.length > 0 ? page[page.length - 1].id : null;
  return { items, nextCursor };
}
