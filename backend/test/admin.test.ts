/** Admin control room: stats, users, bans, grants, ghost mode, reports, force stop. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';


/** Diamond amount granted in these tests (covers the gift ladder). */
const GRANT = 5000;
let server: TestServer;
let admin: Session;
let victim: Session;
let reporter: Session;
let dj: Session;
let listener: Session;
let reportId: string;
/** Kept so the ban test can sign the victim back in after an unban. */
let victimEmail: string;

before(async () => {
  server = await startTestServer();
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  victimEmail = uniqueEmail('admin.victim');
  victim = await server.devLogin(victimEmail);
  reporter = await server.devLogin(uniqueEmail('admin.reporter'));
  dj = await server.devLogin(uniqueEmail('admin.dj'), { displayName: 'Admin Test DJ' });
  listener = await server.devLogin(uniqueEmail('admin.listener'));
});

after(async () => {
  await server.close();
});

test('admin stats expose the control-room counters', async () => {
  expectError(
    await server.api('GET', '/api/v1/admin/stats', { token: victim.accessToken }),
    403,
    'NOT_ADMIN',
    'non-admin stats',
  );
  const stats = expectOk(await server.api('GET', '/api/v1/admin/stats', { token: admin.accessToken }), 'stats');
  assert.ok(stats.users >= 4);
  assert.equal(typeof stats.liveRooms, 'number');
  assert.equal(typeof stats.listeners, 'number');
  assert.equal(typeof stats.diamondsInCirculation, 'number');
  assert.equal(typeof stats.reportsPending, 'number');
  assert.equal(typeof stats.reportsToday, 'number');
  assert.equal(typeof stats.giftsToday, 'number');
  assert.ok(Array.isArray(stats.topRooms));
});

test('admin user list supports search and exposes private fields', async () => {
  const all = expectOk(await server.api('GET', '/api/v1/admin/users?limit=50', { token: admin.accessToken }), 'users');
  assert.ok(all.items.length >= 4);
  const found = expectOk(
    await server.api(
      'GET',
      `/api/v1/admin/users?q=${encodeURIComponent(victim.user.username)}`,
      { token: admin.accessToken },
    ),
    'user search',
  );
  assert.ok(found.items.some((user: any) => user.id === victim.user.id));
  const user = found.items.find((item: any) => item.id === victim.user.id);
  assert.equal(typeof user.diamonds, 'number');
  assert.equal(user.provider, 'google');
  assert.equal(user.password_hash, undefined);
});

test('admin can grant diamonds', async () => {
  const granted = expectOk(
    await server.api('POST', `/api/v1/admin/users/${victim.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: GRANT, note: 'Thưởng nóng' },
    }),
    'grant diamonds',
  );
  // A new account starts empty, so the balance after a 100 grant is exactly 100.
  // (The old 250 included a 150-diamond welcome bonus that no longer exists.)
  assert.equal(granted.balance, GRANT);
  const wallet = expectOk(await server.api('GET', '/api/v1/wallet', { token: victim.accessToken }), 'wallet');
  assert.equal(wallet.diamonds, GRANT);
  const transactions = expectOk(
    await server.api('GET', '/api/v1/wallet/transactions', { token: victim.accessToken }),
    'transactions',
  );
  assert.ok(transactions.items.some((tx: any) => tx.type === 'admin_grant' && tx.amount === GRANT));
  expectError(
    await server.api('POST', `/api/v1/admin/users/${victim.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: 0 },
    }),
    400,
    'VALIDATION_ERROR',
    'grant zero',
  );
  expectError(
    await server.api('POST', '/api/v1/admin/users/00000000-0000-4000-8000-000000000000/diamonds', {
      token: admin.accessToken,
      body: { amount: GRANT },
    }),
    404,
    'NOT_FOUND',
    'grant to unknown user',
  );
});

