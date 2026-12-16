/** v8.2 six-gift contract + v8.0.0 tiered room fee: catalog, POST /gifts/send, combo, gift:received, ledger balance, migration. */
import assert from 'node:assert/strict';
import test from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';

import { startTestServer, expectOk, uniqueEmail } from './helpers.ts';
import { GIFT_CATALOG } from '../src/config/giftCatalog.ts';
import { runMigrations } from '../src/db/migrations.ts';
import {
  GIFT_FREE_ROOM_THRESHOLD,
  GIFT_PLATFORM_FEE_RATE,
  resetGiftCombos,
  resetGiftNotificationWindow,
} from '../src/services/gifts.ts';
import { resetGiftPipelineStores } from '../src/services/giftPipeline/stores.ts';
import { resetGiftRateLimits } from '../src/services/giftPipeline/rateLimit.ts';

process.env.GIFT_COMBO_WINDOW_MS = '1200';
process.env.GIFT_LUCK_MODE = 'off';

const server = await startTestServer();
const sockets: Socket[] = [];
test.after(async () => {
  for (const s of sockets) s.disconnect();
  await server.close();
});
test.beforeEach(() => {
  resetGiftPipelineStores();
  resetGiftRateLimits();
  resetGiftNotificationWindow();
  resetGiftCombos();
});

async function fixture(label: string, diamonds = 5_000) {
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const dj = await server.devLogin(uniqueEmail(`${label}-dj`));
  const sender = await server.devLogin(uniqueEmail(`${label}-sender`));
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: `v73 ${label}` } }),
    'create room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: sender.accessToken, body: {} }), 'join');
  if (diamonds > 0) {
    expectOk(
      await server.api('POST', `/api/v1/admin/users/${sender.user.id}/diamonds`, {
        token: admin.accessToken,
        body: { amount: diamonds, note: 'v73' },
      }),
      'grant',
    );
  }
  const walletOf = async (u: { accessToken: string }) =>
    expectOk(await server.api<{ diamonds: number }>('GET', '/api/v1/wallet', { token: u.accessToken }), 'wallet').diamonds;
  return { admin, dj, sender, roomId: room.id, walletOf };
}

const send = (f: { sender: { accessToken: string }; dj: { user: { id: string } }; roomId: string }, body: Record<string, unknown>) =>
  server.api<Record<string, any>>('POST', '/api/v1/gifts/send', {
    token: f.sender.accessToken,
    body: { roomId: f.roomId, receiverId: f.dj.user.id, giftId: 'gift_flower', quantity: 1, ...body },
  });

test('catalog is all contract gifts (GET /gifts and /config)', async () => {
  const ids = GIFT_CATALOG.map((g) => g.id);
  const gifts = expectOk(await server.api<{ items: any[] }>('GET', '/api/v1/gifts'), 'gifts').items;
  assert.equal(gifts.length, GIFT_CATALOG.length);
  assert.deepEqual(gifts.map((g) => g.id), ids);
  const cfg = expectOk(await server.api<any>('GET', '/api/v1/config'), 'config');
  assert.deepEqual(cfg.gifts.map((g: any) => g.code), ids);
  for (const spec of GIFT_CATALOG) {
    const g = gifts.find((x) => x.id === spec.id);
    assert.equal(g.price, spec.price);
    assert.equal(g.renderType, spec.renderType);
    assert.equal(g.durationMs, spec.durationMs);
    assert.equal(g.priority, spec.priority);
    assert.equal(g.audioVolume, spec.audioVolume);
  }
});

test('invalid gift id and bad quantity are 400', async () => {
  const f = await fixture('invalid');
  const bad = await send(f, { giftId: 'hoahong' });
  assert.equal(bad.status, 400);
  assert.equal(bad.body.error.code, 'INVALID_GIFT');
  assert.equal((await send(f, { quantity: 0 })).status, 400);
  assert.equal((await send(f, { quantity: 100 })).status, 400);
});

test('insufficient coins is 402 INSUFFICIENT_COINS and charges nothing', async () => {
  const f = await fixture('poor', 0);
  const before = await f.walletOf(f.sender);
  const res = await send(f, { giftId: 'gift_campfire_meteor_vip', quantity: 99 });
  assert.equal(res.status, 402);
  assert.equal(res.body.error.code, 'INSUFFICIENT_COINS');
  assert.equal(await f.walletOf(f.sender), before);
});

