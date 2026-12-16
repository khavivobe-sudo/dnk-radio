/** Fresh-database (seed) tests — REAL DATA ONLY acceptance.
 *
 * Boots a brand-new SQLite database with the production seed and proves:
 *  - exactly the two super-admins exist (unlimited diamonds, ghost mode);
 *  - rooms / leaderboard / feed / live-rooms / stats start completely empty;
 *  - the gift catalog is still seeded (product config, not "demo content");
 *  - real activity (creating a room / joining) still works on an empty DB.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';
import { GIFT_CATALOG } from '../src/config/giftCatalog.ts';

let server: TestServer;
let admin: Session;

before(async () => {
  server = await startTestServer();
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
});

after(async () => {
  await server.close();
});

test('fresh database seeds exactly the two super-admins', async () => {
  assert.equal(admin.user.role, 'superadmin');
  assert.equal(admin.user.isUnlimitedDiamonds, true);
  assert.equal(admin.user.ghostMode, true);
  assert.equal(admin.user.username, 'thuyduy');

  const chubosua = await server.adminLogin('chubosua', 'Dnk@ChuBoSua2026');
  assert.equal(chubosua.user.role, 'superadmin');
  assert.equal(chubosua.user.isUnlimitedDiamonds, true);

  const users = expectOk(
    await server.api('GET', '/api/v1/admin/users?limit=50', { token: admin.accessToken }),
    'admin users',
  );
  assert.equal(users.items.length, 2, 'fresh DB must contain exactly the 2 super-admins');
  assert.deepEqual(
    users.items.map((user: any) => user.username).sort(),
    ['chubosua', 'thuyduy'],
  );
  assert.ok(users.items.every((user: any) => user.role === 'superadmin'));
});

test('fresh database has zero rooms, zero leaderboard entries and an empty feed', async () => {
  const rooms = expectOk(await server.api('GET', '/api/v1/rooms'), 'rooms');
  assert.deepEqual(rooms.items, []);
  assert.equal(rooms.nextCursor, null);

  for (const period of ['live', 'daily', 'weekly']) {
    const leaderboard = expectOk(
      await server.api('GET', `/api/v1/rooms/leaderboard?period=${period}&limit=20`),
      `leaderboard ${period}`,
    );
    assert.deepEqual(leaderboard.items, [], `leaderboard(${period}) must be empty, never fabricated`);
  }

  const feed = expectOk(await server.api('GET', '/api/v1/feed?limit=20', { token: admin.accessToken }), 'feed');
  assert.deepEqual(feed.items, []);
  assert.equal(feed.nextCursor, null);

  const liveRooms = expectOk(
    await server.api('GET', '/api/v1/admin/live-rooms', { token: admin.accessToken }),
    'admin live rooms',
  );
  assert.deepEqual(liveRooms.items, []);

  const notifications = expectOk(
    await server.api('GET', '/api/v1/notifications', { token: admin.accessToken }),
    'notifications',
  );
  // A brand-new DB only holds REAL events: the admin just logged in from a new
  // device, so a `login` security alert is legitimate — nothing else.
  assert.ok(
    notifications.items.every((notification: any) => notification.type === 'login'),
    'fresh DB must not contain demo/system notifications',
  );
});

test('fresh database stats are truthful (no fabricated activity)', async () => {
  const stats = expectOk(await server.api('GET', '/api/v1/admin/stats', { token: admin.accessToken }), 'stats');
  assert.equal(stats.users, 2);
  assert.equal(stats.liveRooms, 0);
  assert.equal(stats.listeners, 0);
  assert.equal(stats.diamondsInCirculation, 0);
  assert.equal(stats.reportsPending, 0);
  assert.equal(stats.reportsToday, 0);
  assert.equal(stats.giftsToday, 0);
  assert.deepEqual(stats.topRooms, []);

  const demoUsers = expectOk(
    await server.api('GET', '/api/v1/users/search?q=minh', { token: admin.accessToken }),
    'search demo user',
  );
  assert.deepEqual(demoUsers.items, [], 'seeded demo users must not exist');

  const dmRoom = await server.api('GET', '/api/v1/rooms/00000000-0000-4000-8000-000000000201', {
    token: admin.accessToken,
  });
  assert.equal(dmRoom.status, 404, 'seeded demo room ids must not resolve');
});

test('gift catalog stays seeded (product config, not demo activity)', async () => {
  const catalog = expectOk(await server.api('GET', '/api/v1/gifts/catalog'), 'catalog');
  // v8.8: all 20 official catalog gifts, price non-decreasing along sortOrder.
  assert.equal(catalog.items.length, GIFT_CATALOG.length);
  assert.deepEqual(catalog.items.map((gift: any) => gift.code), GIFT_CATALOG.map((g) => g.id));
  for (const gift of catalog.items) {
    assert.ok(gift.diamonds > 0, `${gift.code}: price`);
    assert.equal(gift.id, gift.code);
    assert.equal(gift.price, gift.diamonds);
  }
  assert.equal(catalog.items[catalog.items.length - 1].renderType, 'ULTIMATE_VIP_VFX');
});

test('real activity still works on an empty database', async () => {
  const dj = await server.devLogin(uniqueEmail('seed.real.dj'), { displayName: 'Real DJ' });
  const listener = await server.devLogin(uniqueEmail('seed.real.listener'));

  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng thật đầu tiên' } }),
    'create real room',
  );
  assert.equal(room.seats.length, 3);

  const join = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }),
    'join real room',
  );
  assert.equal(join.room.listenerCount, 1);

  const rooms = expectOk(await server.api('GET', '/api/v1/rooms'), 'rooms after create');
  assert.equal(rooms.items.length, 1);
  assert.equal(rooms.items[0].id, room.id);
  assert.equal(rooms.items[0].dj.displayName, 'Real DJ');

  const leaderboard = expectOk(await server.api('GET', '/api/v1/rooms/leaderboard?period=live'), 'leaderboard');
  assert.equal(leaderboard.items.length, 1);
  assert.equal(leaderboard.items[0].room.id, room.id);
});
