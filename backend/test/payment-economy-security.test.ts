/**
 * v8.0.0 Payment Gateway (MB Bank / api.sieuthicode.vn), Anti-Fraud Economy,
 * 10-Tier Hidden-Threshold VIP, Bouquet Comment Tip & 30% Buyback Penetration Tests.
 */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { runLedgerAudit } from '../src/services/ledger.ts';
import { getSieuthiCodeConfig, parseSieuthiCodePayload, reconcileBankTransactions } from '../src/services/sieuthicodeMb.ts';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

const WEBHOOK_SECRET = 'dnk-test-webhook-secret-v800';
const ADMIN_TOTP_SECRET = '0123456789abcdef0123456789abcdef01234567';

let server: TestServer;
let dj: Session;
let fan: Session;
let poorUser: Session;
let adminToken = '';

before(async () => {
  server = await startTestServer({
    env: {
      TRUST_PROXY: 'true',
      PAYMENT_WEBHOOK_SECRET: WEBHOOK_SECRET,
      ADMIN_THUYDUY_PASSWORD: 'FounderPassword!2026',
      ADMIN_PORTAL_TOTP_SECRET: ADMIN_TOTP_SECRET,
      ENFORCE_TOTP_REPLAY: 'false',
      DECREE147_ENFORCE: 'false',
    },
  });
  process.env.PAYMENT_WEBHOOK_SECRET = WEBHOOK_SECRET;
  dj = await server.devLogin(uniqueEmail('v8.dj'), { displayName: 'DJ Hải Đăng' });
  fan = await server.devLogin(uniqueEmail('v8.fan'), { displayName: 'Fan Minh Châu' });
  poorUser = await server.devLogin(uniqueEmail('v8.poor'), { displayName: 'Tân Thủ' });

  // Zero out default dev-login starter balance so every test starts from exact 0
  await server.runtime.db.run('UPDATE users SET diamonds = 0 WHERE id IN (?, ?, ?)', [
    dj.user.id,
    fan.user.id,
    poorUser.user.id,
  ]);
  await server.runtime.db.run('DELETE FROM ledger_entries WHERE user_id IN (?, ?, ?)', [
    dj.user.id,
    fan.user.id,
    poorUser.user.id,
  ]);

  const totpCode = generateNodeTotp(ADMIN_TOTP_SECRET, Date.now());
  const login = expectOk(
    await server.api<{ accessToken: string }>('POST', '/api/v1/admin-portal/auth/login', {
      body: { username: 'thuyduy', password: 'FounderPassword!2026', totpCode },
    }),
    'admin portal login',
  );
  adminToken = login.accessToken;
});

after(async () => {
  delete process.env.PAYMENT_WEBHOOK_SECRET;
  await server.close();
});

test('1. topup-options exposes MB Bank 030903030309, 1k = 1 diamond rate & legal disclaimer', async () => {
  const opts = expectOk(await server.api<any>('GET', '/api/v1/wallet/topup-options'), 'topup-options');
  assert.equal(opts.vndPerDiamond, 1000);
  assert.equal(opts.buybackFeePct, 30);
  assert.equal(opts.giftFreeThresholdDiamonds, 60);
  assert.equal(opts.giftFeePct, 10);
  assert.equal(opts.bank.accountNumber, '030903030309');
  assert.equal(opts.bank.accountName, 'NGUYEN DU NU KHA');
  assert.equal(opts.bank.bankBin, '970422');
  assert.ok(String(opts.legalDisclaimer).includes('KHÔNG tích hợp bất kỳ hình thức cá cược'));
  assert.equal(opts.packages[0].priceVnd, 10_000);
  assert.equal(opts.packages[0].diamonds, 10);
  assert.equal(opts.packages[0].bonus, 0);
});

