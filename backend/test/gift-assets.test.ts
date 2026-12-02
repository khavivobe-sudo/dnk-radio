/**
 * Gift render-asset contract (v4.0.0).
 *
 * Every gift in the shop is a pre-rendered MP4 with two video tiers plus a puppet
 * fallback. These tests guard the failure mode that produces a *silently blank*
 * gift: a tier row pointing at a missing or malformed file. The app asks for the
 * URL, gets a 404, and plays nothing — no error reaches the user.
 */
import assert from 'node:assert/strict';
import { existsSync, statSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { startTestServer, expectOk } from './helpers.ts';

/// The 22 gifts that ship an MP4 (4 Small + 5 Medium + 7 Luxury YYEVA 24fps clips + 6 legacy clips).
/// The 4 painted scenes (`hangnga`, `hangngamua`, `phaohoa`, `canhdong`) are drawn on GPU.
const YYEVA_SMALL_CODES = ['hoahong', 'timbay', 'bongbay_tinhyeu', 'hopnhan_nho'];
const YYEVA_MEDIUM_CODES = ['canhdong_gio', 'mua_saobang', 'hoiuc_muathu', 'capdoi_tinhyeu', 'chuyendoita'];
const YYEVA_LUXURY_CODES = [
  'phaohoa_ruc_ro',
  'totinh_langman',
  'thienduong_cotich',
  'sieuxe_neon',
  'vutru_nganha',
  'duthuyen_hoanggia',
  'rong_anhsang',
  'dnk_universe',
  // v7.0.0 alpha vector gifts — all authored as full-screen luxury scenes.
  'tang_hoa',
  'soi_trang',
  'co_trang_mua',
  'hoa_anh_dao',
  'cau_vong_sao',
  'phao_dang',
  'den_long',
];
const YYEVA_CODES = [...YYEVA_SMALL_CODES, ...YYEVA_MEDIUM_CODES, ...YYEVA_LUXURY_CODES];

const CODES = [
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
  // v7.0.0 alpha vector gifts — all authored as full-screen luxury scenes.
  'tang_hoa',
  'soi_trang',
  'co_trang_mua',
  // v8.0.0
  'hoa_anh_dao',
  'cau_vong_sao',
  'phao_dang',
  'den_long',
];

const server = await startTestServer();
test.after(async () => {
  await server.close();
});

/** The directory `/gift-assets/*` is served from. */
/**
 * Where the served gift clips live.
 *
 * v7.1.0 — this is the **server** asset root (`gift-assets/`), not the mobile
 * bundle. The two used to be checked against the same directory because they
 * held the same files, but they deliberately diverge now:
 *
 *  * `gift-assets/` is what `GET /gift-assets/<file>` streams, and it holds every
 *    tier including the 1080p ones;
 *  * `apps/mobile/assets/gift-video/` is what ships *inside the APK*, and it was
 *    cut down to only the `_720` clips that `kBundledVapAssetPaths` actually
 *    plays (the 1080p variants were 17 MB of the download that no code read).
 *
 * So the catalog's tier declarations are validated against the served root, and
 * the bundle's contents are validated separately by the Flutter test
 * `vap_alpha_gifts_test.dart`.
 */
function giftAssetsDir(): string {
  const explicit = process.env.GIFT_ASSETS_DIR;
  if (explicit && explicit.trim()) return path.resolve(process.cwd(), explicit.trim());
  const serverDir = path.resolve(process.cwd(), '..', 'gift-assets');
  if (existsSync(serverDir)) return serverDir;
  return path.resolve(process.cwd(), '..', 'apps', 'mobile', 'assets', 'gift-video');
}

async function catalog(): Promise<Array<Record<string, any>>> {
  const res = await server.api<{ items: Array<Record<string, any>> }>('GET', '/api/v1/gifts/catalog');
  return expectOk(res, 'catalog').items;
}

/// Every gift the shop sells, in catalog order (price ascending across 3-tier ladder).
const ALL_CODES = [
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
  // v7.0.0 alpha vector gifts — all authored as full-screen luxury scenes.
  'tang_hoa',
  'soi_trang',
  'co_trang_mua',
  // v8.0.0
  'hoa_anh_dao',
  'cau_vong_sao',
  'phao_dang',
  'den_long',
];

test('catalogue lists every gift once, in price order', async () => {
  const items = await catalog();
  assert.deepEqual(items.map((g) => g.code), ALL_CODES);
});

test('every video gift has high + mid video tiers and a puppet low tier (24fps YYEVA / 30fps legacy)', async () => {
  const items = (await catalog()).filter((gift) => CODES.includes(gift.code));
  assert.equal(items.length, CODES.length);
  for (const gift of items) {
    assert.equal(gift.renderer, 'video', `${gift.code}: must render from video`);
    const tiers = gift.assetTiers;
    assert.ok(tiers && typeof tiers === 'object', `${gift.code}: assetTiers must be an object`);
    assert.deepEqual(Object.keys(tiers).sort(), ['high', 'low', 'mid'], `${gift.code}: tier set`);

    const expectedFps = YYEVA_CODES.includes(gift.code) ? 24 : 30;
    for (const name of ['high', 'mid']) {
      const tier = tiers[name];
      assert.equal(tier.renderer, 'video', `${gift.code}/${name}: renderer`);
      assert.match(
        String(tier.videoUrl),
        /^https?:\/\/.+\/gift-assets\/\w+_\d+\.mp4$/,
        `${gift.code}/${name}: videoUrl shape`,
      );
      assert.ok(tier.width > 0 && tier.height > 0, `${gift.code}/${name}: dimensions`);
      assert.equal(tier.width % 2, 0, `${gift.code}/${name}: even width required for yuv420p`);
      assert.equal(tier.height % 2, 0, `${gift.code}/${name}: even height required for yuv420p`);
      assert.equal(tier.fps, expectedFps, `${gift.code}/${name}: fps`);
      assert.ok(tier.bytes > 0, `${gift.code}/${name}: bytes must be the real file size`);
    }
    assert.equal(tiers.low.renderer, 'puppet', `${gift.code}: low tier must fall back to puppet`);
  }
});

test('every declared tier file exists on disk within strict Virtual Gift Ladder size budgets', () => {
  const dir = giftAssetsDir();
  const missing: string[] = [];
  for (const code of CODES) {
    const budgetBytes = YYEVA_SMALL_CODES.includes(code)
      ? 1_000_000
      : YYEVA_MEDIUM_CODES.includes(code)
        ? 2_000_000
        : 3_000_000;
    for (const res of ['1080', '720']) {
      const file = path.join(dir, `${code}_${res}.mp4`);
      if (!existsSync(file)) {
        missing.push(`${code}_${res}.mp4`);
        continue;
      }
      const size = statSync(file).size;
      assert.ok(size > 20_000, `${code}_${res}.mp4 is ${size} bytes — render incomplete?`);
      assert.ok(size <= budgetBytes, `${code}_${res}.mp4 is ${size} bytes — over ${budgetBytes} tier budget`);
    }
  }
  assert.equal(missing.length, 0, `missing asset files: ${missing.join(', ')}`);
});

test('prices rise along sortOrder and follow 3-tier ladder rarities & authored durations', async () => {
  const items = await catalog();
  const sorted = [...items].sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0));
  let previous = 0;
  for (const gift of sorted) {
    assert.ok(gift.diamonds > previous, `${gift.code}: price must rise along sortOrder`);
    previous = gift.diamonds;

    if (YYEVA_SMALL_CODES.includes(gift.code)) {
      assert.ok(['common', 'rare'].includes(gift.rarity), `${gift.code}: small tier must be common or rare`);
    } else if (YYEVA_MEDIUM_CODES.includes(gift.code)) {
      assert.equal(gift.rarity, 'epic', `${gift.code}: medium tier must be epic`);
    } else {
      assert.equal(gift.rarity, 'legendary', `${gift.code}: luxury/legacy tier must be legendary`);
    }

    const authoredDuration: Record<string, number> = {
      hoahong: 3000,
      timbay: 3500,
      bongbay_tinhyeu: 4000,
      hopnhan_nho: 4500,
      hangnga: 15000,
      hangngamua: 8000,
      phaohoa: 6000,
      canhdong: 12000,
      canhdong_gio: 5500,
      mua_saobang: 5500,
      hoiuc_muathu: 6000,
      capdoi_tinhyeu: 6000,
      chuyendoita: 6000,
      phaohoa_ruc_ro: 6500,
      totinh_langman: 7000,
      thienduong_cotich: 7500,
      sieuxe_neon: 7000,
      vutru_nganha: 7500,
      duthuyen_hoanggia: 7500,
      rong_anhsang: 8000,
      dnk_universe: 8000,
      // v7.0.0
      tang_hoa: 4500,
      soi_trang: 6000,
      co_trang_mua: 7500,
      // v8.0.0
      hoa_anh_dao: 4500,
      cau_vong_sao: 7000,
      phao_dang: 7500,
      den_long: 8000,
    };
    assert.equal(
      gift.durationMs,
      authoredDuration[gift.code] ?? 4000,
      `${gift.code}: unexpected duration`,
    );
  }
});

test('seed is idempotent: rerunning never duplicates tier rows', async () => {
  const { runSeed } = await import('../src/db/seed.ts');
  const db = server.runtime.db;
  const count = async (): Promise<number> => {
    const row = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM gift_asset_tiers');
    return Number(row?.c ?? 0);
  };
  assert.equal(await count(), 90, '30 video gifts x 3 tiers');
  await runSeed(db, server.runtime.config);
  await runSeed(db, server.runtime.config);
  assert.equal(await count(), 90, 'rerunning the seed must not duplicate rows');
});

test('declared byte sizes match the files on disk', async () => {
  const dir = giftAssetsDir();
  const items = (await catalog()).filter((gift) => CODES.includes(gift.code));
  assert.equal(items.length, CODES.length);
  for (const gift of items) {
    const file = path.join(dir, `${gift.code}_1080.mp4`);
    if (!existsSync(file)) continue;
    const actual = statSync(file).size;
    const declared = gift.assetTiers.high.bytes;
    assert.ok(
      Math.abs(actual - declared) <= 8192,
      `${gift.code}: catalog says ${declared} bytes but the file is ${actual} — reseed after re-encoding`,
    );
  }
});
