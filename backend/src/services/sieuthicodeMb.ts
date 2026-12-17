/**
 * Direct MB Bank Auto-Payment Gateway Integration via `api.sieuthicode.vn` (`v8.0.0`)
 *
 * Receiving Bank Account (Founder):
 *  - Bank        : MB Bank (Ngân hàng Quân Đội · BIN 970422)
 *  - Account No. : 030903030309 (overridable via PAYMENT_BANK_ACCOUNT)
 *  - Account Name: NGUYEN DU NU KHA (overridable via PAYMENT_BANK_ACCOUNT_NAME)
 *  - Rate        : 1,000 VNĐ = 1 Kim Cương (strictly computed from actual received bank credit)
 *
 * Security & Anti-Hack Guarantees:
 *  1. NEVER trusts client-supplied amount/status: credits ONLY `Math.floor(actualBankVnd / 1000)`.
 *  2. Deduplicates EVERY bank transaction by unique `bank_txn_id` PRIMARY KEY inside `bank_transactions`.
 *  3. Atomic SQL settlement (`BEGIN IMMEDIATE` / `SELECT ... FOR UPDATE`) with conditional
 *     `UPDATE wallet_orders SET status = 'completed' WHERE id = ? AND status = 'pending'`.
 *  4. Ignores outgoing (`OUT`/`DEBIT`) or non-positive (`<= 0`) transactions completely.
 *  5. Double-entry balanced ledger (`SUM = 0`) + instant Telegram balance alert + anomaly watchdog.
 */
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';
import { isAdminRole } from '../lib/roles.ts';
import { flag, type UserRow, type WalletOrderRow } from '../lib/shapes.ts';
import { assertSafeOutboundUrl } from '../lib/ssrf.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { recordLedgerTxn, topupLines } from './ledger.ts';
import { createNotification } from './notifications.ts';
import { notifyTelegramAnomalyAlert, notifyTelegramTopup } from './telegramNotify.ts';
import { awardVipRechargeDiamonds, publishVipTransition } from './vip.ts';

export const VND_PER_DIAMOND = 1000;
export const MIN_TOPUP_VND = 10_000;
export const MAX_TOPUP_VND = 50_000_000;
export const ORDER_EXPIRY_MS = 30 * 60 * 1000; // 30 minutes
export const ANOMALY_BALANCE_ALERT_THRESHOLD = 10_000; // >= 10,000 diamonds (~10M VND) triggers instant founder Telegram alert

export interface BankReceiverInfo {
  bankCode: string;
  bankBin: string;
  bankName: string;
  accountNumber: string;
  accountName: string;
}

export function getBankReceiverInfo(): BankReceiverInfo {
  return {
    bankCode: (process.env.PAYMENT_BANK_CODE ?? 'MB').trim().toUpperCase(),
    bankBin: (process.env.PAYMENT_BANK_BIN ?? '970422').trim(),
    bankName: (process.env.PAYMENT_BANK_NAME ?? 'MB Bank (Ngân hàng Quân Đội)').trim(),
    accountNumber: (process.env.PAYMENT_BANK_ACCOUNT ?? '030903030309').trim(),
    accountName: (process.env.PAYMENT_BANK_ACCOUNT_NAME ?? 'NGUYEN DU NU KHA').trim(),
  };
}

export function buildVietQrUrl(amountVnd: number, transferCode: string, bank = getBankReceiverInfo()): string {
  const amt = Math.max(0, Math.trunc(amountVnd));
  return (
    `https://img.vietqr.io/image/${encodeURIComponent(bank.bankBin)}-${encodeURIComponent(bank.accountNumber)}-compact2.png` +
    `?amount=${amt}&addInfo=${encodeURIComponent(transferCode)}&accountName=${encodeURIComponent(bank.accountName)}`
  );
}

const CODE_ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'; // Crockford-safe (no 0/O/1/I ambiguity)