test('2. MB Bank VietQR order + anti-hack reconciliation (underpayment, replay, outgoing, bad secret)', async () => {
  const created = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/mb-order', {
      token: fan.accessToken,
      body: { packageId: 'p_100', idempotencyKey: 'mb-order-1' },
    }),
    'create mb order',
  );
  assert.equal(created.order.status, 'pending');
  assert.equal(created.order.amountVnd, 100_000);
  assert.equal(created.order.diamonds, 100);
  assert.match(created.transferCode, /^DNK[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$/);
  assert.ok(created.qrUrl.includes('970422-030903030309'));

  // Idempotent replay returns same order & transferCode
  const replayCreate = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/mb-order', {
      token: fan.accessToken,
      body: { packageId: 'p_100', idempotencyKey: 'mb-order-1' },
    }),
    'replay mb order',
  );
  assert.equal(replayCreate.order.id, created.order.id);
  assert.equal(replayCreate.transferCode, created.transferCode);

  // Wrong webhook secret MUST be rejected with 403
  const badWebhook = await server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
    headers: { 'x-webhook-secret': 'wrong-secret' },
    body: { transactions: [] },
  });
  assert.equal(badWebhook.status, 403);

  // Outgoing (DEBIT/OUT) transaction containing the transferCode MUST be ignored (0 credited)
  const outHook = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/webhook/sieuthicode', {
      headers: { 'x-webhook-secret': WEBHOOK_SECRET },
      body: {
        balance: 5_000_000,
        transactions: [
          { refNo: 'MB_OUT_001', type: 'OUT', amount: 100_000, description: `CK ${created.transferCode}` },
        ],
      },
    }),
    'outgoing ignored',
  );
  assert.equal(outHook.summary.credited, 0);
  assert.equal(outHook.summary.ignoredNonCredit, 1);

  // Underpayment attack: order requested 100,000đ (100 💎) but user only transferred 20,000đ -> MUST credit ONLY 20 💎!
  const underpayPayload = {
    balance: 5_020_000,
    transactions: [
      {
        refNo: 'MB_IN_UNDER_001',
        creditAmount: '20000',
        debitAmount: '0',
        description: `MBVCB ${created.transferCode} NAP TIEN`,
      },
    ],
  };

  // Race 5 concurrent webhook deliveries of the SAME bank_txn_id -> MUST credit ONLY ONCE!
  await Promise.all(
    Array.from({ length: 5 }, () =>
      server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
        headers: { 'x-webhook-secret': WEBHOOK_SECRET },
        body: underpayPayload,
      }),
    ),
  );

  const walletAfter = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: fan.accessToken }), 'wallet after');
  assert.equal(walletAfter.diamonds, 20, 'Must credit ONLY actual 20,000 VND received (20 diamonds) exactly once');
  assert.equal(walletAfter.vipRechargedDiamonds, 20);
  assert.equal(walletAfter.vipTier, 1, '20 recharged diamonds >= 10 -> VIP 1');

  // Re-checking order returns completed status and exact received_vnd
  const checked = expectOk(
    await server.api<any>('POST', `/api/v1/wallet/orders/${created.order.id}/check`, { token: fan.accessToken }),
    'check order',
  );
  assert.equal(checked.order.status, 'completed');
  assert.equal(checked.order.receivedVnd, 20_000);
  assert.equal(checked.order.creditedDiamonds, 20);
  assert.equal(checked.balance, 20);
});

test('3. 10-tier VIP hides raw price thresholds publicly & scales strictly on verified recharges', async () => {
  const tiersRes = expectOk(await server.api<any>('GET', '/api/v1/vip/tiers'), 'public tiers');
  assert.equal(tiersRes.tiers.length, 11, 'Member (0) + VIP 1..10');
  for (const t of tiersRes.tiers) {
    assert.equal(t.minPoints, undefined, 'MUST NOT expose minPoints threshold publicly');
    assert.equal(t.priceVnd, undefined, 'MUST NOT expose VND price threshold publicly');
  }
  // Distinct signature colors across VIP 1..10
  const vipColors = new Set(tiersRes.tiers.slice(1).map((t: any) => t.color));
  assert.equal(vipColors.size, 10, 'All 10 VIP tiers must have distinct badge colors');

  // Top up another 180 💎 (total 200 💎 -> VIP 4)
  const ord2 = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/mb-order', {
      token: fan.accessToken,
      body: { amountVnd: 180_000, idempotencyKey: 'mb-order-vip4' },
    }),
    'mb order 180k',
  );
  expectOk(
    await server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
      headers: { 'x-webhook-secret': WEBHOOK_SECRET },
      body: {
        transactions: [{ refNo: 'MB_IN_VIP4', type: 'IN', amount: 180_000, description: ord2.transferCode }],
      },
    }),
    'settle 180k',
  );

  const vipMe = expectOk(await server.api<any>('GET', '/api/v1/vip/me', { token: fan.accessToken }), 'vip me');
  assert.equal(vipMe.profile.rechargedDiamonds, 200);
  assert.equal(vipMe.profile.tier.level, 4);
  assert.equal(vipMe.profile.discountPct, 0);
  assert.equal(vipMe.profile.pointsToNext, undefined, 'Must not leak pointsToNext threshold');
});

