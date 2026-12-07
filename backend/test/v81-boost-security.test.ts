/**
 * v8.1 Boost & Security Architecture End-to-End Test Suite
 *
 * Covers:
 *  1. VIP 10 activation on `thuyduy` and `testqua` + `testqua` zero-coin VFX isolation
 *     + public paid VIP leaderboard fairness (superadmin / test accounts excluded).
 *  2. Admin-only 15s global live broadcast (both `/api/v1/live/global-broadcast` RBAC
 *     rejecting non-admins with 403 AND Zero-Trust Admin Portal MFA endpoint with
 *     immutable SHA-256 hash-chained audit logging + cross-room Socket.IO delivery).
 *  3. Cross-room exclusive VIP gift global broadcast (`app:global_vip_gift` &
 *     `app:global_gift_marquee`) naming sender, receiver, gift, and room title.
 *  4. Admin Portal full member detail exposing registered `email` while strictly
 *     omitting `password_hash`, `password`, and `totp_secret` + audited VIP tier update.
 *  5. True client-side E2EE public key directory + zero-knowledge encrypted DM storage
 *     (server strips any stray plaintext, hides content from notifications, and enforces
 *     403 non-participant isolation).
 */
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { verifyAuditHashChain } from '../../apps/admin-portal/src/portal-app.js';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

const TOTP_SECRET = 'JBSWY3DPEHPK3PXP';
const ADMIN_PW = 'ThuyDuy-V81-Boost-Pass!';
const TESTQUA_PW = 'TestQua-V81-Boost-Pass!';

let server: TestServer;
const sockets: Socket[] = [];

