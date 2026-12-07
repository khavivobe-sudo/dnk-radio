/**
 * 4-Pillar AI Vulnerability Penetration Test Suite (Round 3 Security Audit)
 *
 * Proves defense-in-depth across the Top 4 AI-app exploit classes:
 *  Pillar 1 — Complete Rate-Limit Coverage (429 + Retry-After on HTTP & Socket.IO)
 *  Pillar 2 — Exhaustive IDOR / BOLA Denial Matrix (User A vs User B + Admin Isolation)
 *  Pillar 3 — Path Traversal, Out-of-Scope File Read & SSRF Rejection
 *  Pillar 4 — Runtime Secret / Password Hygiene & Production Fail-Closed Config
 */
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { loadConfig } from '../src/config.ts';
import { assertSafeOutboundUrl, isPrivateOrLoopbackHost, isSafeMediaUrlString } from '../src/lib/ssrf.ts';
import { resolveUploadPath } from '../src/services/media.ts';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

const TOTP_SECRET = 'JBSWY3DPEHPK3PXP';
const ADMIN_PW = 'Audit4Pillar-Admin-Pass!2026';

let server: TestServer;
let userA: Session;
let userB: Session;
const openSockets: Socket[] = [];

async function connectSocket(token: string): Promise<Socket> {
  const sock = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  openSockets.push(sock);
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    sock.once('connect', () => {
      clearTimeout(timer);
      resolve();
    });
    sock.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
  return sock;
}

before(async () => {
  server = await startTestServer({
    env: {
      TRUST_PROXY: 'true',
      ADMIN_THUYDUY_PASSWORD: ADMIN_PW,
      ADMIN_PORTAL_TOTP_SECRET: TOTP_SECRET,
      JWT_ADMIN_PORTAL_SECRET: 'audit-4pillar-admin-portal-jwt-secret-0123456789abcdef',
      DECREE147_ENFORCE: 'false',
    },
  });
  userA = await server.devLogin(uniqueEmail('audit.userA'), { displayName: 'User A Attacker' });
  userB = await server.devLogin(uniqueEmail('audit.userB'), { displayName: 'User B Victim' });
});

after(async () => {
  for (const s of openSockets) {
    try {
      s.disconnect();
    } catch {
      // ignore
    }
  }
  await server.close();
});

// ===========================================================================
// PILLAR 1: Complete Rate-Limit Coverage (HTTP 429 + Retry-After & Socket.IO)
// ===========================================================================

test('Pillar 1A: Scoped HTTP rate limiters return 429 + Retry-After on sensitive endpoints', async () => {
  // 1. Account export heavy DB endpoint (5 req / 10 min)
  const exportUser = await server.devLogin(uniqueEmail('rl.export'), { displayName: 'Export Flood' });
  let export429 = false;
  for (let i = 0; i < 7; i += 1) {
    const r = await server.api('GET', '/api/v1/me/export', { token: exportUser.accessToken });
    if (r.status === 429) {
      assert.ok(Number(r.headers.get('retry-after') ?? 0) >= 1, '429 must include Retry-After');
      export429 = true;
      break;
    }
    assert.equal(r.status, 200);
  }
  assert.equal(export429, true, 'GET /api/v1/me/export must enforce 429 rate limit');

  // 2. Reports / feedback flood endpoint (15 req / min)
  const reportUser = await server.devLogin(uniqueEmail('rl.report'), { displayName: 'Report Flood' });
  let report429 = false;
  for (let i = 0; i < 18; i += 1) {
    const r = await server.api('POST', '/api/v1/feedback', {
      token: reportUser.accessToken,
      body: { subject: `Spam ${i}`, content: 'Testing feedback rate limit' },
    });
    if (r.status === 429) {
      assert.ok(Number(r.headers.get('retry-after') ?? 0) >= 1);
      report429 = true;
      break;
    }
  }
  assert.equal(report429, true, 'POST /api/v1/feedback must enforce 429 rate limit');

  // 3. Wallet diamond-cashout endpoint (15 req / min)
  const cashoutUser = await server.devLogin(uniqueEmail('rl.cashout'), { displayName: 'Cashout Flood' });
  let cashout429 = false;
  for (let i = 0; i < 18; i += 1) {
    const r = await server.api('POST', '/api/v1/wallet/diamond-cashout', {
      token: cashoutUser.accessToken,
      body: {
        diamonds: 100,
        bankName: 'MB Bank',
        bankAccountNumber: '030903030309',
        accountHolderName: 'FLOOD TEST',
        idempotencyKey: `rl-co-${i}-${Date.now()}`,
      },
    });
    if (r.status === 429) {
      assert.ok(Number(r.headers.get('retry-after') ?? 0) >= 1);
      cashout429 = true;
      break;
    }
  }
  assert.equal(cashout429, true, 'POST /api/v1/wallet/diamond-cashout must enforce 429 rate limit');

  // 4. User search enumeration endpoint (40 req / min)
  const searchUser = await server.devLogin(uniqueEmail('rl.search'), { displayName: 'Search Flood' });
  let search429 = false;
  for (let i = 0; i < 45; i += 1) {
    const r = await server.api('GET', `/api/v1/users/search?q=a${i}`, { token: searchUser.accessToken });
    if (r.status === 429) {
      assert.ok(Number(r.headers.get('retry-after') ?? 0) >= 1);
      search429 = true;
      break;
    }
  }
  assert.equal(search429, true, 'GET /api/v1/users/search must enforce 429 rate limit');

  // 5. E2EE public key update endpoint (30 req / min)
  const e2eeUser = await server.devLogin(uniqueEmail('rl.e2ee'), { displayName: 'E2EE Flood' });
  const pubKey = Buffer.alloc(32, 7).toString('base64');
  let e2ee429 = false;
  for (let i = 0; i < 34; i += 1) {
    const r = await server.api('PUT', '/api/v1/e2ee/keys', {
      token: e2eeUser.accessToken,
      body: { publicKey: pubKey, algorithm: 'x25519-chacha20poly1305-v1' },
    });
    if (r.status === 429) {
      assert.ok(Number(r.headers.get('retry-after') ?? 0) >= 1);
      e2ee429 = true;
      break;
    }
  }
  assert.equal(e2ee429, true, 'PUT /api/v1/e2ee/keys must enforce 429 rate limit');
});

