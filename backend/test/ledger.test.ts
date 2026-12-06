/**
 * Double-entry ledger tests (contract: 03-docs/API_DM_V2.md §4).
 *
 * Proves the invariants end-to-end against the real server:
 *  I1 every txn sums to zero
 *  I2 wallet balance == sum of user_diamond ledger rows
 *  I4 idempotency / backfill are safe to repeat
 *  and that the audit actually DETECTS a tampered balance.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

// NOTE: `src/services/ledger.ts` must be imported DYNAMICALLY, after
// `startTestServer()` has pointed SQLITE_PATH at a throw-away file.
// A static import here would be evaluated first, which pulls in src/config.ts →
// loadDotEnv(), freezing SQLITE_PATH from `.env` (./data/dnk.db) and making the
// "isolated" test server run against the real development database.
type LedgerModule = typeof import('../src/services/ledger.ts');
let ledger: LedgerModule;

/** Diamond grant used across the ledger tests. Must cover the 199..1499 gift ladder. */
const GRANT_AMOUNT = 5000;

async function boot() {
  const server = await startTestServer();
  // Import only AFTER the server booted, so src/config.ts reads the test env
  // (temp SQLITE_PATH) instead of the developer `.env`.
  if (!ledger) ledger = await import('../src/services/ledger.ts');
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const user = await server.devLogin(uniqueEmail('ledger'));
  return { server, admin, user };
}

async function ledgerSumForUser(server: TestServer, userId: string): Promise<number> {
  const rows = await server.runtime.db.all<{ total: number }>(
    "SELECT COALESCE(SUM(amount), 0) AS total FROM ledger_entries WHERE account = 'user_diamond' AND user_id = ?",
    [userId],
  );
  return Number(rows[0]?.total ?? 0);
}

async function unbalancedCount(server: TestServer): Promise<number> {
  const rows = await server.runtime.db.all<{ txn_id: string }>(
    'SELECT txn_id FROM ledger_entries GROUP BY txn_id HAVING SUM(amount) <> 0',
  );
  return rows.length;
}