test('clientRequestId replay returns the same result and charges once', async () => {
  const f = await fixture('idem');
  const before = await f.walletOf(f.sender);
  const body = { giftId: 'gift_bicycle', quantity: 3, clientRequestId: `req-${Date.now()}` };
  const first = expectOk(await send(f, body), 'first');
  const second = expectOk(await send(f, body), 'replay');
  assert.equal(first.ok, true);
  assert.equal(second.transactionId, first.transactionId);
  assert.equal(second.event.eventId, first.event.eventId);
  assert.equal(second.comboCount, first.comboCount);
  assert.equal(await f.walletOf(f.sender), before - 30);
  assert.equal(first.balance, before - 30);
  assert.equal(typeof first.serverTimestamp, 'number');
});

test('server-side combo counts quantity per key and resets after the TTL', async () => {
  const f = await fixture('combo');
  const a = expectOk(await send(f, { quantity: 2, clientRequestId: 'c1' }), 'a');
  assert.equal(a.comboKey, `${f.roomId}:${f.sender.user.id}:${f.dj.user.id}:gift_flower`);
  assert.equal(a.comboCount, 2);
  const b = expectOk(await send(f, { quantity: 3, clientRequestId: 'c2' }), 'b');
  assert.equal(b.comboCount, 5);
  // a different gift has its own combo
  const other = expectOk(await send(f, { giftId: 'gift_bicycle', clientRequestId: 'c3' }), 'other');
  assert.equal(other.comboCount, 1);
  await new Promise((r) => setTimeout(r, 1500));
  const c = expectOk(await send(f, { quantity: 1, clientRequestId: 'c4' }), 'after ttl');
  assert.equal(c.comboCount, 1, 'combo restarts after COMBO_WINDOW_MS');
});

test('receiver gets v8.0.0 tiered payout (0% fee under 60, 10% above) and ledger stays balanced', async () => {
  const f = await fixture('reward');
  const djBefore = await f.walletOf(f.dj);
  // First 100 💎 gift batch (10 x 10 💎 gift_fireworks) in a fresh room: first 60 💎 at 0% fee + remaining 40 💎 at 10% fee (4 💎) => 96 💎.
  const res1 = expectOk(await send(f, { giftId: 'gift_fireworks', quantity: 10, clientRequestId: 'r1' }), 'send 1');
  assert.equal(res1.event.paidDiamonds, 100);
  const expectedFirst = 100 - Math.ceil((100 - GIFT_FREE_ROOM_THRESHOLD) * GIFT_PLATFORM_FEE_RATE);
  const djAfter1 = await f.walletOf(f.dj);
  assert.equal(djAfter1 - djBefore, expectedFirst);
  assert.equal(djAfter1 - djBefore, 96);

  // Second 100 💎 gift batch once room total >= 60 💎: full 10% platform fee (10 💎) => 90 💎.
  const res2 = expectOk(await send(f, { giftId: 'gift_fireworks', quantity: 10, clientRequestId: 'r2' }), 'send 2');
  assert.equal(res2.event.paidDiamonds, 100);
  const djAfter2 = await f.walletOf(f.dj);
  assert.equal(djAfter2 - djAfter1, 100 - Math.ceil(100 * GIFT_PLATFORM_FEE_RATE));
  assert.equal(djAfter2 - djAfter1, 90);

  const audit = expectOk(await server.api<any>('GET', '/api/v1/admin/ledger/audit', { token: f.admin.accessToken }), 'audit');
  assert.equal(audit.ok, true);
});