test('4. Live gift anti-wash-trade: 0% fee under 60 diamonds per room, 10% fee once >= 60 diamonds', async () => {
  const room = expectOk(
    await server.api<any>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng Radio Kiểm Thử' } }),
    'create room',
  );

  // Fan currently has 200 💎, DJ has 0 💎.
  // Gift 1: 50 💎 (5 x 10 💎 gift_bicycle) while room total = 0 -> ALL 50 💎 under 60 threshold -> 0% fee!
  const g1 = expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: fan.accessToken,
      body: { giftCode: 'gift_bicycle', count: 5, receiverId: dj.user.id },
    }),
    'gift 50 under threshold',
  );
  assert.equal(g1.balance, 150);
  assert.equal(g1.event.discountPct, 0);
  assert.equal(g1.event.bonusMultiplier, 1);
  assert.equal(g1.event.luckyBonusDiamonds, 0);
  let djWallet = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: dj.accessToken }), 'dj wallet 1');
  assert.equal(djWallet.diamonds, 50, 'Room < 60 💎 must give DJ 100% (0% fee)');

  // Gift 2: 20 💎 (2 x 10 💎 gift_bicycle) -> first 10 💎 free (reaches 60), remaining 10 💎 taxed 10% (1 💎 fee) -> DJ gets +19!
  expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: fan.accessToken,
      body: { giftCode: 'gift_bicycle', count: 2, receiverId: dj.user.id },
    }),
    'gift crossing 60 threshold',
  );
  djWallet = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: dj.accessToken }), 'dj wallet 2');
  assert.equal(djWallet.diamonds, 69, '50 + 10 (free) + 9 (taxed) = 69 💎');

  // Gift 3: 100 💎 (10 x 10 💎 gift_fireworks) -> room already >= 60 -> full 10% platform fee (10 💎) -> DJ gets +90!
  expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: fan.accessToken,
      body: { giftCode: 'gift_fireworks', count: 10, receiverId: dj.user.id },
    }),
    'gift 100 above threshold',
  );
  djWallet = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: dj.accessToken }), 'dj wallet 3');
  assert.equal(djWallet.diamonds, 159, '69 + 90 = 159 💎');

  // Wash-trade 1-diamond flower bypass test -> Math.ceil(1 * 0.10) = 1 fee, DJ gets 0!
  expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: fan.accessToken,
      body: { giftCode: 'gift_flower', count: 1, receiverId: dj.user.id },
    }),
    'anti 1-diamond wash-trade',
  );
  djWallet = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: dj.accessToken }), 'dj wallet 4');
  assert.equal(djWallet.diamonds, 159, '1-diamond gift in room >= 60 cannot bypass 10% fee');
});

test('5. Community comment bouquet tip (1 diamond, strictly 1x non-refundable, race-safe)', async () => {
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: dj.accessToken,
      body: { content: 'Chào buổi tối cộng đồng DNK Radio!' },
    }),
    'create post',
  );

  // Self-tip rejected
  const selfTip = await server.api('POST', `/api/v1/posts/${post.id}/bouquet-tip`, {
    token: dj.accessToken,
    body: { idempotencyKey: 'self-bouquet' },
  });
  assert.equal(selfTip.status, 400);

  // Insufficient balance rejected
  const poorTip = await server.api('POST', `/api/v1/posts/${post.id}/bouquet-tip`, {
    token: poorUser.accessToken,
    body: { idempotencyKey: 'poor-bouquet' },
  });
  assert.equal(poorTip.status, 402);

  // Fan currently has 29 💎, DJ has 159 💎. Race 4 parallel bouquet tips -> ONLY 1 succeeds!
  const race = await Promise.all([
    server.api<any>('POST', `/api/v1/posts/${post.id}/bouquet-tip`, { token: fan.accessToken, body: { idempotencyKey: 'bq-a' } }),
    server.api<any>('POST', `/api/v1/posts/${post.id}/bouquet-tip`, { token: fan.accessToken, body: { idempotencyKey: 'bq-b' } }),
    server.api<any>('POST', `/api/v1/posts/${post.id}/bouquet-tip`, { token: fan.accessToken, body: { idempotencyKey: 'bq-c' } }),
    server.api<any>('POST', `/api/v1/posts/${post.id}/bouquet-tip`, { token: fan.accessToken, body: { idempotencyKey: 'bq-d' } }),
  ]);
  const successes = race.filter((r) => r.status === 200);
  const conflicts = race.filter((r) => r.status === 409);
  assert.equal(successes.length, 1, 'Exactly one bouquet tip allowed per user per post');
  assert.equal(conflicts.length, 3, 'Duplicate attempts rejected with 409');
  assert.equal(successes[0].body.bouquetCount, 1);
  assert.equal(successes[0].body.viewerSentBouquet, true);
  assert.ok(String(successes[0].body.comment?.content).includes('Bóa Hoa'));

  const fanAfter = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: fan.accessToken }), 'fan after bq');
  const djAfter = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: dj.accessToken }), 'dj after bq');
  assert.equal(fanAfter.diamonds, 28);
  assert.equal(djAfter.diamonds, 160);

  // Post DTO exposes bouquetCount & viewerSentBouquet
  const postView = expectOk(
    await server.api<any>('GET', `/api/v1/posts/${post.id}`, { token: fan.accessToken }),
    'post view',
  );
  assert.equal(postView.bouquetCount, 1);
  assert.equal(postView.viewerSentBouquet, true);
});