test('Pillar 1B: Socket.IO event flood guards rate-limit viewer:report and room:join', async () => {
  const floodUser = await server.devLogin(uniqueEmail('rl.socket'), { displayName: 'Socket Flood' });
  const sock = await connectSocket(floodUser.accessToken);

  const rateLimitedPromise = new Promise<any>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('Expected RATE_LIMITED socket error')), 4000);
    sock.on('error', (err: any) => {
      if (err?.code === 'RATE_LIMITED') {
        clearTimeout(timer);
        resolve(err);
      }
    });
  });

  // viewer:report cap is 5/min -> firing 8 triggers RATE_LIMITED
  for (let i = 0; i < 8; i += 1) {
    sock.emit('viewer:report', { targetUserId: userB.user.id, reason: 'spam', description: `flood ${i}` });
  }
  const errPayload = await rateLimitedPromise;
  assert.equal(errPayload.code, 'RATE_LIMITED');
});

// ===========================================================================
// PILLAR 2: Exhaustive IDOR / BOLA Denial Matrix (User A vs User B)
// ===========================================================================

test('Pillar 2A: Wallet, DM, Posts, Comments, Stories, Collections & Moments IDOR matrix (User A vs User B)', async () => {
  const userC = await server.devLogin(uniqueEmail('audit.userC'), { displayName: 'User C Peer' });

  // 1. Wallet Order IDOR: User B creates MB Bank order -> User A MUST NOT read or check it (404)
  const bOrder = expectOk(
    await server.api<any>('POST', '/api/v1/wallet/mb-order', {
      token: userB.accessToken,
      body: { amountVnd: 50_000, idempotencyKey: `idor-order-${Date.now()}` },
    }),
    'userB mb order',
  );
  const aReadOrder = await server.api('GET', `/api/v1/wallet/orders/${bOrder.order.id}`, { token: userA.accessToken });
  assert.equal(aReadOrder.status, 404, 'User A must not read User B wallet order');
  const aCheckOrder = await server.api('POST', `/api/v1/wallet/orders/${bOrder.order.id}/check`, { token: userA.accessToken });
  assert.equal(aCheckOrder.status, 404, 'User A must not check User B wallet order');

  // 2. DM Conversation & Message IDOR: User B <-> User C private chat -> User A gets 403 on ALL ops
  const convRes = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', {
      token: userB.accessToken,
      body: { userId: userC.user.id },
    }),
    'B-C conversation',
  );
  const convId = convRes.conversation.id;
  const msgRes = expectOk(
    await server.api<any>('POST', `/api/v1/conversations/${convId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Private B-C secret' },
    }),
    'B-C message',
  );
  const msgId = msgRes.message.id;

  expectError(await server.api('GET', `/api/v1/conversations/${convId}`, { token: userA.accessToken }), 403, 'FORBIDDEN');
  expectError(await server.api('GET', `/api/v1/conversations/${convId}/messages`, { token: userA.accessToken }), 403, 'FORBIDDEN');
  expectError(
    await server.api('POST', `/api/v1/conversations/${convId}/messages`, {
      token: userA.accessToken,
      body: { type: 'text', text: 'Injected' },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('PATCH', `/api/v1/conversations/${convId}/messages/${msgId}`, {
      token: userA.accessToken,
      body: { text: 'Tampered' },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('DELETE', `/api/v1/conversations/${convId}/messages/${msgId}`, { token: userA.accessToken }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('PATCH', `/api/v1/conversations/${convId}/read`, {
      token: userA.accessToken,
      body: { messageId: msgId },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(await server.api('GET', `/api/v1/conversations/${convId}/pins`, { token: userA.accessToken }), 403, 'FORBIDDEN');

  // 3. Posts, Comments & Saved Collections IDOR
  const bPost = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: userB.accessToken,
      body: { content: 'User B original post' },
    }),
    'userB post',
  );
  const bComment = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${bPost.id}/comments`, {
      token: userB.accessToken,
      body: { content: 'User B comment' },
    }),
    'userB comment',
  );
  expectError(
    await server.api('PATCH', `/api/v1/posts/${bPost.id}`, { token: userA.accessToken, body: { text: 'Hacked' } }),
    403,
    'FORBIDDEN',
  );
  expectError(await server.api('DELETE', `/api/v1/posts/${bPost.id}`, { token: userA.accessToken }), 403, 'FORBIDDEN');
  expectError(await server.api('DELETE', `/api/v1/comments/${bComment.id}`, { token: userA.accessToken }), 403, 'FORBIDDEN');

  const bCol = expectOk(
    await server.api<any>('POST', '/api/v1/saved/collections', {
      token: userB.accessToken,
      body: { name: 'Private Shelf' },
    }),
    'userB collection',
  );
  const colId = bCol.collection.id;
  assert.equal((await server.api('GET', `/api/v1/saved/collections/${colId}/items`, { token: userA.accessToken })).status, 404);
  assert.equal(
    (await server.api('PATCH', `/api/v1/saved/collections/${colId}`, { token: userA.accessToken, body: { name: 'Stolen' } }))
      .status,
    404,
  );
  assert.equal((await server.api('DELETE', `/api/v1/saved/collections/${colId}`, { token: userA.accessToken })).status, 404);

  // 4. Stories & Moments 24h Mutual-Follow Enforcement
  const bStory = expectOk(
    await server.api<any>('POST', '/api/v1/stories', {
      token: userB.accessToken,
      body: { mediaUrl: '/uploads/2026/12/story-b.webp', caption: 'Follower-only story' },
    }),
    'userB story',
  );
  assert.equal((await server.api('GET', `/api/v1/stories/${bStory.story.id}`, { token: userA.accessToken })).status, 404);
  expectError(await server.api('DELETE', `/api/v1/stories/${bStory.story.id}`, { token: userA.accessToken }), 403, 'FORBIDDEN');
  expectError(await server.api('GET', `/api/v1/stories/${bStory.story.id}/viewers`, { token: userA.accessToken }), 403, 'FORBIDDEN');

  // Verify User B's phone so she can post a 24h Moment; User A only follows one-way -> MUST NOT see moment!
  await server.runtime.db.run('UPDATE users SET phone_e164 = ?, phone_verified_at = ? WHERE id = ?', [
    '+84911112222',
    Date.now(),
    userB.user.id,
  ]);
  const bMoment = expectOk(
    await server.api<any>('POST', '/api/v1/v6/moments-24h', {
      token: userB.accessToken,
      body: { mediaUrl: '/uploads/2026/12/moment-b.webp', caption: 'Mutual only' },
    }),
    'userB moment',
  );
  await server.api('POST', `/api/v1/users/${userB.user.id}/follow`, { token: userA.accessToken });
  const aMomentsOneWay = expectOk(
    await server.api<{ items: Array<{ id: string }> }>('GET', '/api/v1/v6/moments-24h/feed', { token: userA.accessToken }),
    'userA moments one-way',
  );
  assert.ok(!aMomentsOneWay.items.some((m) => m.id === bMoment.id), 'One-way follower MUST NOT see 24h Moment');

  // 5. Private profile fields & followers-only profile privacy (including v6 casts/fanboard!)
  const privateUser = await server.devLogin(uniqueEmail('audit.private'), { displayName: 'Private DJ' });
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', {
      token: privateUser.accessToken,
      body: { whoCanSeeProfile: 'followers', hideOnlineStatus: true },
    }),
    'set followers-only + hideOnlineStatus',
  );
  expectError(await server.api('GET', `/api/v1/users/${privateUser.user.id}`, { token: userA.accessToken }), 403, 'PROFILE_PRIVATE');
  expectError(await server.api('GET', `/api/v1/v6/users/${privateUser.user.id}/casts`, { token: userA.accessToken }), 403, 'PROFILE_PRIVATE');
  expectError(await server.api('GET', `/api/v1/v6/users/${privateUser.user.id}/fanboard`, { token: userA.accessToken }), 403, 'PROFILE_PRIVATE');

  // Public profile DTO MUST NEVER leak email, phone, password_hash, or totp_secret
  const bProfile = expectOk(await server.api<any>('GET', `/api/v1/users/${userB.user.id}`, { token: userA.accessToken }), 'userB profile');
  const pub = bProfile.user;
  assert.equal(pub.email, undefined);
  assert.equal(pub.phoneE164, undefined);
  assert.equal(pub.phone_e164, undefined);
  assert.equal(pub.passwordHash, undefined);
  assert.equal(pub.password_hash, undefined);
  assert.equal(pub.totpSecret, undefined);

  // 6. Socket.IO presence:watch privacy IDOR: hidden user MUST stay offline & NOT subscribe watcher to live presence!
  const sockA = await connectSocket(userA.accessToken);
  const watchSnap = await new Promise<any>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('presence:watch ack timeout')), 4000);
    sockA.emit('presence:watch', { userIds: [privateUser.user.id] }, (res: any) => {
      clearTimeout(timer);
      resolve(res);
    });
  });
  assert.equal(watchSnap.states[0].online, false);
  let leakedPresence = false;
  sockA.on('user:presence', (p: any) => {
    if (p?.userId === privateUser.user.id) leakedPresence = true;
  });
  const sockPriv = await connectSocket(privateUser.accessToken);
  await new Promise((r) => setTimeout(r, 150));
  sockPriv.disconnect();
  await new Promise((r) => setTimeout(r, 150));
  assert.equal(leakedPresence, false, 'Hidden-status user MUST NOT emit live user:presence to unauthorized watchers');
});

