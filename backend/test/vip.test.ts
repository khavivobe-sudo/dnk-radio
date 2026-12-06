/** VIP 10-tier recharge economy + gift combo metadata integration tests (v8.0). */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';
import { luckyRoll } from '../src/services/gifts.ts';
import { awardVipRechargeDiamonds } from '../src/services/vip.ts';

let server: TestServer;
let admin: Session;
let dj: Session;
let whale: Session;
let room: any;

async function grantDiamonds(targetId: string, amount: number): Promise<void> {
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${targetId}/diamonds`, {
      token: admin.accessToken,
      body: { amount, note: 'vip test' },
    }),
    'grant diamonds',
  );
}

before(async () => {
  server = await startTestServer();
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  dj = await server.devLogin(uniqueEmail('vip.dj'), { displayName: 'VIP DJ' });
  whale = await server.devLogin(uniqueEmail('vip.whale'), { displayName: 'Cá Voi' });
  room = expectOk(await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng VIP' } }), 'room');
  await grantDiamonds(whale.user.id, 50_000);
});

after(async () => {
  await server.close();
});

async function giftPrice(code: string): Promise<number> {
  const cat = expectOk(await server.api('GET', '/api/v1/gifts/catalog'), 'catalog');
  const gift = (cat.items as any[]).find((g) => g.code === code);
  assert.ok(gift, `gift ${code} must exist in the catalogue`);
  return Number(gift.diamonds);
}

test('vip tiers are public (10 VIP levels) and hide raw VND/diamond thresholds', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/vip/tiers'), 'tiers');
  assert.equal(body.tiers.length, 11);
  assert.deepEqual(
    body.tiers.map((tier: any) => tier.level),
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
  );
  for (const tier of body.tiers) {
    assert.equal(tier.minPoints, undefined);
  }
});

test('a fresh account has no VIP recharges and member badge', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/vip/me', { token: whale.accessToken }), 'vip me');
  assert.equal(body.profile.rechargedDiamonds, 0);
  assert.equal(body.profile.tier.level, 0);
  assert.equal(body.profile.nextTier.level, 1);
  assert.equal(body.profile.discountPct, 0);
});

test('verified recharges unlock VIP tiers 1..10 while gifting tracks spend without discount arbitrage', async () => {
  // Credit 500 recharged diamonds -> VIP 5
  const transition = await awardVipRechargeDiamonds(server.runtime.db, whale.user.id, 500, 'test_recharge');
  assert.ok(transition);
  assert.equal(transition.tierAfter, 5);
  assert.equal(transition.upgraded, true);

  const me = expectOk(await server.api('GET', '/api/v1/vip/me', { token: whale.accessToken }), 'vip after');
  assert.equal(me.profile.tier.level, 5);
  assert.equal(me.profile.rechargedDiamonds, 500);
  assert.equal(me.profile.discountPct, 0);
  assert.equal(me.history.length, 1);
  assert.equal(me.history[0].tierAfter, 5);

  // Sending a gift charges exact listed price (0% discount, 0 promo bonus)
  const unit = await giftPrice('gift_campfire_meteor_vip');
  const before = expectOk(await server.api('GET', '/api/v1/wallet', { token: whale.accessToken }), 'wallet');
  const sent = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id, comboId: 'combo-test-1', comboSeq: 1 },
    }),
    'combo gift',
  );
  assert.equal(sent.event.discountPct, 0);
  assert.equal(sent.event.paidDiamonds, unit);
  assert.equal(sent.event.comboId, 'combo-test-1');
  assert.equal(sent.event.comboSeq, 1);
  assert.equal(sent.balance, before.diamonds - unit);
  assert.equal(sent.event.serverTimeMs > 0, true);
});

test('gift combos are folded into one idempotent event', async () => {
  const key = `combo-key-${Date.now()}`;
  const first = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      headers: { 'idempotency-key': key },
      body: { giftCode: 'gift_countryside_couple', receiverId: dj.user.id, count: 10, comboId: 'rapid-1', comboSeq: 1 },
    }),
    'combo first tick',
  );
  const replay = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      headers: { 'idempotency-key': key },
      body: { giftCode: 'gift_countryside_couple', receiverId: dj.user.id, count: 10, comboId: 'rapid-1', comboSeq: 1 },
    }),
    'combo replay',
  );
  assert.equal(replay.event.eventId, first.event.eventId);
  assert.equal(replay.balance, first.balance);
  assert.equal(replay.event.paidDiamonds, first.event.paidDiamonds);
});

test('vip leaderboard ranks verified VIP members and weekly spenders', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/vip/leaderboard?period=all'), 'leaderboard');
  assert.ok(body.entries.length >= 1);
  assert.equal(body.entries[0].user.id, whale.user.id);
  assert.equal(body.entries[0].user.vipTier, 5);
  assert.equal(body.entries[0].points, 500);

  const week = expectOk(await server.api('GET', '/api/v1/vip/leaderboard?period=week'), 'week leaderboard');
  assert.ok(week.entries.some((entry: any) => entry.user.id === whale.user.id));
});

test('user DTOs expose the VIP badge to other clients', async () => {
  const profile = expectOk(
    await server.api('GET', `/api/v1/users/${whale.user.id}`, { token: dj.accessToken }),
    'profile',
  );
  const user = profile.user ?? profile;
  assert.equal(user.vipTier, 5);
  assert.equal(user.vipPoints, 500);
});

test('lucky roll helper remains bounded and deterministic per event id', () => {
  process.env.GIFT_LUCK_MODE = 'always5';
  assert.deepEqual(luckyRoll('event-a'), { multiplier: 5, roll: 1 });
  process.env.GIFT_LUCK_MODE = 'always2';
  assert.deepEqual(luckyRoll('event-a'), { multiplier: 2, roll: 500 });
  process.env.GIFT_LUCK_MODE = 'off';
  assert.deepEqual(luckyRoll('event-a'), { multiplier: 1, roll: 0 });
  delete process.env.GIFT_LUCK_MODE;
  const first = luckyRoll('stable-event-id');
  const second = luckyRoll('stable-event-id');
  assert.deepEqual(first, second, 'same event id always rolls the same value');
  assert.ok([1, 2, 5].includes(first.multiplier));
  assert.ok(first.roll >= 0 && first.roll < 10_000);
});

test('realtime presence watch answers with an online snapshot', async () => {
  const socket: Socket = ioClient(server.baseUrl, {
    path: '/rt',
    transports: ['websocket'],
    auth: { token: whale.accessToken },
    reconnection: false,
    forceNew: true,
  });
  await new Promise<void>((resolve, reject) => {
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
  const snap = await new Promise<any>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('presence:state timeout')), 5000);
    socket.once('presence:state', (payload) => {
      clearTimeout(timer);
      resolve(payload);
    });
    socket.emit('presence:watch', { userIds: [whale.user.id, dj.user.id] });
  });
  assert.ok(Array.isArray(snap.states));
  assert.ok(snap.states.some((s: any) => s.userId === whale.user.id && s.online === true));
  socket.disconnect();
});