test('6. Diamond Buyback / Cashout (30% fee, immediate deduction, race-safe, Admin Approve/Reject + Watchdog)', async () => {
  // DJ currently has 160 💎.
  // Below minimum (< 50) rejected
  const tooSmall = await server.api('POST', '/api/v1/wallet/diamond-cashout', {
    token: dj.accessToken,
    body: {
      diamonds: 10,
      bankName: 'MB Bank',
      bankAccountNumber: '030903030309',
      accountHolderName: 'DJ HAI DANG',
      idempotencyKey: 'co-small',
    },
  });
  assert.equal(tooSmall.status, 400);

  // Concurrent race attack: 5 parallel 100 💎 cashouts when DJ only has 160 💎 -> ONLY ONE succeeds!
  const coRace = await Promise.all(
    Array.from({ length: 5 }, (_, i) =>
      server.api<any>('POST', '/api/v1/wallet/diamond-cashout', {
        token: dj.accessToken,
        body: {
          diamonds: 100,
          bankName: 'Vietcombank',
          bankAccountNumber: '1012345678',
          accountHolderName: 'NGUYEN HAI DANG',
          note: 'Rút đợt 1',
          idempotencyKey: `co-race-${i}`,
        },
      }),
    ),
  );
  const coOk = coRace.filter((r) => r.status === 200);
  const coFail = coRace.filter((r) => r.status === 402);
  assert.equal(coOk.length, 1, 'Only ONE 100 💎 cashout can succeed from 160 💎 balance');
  assert.equal(coFail.length, 4, 'Other 4 concurrent cashouts must fail with 402');

  const req1 = coOk[0].body.request;
  assert.equal(req1.diamondsGross, 100);
  assert.equal(req1.feePct, 30);
  assert.equal(req1.feeDiamonds, 30);
  assert.equal(req1.netPayoutVnd, 70_000, '100 💎 * 1,000đ * 70% = 70,000 VNĐ');
  assert.equal(coOk[0].body.balance, 60, 'Immediate atomic deduction from 160 -> 60 💎');

  // Create a second cashout of 50 💎 to test Admin REJECT -> atomic 100% refund!
  const co2 = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/diamond-cashout', {
      token: dj.accessToken,
      body: {
        diamonds: 50,
        bankName: 'Techcombank',
        bankAccountNumber: '1903999888',
        accountHolderName: 'NGUYEN HAI DANG',
        idempotencyKey: 'co-reject-test',
      },
    }),
    'second cashout',
  );
  assert.equal(co2.balance, 10);

  // Admin Portal Finance Watchdog sees balances, bank txns, and pending cashouts
  const watchdog = expectOk(
    await server.api<any>('GET', '/api/v1/admin-portal/finance-watchdog', { token: adminToken }),
    'finance watchdog',
  );
  assert.equal(watchdog.summary.pendingDiamondCashoutsCount, 2);
  assert.equal(watchdog.summary.pendingDiamondCashoutsVnd, 70_000 + 35_000);
  assert.ok(watchdog.holders.some((h: any) => h.userId === fan.user.id && h.diamonds === 28 && !h.isAnomaly));
  assert.ok(watchdog.holders.some((h: any) => h.userId === dj.user.id && h.diamonds === 10 && !h.isAnomaly));
  assert.ok(watchdog.recentBankTxns.length >= 2);

  // Admin APPROVES cashout #1
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/diamond-cashouts/${req1.id}/review`, {
      token: adminToken,
      body: { decision: 'approved', reason: 'Đã chuyển khoản 70.000đ thành công' },
    }),
    'approve cashout 1',
  );

  // Admin REJECTS cashout #2 -> MUST atomically refund 50 💎 back to DJ (10 -> 60 💎)
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/diamond-cashouts/${co2.request.id}/review`, {
      token: adminToken,
      body: { decision: 'rejected', reason: 'Sai tên chủ tài khoản ngân hàng' },
    }),
    'reject cashout 2',
  );

  const djAfterReject = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: dj.accessToken }), 'dj after reject');
  assert.equal(djAfterReject.diamonds, 60, 'Rejected cashout must refund full 50 💎 back to user');

  // Double-entry ledger MUST be 100% balanced across ALL top-ups, gifts, bouquet tips, cashouts & refunds!
  const audit = await runLedgerAudit(server.runtime.db);
  assert.equal(audit.ok, true, `Ledger must be 100% balanced: ${JSON.stringify(audit)}`);
  assert.equal(audit.unbalancedTransactions.length, 0);
  assert.equal(audit.driftedUsers.length, 0);

  // Anomaly Watchdog test: simulate a DB hack inflating poorUser's diamonds without ledger entry
  await server.runtime.db.run('UPDATE users SET diamonds = 99999 WHERE id = ?', [poorUser.user.id]);
  const watchdogAfterHack = expectOk(
    await server.api<any>('GET', '/api/v1/admin-portal/finance-watchdog', { token: adminToken }),
    'watchdog after hack',
  );
  const hackedHolder = watchdogAfterHack.holders.find((h: any) => h.userId === poorUser.user.id);
  assert.ok(hackedHolder, 'Hacked user must surface at top of Watchdog');
  assert.equal(hackedHolder.isAnomaly, true, 'Exploit balance MUST trigger isAnomaly red flag!');
  assert.ok(watchdogAfterHack.summary.anomalyUsersCount >= 1);
});

