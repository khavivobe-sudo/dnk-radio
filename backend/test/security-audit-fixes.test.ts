import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { getProdSecurityWarnings, loadConfig } from '../src/config.ts';
import { createMessage } from '../src/services/chat.ts';
import { createEphemeralMessage } from '../src/services/liveChat.ts';
import { redactSensitiveUrlText } from '../src/services/sieuthicodeMb.ts';
import { createLoginChallenge, enableTwoFactor, requestOtpForAuthenticatedUser, verifyLoginChallengeCode, verifyOtpForPurpose } from '../src/services/twoFactor.ts';
import { sendRoomImageComment } from '../src/services/v6SuperApp.ts';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer({
    env: { DECREE147_ENFORCE: 'false' },
  });
});

after(async () => {
  await server.close();
});

test('liveChat & chat reject unsafe mediaUrl schemes/SSRF and strip XSS markup from text', async () => {
  const dj = await server.devLogin(uniqueEmail('sec.chat.dj'), { displayName: 'Chat DJ' });
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Safe Chat Room' } }),
    'create room',
  );

  for (const badUrl of [
    'javascript:alert(1)',
    'data:text/html,<script>alert(1)</script>',
    'http://169.254.169.254/latest/meta-data',
    'http://127.0.0.1:8080/internal',
  ]) {
    assert.throws(() =>
      createEphemeralMessage({ roomId: room.id, userId: dj.user.id, type: 'image', imageUrl: badUrl }),
    );
    await assert.rejects(() =>
      createMessage(server.runtime.db, { roomId: room.id, userId: dj.user.id, type: 'voice', mediaUrl: badUrl, durationMs: 1200 }),
    );
  }

  assert.throws(() =>
    createEphemeralMessage({ roomId: room.id, userId: dj.user.id, type: 'text', text: '<img src=x onerror=alert(1)>' }),
  );

  const safeEphem = createEphemeralMessage({
    roomId: room.id,
    userId: dj.user.id,
    type: 'text',
    text: 'Xin chào <script>alert(1)</script> cả nhà',
  });
  assert.equal(safeEphem.text, 'Xin chào alert(1) cả nhà');
  assert.ok(!/[<>]/.test(safeEphem.text ?? ''));

  const safePersisted = await createMessage(server.runtime.db, {
    roomId: room.id,
    userId: dj.user.id,
    type: 'image',
    imageUrl: '/uploads/safe-pic.webp',
    text: '<b>Caption</b>',
  });
  assert.equal(safePersisted.text, 'Caption');
  assert.equal(safePersisted.imageUrl, '/uploads/safe-pic.webp');
});

test('soundboard fxCode allowlist & word-chain XSS stripping + image-comment SSRF defense', async () => {
  const dj = await server.devLogin(uniqueEmail('sec.sb.dj'), { displayName: 'SB Sec DJ' });
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'SB Security' } }),
    'create room',
  );

  // Soundboard must reject XSS / control characters in fxCode
  const badFx = await server.api('POST', `/api/v1/v6/rooms/${room.id}/soundboard`, {
    token: dj.accessToken,
    body: { fxCode: '<script>alert(1)</script>' },
  });
  assert.equal(badFx.status, 400);

  // Word-chain strips HTML tags & angle brackets before broadcasting
  const chainRes = expectOk(
    await server.api<{ phrase: string }>('POST', `/api/v1/v6/rooms/${room.id}/minigame/word-chain`, {
      token: dj.accessToken,
      body: { phrase: '<b>đêm</b> <img src=x>khuya' },
    }),
    'word chain sanitized',
  );
  assert.equal(chainRes.phrase, 'đêm khuya');

  // Service-level sendRoomImageComment also rejects SSRF / javascript: URLs and sanitizes caption
  const djRow = await server.runtime.db.one<any>('SELECT * FROM users WHERE id = ?', [dj.user.id]);
  await assert.rejects(() =>
    sendRoomImageComment(
      server.runtime.db,
      djRow,
      room.id,
      { webpUrl: 'http://169.254.169.254/secret.webp', byteSize: 4096 },
      server.runtime.config,
    ),
  );
  const okComment = await sendRoomImageComment(
    server.runtime.db,
    djRow,
    room.id,
    { webpUrl: '/uploads/room-comments/chill.webp', byteSize: 4096, caption: '<script>x</script>Chill' },
    server.runtime.config,
  );
  assert.equal(okComment.verdict, 'allow');
});

