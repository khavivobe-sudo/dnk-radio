/**
 * Wallet: diamond balance, MB Bank direct VietQR / `api.sieuthicode.vn` auto-topup,
 * 30% Diamond Buyback / Cashout, transactions & balanced double-entry ledger (`v8.0.0`).
 */
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { ApiError, ErrorCodes, badRequest, conflict, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { decryptPii, encryptPii } from '../lib/piiVault.ts';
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
import { emitUser } from '../realtime/broadcast.ts';
import { diamondBuybackLines, recordLedgerTxn, topupLines } from './ledger.ts';
import {
  MAX_TOPUP_VND,
  MIN_TOPUP_VND,
  ORDER_EXPIRY_MS,
  VND_PER_DIAMOND,
  buildVietQrUrl,
  generateTransferCode,
  getBankReceiverInfo,
  getMbSyncStatus,
  parseSieuthiCodePayload,
  reconcileBankTransactions,
  syncMbBankTransactions,
  verifyWebhookSecret,
} from './sieuthicodeMb.ts';
import { notifyTelegramCashoutRequest } from './telegramNotify.ts';
import { awardVipRechargeDiamonds } from './vip.ts';

export const DIAMOND_CASHOUT_FEE_PCT = 30;
export const MIN_DIAMOND_CASHOUT = 50; // 50 💎 (50.000đ gốc -> 35.000đ thực nhận sau chiết khấu 30%)
export const MAX_DIAMOND_CASHOUT = 500_000;
export const GIFT_FREE_THRESHOLD_DIAMONDS = 60;
export const GIFT_PLATFORM_FEE_PCT = 10;

export const LEGAL_ECONOMY_DISCLAIMER =
  'Tuyên bố miễn trừ & Minh bạch pháp lý: DNK Radio là nền tảng giải trí giao lưu Radio & mạng xã hội cộng đồng — TUYỆT ĐỐI KHÔNG tích hợp bất kỳ hình thức cá cược, trò chơi may rủi hay cờ bạc đổi thưởng nào. Kim Cương là vật phẩm số dùng để ủng hộ tinh thần và tri ân DJ/Idol yêu thích. Mức chiết khấu nền tảng (10% phí duy trì hạ tầng cho phòng Live đạt từ 60 Kim Cương trở lên; 30% phí vận hành khi người dùng yêu cầu hệ thống thu hồi lại vật phẩm Kim Cương) là chi phí kinh doanh hợp pháp để duy trì máy chủ âm thanh, bảo mật và đội ngũ kiểm duyệt.';

export interface WalletPackage {
  id: string;
  name: string;
  diamonds: number;
  bonus: number;
  priceVnd: number;
  priceLabel: string;
  badge?: string;
}

/** v8.0.0 Transparent 1:1 Rate — 1,000 VNĐ = 1 Kim Cương (0 bonus arbitrage). */
export const WALLET_PACKAGES: WalletPackage[] = [
  { id: 'p_10', name: '10 Kim Cương', diamonds: 10, bonus: 0, priceVnd: 10_000, priceLabel: '10.000đ' },
  { id: 'p_50', name: '50 Kim Cương', diamonds: 50, bonus: 0, priceVnd: 50_000, priceLabel: '50.000đ' },
  { id: 'p_100', name: '100 Kim Cương', diamonds: 100, bonus: 0, priceVnd: 100_000, priceLabel: '100.000đ', badge: 'Phổ biến' },
  { id: 'p_200', name: '200 Kim Cương', diamonds: 200, bonus: 0, priceVnd: 200_000, priceLabel: '200.000đ' },
  { id: 'p_500', name: '500 Kim Cương', diamonds: 500, bonus: 0, priceVnd: 500_000, priceLabel: '500.000đ' },
  { id: 'p_1000', name: '1.000 Kim Cương', diamonds: 1_000, bonus: 0, priceVnd: 1_000_000, priceLabel: '1.000.000đ', badge: 'Ưa chuộng' },
  { id: 'p_2000', name: '2.000 Kim Cương', diamonds: 2_000, bonus: 0, priceVnd: 2_000_000, priceLabel: '2.000.000đ' },
  { id: 'p_5000', name: '5.000 Kim Cương', diamonds: 5_000, bonus: 0, priceVnd: 5_000_000, priceLabel: '5.000.000đ' },
];

const LEGACY_PACKAGE_MAP: Record<string, WalletPackage> = {
  p_60: { id: 'p_60', name: '60 Kim Cương', diamonds: 60, bonus: 0, priceVnd: 60_000, priceLabel: '60.000đ' },
  p_300: { id: 'p_300', name: '300 Kim Cương', diamonds: 300, bonus: 0, priceVnd: 300_000, priceLabel: '300.000đ' },
  p_600: { id: 'p_600', name: '600 Kim Cương', diamonds: 600, bonus: 0, priceVnd: 600_000, priceLabel: '600.000đ' },
  p_1500: { id: 'p_1500', name: '1.500 Kim Cương', diamonds: 1_500, bonus: 0, priceVnd: 1_500_000, priceLabel: '1.500.000đ' },
  p_3000: { id: 'p_3000', name: '3.000 Kim Cương', diamonds: 3_000, bonus: 0, priceVnd: 3_000_000, priceLabel: '3.000.000đ' },
};

const METHODS = new Set(['demo', 'mb_bank', 'vnpay', 'momo']);

export function listPackages(): { items: WalletPackage[] } {
  return { items: WALLET_PACKAGES };
}

export function findPackage(packageId: string): WalletPackage | undefined {
  return WALLET_PACKAGES.find((p) => p.id === packageId) ?? LEGACY_PACKAGE_MAP[packageId];
}

export function getTopupOptions(config: Config) {
  return {
    demoTopupEnabled: config.enableDemoTopup,
    vndPerDiamond: VND_PER_DIAMOND,
    minTopupVnd: MIN_TOPUP_VND,
    maxTopupVnd: MAX_TOPUP_VND,
    buybackFeePct: DIAMOND_CASHOUT_FEE_PCT,
    minCashoutDiamonds: MIN_DIAMOND_CASHOUT,
    giftFreeThresholdDiamonds: GIFT_FREE_THRESHOLD_DIAMONDS,
    giftFeePct: GIFT_PLATFORM_FEE_PCT,
    bank: getBankReceiverInfo(),
    autoSyncConfigured: getMbSyncStatus().configured,
    legalDisclaimer: LEGAL_ECONOMY_DISCLAIMER,
    packages: WALLET_PACKAGES,
  };
}

export async function getWallet(db: Db, user: UserRow) {
  const totals = await db.one<{ topup: number; spent: number; received: number; cashed_out: number }>(
    `SELECT
       COALESCE(SUM(CASE WHEN type = 'topup' THEN amount ELSE 0 END), 0) AS topup,
       COALESCE(SUM(CASE WHEN type IN ('gift_sent', 'bouquet_tip_sent') THEN -amount ELSE 0 END), 0) AS spent,
       COALESCE(SUM(CASE WHEN type IN ('gift_received', 'bouquet_tip_received') THEN amount ELSE 0 END), 0) AS received,
       COALESCE(SUM(CASE WHEN type = 'diamond_cashout' THEN -amount ELSE 0 END), 0) AS cashed_out
     FROM transactions WHERE user_id = ?`,
    [user.id],
  );
  const isVfxTestAccount = flag(user.is_vfx_test_account);
  const unlimited = flag(user.is_unlimited_diamonds) || isAdminRole(user.role) || isVfxTestAccount;
  const diamonds = unlimited ? -1 : Number(user.diamonds);
  return {
    diamonds,
    balance: diamonds,
    isUnlimited: unlimited,
    isVfxTestAccount,
    totalTopup: Number(totals?.topup ?? 0),
    totalSpent: Number(totals?.spent ?? 0),
    totalReceived: Number(totals?.received ?? 0),
    totalCashedOut: Number(totals?.cashed_out ?? 0),
    vipTier: Number(user.vip_tier ?? 0),
    vipRechargedDiamonds: Number(user.vip_recharged_diamonds ?? user.vip_points ?? 0),
    level: Number(user.level ?? 1),
    xp: Number(user.xp ?? 0),
    vndPerDiamond: VND_PER_DIAMOND,
    buybackFeePct: DIAMOND_CASHOUT_FEE_PCT,
    minCashoutDiamonds: MIN_DIAMOND_CASHOUT,
    legalDisclaimer: LEGAL_ECONOMY_DISCLAIMER,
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

export interface MbOrderInput {
  packageId?: string | null;
  amountVnd?: number | null;
  idempotencyKey: string;
}

/**
 * Creates a pending MB Bank VietQR top-up order (`030903030309` · `NGUYEN DU NU KHA`).
 * Rate is strictly `1,000 VNĐ = 1 Kim Cương`. Settlement happens ONLY after real bank
 * reconciliation from `api.sieuthicode.vn` or verified webhook.
 */
export async function createMbBankOrder(
  db: Db,
  user: UserRow,
  input: MbOrderInput,
) {
  if (flag(user.is_banned)) {
    throw forbidden('Tài khoản đang bị tạm khóa không thể tạo lệnh nạp');
  }
  if (flag(user.is_vfx_test_account)) {
    throw forbidden('Tài khoản test hiệu ứng (VFX-only) không được phép nạp Kim Cương thật');
  }
  const key = String(input.idempotencyKey ?? '').trim();
  if (key.length < 3 || key.length > 120) {
    throw badRequest('idempotencyKey là bắt buộc (3-120 ký tự)');
  }

  let amountVnd = 0;
  let packageId = 'custom';
  if (input.packageId && String(input.packageId).trim()) {
    const pkg = findPackage(String(input.packageId).trim());
    if (!pkg) throw notFound('Không tìm thấy gói kim cương');
    amountVnd = pkg.priceVnd;
    packageId = pkg.id;
  } else if (input.amountVnd !== undefined && input.amountVnd !== null) {
    amountVnd = Math.trunc(Number(input.amountVnd));
    if (!Number.isFinite(amountVnd) || amountVnd < MIN_TOPUP_VND || amountVnd > MAX_TOPUP_VND) {
      throw badRequest(`Số tiền nạp phải từ ${MIN_TOPUP_VND.toLocaleString('vi-VN')}đ đến ${MAX_TOPUP_VND.toLocaleString('vi-VN')}đ`);
    }
    if (amountVnd % VND_PER_DIAMOND !== 0) {
      throw badRequest('Số tiền nạp phải là bội số của 1.000 VNĐ (1.000đ = 1 Kim Cương)');
    }
    packageId = `custom_${Math.floor(amountVnd / VND_PER_DIAMOND)}`;
  } else {
    throw badRequest('Vui lòng chọn gói hoặc nhập số tiền nạp (VNĐ)');
  }

  const bank = getBankReceiverInfo();
  const existing = await db.one<WalletOrderRow>(
    'SELECT * FROM wallet_orders WHERE user_id = ? AND idempotency_key = ?',
    [user.id, key],
  );
  if (existing) {
    const code = existing.transfer_code ?? '';
    return {
      order: mapWalletOrder(existing),
      transferCode: code,
      qrUrl: code ? buildVietQrUrl(Number(existing.amount_vnd), code, bank) : existing.payment_url ?? '',
      bank,
      vndPerDiamond: VND_PER_DIAMOND,
      legalDisclaimer: LEGAL_ECONOMY_DISCLAIMER,
    };
  }

  const orderId = uuid();
  const now = nowMs();
  const expiresAt = now + ORDER_EXPIRY_MS;
  const diamonds = Math.floor(amountVnd / VND_PER_DIAMOND);
  const transferCode = generateTransferCode();
  const qrUrl = buildVietQrUrl(amountVnd, transferCode, bank);

  const row: WalletOrderRow = {
    id: orderId,
    user_id: user.id,
    package_id: packageId,
    diamonds,
    amount_vnd: amountVnd,
    method: 'mb_bank',
    status: 'pending',
    idempotency_key: key,
    payment_url: qrUrl,
    transfer_code: transferCode,
    expires_at: expiresAt,
    bank_txn_id: null,
    received_vnd: null,
    credited_diamonds: null,
    created_at: now,
    completed_at: null,
  };

  try {
    await db.run(
      `INSERT INTO wallet_orders (
         id, user_id, package_id, diamonds, amount_vnd, method, status,
         idempotency_key, payment_url, transfer_code, expires_at, created_at, completed_at
       ) VALUES (?, ?, ?, ?, ?, 'mb_bank', 'pending', ?, ?, ?, ?, ?, NULL)`,
      [row.id, row.user_id, row.package_id, row.diamonds, row.amount_vnd, row.idempotency_key, row.payment_url, transferCode, expiresAt, now],
    );
  } catch (err) {
    const raced = await db.one<WalletOrderRow>(
      'SELECT * FROM wallet_orders WHERE user_id = ? AND idempotency_key = ?',
      [user.id, key],
    );
    if (raced) {
      const code = raced.transfer_code ?? '';
      return {
        order: mapWalletOrder(raced),
        transferCode: code,
        qrUrl: code ? buildVietQrUrl(Number(raced.amount_vnd), code, bank) : raced.payment_url ?? '',
        bank,
        vndPerDiamond: VND_PER_DIAMOND,
        legalDisclaimer: LEGAL_ECONOMY_DISCLAIMER,
      };
    }
    throw err;
  }

  return {
    order: mapWalletOrder(row),
    transferCode,
    qrUrl,
    bank,
    vndPerDiamond: VND_PER_DIAMOND,
    legalDisclaimer: LEGAL_ECONOMY_DISCLAIMER,
  };
}

/**
 * Checks a pending MB Bank order and opportunistically triggers throttled `api.sieuthicode.vn`
 * reconciliation so the user sees credited diamonds within seconds after transferring.
 */
export async function checkMbBankOrder(db: Db, userId: string, orderId: string) {
  const existing = await db.one<WalletOrderRow>(
    'SELECT * FROM wallet_orders WHERE id = ? AND user_id = ?',
    [orderId, userId],
  );
  if (!existing) throw notFound('Không tìm thấy đơn nạp tiền');

  let sync: Awaited<ReturnType<typeof syncMbBankTransactions>> | null = null;
  if (existing.status === 'pending') {
    sync = await syncMbBankTransactions(db, { minIntervalMs: 8_000 });
  }

  const freshOrder = (await db.one<WalletOrderRow>('SELECT * FROM wallet_orders WHERE id = ? AND user_id = ?', [orderId, userId])) ?? existing;
  const freshUser = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [userId]);
  const unlimited = flag(freshUser?.is_unlimited_diamonds) || isAdminRole(freshUser?.role ?? 'user');
  const bank = getBankReceiverInfo();
  const code = freshOrder.transfer_code ?? '';

  return {
    order: mapWalletOrder(freshOrder),
    transferCode: code,
    qrUrl: code ? buildVietQrUrl(Number(freshOrder.amount_vnd), code, bank) : freshOrder.payment_url ?? '',
    bank,
    balance: unlimited ? -1 : Number(freshUser?.diamonds ?? 0),
    vipTier: Number(freshUser?.vip_tier ?? 0),
    vipRechargedDiamonds: Number(freshUser?.vip_recharged_diamonds ?? freshUser?.vip_points ?? 0),
    sync: sync ? { ok: sync.ok, skipped: Boolean(sync.skipped) } : null,
  };
}

/** Processes verified server-to-server push webhook from `sieuthicode.vn` / banking relay. */
export async function handleSieuthiCodeWebhook(db: Db, providedSecret: string, payload: unknown) {
  if (!verifyWebhookSecret(providedSecret)) {
    throw forbidden('Chữ ký webhook thanh toán không hợp lệ', 'INVALID_WEBHOOK_SECRET');
  }
  const parsed = parseSieuthiCodePayload(payload);
  const summary = await reconcileBankTransactions(db, parsed.transactions, 'sieuthicode_webhook', parsed.bankBalanceVnd);
  return { status: true, msg: 'OK', ok: true, summary };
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
  if (flag(user.is_vfx_test_account)) {
    throw forbidden('Tài khoản test hiệu ứng (VFX-only) không được phép nạp Kim Cương thật');
  }
  const pkg = findPackage(String(input.packageId));
  if (!pkg) throw notFound('Không tìm thấy gói kim cương');
  const method = String(input.method ?? 'demo');
  if (!METHODS.has(method)) throw badRequest('Phương thức thanh toán không hợp lệ');
  if (method === 'mb_bank') {
    const res = await createMbBankOrder(db, user, { packageId: pkg.id, idempotencyKey: input.idempotencyKey });
    const fresh = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [user.id]);
    const unlimited = flag(fresh?.is_unlimited_diamonds) || isAdminRole(fresh?.role ?? 'user');
    return { order: res.order, balance: unlimited ? -1 : Number(fresh?.diamonds ?? 0) };
  }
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
      if (flag(inside.is_vfx_test_account)) {
        throw forbidden('Tài khoản test hiệu ứng (VFX-only) không được phép nạp Kim Cương thật');
      }
      const unlimited = flag(inside.is_unlimited_diamonds) || isAdminRole(inside.role);
      if (!completed) return unlimited ? -1 : Number(inside.diamonds);

      const newBalance = Number(inside.diamonds) + totalDiamonds;
      await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [newBalance, now, user.id]);
      await tx.run(
        `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
         VALUES (?, ?, 'topup', ?, ?, 'diamond', ?, NULL, NULL, NULL, ?)`,
        [uuid(), user.id, totalDiamonds, newBalance, `Nạp ${pkg.name}`, now],
      );
      await recordLedgerTxn(tx, {
        txnId: orderRow.id,
        refType: 'topup',
        refId: orderRow.id,
        idempotencyKey: `topup:${orderRow.id}`,
        lines: topupLines(totalDiamonds, user.id, newBalance),
      });
      await awardVipRechargeDiamonds(tx, user.id, totalDiamonds, 'demo_topup');
      return unlimited ? -1 : newBalance;
    });
    return { order: mapWalletOrder(orderRow), balance };
  } catch (err) {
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

// ---------------------------------------------------------------------------
// v8.0.0 Diamond Buyback / Cashout (30% platform fee, immediate atomic deduction)
// ---------------------------------------------------------------------------

export interface DiamondCashoutRow {
  id: string;
  user_id: string;
  diamonds_gross: number;
  fee_pct: number;
  fee_diamonds: number;
  net_payout_vnd: number;
  bank_name: string;
  bank_account_number: string;
  account_holder_name: string;
  user_note: string;
  status: string;
  reviewed_by_admin_id: string | null;
  review_reason: string | null;
  idempotency_key: string;
  created_at: number;
  reviewed_at: number | null;
}

export function mapDiamondCashout(
  row: DiamondCashoutRow,
  cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>,
) {
  return {
    id: row.id,
    diamondsGross: Number(row.diamonds_gross),
    feePct: Number(row.fee_pct),
    feeDiamonds: Number(row.fee_diamonds),
    netPayoutVnd: Number(row.net_payout_vnd),
    bankName: row.bank_name,
    bankAccountNumber: decryptPii(row.bank_account_number, 'pii:bank', row.user_id, cfg) ?? row.bank_account_number,
    accountHolderName: decryptPii(row.account_holder_name, 'pii:bank', row.user_id, cfg) ?? row.account_holder_name,
    userNote: row.user_note ?? '',
    status: row.status,
    reviewReason: row.review_reason ?? null,
    createdAt: iso(row.created_at) as string,
    reviewedAt: iso(row.reviewed_at),
  };
}

export interface DiamondCashoutInput {
  diamonds: number;
  bankName: string;
  bankAccountNumber: string;
  accountHolderName: string;
  note?: string | null;
  idempotencyKey: string;
}

export async function requestDiamondCashout(
  db: Db,
  user: UserRow,
  input: DiamondCashoutInput,
  cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>,
) {
  if (flag(user.is_banned)) {
    throw forbidden('Tài khoản đang bị tạm khóa không thể gửi yêu cầu thu hồi Kim Cương');
  }
  if (flag(user.is_vfx_test_account)) {
    throw forbidden('Tài khoản test hiệu ứng quà tặng không được phép thực hiện đổi ngược / rút tiền');
  }
  const unlimited = flag(user.is_unlimited_diamonds) || isAdminRole(user.role);
  if (unlimited) {
    throw forbidden('Tài khoản quản trị vô hạn không được phép gửi yêu cầu thu hồi tiền mặt');
  }

  const key = String(input.idempotencyKey ?? '').trim();
  if (key.length < 3 || key.length > 120) {
    throw badRequest('idempotencyKey là bắt buộc (3-120 ký tự)');
  }

  const diamonds = Math.trunc(Number(input.diamonds));
  if (!Number.isInteger(diamonds) || diamonds < MIN_DIAMOND_CASHOUT || diamonds > MAX_DIAMOND_CASHOUT) {
    throw badRequest(`Số Kim Cương yêu cầu thu hồi phải từ ${MIN_DIAMOND_CASHOUT} đến ${MAX_DIAMOND_CASHOUT.toLocaleString('vi-VN')} 💎`);
  }

  const bankName = String(input.bankName ?? '').trim();
  const bankAccountNumber = String(input.bankAccountNumber ?? '').replace(/\s+/g, '').trim();
  const accountHolderName = String(input.accountHolderName ?? '').trim().toUpperCase();
  const userNote = String(input.note ?? '').trim().slice(0, 400);

  if (bankName.length < 2 || bankName.length > 80) throw badRequest('Tên ngân hàng không hợp lệ');
  if (!/^[A-Za-z0-9]{6,30}$/.test(bankAccountNumber)) {
    throw badRequest('Số tài khoản ngân hàng không hợp lệ (6-30 ký tự chữ/số)');
  }
  if (accountHolderName.length < 2 || accountHolderName.length > 100) {
    throw badRequest('Tên chủ tài khoản không hợp lệ');
  }

  const existing = await db.one<DiamondCashoutRow>(
    'SELECT * FROM diamond_cashout_requests WHERE user_id = ? AND idempotency_key = ?',
    [user.id, key],
  );
  if (existing) {
    const fresh = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [user.id]);
    return { request: mapDiamondCashout(existing, cfg), balance: Number(fresh?.diamonds ?? 0) };
  }

  const feeDiamonds = Math.ceil((diamonds * DIAMOND_CASHOUT_FEE_PCT) / 100);
  const grossVnd = diamonds * VND_PER_DIAMOND;
  const feeVnd = Math.round((grossVnd * DIAMOND_CASHOUT_FEE_PCT) / 100);
  const netPayoutVnd = grossVnd - feeVnd;
  const requestId = uuid();
  const now = nowMs();

  let remainingBalance = 0;
  let createdRow: DiamondCashoutRow | null = null;

  try {
    await db.tx(
      async (tx) => {
        const inside = await tx.one<UserRow>(lockUserSql(tx), [user.id]);
        if (!inside) throw notFound('Không tìm thấy tài khoản');
        if (flag(inside.is_banned)) throw forbidden('Tài khoản đang bị tạm khóa');
        if (flag(inside.is_vfx_test_account)) {
          throw forbidden('Tài khoản test hiệu ứng quà tặng không được phép thực hiện đổi ngược / rút tiền');
        }
        if (flag(inside.is_unlimited_diamonds) || isAdminRole(inside.role)) {
          throw forbidden('Tài khoản quản trị vô hạn không được phép gửi yêu cầu thu hồi tiền mặt');
        }
        const dup = await tx.one<DiamondCashoutRow>(
          'SELECT * FROM diamond_cashout_requests WHERE user_id = ? AND idempotency_key = ?',
          [user.id, key],
        );
        if (dup) {
          createdRow = dup;
          remainingBalance = Number(inside.diamonds ?? 0);
          return;
        }
        const currentBal = Number(inside.diamonds ?? 0);
        if (currentBal < diamonds) {
          throw new ApiError(402, ErrorCodes.INSUFFICIENT_COINS, 'Số dư Kim Cương không đủ để thu hồi', {
            required: diamonds,
            balance: currentBal,
          });
        }

        remainingBalance = currentBal - diamonds;
        await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [remainingBalance, now, user.id]);

        const txnRowId = uuid();
        await tx.run(
          `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
           VALUES (?, ?, 'diamond_cashout', ?, ?, 'diamond', ?, NULL, NULL, NULL, ?)`,
          [
            txnRowId,
            user.id,
            -diamonds,
            remainingBalance,
            `Thu hồi ${diamonds.toLocaleString('vi-VN')} 💎 (-30% phí) -> ${netPayoutVnd.toLocaleString('vi-VN')}đ (${bankName})`,
            now,
          ],
        );

        await recordLedgerTxn(tx, {
          txnId: txnRowId,
          refType: 'adjust',
          refId: requestId,
          idempotencyKey: `diamond_buyback:${requestId}`,
          lines: diamondBuybackLines({
            grossDiamonds: diamonds,
            feeDiamonds,
            userId: user.id,
            balanceAfter: remainingBalance,
            isRefund: false,
          }),
        });

        const encBankAccount = encryptPii(bankAccountNumber, 'pii:bank', user.id, cfg);
        const encAccountHolder = encryptPii(accountHolderName, 'pii:bank', user.id, cfg);

        await tx.run(
          `INSERT INTO diamond_cashout_requests (
             id, user_id, diamonds_gross, fee_pct, fee_diamonds, gross_vnd, fee_vnd, net_payout_vnd,
             bank_name, bank_account_number, account_holder_name, user_note,
             status, idempotency_key, created_at
           ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?)`,
          [
            requestId,
            user.id,
            diamonds,
            DIAMOND_CASHOUT_FEE_PCT,
            feeDiamonds,
            grossVnd,
            feeVnd,
            netPayoutVnd,
            bankName,
            encBankAccount,
            encAccountHolder,
            userNote,
            key,
            now,
          ],
        );

        createdRow = {
          id: requestId,
          user_id: user.id,
          diamonds_gross: diamonds,
          fee_pct: DIAMOND_CASHOUT_FEE_PCT,
          fee_diamonds: feeDiamonds,
          net_payout_vnd: netPayoutVnd,
          bank_name: bankName,
          bank_account_number: encBankAccount,
          account_holder_name: encAccountHolder,
          user_note: userNote,
          status: 'pending',
          reviewed_by_admin_id: null,
          review_reason: null,
          idempotency_key: key,
          created_at: now,
          reviewed_at: null,
        };
      },
      { immediate: true },
    );
  } catch (err) {
    const raced = await db.one<DiamondCashoutRow>(
      'SELECT * FROM diamond_cashout_requests WHERE user_id = ? AND idempotency_key = ?',
      [user.id, key],
    );
    if (raced) {
      const fresh = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [user.id]);
      return { request: mapDiamondCashout(raced, cfg), balance: Number(fresh?.diamonds ?? 0) };
    }
    const otherOwner = await db.one<{ id: string }>(
      'SELECT id FROM diamond_cashout_requests WHERE idempotency_key = ?',
      [key],
    );
    if (otherOwner) {
      throw conflict('Mã giao dịch idempotencyKey đã được sử dụng, vui lòng tạo mã mới');
    }
    throw err;
  }

  emitUser(user.id, 'wallet:update', { diamonds: remainingBalance });
  void notifyTelegramCashoutRequest({
    requestId,
    username: user.username,
    displayName: user.display_name,
    diamondsGross: diamonds,
    feeDiamonds,
    netPayoutVnd,
    bankName,
    bankAccountNumber,
    accountHolderName,
    userNote,
    remainingBalance,
  });

  return {
    request: mapDiamondCashout(createdRow!, cfg),
    balance: remainingBalance,
  };
}

export async function listMyDiamondCashouts(
  db: Db,
  userId: string,
  cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>,
) {
  const rows = await db.all<DiamondCashoutRow>(
    'SELECT * FROM diamond_cashout_requests WHERE user_id = ? ORDER BY created_at DESC LIMIT 50',
    [userId],
  );
  return { items: rows.map((row) => mapDiamondCashout(row, cfg)) };
}