test('7. Real api.sieuthicode.vn MBBank V1 TranList + standalone token + signature webhook header', async () => {
  // Verify standalone token builds V1 historyapimbbank/{TOKEN} without needing MB Bank password
  const prevUrl = process.env.SIEUTHICODE_API_URL;
  const prevTok = process.env.SIEUTHICODE_MB_TOKEN;
  const prevPwd = process.env.SIEUTHICODE_MB_PASSWORD;
  try {
    delete process.env.SIEUTHICODE_API_URL;
    delete process.env.SIEUTHICODE_MB_PASSWORD;
    process.env.SIEUTHICODE_MB_TOKEN = 'sample-v1-token-123';
    const cfg = getSieuthiCodeConfig();
    assert.equal(cfg.configured, true);
    assert.equal(cfg.endpointUrl, 'https://api.sieuthicode.vn/historyapimbbank/sample-v1-token-123');
  } finally {
    if (prevUrl === undefined) delete process.env.SIEUTHICODE_API_URL;
    else process.env.SIEUTHICODE_API_URL = prevUrl;
    if (prevTok === undefined) delete process.env.SIEUTHICODE_MB_TOKEN;
    else process.env.SIEUTHICODE_MB_TOKEN = prevTok;
    if (prevPwd === undefined) delete process.env.SIEUTHICODE_MB_PASSWORD;
    else process.env.SIEUTHICODE_MB_PASSWORD = prevPwd;
  }

  // Verify real V1 TranList (capital T) + addDescription + availableBalance parsing
  const freshUser = await server.devLogin(uniqueEmail('v8.mbbank.v1'), { displayName: 'MB V1 Fan' });
  await server.runtime.db.run('UPDATE users SET diamonds = 0 WHERE id = ?', [freshUser.user.id]);
  await server.runtime.db.run('DELETE FROM ledger_entries WHERE user_id = ?', [freshUser.user.id]);

  const ord = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/mb-order', {
      token: freshUser.accessToken,
      body: { amountVnd: 10_000, idempotencyKey: 'mb-v1-real-test' },
    }),
    'create v1 order',
  );

  const realV1Payload = {
    status: 'success',
    message: 'Thành công',
    TranList: [
      {
        refNo: 'FT26160751856109',
        tranId: 'FT26160751856109',
        postingDate: '06/12/2026 20:10:00',
        transactionDate: '06/12/2026 20:10:00',
        accountNo: '030903030309',
        creditAmount: '10000',
        debitAmount: '0',
        currency: 'VND',
        description: 'CUSTOMER QR',
        addDescription: `QR ${ord.transferCode} Ma GD ACSP`,
        availableBalance: '31246205',
        beneficiaryAccount: '',
        transactionType: 'BI2B',
      },
    ],
  };

  const parsed = parseSieuthiCodePayload(realV1Payload);
  assert.equal(parsed.bankBalanceVnd, 31_246_205);
  assert.equal(parsed.transactions.length, 1);
  assert.equal(parsed.transactions[0].isCredit, true);
  assert.equal(parsed.transactions[0].amountVnd, 10_000);
  assert.ok(parsed.transactions[0].description.includes(ord.transferCode));

  // Real api.sieuthicode.vn sends lowercase `signature` header and expects `{ status: true, msg: "OK" }`
  const hookRes = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/webhook/sieuthicode', {
      headers: { signature: WEBHOOK_SECRET },
      body: realV1Payload,
    }),
    'real sieuthicode signature header webhook',
  );
  assert.equal(hookRes.status, true);
  assert.equal(hookRes.msg, 'OK');
  assert.equal(hookRes.summary.credited, 1);

  const w = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: freshUser.accessToken }), 'v1 wallet');
  assert.equal(w.diamonds, 10);
  assert.equal(w.vipTier, 1);
});