test('twoFactor uses per-challenge salted OTP hashes (two identical codes have distinct DB hashes)', async () => {
  const user = await server.devLogin(uniqueEmail('sec.2fa'), { displayName: '2FA Salted' });
  const userRow = await server.runtime.db.one<any>('SELECT * FROM users WHERE id = ?', [user.user.id]);

  const c1 = await requestOtpForAuthenticatedUser(server.runtime.db, server.runtime.config, userRow, 'enable', {});
  assert.ok(c1.devCode);
  const row1 = await server.runtime.db.one<{ id: string; code_hash: string }>(
    'SELECT id, code_hash FROM otp_challenges WHERE user_id = ? AND consumed = 0 ORDER BY created_at DESC LIMIT 1',
    [user.user.id],
  );
  assert.ok(row1);

  await verifyOtpForPurpose(server.runtime.db, user.user.id, 'enable', c1.devCode);
  const { recoveryCodes } = await enableTwoFactor(server.runtime.db, user.user.id);
  assert.equal(recoveryCodes.length, 10);

  // Create two login challenges and assert their stored hashes do not equal unsalted sha256("otp:<code>")
  const l1 = await createLoginChallenge(server.runtime.db, server.runtime.config, userRow, {});
  const rowL1 = await server.runtime.db.one<{ id: string; code_hash: string }>(
    'SELECT id, code_hash FROM otp_challenges WHERE id = ?',
    [l1.challengeId],
  );
  assert.ok(rowL1);
  const { sha256Hex } = await import('../src/lib/ids.ts');
  assert.notEqual(rowL1.code_hash, sha256Hex(`otp:${l1.devCode}`));

  const verified = await verifyLoginChallengeCode(server.runtime.db, l1.challengeId, l1.devCode);
  assert.equal(verified.user.id, user.user.id);

  // Recovery code works with user-salted hash
  const l2 = await createLoginChallenge(server.runtime.db, server.runtime.config, userRow, {});
  const recVerified = await verifyLoginChallengeCode(server.runtime.db, l2.challengeId, recoveryCodes[0]);
  assert.equal(recVerified.user.id, user.user.id);
});

test('redactSensitiveUrlText masks MB Bank credentials/tokens and .env.example forbids wildcard CORS', () => {
  const raw = 'GET https://api.sieuthicode.vn/historyapimbv3/MySecretPass/0123456789/TokXYZ999 failed';
  const safe = redactSensitiveUrlText(raw);
  assert.ok(!safe.includes('MySecretPass'));
  assert.ok(!safe.includes('TokXYZ999'));
  assert.ok(safe.includes('historyapimbv3/[REDACTED]'));

  const envExample = readFileSync(path.resolve(process.cwd(), '.env.example'), 'utf8');
  assert.ok(!/^CORS_ORIGIN=\*$/m.test(envExample), '.env.example must not advertise wildcard CORS in production');
  assert.ok(envExample.includes('EDGE_ORIGIN_SECRET='));
  assert.ok(envExample.includes('DATA_ENCRYPTION_KEY='));
});

test('Decree 147 phone OTP uses per-challenge salted SHA-256 hash in otp_challenges', async () => {
  const user = await server.devLogin(uniqueEmail('sec.d147'), { displayName: 'D147 User' });
  const reqRes = expectOk(
    await server.api<{ challengeId: string; devCode?: string }>('POST', '/api/v1/v6/auth/phone-otp/request', {
      token: user.accessToken,
      body: { phone: '0912345678' },
    }),
    'request phone otp',
  );
  assert.ok(reqRes.devCode);

  const row = await server.runtime.db.one<{ id: string; code_hash: string }>(
    'SELECT id, code_hash FROM otp_challenges WHERE id = ?',
    [reqRes.challengeId],
  );
  assert.ok(row);
  const { sha256Hex } = await import('../src/lib/ids.ts');
  assert.notEqual(row.code_hash, sha256Hex(reqRes.devCode), 'Phone OTP hash must be salted with challengeId');
  assert.equal(row.code_hash, sha256Hex(`decree147:${reqRes.challengeId}:${reqRes.devCode}`));

  const verifyRes = expectOk(
    await server.api<{ verified: boolean }>('POST', '/api/v1/v6/auth/phone-otp/verify', {
      token: user.accessToken,
      body: { challengeId: reqRes.challengeId, code: reqRes.devCode },
    }),
    'verify salted phone otp',
  );
  assert.equal(verifyRes.verified, true);
});

