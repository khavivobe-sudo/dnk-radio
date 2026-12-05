/** v7.5 abuse limits: accounts per IP per day, concurrent sessions per user, profile sanitising. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer({ env: { MAX_ACCOUNTS_PER_IP_PER_DAY: '5' } });
});

after(async () => {
  await server.close();
});

const PW = 'Str0ng!Passw0rd';

async function register(i: number) {
  return server.api('POST', '/api/v1/auth/register', {
    body: { email: uniqueEmail(`ipcap${i}`), password: PW, displayName: `User ${i}`, deviceId: `dev-ip-${i}-${Date.now()}`, platform: 'android' },
  });
}

test('max 5 accounts per IP per day, 6th is rejected with 429', async () => {
  for (let i = 0; i < 5; i += 1) {
    expectOk(await register(i), `register #${i + 1}`);
  }
  const sixth = await register(6);
  assert.equal(sixth.status, 429);
});

test('a user keeps at most 5 live sessions; the oldest is signed out', async () => {
  const email = uniqueEmail('sess');
  const first = await server.devLogin(email, { deviceId: 'sess-dev-0' });
  const sessions = [first];
  for (let i = 1; i <= 6; i += 1) sessions.push(await server.devLogin(email, { deviceId: `sess-dev-${i}` }));
  const rows = await server.runtime.db.all<{ family_id: string }>(
    'SELECT DISTINCT family_id FROM refresh_tokens WHERE user_id = ? AND revoked = 0',
    [first.user.id],
  );
  assert.ok(rows.length <= 5, `expected <=5 live sessions, got ${rows.length}`);
  const refreshOldest = await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: first.refreshToken } });
  assert.ok(refreshOldest.status === 401 || refreshOldest.status === 403, 'oldest session must be signed out');
});

test('profile fields are stored as plain text and bad image URLs are rejected', async () => {
  const s = await server.devLogin(uniqueEmail('xss'));
  const ok = expectOk(
    await server.api('PATCH', '/api/v1/users/me', {
      token: s.accessToken,
      body: { displayName: '<b>pwn</b>', bio: '<img src=x onerror=alert(1)>hello' },
    }),
    'patch profile',
  );
  assert.equal(ok.displayName, 'pwn');
  assert.ok(!/[<>]/.test(ok.bio));
  const bad = await server.api('PATCH', '/api/v1/users/me', { token: s.accessToken, body: { avatarUrl: 'javascript:alert(1)' } });
  assert.equal(bad.status, 400);
});

test('reserved usernames are refused with 409', async () => {
  const s = await server.devLogin(uniqueEmail('resv'));
  for (const name of ['admin', 'Administrator', 'adm1n', 'dnkradio']) {
    expectError(
      await server.api('PATCH', '/api/v1/users/me', { token: s.accessToken, body: { username: name } }),
      409,
      'CONFLICT',
      name,
    );
  }
});

test('/rtc/ice requires login', async () => {
  const anon = await server.api('GET', '/api/v1/rtc/ice');
  assert.equal(anon.status, 401);
  const s = await server.devLogin(uniqueEmail('ice'));
  const ok = await server.api('GET', '/api/v1/rtc/ice', { token: s.accessToken });
  assert.equal(ok.status, 200);
});