test('8. VFX-only gift test account (`testqua`): full VIP gift animation with ZERO coins credited to receiver & hard-blocked cashouts', async () => {
  // Enable and seed the dedicated VFX-only account in this test DB
  const { runSeed } = await import('../src/db/seed.ts');
  const prevEnabled = process.env.VFX_TEST_ACCOUNT_ENABLED;
  const prevPw = process.env.VFX_TEST_ACCOUNT_PASSWORD;
  process.env.VFX_TEST_ACCOUNT_ENABLED = 'true';
  process.env.VFX_TEST_ACCOUNT_PASSWORD = 'TestQua-Secret-2026!';
  try {
    await runSeed(server.runtime.db, server.runtime.config);
  } finally {
    if (prevEnabled === undefined) delete process.env.VFX_TEST_ACCOUNT_ENABLED;
    else process.env.VFX_TEST_ACCOUNT_ENABLED = prevEnabled;
    if (prevPw === undefined) delete process.env.VFX_TEST_ACCOUNT_PASSWORD;
    else process.env.VFX_TEST_ACCOUNT_PASSWORD = prevPw;
  }

  // Log in via normal user password endpoint (works identically on Web + Android APK)
  const loginRes = expectOk(
    await server.api<any>('POST', '/api/v1/auth/login', {
      body: { identifier: 'testqua', password: 'TestQua-Secret-2026!', deviceId: 'dev-testqua-1' },
    }),
    'testqua password login',
  );
  assert.equal(loginRes.user.username, 'testqua');
  assert.equal(loginRes.user.role, 'user', 'MUST NOT have admin role');
  assert.equal(loginRes.user.isUnlimitedDiamonds, true, 'Existing app UI must unlock all gift VFX');
  assert.equal(loginRes.user.isVfxTestAccount, true);
  assert.equal(loginRes.user.diamonds, 0, 'DB diamonds stays 0');

  const testToken = loginRes.accessToken;

  // Create a fresh live room hosted by a brand-new DJ with 0 diamonds
  const freshDj = await server.devLogin(uniqueEmail('v8.vfx.dj'), { displayName: 'DJ Test VFX' });
  await server.runtime.db.run('UPDATE users SET diamonds = 0 WHERE id = ?', [freshDj.user.id]);
  await server.runtime.db.run('DELETE FROM ledger_entries WHERE user_id = ?', [freshDj.user.id]);
  const room = expectOk(
    await server.api<any>('POST', '/api/v1/rooms', { token: freshDj.accessToken, body: { title: 'VFX Demo Room' } }),
    'create vfx room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: testToken }), 'testqua join');

  // Fire the flagship 1,000-diamond Vietnam VIP gift!
  const sent = expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: testToken,
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: freshDj.user.id, count: 1 },
    }),
    'testqua send 1000-diamond VIP gift',
  );
  assert.equal(sent.event.gift.code, 'gift_campfire_meteor_vip', 'Full VIP gift metadata & VFX payload emitted');
  assert.equal(sent.event.paidDiamonds, 0, 'Zero real diamonds paid');
  assert.equal(sent.unlimited, true);
  assert.equal(sent.balance, -1);

  // DJ MUST have received EXACTLY 0 diamonds / 0 xu!
  const djWallet = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: freshDj.accessToken }), 'dj wallet');
  assert.equal(djWallet.diamonds, 0, 'Receiver MUST receive 0 xu/diamonds from VFX-only test account');
  assert.equal(djWallet.totalReceived, 0);

  // Room diamond total must stay 0 (no leaderboard pollution)
  const roomRow = await server.runtime.db.one<{ gift_diamond_total: number }>('SELECT gift_diamond_total FROM rooms WHERE id = ?', [room.id]);
  assert.equal(Number(roomRow?.gift_diamond_total ?? 0), 0, 'Room gift total must not be inflated');

  // Cashout and community bouquet tip MUST be hard-blocked with 403!
  const cashoutBlock = await server.api('POST', '/api/v1/wallet/diamond-cashout', {
    token: testToken,
    body: {
      diamonds: 100,
      bankName: 'MB Bank',
      bankAccountNumber: '030903030309',
      accountHolderName: 'TEST HACK',
      idempotencyKey: 'testqua-cashout-hack',
    },
  });
  assert.equal(cashoutBlock.status, 403, 'VFX-only account MUST NEVER be allowed to cash out');

  // Double-entry ledger stays 100% balanced! (Re-zero poorUser from test 6 before audit check)
  await server.runtime.db.run('UPDATE users SET diamonds = 0 WHERE id = ?', [poorUser.user.id]);
  const auditAfterVfx = await runLedgerAudit(server.runtime.db);
  assert.equal(auditAfterVfx.ok, true, `Ledger must stay 100% balanced after VFX test gift: ${JSON.stringify(auditAfterVfx)}`);
});

