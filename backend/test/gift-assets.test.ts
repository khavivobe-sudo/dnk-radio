/**
 * Gift catalogue contract (v8.2: six gifts, client-bundled assets).
 *
 * The old server-hosted MP4 clips under `gift-assets/` are retired: the catalogue
 * no longer advertises any render tier, and nothing here requires those files to
 * exist on disk. The `/gift-assets` static route stays mounted (404 when missing).
 */
import assert from 'node:assert/strict';
import test from 'node:test';

import { startTestServer, expectOk } from './helpers.ts';
import { GIFT_CATALOG } from '../src/config/giftCatalog.ts';

const server = await startTestServer();
test.after(async () => {
  await server.close();
});

async function catalog(): Promise<Array<Record<string, any>>> {
  const res = await server.api<{ items: Array<Record<string, any>> }>('GET', '/api/v1/gifts/catalog');
  return expectOk(res, 'catalog').items;
}

test('catalogue lists exactly the six gifts in sortOrder with no server video tiers', async () => {
  const items = await catalog();
  assert.deepEqual(items.map((g) => g.code), GIFT_CATALOG.map((g) => g.id));
  for (const gift of items) {
    assert.deepEqual(gift.assetTiers ?? {}, {}, `${gift.code}: no server-hosted tiers any more`);
    assert.notEqual(gift.renderer, 'video', `${gift.code}: must not depend on an MP4`);
    assert.equal(gift.minAppVersion ?? null, null);
  }
});

test('prices rise along sortOrder and durations/priorities follow the contract', async () => {
  const items = await catalog();
  const sorted = [...items].sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0));
  let previous = 0;
  for (const gift of sorted) {
    assert.ok(gift.diamonds >= previous, `${gift.code}: price must stay non-decreasing along sortOrder`);
    previous = gift.diamonds;
    const spec = GIFT_CATALOG.find((g) => g.id === gift.code)!;
    assert.equal(gift.durationMs, spec.durationMs);
    assert.equal(gift.priority, spec.priority);
    assert.equal(gift.renderType, spec.renderType);
    assert.equal(gift.audioVolume, spec.audioVolume);
  }
});

test('seed is idempotent: rerunning never duplicates gifts or tier rows', async () => {
  const { runSeed } = await import('../src/db/seed.ts');
  const db = server.runtime.db;
  const count = async (sql: string): Promise<number> => Number((await db.one<{ c: number }>(sql))?.c ?? 0);
  assert.equal(await count('SELECT COUNT(*) AS c FROM gift_asset_tiers'), 0);
  const enabledBefore = await count('SELECT COUNT(*) AS c FROM gifts WHERE enabled = 1');
  await runSeed(db, server.runtime.config);
  await runSeed(db, server.runtime.config);
  assert.equal(await count('SELECT COUNT(*) AS c FROM gift_asset_tiers'), 0);
  assert.equal(await count('SELECT COUNT(*) AS c FROM gifts WHERE enabled = 1'), enabledBefore);
  assert.equal(enabledBefore, GIFT_CATALOG.length);
});

test('/gift-assets does not need any files: unknown clip is a clean 404', async () => {
  const res = await fetch(`${server.baseUrl}/gift-assets/does_not_exist_720.mp4`);
  assert.equal(res.status, 404);
});
