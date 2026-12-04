/** System + auth integration tests. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';
import { getFeatureFlags } from '../src/services/legal.ts';

let server: TestServer;
const ADMIN_PW = 'Dnk@ThuyDuy2026';

before(async () => {
  server = await startTestServer();
});

after(async () => {
  await server.close();
});

test('health returns ok, version, uptime and driver', async () => {
  const res = await server.api('GET', '/api/v1/health');
  const body = expectOk(res, 'health');
  assert.equal(body.ok, true);
  assert.equal(body.version, '1.0.0');
  assert.equal(body.db, 'sqlite');
  assert.equal(typeof body.uptimeSec, 'number');
});

test('time returns accurate epoch ms', async () => {
  const beforeMs = Date.now();
  const body = expectOk(await server.api('GET', '/api/v1/time'), 'time');
  assert.equal(typeof body.serverTimeMs, 'number');
  assert.ok(Math.abs(body.serverTimeMs - beforeMs) < 5000, 'server time must be close to real time');
});

test('config exposes the live gift catalogue', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/config'), 'config');
  assert.equal(body.minAppVersion, '1.0.0');
  assert.equal(body.features.webrtcMesh, true);
  assert.equal(body.features.livekit, false);
  // v5.1.0: six rendered clips + four client-rendered scenes (Hằng Nga, plus
  // the three painted gifts added with the PAG request). The count is asserted,
  // not a >= floor, because a gift silently disappearing from /config is exactly
  // the regression worth catching.
  assert.ok(Array.isArray(body.gifts), 'config must carry a gifts array');
  assert.equal(body.gifts.length, 34, 'config must expose all thirty-four gifts');
  assert.deepEqual(
    body.gifts.map((gift: any) => gift.code),
    // Price ascending across the 3-tier Virtual Gift Ladder (Small → Medium → Luxury).
    [
      'hoahong', 'timbay', 'bongbay_tinhyeu', 'hopnhan_nho',
      'aurora', 'canhdong', 'canhdong_gio', 'crystal', 'mua_saobang', 'ember',
      'hoiuc_muathu', 'phaohoa', 'halo', 'capdoi_tinhyeu', 'chuyendoita', 'solar',
      'phaohoa_ruc_ro', 'totinh_langman', 'hangngamua', 'thienduong_cotich', 'void',
      'sieuxe_neon', 'vutru_nganha', 'duthuyen_hoanggia', 'rong_anhsang', 'dnk_universe', 'hangnga',
      // v7.0.0 - three alpha vector gifts appended above the ladder.
      'tang_hoa', 'soi_trang', 'co_trang_mua',
      // v8.0.0
      'hoa_anh_dao', 'cau_vong_sao', 'phao_dang', 'den_long',
    ],
  );
  // Split by how the client is told to render it, not by a hardcoded code list:
  // a painted gift must say so (no tier URLs, `puppet` renderer) or the app
  // waits forever for a clip that does not exist; every other gift must carry
  // its tier URLs so the app can preload.
  const paintedGifts = body.gifts.filter((gift: any) => gift.painted === true);
  assert.equal(paintedGifts.length, 4, 'four gifts are client-rendered scenes');
  for (const gift of paintedGifts) {
    assert.equal(gift.renderer, 'puppet', `${gift.code} must not claim a video renderer`);
  }
  for (const gift of body.gifts.filter((gift: any) => gift.painted !== true)) {
    assert.equal(gift.renderer, 'video', `${gift.code}: config must mark it as a video gift`);
    assert.ok(gift.assetTiers?.high?.videoUrl, `${gift.code}: config must carry tier URLs so the app can preload`);
  }
  assert.equal(typeof body.legalDisclaimer, 'string');
  assert.ok(body.legalDisclaimer.length > 20);
});

test('config serves rollout switches separate from capabilities', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/config'), 'config');
  // `features` describes what the server can do; `featureFlags` is how the client
  // should behave. Mixing them would make a flag flip look like a capability
  // change to any client that reads `features`.
  assert.equal(typeof body.featureFlags, 'object');
  assert.equal(body.featureFlags.live_atmosphere, true);
  // Must mirror FeatureFlag.fallback in the Flutter app, or the same flag reads
  // differently before and after the first /config fetch.
  assert.equal(body.featureFlags.social_communities, true);
  // The client applies this map wholesale; a count mismatch means a flag exists
  // in one place and not the other.
  assert.equal(Object.keys(body.featureFlags).length, 10);
  assert.equal(typeof body.googleClientId, 'string');
});

test('a FLAG_ env var flips its switch without a build', async () => {
  // Tested through the service, not through HTTP: `/config` is cached
  // (`cacheRoute`), so a value changed while the server is running is by design
  // not visible until the restart that also clears the cache.
  process.env.FLAG_GIFT_VIDEO_TIERS = '0';
  try {
    const flags = getFeatureFlags();
    assert.equal(flags.gift_video_tiers, false);
    assert.equal(flags.live_reactions, true, 'an unrelated flag is untouched');
  } finally {
    delete process.env.FLAG_GIFT_VIDEO_TIERS;
  }
  // A garbage value must leave the documented default in place rather than
  // silently turning a feature off for everyone.
  process.env.FLAG_GIFT_VIDEO_TIERS = 'maybe';
  try {
    assert.equal(getFeatureFlags().gift_video_tiers, true);
  } finally {
    delete process.env.FLAG_GIFT_VIDEO_TIERS;
  }
});

test('legal disclaimer returns the exact client-supplied Vietnamese sections', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/legal/disclaimer'), 'disclaimer');
  assert.equal(body.title, 'TUYÊN BỐ MIỄN TRỪ TRÁCH NHIỆM CỦA DNK RADIO');
  assert.ok(Array.isArray(body.sections));
  assert.equal(body.sections.length, 4);
  assert.deepEqual(
    body.sections.map((section: any) => section.heading),
    ['Trách nhiệm Nội dung Người dùng (UGC)', 'Quy tắc Cộng đồng & Kiểm duyệt', 'Vật phẩm Ảo & Kim Cương', 'Gián đoạn Kỹ thuật'],
  );
  assert.ok(body.sections[0].body.startsWith('DNK Radio là nền tảng công nghệ cung cấp không gian truyền thanh trực tuyến'));
  assert.ok(body.sections[1].body.includes('Nghiêm cấm tuyệt đối việc phát tán nội dung vi phạm pháp luật'));
  assert.ok(body.sections[2].body.includes('không có giá trị quy đổi ngược thành tiền mặt'));
  assert.ok(body.sections[3].body.startsWith('Chúng tôi luôn nỗ lực duy trì chất lượng truyền dẫn thời gian thực ổn định nhất'));
  assert.ok(typeof body.updatedAt === 'string');
});

test('admin thuyduy logs in as superadmin with unlimited diamonds + ghost mode', async () => {
  const session = await server.adminLogin('thuyduy', ADMIN_PW);
  assert.equal(session.user.role, 'superadmin');
  assert.equal(session.user.isUnlimitedDiamonds, true);
  assert.equal(session.user.ghostMode, true);
  assert.equal(session.expiresIn, 900);
  assert.ok(session.accessToken.split('.').length === 3);
  const me = expectOk(await server.api('GET', '/api/v1/auth/me', { token: session.accessToken }), 'me');
  assert.equal(me.username, 'thuyduy');
  assert.equal(typeof me.diamonds, 'number');
});

test('admin chubosua logs in', async () => {
  const session = await server.adminLogin('chubosua', 'Dnk@ChuBoSua2026');
  assert.equal(session.user.username, 'chubosua');
  assert.equal(session.user.role, 'superadmin');
});

test('wrong admin password is rejected with 401 UNAUTHORIZED', async () => {
  const res = await server.api('POST', '/api/v1/auth/admin/login', {
    body: { username: 'thuyduy', password: 'wrong-password', deviceId: 'dev-wrong' },
  });
  expectError(res, 401, 'UNAUTHORIZED', 'wrong admin password');
});

test('non-admin cannot use admin endpoints', async () => {
  const user = await server.devLogin(uniqueEmail('plain'));
  const res = await server.api('GET', '/api/v1/admin/stats', { token: user.accessToken });
  expectError(res, 403, 'NOT_ADMIN', 'plain user admin stats');
});

test('admin change-password + re-login flow', async () => {
  const session = await server.adminLogin('thuyduy', ADMIN_PW);
  const wrong = await server.api('POST', '/api/v1/auth/admin/change-password', {
    token: session.accessToken,
    body: { currentPassword: 'not-my-password', newPassword: 'NewPass@12345' },
  });
  expectError(wrong, 400, 'VALIDATION_ERROR', 'wrong current password');

  const changed = await server.api('POST', '/api/v1/auth/admin/change-password', {
    token: session.accessToken,
    body: { currentPassword: ADMIN_PW, newPassword: 'NewPass@12345' },
  });
  expectOk(changed, 'change password');
  assert.equal(changed.body.ok, true);

  const oldLogin = await server.api('POST', '/api/v1/auth/admin/login', {
    body: { username: 'thuyduy', password: ADMIN_PW, deviceId: 'dev-oldpw' },
  });
  expectError(oldLogin, 401, 'UNAUTHORIZED', 'old password after change');

  const newSession = await server.adminLogin('thuyduy', 'NewPass@12345');
  assert.equal(newSession.user.username, 'thuyduy');

  // restore so other assertions in this file keep working
  expectOk(
    await server.api('POST', '/api/v1/auth/admin/change-password', {
      token: newSession.accessToken,
      body: { currentPassword: 'NewPass@12345', newPassword: ADMIN_PW },
    }),
    'restore password',
  );
});

test('dev-login creates a user and is idempotent per email', async () => {
  const email = uniqueEmail('devlogin');
  const first = await server.devLogin(email, { displayName: 'QA Tester' });
  assert.equal(first.user.username.length >= 3, true);
  assert.equal(first.user.displayName, 'QA Tester');
  assert.equal(first.user.diamonds, 0);
  assert.equal(first.user.ghostMode, false);
  assert.equal(first.user.provider, 'google');
  const second = await server.devLogin(email);
  assert.equal(second.user.id, first.user.id, 'dev-login must reuse the account for the same email');
  assert.notEqual(second.refreshToken, first.refreshToken);
});

test('dev-login validates the payload', async () => {
  const res = await server.api('POST', '/api/v1/auth/dev-login', { body: { deviceId: 'no-email-device' } });
  expectError(res, 400, 'VALIDATION_ERROR', 'dev-login without email');
});

test('google auth rejects invalid tokens', async () => {
  const res = await server.api('POST', '/api/v1/auth/google', {
    body: { idToken: 'not-a-real-google-token', deviceId: 'dev-google', platform: 'android' },
  });
  expectError(res, 401, 'UNAUTHORIZED', 'google bad token');

  const malformed = await server.api('POST', '/api/v1/auth/google', {
    body: { idToken: 'a.b.c', deviceId: 'dev-google-2' },
  });
  expectError(malformed, 401, 'UNAUTHORIZED', 'google malformed token');
});

test('protected routes require a bearer token', async () => {
  expectError(await server.api('GET', '/api/v1/auth/me'), 401, 'UNAUTHORIZED', 'no token');
  expectError(
    await server.api('GET', '/api/v1/auth/me', { token: 'aaa.bbb.ccc' }),
    401,
    'UNAUTHORIZED',
    'bad token',
  );
  expectError(
    await server.api('GET', '/api/v1/wallet', { token: 'Bearer-not-a-token' }),
    401,
    'UNAUTHORIZED',
    'malformed authorization header value',
  );
});

test('refresh token rotates and reuse revokes the whole family', async () => {
  const session = await server.devLogin(uniqueEmail('refresh'));
  const refreshed = expectOk(
    await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: session.refreshToken } }),
    'refresh',
  );
  assert.ok(refreshed.accessToken && refreshed.accessToken !== session.accessToken);
  assert.ok(refreshed.refreshToken && refreshed.refreshToken !== session.refreshToken);
  assert.equal(refreshed.expiresIn, 900);

  // Reuse of the rotated-away token => family revoked.
  const reuse = await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: session.refreshToken } });
  expectError(reuse, 401, 'UNAUTHORIZED', 'refresh token reuse');

  const afterRevoke = await server.api('POST', '/api/v1/auth/refresh', {
    body: { refreshToken: refreshed.refreshToken },
  });
  expectError(afterRevoke, 401, 'UNAUTHORIZED', 'family revoked after reuse');
});

test('logout revokes the refresh token', async () => {
  const session = await server.devLogin(uniqueEmail('logout'));
  const logout = await server.api('POST', '/api/v1/auth/logout', {
    token: session.accessToken,
    body: { refreshToken: session.refreshToken },
  });
  expectOk(logout, 'logout');
  const refresh = await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: session.refreshToken } });
  expectError(refresh, 401, 'UNAUTHORIZED', 'refresh after logout');
});

test('X-Request-Id is echoed and generated', async () => {
  const custom = await server.api('GET', '/api/v1/health', { headers: { 'x-request-id': 'req-custom-123' } });
  assert.equal(custom.headers.get('x-request-id'), 'req-custom-123');
  const generated = await server.api('GET', '/api/v1/health');
  assert.ok((generated.headers.get('x-request-id') ?? '').length >= 8);
});

test('CORS is permissive and answers preflight', async () => {
  const preflight = await server.api('OPTIONS', '/api/v1/rooms', {
    headers: {
      origin: 'http://localhost:5173',
      'access-control-request-method': 'POST',
      'access-control-request-headers': 'authorization,content-type,idempotency-key',
    },
  });
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('access-control-allow-origin'), '*');
  const allowedHeaders = preflight.headers.get('access-control-allow-headers') ?? '';
  assert.ok(allowedHeaders.toLowerCase().includes('authorization'));
  assert.ok(allowedHeaders.toLowerCase().includes('idempotency-key'));
  assert.ok((preflight.headers.get('access-control-allow-methods') ?? '').includes('DELETE'));

  const normal = await server.api('GET', '/api/v1/time', { headers: { origin: 'http://localhost:5173' } });
  assert.equal(normal.headers.get('access-control-allow-origin'), '*');
});

test('unknown routes render the error envelope', async () => {
  const res = await server.api('GET', '/api/v1/does-not-exist');
  expectError(res, 404, 'NOT_FOUND', 'unknown route');
});

test('invalid JSON body is rejected as VALIDATION_ERROR', async () => {
  const res = await server.api('POST', '/api/v1/auth/dev-login', {
    rawBody: '{not-json',
    headers: { 'content-type': 'application/json' },
  });
  expectError(res, 400, 'VALIDATION_ERROR', 'invalid json');
});

test('session: refresh endpoint returns new access token that remains valid until logout', async () => {
  const session = await server.devLogin(uniqueEmail('session'));
  const res = await server.api<Session>('POST', '/api/v1/auth/refresh', {
    body: { refreshToken: session.refreshToken },
  });
  const body = expectOk(res, 'session refresh');
  assert.equal(typeof body.accessToken, 'string');

  // Regression guard: rotating a refresh token marks the previous row revoked=1
  // in the same family_id; the freshly minted access token MUST stay accepted!
  const meAfterRefresh = await server.api<{ id: string }>('GET', '/api/v1/auth/me', {
    token: body.accessToken,
  });
  assert.equal(meAfterRefresh.status, 200, `refreshed access token rejected: ${meAfterRefresh.text}`);

  // Once the user logs out (revoking all rows in the family), the token MUST be rejected.
  expectOk(
    await server.api('POST', '/api/v1/auth/logout', {
      token: body.accessToken,
      body: { refreshToken: body.refreshToken },
    }),
    'logout after refresh',
  );
  const meAfterLogout = await server.api('GET', '/api/v1/auth/me', {
    token: body.accessToken,
  });
  assert.equal(meAfterLogout.status, 401);
});