test('9. VFX-only account (`testqua`) blocked from MB orders, demo topup, IAP, admin grants & bank reconciliation', async () => {
  const loginRes = expectOk(
    await server.api<any>('POST', '/api/v1/auth/login', {
      body: { identifier: 'testqua', password: 'TestQua-Secret-2026!', deviceId: 'dev-testqua-guard' },
    }),
    'testqua login',
  );
  const testToken = loginRes.accessToken;
  const testUserId = loginRes.user.id;

  // 1. MB Bank order creation -> 403
  const mbRes = await server.api('POST', '/api/v1/wallet/mb-order', {
    token: testToken,
    body: { amountVnd: 100_000, idempotencyKey: 'testqua-mb-block' },
  });
  assert.equal(mbRes.status, 403);

  // 2. Demo topup -> 403
  const topupRes = await server.api('POST', '/api/v1/wallet/topup', {
    token: testToken,
    body: { packageId: 'starter_50', method: 'demo', idempotencyKey: 'testqua-demo-block' },
  });
  assert.equal(topupRes.status, 403);

  // 3. IAP verify -> 403
  const iapRes = await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
    token: testToken,
    body: {
      store: 'apple_app_store',
      productId: 'app.dnkradio.diamonds.700',
      transactionId: 'testqua-iap-tx-1',
      idempotencyKey: 'testqua-iap-block',
      attestationToken: 'valid_device_attestation_token_123456',
    },
  });
  assert.equal(iapRes.status, 403);

  // 4. Admin Portal manual diamond grant -> 403
  const grantRes = await server.api('POST', `/api/v1/admin-portal/members/${testUserId}/diamonds`, {
    token: adminToken,
    body: { amount: 500, reason: 'Attempt to grant real diamonds to VFX account' },
  });
  assert.equal(grantRes.status, 403);

  // 5. Even if a stale pending order row existed in DB, reconcileBankTransactions MUST refuse to credit testqua!
  await server.runtime.db.run(
    `INSERT INTO wallet_orders (
       id, user_id, package_id, diamonds, amount_vnd, method, status,
       idempotency_key, payment_url, transfer_code, expires_at, created_at
     ) VALUES ('ord-testqua-forced', ?, 'custom_50', 50, 50000, 'mb_bank', 'pending', 'testqua-forced-key', '', 'DNKTESTQA99', ?, ?)`,
    [testUserId, Date.now() + 60_000, Date.now()],
  );
  const summary = await reconcileBankTransactions(server.runtime.db, [
    {
      bankTxnId: 'FT-TESTQUA-BLOCK-01',
      amountVnd: 50_000,
      description: 'CHUYEN KHOAN DNKTESTQA99',
      isCredit: true,
      bankBalanceVnd: 9_999_000,
      raw: { refNo: 'FT-TESTQUA-BLOCK-01' },
    },
  ]);
  assert.equal(summary.credited, 0);
  const bankRow = await server.runtime.db.one<{ status: string; credited_diamonds: number }>(
    'SELECT status, credited_diamonds FROM bank_transactions WHERE bank_txn_id = ?',
    ['FT-TESTQUA-BLOCK-01'],
  );
  assert.equal(bankRow?.status, 'vfx_test_blocked');
  assert.equal(Number(bankRow?.credited_diamonds ?? -1), 0);

  const testquaRow = await server.runtime.db.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [testUserId]);
  assert.equal(Number(testquaRow?.diamonds ?? -1), 0, 'testqua DB diamonds MUST remain strictly 0');
});