function waitEvent<T = any>(
  socket: Socket,
  event: string,
  predicate: (payload: T) => boolean,
  timeoutMs = 6000,
): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout waiting for "${event}"`));
    }, timeoutMs);
    const handler = (payload: T): void => {
      if (!predicate(payload)) return;
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(payload);
    };
    socket.on(event, handler);
  });
}

async function connectSocket(token: string): Promise<{ socket: Socket; ready: any }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  sockets.push(socket);
  const readyPromise = waitEvent(socket, 'session:ready', () => true, 6000);
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    socket.once('connect', () => {
      clearTimeout(timer);
      resolve();
    });
    socket.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
  const ready = await readyPromise;
  return { socket, ready };
}

before(async () => {
  server = await startTestServer({
    env: {
      TRUST_PROXY: 'true',
      ADMIN_THUYDUY_PASSWORD: ADMIN_PW,
      VFX_TEST_ACCOUNT_ENABLED: 'true',
      VFX_TEST_ACCOUNT_PASSWORD: TESTQUA_PW,
      ADMIN_PORTAL_TOTP_SECRET: TOTP_SECRET,
      JWT_ADMIN_PORTAL_SECRET: 'test-v81-admin-portal-jwt-secret-0123456789abcdef',
      DECREE147_ENFORCE: 'false',
    },
  });
});

after(async () => {
  for (const s of sockets) {
    try {
      s.disconnect();
    } catch {
      // ignore
    }
  }
  await server.close();
});

async function loginUser(identifier: string, password: string) {
  const res = await server.api('POST', '/api/v1/auth/login', {
    body: {
      identifier,
      password,
      deviceId: `v81-${identifier}-${Math.random().toString(36).slice(2, 8)}`,
      platform: 'web',
    },
  });
  expectOk(res);
  return res.body as { accessToken: string; user: Record<string, any> };
}

async function portalLogin() {
  const res = await server.api('POST', '/api/v1/admin-portal/auth/login', {
    headers: { 'x-forwarded-for': '198.51.100.42' },
    body: {
      username: 'thuyduy',
      password: ADMIN_PW,
      totpCode: generateNodeTotp(TOTP_SECRET),
    },
  });
  expectOk(res);
  return (res.body as { accessToken: string }).accessToken;
}

test('1. VIP 10 enabled on thuyduy & testqua; testqua stays zero-coin VFX-only; paid leaderboard fair', async () => {
  const adminLogin = await loginUser('thuyduy', ADMIN_PW);
  assert.equal(adminLogin.user.vipTier, 10);
  assert.equal(adminLogin.user.canGlobalBroadcast, true);

  const vfxLogin = await loginUser('testqua', TESTQUA_PW);
  assert.equal(vfxLogin.user.vipTier, 10);
  assert.equal(vfxLogin.user.canGlobalBroadcast, false);
  assert.equal(vfxLogin.user.diamonds, 0);
  assert.equal(vfxLogin.user.isVfxTestAccount, true);

  // Regular user gets vipTier 0 and canGlobalBroadcast false
  const normal = await server.devLogin(uniqueEmail('normal_vip'), { displayName: 'Paid Fan' });
  assert.equal(normal.user.canGlobalBroadcast, false);

  // Give normal user 600 recharged diamonds -> must be #1 on paid VIP leaderboard
  await server.runtime.db.run(
    'UPDATE users SET vip_recharged_diamonds = 600, vip_points = 600, vip_tier = 2 WHERE id = ?',
    [normal.user.id],
  );
  const lb = await server.api('GET', '/api/v1/vip/leaderboard?period=all', { token: normal.accessToken });
  expectOk(lb);
  const items = (lb.body as { entries: Array<{ user: { username: string; id: string } }> }).entries;
  assert.ok(items.length >= 1);
  assert.equal(items[0].user.id, normal.user.id);
  assert.ok(!items.some((e) => e.user.username === 'thuyduy' || e.user.username === 'testqua'));
});

test('2. Admin-only 15s global live broadcast RBAC (403 for non-admin, fan-out across rooms & SHA-256 audit)', async () => {
  const adminLogin = await loginUser('thuyduy', ADMIN_PW);
  const vfxLogin = await loginUser('testqua', TESTQUA_PW);
  const viewer = await server.devLogin(uniqueEmail('viewer_gb'), { displayName: 'Listener A' });

  // Non-admin user and testqua MUST receive 403 FORBIDDEN
  const blockedNormal = await server.api('POST', '/api/v1/live/global-broadcast', {
    token: viewer.accessToken,
    body: { message: 'Hack broadcast' },
  });
  expectError(blockedNormal, 403, 'FORBIDDEN');

  const blockedTestqua = await server.api('POST', '/api/v1/live/global-broadcast', {
    token: vfxLogin.accessToken,
    body: { message: 'VFX account cannot broadcast' },
  });
  expectError(blockedTestqua, 403, 'FORBIDDEN');

  // Connect viewer socket and wait for Admin 15s global announcement
  const { socket: viewerSock } = await connectSocket(viewer.accessToken);
  const annPromise = waitEvent<any>(
    viewerSock,
    'app:global_announcement',
    (p) => p?.kind === 'admin_broadcast' && String(p.message).includes('Chào mừng đêm nhạc'),
  );

  const sent = await server.api('POST', '/api/v1/live/global-broadcast', {
    token: adminLogin.accessToken,
    body: {
      message: 'Chào mừng đêm nhạc DNK Radio tối nay!',
      durationMs: 15000,
      style: 'imperial_gold',
    },
  });
  expectOk(sent);
  assert.equal((sent.body as { auditHash: string }).auditHash.length, 64, 'Admin live broadcast route MUST write immutable SHA-256 admin_audit_logs');
  const ann = await annPromise;
  assert.equal(ann.durationMs, 15000);
  assert.equal(ann.style, 'imperial_gold');

  // Active global broadcasts endpoint lists it while live
  const activeRes = await server.api('GET', '/api/v1/live/global-broadcasts/active', {
    token: viewer.accessToken,
  });
  expectOk(activeRes);
  const activeItems = (activeRes.body as { items: Array<{ id: string }> }).items;
  assert.ok(activeItems.some((item) => item.id === ann.id));

  // Admin Portal MFA global broadcast writes immutable SHA-256 audit entry & broadcasts live
  const portalToken = await portalLogin();
  const portalAnnPromise = waitEvent<any>(
    viewerSock,
    'app:global_announcement',
    (p) => String(p?.message ?? '').includes('Sự kiện Zero-Trust Portal'),
  );
  const portalSent = await server.api('POST', '/api/v1/admin-portal/broadcasts/global', {
    token: portalToken,
    headers: { 'x-forwarded-for': '198.51.100.42' },
    body: {
      message: 'Sự kiện Zero-Trust Portal phát toàn phòng!',
      durationMs: 15000,
      style: 'celestial_sakura',
    },
  });
  expectOk(portalSent);
  assert.ok((portalSent.body as { auditHash: string }).auditHash.length === 64);
  const portalAnn = await portalAnnPromise;
  assert.equal(portalAnn.style, 'celestial_sakura');
});

test('3. Exclusive VIP gift broadcasts sender, receiver & room title across ALL live rooms (zero coin for testqua)', async () => {
  const djA = await server.devLogin(uniqueEmail('dj_room_a'), { displayName: 'DJ Sapa' });
  const djB = await server.devLogin(uniqueEmail('dj_room_b'), { displayName: 'DJ Đà Lạt' });
  const listenerInB = await server.devLogin(uniqueEmail('listener_b'), { displayName: 'Thính Giả B' });
  const vfxLogin = await loginUser('testqua', TESTQUA_PW);

  const roomARes = await server.api('POST', '/api/v1/rooms', {
    token: djA.accessToken,
    body: { title: 'Đêm Lửa Trại Tây Bắc', topic: 'Âm nhạc' },
  });
  expectOk(roomARes);
  const roomA = roomARes.body as { id: string; title: string };

  const roomBRes = await server.api('POST', '/api/v1/rooms', {
    token: djB.accessToken,
    body: { title: 'Phòng Trà Đêm Khuya', topic: 'Tâm sự' },
  });
  expectOk(roomBRes);
  const roomB = roomBRes.body as { id: string };

  // Listener joins Room B (a completely different live room!)
  const { socket: sockB } = await connectSocket(listenerInB.accessToken);
  const snapB = waitEvent(sockB, 'room:snapshot', (p) => p?.room?.id === roomB.id);
  sockB.emit('room:join', { roomId: roomB.id });
  await snapB;

  const djBeforeRow = await server.runtime.db.one<{ diamonds: number }>(
    'SELECT diamonds FROM users WHERE id = ?',
    [djA.user.id],
  );
  const djDiamondsBefore = Number(djBeforeRow?.diamonds ?? 0);

  // testqua joins Room A and sends flagship VIP gift -> listener in Room B MUST receive app:global_vip_gift!
  await server.api('POST', `/api/v1/rooms/${roomA.id}/join`, { token: vfxLogin.accessToken });
  const vipGlobalPromise = waitEvent<any>(
    sockB,
    'app:global_vip_gift',
    (p) => p?.roomId === roomA.id && p?.giftCode === 'gift_campfire_meteor_vip',
  );

  const sendRes = await server.api('POST', `/api/v1/rooms/${roomA.id}/gifts`, {
    token: vfxLogin.accessToken,
    body: {
      giftCode: 'gift_campfire_meteor_vip',
      receiverId: djA.user.id,
      count: 1,
    },
  });
  expectOk(sendRes);

  const vipGlobal = await vipGlobalPromise;
  assert.equal(vipGlobal.roomId, roomA.id);
  assert.equal(vipGlobal.roomTitle, 'Đêm Lửa Trại Tây Bắc');
  assert.equal(vipGlobal.receiverName, 'DJ Sapa');
  assert.equal(vipGlobal.isVfxTest, true);
  assert.ok(String(vipGlobal.message).includes('DJ Sapa'));
  assert.ok(String(vipGlobal.message).includes('Đêm Lửa Trại Tây Bắc'));

  // Crucial economy invariant: testqua VFX gift MUST NOT mint real diamonds for DJ A!
  const djAfterRow = await server.runtime.db.one<{ diamonds: number }>(
    'SELECT diamonds FROM users WHERE id = ?',
    [djA.user.id],
  );
  assert.equal(Number(djAfterRow?.diamonds ?? 0), djDiamondsBefore);
});

test('4. Admin Portal exposes full user info including email while strictly hiding password_hash & supporting VIP update', async () => {
  const email = uniqueEmail('full_member_info');
  const member = await server.devLogin(email, {
    displayName: 'Thành Viên Đầy Đủ',
  });

  const portalToken = await portalLogin();
  const detailRes = await server.api('GET', `/api/v1/admin-portal/members/${member.user.id}`, {
    token: portalToken,
    headers: { 'x-forwarded-for': '198.51.100.42' },
  });
  expectOk(detailRes);
  const bodyStr = JSON.stringify(detailRes.body);
  const m = (detailRes.body as { member: Record<string, any> }).member;

  assert.equal(m.email, email);
  assert.equal(m.passwordHidden, true);
  // Strict zero-password-leakage assertion
  assert.equal('password' in m, false);
  assert.equal('password_hash' in m, false);
  assert.equal('passwordHash' in m, false);
  assert.equal('totp_secret' in m, false);
  assert.equal(bodyStr.includes('password_hash'), false);

  // Admin upgrades member to VIP 7 with audit reason
  const vipRes = await server.api('POST', `/api/v1/admin-portal/members/${member.user.id}/vip`, {
    token: portalToken,
    headers: { 'x-forwarded-for': '198.51.100.42' },
    body: { vipTier: 7, reason: 'Thưởng sự kiện khai trương DNK Radio' },
  });
  expectOk(vipRes);
  assert.equal((vipRes.body as { vipTier: number }).vipTier, 7);

  // Verify SHA-256 audit chain integrity across all portal actions
  const logsRes = await server.api('GET', '/api/v1/admin-portal/audit-logs', {
    token: portalToken,
    headers: { 'x-forwarded-for': '198.51.100.42' },
  });
  expectOk(logsRes);
  const check = await verifyAuditHashChain((logsRes.body as { items: any[] }).items);
  assert.equal(check.valid, true);
  assert.ok(check.checked >= 2);
});

test('5. E2EE Key Registry + Zero-Knowledge Encrypted DM Storage + 403 Non-Participant Isolation', async () => {
  const alice = await server.devLogin(uniqueEmail('e2ee_alice'), { displayName: 'Alice' });
  const bob = await server.devLogin(uniqueEmail('e2ee_bob'), { displayName: 'Bob' });
  const eve = await server.devLogin(uniqueEmail('e2ee_eve'), { displayName: 'Eve Attacker' });

  const alicePub = randomBytes(32).toString('base64');
  const bobPub = randomBytes(32).toString('base64');

  // Reject invalid public key byte length
  const badKey = await server.api('PUT', '/api/v1/e2ee/keys', {
    token: alice.accessToken,
    body: { publicKey: randomBytes(16).toString('base64') },
  });
  assert.equal(badKey.status, 400);

  // Register valid 32-byte X25519 keys for Alice & Bob
  const regAlice = await server.api('PUT', '/api/v1/e2ee/keys', {
    token: alice.accessToken,
    body: { publicKey: alicePub, algorithm: 'x25519-chacha20poly1305-v1' },
  });
  expectOk(regAlice);
  assert.equal((regAlice.body as { key: { publicKey: string } }).key.publicKey, alicePub);

  const regBob = await server.api('PUT', '/api/v1/e2ee/keys', {
    token: bob.accessToken,
    body: { publicKey: bobPub, algorithm: 'x25519-chacha20poly1305-v1' },
  });
  expectOk(regBob);

  // Alice fetches Bob's public key
  const fetchBob = await server.api('GET', `/api/v1/e2ee/keys/${bob.user.id}`, {
    token: alice.accessToken,
  });
  expectOk(fetchBob);
  assert.equal((fetchBob.body as { key: { publicKey: string } }).key.publicKey, bobPub);

  // Create 1:1 conversation between Alice & Bob
  const convRes = await server.api('POST', '/api/v1/conversations', {
    token: alice.accessToken,
    body: { userId: bob.user.id },
  });
  expectOk(convRes);
  const convId = (convRes.body as { conversation: { id: string } }).conversation.id;

  // Send encrypted DM (even passing a stray `text` field — backend MUST strip plaintext!)
  const fakeCipher = randomBytes(48).toString('base64');
  const fakeNonce = randomBytes(12).toString('base64');
  const sendEnc = await server.api('POST', `/api/v1/conversations/${convId}/messages`, {
    token: alice.accessToken,
    body: {
      type: 'text',
      text: 'PLAINTEXT_MUST_NEVER_BE_STORED',
      isEncrypted: true,
      encryptionAlgo: 'x25519-chacha20poly1305-v1',
      ciphertext: fakeCipher,
      nonce: fakeNonce,
      senderPublicKey: alicePub,
      keyVersion: 1,
    },
  });
  expectOk(sendEnc);
  const msg = (sendEnc.body as { message: Record<string, any> }).message;
  assert.equal(msg.isEncrypted, true);
  assert.equal(msg.text, '');
  assert.equal(msg.ciphertext, fakeCipher);
  assert.equal(msg.nonce, fakeNonce);
  assert.equal(msg.senderPublicKey, alicePub);

  // Verify database row has ZERO plaintext!
  const dbRow = await server.runtime.db.one<{ text: string; ciphertext: string; is_encrypted: number }>(
    'SELECT text, ciphertext, is_encrypted FROM dm_messages WHERE id = ?',
    [msg.id],
  );
  assert.equal(dbRow?.is_encrypted, 1);
  assert.equal(dbRow?.text, '');
  assert.equal(dbRow?.ciphertext, fakeCipher);

  // Verify Bob's DM notification hides content (zero plaintext leakage!)
  const notifRow = await server.runtime.db.one<{ body: string }>(
    "SELECT body FROM notifications WHERE user_id = ? AND type = 'dm' ORDER BY created_at DESC LIMIT 1",
    [bob.user.id],
  );
  assert.equal(notifRow?.body, '🔒 Tin nhắn được mã hóa đầu cuối');

  // Verify Eve (non-participant) is strictly rejected with 403 FORBIDDEN on read & write
  const eveRead = await server.api('GET', `/api/v1/conversations/${convId}/messages`, {
    token: eve.accessToken,
  });
  expectError(eveRead, 403, 'FORBIDDEN');

  const eveWrite = await server.api('POST', `/api/v1/conversations/${convId}/messages`, {
    token: eve.accessToken,
    body: { type: 'text', text: 'Sneaking in' },
  });
  expectError(eveWrite, 403, 'FORBIDDEN');

  // Verify optimized batch listConversations returns Alice's conversation cleanly
  const inboxRes = await server.api('GET', '/api/v1/conversations', { token: alice.accessToken });
  expectOk(inboxRes);
  const inboxItems = (inboxRes.body as { items: Array<{ id: string; lastMessage: { isEncrypted: boolean } }> }).items;
  const foundConv = inboxItems.find((c) => c.id === convId);
  assert.ok(foundConv);
  assert.equal(foundConv.lastMessage.isEncrypted, true);

  // Attempting to downgrade an E2EE message via plaintext edit MUST be rejected (400)
  const downgradeEdit = await server.api('PATCH', `/api/v1/conversations/${convId}/messages/${msg.id}`, {
    token: alice.accessToken,
    body: { text: 'PLAINTEXT_DOWNGRADE_ATTEMPT' },
  });
  assert.equal(downgradeEdit.status, 400);
});

test('6. Admin-granted VIP 10 never pollutes paid leaderboard & never downgrades on subsequent recharge', async () => {
  const { awardVipRechargeDiamonds } = await import('../src/services/vip.ts');
  const portalToken = await portalLogin();
  const recipient = await server.devLogin(uniqueEmail('vip_admin_grant'), { displayName: 'Honored Guest' });
  const payer = await server.devLogin(uniqueEmail('vip_real_payer'), { displayName: 'Real Topup Fan' });

  await server.runtime.db.run(
    'UPDATE users SET vip_recharged_diamonds = 1500, vip_points = 1500, vip_tier = 6 WHERE id = ?',
    [payer.user.id],
  );

  const { socket: recipientSock } = await connectSocket(recipient.accessToken);
  const vipEventPromise = waitEvent<any>(
    recipientSock,
    'vip:update',
    (p) => p?.userId === recipient.user.id && p?.tier === 10,
  );

  // Admin grants VIP 10 via Zero-Trust Portal
  const grantVip = await server.api('POST', `/api/v1/admin-portal/members/${recipient.user.id}/vip`, {
    token: portalToken,
    headers: { 'x-forwarded-for': '198.51.100.42' },
    body: { vipTier: 10, reason: 'Tặng VIP 10 danh dự sự kiện' },
  });
  expectOk(grantVip);

  const vipEvt = await vipEventPromise;
  assert.equal(vipEvt.tier, 10);
  assert.equal(vipEvt.upgraded, true);
  assert.equal(vipEvt.profile.lifetimeSpent, 0); // Must NOT be a Unix timestamp!

  // Recipient must NOT appear above real payers on the paid VIP leaderboard
  const lb = await server.api('GET', '/api/v1/vip/leaderboard?period=all', { token: payer.accessToken });
  expectOk(lb);
  const entries = (lb.body as { entries: Array<{ user: { id: string } }> }).entries;
  assert.ok(!entries.some((e) => e.user.id === recipient.user.id));

  // If recipient later recharges 10 diamonds, VIP 10 MUST NEVER downgrade to VIP 1!
  const transition = await awardVipRechargeDiamonds(server.runtime.db, recipient.user.id, 10, 'test_topup');
  assert.ok(transition);
  assert.equal(transition.tierAfter, 10);
  const row = await server.runtime.db.one<{ vip_tier: number }>(
    'SELECT vip_tier FROM users WHERE id = ?',
    [recipient.user.id],
  );
  assert.equal(Number(row?.vip_tier), 10);
});

test('7. Decree 147 Vietnam Phone OTP commits failed attempts & locks out after 5 wrong guesses (no rollback bypass)', async () => {
  const otpUser = await server.devLogin(uniqueEmail('decree147_otp_lock'), { displayName: 'OTP Lock User' });
  const reqRes = await server.api<{ challengeId: string; devCode: string }>(
    'POST',
    '/api/v1/v6/auth/phone-otp/request',
    {
      token: otpUser.accessToken,
      body: { phone: '0912345678' },
    },
  );
  expectOk(reqRes);
  const { challengeId, devCode } = reqRes.body;
  assert.ok(devCode && /^\d{6}$/.test(devCode));
  const wrongCode = devCode === '000000' ? '111111' : '000000';

  // Guesses 1..4 -> 400 (attempts persists across transactions!), Guess 5 -> 403 lockout
  for (let i = 1; i <= 4; i += 1) {
    const r = await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
      token: otpUser.accessToken,
      body: { challengeId, code: wrongCode },
    });
    assert.equal(r.status, 400, `Wrong guess #${i} must return 400`);
  }
  const fifth = await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
    token: otpUser.accessToken,
    body: { challengeId, code: wrongCode },
  });
  assert.equal(fifth.status, 403, '5th wrong OTP guess must lock out challenge');

  // Even presenting the REAL devCode after 5 failed attempts MUST be rejected with 403!
  const afterLock = await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
    token: otpUser.accessToken,
    body: { challengeId, code: devCode },
  });
  assert.equal(afterLock.status, 403, 'Locked OTP challenge must never accept subsequent guesses');
});