/** Generates a collision-resistant transfer memo code like `DNK7K9M4P2Q`. */
export function generateTransferCode(): string {
  const bytes = randomBytes(8);
  let out = 'DNK';
  for (let i = 0; i < 8; i++) {
    out += CODE_ALPHABET[bytes[i] % CODE_ALPHABET.length];
  }
  return out;
}

/** Extracts our `DNK[A-Z0-9]{8}` memo code anywhere inside noisy bank transfer descriptions. */
export function extractTransferCode(description: string): string | null {
  const normalized = String(description || '')
    .toUpperCase()
    .replace(/[^A-Z0-9\s]/g, ' ');
  const match = /\b(DNK[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8})\b/.exec(normalized);
  if (match) return match[1];
  // Some banking apps concatenate memo without spaces around DNK...
  const compact = String(description || '')
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '');
  const fuzzy = /(DNK[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8})/.exec(compact);
  return fuzzy ? fuzzy[1] : null;
}

export interface SieuthiCodeConfig {
  configured: boolean;
  endpointUrl: string | null;
  webhookSecret: string;
}

export function getSieuthiCodeConfig(): SieuthiCodeConfig {
  const directUrl = (process.env.SIEUTHICODE_API_URL ?? '').trim();
  const baseUrl = (process.env.SIEUTHICODE_BASE_URL ?? 'https://api.sieuthicode.vn').trim().replace(/\/+$/, '');
  const password = (process.env.SIEUTHICODE_MB_PASSWORD ?? '').trim();
  const account = (process.env.SIEUTHICODE_MB_ACCOUNT ?? getBankReceiverInfo().accountNumber).trim();
  const token = (process.env.SIEUTHICODE_MB_TOKEN ?? '').trim();
  const webhookSecret = (process.env.PAYMENT_WEBHOOK_SECRET ?? '').trim();

  let endpointUrl: string | null = null;
  if (directUrl.startsWith('https://') || directUrl.startsWith('http://')) {
    try {
      endpointUrl = assertSafeOutboundUrl(directUrl, {
        allowHttpInDev: true,
        allowLoopbackInTest: true,
        label: 'SIEUTHICODE_API_URL',
      }).toString();
    } catch (err) {
      logger.warn('sieuthicode_invalid_api_url', { error: err instanceof Error ? err.message : String(err) });
      endpointUrl = null;
    }
  } else if (token.length > 0) {
    try {
      assertSafeOutboundUrl(baseUrl, {
        allowHttpInDev: true,
        allowLoopbackInTest: true,
        label: 'SIEUTHICODE_BASE_URL',
      });
      if (password.length > 0 && account.length > 0) {
        endpointUrl = `${baseUrl}/historyapimbv3/${encodeURIComponent(password)}/${encodeURIComponent(account)}/${encodeURIComponent(token)}`;
      } else {
        // api.sieuthicode.vn MBBank V1 endpoint requires only Token API (no bank password) and returns TranList + availableBalance.
        endpointUrl = `${baseUrl}/historyapimbbank/${encodeURIComponent(token)}`;
      }
    } catch (err) {
      logger.warn('sieuthicode_invalid_base_url', { error: err instanceof Error ? err.message : String(err) });
      endpointUrl = null;
    }
  }

  return {
    configured: Boolean(endpointUrl),
    endpointUrl,
    webhookSecret,
  };
}

export function verifyWebhookSecret(provided: string): boolean {
  const expected = getSieuthiCodeConfig().webhookSecret;
  if (!expected || !provided) return false;
  const a = createHash('sha256').update(provided.trim()).digest();
  const b = createHash('sha256').update(expected).digest();
  return timingSafeEqual(a, b);
}

export interface NormalizedBankTxn {
  bankTxnId: string;
  amountVnd: number;
  description: string;
  isCredit: boolean;
  bankBalanceVnd: number | null;
  raw: Record<string, unknown>;
}

