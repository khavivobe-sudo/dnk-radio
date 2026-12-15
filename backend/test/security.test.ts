/** SEC-ACCOUNT: sessions, 2FA email OTP, privacy, export/delete, audit log. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let admin: Session;
let userA: Session;
let userB: Session;
let userC: Session;
let emailA: string;
let emailB: string;
let socketA: Socket;
let recoveryCodes: string[] = [];

const PASSWORD = 'SecUrity#2026';

function waitEvent<T = any>(socket: Socket, event: string, predicate: (payload: T) => boolean, timeoutMs = 6000): Promise<T> {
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

function connectSocket(token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = waitEvent(socket, 'session:ready', () => true, 5000);
  const connected = new Promise<void>((resolve, reject) => {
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
  return connected.then(() => ({ socket, ready }));
}

function emitChatAck(socket: Socket, payload: any, timeoutMs = 4000): Promise<any> {
  return new Promise((resolve, reject) => {
    socket.timeout(timeoutMs).emit('chat:send', payload, (err: unknown, response: any) => {
      if (err) reject(err);
      else resolve(response);
    });
  });
}

function wrongCode(code: string): string {
  return code === '000000' ? '111111' : '000000';
}

async function registerUser(label: string, deviceSuffix = 'main'): Promise<{ session: Session; email: string }> {
  const email = uniqueEmail(label);
  const response = await server.api<Session>('POST', '/api/v1/auth/register', {
    body: { email, password: PASSWORD, displayName: `Security ${label}`, deviceId: `sec-${label}-${deviceSuffix}`, platform: 'android' },
  });
  expectOk(response, `register ${label}`);
  return { session: response.body, email };
}

before(async () => {
  server = await startTestServer({ env: { SINGLE_ACTIVE_SESSION: 'false' } });
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const a = await registerUser('a1', 'main');
  userA = a.session;
  emailA = a.email;
  const b = await registerUser('b1', 'main');
  userB = b.session;
  emailB = b.email;
  const c = await registerUser('c1', 'main');
  userC = c.session;
  const conn = await connectSocket(userA.accessToken);
  socketA = conn.socket;
  await conn.ready;
});

after(async () => {
  socketA?.disconnect();
  await server.close();
});

test('GET /auth/sessions lists real devices and revoke kills the refresh token', async () => {
  const sessions1 = expectOk(
    await server.api('GET', '/api/v1/auth/sessions', { token: userA.accessToken }),
    'sessions initial',
  );
  assert.equal(sessions1.items.length, 1);
  assert.equal(sessions1.items[0].current, true);
  assert.ok(sessions1.items[0].deviceName.includes('Android'));
  assert.equal(sessions1.items[0].platform, 'android');
  assert.ok(typeof sessions1.items[0].lastSeenAt === 'string');

  // Second device → two sessions, the first one is still `current` for token A1.
  const second = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-a1-second', platform: 'web' },
    }),
    'login second device',
  );
  const sessions2 = expectOk(
    await server.api('GET', '/api/v1/auth/sessions', { token: userA.accessToken }),
    'sessions after second login',
  );
  assert.equal(sessions2.items.length, 2);
  const current = sessions2.items.find((item: any) => item.current);
  const other = sessions2.items.find((item: any) => !item.current);
  assert.ok(current && other);

  // Revoke the other session → its refresh token must die.
  const revoked = expectOk(
    await server.api('DELETE', `/api/v1/auth/sessions/${other.id}`, { token: userA.accessToken }),
    'revoke other session',
  );
  assert.equal(revoked.ok, true);
  expectError(
    await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: second.refreshToken } }),
    401,
    'UNAUTHORIZED',
    'refresh of revoked session',
  );

  // DELETE /auth/sessions revokes all-but-current. A *fresh* login is needed to
  // call it: as of v7.0.0 a revoked session's access token is rejected too (that
  // is the point of revocation), so `second` can no longer be the caller here.
  const third = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-a1-third', platform: 'web' },
    }),
    'third login',
  );
  const revokeOthers = expectOk(
    await server.api('DELETE', '/api/v1/auth/sessions', { token: third.accessToken }),
    'revoke all other sessions',
  );
  assert.equal(revokeOthers.ok, true);
  expectError(
    await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: userA.refreshToken } }),
    401,
    'UNAUTHORIZED',
    'refresh of revoked original session',
  );
  // And the revoked session's access token must stop working immediately, not
  // fifteen minutes later when the JWT happens to expire.
  expectError(
    await server.api('GET', '/api/v1/auth/me', { token: userA.accessToken }),
    401,
    'UNAUTHORIZED',
    'access token of a revoked session',
  );

  // Fresh session for the rest of the suite. Revoking all other sessions also
  // disconnects any live Socket.IO session bound to the revoked family, so
  // re-establish socketA on the new active session.
  const relogin = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-a1-rest', platform: 'android' },
    }),
    're-login A',
  );
  userA = relogin;
  socketA?.disconnect();
  const reconnected = await connectSocket(userA.accessToken);
  socketA = reconnected.socket;
  await reconnected.ready;
});

test('new-device login fires the "đăng nhập mới" notification live', async () => {
  const notificationPromise = waitEvent(
    socketA,
    'notification:new',
    (payload: any) => payload?.notification?.type === 'login' && payload.notification.data?.deviceId === 'sec-a1-alert',
  );
  expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-a1-alert', platform: 'ios' },
    }),
    'login from new device',
  );
  const payload = await notificationPromise;
  const notification = payload.notification;
  assert.equal(notification.type, 'login');
  assert.ok(notification.title.includes('Đăng nhập mới'));
  assert.equal(notification.data.platform, 'ios');
  assert.ok(typeof notification.data.ip === 'string');

  const list = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: userA.accessToken }),
    'notifications',
  );
  assert.ok(list.items.some((item: any) => item.type === 'login'));
});

test('2FA request → confirm enables it and returns recovery codes', async () => {
  const status = expectOk(await server.api('GET', '/api/v1/auth/2fa/status', { token: userA.accessToken }), '2fa status');
  assert.equal(status.enabled, false);

  const request = expectOk(
    await server.api('POST', '/api/v1/auth/2fa/request', {
      token: userA.accessToken,
      body: { purpose: 'enable' },
    }),
    '2fa request',
  );
  assert.equal(request.expiresInSec, 300);
  assert.match(request.devCode, /^\d{6}$/);
  assert.ok(request.maskedEmail.includes('*'));

  expectError(
    await server.api('POST', '/api/v1/auth/2fa/confirm', { token: userA.accessToken, body: { code: wrongCode(request.devCode) } }),
    400,
    'OTP_INVALID',
    'confirm wrong code',
  );
  const confirmed = expectOk(
    await server.api('POST', '/api/v1/auth/2fa/confirm', { token: userA.accessToken, body: { code: request.devCode } }),
    'confirm 2fa',
  );
  assert.equal(confirmed.ok, true);
  assert.equal(confirmed.twoFactorEnabled, true);
  assert.equal(confirmed.recoveryCodes.length, 10);
  for (const code of confirmed.recoveryCodes) assert.match(code, /^[A-Z0-9]{4}-[A-Z0-9]{4}$/);
  recoveryCodes = confirmed.recoveryCodes;

  const enabled = expectOk(await server.api('GET', '/api/v1/auth/2fa/status', { token: userA.accessToken }), '2fa on');
  assert.equal(enabled.enabled, true);
  assert.equal(enabled.recoveryCodesRemaining, 10);
});

test('login returns a 2FA challenge, caps attempts, expires and accepts recovery codes', async () => {
  // 1) challenge + wrong code + attempt cap
  const login1 = expectOk(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-2fa-1' },
    }),
    '2fa login challenge',
  );
  assert.equal(login1.requires2fa, true);
  assert.equal(login1.method, 'email');
  assert.equal(login1.expiresInSec, 300);
  assert.match(login1.challengeId, /^[0-9a-f-]{36}$/);

  const statuses: number[] = [];
  for (let attempt = 0; attempt < 5; attempt += 1) {
    const response = await server.api('POST', '/api/v1/auth/2fa/verify', {
      body: { challengeId: login1.challengeId, code: wrongCode(login1.devCode) },
    });
    statuses.push(response.status);
  }
  assert.deepEqual(statuses.slice(0, 4), [400, 400, 400, 400]);
  assert.equal(statuses[4], 429);
  const afterCap = await server.api('POST', '/api/v1/auth/2fa/verify', {
    body: { challengeId: login1.challengeId, code: login1.devCode },
  });
  expectError(afterCap, 429, 'OTP_ATTEMPTS_EXCEEDED', 'correct code after attempt cap');

  // 2) valid OTP verifies the challenge → session tokens
  const login2 = expectOk(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-2fa-2' },
    }),
    '2fa login challenge 2',
  );
  const verified = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/2fa/verify', {
      body: { challengeId: login2.challengeId, code: login2.devCode },
    }),
    '2fa verify ok',
  );
  assert.equal(typeof verified.accessToken, 'string');
  assert.equal(verified.user.id, userA.user.id);
  const me = expectOk(await server.api('GET', '/api/v1/auth/me', { token: verified.accessToken }), 'me after 2fa');
  assert.equal(me.id, userA.user.id);

  // 3) expired challenge
  const login3 = expectOk(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-2fa-3' },
    }),
    '2fa login challenge 3',
  );
  await server.runtime.db.run('UPDATE otp_challenges SET expires_at = ? WHERE id = ?', [
    Date.now() - 1000,
    login3.challengeId,
  ]);
  expectError(
    await server.api('POST', '/api/v1/auth/2fa/verify', {
      body: { challengeId: login3.challengeId, code: login3.devCode },
    }),
    400,
    'OTP_EXPIRED',
    'expired challenge',
  );

  // 4) recovery code works once, then is burned
  const login4 = expectOk(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-2fa-4' },
    }),
    '2fa login challenge 4',
  );
  expectOk(
    await server.api('POST', '/api/v1/auth/2fa/verify', {
      body: { challengeId: login4.challengeId, code: recoveryCodes[0] },
    }),
    'recovery code login',
  );
  const login5 = expectOk(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-2fa-5' },
    }),
    '2fa login challenge 5',
  );
  expectError(
    await server.api('POST', '/api/v1/auth/2fa/verify', {
      body: { challengeId: login5.challengeId, code: recoveryCodes[0] },
    }),
    400,
    'OTP_INVALID',
    'reused recovery code',
  );

  // The verified session from step 2 is a valid session for the rest of the suite.
  userA = verified;
});

test('2FA disable requires the password and a valid code', async () => {
  const req = expectOk(
    await server.api('POST', '/api/v1/auth/2fa/request', { token: userA.accessToken, body: { purpose: 'disable' } }),
    'disable otp request',
  );
  assert.match(req.devCode, /^\d{6}$/);
  expectError(
    await server.api('POST', '/api/v1/auth/2fa/disable', {
      token: userA.accessToken,
      body: { password: 'wrong-password', code: req.devCode },
    }),
    400,
    'VALIDATION_ERROR',
    'disable with wrong password',
  );
  const disabled = expectOk(
    await server.api('POST', '/api/v1/auth/2fa/disable', {
      token: userA.accessToken,
      body: { password: PASSWORD, code: req.devCode },
    }),
    'disable 2fa',
  );
  assert.equal(disabled.twoFactorEnabled, false);
  const status = expectOk(await server.api('GET', '/api/v1/auth/2fa/status', { token: userA.accessToken }), '2fa off');
  assert.equal(status.enabled, false);

  // Normal login response is back (no challenge).
  const login = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-a1-plain' },
    }),
    'login without 2fa',
  );
  assert.equal(login.requires2fa, undefined);
  userA = login;
});

test('privacy preferences are enforced on profiles, search, messaging and mic invites', async () => {
  const patch = expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', {
      token: userA.accessToken,
      body: {
        whoCanSeeProfile: 'followers',
        whoCanMessage: 'followers',
        whoCanInviteToMic: 'nobody',
        hideOnlineStatus: true,
      },
    }),
    'patch privacy',
  );
  assert.equal(patch.whoCanSeeProfile, 'followers');
  assert.equal(patch.hideOnlineStatus, true);

  // Stranger B is blocked from the followers-only profile after unfollowing.
  const searchBefore = expectOk(
    await server.api('GET', '/api/v1/users/search?q=Security%20a1', { token: userB.accessToken }),
    'search before follow',
  );
  assert.ok(!searchBefore.items.some((item: any) => item.id === userA.user.id));
  expectError(
    await server.api('GET', `/api/v1/users/${userA.user.id}`, { token: userB.accessToken }),
    403,
    'PROFILE_PRIVATE',
    'private profile',
  );
  expectError(
    await server.api('GET', `/api/v1/users/${userA.user.id}/posts`, { token: userB.accessToken }),
    403,
    'PROFILE_PRIVATE',
    'private posts',
  );
  expectError(
    await server.api('GET', `/api/v1/users/${userA.user.id}/followers`, { token: userB.accessToken }),
    403,
    'PROFILE_PRIVATE',
    'private followers list',
  );

  // B follows A → profile becomes visible, but online status stays hidden.
  expectOk(await server.api('POST', `/api/v1/users/${userA.user.id}/follow`, { token: userB.accessToken }), 'B follows A');
  const profile = expectOk(
    await server.api('GET', `/api/v1/users/${userA.user.id}`, { token: userB.accessToken }),
    'profile as follower',
  );
  assert.equal(profile.user.lastSeenAt, null, 'hidden online status');

  // Messaging: only followers may chat in A's room; C (stranger) is blocked.
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: userA.accessToken, body: { title: 'Phòng riêng tư của A' } }),
    'A creates room',
  );
  const connB = await connectSocket(userB.accessToken);
  await connB.ready;
  const snapshotB = waitEvent(connB.socket, 'room:snapshot', () => true);
  connB.socket.emit('room:join', { roomId: room.id });
  await snapshotB;
  const ackB = await emitChatAck(connB.socket, { roomId: room.id, clientMsgId: 'b-1', type: 'text', text: 'Chào A!' });
  assert.ok(ackB?.message, 'follower can message the DJ');

  const connC = await connectSocket(userC.accessToken);
  await connC.ready;
  const snapshotC = waitEvent(connC.socket, 'room:snapshot', () => true);
  connC.socket.emit('room:join', { roomId: room.id });
  await snapshotC;
  const ackC = await emitChatAck(connC.socket, { roomId: room.id, clientMsgId: 'c-1', type: 'text', text: 'Spam?' });
  assert.equal(ackC?.error?.code, 'FORBIDDEN');

  // Mic invites: C sets "nobody" → A's invite is refused; after C follows A it works.
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', {
      token: userC.accessToken,
      body: { whoCanInviteToMic: 'nobody' },
    }),
    'C privacy nobody',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/invite`, {
      token: userA.accessToken,
      body: { userId: userC.user.id },
    }),
    403,
    'MIC_INVITE_BLOCKED',
    'mic invite blocked',
  );
  expectOk(await server.api('POST', `/api/v1/users/${userA.user.id}/follow`, { token: userC.accessToken }), 'C follows A');
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', {
      token: userC.accessToken,
      body: { whoCanInviteToMic: 'followers' },
    }),
    'C privacy followers',
  );
  const invited = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/invite`, {
      token: userA.accessToken,
      body: { userId: userC.user.id },
    }),
    'mic invite allowed',
  );
  assert.equal(invited.ok, true);

  connB.socket.disconnect();
  connC.socket.disconnect();
});

test('GET /me/export returns the full user data document', async () => {
  const exported = expectOk(await server.api('GET', '/api/v1/me/export', { token: userA.accessToken }), 'export');
  assert.equal(exported.formatVersion, '1.0');
  assert.equal(exported.user.id, userA.user.id);
  assert.ok(typeof exported.exportedAt === 'string');
  for (const key of ['privacy', 'twoFactor', 'sessions', 'devices', 'posts', 'comments', 'likedPostIds', 'transactions', 'notifications', 'messages', 'auditLogs']) {
    assert.ok(key in exported, `export missing ${key}`);
  }
  assert.ok(Array.isArray(exported.sessions) && exported.sessions.length >= 1);
  assert.ok(Array.isArray(exported.devices) && exported.devices.length >= 1);
  assert.equal(exported.twoFactor.enabled, false);
  assert.ok(Array.isArray(exported.follows.followers));
  assert.ok(Array.isArray(exported.follows.following));
  assert.ok(exported.auditLogs.some((row: any) => row.action === '2fa_enabled'));
});

test('admin audit log lists security events, filtered and admin-only', async () => {
  expectError(
    await server.api('GET', '/api/v1/admin/audit', { token: userB.accessToken }),
    403,
    'NOT_ADMIN',
    'non-admin audit',
  );
  const audit = expectOk(await server.api('GET', '/api/v1/admin/audit?limit=100', { token: admin.accessToken }), 'audit');
  assert.ok(Array.isArray(audit.items) && audit.items.length > 0);
  const actions = new Set(audit.items.map((row: any) => row.action));
  for (const expected of ['login', 'session_revoked', '2fa_enabled', '2fa_disabled', 'account_export', 'password_changed']) {
    if (expected === 'password_changed') continue; // no password change in this suite
    assert.ok(actions.has(expected), `missing audit action ${expected} (got ${[...actions].join(',')})`);
  }
  const filtered = expectOk(
    await server.api('GET', '/api/v1/admin/audit?action=2fa_enabled', { token: admin.accessToken }),
    'audit filtered',
  );
  assert.ok(filtered.items.length >= 1);
  assert.ok(filtered.items.every((row: any) => row.action === '2fa_enabled'));
  const mine = audit.items.filter((row: any) => row.actorId === userA.user.id && row.action === 'account_export');
  assert.ok(mine.length >= 1);
});

test('OTP requests are rate limited', async () => {
  let sawRateLimit = false;
  for (let i = 0; i < 10; i += 1) {
    const response = await server.api('POST', '/api/v1/auth/2fa/request', {
      token: userA.accessToken,
      body: { purpose: 'enable' },
    });
    if (response.status === 429) {
      sawRateLimit = true;
      assert.equal(response.body.error?.code, 'RATE_LIMITED');
      break;
    }
    assert.equal(response.status, 200);
  }
  assert.equal(sawRateLimit, true, 'expected the OTP request limiter to kick in');
});

test('DELETE /me/delete verifies credentials, anonymises, and kills sessions', async () => {
  // Wrong phrase / password are rejected.
  expectError(
    await server.api('DELETE', '/api/v1/me/delete', {
      token: userA.accessToken,
      body: { password: PASSWORD, confirmPhrase: 'xin chào' },
    }),
    400,
    'VALIDATION_ERROR',
    'wrong confirm phrase',
  );
  expectError(
    await server.api('DELETE', '/api/v1/me/delete', {
      token: userA.accessToken,
      body: { password: 'nope', confirmPhrase: 'XÓA TÀI KHOẢN' },
    }),
    400,
    'VALIDATION_ERROR',
    'wrong delete password',
  );
  // Admins are protected.
  expectError(
    await server.api('DELETE', '/api/v1/me/delete', {
      token: admin.accessToken,
      body: { password: 'Dnk@ThuyDuy2026', confirmPhrase: 'XÓA TÀI KHOẢN' },
    }),
    403,
    'FORBIDDEN',
    'admin cannot self-delete',
  );

  const deleted = expectOk(
    await server.api('DELETE', '/api/v1/me/delete', {
      token: userA.accessToken,
      body: { password: PASSWORD, confirmPhrase: 'XÓA TÀI KHOẢN' },
    }),
    'delete account',
  );
  assert.equal(deleted.ok, true);
  assert.ok(typeof deleted.deletedAt === 'string');
  assert.ok(String(deleted.anonymisedUsername).startsWith('deleted_'));

  // Existing access token is dead; refresh token is dead; login no longer works.
  expectError(
    await server.api('GET', '/api/v1/auth/me', { token: userA.accessToken }),
    403,
    'ACCOUNT_DELETED',
    'deleted token',
  );
  expectError(
    await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: userA.refreshToken } }),
    401,
    'UNAUTHORIZED',
    'deleted refresh token',
  );
  expectError(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: emailA, password: PASSWORD, deviceId: 'sec-deleted' },
    }),
    401,
    'UNAUTHORIZED',
    'login deleted account',
  );
  expectError(
    await server.api('GET', `/api/v1/users/${userA.user.id}`, { token: userB.accessToken }),
    404,
    'NOT_FOUND',
    'deleted profile',
  );

  // Admin audit recorded the deletion.
  const audit = expectOk(
    await server.api('GET', '/api/v1/admin/audit?action=account_delete', { token: admin.accessToken }),
    'audit delete',
  );
  assert.ok(audit.items.some((row: any) => row.actorId === userA.user.id));

  // Other users are unaffected.
  const meB = expectOk(await server.api('GET', '/api/v1/auth/me', { token: userB.accessToken }), 'me B');
  assert.equal(meB.id, userB.user.id);
});