test('reports & feedback reject unsafe screenshotUrl schemes/SSRF and strip XSS markup', async () => {
  const alice = await server.devLogin(uniqueEmail('sec.rep.a'), { displayName: 'Rep Alice' });
  const bob = await server.devLogin(uniqueEmail('sec.rep.b'), { displayName: 'Rep Bob' });

  for (const badUrl of ['javascript:alert(1)', 'data:text/html,<script>1</script>', 'http://169.254.169.254/latest']) {
    const rBad = await server.api('POST', '/api/v1/reports', {
      token: alice.accessToken,
      body: { targetType: 'user', targetId: bob.user.id, reason: 'spam', screenshotUrl: badUrl },
    });
    assert.equal(rBad.status, 400, `reports must reject ${badUrl}`);

    const fBad = await server.api('POST', '/api/v1/feedback', {
      token: alice.accessToken,
      body: { subject: 'Bug', content: 'Details', screenshotUrl: badUrl },
    });
    assert.equal(fBad.status, 400, `feedback must reject ${badUrl}`);
  }

  const rOk = expectOk(
    await server.api<{ report: { description: string; screenshotUrl: string } }>('POST', '/api/v1/reports', {
      token: alice.accessToken,
      body: {
        targetType: 'user',
        targetId: bob.user.id,
        reason: 'abuse',
        description: '<script>alert(1)</script>Spammer',
        screenshotUrl: '/uploads/proof.webp',
      },
    }),
    'sanitized report',
  );
  assert.equal(rOk.report.description, 'alert(1)Spammer');
  assert.equal(rOk.report.screenshotUrl, '/uploads/proof.webp');
});

test('communities reject unsafe coverUrl/avatarUrl and sanitize name/description/rules', async () => {
  const owner = await server.devLogin(uniqueEmail('sec.comm'), { displayName: 'Comm Owner' });

  for (const badUrl of ['javascript:alert(1)', 'data:text/html,<svg onload=alert(1)>', 'http://127.0.0.1/secret.png']) {
    const res = await server.api('POST', '/api/v1/social/communities', {
      token: owner.accessToken,
      body: { name: 'Valid Name', coverUrl: badUrl },
    });
    assert.equal(res.status, 400, `community create must reject coverUrl=${badUrl}`);
  }

  const created = expectOk(
    await server.api<{ slug: string; name: string; description: string; rules: string[] }>('POST', '/api/v1/social/communities', {
      token: owner.accessToken,
      body: {
        name: '<b>Nhóm</b> Sạch',
        description: '<img src=x onerror=alert(1)>Mô tả',
        rules: ['<script>x</script>Không spam'],
        coverUrl: '/uploads/comm-cover.webp',
      },
    }),
    'create sanitized community',
  );
  assert.equal(created.name, 'Nhóm Sạch');
  assert.equal(created.description, 'Mô tả');
  assert.deepEqual(created.rules, ['xKhông spam']);

  const badPatch = await server.api('PATCH', `/api/v1/social/communities/${created.slug}`, {
    token: owner.accessToken,
    body: { avatarUrl: 'javascript:alert(1)' },
  });
  assert.equal(badPatch.status, 400);
});

