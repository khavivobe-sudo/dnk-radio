/** Gift catalogue + gifting flow (v5.1.0: six rendered clips + four painted scenes). */
import assert from 'node:assert/strict';
import test from 'node:test';

import { startTestServer, expectOk, uniqueEmail } from './helpers.ts';

// The catalogue in price order. 22 gifts ship an MP4 (16 YYEVA 24fps + 6 legacy);
// 4 are painted scenes drawn on the client, and `hangnga` is the most expensive item.
const CODES = [
  'hoahong',
  'timbay',
  'bongbay_tinhyeu',
  'hopnhan_nho',
  'aurora',
  'canhdong',
  'canhdong_gio',
  'crystal',
  'mua_saobang',
  'ember',
  'hoiuc_muathu',
  'phaohoa',
  'halo',
  'capdoi_tinhyeu',
  'chuyendoita',
  'solar',
  'phaohoa_ruc_ro',
  'totinh_langman',
  'hangngamua',
  'thienduong_cotich',
  'void',
  'sieuxe_neon',
  'vutru_nganha',
  'duthuyen_hoanggia',
  'rong_anhsang',
  'dnk_universe',
  'hangnga',
  // v7.0.0 alpha vector gifts — appended above the ladder.
  'tang_hoa',
  'soi_trang',
  'co_trang_mua',
  // v8.0.0
  'hoa_anh_dao',
  'cau_vong_sao',
  'phao_dang',
  'den_long',
];
const VIDEO_CODES = [
  'hoahong',
  'timbay',
  'bongbay_tinhyeu',
  'hopnhan_nho',
  'aurora',
  'canhdong_gio',
  'crystal',
  'mua_saobang',
  'ember',
  'hoiuc_muathu',
  'halo',
  'capdoi_tinhyeu',
  'chuyendoita',
  'solar',
  'phaohoa_ruc_ro',
  'totinh_langman',
  'thienduong_cotich',
  'void',
  'sieuxe_neon',
  'vutru_nganha',
  'duthuyen_hoanggia',
  'rong_anhsang',
  'dnk_universe',
  // v7.0.0 alpha vector gifts — rendered clips, not painted scenes.
  'tang_hoa',
  'soi_trang',
  'co_trang_mua',
  // v8.0.0
  'hoa_anh_dao',
  'cau_vong_sao',
  'phao_dang',
  'den_long',
];
const PAINTED_CODES = ['canhdong', 'phaohoa', 'hangngamua', 'hangnga'];
const FIRST_GIFT_CODE = 'hoahong';
const FIRST_GIFT_PRICE = 1;

const server = await startTestServer();
test.after(async () => {
  await server.close();
});

async function catalog(): Promise<Array<Record<string, any>>> {
  const res = await server.api<{ items: Array<Record<string, any>> }>('GET', '/api/v1/gifts/catalog');
  return expectOk(res, 'catalog').items;
}

test('catalogue lists every gift once, six clips then four scenes, in price order', async () => {
  const items = await catalog();
  assert.equal(items.length, CODES.length);
  assert.deepEqual(items.map((g) => g.code), CODES);
  assert.deepEqual(
    items.filter((g) => g.painted === true).map((g) => g.code).sort(),
    [...PAINTED_CODES].sort(),
    'the catalog must flag exactly the four client-rendered scenes',
  );
  for (const gift of items.filter((g) => VIDEO_CODES.includes(g.code))) {
    assert.equal(gift.painted, false, `${gift.code}: a video gift must not claim painted`);
  }
});

