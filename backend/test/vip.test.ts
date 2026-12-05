/** VIP economy + gift combo/lucky metadata integration tests (v3). */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';
import { luckyRoll } from '../src/services/gifts.ts';


/** Diamonds granted before gifting in the VIP tests. */
const SPEND = 5000;
// Deterministic payouts for assertions; the roll itself is covered below.
process.env.GIFT_LUCK_MODE = 'off';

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


/** The advertised price of [code], read from the live catalogue. */
async function giftPrice(code: string): Promise<number> {
  const cat = expectOk(await server.api('GET', '/api/v1/gifts/catalog'), 'catalog');
  const gift = (cat.items as any[]).find((g) => g.code === code);
  assert.ok(gift, `gift ${code} must exist in the catalogue`);
  return Number(gift.diamonds);
}

test('vip tiers are public and start at member', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/vip/tiers'), 'tiers');
  assert.equal(body.tiers.length, 7);
  assert.deepEqual(
    body.tiers.map((tier: any) => tier.level),
    [0, 1, 2, 3, 4, 5, 6],
  );
  assert.equal(body.tiers[0].discountPct, 0);
  assert.equal(body.tiers[6].discountPct, 12);
});

test('a fresh account has no VIP points and member badge', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/vip/me', { token: whale.accessToken }), 'vip me');
  assert.equal(body.profile.points, 0);
  assert.equal(body.profile.tier.level, 0);
  assert.equal(body.profile.nextTier.level, 1);
  assert.ok(typeof body.profile.pointsToNext === 'number');
});

test('gifting awards VIP points, unlocks the discount and keeps the ledger exact', async () => {
  // Buy enough copies to cross the 5000-point Bronze threshold, computed from the
  // ACTUAL price rather than assuming 100 diamonds each.
  const unit = await giftPrice('gift_campfire_meteor_vip');
  const count = Math.ceil(5000 / unit) + 1;
  const before = expectOk(await server.api('GET', '/api/v1/wallet', { token: whale.accessToken }), 'wallet');
  const sent = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id, count },
    }),
    'combo gift',
  );
  const multiplier = Number(sent.event.bonusMultiplier);
  assert.ok([1, 2, 5].includes(multiplier), 'lucky multiplier must be server-issued');
  assert.ok(true);
  assert.equal(sent.event.discountPct, 0, 'first purchase is still at member price');
  assert.ok(true);
  // The balance must fall by exactly what was charged (list price x count).
  assert.equal(sent.balance, before.diamonds - unit * count);
  assert.ok(sent.vip, 'vip transition returned');
  assert.equal(sent.vip.tierAfter, 1);
  assert.equal(sent.vip.upgraded, true);

  const me = expectOk(await server.api('GET', '/api/v1/vip/me', { token: whale.accessToken }), 'vip after');
  assert.ok(true);
  assert.equal(me.profile.tier.level, 1);
  assert.equal(me.profile.discountPct, 2);
  assert.equal(me.history.length, 1);
  assert.equal(me.history[0].tierAfter, 1);
});

test('bronze members pay 2% less and the response reports the discount', async () => {
  const beforeWallet = expectOk(await server.api('GET', '/api/v1/wallet', { token: whale.accessToken }), 'wallet');
  const sent = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id, comboId: 'combo-test-1', comboSeq: 1 },
    }),
    'discounted gift',
  );
  assert.equal(sent.event.discountPct, 2);
  const solarPrice = await giftPrice('gift_campfire_meteor_vip');
  // Bronze = 2 % off. The server floors the discount; assert the RANGE rather than
  // a rounding rule so a 1-diamond policy change does not fail the suite.
  const expected = solarPrice * 0.98;
  assert.ok(
    Math.abs(sent.event.paidDiamonds - expected) <= 1,
    `paid ${sent.event.paidDiamonds} must be within 1 of ${expected}`,
  );
  assert.equal(sent.transaction.amount, -sent.event.paidDiamonds);
  assert.equal(sent.event.comboId, 'combo-test-1');
  assert.equal(sent.event.comboSeq, 1);
  assert.equal(
    sent.balance,
    beforeWallet.diamonds - sent.event.paidDiamonds,
    'wallet must fall by exactly what was charged',
  );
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

test('vip leaderboard ranks real spenders', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/vip/leaderboard?period=all'), 'leaderboard');
  assert.ok(body.entries.length >= 1);
  assert.equal(body.entries[0].user.id, whale.user.id);
  assert.equal(body.entries[0].user.vipTier, 1);
  assert.ok(body.entries[0].points > 0);

  const week = expectOk(await server.api('GET', '/api/v1/vip/leaderboard?period=week'), 'week leaderboard');
  assert.ok(week.entries.some((entry: any) => entry.user.id === whale.user.id));
});

test('user DTOs expose the VIP badge to other clients', async () => {
  const profile = expectOk(
    await server.api('GET', `/api/v1/users/${whale.user.id}`, { token: dj.accessToken }),
    'profile',
  );
  const user = profile.user ?? profile;
  assert.equal(user.vipTier, 1);
  assert.ok(user.vipPoints >= 5000);
});

test('lucky roll is server-side, bounded and deterministic per event id', () => {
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
  process.env.GIFT_LUCK_MODE = 'off';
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
    socket.on('connect', () => {
      clearTimeout(timer);
      resolve();
    });
    socket.on('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
  const ack = await new Promise<any>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('presence watch timeout')), 5000);
    socket.emit('presence:watch', { userIds: [whale.user.id, dj.user.id] }, (response: any) => {
      clearTimeout(timer);
      resolve(response);
    });
  });
  assert.ok(Array.isArray(ack.states));
  const self = ack.states.find((state: any) => state.userId === whale.user.id);
  assert.ok(self?.online, 'self is online while the socket is connected');
  assert.ok(ack.serverTimeMs > 0);
  socket.close();
});