/**
 * Parses all standard `api.sieuthicode.vn` MB Bank v3 JSON response shapes safely.
 * Returns ONLY normalized records; outgoing/invalid rows have `isCredit = false`.
 */
function parseNumericAmount(val: unknown): number | null {
  if (val === null || val === undefined) return null;
  if (typeof val === 'number') {
    return Number.isFinite(val) ? Math.trunc(val) : null;
  }
  const cleaned = String(val).replace(/[\s,]/g, '').trim();
  if (!cleaned || !/^-?\d+(?:\.\d+)?$/.test(cleaned)) return null;
  const num = Number(cleaned);
  return Number.isFinite(num) ? Math.trunc(num) : null;
}

function looksLikeSingleTxn(obj: Record<string, unknown>): boolean {
  const hasRef = Boolean(obj.refNo ?? obj.tranId ?? obj.transactionID ?? obj.transactionId ?? obj.id ?? obj.tid);
  const hasDesc = Boolean(obj.description ?? obj.content ?? obj.remark ?? obj.addDescription);
  return hasRef && hasDesc;
}

export function parseSieuthiCodePayload(payload: unknown): {
  bankBalanceVnd: number | null;
  transactions: NormalizedBankTxn[];
} {
  if (!payload || typeof payload !== 'object') {
    return { bankBalanceVnd: null, transactions: [] };
  }
  const root = payload as Record<string, unknown>;
  const data = (root.data && typeof root.data === 'object' && !Array.isArray(root.data) ? root.data : root) as Record<
    string,
    unknown
  >;

  const rawBalance = data.balance ?? root.balance ?? data.currentBalance ?? data.availableBalance ?? null;
  let bankBalanceVnd = parseNumericAmount(rawBalance);

  const listCandidate =
    (Array.isArray(data.TranList) ? data.TranList : null) ??
    (Array.isArray(root.TranList) ? root.TranList : null) ??
    (Array.isArray(data.transactions) ? data.transactions : null) ??
    (Array.isArray(data.tranList) ? data.tranList : null) ??
    (Array.isArray(data.transactionHistoryList) ? data.transactionHistoryList : null) ??
    (Array.isArray(root.transactions) ? root.transactions : null) ??
    (Array.isArray(root.tranList) ? root.tranList : null) ??
    (Array.isArray(root.data) ? root.data : null);

  const rawList: unknown[] =
    listCandidate ?? (looksLikeSingleTxn(data) ? [data] : looksLikeSingleTxn(root) ? [root] : []);

  const transactions: NormalizedBankTxn[] = [];
  for (const item of rawList) {
    if (!item || typeof item !== 'object') continue;
    const r = item as Record<string, unknown>;

    const refId = String(r.refNo ?? r.tranId ?? r.transactionID ?? r.transactionId ?? r.id ?? r.tid ?? '').trim();
    const primaryDesc = String(r.description ?? r.content ?? r.remark ?? '').trim();
    const extraDesc = String(r.addDescription ?? '').trim();
    const desc =
      primaryDesc && extraDesc && !primaryDesc.toUpperCase().includes(extraDesc.toUpperCase())
        ? `${primaryDesc} ${extraDesc}`.trim()
        : (primaryDesc || extraDesc);
    if (!refId || !desc) continue;

    // Determine incoming credit amount safely (MB Bank uses either creditAmount/debitAmount OR amount + type)
    let creditAmount = 0;
    let isCredit = false;

    if (r.creditAmount !== undefined) {
      const ca = Number(String(r.creditAmount).replace(/[^\d.-]/g, ''));
      const da = Number(String(r.debitAmount ?? 0).replace(/[^\d.-]/g, ''));
      if (Number.isFinite(ca) && ca > 0 && (!Number.isFinite(da) || da <= 0)) {
        creditAmount = Math.trunc(ca);
        isCredit = true;
      }
    } else if (r.amount !== undefined) {
      const amt = Number(String(r.amount).replace(/[^\d.-]/g, ''));
      const typ = String(r.type ?? r.transactionType ?? r.cd ?? 'IN').trim().toUpperCase();
      const outgoing = typ === 'OUT' || typ === 'DEBIT' || typ === 'D' || typ === 'DR' || amt < 0;
      if (!outgoing && Number.isFinite(amt) && amt > 0) {
        creditAmount = Math.trunc(amt);
        isCredit = true;
      }
    }

    const rowBalRaw = r.availableBalance ?? r.runningBalance ?? bankBalanceVnd;
    const rowBal = parseNumericAmount(rowBalRaw) ?? bankBalanceVnd;
    if (bankBalanceVnd === null && rowBal !== null) {
      bankBalanceVnd = rowBal;
    }

    transactions.push({
      bankTxnId: refId.slice(0, 120),
      amountVnd: creditAmount,
      description: desc.slice(0, 500),
      isCredit,
      bankBalanceVnd: rowBal,
      raw: r,
    });
  }

  return { bankBalanceVnd, transactions };
}