test('gift:received is emitted once per send with the contract payload', async () => {
  const f = await fixture('socket');
  const listener = await server.devLogin(uniqueEmail('socket-listener'));
  expectOk(await server.api('POST', `/api/v1/rooms/${f.roomId}/join`, { token: listener.accessToken, body: {} }), 'join');
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token: listener.accessToken },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  sockets.push(socket);
  const received: any[] = [];
  socket.on('gift:received', (p) => received.push(p));
  await new Promise<void>((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('connect timeout')), 5000);
    socket.once('connect', () => {
      clearTimeout(t);
      resolve();
    });
  });
  const snapshot = new Promise((resolve) => socket.once('room:snapshot', resolve));
  socket.emit('room:join', { roomId: f.roomId });
  await snapshot;

  const res = expectOk(await send(f, { giftId: 'gift_fireworks', quantity: 2, clientRequestId: 's1' }), 'send');
  await new Promise((r) => setTimeout(r, 700));
  assert.equal(received.length, 1, 'exactly one gift:received per send');
  const p = received[0];
  assert.equal(p.roomId, f.roomId);
  assert.equal(p.eventId, res.event.eventId);
  assert.equal(p.giftId, 'gift_fireworks');
  assert.equal(p.gift.id, 'gift_fireworks');
  assert.equal(p.gift.renderType, 'FULLSCREEN_ALPHA_VFX');
  assert.equal(p.quantity, 2);
  assert.equal(p.comboKey, res.comboKey);
  assert.equal(p.comboCount, 2);
  assert.equal(typeof p.serverTimestamp, 'number');
  assert.deepEqual(Object.keys(p.sender).sort(), ['avatarUrl', 'displayName', 'id']);
  assert.equal(p.sender.id, f.sender.user.id);
  assert.equal(p.receiver.id, f.dj.user.id);

  // idempotent replay must not re-emit
  expectOk(await send(f, { giftId: 'gift_fireworks', quantity: 2, clientRequestId: 's1' }), 'replay');
  await new Promise((r) => setTimeout(r, 500));
  assert.equal(received.length, 1);
});

test('old gifts are disabled by the migration on an existing database', async () => {
  const db = server.runtime.db;
  const now = Date.now();
  await db.run(
    `INSERT INTO gifts (code, name, description, diamonds, emoji, effect, rarity, enabled, duration_ms, sort_order, created_at)
     VALUES ('legacy_rose', 'Legacy', '', 5, '', 'none', 'common', 1, 3000, 99, ?)
     ON CONFLICT (code) DO UPDATE SET enabled = 1`,
    [now],
  );
  // an existing-row of one of the six with stale values gets upgraded in place,
  // and a missing new catalog gift (e.g. v8.2 gift_forever_together on an older prod DB) is upserted cleanly.
  await db.run("UPDATE gifts SET diamonds = 7, render_type = 'COMBO_TOAST' WHERE code = 'gift_fireworks'");
  await db.run("DELETE FROM gifts WHERE code = 'gift_forever_together'");
  await runMigrations(db);
  const legacy = await db.one<{ enabled: number }>("SELECT enabled FROM gifts WHERE code = 'legacy_rose'");
  assert.ok(legacy, 'row is kept (history references it)');
  assert.equal(Number(legacy.enabled), 0);
  const fw = await db.one<{ diamonds: number; render_type: string; duration_ms: number; rarity: string; enabled: number }>(
    "SELECT diamonds, render_type, duration_ms, rarity, enabled FROM gifts WHERE code = 'gift_fireworks'",
  );
  assert.equal(Number(fw?.diamonds), 10);
  assert.equal(fw?.render_type, 'FULLSCREEN_ALPHA_VFX');
  assert.equal(Number(fw?.duration_ms), 8500);
  assert.equal(fw?.rarity, 'rare');
  assert.equal(Number(fw?.enabled), 1);
  const forever = await db.one<{ name: string; diamonds: number; render_type: string; duration_ms: number; sort_order: number; enabled: number }>(
    "SELECT name, diamonds, render_type, duration_ms, sort_order, enabled FROM gifts WHERE code = 'gift_forever_together'",
  );
  assert.ok(forever, 'gift_forever_together must be upserted idempotently by runMigrations');
  assert.equal(forever.name, 'Mãi Mãi Bên Nhau');
  assert.equal(Number(forever.diamonds), 10);
  assert.equal(forever.render_type, 'FULLSCREEN_ALPHA_VFX');
  assert.equal(Number(forever.duration_ms), 7800);
  assert.equal(Number(forever.sort_order), 3);
  assert.equal(Number(forever.enabled), 1);
  const gifts = expectOk(await server.api<{ items: any[] }>('GET', '/api/v1/gifts'), 'gifts').items;
  assert.equal(gifts.length, GIFT_CATALOG.length);
});