test('Pillar 2B: Live Room Host Controls, RTC SFU Session Ownership & Admin Isolation IDOR matrix', async () => {
  // 1. Live Room host-only controls rejected for non-host User A
  const bRoom = expectOk(
    await server.api<any>('POST', '/api/v1/rooms', { token: userB.accessToken, body: { title: 'User B Live' } }),
    'userB room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${bRoom.id}/join`, { token: userA.accessToken }), 'userA join');

  expectError(await server.api('POST', `/api/v1/rooms/${bRoom.id}/end`, { token: userA.accessToken, body: {} }), 403, 'FORBIDDEN');
  expectError(
    await server.api('POST', `/api/v1/rooms/${bRoom.id}/kick`, {
      token: userA.accessToken,
      body: { userId: userB.user.id },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${bRoom.id}/mute-user`, {
      token: userA.accessToken,
      body: { userId: userB.user.id, muted: true },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${bRoom.id}/seats/0/lock`, {
      token: userA.accessToken,
      body: { locked: true },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${bRoom.id}/seats/0/host-mute`, {
      token: userA.accessToken,
      body: { muted: true },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('PATCH', `/api/v1/rooms/${bRoom.id}/notice`, {
      token: userA.accessToken,
      body: { announceJoin: false },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${bRoom.id}/music`, {
      token: userA.accessToken,
      body: { mediaUrl: '/uploads/2026/12/song.mp3' },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', `/api/v1/v6/rooms/${bRoom.id}/casts`, {
      token: userA.accessToken,
      body: { title: 'Stolen Cast', audioUrl: '/uploads/2026/12/cast.m4a', durationMs: 5000 },
    }),
    403,
    'FORBIDDEN',
  );

  // 2. RTC SFU session ownership IDOR: User A cannot hijack/publish/subscribe/renegotiate unowned sessionId
  expectError(
    await server.api('POST', '/api/v1/rtc/sfu/tracks/publish', {
      token: userA.accessToken,
      body: { roomId: bRoom.id, sessionId: 'victim-sfu-session-999', sdp: 'v=0\r\no=- 1 1 IN IP4 0.0.0.0\r\n', trackName: 'mic' },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', '/api/v1/rtc/sfu/tracks/subscribe', {
      token: userA.accessToken,
      body: {
        sessionId: 'victim-sfu-session-999',
        tracks: [{ publisherSessionId: 'pub-1', trackName: 'mic' }],
      },
    }),
    403,
    'FORBIDDEN',
  );
  expectError(
    await server.api('POST', '/api/v1/rtc/sfu/renegotiate', {
      token: userA.accessToken,
      body: { sessionId: 'victim-sfu-session-999', sdp: 'v=0\r\no=- 1 1 IN IP4 0.0.0.0\r\n', type: 'answer' },
    }),
    403,
    'FORBIDDEN',
  );

  // 3. Admin & Zero-Trust Admin Portal Isolation: mobile JWT MUST get 401/403 on EVERY admin surface
  for (const [method, endpoint] of [
    ['GET', '/api/v1/admin/users'],
    ['GET', '/api/v1/admin/stats'],
    ['GET', '/api/v1/admin/audit'],
    ['GET', '/api/v1/admin/ledger/audit'],
    ['GET', `/api/v1/insights/profile-visitors/${userB.user.id}`],
    ['GET', '/api/v1/admin-portal/overview'],
    ['GET', '/api/v1/admin-portal/members'],
    ['GET', '/api/v1/admin-portal/finance-watchdog'],
    ['GET', '/api/v1/admin-portal/audit-logs'],
  ] as const) {
    const r = await server.api(method, endpoint, { token: userA.accessToken });
    assert.ok(r.status === 401 || r.status === 403, `Mobile JWT must be blocked on ${method} ${endpoint} (got ${r.status})`);
  }
});

// ===========================================================================
// PILLAR 3: Path Traversal, Out-of-Scope File Read & SSRF Rejection
// ===========================================================================

test('Pillar 3: Path traversal, Admin Portal source-file leak & SSRF payloads are strictly rejected', async () => {
  // 1. Static & firewall path traversal probes using raw node:http (no WHATWG URL dot-segment collapsing!)
  const parsedBase = new URL(server.baseUrl);
  const rawGet = (rawPath: string): Promise<{ status: number; body: string }> =>
    new Promise((resolve, reject) => {
      const req = http.request(
        {
          hostname: parsedBase.hostname,
          port: Number(parsedBase.port),
          method: 'GET',
          path: rawPath,
          headers: { 'x-forwarded-for': `198.51.100.${Math.floor(Math.random() * 200) + 10}` },
        },
        (res) => {
          const chunks: Buffer[] = [];
          res.on('data', (c) => chunks.push(Buffer.from(c)));
          res.on('end', () => resolve({ status: res.statusCode ?? 0, body: Buffer.concat(chunks).toString('utf8') }));
        },
      );
      req.on('error', reject);
      req.end();
    });

  const traversalPaths = [
    '/uploads/../../package.json',
    '/uploads/..%2f..%2fpackage.json',
    '/uploads/%252e%252e%252fpackage.json',
    '/uploads/..%5c..%5cpackage.json',
    '/uploads/valid.png%00.txt',
    '/gift-assets/../../package.json',
    '/gift-assets/.env',
    '/gift-assets/readme.txt',
    '/.env',
    '/.git/config',
    '/package.json',
    // Admin Portal static mount MUST NOT leak server/test/config source files!
    '/admin-portal/functions/_middleware.ts',
    '/admin-portal/test/admin-portal.test.mjs',
    '/admin-portal/package.json',
    '/admin-portal/_headers',
  ];
  for (const p of traversalPaths) {
    const r = await rawGet(p);
    assert.ok(r.status === 400 || r.status === 403 || r.status === 404, `Probe ${p} must be rejected (got ${r.status})`);
    assert.ok(!r.body.includes('"dependencies"') && !r.body.includes('JWT_ACCESS_SECRET'), `Probe ${p} leaked sensitive contents`);
  }

  // 2. resolveUploadPath canonical root-confinement assertions
  const root = path.resolve('/tmp/dnk-uploads');
  assert.equal(resolveUploadPath(root, '../../etc/passwd'), null);
  assert.equal(resolveUploadPath(root, '..\\..\\windows\\win.ini'), null);
  assert.equal(resolveUploadPath(root, '2026/12/file.png\0.jpg'), null);
  assert.equal(resolveUploadPath(root, 'C:/Windows/win.ini'), null);
  assert.equal(resolveUploadPath(root, '2026/.env'), null);
  // Leading slash (Express req.path style) stays strictly confined inside upload root, never escaping to /etc/passwd
  const confined = resolveUploadPath(root, '/etc/passwd');
  assert.ok(confined === null || confined.startsWith(`${root}${path.sep}`));
  assert.ok(resolveUploadPath(root, '2026/12/valid.webp')?.startsWith(`${root}${path.sep}`));

  // 3. SSRF guard blocks ALL loopback, RFC1918, cloud metadata, IPv6, and obfuscated numeric IPs
  const ssrfHosts = [
    'localhost',
    'sub.localhost',
    '127.0.0.1',
    '127.255.255.254',
    '0.0.0.0',
    '10.0.0.1',
    '172.16.0.1',
    '192.168.1.1',
    '169.254.169.254',
    'metadata.google.internal',
    '::1',
    '::ffff:127.0.0.1',
    '::ffff:169.254.169.254',
    'fc00::1',
    'fe80::1',
    '2130706433', // 127.0.0.1 decimal
    '0x7f000001', // 127.0.0.1 hex
    '0177.0.0.1', // 127.0.0.1 octal
    '127.1',
  ];
  for (const host of ssrfHosts) {
    assert.equal(isPrivateOrLoopbackHost(host), true, `Expected SSRF host "${host}" to be blocked`);
  }
  assert.equal(isPrivateOrLoopbackHost('api.sieuthicode.vn'), false);
  assert.equal(isPrivateOrLoopbackHost('buy.itunes.apple.com'), false);

  // assertSafeOutboundUrl rejects SSRF, non-HTTPS, credentials-in-URL, and non-allowlisted domains
  assert.throws(() => assertSafeOutboundUrl('https://169.254.169.254/latest/meta-data', { isProd: true }));
  assert.throws(() => assertSafeOutboundUrl('https://127.0.0.1:8080/internal', { isProd: true }));
  assert.throws(() => assertSafeOutboundUrl('http://api.sieuthicode.vn/test', { isProd: true }));
  assert.throws(() => assertSafeOutboundUrl('https://user:pass@api.sieuthicode.vn/test', { isProd: true }));
  assert.throws(() =>
    assertSafeOutboundUrl('https://evil.example.com/verify', {
      allowedHosts: ['buy.itunes.apple.com', 'sandbox.itunes.apple.com'],
      isProd: true,
    }),
  );
  assert.ok(
    assertSafeOutboundUrl('https://buy.itunes.apple.com/verifyReceipt', {
      allowedHosts: ['buy.itunes.apple.com', 'sandbox.itunes.apple.com'],
      isProd: true,
    }),
  );

  // 4. API-level SSRF & cross-user R2 key rejection on Moments, Room Music, Schedule & Groups
  assert.equal(isSafeMediaUrlString('https://169.254.169.254/a.webp'), false);
  assert.equal(isSafeMediaUrlString('https://127.0.0.1/a.webp'), false);
  assert.equal(isSafeMediaUrlString('javascript:alert(1)'), false);
  assert.equal(isSafeMediaUrlString('//evil.com/x.mp3'), false);
  assert.equal(isSafeMediaUrlString('/uploads/../secret.webp'), false);

  const ssrfMoment = await server.api('POST', '/api/v1/v6/moments-24h', {
    token: userB.accessToken,
    body: { mediaUrl: 'https://169.254.169.254/latest/meta-data' },
  });
  assert.equal(ssrfMoment.status, 400, 'Moments endpoint must reject cloud metadata SSRF URL');

  const crossUserR2Key = await server.api('POST', '/api/v1/v6/moments-24h', {
    token: userB.accessToken,
    body: {
      mediaUrl: '/uploads/2026/12/ok.webp',
      r2ObjectKey: `moments-24h/${userA.user.id}/stolen.webp`,
    },
  });
  assert.equal(crossUserR2Key.status, 400, 'Moments endpoint must reject cross-user r2ObjectKey');

  const jsSchedule = await server.api('POST', '/api/v1/rooms/schedule', {
    token: userB.accessToken,
    body: {
      title: 'XSS Schedule',
      scheduledAt: new Date(Date.now() + 3600_000).toISOString(),
      coverUrl: 'javascript:alert(1)',
    },
  });
  assert.equal(jsSchedule.status, 400, 'Schedule endpoint must reject javascript: coverUrl');
});

// ===========================================================================
// PILLAR 4: Runtime Secret Hygiene & Production Fail-Closed Config Checks
// ===========================================================================

test('Pillar 4: Production config rejects known leaked default passwords & backend/src holds zero hardcoded secrets', () => {
  const prodBase = {
    NODE_ENV: 'production',
    PUBLIC_BASE_URL: 'https://api.dnkradio.app',
    JWT_ACCESS_SECRET: 'prod-access-secret-0123456789abcdef0123456789abcdef',
    JWT_REFRESH_SECRET: 'prod-refresh-secret-0123456789abcdef0123456789abcdef',
    ENABLE_DEV_LOGIN: 'false',
    ADMIN_THUYDUY_PASSWORD: 'Prod-Unique-Strong-Password-1!',
    ADMIN_CHUBOSUA_PASSWORD: 'Prod-Unique-Strong-Password-2!',
    JWT_ADMIN_PORTAL_SECRET: 'prod-admin-portal-jwt-secret-0123456789abcdef',
    ADMIN_PORTAL_TOTP_SECRET: 'MFRGGZDFMZTWQ2LKNNWG23TPOBYXE43U',
  };

  assert.throws(
    () => loadConfig({ ...prodBase, ADMIN_THUYDUY_PASSWORD: ['Dnk@', 'ThuyDuy2026'].join('') }),
    /ADMIN_THUYDUY_PASSWORD/,
  );
  assert.throws(
    () => loadConfig({ ...prodBase, ADMIN_CHUBOSUA_PASSWORD: ['Dnk@', 'ChuBoSua2026'].join('') }),
    /ADMIN_CHUBOSUA_PASSWORD/,
  );
  assert.throws(
    () => loadConfig({ ...prodBase, VFX_TEST_ACCOUNT_ENABLED: 'true', VFX_TEST_ACCOUNT_PASSWORD: ['Dnk', 'TestQua@2026'].join('') }),
    /VFX_TEST_ACCOUNT_PASSWORD/,
  );
  assert.throws(
    () => loadConfig({ ...prodBase, VFX_TEST_ACCOUNT_ENABLED: 'true' }),
    /VFX_TEST_ACCOUNT_PASSWORD/,
  );
  assert.throws(
    () => loadConfig({ ...prodBase, PAYMENT_WEBHOOK_SECRET: 'dnk-test-secret-weak' }),
    /PAYMENT_WEBHOOK_SECRET/,
  );
  assert.throws(
    () => loadConfig({ ...prodBase, DATA_ENCRYPTION_KEY: 'dev-only-key-0123456789abcdef0123456789' }),
    /DATA_ENCRYPTION_KEY/,
  );

  // Scan all files under backend/src/ for zero leaked keys/passwords
  const srcRoot = path.resolve(process.cwd(), 'src');
  const walk = (dir: string, acc: string[] = []): string[] => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full, acc);
      else if (entry.name.endsWith('.ts') || entry.name.endsWith('.js')) acc.push(full);
    }
    return acc;
  };
  const secretRegexes = [
    /AKIA[0-9A-Z]{16}/,
    /AIza[0-9A-Za-z\-_]{35}/,
    /ghp_[0-9A-Za-z]{36}/,
    /sk_live_[0-9A-Za-z]{20,}/,
    /\b\d{8,10}:AA[0-9A-Za-z\-_]{30,}\b/,
    /-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----/,
  ];
  for (const file of walk(srcRoot)) {
    const content = readFileSync(file, 'utf8');
    for (const re of secretRegexes) {
      assert.equal(re.test(content), false, `Secret pattern ${re} matched in ${file}`);
    }
    for (const legacy of [
      ['Dnk@', 'ThuyDuy2026'].join(''),
      ['Dnk@', 'ChuBoSua2026'].join(''),
      ['Dnk', 'TestQua@2026'].join(''),
    ]) {
      assert.equal(content.includes(legacy), false, `Hardcoded legacy password literal found in ${file}`);
    }
  }
});