test('10. Comma-formatted MB balance, single-object webhook, webhook secret rate-limit & concurrent cashout double-reject safety', async () => {
  // 1. Comma-formatted VND balance & single-object webhook payload parsing
  const singleParsed = parseSieuthiCodePayload({
    data: {
      refNo: 'FT-SINGLE-COMMA-01',
      description: 'CK DNKSINGLE1',
      creditAmount: '250,000',
      debitAmount: '0',
      availableBalance: '31,246,205',
    },
  });
  assert.equal(singleParsed.bankBalanceVnd, 31_246_205);
  assert.equal(singleParsed.transactions.length, 1);
  assert.equal(singleParsed.transactions[0].amountVnd, 250_000);
  assert.equal(singleParsed.transactions[0].bankBalanceVnd, 31_246_205);

  // 2. Concurrent double-reject race on Diamond Buyback cashout MUST refund strictly ONCE!
  const raceUser = await server.devLogin(uniqueEmail('v8.race.cashout'), { displayName: 'Race Cashout User' });
  await server.runtime.db.run('UPDATE users SET diamonds = 0 WHERE id = ?', [raceUser.user.id]);
  await server.runtime.db.run('DELETE FROM ledger_entries WHERE user_id = ?', [raceUser.user.id]);
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/members/${raceUser.user.id}/diamonds`, {
      token: adminToken,
      body: { amount: 500, reason: 'Seed for concurrent cashout reject race test' },
    }),
    'seed race user',
  );
  const coRes = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/diamond-cashout', {
      token: raceUser.accessToken,
      body: {
        diamonds: 200,
        bankName: 'MB Bank',
        bankAccountNumber: '098765432109',
        accountHolderName: 'RACE USER',
        idempotencyKey: 'race-double-reject-co-1',
      },
    }),
    'create cashout',
  );
  const coId = coRes.request.id;

  // Verify bank PII is encrypted at rest in DB (`enc:v1:...`), not plaintext!
  const rawCoRow = await server.runtime.db.one<{ bank_account_number: string; account_holder_name: string }>(
    'SELECT bank_account_number, account_holder_name FROM diamond_cashout_requests WHERE id = ?',
    [coId],
  );
  assert.ok(rawCoRow?.bank_account_number.startsWith('enc:v1:'), 'bank_account_number MUST be encrypted at rest');
  assert.ok(rawCoRow?.account_holder_name.startsWith('enc:v1:'), 'account_holder_name MUST be encrypted at rest');
  assert.equal(coRes.request.bankAccountNumber, '098765432109', 'API response decrypts cleanly');

  const [r1, r2] = await Promise.all([
    server.api('POST', `/api/v1/admin-portal/diamond-cashouts/${coId}/review`, {
      token: adminToken,
      body: { decision: 'rejected', reason: 'Concurrent reject #1' },
    }),
    server.api('POST', `/api/v1/admin-portal/diamond-cashouts/${coId}/review`, {
      token: adminToken,
      body: { decision: 'rejected', reason: 'Concurrent reject #2' },
    }),
  ]);
  const okCount = [r1, r2].filter((r) => r.status === 200).length;
  const errCount = [r1, r2].filter((r) => r.status === 400).length;
  assert.equal(okCount, 1, 'Exactly one reject must succeed');
  assert.equal(errCount, 1, 'Second concurrent reject must fail with 400');

  const afterWallet = expectOk(await server.api<any>('GET', '/api/v1/wallet', { token: raceUser.accessToken }), 'wallet after race');
  assert.equal(afterWallet.diamonds, 500, 'Must refund exactly 200 diamonds once (300 + 200 = 500, NOT 700)');

  // 3. Cross-user diamond cashout idempotencyKey collision MUST return 409 CONFLICT (not 500)
  const otherUser = await server.devLogin(uniqueEmail('v8.other.idem'), { displayName: 'Other Idem User' });
  await server.runtime.db.run('UPDATE users SET diamonds = 0 WHERE id = ?', [otherUser.user.id]);
  await server.runtime.db.run('DELETE FROM ledger_entries WHERE user_id = ?', [otherUser.user.id]);
  expectOk(
    await server.api('POST', `/api/v1/admin-portal/members/${otherUser.user.id}/diamonds`, {
      token: adminToken,
      body: { amount: 200, reason: 'Seed for idempotency collision test' },
    }),
    'seed other user',
  );
  const collideRes = await server.api('POST', '/api/v1/wallet/diamond-cashout', {
    token: otherUser.accessToken,
    body: {
      diamonds: 100,
      bankName: 'MB Bank',
      bankAccountNumber: '112233445566',
      accountHolderName: 'OTHER USER',
      idempotencyKey: 'race-double-reject-co-1',
    },
  });
  assert.equal(collideRes.status, 409, 'Cross-user idempotency collision must return 409 Conflict');

  // 4. Webhook secret brute-force rate limit triggers 429 from same attacker IP
  const attackerIp = '203.0.113.211';
  let hit429 = false;
  for (let i = 0; i < 12; i += 1) {
    const resp = await server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
      headers: { 'x-forwarded-for': attackerIp, signature: `wrong-secret-${i}` },
      body: { TranList: [] },
    });
    if (resp.status === 429) {
      hit429 = true;
      break;
    }
    assert.equal(resp.status, 403);
  }
  assert.equal(hit429, true, 'Repeated invalid webhook secrets must trigger 429 rate limiting');

  const finalAudit = await runLedgerAudit(server.runtime.db);
  assert.equal(finalAudit.ok, true, `Ledger must remain 100% balanced: ${JSON.stringify(finalAudit)}`);
});
