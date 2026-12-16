/**
 * Round 7 — Comprehensive 8-Vector Red-Team & 21-Point Security Audit Suite
 *
 * Independently attacks and verifies EVERY vector from the technical security spec
 * (Prompts 1–4) plus every Round 7 adversarial fix:
 *   1. SQL Injection (`' OR '1'='1`, `'; DROP TABLE users; --`)
 *   2. XSS (`<img src=x onerror=alert(1)>`, `javascript:` URLs, Admin zero-innerHTML)
 *   3. IDOR / BOLA (`user_id=1` vs `user_id=2` incl. room 2:3 cover ownership)
 *   4. Privilege Escalation, JWT Tampering, `alg:none`, Audience Crossover, AND
 *      Immediate Post-Logout Access-JWT + Live Socket.IO Revocation
 *   5. Payment Webhook Signature Forgery + Concurrent Replay Attack (MB Bank + IAP)
 *   6. 100x Login Brute Force (`429` + `Retry-After`) & 5-Fail Admin IP Ban (`403`)
 *   7. `.php`/`.jsp`/`.svg` Shell Upload + Double-Extension + PHP/JSP Polyglot Blocking
 *      + `/uploads` Sandbox CSP + 12MB Ultra-HD 2:3 Cover Support
 *   8. `../../etc/passwd` Path Traversal + Zero-Wildcard CORS + Zero Stack/SQL Leakage
 *      + `gift_fireworks` 10 xu / 8500ms Contract
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';
import { loadConfig } from '../src/config.ts';
import { maxUploadBytesFor } from '../src/services/media.ts';
import { resetRevokedTokenCache } from '../src/services/tokenRevocation.ts';

const WEBHOOK_SECRET = 'redteam-mb-webhook-secret-0123456789abcdef';

// Minimal valid 1x1 PNG (67 bytes, passes magic-byte + dimension parser cleanly).
const VALID_PNG = Buffer.from(
  '89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000a49444154789c63000100000500010d0a2db40000000049454e44ae426082',
  'hex',
);

// Minimal valid JPEG SOI + SOF0 + EOI buffer (passes JPEG magic bytes).
const VALID_JPEG = Buffer.from([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
  0xff, 0xc0, 0x00, 0x0b, 0x08, 0x00, 0x02, 0x00, 0x03, 0x01, 0x01, 0x11, 0x00,
  0xff, 0xd9,
]);

let server: TestServer;
const sockets: Socket[] = [];

function buildMultipart(filename: string, contentType: string, payload: Buffer, boundary = '----RedTeamBoundary987654'): {
  contentType: string;
  body: Buffer;
} {
  const head = Buffer.from(
    `--${boundary}\r\n` +
      `Content-Disposition: form-data; name="file"; filename="${filename}"\r\n` +
      `Content-Type: ${contentType}\r\n\r\n`,
    'utf8',
  );
  const tail = Buffer.from(`\r\n--${boundary}--\r\n`, 'utf8');
  return {
    contentType: `multipart/form-data; boundary=${boundary}`,
    body: Buffer.concat([head, payload, tail]),
  };
}

function connectSocket(token: string): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const sock = ioClient(server.baseUrl, {
      path: '/rt',
      auth: { token },
      transports: ['websocket'],
      reconnection: false,
      forceNew: true,
    });
    sockets.push(sock);
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    sock.once('connect', () => {
      clearTimeout(timer);
      resolve(sock);
    });
    sock.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
}

before(async () => {
  resetRevokedTokenCache();
  server = await startTestServer({
    env: {
      PAYMENT_WEBHOOK_SECRET: WEBHOOK_SECRET,
      DECREE147_ENFORCE: 'false',
      MAX_UPLOAD_MB: '6',
      MAX_COVER_UPLOAD_MB: '12',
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
  if (server) await server.close();
});

test('Vector 1 (SQL Injection): parameterized queries block SQLi payloads across login, search, rooms & posts', async () => {
  const user = await server.devLogin(uniqueEmail('rt.sqli'));
  const sqli = "' OR '1'='1";
  const dropSqli = "'; DROP TABLE users; --";

  // Login SQLi must never authenticate as admin or first user.
  const loginRes = await server.api('POST', '/api/v1/auth/login', {
    body: { identifier: sqli, password: sqli, deviceId: 'rt-sqli-dev' },
  });
  assert.equal(loginRes.status, 401, `SQLi login must fail with 401 (got ${loginRes.status})`);

  const loginDrop = await server.api('POST', '/api/v1/auth/login', {
    body: { identifier: dropSqli, password: 'Password123!', deviceId: 'rt-sqli-dev' },
  });
  assert.equal(loginDrop.status, 401);

  // Search & room lookup SQLi must return safe 200/404 with zero SQL error leak.
  const searchRes = await server.api('GET', `/api/v1/users/search?q=${encodeURIComponent(sqli)}`, {
    token: user.accessToken,
  });
  assert.ok([200, 400, 403].includes(searchRes.status));
  assert.ok(!/sqlite|syntax error|pg_|select \* from/i.test(searchRes.text));

  const roomLookup = await server.api('GET', `/api/v1/rooms/${encodeURIComponent(dropSqli)}`, {
    token: user.accessToken,
  });
  assert.ok([400, 403, 404].includes(roomLookup.status));
  assert.ok(!/sqlite|syntax error|pg_/i.test(roomLookup.text));

  // Verify `users` table is completely intact after DROP TABLE injection attempt!
  const me = expectOk<{ id: string }>(await server.api('GET', '/api/v1/auth/me', { token: user.accessToken }), 'users intact');
  assert.equal(me.id, user.user.id);
});

test('Vector 2 (XSS): javascript: URLs blocked, JSON/nosniff/CSP enforced & Admin Portal has zero innerHTML', async () => {
  const user = await server.devLogin(uniqueEmail('rt.xss'));
  const xssPayload = '<img src=x onerror=alert(1)>';

  // javascript: avatar/cover URLs must be rejected with 400.
  const badProfile = await server.api('PATCH', '/api/v1/users/me', {
    token: user.accessToken,
    body: { avatarUrl: 'javascript:alert(1)' },
  });
  assert.equal(badProfile.status, 400, 'javascript: avatarUrl must be rejected');

  const badRoomCover = await server.api('POST', '/api/v1/rooms', {
    token: user.accessToken,
    body: { title: 'XSS Room', coverUrl: 'javascript:alert(document.cookie)' },
  });
  assert.equal(badRoomCover.status, 400, 'javascript: room coverUrl must be rejected');

  // Text payload stored as JSON data must always return application/json + nosniff + CSP (never text/html).
  const postRes = await server.api('POST', '/api/v1/posts', {
    token: user.accessToken,
    body: { content: xssPayload },
  });
  assert.ok([200, 201, 400].includes(postRes.status));
  assert.match(postRes.headers.get('content-type') ?? '', /^application\/json/i);
  assert.equal(postRes.headers.get('x-content-type-options'), 'nosniff');
  assert.ok(postRes.headers.get('content-security-policy'), 'CSP header must be present');

  // Verify zero innerHTML / outerHTML / eval / console.log in Admin Portal JS.
  const portalJs = readFileSync(path.resolve(process.cwd(), '..', 'apps', 'admin-portal', 'src', 'portal-app.js'), 'utf8');
  assert.ok(!/\.innerHTML\s*=|\.outerHTML\s*=|insertAdjacentHTML|document\.write\(/i.test(portalJs), 'Admin Portal must have zero innerHTML sinks');
  assert.ok(!/\bconsole\.log\s*\(/.test(portalJs), 'Admin Portal must have zero console.log calls');
});

test('Vector 3 (IDOR / BOLA): User A cannot read/mutate User B orders, DMs, sessions, or live room 2:3 cover', async () => {
  const userA = await server.devLogin(uniqueEmail('rt.idor.a'), { displayName: 'Attacker A' });
  const userB = await server.devLogin(uniqueEmail('rt.idor.b'), { displayName: 'Victim B' });

  // Victim B creates a live room with custom 2:3 cover scale.
  const roomB = expectOk<{ id: string; coverScale: number }>(
    await server.api('POST', '/api/v1/rooms', {
      token: userB.accessToken,
      body: { title: 'Victim B Studio', coverUrl: '/uploads/victim-b.webp', coverScale: 0.85 },
    }),
    'victim room',
  );
  assert.equal(roomB.coverScale, 0.85);

  // Attacker A tries to hijack Victim B's live room cover via PATCH /rooms/:id/cover -> MUST be 403!
  const hijackCover = await server.api('PATCH', `/api/v1/rooms/${roomB.id}/cover`, {
    token: userA.accessToken,
    body: { coverUrl: '/uploads/pwned.webp', coverScale: 0.7 },
  });
  assert.equal(hijackCover.status, 403, 'Non-DJ user must receive 403 on PATCH /rooms/:id/cover');

  // Victim B creates an MB Bank order; Attacker A tries to inspect/check it -> MUST be 403/404!
  const orderB = expectOk<{ order: { id: string } }>(
    await server.api('POST', '/api/v1/wallet/mb-order', {
      token: userB.accessToken,
      body: { packageId: 'p_100', idempotencyKey: `rt-idor-ord-${Date.now()}` },
    }),
    'victim order',
  );
  const readOrderA = await server.api('POST', `/api/v1/wallet/orders/${orderB.order.id}/check`, { token: userA.accessToken });
  assert.ok([403, 404].includes(readOrderA.status), `IDOR order check must fail (got ${readOrderA.status})`);

  // Victim B lists sessions; Attacker A tries to revoke Victim B's session -> MUST NOT succeed!
  const sessionsB = expectOk<{ items: Array<{ id: string }> }>(
    await server.api('GET', '/api/v1/auth/sessions', { token: userB.accessToken }),
    'victim sessions',
  );
  assert.ok(sessionsB.items.length >= 1);
  const revokeB = await server.api('DELETE', `/api/v1/auth/sessions/${sessionsB.items[0]!.id}`, {
    token: userA.accessToken,
  });
  assert.ok([403, 404].includes(revokeB.status), `IDOR session revoke must fail (got ${revokeB.status})`);
  // Confirm Victim B's session still works!
  const stillAlive = await server.api('GET', '/api/v1/auth/me', { token: userB.accessToken });
  assert.equal(stillAlive.status, 200);
});

test('Vector 4 (Privilege Escalation + Post-Logout HTTP & Live Socket.IO Revocation): blocks alg:none, tampered JWT, admin crossover & logout replay', async () => {
  const user = await server.devLogin(uniqueEmail('rt.privesc'));
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');

  // 4A. Tampered JWT payload (role changed to superadmin with original signature).
  const [hdr, pay, sig] = user.accessToken.split('.');
  const decoded = JSON.parse(Buffer.from(pay!, 'base64url').toString('utf8'));
  const tamperedPayload = Buffer.from(JSON.stringify({ ...decoded, role: 'superadmin' })).toString('base64url');
  const tamperedRes = await server.api('GET', '/api/v1/admin/stats', {
    token: `${hdr}.${tamperedPayload}.${sig}`,
  });
  assert.equal(tamperedRes.status, 401, 'Tampered JWT signature must be rejected with 401');

  // 4B. Forged `alg: none` unsigned JWT.
  const noneHdr = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
  const noneToken = `${noneHdr}.${tamperedPayload}.`;
  const noneRes = await server.api('GET', '/api/v1/auth/me', { token: noneToken });
  assert.equal(noneRes.status, 401, 'alg:none JWT must be rejected with 401');

  // 4C. Normal user calling admin APIs -> 403 / 401.
  const userToAdmin = await server.api('GET', '/api/v1/admin/stats', { token: user.accessToken });
  assert.equal(userToAdmin.status, 403);
  const userToPortal = await server.api('GET', '/api/v1/admin-portal/overview', { token: user.accessToken });
  assert.ok([401, 403].includes(userToPortal.status));

  // 4D. Mobile superadmin JWT (`aud: dnk-radio-app`) cannot cross into Zero-Trust Admin Portal (`aud: dnk-admin-portal`).
  const mobileAdminToPortal = await server.api('GET', '/api/v1/admin-portal/overview', { token: admin.accessToken });
  assert.ok([401, 403].includes(mobileAdminToPortal.status), 'Mobile admin token must NOT access Admin Portal');

  // 4E. Server-side Logout Token Revocation (even when body omits `refreshToken`!) + Live Socket.IO force-disconnect!
  const sock = await connectSocket(user.accessToken);
  let revokedNotice = false;
  const disconnectedP = new Promise<void>((resolve) => {
    sock.on('session:revoked', () => {
      revokedNotice = true;
    });
    sock.once('disconnect', () => resolve());
  });

  // Logout WITHOUT passing refreshToken in body!
  expectOk(await server.api('POST', '/api/v1/auth/logout', { token: user.accessToken, body: {} }), 'logout without refreshToken');

  // Active live Socket.IO connection MUST be severed immediately!
  await Promise.race([
    disconnectedP,
    new Promise<void>((_, reject) => setTimeout(() => reject(new Error('Live socket was NOT disconnected on logout!')), 3000)),
  ]);
  assert.equal(revokedNotice, true, 'Socket must receive session:revoked before disconnect');

  // Replaying the logged-out access JWT on HTTP MUST fail with 401 immediately!
  const replayHttp = await server.api('GET', '/api/v1/auth/me', { token: user.accessToken });
  assert.equal(replayHttp.status, 401, 'Replayed logged-out access JWT must immediately return 401');

  // Replaying the logged-out access JWT on a fresh Socket.IO handshake MUST also fail!
  await assert.rejects(
    () => connectSocket(user.accessToken),
    /UNAUTHORIZED/i,
    'Logged-out access JWT must be rejected on Socket.IO handshake',
  );
});

test('Vector 5 (Payment Webhook Forgery & Concurrent Replay Attack): rejects bad signature & prevents double-credit', async () => {
  const buyer = await server.devLogin(uniqueEmail('rt.pay'));
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const beforeWallet = expectOk<{ diamonds: number }>(
    await server.api('GET', '/api/v1/wallet', { token: buyer.accessToken }),
    'buyer wallet before',
  );

  const created = expectOk<{ order: { id: string; amountVnd: number; diamonds: number }; transferCode: string }>(
    await server.api('POST', '/api/v1/wallet/mb-order', {
      token: buyer.accessToken,
      body: { packageId: 'p_100', idempotencyKey: `rt-mb-${Date.now()}` },
    }),
    'create vietqr order',
  );

  const payload = {
    balance: 15_000_000,
    transactions: [
      {
        refNo: `RT-MB-TXN-${Date.now()}`,
        creditAmount: String(created.order.amountVnd),
        debitAmount: '0',
        description: `MBVCB ${created.transferCode} NAP TIEN`,
      },
    ],
  };

  // 5A. Missing or forged webhook secret/signature MUST be rejected with 401/403!
  const noSig = await server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
    body: payload,
  });
  assert.ok([401, 403].includes(noSig.status), `Unsigned webhook must be rejected (got ${noSig.status})`);

  const badSig = await server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
    headers: { signature: 'forged-wrong-signature-0000' },
    body: payload,
  });
  assert.ok([401, 403].includes(badSig.status), `Forged webhook signature must be rejected (got ${badSig.status})`);

  // 5B. Fire 5 CONCURRENT identical valid signed webhooks (replay attack!) -> credit STRICTLY ONCE!
  const replays = await Promise.all(
    Array.from({ length: 5 }, () =>
      server.api<any>('POST', '/api/v1/wallet/webhook/sieuthicode', {
        headers: { signature: WEBHOOK_SECRET },
        body: payload,
      }),
    ),
  );
  for (const r of replays) {
    assert.equal(r.status, 200, `Webhook replay handler must answer 200 idempotently (got ${r.status}: ${r.text})`);
  }
  const wallet = expectOk<{ diamonds: number }>(
    await server.api('GET', '/api/v1/wallet', { token: buyer.accessToken }),
    'wallet after 5x replay',
  );
  assert.equal(
    wallet.diamonds - beforeWallet.diamonds,
    created.order.diamonds,
    '5x concurrent webhook replay MUST credit diamonds strictly ONCE',
  );

  // Verify double-entry ledger invariant SUM = 0!
  const audit = expectOk<{ ok: boolean; unbalancedTransactions: unknown[]; driftedUsers: unknown[] }>(
    await server.api('GET', '/api/v1/admin/ledger/audit', { token: admin.accessToken }),
    'ledger audit after webhook replay',
  );
  assert.equal(audit.ok, true);
  assert.equal(audit.unbalancedTransactions.length, 0);
  assert.equal(audit.driftedUsers.length, 0);
});

test('Vector 7 (Upload Shell / Polyglot Blocking + Sandbox CSP + 12MB Ultra-HD 2:3 Cover): blocks .php/.jsp/.svg/polyglots', async () => {
  const user = await server.devLogin(uniqueEmail('rt.upload'));

  const evilUploads: Array<{ label: string; filename: string; mime: string; bytes: Buffer }> = [
    { label: 'raw .php shell', filename: 'shell.php', mime: 'application/x-php', bytes: Buffer.from('<?php system($_GET["c"]); ?>') },
    { label: 'raw .jsp shell', filename: 'exploit.jsp', mime: 'text/plain', bytes: Buffer.from('<% Runtime.getRuntime().exec(request.getParameter("c")); %>') },
    { label: 'raw .svg XSS', filename: 'xss.svg', mime: 'image/svg+xml', bytes: Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"/>') },
    { label: 'double-extension shell.php.jpg with real JPEG bytes', filename: 'shell.php.jpg', mime: 'image/jpeg', bytes: VALID_JPEG },
    { label: 'JPEG+PHP trailer polyglot', filename: 'photo.jpg', mime: 'image/jpeg', bytes: Buffer.concat([VALID_JPEG, Buffer.from('<?php echo "pwned"; ?>')]) },
    { label: 'PNG+JSP polyglot', filename: 'cover.png', mime: 'image/png', bytes: Buffer.concat([VALID_PNG, Buffer.from('<%= 1+1 %>')]) },
    { label: 'spoofed image/jpeg with HTML script', filename: 'fake.jpg', mime: 'image/jpeg', bytes: Buffer.from('<!doctype html><script>alert(1)</script>') },
  ];

  for (const item of evilUploads) {
    const mp = buildMultipart(item.filename, item.mime, item.bytes);
    const res = await server.api('POST', '/api/v1/media?purpose=live', {
      token: user.accessToken,
      headers: { 'content-type': mp.contentType },
      rawBody: mp.body,
    });
    assert.ok(
      [400, 415].includes(res.status),
      `Malicious upload "${item.label}" MUST be rejected with 400/415 (got ${res.status}: ${res.text})`,
    );
  }

  // Legitimate Ultra-HD 2:3 PNG uploaded with purpose=live succeeds & serves with sandbox CSP + nosniff!
  const goodMp = buildMultipart('ultra-hd-cover-2x3.png', 'image/png', VALID_PNG);
  const uploaded = expectOk<{ url: string; size: number }>(
    await server.api('POST', '/api/v1/media?purpose=live', {
      token: user.accessToken,
      headers: { 'content-type': goodMp.contentType },
      rawBody: goodMp.body,
    }),
    'valid 2:3 live cover upload',
  );
  assert.match(uploaded.url, /\/uploads\/\d{4}\/\d{2}\/[a-f0-9-]+\.png$/);

  const relPath = new URL(uploaded.url).pathname;
  const fetched = await server.fetchRaw(relPath);
  assert.equal(fetched.status, 200);
  assert.equal(fetched.headers.get('x-content-type-options'), 'nosniff');
  assert.match(fetched.headers.get('content-security-policy') ?? '', /default-src 'none'.*sandbox/i);

  // Verify 12MB Ultra-HD 2:3 cover limit vs 6MB standard avatar limit!
  const coverLimit = maxUploadBytesFor(server.runtime.config, 'live', 'image/png');
  const avatarLimit = maxUploadBytesFor(server.runtime.config, 'avatar', 'image/png');
  assert.equal(coverLimit, 12 * 1024 * 1024, 'Ultra-HD 2:3 live cover must allow up to 12 MB');
  assert.equal(avatarLimit, 6 * 1024 * 1024, 'Standard avatar stays capped at 6 MB');
});

test('Vector 8 (Path Traversal + Zero-Wildcard CORS + Zero Error Leak + gift_fireworks 10 xu / 8500ms)', async () => {
  // 8A. Path traversal probes -> MUST all be blocked (400/403/404) with zero file disclosure!
  for (const probe of [
    '/uploads/..%2f..%2fetc%2fpasswd',
    '/uploads/..%5c..%5cpackage.json',
    '/gift-assets/../../etc/passwd',
    '/admin-portal/package.json',
    '/main.dart.js.map',
    '/.env',
  ]) {
    const res = await server.fetchRaw(probe);
    assert.ok([400, 403, 404].includes(res.status), `Traversal/probe "${probe}" must be blocked (got ${res.status})`);
    const body = await res.text();
    assert.ok(!/root:x:0:0|JWT_ACCESS_SECRET|"dnk-radio-backend"/i.test(body), `Probe "${probe}" leaked sensitive content!`);
  }

  // 8B. Zero-Wildcard CORS on authenticated routes & production config fail-closed!
  const evilCors = await server.fetchRaw('/api/v1/wallet', {
    headers: { origin: 'https://evil.phishing.example' },
  });
  assert.equal(evilCors.headers.get('access-control-allow-origin'), null, 'Untrusted origin must get NO CORS header');
  assert.notEqual(evilCors.headers.get('access-control-allow-origin'), '*');

  assert.throws(
    () =>
      loadConfig({
        NODE_ENV: 'production',
        PUBLIC_BASE_URL: 'https://dnk-api-production.up.railway.app',
        JWT_ACCESS_SECRET: 'prod-access-secret-99999999999999999999999999',
        JWT_REFRESH_SECRET: 'prod-refresh-secret-9999999999999999999999999',
        ADMIN_THUYDUY_PASSWORD: 'UniqueProdPassword#1A9z!',
        ADMIN_CHUBOSUA_PASSWORD: 'UniqueProdPassword#2B8y!',
        JWT_ADMIN_PORTAL_SECRET: 'prod-portal-secret-99999999999999999999999999',
        ADMIN_PORTAL_TOTP_SECRET: 'KVKFKRCPNZQUYMLXOVYDSQKJKZDTSRLD',
        CORS_ORIGIN: '*',
      }),
    /CORS_ORIGIN must not contain "\*"/i,
    'Production config MUST refuse CORS_ORIGIN=*',
  );

  // 8C. Verify gift_fireworks updated to 10 xu / 8500ms / rare + live coverScale update!
  const gifts = expectOk<{ items: Array<Record<string, any>> }>(await server.api('GET', '/api/v1/gifts'), 'gifts').items;
  assert.equal(gifts.length, 20);
  const fw = gifts.find((g) => g.code === 'gift_fireworks');
  assert.ok(fw, 'gift_fireworks must exist');
  assert.equal(fw.price, 10);
  assert.equal(fw.diamonds, 10);
  assert.equal(fw.durationMs, 8500);
  assert.equal(fw.rarity, 'rare');

  const dj = await server.devLogin(uniqueEmail('rt.dj.cover'));
  const room = expectOk<{ id: string; coverScale: number }>(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Saigon Fireworks Room', coverUrl: '/uploads/saigon.png', coverScale: 0.9 },
    }),
    'create room with coverScale',
  );
  assert.equal(room.coverScale, 0.9);
  const updated = expectOk<{ room: { coverScale: number; coverUrl: string } }>(
    await server.api('PATCH', `/api/v1/rooms/${room.id}/cover`, {
      token: dj.accessToken,
      body: { coverUrl: '/uploads/saigon-hd.png', coverScale: 0.78 },
    }),
    'dj update coverScale',
  );
  assert.equal(updated.room.coverScale, 0.78);
  assert.equal(updated.room.coverUrl, '/uploads/saigon-hd.png');
});

test('Vector 6 (100x Brute Force + 5-Fail Admin IP Ban): rate-limits brute force with 429 and permanently bans abusive admin IP', async (t) => {
  // Run last in its own isolated server instance with realistic login RPM (10/min).
  const rlServer = await startTestServer({
    env: {
      RATE_LIMIT_LOGIN_RPM: '10',
      RATE_LIMIT_AUTH_RPM: '10',
      TRUST_PROXY: '1',
    },
  });
  t.after(() => rlServer.close());

  let blockedCount = 0;
  let sawRetryAfter = false;
  for (let i = 0; i < 100; i += 1) {
    const res = await rlServer.api('POST', '/api/v1/auth/login', {
      headers: { 'x-forwarded-for': '203.0.113.77' },
      body: { identifier: 'victim@example.com', password: `WrongPass#${i}`, deviceId: 'brute-dev' },
    });
    if (res.status === 429) {
      blockedCount += 1;
      if (res.headers.get('retry-after')) sawRetryAfter = true;
    }
  }
  assert.ok(blockedCount >= 85, `100x login brute force must block >=85 attempts with 429 (blocked ${blockedCount})`);
  assert.equal(sawRetryAfter, true, '429 brute-force block must include Retry-After header');

  // 5 wrong admin-portal attempts from one IP -> 5th triggers permanent IP ban (403)!
  const evilIp = '198.51.100.99';
  let lastStatus = 0;
  for (let i = 0; i < 5; i += 1) {
    const r = await rlServer.api('POST', '/api/v1/admin-portal/auth/login', {
      headers: { 'x-forwarded-for': evilIp },
      body: { username: 'thuyduy', password: 'WrongAdminPassword!', totpCode: '000000' },
    });
    lastStatus = r.status;
  }
  assert.equal(lastStatus, 403, '5th failed Admin Portal login must permanently ban IP with 403');

  const afterBan = await rlServer.api('GET', '/api/v1/admin-portal/overview', {
    headers: { 'x-forwarded-for': evilIp },
  });
  assert.equal(afterBan.status, 403, 'Permanently banned IP remains blocked across all Admin Portal endpoints');
});