export interface ReconcileSummary {
  fetched: number;
  credited: number;
  duplicatesSkipped: number;
  unmatched: number;
  ignoredNonCredit: number;
  bankBalanceVnd: number | null;
}

/**
 * Reconciles a batch of incoming MB Bank transactions atomically & idempotently.
 * Can be called by the background poller, manual user check, admin sync, or webhook!
 */
export async function reconcileBankTransactions(
  db: Db,
  txns: NormalizedBankTxn[],
  provider = 'sieuthicode_mb',
  bankBalanceVnd: number | null = null,
): Promise<ReconcileSummary> {
  const bank = getBankReceiverInfo();
  const summary: ReconcileSummary = {
    fetched: txns.length,
    credited: 0,
    duplicatesSkipped: 0,
    unmatched: 0,
    ignoredNonCredit: 0,
    bankBalanceVnd,
  };

  for (const txn of txns) {
    if (!txn.isCredit || txn.amountVnd < VND_PER_DIAMOND) {
      summary.ignoredNonCredit += 1;
      continue;
    }

    const code = extractTransferCode(txn.description);
    if (!code) {
      summary.unmatched += 1;
      continue;
    }

    const diamondsToCredit = Math.floor(txn.amountVnd / VND_PER_DIAMOND);
    if (diamondsToCredit <= 0) {
      summary.ignoredNonCredit += 1;
      continue;
    }

    const now = nowMs();
    let settled: {
      orderId: string;
      userId: string;
      username: string;
      displayName: string;
      newBalance: number;
      creditedDiamonds: number;
      vipTransition: Awaited<ReturnType<typeof awardVipRechargeDiamonds>>;
      vipTierAfter: number;
    } | null = null;

    try {
      await db.tx(
        async (tx) => {
          // 1. Strict replay guard: bank_txn_id is PRIMARY KEY
          const already = await tx.one<{ bank_txn_id: string }>(
            'SELECT bank_txn_id FROM bank_transactions WHERE bank_txn_id = ?',
            [txn.bankTxnId],
          );
          if (already) {
            summary.duplicatesSkipped += 1;
            return;
          }

          // 2. Locate and row-lock pending wallet order by unique transfer_code (FOR UPDATE on PostgreSQL)
          const orderLockSql =
            tx.driver === 'postgres'
              ? 'SELECT * FROM wallet_orders WHERE transfer_code = ? FOR UPDATE'
              : 'SELECT * FROM wallet_orders WHERE transfer_code = ?';
          const order = await tx.one<WalletOrderRow & { transfer_code?: string | null }>(orderLockSql, [code]);

          if (!order) {
            // Record unmatched bank credit for admin audit without crediting anyone
            await tx.run(
              `INSERT INTO bank_transactions (bank_txn_id, provider, account_number, amount_vnd, description, transfer_code, order_id, user_id, credited_diamonds, bank_balance_vnd, status, raw_json, created_at)
               VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 0, ?, 'unmatched', ?, ?)`,
              [txn.bankTxnId, provider, bank.accountNumber, txn.amountVnd, txn.description, code, txn.bankBalanceVnd ?? bankBalanceVnd, JSON.stringify(txn.raw), now],
            );
            summary.unmatched += 1;
            return;
          }

          // 3. Lock user row (prevent race conditions with concurrent spends/withdrawals)
          const lockSql = tx.driver === 'postgres' ? 'SELECT * FROM users WHERE id = ? FOR UPDATE' : 'SELECT * FROM users WHERE id = ?';
          const user = await tx.one<UserRow>(lockSql, [order.user_id]);
          if (!user) {
            summary.unmatched += 1;
            return;
          }

          // 3B. Strict VFX-only isolation: NEVER credit real diamonds to `testqua` / VFX test accounts.
          if (flag(user.is_vfx_test_account)) {
            await tx.run(
              `INSERT INTO bank_transactions (bank_txn_id, provider, account_number, amount_vnd, description, transfer_code, order_id, user_id, credited_diamonds, bank_balance_vnd, status, raw_json, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 'vfx_test_blocked', ?, ?)`,
              [txn.bankTxnId, provider, bank.accountNumber, txn.amountVnd, txn.description, code, order.id, user.id, txn.bankBalanceVnd ?? bankBalanceVnd, JSON.stringify(txn.raw), now],
            );
            summary.ignoredNonCredit += 1;
            return;
          }

          // 4. Conditional atomic order settlement (never credit the same pending order twice)
          if (order.status !== 'pending') {
            await tx.run(
              `INSERT INTO bank_transactions (bank_txn_id, provider, account_number, amount_vnd, description, transfer_code, order_id, user_id, credited_diamonds, bank_balance_vnd, status, raw_json, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 'order_already_settled', ?, ?)`,
              [txn.bankTxnId, provider, bank.accountNumber, txn.amountVnd, txn.description, code, order.id, user.id, txn.bankBalanceVnd ?? bankBalanceVnd, JSON.stringify(txn.raw), now],
            );
            summary.duplicatesSkipped += 1;
            return;
          }

          const orderUpd = await tx.run(
            `UPDATE wallet_orders
                SET status = 'completed',
                    bank_txn_id = ?,
                    received_vnd = ?,
                    credited_diamonds = ?,
                    completed_at = ?
              WHERE id = ? AND status = 'pending'`,
            [txn.bankTxnId, txn.amountVnd, diamondsToCredit, now, order.id],
          );
          if (orderUpd.changes !== 1) {
            await tx.run(
              `INSERT INTO bank_transactions (bank_txn_id, provider, account_number, amount_vnd, description, transfer_code, order_id, user_id, credited_diamonds, bank_balance_vnd, status, raw_json, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 'order_already_settled', ?, ?)`,
              [txn.bankTxnId, provider, bank.accountNumber, txn.amountVnd, txn.description, code, order.id, user.id, txn.bankBalanceVnd ?? bankBalanceVnd, JSON.stringify(txn.raw), now],
            );
            summary.duplicatesSkipped += 1;
            return;
          }

          // Record bank transaction (unique PK enforces single settlement per bank_txn_id)
          await tx.run(
            `INSERT INTO bank_transactions (bank_txn_id, provider, account_number, amount_vnd, description, transfer_code, order_id, user_id, credited_diamonds, bank_balance_vnd, status, raw_json, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'credited', ?, ?)`,
            [
              txn.bankTxnId,
              provider,
              bank.accountNumber,
              txn.amountVnd,
              txn.description,
              code,
              order.id,
              user.id,
              diamondsToCredit,
              txn.bankBalanceVnd ?? bankBalanceVnd,
              JSON.stringify(txn.raw),
              now,
            ],
          );

          const unlimited = flag(user.is_unlimited_diamonds) || isAdminRole(user.role);
          const newBalance = unlimited ? Number(user.diamonds) : Number(user.diamonds) + diamondsToCredit;
          if (!unlimited) {
            await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [newBalance, now, user.id]);
          }

          const txnRowId = uuid();
          await tx.run(
            `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
             VALUES (?, ?, 'topup', ?, ?, 'diamond', ?, NULL, NULL, NULL, ?)`,
            [
              txnRowId,
              user.id,
              diamondsToCredit,
              unlimited ? -1 : newBalance,
              `Nạp MB Bank (${code}) · ${txn.amountVnd.toLocaleString('vi-VN')}đ`,
              now,
            ],
          );

          if (!unlimited) {
            await recordLedgerTxn(tx, {
              txnId: txnRowId,
              refType: 'topup',
              refId: order.id,
              idempotencyKey: `mb_topup:${txn.bankTxnId}`,
              lines: topupLines(diamondsToCredit, user.id, newBalance),
            });
          }

          const vipTransition = await awardVipRechargeDiamonds(tx, user.id, diamondsToCredit, 'mb_bank_topup');
          const vipTierAfter = vipTransition?.tierAfter ?? Number((user as unknown as { vip_tier?: number }).vip_tier ?? 0);

          settled = {
            orderId: order.id,
            userId: user.id,
            username: user.username,
            displayName: user.display_name,
            newBalance: unlimited ? -1 : newBalance,
            creditedDiamonds: diamondsToCredit,
            vipTransition,
            vipTierAfter,
          };
          summary.credited += 1;
        },
        { immediate: true },
      );
    } catch (err) {
      // Unique constraint collision under concurrent poll+webhook race -> harmless duplicate
      const msg = err instanceof Error ? err.message : String(err);
      if (/UNIQUE|duplicate key/i.test(msg)) {
        summary.duplicatesSkipped += 1;
        continue;
      }
      logger.error('mb_reconcile_txn_failed', { bankTxnId: txn.bankTxnId, error: msg });
      continue;
    }

    if (settled) {
      const s = settled as {
        orderId: string;
        userId: string;
        username: string;
        displayName: string;
        newBalance: number;
        creditedDiamonds: number;
        vipTransition: Awaited<ReturnType<typeof awardVipRechargeDiamonds>>;
        vipTierAfter: number;
      };
      // Real-time push to user app/web
      emitUser(s.userId, 'wallet:update', {
        diamonds: s.newBalance,
        creditedDiamonds: s.creditedDiamonds,
        orderId: s.orderId,
        transferCode: code,
      });
      publishVipTransition(s.vipTransition);
      await createNotification(db, {
        userId: s.userId,
        type: 'wallet',
        title: `Nạp thành công +${s.creditedDiamonds.toLocaleString('vi-VN')} Kim Cương 💎`,
        body: `Hệ thống đã nhận ${txn.amountVnd.toLocaleString('vi-VN')}đ (mã ${code}) và cộng ngay vào ví của bạn.`,
        data: { orderId: s.orderId, transferCode: code, creditedDiamonds: s.creditedDiamonds },
        actor: null,
      }).catch(() => undefined);

      // Compute live system total diamonds for founder Telegram alert
      const totalRow = await db.one<{ s: number }>(
        'SELECT COALESCE(SUM(diamonds), 0) AS s FROM users WHERE is_unlimited_diamonds = 0 AND deleted_at IS NULL',
      );
      const sysTotal = Number(totalRow?.s ?? 0);

      void notifyTelegramTopup({
        username: s.username,
        displayName: s.displayName,
        transferCode: code,
        amountVnd: txn.amountVnd,
        creditedDiamonds: s.creditedDiamonds,
        newBalance: s.newBalance,
        vipTier: s.vipTierAfter,
        bankRefNo: txn.bankTxnId,
        bankBalanceVnd: txn.bankBalanceVnd ?? bankBalanceVnd,
        systemDiamondsTotal: sysTotal,
      });

      if (s.newBalance >= ANOMALY_BALANCE_ALERT_THRESHOLD) {
        void notifyTelegramAnomalyAlert({
          username: s.username,
          userId: s.userId,
          currentDiamonds: s.newBalance,
          expectedMaxDiamonds: ANOMALY_BALANCE_ALERT_THRESHOLD,
          reason: `Tài khoản vừa đạt ngưỡng số dư cao (>= ${ANOMALY_BALANCE_ALERT_THRESHOLD.toLocaleString('vi-VN')} 💎) sau giao dịch MB Bank ${txn.bankTxnId}`,
        });
      }
    }
  }

  return summary;
}