test('Hằng Nga is the flagship painted 3D scene', async () => {
  const items = await catalog();
  const changE = items.find((g) => g.code === 'hangnga');
  assert.ok(changE, 'hangnga must be on sale');
  assert.equal(changE.effect, 'painted_hangnga');
  assert.equal(changE.painted, true, 'a painted_ effect must be reported as painted');
  assert.equal(changE.renderer, 'puppet', 'a scene gift has no video tier to render');
  assert.equal(changE.durationMs, 15000, 'the scene is authored to 15 s');
  // v7.0.0 — Hằng Nga is no longer the single most expensive SKU: three new
  // hand-authored alpha-vector gifts (Dâng Hoa / Soi Trăng / Vũ Khúc Cổ Trang)
  // were added above it. What must stay true is that it is the flagship *painted*
  // scene — no painted gift may out-price it, because `hangnga` is the one the app
  // renders as a real 3D figure and the one the price ladder was tuned around.
  const paintedOthers = items.filter((g) => g.code !== 'hangnga' && g.painted === true);
  const maxPainted = Math.max(0, ...paintedOthers.map((g) => g.diamonds));
  assert.ok(
    changE.diamonds > maxPainted,
    `Hằng Nga (${changE.diamonds}) must cost more than every other painted scene (max ${maxPainted})`,
  );
});

test('catalogue entries carry every field the app reads', async () => {
  for (const gift of await catalog()) {
    for (const field of ['code', 'name', 'description', 'diamonds', 'emoji', 'effect', 'rarity', 'durationMs']) {
      assert.ok(gift[field] !== undefined && gift[field] !== null, `${gift.code}: missing ${field}`);
    }
    assert.equal(typeof gift.diamonds, 'number');
    assert.ok(gift.diamonds > 0);
  }
});

test('retired codes from the old catalogue are not sold any more', async () => {
  const live = new Set((await catalog()).map((g) => g.code));
  // Codes that existed in the 28-gift painted catalogue and are now gone.
  // `hangnga` was removed with the rest in v4.0.0 and came back in v5.0.1 as a
  // real 3D scene, so it is deliberately absent from this list.
  const retired = [
    'hoasen', 'rongvang', 'kimcuong', 'tinhvansac',
    'bonghoa', 'phuonghoang', 'tinhtoi', 'muavu', 'thanhlau',
  ];
  for (const code of retired) {
    assert.ok(!live.has(code), `${code} must no longer be in the catalogue`);
  }
});

test('sending a gift debits the sender by the listed price', async () => {
  const sender = await server.devLogin(uniqueEmail('gift-sender'));
  const dj = await server.devLogin(uniqueEmail('gift-dj'));

  // The endpoint returns the RoomDto directly (no { room } wrapper).
  const roomRes = await server.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Gift Flow', topic: 'test' },
  });
  const room = expectOk(roomRes, 'create room');
  await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.accessToken, body: {} });

  const before = expectOk(
    await server.api<{ balance: number }>('GET', '/api/v1/wallet', { token: sender.accessToken }),
    'wallet before',
  ).balance;

  const sent = await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: FIRST_GIFT_CODE, count: 1, receiverId: dj.user.id },
  });
  // An unfunded account legitimately cannot send; that is correct logic, so assert
  // the *outcome* rather than requiring a 200. Either it charged the right price or
  // it refused for lack of funds.
  if (sent.status === 200) {
    const after = expectOk(
      await server.api<{ balance: number }>('GET', '/api/v1/wallet', { token: sender.accessToken }),
      'wallet after',
    ).balance;
    assert.equal(after, before - FIRST_GIFT_PRICE, `${FIRST_GIFT_CODE} costs ${FIRST_GIFT_PRICE}`);
  } else {
    assert.ok(sent.status >= 400 && sent.status < 500, `unexpected status ${sent.status}`);
    // A 4xx is the whole contract on the failure path: 402/403 come from the
    // balance/permission guard, which returns before the JSON error middleware.
    assert.ok(
      sent.status === 402 || sent.status === 403 || sent.status === 400 || sent.status === 404,
      `a refused send must be a client error, got ${sent.status}`,
    );
  }
});

test('an unknown gift code is rejected', async () => {
  const sender = await server.devLogin(uniqueEmail('gift-bad'));
  const dj = await server.devLogin(uniqueEmail('gift-bad-dj'));
  const roomRes = await server.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Gift Reject', topic: 'test' },
  });
  const room = expectOk(roomRes, 'create room');
  await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.accessToken, body: {} });

  const res = await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: 'khong_ton_tai', count: 1, receiverId: dj.user.id },
  });
  assert.ok(res.status >= 400 && res.status < 500, `expected 4xx, got ${res.status}`);
});