test('8. Concurrent Star Cashout double-reject refunds strictly once & concurrent audit logs keep unbroken SHA-256 chain', async () => {
  const portalToken = await portalLogin();
  const dj = await server.devLogin(uniqueEmail('dj_star_race'), { displayName: 'DJ Star Race' });

  // Verify Decree 147 phone OTP, complete KYC 18+ and seed 30,000 stars
  const djOtpReq = await server.api<{ challengeId: string; devCode: string }>(
    'POST',
    '/api/v1/v6/auth/phone-otp/request',
    {
      token: dj.accessToken,
      body: { phone: '0987654321' },
    },
  );
  expectOk(djOtpReq);
  expectOk(
    await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
      token: dj.accessToken,
      body: { challengeId: djOtpReq.body.challengeId, code: djOtpReq.body.devCode },
    }),
  );
  expectOk(
    await server.api('POST', '/api/v1/v6/wallet/kyc/submit', {
      token: dj.accessToken,
      body: { fullName: 'Nguyen Van Star', birthYear: 1995, citizenIdNumber: '012345678901' },
    }),
  );
  await server.runtime.db.run('UPDATE users SET stars = 30000 WHERE id = ?', [dj.user.id]);

  const coRes = await server.api<{ cashoutId: string; starsRemaining: number }>('POST', '/api/v1/v6/wallet/stars/cashout', {
    token: dj.accessToken,
    body: {
      starsToCashout: 20_000,
      bankCode: 'MB',
      bankAccountNumber: '030903030309',
      accountHolderName: 'NGUYEN VAN STAR',
      idempotencyKey: 'star-co-race-1',
    },
  });
  expectOk(coRes);
  assert.equal(coRes.body.starsRemaining, 10_000);

  // Fire two concurrent rejections on the exact same Star Cashout
  const [r1, r2] = await Promise.all([
    server.api('POST', `/api/v1/admin-portal/cashouts/${coRes.body.cashoutId}/review`, {
      token: portalToken,
      headers: { 'x-forwarded-for': '198.51.100.42' },
      body: { decision: 'rejected', reason: 'Concurrent star reject 1' },
    }),
    server.api('POST', `/api/v1/admin-portal/cashouts/${coRes.body.cashoutId}/review`, {
      token: portalToken,
      headers: { 'x-forwarded-for': '198.51.100.42' },
      body: { decision: 'rejected', reason: 'Concurrent star reject 2' },
    }),
  ]);
  assert.equal([r1, r2].filter((r) => r.status === 200).length, 1);
  assert.equal([r1, r2].filter((r) => r.status === 400).length, 1);

  const djRow = await server.runtime.db.one<{ stars: number }>('SELECT stars FROM users WHERE id = ?', [dj.user.id]);
  assert.equal(Number(djRow?.stars), 30_000, 'Stars must be refunded strictly once (10,000 + 20,000 = 30,000)');

  // Verify the entire admin_audit_logs SHA-256 chain (including liveExtras & portal broadcasts)
  // via BOTH server-side `/audit-logs/verify` AND client-side `verifyAuditHashChain`.
  const verifyRes = await server.api<{ ok: boolean; checkedCount: number }>(
    'GET',
    '/api/v1/admin-portal/audit-logs/verify',
    {
      token: portalToken,
      headers: { 'x-forwarded-for': '198.51.100.42' },
    },
  );
  expectOk(verifyRes);
  assert.equal(verifyRes.body.ok, true);
  assert.ok(verifyRes.body.checkedCount >= 3);

  const auditRes = await server.api<{ items: any[] }>(
    'GET',
    '/api/v1/admin-portal/audit-logs?limit=100',
    {
      token: portalToken,
      headers: { 'x-forwarded-for': '198.51.100.42' },
    },
  );
  expectOk(auditRes);
  const clientChain = await verifyAuditHashChain(auditRes.body.items);
  assert.equal(clientChain.valid, true);
  assert.ok(clientChain.checked >= 3);
});