let lastPollAtMs = 0;
let lastPollResult: { at: number; ok: boolean; summary?: ReconcileSummary; error?: string } | null = null;
let inFlightSync: Promise<{ ok: boolean; skipped?: boolean; summary?: ReconcileSummary; error?: string }> | null = null;

export function getMbSyncStatus() {
  const cfg = getSieuthiCodeConfig();
  return {
    configured: cfg.configured,
    bank: getBankReceiverInfo(),
    lastPollAtMs,
    lastPollResult,
  };
}

export function redactSensitiveUrlText(raw: string): string {
  return raw
    .replace(/(historyapimbv3|historyapimbbank)\/[^\s"']+/gi, '$1/[REDACTED]')
    .replace(/(https?:\/\/)[^@\s/@]+@([^\s/]+)/gi, '$1[REDACTED]@$2');
}

/**
 * Fetches live MB Bank transaction history from `api.sieuthicode.vn` and settles
 * any matching pending VietQR top-up orders. Coalesces concurrent calls safely.
 */
export async function syncMbBankTransactions(
  db: Db,
  opts: { minIntervalMs?: number } = {},
): Promise<{ ok: boolean; skipped?: boolean; summary?: ReconcileSummary; error?: string }> {
  const cfg = getSieuthiCodeConfig();
  if (!cfg.configured || !cfg.endpointUrl) {
    return { ok: false, skipped: true, error: 'Chưa cấu hình SIEUTHICODE_API_URL hoặc SIEUTHICODE_MB_TOKEN trên server' };
  }
  const now = nowMs();
  if (opts.minIntervalMs && now - lastPollAtMs < opts.minIntervalMs) {
    return { ok: true, skipped: true, summary: lastPollResult?.summary };
  }
  if (inFlightSync) return inFlightSync;

  inFlightSync = (async () => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 12_000);
    try {
      const res = await fetch(cfg.endpointUrl!, {
        method: 'GET',
        headers: { Accept: 'application/json', 'User-Agent': 'dnk-radio-payment-sync/8.0' },
        signal: controller.signal,
      });
      const json = await res.json().catch(() => null);
      if (!res.ok || !json) {
        const errMsg = `sieuthicode.vn HTTP ${res.status}`;
        lastPollAtMs = nowMs();
        lastPollResult = { at: lastPollAtMs, ok: false, error: errMsg };
        logger.warn('mb_sync_http_error', { status: res.status });
        return { ok: false, error: errMsg };
      }
      const parsed = parseSieuthiCodePayload(json);
      const summary = await reconcileBankTransactions(db, parsed.transactions, 'sieuthicode_mb', parsed.bankBalanceVnd);
      lastPollAtMs = nowMs();
      lastPollResult = { at: lastPollAtMs, ok: true, summary };
      if (summary.credited > 0) {
        logger.info('mb_sync_credited', { ...summary });
      }
      return { ok: true, summary };
    } catch (err) {
      const errMsg = redactSensitiveUrlText(err instanceof Error ? err.message : String(err));
      lastPollAtMs = nowMs();
      lastPollResult = { at: lastPollAtMs, ok: false, error: errMsg };
      logger.warn('mb_sync_failed', { error: errMsg });
      return { ok: false, error: errMsg };
    } finally {
      clearTimeout(timer);
      inFlightSync = null;
    }
  })();

  return inFlightSync;
}
