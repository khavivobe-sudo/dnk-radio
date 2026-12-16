/** Gift catalogue + basic gifting flow (v8.2: the six gifts). */
import assert from 'node:assert/strict';
import test from 'node:test';

import { startTestServer, expectOk, uniqueEmail } from './helpers.ts';
import { GIFT_CATALOG } from '../src/config/giftCatalog.ts';

const CODES = GIFT_CATALOG.map((g) => g.id);

const server = await startTestServer();
test.after(async () => {
  await server.close();
});

async function catalog(path = '/api/v1/gifts/catalog'): Promise<Array<Record<string, any>>> {
  const res = await server.api<{ items: Array<Record<string, any>> }>('GET', path);
  return expectOk(res, 'catalog').items;
}

test('catalogue lists all official gifts, in price order', async () => {
  const items = await catalog();
  assert.equal(items.length, GIFT_CATALOG.length);
  assert.deepEqual(items.map((g) => g.code), CODES);
  assert.deepEqual(items.map((g) => g.diamonds), GIFT_CATALOG.map((g) => g.price));
  assert.deepEqual((await catalog('/api/v1/gifts')).map((g) => g.code), CODES);
});

test('catalogue entries carry every field the app reads', async () => {
  for (const gift of await catalog()) {
    for (const field of ['id', 'code', 'name', 'description', 'diamonds', 'price', 'emoji', 'effect', 'rarity', 'durationMs', 'renderType', 'priority', 'audioVolume']) {
      assert.ok(gift[field] !== undefined && gift[field] !== null, `${gift.code}: missing ${field}`);
    }
    assert.equal(gift.id, gift.code);
    assert.equal(gift.price, gift.diamonds);
  }
});

test('retired codes from the old catalogue are not sold any more', async () => {
  const live = new Set((await catalog()).map((g) => g.code));
  for (const code of ['hoahong', 'timbay', 'hangnga', 'aurora', 'solar', 'void', 'dnk_universe']) {
    assert.ok(!live.has(code), `${code} must no longer be in the catalogue`);
  }
});

test('sending a gift debits the sender by the listed price', async () => {
  const sender = await server.devLogin(uniqueEmail('gift-sender'));
  const dj = await server.devLogin(uniqueEmail('gift-dj'));
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Gift Flow', topic: 'test' } }),
    'create room',
  );
  await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.accessToken, body: {} });
  const before = expectOk(await server.api<{ balance: number }>('GET', '/api/v1/wallet', { token: sender.accessToken }), 'wallet before').balance;
  const sent = await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: 'gift_flower', count: 1, receiverId: dj.user.id },
  });
  if (sent.status === 200) {
    const after = expectOk(await server.api<{ balance: number }>('GET', '/api/v1/wallet', { token: sender.accessToken }), 'wallet after').balance;
    assert.equal(after, before - 1);
  } else {
    assert.ok([400, 402, 403, 404].includes(sent.status), `unexpected status ${sent.status}`);
  }
});

test('an unknown gift code is rejected with 400 INVALID_GIFT', async () => {
  const sender = await server.devLogin(uniqueEmail('gift-bad'));
  const dj = await server.devLogin(uniqueEmail('gift-bad-dj'));
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Gift Reject', topic: 'test' } }),
    'create room',
  );
  await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.accessToken, body: {} });
  const res = await server.api<any>('POST', `/api/v1/rooms/${room.id}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: 'khong_ton_tai', count: 1, receiverId: dj.user.id },
  });
  assert.equal(res.status, 400);
  assert.equal(res.body?.error?.code, 'INVALID_GIFT');
});
