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
  // v6.5: twenty-three pre-rendered clips (17 YYEVA 24fps incl. dnk_universe + 6 legacy) + four painted scenes.
  // v7.0.0 added three alpha vector gifts (dâng hoa / soi trăng / vũ khúc cổ trang).
  assert.equal(catalog.items.length, 34);
  // Price ascending — the shop reads as a 3-tier Virtual Gift Ladder.
  assert.deepEqual(catalog.items.map((gift: any) => gift.code), [
    'hoahong', 'timbay', 'bongbay_tinhyeu', 'hopnhan_nho',
    'aurora', 'canhdong', 'canhdong_gio', 'crystal', 'mua_saobang', 'ember',
    'hoiuc_muathu', 'phaohoa', 'halo', 'capdoi_tinhyeu', 'chuyendoita', 'solar',
    'phaohoa_ruc_ro', 'totinh_langman', 'hangngamua', 'thienduong_cotich', 'void',
    'sieuxe_neon', 'vutru_nganha', 'duthuyen_hoanggia', 'rong_anhsang', 'dnk_universe',
    'hangnga',
    // v7.0.0 — three hand-authored alpha vector gifts, appended above the ladder.
    'tang_hoa', 'soi_trang', 'co_trang_mua',
    // v8.0.0 - four more alpha vector clips.
    'hoa_anh_dao', 'cau_vong_sao', 'phao_dang', 'den_long',
  ]);

  const videoGifts = catalog.items.filter((gift: any) => gift.painted !== true);
  assert.equal(videoGifts.length, 30, 'thirty of the thirty-four gifts are rendered clips');

  // Every rendered gift is a video gift with both video tiers declared. This is
  // product config, so it must survive on a completely fresh database.
  for (const gift of videoGifts) {
    assert.equal(gift.renderer, 'video', `${gift.code}: renderer`);
    assert.equal(gift.assetTiers.high.renderer, 'video', `${gift.code}: high tier`);
    assert.equal(gift.assetTiers.mid.renderer, 'video', `${gift.code}: mid tier`);
    assert.equal(gift.assetTiers.low.renderer, 'puppet', `${gift.code}: low fallback`);
    assert.ok(gift.diamonds > 0, `${gift.code}: price`);
    assert.notEqual(gift.painted, true, `${gift.code} must not be flagged painted`);
  }

  // The painted entries must keep that flag or the app would wait for a clip
  // that does not exist. They are also all full-screen moments, so every one
  // must be `legendary` — that is what arms the room-level fullscreen limiter.
  const painted = catalog.items.filter((gift: any) => gift.painted === true);
  assert.deepEqual(painted.map((gift: any) => gift.code),
    ['canhdong', 'phaohoa', 'hangngamua', 'hangnga']);
  for (const gift of painted) {
    assert.ok(gift.diamonds > 0, `${gift.code}: price`);
    assert.equal(gift.rarity, 'legendary', `${gift.code} must stay legendary or it bypasses the fullscreen limiter`);
  }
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