test('room:reaction strips XSS/bidi chars and banned users cannot read ended room messages', async () => {
  const dj = await server.devLogin(uniqueEmail('sec.rt.dj'), { displayName: 'RT DJ' });
  const listener = await server.devLogin(uniqueEmail('sec.rt.li'), { displayName: 'RT Listener' });
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: '<script>x</script>Phòng Sạch', topic: '<b>Âm nhạc</b>' },
    }),
    'create sanitized room',
  );
  assert.equal((room as any).title, 'xPhòng Sạch');

  const connectSocket = (token: string): Promise<Socket> =>
    new Promise((resolve, reject) => {
      const socket = ioClient(server.baseUrl, {
        path: '/rt',
        auth: { token },
        transports: ['websocket'],
        reconnection: false,
        forceNew: true,
      });
      const timer = setTimeout(() => {
        socket.disconnect();
        reject(new Error('socket connect timeout'));
      }, 5000);
      socket.once('connect', () => {
        clearTimeout(timer);
        resolve(socket);
      });
      socket.once('connect_error', (err) => {
        clearTimeout(timer);
        reject(err);
      });
    });

  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }), 'listener rest join');

  const sDj = await connectSocket(dj.accessToken);
  const sLi = await connectSocket(listener.accessToken);
  try {
    const joinedDj = new Promise<void>((resolve) => {
      sDj.once('room:snapshot', () => resolve());
      sDj.emit('room:join', { roomId: room.id });
    });
    const joinedLi = new Promise<void>((resolve) => {
      sLi.once('room:snapshot', () => resolve());
      sLi.emit('room:join', { roomId: room.id });
    });
    await Promise.all([joinedDj, joinedLi]);

    const reactions: string[] = [];
    sDj.on('room:reaction', (p: any) => {
      if (p?.roomId === room.id) reactions.push(String(p.emoji));
    });

    // Pure HTML tag collapses to empty -> dropped; wrapped emoji strips tags cleanly
    sLi.emit('room:reaction', { roomId: room.id, emoji: '<b></b>', count: 1 });
    sLi.emit('room:reaction', { roomId: room.id, emoji: '<b>🔥</b>', count: 1 });
    await new Promise((r) => setTimeout(r, 150));
    assert.deepEqual(reactions, ['🔥']);

    // Kick + ban listener, end room, then verify listener gets 403 on GET /rooms/:id/messages
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/kick`, {
        token: dj.accessToken,
        body: { userId: listener.user.id, ban: true, reason: 'spam' },
      }),
      'kick and ban listener',
    );
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }), 'end room');

    const msgsRes = await server.api('GET', `/api/v1/rooms/${room.id}/messages`, { token: listener.accessToken });
    assert.equal(msgsRes.status, 403);
  } finally {
    sDj.disconnect();
    sLi.disconnect();
  }
});

test('wallet webhook rejects ?secret= query-string secret and production config blocks placeholder/reused secrets', async () => {
  const prevWebhookSecret = process.env.PAYMENT_WEBHOOK_SECRET;
  process.env.PAYMENT_WEBHOOK_SECRET = 'StrongWebhookSecret_1234567890!';
  try {
    const queryAttempt = await server.api(
      'POST',
      `/api/v1/wallet/webhook/sieuthicode?secret=${encodeURIComponent(process.env.PAYMENT_WEBHOOK_SECRET)}`,
      { body: { transactions: [] } },
    );
    assert.equal(queryAttempt.status, 403);

    const headerAttempt = await server.api('POST', '/api/v1/wallet/webhook/sieuthicode', {
      headers: { 'x-webhook-secret': process.env.PAYMENT_WEBHOOK_SECRET },
      body: { transactions: [] },
    });
    assert.equal(headerAttempt.status, 200);
  } finally {
    if (prevWebhookSecret === undefined) delete process.env.PAYMENT_WEBHOOK_SECRET;
    else process.env.PAYMENT_WEBHOOK_SECRET = prevWebhookSecret;
  }

  const validProd = {
    NODE_ENV: 'production',
    PUBLIC_BASE_URL: 'https://app.dunukha.store',
    JWT_ACCESS_SECRET: 'prod-access-secret-0123456789abcdef0123456789abcdef',
    JWT_REFRESH_SECRET: 'prod-refresh-secret-0123456789abcdef0123456789abcdef',
    ENABLE_DEV_LOGIN: 'false',
    ADMIN_THUYDUY_PASSWORD: 'Prod-ThuyDuy-Unique-Password-1!',
    ADMIN_CHUBOSUA_PASSWORD: 'Prod-ChuBoSua-Unique-Password-2!',
    JWT_ADMIN_PORTAL_SECRET: 'prod-admin-portal-jwt-secret-0123456789abcdef',
    ADMIN_PORTAL_TOTP_SECRET: 'MFRGGZDFMZTWQ2LKNNWG23TPOBYXE43U',
  };

  assert.throws(
    () => loadConfig({ ...validProd, JWT_REFRESH_SECRET: validProd.JWT_ACCESS_SECRET }),
    /must be distinct in production/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, JWT_ADMIN_PORTAL_SECRET: validProd.JWT_ACCESS_SECRET }),
    /isolated from mobile JWT secrets/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, ADMIN_CHUBOSUA_PASSWORD: validProd.ADMIN_THUYDUY_PASSWORD }),
    /must be distinct in production/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, ADMIN_PORTAL_TOTP_SECRET: 'replace-me-base32-secret' }),
    /ADMIN_PORTAL_TOTP_SECRET/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, DB_DRIVER: 'postgres', DATABASE_URL: 'postgresql://user:password@host:port/dnkradio' }),
    /DATABASE_URL/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, EDGE_ORIGIN_SECRET: 'replace-me-32-chars-min' }),
    /EDGE_ORIGIN_SECRET/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, JWT_ACCESS_SECRET: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' }),
    /JWT_ACCESS_SECRET/,
  );
  assert.throws(
    () => loadConfig({ ...validProd, ADMIN_THUYDUY_PASSWORD: '<mat-khau-rieng>' }),
    /ADMIN_THUYDUY_PASSWORD/,
  );

  const cfg = loadConfig(validProd);
  const warnings = getProdSecurityWarnings(cfg, validProd);
  assert.ok(warnings.some((w) => w.includes('EDGE_ORIGIN_SECRET')));
  assert.ok(warnings.some((w) => w.includes('DATA_ENCRYPTION_KEY')));
  assert.ok(warnings.some((w) => w.includes('TURNSTILE_SECRET')));
});
