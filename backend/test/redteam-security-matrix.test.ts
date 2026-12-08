/**
 * 8-Vector Red-Team Security Verification Matrix (Prompt 4) + Regression Proofs
 * for Principal Security Audit Findings (Mission #37).
 *
 * Tests ALL 8 adversarial attack vectors end-to-end against a real hermetic
 * TestServer (never touching production):
 *   1. SQL Injection (`' OR '1'='1`, UNION/DROP)
 *   2. XSS (`<img src=x onerror=alert(1)>`, `javascript:` URLs, security headers)
 *   3. IDOR (DM, collections, sessions, followers-only / private-community / archived posts,
 *      close-friends Socket.IO story leak, private profile voice-tags & blocked pokes)
 *   4. Privilege Escalation (alg:none, tampered JWT, missing iss/aud JWT, admin endpoints,
 *      legacy admin diamond Financial Circuit Breaker, immediate logout JTI revocation +
 *      live Socket.IO disconnect on logout/ban, production CORS_ORIGIN=* fail-closed)
 *   5. Payment / IAP / Gift / Cashout Replay & Double-Spend Race Attack
 *   6. Brute-Force Login Lockout & Zero-Trust Admin Portal 5-Fail Permanent IP Ban
 *   7. Webshell Upload (`.php`, `.jsp`, `.svg`, PNG+PHP/HTML polyglot)
 *   8. Path Traversal (`../../etc/passwd`, `/.env`, `/.git/config`, `/key.pem`)
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { io as ioClient, type Socket } from 'socket.io-client';
import { loadConfig } from '../src/config.ts';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let admin: Session;
let alice: Session;
let bob: Session;
let charlie: Session;

function b64url(input: string): string {
  return Buffer.from(input, 'utf8').toString('base64url');
}

async function verifyPhoneOtp(session: Session, phone: string): Promise<void> {
  const reqRes = expectOk(
    await server.api('POST', '/api/v1/v6/auth/phone-otp/request', {
      token: session.accessToken,
      body: { phone },
    }),
    'otp request',
  );
  expectOk(
    await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
      token: session.accessToken,
      body: { challengeId: reqRes.challengeId, code: reqRes.devCode },
    }),
    'otp verify',
  );
}

async function connectSocket(token: string): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = ioClient(server.baseUrl, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token },
      reconnection: false,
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
}

before(async () => {
  server = await startTestServer({
    env: {
      ENABLE_DEV_IAP: 'true',
      OTP_DEV_MODE: 'true',
      RATE_LIMIT_WRITE_RPM: '1000',
    },
  });
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  alice = await server.devLogin(uniqueEmail('rt.alice'), { displayName: 'Alice RedTeam' });
  bob = await server.devLogin(uniqueEmail('rt.bob'), { displayName: 'Bob Attacker' });
  charlie = await server.devLogin(uniqueEmail('rt.charlie'), { displayName: 'Charlie Peer' });
});

after(async () => {
  await server.close();
});

// ===========================================================================
// VECTOR 1: SQL Injection (`' OR '1'='1`, `'; DROP TABLE users;--`)
// ===========================================================================
test('Vector 1 [SQL Injection]: login, search, hashtags, rooms & admin filter reject/neutralize SQLi', async () => {
  const sqliPayloads = [
    "' OR '1'='1",
    "thuyduy' OR '1'='1'--",
    "'; DROP TABLE users; --",
    "' UNION SELECT id, password_hash FROM users --",
  ];

  for (const payload of sqliPayloads) {
    const loginRes = await server.api('POST', '/api/v1/auth/login', {
      body: { username: payload, password: "' OR '1'='1" },
    });
    assert.ok(loginRes.status === 401 || loginRes.status === 400 || loginRes.status === 429, `SQLi login must fail: ${loginRes.status}`);
    assert.equal((loginRes.body as Record<string, unknown>)?.accessToken, undefined);
  }

  const searchRes = expectOk(
    await server.api('GET', `/api/v1/users/search?q=${encodeURIComponent("' OR '1'='1")}`, {
      token: bob.accessToken,
    }),
    'search sqli',
  );
  assert.equal((searchRes.items as unknown[]).length, 0);

  const roomsRes = expectOk(
    await server.api('GET', `/api/v1/rooms?q=${encodeURIComponent("'; DROP TABLE users;--")}`),
    'rooms sqli',
  );
  assert.ok(Array.isArray(roomsRes.items));

  const tagRes = await server.api('GET', `/api/v1/hashtags/${encodeURIComponent("' OR '1'='1")}/posts`, {
    token: bob.accessToken,
  });
  assert.ok(tagRes.status === 200 || tagRes.status === 400);

  const adminSearch = expectOk(
    await server.api('GET', `/api/v1/admin/users?q=${encodeURIComponent("' OR '1'='1")}`, {
      token: admin.accessToken,
    }),
    'admin sqli',
  );
  assert.equal((adminSearch.items as unknown[]).length, 0);

  // Confirm users table survived completely intact.
  const aliceMe = expectOk(await server.api('GET', '/api/v1/users/me', { token: alice.accessToken }), 'alice alive');
  assert.equal(aliceMe.id, alice.user.id);
});

// ===========================================================================
// VECTOR 2: XSS (`<img src=x onerror=alert(1)>`, `javascript:` URLs, CSP)
// ===========================================================================
test('Vector 2 [XSS]: security headers enforced and javascript:/data: URLs rejected across media fields', async () => {
  const xssPayload = '<img src=x onerror=alert(1)><script>alert(1)</script>';
  const postRes = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: xssPayload },
    }),
    'create xss text post',
  );
  assert.equal(typeof postRes.id, 'string');

  const rawGet = await server.fetchRaw(`/api/v1/posts/${postRes.id}`, {
    headers: { authorization: `Bearer ${alice.accessToken}` },
  });
  assert.equal(rawGet.status, 200);
  assert.match(rawGet.headers.get('content-type') ?? '', /^application\/json/i);
  assert.equal(rawGet.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(rawGet.headers.get('x-frame-options'), 'DENY');
  assert.ok(rawGet.headers.get('content-security-policy'), 'CSP header must be present');

  // Dangerous URI schemes MUST be rejected across every media input.
  for (const badUrl of ['javascript:alert(1)', 'data:text/html,<script>alert(1)</script>', 'vbscript:msgbox(1)']) {
    const p1 = await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'bad img', imageUrls: [badUrl] },
    });
    assert.equal(p1.status, 400, `post imageUrls must reject ${badUrl}`);

    const p2 = await server.api('POST', '/api/v1/stories', {
      token: alice.accessToken,
      body: { mediaUrl: badUrl },
    });
    assert.equal(p2.status, 400, `story mediaUrl must reject ${badUrl}`);

    const p3 = await server.api('POST', '/api/v1/v6/moments-24h', {
      token: alice.accessToken,
      body: { mediaUrl: badUrl },
    });
    assert.equal(p3.status, 400, `moment mediaUrl must reject ${badUrl}`);
  }
});

// ===========================================================================
// VECTOR 3: IDOR (Cross-user DM, Collections, Sessions, Posts, Stories, v6)
// ===========================================================================
test('Vector 3 [IDOR]: cross-user DMs, collections, sessions, private posts, stories & v6 profiles blocked', async () => {
  // 3A. Private 1:1 DM between Alice and Charlie — Bob CANNOT read or send.
  const convRes = expectOk(
    await server.api('POST', '/api/v1/conversations', {
      token: alice.accessToken,
      body: { userId: charlie.user.id },
    }),
    'alice-charlie conv',
  );
  const convId = convRes.conversation.id as string;
  expectOk(
    await server.api('POST', `/api/v1/conversations/${convId}/messages`, {
      token: alice.accessToken,
      body: { type: 'text', text: 'Top secret DM payload' },
    }),
    'send dm',
  );
  expectError(
    await server.api('GET', `/api/v1/conversations/${convId}/messages`, { token: bob.accessToken }),
    403,
    'FORBIDDEN',
    'bob read alice-charlie dm',
  );
  expectError(
    await server.api('POST', `/api/v1/conversations/${convId}/messages`, {
      token: bob.accessToken,
      body: { type: 'text', text: 'spoofed' },
    }),
    403,
    'FORBIDDEN',
    'bob send alice-charlie dm',
  );

  // 3B. Saved Collection IDOR — Bob CANNOT read or delete Alice's collection.
  const colRes = expectOk(
    await server.api('POST', '/api/v1/saved/collections', {
      token: alice.accessToken,
      body: { name: 'Alice Private Shelf' },
    }),
    'alice collection',
  );
  const colId = colRes.collection.id as string;
  const bobReadCol = await server.api('GET', `/api/v1/saved/collections/${colId}`, { token: bob.accessToken });
  assert.ok(bobReadCol.status === 403 || bobReadCol.status === 404);
  const bobDelCol = await server.api('DELETE', `/api/v1/saved/collections/${colId}`, { token: bob.accessToken });
  assert.ok(bobDelCol.status === 403 || bobDelCol.status === 404);

  // 3C. Followers-only post with #secret_idor_tag + Poll — Bob (non-follower) CANNOT leak via ANY secondary route!
  const lockedPost = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: {
        content: 'Exclusive secret #secret_idor_tag',
        visibility: 'followers',
        poll: { question: 'Secret poll?', options: ['Alpha', 'Beta'] },
      },
    }),
    'create followers-only post',
  );
  const lockedId = lockedPost.id as string;
  const pollOptId = lockedPost.poll.options[0].id as string;

  // Alice adds a comment on her own followers-only post
  const lockedComment = expectOk(
    await server.api('POST', `/api/v1/posts/${lockedId}/comments`, {
      token: alice.accessToken,
      body: { content: 'Secret comment' },
    }),
    'alice comment on locked post',
  );

  // Direct detail, comments, save, collection add, reaction, poll vote, repost, share, comment-like MUST fail 403.
  expectError(await server.api('GET', `/api/v1/posts/${lockedId}`, { token: bob.accessToken }), 403, 'FORBIDDEN', 'bob get locked post');
  expectError(await server.api('GET', `/api/v1/posts/${lockedId}/comments`, { token: bob.accessToken }), 403, 'FORBIDDEN', 'bob list comments');
  expectError(await server.api('POST', `/api/v1/posts/${lockedId}/save`, { token: bob.accessToken }), 403, 'FORBIDDEN', 'bob save locked post');
  const bobCol = expectOk(
    await server.api('POST', '/api/v1/saved/collections', { token: bob.accessToken, body: { name: 'Bob Loot' } }),
    'bob col',
  );
  expectError(
    await server.api('POST', `/api/v1/saved/collections/${bobCol.collection.id}/items`, {
      token: bob.accessToken,
      body: { postId: lockedId },
    }),
    403,
    'FORBIDDEN',
    'bob add locked post to collection',
  );
  expectError(
    await server.api('POST', `/api/v1/social/posts/${lockedId}/reaction`, {
      token: bob.accessToken,
      body: { type: 'like' },
    }),
    403,
    'FORBIDDEN',
    'bob react locked post',
  );
  expectError(
    await server.api('POST', `/api/v1/social/posts/${lockedId}/poll/vote`, {
      token: bob.accessToken,
      body: { optionId: pollOptId },
    }),
    403,
    'FORBIDDEN',
    'bob vote locked poll',
  );
  expectError(
    await server.api('POST', `/api/v1/social/posts/${lockedId}/repost`, {
      token: bob.accessToken,
      body: {},
    }),
    403,
    'FORBIDDEN',
    'bob repost locked post',
  );
  expectError(
    await server.api('POST', `/api/v1/posts/${lockedId}/share`, {
      token: bob.accessToken,
      body: {},
    }),
    403,
    'FORBIDDEN',
    'bob share locked post',
  );
  expectError(
    await server.api('POST', `/api/v1/comments/${lockedComment.id}/like`, { token: bob.accessToken }),
    403,
    'FORBIDDEN',
    'bob like locked comment',
  );
  // Hashtag & trending discovery MUST NOT expose the followers-only post!
  const tagPosts = expectOk(
    await server.api('GET', '/api/v1/hashtags/secret_idor_tag/posts', { token: bob.accessToken }),
    'hashtag search',
  );
  assert.equal((tagPosts.items as unknown[]).length, 0, 'followers-only post MUST NOT leak via /hashtags/:tag/posts');

  // 3D. Private community post — non-member Bob CANNOT read via /posts/:id or /users/:alice/posts!
  const privComm = expectOk(
    await server.api('POST', '/api/v1/social/communities', {
      token: alice.accessToken,
      body: { name: 'Private Vault Club', isPublic: false },
    }),
    'create private community',
  );
  const privPost = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Inside private club only #clubvault', communityId: privComm.id },
    }),
    'create private community post',
  );
  expectError(
    await server.api('GET', `/api/v1/posts/${privPost.id}`, { token: bob.accessToken }),
    403,
    'FORBIDDEN',
    'bob read private community post',
  );
  const alicePostsForBob = expectOk(
    await server.api('GET', `/api/v1/users/${alice.user.id}/posts`, { token: bob.accessToken }),
    'alice profile posts',
  );
  assert.ok(
    !(alicePostsForBob.items as Array<{ id: string }>).some((p) => p.id === privPost.id),
    'private community post MUST NOT leak on author profile',
  );

  // 3E. Archived post — Bob CANNOT read or post comments on it.
  const archPost = expectOk(
    await server.api('POST', '/api/v1/posts', { token: alice.accessToken, body: { content: 'Soon archived' } }),
    'create arch post',
  );
  expectOk(await server.api('POST', `/api/v1/posts/${archPost.id}/archive`, { token: alice.accessToken }), 'archive post');
  expectError(await server.api('GET', `/api/v1/posts/${archPost.id}/comments`, { token: bob.accessToken }), 404, 'NOT_FOUND', 'bob comments on archived');
  expectError(
    await server.api('POST', `/api/v1/posts/${archPost.id}/comments`, {
      token: bob.accessToken,
      body: { content: 'sneak comment' },
    }),
    404,
    'NOT_FOUND',
    'bob create comment on archived',
  );

  // 3F. Close-friends-only story MUST NOT broadcast over Socket.IO to regular followers!
  expectOk(await server.api('POST', `/api/v1/users/${alice.user.id}/follow`, { token: bob.accessToken }), 'bob follow alice');
  const bobSock = await connectSocket(bob.accessToken);
  let leakedStory: unknown = null;
  bobSock.on('story:new', (evt) => {
    leakedStory = evt;
  });
  const cfStory = expectOk(
    await server.api('POST', '/api/v1/stories', {
      token: alice.accessToken,
      body: { mediaUrl: '/uploads/2026/12/cf-secret.jpg', caption: 'Close friends secret', closeFriendsOnly: true },
    }),
    'create close-friends story',
  );
  await new Promise((r) => setTimeout(r, 250));
  bobSock.disconnect();
  assert.equal(leakedStory, null, 'closeFriendsOnly story MUST NOT leak via Socket.IO story:new');
  expectError(await server.api('GET', `/api/v1/stories/${cfStory.story.id}`, { token: bob.accessToken }), 404, 'NOT_FOUND', 'bob get cf story');
  expectOk(await server.api('DELETE', `/api/v1/users/${alice.user.id}/follow`, { token: bob.accessToken }), 'bob unfollow alice');

  // 3G. Private profile voice-tags & blocked user poke-dj protection.
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', {
      token: alice.accessToken,
      body: { whoCanSeeProfile: 'followers' },
    }),
    'alice followers-only profile',
  );
  expectError(
    await server.api('GET', `/api/v1/v6/users/${alice.user.id}/voice-tags`, { token: bob.accessToken }),
    403,
    'PROFILE_PRIVATE',
    'bob voice tags on private profile',
  );
  expectOk(await server.api('POST', `/api/v1/blocks/${bob.user.id}`, { token: alice.accessToken }), 'alice blocks bob');
  expectError(
    await server.api('POST', `/api/v1/v6/users/${alice.user.id}/poke`, { token: bob.accessToken }),
    403,
    'FORBIDDEN',
    'blocked bob poke alice',
  );
  expectError(
    await server.api('POST', `/api/v1/v6/users/${alice.user.id}/voice-tags/vote`, {
      token: bob.accessToken,
      body: { voiceTag: 'am_ap' },
    }),
    403,
    'FORBIDDEN',
    'blocked bob vote voice tag',
  );
  expectOk(await server.api('DELETE', `/api/v1/blocks/${bob.user.id}`, { token: alice.accessToken }), 'alice unblocks bob');
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', {
      token: alice.accessToken,
      body: { whoCanSeeProfile: 'everyone' },
    }),
    'restore alice privacy',
  );
});

// ===========================================================================
// VECTOR 4: Privilege Escalation, JWT Attacks, Immediate Logout & Circuit Breaker
// ===========================================================================
test('Vector 4 [Privilege Escalation]: alg:none, tampered JWT, missing iss/aud, logout revocation & circuit breaker', async () => {
  // 4A. alg:none unsigned JWT -> 401
  const nowSec = Math.floor(Date.now() / 1000);
  const algNoneToken = `${b64url(JSON.stringify({ alg: 'none', typ: 'JWT' }))}.${b64url(
    JSON.stringify({ sub: admin.user.id, role: 'superadmin', type: 'access', iss: 'dnk-radio', aud: 'dnk-radio-app', iat: nowSec, exp: nowSec + 3600, jti: 'forged-none' }),
  )}.`;
  expectError(await server.api('GET', '/api/v1/admin/stats', { token: algNoneToken }), 401, 'UNAUTHORIZED', 'alg:none rejected');

  // 4B. Payload role tampering with original signature -> 401
  const parts = bob.accessToken.split('.');
  const claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')) as Record<string, unknown>;
  claims.role = 'superadmin';
  const tamperedToken = `${parts[0]}.${b64url(JSON.stringify(claims))}.${parts[2]}`;
  expectError(await server.api('GET', '/api/v1/admin/stats', { token: tamperedToken }), 401, 'UNAUTHORIZED', 'tampered jwt rejected');

  // 4C. Signed token MISSING iss/aud -> 401 (strict JWT validation)
  const hdr = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const noAudBody = b64url(JSON.stringify({ sub: bob.user.id, role: 'user', type: 'access', iat: nowSec, exp: nowSec + 3600, jti: 'no-aud' }));
  const noAudSig = createHmac('sha256', server.runtime.config.jwtAccessSecret).update(`${hdr}.${noAudBody}`).digest('base64url');
  expectError(await server.api('GET', '/api/v1/users/me', { token: `${hdr}.${noAudBody}.${noAudSig}` }), 401, 'UNAUTHORIZED', 'missing iss/aud rejected');

  // 4D. Normal user cannot call admin or superadmin or admin-portal routes
  expectError(await server.api('GET', '/api/v1/admin/stats', { token: bob.accessToken }), 403, 'NOT_ADMIN', 'user -> /admin/stats');
  expectError(
    await server.api('POST', `/api/v1/admin/users/${bob.user.id}/diamonds`, {
      token: bob.accessToken,
      body: { amount: 1000 },
    }),
    403,
    'NOT_ADMIN',
    'user -> /admin/diamonds',
  );
  const insightRes = await server.api('GET', '/api/v1/insights/hidden-notifications', { token: bob.accessToken });
  assert.equal(insightRes.status, 403, 'user -> /insights must be 403');
  const portalRes = await server.api('GET', '/api/v1/admin-portal/overview', { token: bob.accessToken });
  assert.ok(portalRes.status === 401 || portalRes.status === 403, 'mobile JWT rejected on admin-portal');

  // 4E. Immediate Server-Side Logout Revocation + Live Socket.IO Severing (even when refreshToken is omitted!)
  const tempUser = await server.devLogin(uniqueEmail('rt.logout'), { displayName: 'Logout Victim' });
  const liveSock = await connectSocket(tempUser.accessToken);
  const disconnectPromise = new Promise<void>((resolve) => {
    liveSock.once('disconnect', () => resolve());
  });
  expectOk(
    await server.api('POST', '/api/v1/auth/logout', {
      token: tempUser.accessToken,
      body: {}, // Intentionally omit refreshToken to verify JTI + sessionId revocation!
    }),
    'logout without refreshToken',
  );
  // Stolen access token MUST be rejected IMMEDIATELY on REST
  expectError(
    await server.api('GET', '/api/v1/users/me', { token: tempUser.accessToken }),
    401,
    'UNAUTHORIZED',
    'revoked access JWT immediately rejected after logout',
  );
  // Live Socket.IO connection MUST be disconnected immediately
  await Promise.race([
    disconnectPromise,
    new Promise((_, reject) => setTimeout(() => reject(new Error('socket was NOT disconnected on logout!')), 3000)),
  ]);

  // 4F. Legacy Admin Diamond Grant enforces the Financial Circuit Breaker (500k single / 2M 24h)
  expectError(
    await server.api('POST', `/api/v1/admin/users/${charlie.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: 600_000, note: 'over single cap' },
    }),
    403,
    'FORBIDDEN',
    'legacy admin >500k single grant blocked',
  );
  // Burst 5 concurrent grants of 500,000 -> at most 4 succeed (2,000,000 cap), >= 1 blocked 403!
  const burst = await Promise.all(
    Array.from({ length: 5 }, (_, i) =>
      server.api('POST', `/api/v1/admin/users/${charlie.user.id}/diamonds`, {
        token: admin.accessToken,
        body: { amount: 500_000, note: `burst #${i + 1}` },
      }),
    ),
  );
  const okCount = burst.filter((r) => r.status === 200).length;
  const blockedCount = burst.filter((r) => r.status === 403).length;
  assert.ok(okCount <= 4, `24h circuit breaker must allow <= 4 grants of 500k, got ${okCount}`);
  assert.ok(blockedCount >= 1, 'at least 1 burst grant past 2M must be rejected 403');

  // 4G. Production config fails closed when CORS_ORIGIN=*
  assert.throws(
    () =>
      loadConfig({
        NODE_ENV: 'production',
        DATABASE_URL: 'postgres://user:pass@localhost:5432/dnk',
        JWT_ACCESS_SECRET: 'a'.repeat(48),
        JWT_REFRESH_SECRET: 'b'.repeat(48),
        ADMIN_PORTAL_JWT_SECRET: 'c'.repeat(48),
        DATA_ENCRYPTION_KEY: 'd'.repeat(64),
        ADMIN_DEFAULT_PASSWORD: 'StrongProdPassword!2026',
        PUBLIC_BASE_URL: 'https://dnk-api-production.up.railway.app',
        CORS_ORIGIN: '*',
        ENABLE_DEMO_TOPUP: 'false',
        ENABLE_DEV_IAP: 'false',
        ENABLE_DEV_LOGIN: 'false',
        SERVE_ADMIN_PORTAL: 'false',
      }),
    /CORS_ORIGIN/,
    'production config MUST fail closed on wildcard CORS_ORIGIN=*',
  );
});

// ===========================================================================
// VECTOR 5: Payment / IAP / Gift / Cashout Replay & Double-Spend Race Attack
// ===========================================================================
test('Vector 5 [Replay & Race]: IAP replay, cross-user tx hijack, gift replay & concurrent cashout double-spend blocked', async () => {
  const buyer = await server.devLogin(uniqueEmail('rt.buyer'), { displayName: 'Buyer' });
  const dj = await server.devLogin(uniqueEmail('rt.dj'), { displayName: 'DJ Cashout' });
  await verifyPhoneOtp(buyer, '0912345671');
  await verifyPhoneOtp(dj, '0912345672');

  // 5A. IAP receipt replay -> credited ONCE; another user replaying same transactionId -> 409
  const txId = `iap-rt-${Date.now()}`;
  const iapKey = `iap-key-${Date.now()}`;
  const firstIap = expectOk(
    await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
      token: buyer.accessToken,
      body: {
        store: 'apple_app_store',
        productId: 'diamonds_135',
        transactionId: txId,
        idempotencyKey: iapKey,
        attestationToken: 'valid-attestation-token-1234',
      },
    }),
    'first iap',
  );
  assert.equal(firstIap.replayed, false);
  assert.equal(firstIap.diamondsBalance, 135);

  const replayIap = expectOk(
    await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
      token: buyer.accessToken,
      body: {
        store: 'apple_app_store',
        productId: 'diamonds_135',
        transactionId: txId,
        idempotencyKey: iapKey,
        attestationToken: 'valid-attestation-token-1234',
      },
    }),
    'replay iap',
  );
  assert.equal(replayIap.replayed, true);
  assert.equal(replayIap.diamondsBalance, 135, 'replayed IAP MUST NOT double-credit');

  expectError(
    await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
      token: bob.accessToken,
      body: {
        store: 'apple_app_store',
        productId: 'diamonds_135',
        transactionId: txId,
        idempotencyKey: `bob-steal-${Date.now()}`,
        attestationToken: 'valid-attestation-token-1234',
      },
    }),
    409,
    'CONFLICT',
    'cross-user IAP receipt replay blocked',
  );

  // 5B. Gift replay with identical idempotencyKey -> debited ONCE
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Replay Guard Room' } }),
    'create room',
  );
  const giftKey = `gift-rt-${Date.now()}`;
  const g1 = expectOk(
    await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
      token: buyer.accessToken,
      body: { roomId: room.id, receiverId: dj.user.id, giftCode: 'gift_flower', count: 5, idempotencyKey: giftKey },
    }),
    'first gift',
  );
  const g2 = expectOk(
    await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
      token: buyer.accessToken,
      body: { roomId: room.id, receiverId: dj.user.id, giftCode: 'gift_flower', count: 5, idempotencyKey: giftKey },
    }),
    'replay gift',
  );
  assert.equal(g2.replayed, true);
  assert.equal(g2.senderDiamondsAfter, g1.senderDiamondsAfter, 'replayed gift MUST NOT double-debit');

  // 5C. Concurrent star cashout double-spend race -> EXACTLY 1 succeeds, balance never negative
  expectOk(
    await server.api('POST', '/api/v1/v6/wallet/kyc/submit', {
      token: dj.accessToken,
      body: { fullName: 'Nguyen Van DJ', birthYear: 1995, citizenIdNumber: '079095001234' },
    }),
    'dj kyc',
  );
  await server.runtime.db.run('UPDATE users SET stars = 20000 WHERE id = ?', [dj.user.id]);
  const [c1, c2] = await Promise.all([
    server.api('POST', '/api/v1/v6/wallet/stars/cashout', {
      token: dj.accessToken,
      body: {
        starsToCashout: 20_000,
        bankCode: 'MB',
        bankAccountNumber: '09876543210',
        accountHolderName: 'NGUYEN VAN DJ',
        idempotencyKey: `co-race-1-${Date.now()}`,
      },
    }),
    server.api('POST', '/api/v1/v6/wallet/stars/cashout', {
      token: dj.accessToken,
      body: {
        starsToCashout: 20_000,
        bankCode: 'MB',
        bankAccountNumber: '09876543210',
        accountHolderName: 'NGUYEN VAN DJ',
        idempotencyKey: `co-race-2-${Date.now()}`,
      },
    }),
  ]);
  const statuses = [c1.status, c2.status].sort((a, b) => a - b);
  assert.ok(statuses[0] === 200 || statuses[0] === 201, `one cashout must succeed, got ${statuses}`);
  assert.equal(statuses[1], 402, `second concurrent cashout must fail 402, got ${statuses}`);
});

// ===========================================================================
// VECTOR 6: Brute-Force Login Lockout & Admin 5-Fail Permanent IP Ban
// ===========================================================================
test('Vector 6 [Brute Force]: rapid wrong logins trigger throttle & 5 wrong Admin Portal logins permanently ban IP', async () => {
  // 6A. Regular login brute-force lockout (dedicated isolated server with low login rpm)
  const bfServer = await startTestServer({
    env: { RATE_LIMIT_LOGIN_RPM: '6' },
  });
  try {
    let saw429 = false;
    for (let i = 0; i < 12; i += 1) {
      const r = await bfServer.api('POST', '/api/v1/auth/login', {
        body: { username: 'thuyduy', password: `WrongPassword!${i}` },
      });
      if (r.status === 429) {
        saw429 = true;
        break;
      }
    }
    assert.equal(saw429, true, 'brute-force login attempts MUST trigger 429 lockout');

    // 6B. Admin Portal 5-fail permanent IP ban firewall
    const staff = await bfServer.runtime.db.one<{ username: string; totp_secret: string }>(
      'SELECT username, totp_secret FROM staff_admins WHERE is_active = 1 LIMIT 1',
    );
    assert.ok(staff, 'seeded staff_admin must exist');
    let banned = false;
    for (let i = 0; i < 6; i += 1) {
      const r = await bfServer.api('POST', '/api/v1/admin-portal/auth/login', {
        body: { username: staff.username, password: 'WrongAdminPassword!', totpCode: '000000' },
      });
      if (r.status === 403 && (r.body as { error?: { code?: string } })?.error?.code === 'IP_PERMANENTLY_BANNED') {
        banned = true;
        break;
      }
    }
    assert.equal(banned, true, '5 failed admin portal logins MUST permanently ban IP');

    // Even with a valid TOTP code afterwards, the banned IP stays blocked 403!
    const validTotp = generateNodeTotp(staff.totp_secret);
    const afterBan = await bfServer.api('POST', '/api/v1/admin-portal/auth/login', {
      body: { username: staff.username, password: 'WrongOrValidPassword', totpCode: validTotp },
    });
    assert.equal(afterBan.status, 403);
    assert.equal((afterBan.body as { error?: { code?: string } })?.error?.code, 'IP_PERMANENTLY_BANNED');
  } finally {
    await bfServer.close();
  }
});

// ===========================================================================
// VECTOR 7: Webshell Upload (`.php`, `.jsp`, `.svg`, PNG+PHP/HTML Polyglot)
// ===========================================================================
test('Vector 7 [Webshell Upload]: .php, .jsp, .svg & image+script polyglots rejected', async () => {
  const pngHeader = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d]);
  const shells = [
    { name: 'php-raw', mime: 'image/png', buf: Buffer.from('<?php system($_GET["c"]); ?>', 'utf8') },
    { name: 'jsp-raw', mime: 'image/jpeg', buf: Buffer.from('<%@ page import="java.io.*" %><% Runtime.getRuntime(); %>', 'utf8') },
    { name: 'svg-xss', mime: 'image/svg+xml', buf: Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>', 'utf8') },
    { name: 'png-php-polyglot', mime: 'image/png', buf: Buffer.concat([pngHeader, Buffer.from('<?php echo "pwn"; ?>', 'utf8')]) },
    { name: 'png-html-polyglot', mime: 'image/png', buf: Buffer.concat([pngHeader, Buffer.from('<html><script>alert(1)</script></html>', 'utf8')]) },
  ];

  for (const s of shells) {
    const res = await server.api('POST', '/api/v1/media', {
      token: alice.accessToken,
      body: { dataBase64: s.buf.toString('base64'), mimeType: s.mime, purpose: 'post' },
    });
    assert.ok(
      res.status === 400 || res.status === 415,
      `${s.name} upload MUST be rejected with 400/415, got ${res.status}`,
    );
  }
});

// ===========================================================================
// VECTOR 8: Path Traversal (`../../etc/passwd`, `/.env`, `/.git/config`, `/key.pem`)
// ===========================================================================
test('Vector 8 [Path Traversal]: directory traversal & sensitive dotfile probes blocked', async () => {
  const probes = [
    '/uploads/../../etc/passwd',
    '/uploads/%2e%2e/%2e%2e/package.json',
    '/uploads/..%5c..%5cpackage.json',
    '/gift-assets/../../etc/passwd',
    '/.env',
    '/.git/config',
    '/server.key',
    '/backup.sql',
  ];

  for (const probe of probes) {
    const res = await server.fetchRaw(probe);
    assert.ok(
      res.status === 400 || res.status === 403 || res.status === 404,
      `probe ${probe} MUST be blocked (400/403/404), got ${res.status}`,
    );
    const body = await res.text();
    assert.ok(!body.includes('JWT_ACCESS_SECRET'), `probe ${probe} MUST NOT leak secrets`);
    assert.ok(!body.includes('root:x:0:0'), `probe ${probe} MUST NOT leak /etc/passwd`);
  }
});