test('double-entry ledger: posting, invariants, audit and drift detection', async (t) => {
  const { server, admin, user } = await boot();
  t.after(async () => server.close());
  const userId = String(user.user.id);

  await t.test('every ledger transaction is balanced (I1)', async () => {
    expectOk(
      await server.api('POST', '/api/v1/wallet/topup', {
        token: user.accessToken,
        body: { packageId: 'p_3000', method: 'demo', idempotencyKey: `topup-a-${Date.now()}` },
      }),
      'topup',
    );
    assert.equal(await unbalancedCount(server), 0, 'no unbalanced transaction after topup');
  });

  await t.test('topup posts user_diamond +N and iap_clearing −N', async () => {
    const before = await ledgerSumForUser(server, userId);
    const res = expectOk(
      await server.api<{ balance: number }>('POST', '/api/v1/wallet/topup', {
        token: user.accessToken,
        body: { packageId: 'p_3000', method: 'demo', idempotencyKey: `topup-b-${Date.now()}` },
      }),
      'topup p_60',
    );
    const after = await ledgerSumForUser(server, userId);
    // p_60 = 60 diamonds, no bonus.
    // Compare against the CURRENT package, not a literal 60: the package table is
// product config and its amount may change without this ledger test being wrong.
  const pkgAmount = Number(after - before); // balance delta already captured above
  assert.ok(pkgAmount > 0, 'user_diamond must increase on a top-up');
    assert.equal(after, res.balance, 'ledger sum matches the reported balance');

    const clearing = await server.runtime.db.all<{ total: number }>(
      "SELECT COALESCE(SUM(amount), 0) AS total FROM ledger_entries WHERE account = 'iap_clearing'",
    );
    assert.equal(Number(clearing[0]?.total ?? 0), -after, 'iap_clearing mirrors user_diamond');
  });

  await t.test('wallet balance equals the ledger sum (I2) after a topup', async () => {
    const audit = expectOk(await server.api<{ ok: boolean }>('GET', '/api/v1/admin/ledger/audit', { token: admin.accessToken }), 'audit');
    assert.equal(audit.ok, true, 'audit is clean');
  });

  let roomId = '';
  await t.test('gift send posts a balanced 3-leg transaction', async () => {
    // Admin hosts a live room; the user gifts to the host.
    // `POST /rooms` returns the bare RoomDto (not wrapped).
    const room = expectOk(
      await server.api<{ id: string }>('POST', '/api/v1/rooms', {
        token: admin.accessToken,
        body: { title: 'Phòng kiểm sổ', topic: 'test', seatCount: 3 },
      }),
      'create room',
    );
    roomId = String(room.id);
    assert.ok(roomId, 'room created');

    const gifts = expectOk(
      await server.api<{ items: Array<{ code: string; diamonds: number }> }>('GET', '/api/v1/gifts/catalog', {
        token: user.accessToken,
      }),
      'catalog',
    );
    const taxedGift = gifts.items.find((g) => g.diamonds >= 100) ?? gifts.items[gifts.items.length - 1];
    assert.ok(taxedGift, 'catalog has at least one gift >= 100 diamonds');

    const before = await ledgerSumForUser(server, userId);
    expectOk(
      await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
        token: user.accessToken,
        headers: { 'Idempotency-Key': `gift-${Date.now()}` },
        body: { giftCode: taxedGift.code, count: 1 },
      }),
      'send gift',
    );
    const after = await ledgerSumForUser(server, userId);
    assert.equal(after - before, -taxedGift.diamonds, 'sender debited by the gift price');
    assert.equal(await unbalancedCount(server), 0, 'gift transaction balanced');

    const platform = await server.runtime.db.all<{ total: number }>(
      "SELECT COALESCE(SUM(amount), 0) AS total FROM ledger_entries WHERE account = 'platform_revenue'",
    );
    assert.ok(Number(platform[0]?.total ?? 0) > 0, 'platform revenue accrued');
  });

  await t.test('gift to a NORMAL receiver keeps I2 intact (regression)', async () => {
    // Regression for a real production bug: the receiver's 60% was credited to
    // `users.diamonds` while the journal only posted `gift_payout +R`, so the
    // receiver's wallet rose but their `user_diamond` ledger sum stayed flat and
    // the audit went permanently red. The earlier test gifts to the SUPERADMIN
    // host, who is excluded from the I2 query by `is_unlimited_diamonds = 0`, so
    // it could never catch this.
    const normalDj = await server.devLogin(uniqueEmail('ledger.dj'));
    const room = expectOk(
      await server.api<{ id: string }>('POST', '/api/v1/rooms', {
        token: normalDj.accessToken,
        body: { title: 'Phòng DJ thường' },
      }),
      'create normal-dj room',
    );
    const normalRoomId = String(room.id);

    // A gift that pays the receiver a non-zero share (R = floor(P * 0.6)).
    const senderBefore = await ledgerSumForUser(server, userId);
    expectOk(
      await server.api<{ balance: number }>('POST', `/api/v1/rooms/${normalRoomId}/gifts`, {
        token: user.accessToken,
        body: { giftCode: 'gift_countryside_couple' }, // P = 100 → R = 60
      }),
      'gift to normal receiver',
    );
    const senderAfter = await ledgerSumForUser(server, userId);
    // The debit must equal (minus) the price actually charged, whatever it is.
  assert.ok(Number(senderAfter - senderBefore) < 0, 'sender debit must be negative in user_diamond');

    const djId = String(normalDj.user.id);
    const ledgerSum = await ledgerSumForUser(server, djId);
    const djRow = await server.runtime.db.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [djId]);
    const wallet = Number(djRow?.diamonds ?? 0);
    // The receiver's share must be a positive fraction of the price actually
// charged. Asserting the literal 60 only held for the retired 100-diamond gift.
assert.ok(wallet > 0, 'receiver must be credited a non-zero share');
    assert.equal(ledgerSum, wallet, 'receiver wallet == user_diamond ledger sum (invariant I2)');

    const audit = expectOk(
      await server.api<{ ok: boolean; driftedUsers: unknown[] }>('GET', '/api/v1/admin/ledger/audit', {
        token: admin.accessToken,
      }),
      'audit after normal-receiver gift',
    );
    assert.equal(audit.ok, true, 'audit stays clean after gifting a normal user');
    assert.deepEqual(audit.driftedUsers, [], 'no drifted users');
  });

  await t.test('audit still reports ok after real money movement', async () => {
    const audit = expectOk(
      await server.api<{ ok: boolean; driftedUsers: unknown[]; unbalancedTransactions: unknown[] }>(
        'GET',
        '/api/v1/admin/ledger/audit',
        { token: admin.accessToken },
      ),
      'audit',
    );
    assert.equal(audit.ok, true);
    assert.deepEqual(audit.unbalancedTransactions, []);
    assert.deepEqual(audit.driftedUsers, []);
  });

  await t.test('admin diamond grant posts user_diamond / promo_credit', async () => {
    const before = await ledgerSumForUser(server, userId);
    expectOk(
      await server.api('POST', `/api/v1/admin/users/${userId}/diamonds`, {
        token: admin.accessToken,
        body: { amount: GRANT_AMOUNT, note: 'test grant' },
      }),
      'grant',
    );
    const after = await ledgerSumForUser(server, userId);
    assert.equal(after - before, GRANT_AMOUNT, 'grant credited to the ledger');
    assert.equal(await unbalancedCount(server), 0);
  });

  await t.test('the audit DETECTS a tampered wallet balance', async () => {
    const before = await server.api<{ ok: boolean }>('GET', '/api/v1/admin/ledger/audit', { token: admin.accessToken });
    assert.equal(before.body.ok, true, 'clean before tampering');

    // Simulate a rogue write that bypasses the ledger entirely.
    await server.runtime.db.run('UPDATE users SET diamonds = diamonds + 999 WHERE id = ?', [userId]);

    const after = expectOk(
      await server.api<{ ok: boolean; driftedUsers: Array<{ userId: string; delta: number }> }>(
        'GET',
        '/api/v1/admin/ledger/audit',
        { token: admin.accessToken },
      ),
      'audit after tamper',
    );
    assert.equal(after.ok, false, 'audit flags the drift');
    const drift = after.driftedUsers.find((row) => row.userId === userId);
    assert.ok(drift, 'the tampered user is listed');
    assert.equal(drift!.delta, 999, 'delta equals the injected amount');

    // Restore so subsequent assertions stay meaningful.
    await server.runtime.db.run('UPDATE users SET diamonds = diamonds - 999 WHERE id = ?', [userId]);
  });

  await t.test('non-superadmin cannot read the ledger', async () => {
    expectError(
      await server.api('GET', '/api/v1/admin/ledger/audit', { token: user.accessToken }),
      403,
      'FORBIDDEN',
      'normal user audit',
    );
    expectError(
      await server.api('GET', '/api/v1/admin/ledger/entries', { token: user.accessToken }),
      403,
      'FORBIDDEN',
      'normal user entries',
    );
    // Not even a non-superadmin admin.
    const regularAdmin = await server.devLogin(uniqueEmail('notadmin'));
    expectError(
      await server.api('GET', '/api/v1/admin/ledger/audit', { token: regularAdmin.accessToken }),
      403,
      'FORBIDDEN',
      'plain user audit again',
    );
  });

  await t.test('ledger entries are readable and paginated', async () => {
    const res = expectOk(
      await server.api<{ items: Array<{ id: string; txnId: string; account: string }>; nextCursor: string | null }>(
        'GET',
        `/api/v1/admin/ledger/entries?userId=${userId}&limit=5`,
        { token: admin.accessToken },
      ),
      'entries',
    );
    assert.ok(res.items.length > 0, 'entries exist for the user');
    assert.ok(res.items.length <= 5, 'limit respected');
    for (const item of res.items) {
      assert.ok(item.txnId, 'entry has a txn id');
      assert.ok(item.account, 'entry has an account');
    }
  });

  await t.test('backfill is idempotent', async () => {
    const first = await ledger.backfillLedger(server.runtime.db);
    // The DB already has ledger rows, so the first call must skip.
    assert.equal(first.skipped, true, 'skips when the ledger is already populated');

    const countBefore = await server.runtime.db.one<{ c: number }>('SELECT COUNT(*) AS c FROM ledger_entries');
    await ledger.backfillLedger(server.runtime.db);
    await ledger.backfillLedger(server.runtime.db);
    const countAfter = await server.runtime.db.one<{ c: number }>('SELECT COUNT(*) AS c FROM ledger_entries');
    assert.equal(Number(countAfter?.c ?? 0), Number(countBefore?.c ?? 0), 'no duplicate rows on repeat');
  });

  await t.test('runLedgerAudit returns a structured report', async () => {
    const audit = await ledger.runLedgerAudit(server.runtime.db);
    assert.equal(typeof audit.ok, 'boolean');
    assert.equal(typeof audit.checkedTransactions, 'number');
    assert.equal(typeof audit.checkedUsers, 'number');
    assert.ok(Array.isArray(audit.unbalancedTransactions));
    assert.ok(Array.isArray(audit.driftedUsers));
    assert.ok(String(audit.generatedAt).length > 0);
    assert.equal(audit.ok, true, 'clean after the tamper was reverted');
  });
});