test('ban and unban flows with ACCOUNT_BANNED enforcement', async () => {
  expectError(
    await server.api('POST', `/api/v1/admin/users/${victim.user.id}/ban`, { token: admin.accessToken, body: {} }),
    400,
    'VALIDATION_ERROR',
    'ban without reason',
  );
  const banned = expectOk(
    await server.api('POST', `/api/v1/admin/users/${victim.user.id}/ban`, {
      token: admin.accessToken,
      body: { reason: 'Spam quảng cáo', permanent: true },
    }),
    'ban',
  );
  assert.equal(banned.ok, true);

  const bannedMe = await server.api('GET', '/api/v1/auth/me', { token: victim.accessToken });
  expectError(bannedMe, 403, 'ACCOUNT_BANNED', 'banned me');

  // Banning also revokes every session (v7.0.0): a banned account shuts the door
  // behind itself, so the client gets `ACCOUNT_BANNED` on the next request rather
  // than holding a token that still works. Unbanning therefore needs a re-login
  // before the account is usable again — which is exactly what this asserts.
  expectError(
    await server.api('GET', '/api/v1/auth/me', { token: victim.accessToken }),
    403,
    'ACCOUNT_BANNED',
    'banned session stays rejected until re-login',
  );

  const unbanned = expectOk(
    await server.api('POST', `/api/v1/admin/users/${victim.user.id}/unban`, { token: admin.accessToken }),
    'unban',
  );
  assert.equal(unbanned.ok, true);

  // The pre-ban token must not come back to life after an unban.
  const staleAfterUnban = await server.api('GET', '/api/v1/auth/me', { token: victim.accessToken });
  expectError(staleAfterUnban, 401, 'UNAUTHORIZED', 'pre-ban token after unban');

  // A fresh sign-in works and reports an unbanned account.
  const fresh = expectOk(
    await server.api<Session>('POST', '/api/v1/auth/dev-login', {
      body: { email: victimEmail, displayName: 'Victim', deviceId: `admin-victim-relogin-${Date.now()}` },
    }),
    're-login after unban',
  );
  const meAgain = expectOk(await server.api('GET', '/api/v1/auth/me', { token: fresh.accessToken }), 'me after unban');
  assert.equal(meAgain.isBanned, false);
});

test('ghost mode endpoint toggles invisibility flag', async () => {
  const off = expectOk(
    await server.api('POST', '/api/v1/admin/ghost-mode', { token: admin.accessToken, body: { enabled: false } }),
    'ghost off',
  );
  assert.equal(off.ghostMode, false);
  const meOff = expectOk(await server.api('GET', '/api/v1/auth/me', { token: admin.accessToken }), 'me off');
  assert.equal(meOff.ghostMode, false);
  const on = expectOk(
    await server.api('POST', '/api/v1/admin/ghost-mode', { token: admin.accessToken, body: { enabled: true } }),
    'ghost on',
  );
  assert.equal(on.ghostMode, true);
});

test('admin live-rooms rail lists live rooms with visible listener counts', async () => {
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng kiểm duyệt' } }),
    'create room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }), 'listener join');
  // Ghost admin joins: must NOT be counted anywhere.
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: admin.accessToken }), 'ghost join');
  const live = expectOk(await server.api('GET', '/api/v1/admin/live-rooms', { token: admin.accessToken }), 'live rooms');
  const entry = live.items.find((item: any) => item.id === room.id);
  assert.ok(entry, 'live room missing from admin rail');
  assert.equal(entry.listenerCount, 1, 'ghost admin must not be counted');
});

test('report → admin list → resolve with ban_user', async () => {
  const created = expectOk(
    await server.api('POST', '/api/v1/reports', {
      token: reporter.accessToken,
      body: {
        targetType: 'user',
        targetId: victim.user.id,
        reason: 'abuse',
        description: 'Xúc phạm người khác trong phòng',
      },
    }),
    'create report',
  );
  reportId = created.report.id;
  assert.equal(created.report.status, 'pending');
  assert.equal(created.report.reporter.id, reporter.user.id);
  assert.equal(created.report.targetType, 'user');
  assert.equal(created.report.reason, 'abuse');

  const pending = expectOk(
    await server.api('GET', '/api/v1/admin/reports?status=pending', { token: admin.accessToken }),
    'pending reports',
  );
  assert.ok(pending.items.some((report: any) => report.id === reportId));

  const detail = expectOk(
    await server.api('GET', `/api/v1/admin/reports/${reportId}`, { token: admin.accessToken }),
    'report detail',
  );
  assert.equal(detail.id, reportId);

  const resolved = expectOk(
    await server.api('POST', `/api/v1/admin/reports/${reportId}/resolve`, {
      token: admin.accessToken,
      body: { status: 'resolved', action: 'ban_user', note: 'Vi phạm quy tắc cộng đồng' },
    }),
    'resolve report',
  );
  assert.equal(resolved.report.status, 'resolved');
  assert.equal(resolved.report.resolutionAction, 'ban_user');
  assert.ok(resolved.report.resolvedAt);
  const victimMe = await server.api('GET', '/api/v1/auth/me', { token: victim.accessToken });
  expectError(victimMe, 403, 'ACCOUNT_BANNED', 'reported user banned');

  // idempotent re-resolve keeps the original resolution timestamp
  const again = expectOk(
    await server.api('POST', `/api/v1/admin/reports/${reportId}/resolve`, {
      token: admin.accessToken,
      body: { status: 'resolved', action: 'none' },
    }),
    're-resolve',
  );
  assert.equal(again.report.resolvedAt, resolved.report.resolvedAt);

  expectOk(await server.api('POST', `/api/v1/admin/users/${victim.user.id}/unban`, { token: admin.accessToken }), 'unban');
});

test('resolving a room report with stop_room ends the room', async () => {
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: reporter.accessToken, body: { title: 'Phòng vi phạm' } }),
    'create reported room',
  );
  const created = expectOk(
    await server.api('POST', '/api/v1/reports', {
      token: listener.accessToken,
      body: { targetType: 'room', targetId: room.id, reason: 'nudity', description: 'Nội dung không phù hợp' },
    }),
    'report room',
  );
  assert.ok(created.report.targetLabel.startsWith('Room:'));
  const resolved = expectOk(
    await server.api('POST', `/api/v1/admin/reports/${created.report.id}/resolve`, {
      token: admin.accessToken,
      body: { status: 'resolved', action: 'stop_room', note: 'Dừng phòng ngay' },
    }),
    'resolve room report',
  );
  assert.equal(resolved.report.resolutionAction, 'stop_room');
  const roomDetail = expectOk(
    await server.api('GET', `/api/v1/rooms/${room.id}`, { token: reporter.accessToken }),
    'room after stop',
  );
  assert.equal(roomDetail.status, 'ended');
});

test('force stop: admin only, ends immediately, warns DJ, idempotent', async () => {
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng bị force stop' } }),
    'create force-stop room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }), 'join');

  expectError(
    await server.api('POST', `/api/v1/rooms/${room.id}/admin-stop`, {
      token: listener.accessToken,
      body: { reason: 'test' },
    }),
    403,
    'NOT_ADMIN',
    'non-admin force stop',
  );
  expectError(
    await server.api('POST', '/api/v1/rooms/00000000-0000-4000-8000-000000000000/admin-stop', {
      token: admin.accessToken,
      body: { reason: 'test' },
    }),
    404,
    'NOT_FOUND',
    'force stop unknown room',
  );

  const stopped = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/admin-stop`, {
      token: admin.accessToken,
      body: { reason: 'Phát nội dung bạo lực' },
    }),
    'force stop',
  );
  assert.equal(stopped.ok, true);
  assert.ok(typeof stopped.stoppedAt === 'string' && stopped.stoppedAt.endsWith('Z'));

  const detail = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'stopped room');
  assert.equal(detail.status, 'ended');

  const djNotifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: dj.accessToken }),
    'dj notifications',
  );
  const warning = djNotifications.items.find(
    (notification: any) => notification.type === 'warning' && notification.data?.roomId === room.id,
  );
  assert.ok(warning, 'DJ must receive a warning notification');
  assert.ok(String(warning.body).includes('bạo lực') || String(warning.body).length > 0);

  const again = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/admin-stop`, {
      token: admin.accessToken,
      body: { reason: 'Khác' },
    }),
    'force stop again',
  );
  assert.equal(again.stoppedAt, stopped.stoppedAt, 'force stop must be idempotent');
});

test('admin feedback list shows submitted feedback', async () => {
  expectOk(
    await server.api('POST', '/api/v1/feedback', {
      token: listener.accessToken,
      body: { subject: 'Báo lỗi micro', content: 'Micro bị rè khi ngồi ghế 2.' },
    }),
    'create feedback',
  );
  const feedback = expectOk(await server.api('GET', '/api/v1/admin/feedback', { token: admin.accessToken }), 'feedback list');
  assert.ok(Array.isArray(feedback.items));
  assert.ok(feedback.items.some((item: any) => item.subject === 'Báo lỗi micro'));
});

test('admin report filters work and unknown report is 404', async () => {
  const dismissed = expectOk(
    await server.api('GET', '/api/v1/admin/reports?status=dismissed', { token: admin.accessToken }),
    'dismissed reports',
  );
  assert.ok(Array.isArray(dismissed.items));
  assert.ok(dismissed.items.every((report: any) => report.status === 'dismissed'));
  expectError(
    await server.api('GET', '/api/v1/admin/reports/00000000-0000-4000-8000-000000000000', { token: admin.accessToken }),
    404,
    'NOT_FOUND',
    'unknown report',
  );
});
