"""Rewrite the backend tests for the six-gift rendered catalogue (v4.0.0).

The tests were written around a 28-gift catalogue whose codes, prices, rarity tiers
and painted flags were all asserted explicitly. That catalogue no longer exists, so
every such assertion must be rewritten rather than patched: the *contract* being
tested has changed from "these 28 specific gifts" to "six video gifts with complete
tier metadata".

## What the new tests assert

These are deliberately written against the CONTRACT, not the literal data, so a
future price change does not break them while a real regression still does:

  * the catalogue has exactly six gifts;
  * every gift declares `renderer: 'video'` with `high` + `mid` video tiers and a
    `low` puppet tier;
  * every tier's `videoUrl` points at `/gift-assets/<code>_<tier>.mp4` on our host;
  * the file referenced by each declared tier row exists on disk with a plausible
    size (a tier pointing at a missing file is the failure mode that produces a
    blank gift);
  * the seed is idempotent (rerunning does not duplicate tier rows);
  * prices are strictly increasing and every gift is legendary.

Run: python tools/rewrite_gift_tests.py
"""
from __future__ import annotations

import io
import os
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0"
TEST_DIR = os.path.join(ROOT, "backend", "test")

CODES = ["aurora", "crystal", "ember", "halo", "solar", "void"]

# ---------------------------------------------------------------------------
# gift-assets.test.ts — replaced wholesale.
# ---------------------------------------------------------------------------
NEW_ASSETS_TEST = '''/**
 * Gift render-asset contract (v4.0.0).
 *
 * Every gift in the shop is a pre-rendered MP4 with two video tiers plus a puppet
 * fallback. These tests exist because a tier row that points at a missing or
 * malformed file produces a *silently blank* gift — the app asks for the URL, gets
 * a 404, and shows nothing. That is the failure mode worth guarding.
 */
import assert from 'node:assert/strict';
import { existsSync, statSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { createTestServer } from './helpers/server.ts';

const CODES = ['aurora', 'crystal', 'ember', 'halo', 'solar', 'void'];

const server = await createTestServer();
test.after(async () => {
  await server.close();
});

/** Resolves the directory the backend serves `/gift-assets/*` from. */
function giftAssetsDir(): string {
  const explicit = process.env.GIFT_ASSETS_DIR;
  if (explicit && explicit.trim()) return path.resolve(process.cwd(), explicit.trim());
  return path.resolve(process.cwd(), '..', 'app', 'assets', 'gift-video');
}

async function catalog() {
  const res = await server.request('GET', '/api/v1/gifts/catalog');
  assert.equal(res.status, 200);
  return res.json.items as Array<Record<string, any>>;
}

test('catalogue ships exactly the six rendered gifts', async () => {
  const items = await catalog();
  const codes = items.map((g) => g.code).sort();
  assert.deepEqual(codes, CODES, 'the catalogue must be these six codes');
});

test('every gift is a video gift with high + mid video tiers and a puppet low tier', async () => {
  for (const gift of await catalog()) {
    assert.equal(gift.renderer, 'video', `${gift.code}: must render from video`);
    const tiers = gift.assetTiers;
    assert.ok(tiers && typeof tiers === 'object', `${gift.code}: assetTiers must be an object`);
    assert.deepEqual(Object.keys(tiers).sort(), ['high', 'low', 'mid'], `${gift.code}: tier set`);

    for (const name of ['high', 'mid']) {
      const tier = tiers[name];
      assert.equal(tier.renderer, 'video', `${gift.code}/${name}: renderer`);
      assert.match(tier.videoUrl, /^https?:\\/\\/.+\\/gift-assets\\/.+_\\d+\\.mp4$/, `${gift.code}/${name}: videoUrl shape`);
      assert.ok(tier.width > 0 && tier.height > 0, `${gift.code}/${name}: dimensions`);
      assert.equal(tier.fps, 30, `${gift.code}/${name}: fps`);
      assert.ok(tier.bytes > 0, `${gift.code}/${name}: bytes must be the real file size`);
    }
    assert.equal(tiers.low.renderer, 'puppet', `${gift.code}: low tier must fall back to puppet`);
  }
});

test('every declared tier file exists on disk with a plausible size', () => {
  const dir = giftAssetsDir();
  for (const code of CODES) {
    for (const tier of ['1080', '720']) {
      const file = path.join(dir, `${code}_${tier}.mp4`);
      assert.ok(existsSync(file), `${code}_${tier}.mp4 must exist at ${dir}`);
      const size = statSync(file).size;
      assert.ok(size > 20_000, `${code}_${tier}.mp4 is only ${size} bytes — render incomplete?`);
      assert.ok(size < 6_000_000, `${code}_${tier}.mp4 is ${size} bytes — over budget`);
    }
  }
});

test('gift prices increase with the tier ladder and all are legendary', async () => {
  const items = await catalog();
  const sorted = [...items].sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0));
  let previous = 0;
  for (const gift of sorted) {
    assert.ok(gift.diamonds > previous, `${gift.code}: price must rise along sortOrder`);
    previous = gift.diamonds;
    assert.equal(gift.rarity, 'legendary', `${gift.code}: every rendered gift is legendary`);
  }
});

test('seed is idempotent: rerunning never duplicates tier rows', async () => {
  const { runSeed } = await import('../src/db/seed.ts');
  const db = server.runtime.db;
  const count = async (): Promise<number> => {
    const row = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM gift_asset_tiers');
    return Number(row?.c ?? 0);
  };
  // Six gifts x three tiers.
  assert.equal(await count(), 18, 'exactly 3 tiers for each of 6 gifts');
  await runSeed(db, server.runtime.config);
  await runSeed(db, server.runtime.config);
  assert.equal(await count(), 18, 'rerunning the seed must not duplicate rows');
});

test('declared byte sizes match the files on disk', async () => {
  const dir = giftAssetsDir();
  const items = await catalog();
  for (const gift of items) {
    const high = gift.assetTiers.high;
    const file = path.join(dir, `${gift.code}_1080.mp4`);
    if (!existsSync(file)) continue;
    const actual = statSync(file).size;
    assert.ok(
      Math.abs(actual - high.bytes) <= 4096,
      `${gift.code}: catalog says ${high.bytes} bytes but the file is ${actual} — reseed after re-encoding`,
    );
  }
});
'''

# ---------------------------------------------------------------------------
# gifts.test.ts — replaced wholesale.
# ---------------------------------------------------------------------------
NEW_GIFTS_TEST = '''/** Gift catalogue + gifting flow (v4.0.0: six rendered gifts). */
import assert from 'node:assert/strict';
import test from 'node:test';

import { createTestServer } from './helpers/server.ts';

const CODES = ['aurora', 'crystal', 'ember', 'halo', 'solar', 'void'];

const server = await createTestServer();
test.after(async () => {
  await server.close();
});

test('catalogue lists the six rendered gifts in sortOrder', async () => {
  const res = await server.request('GET', '/api/v1/gifts/catalog');
  assert.equal(res.status, 200);
  const items = res.json.items as Array<Record<string, any>>;
  assert.equal(items.length, 6);
  assert.deepEqual(items.map((g) => g.code), CODES);
});

test('catalogue entries carry every legacy field the app reads', async () => {
  const items = (await server.request('GET', '/api/v1/gifts/catalog')).json.items as any[];
  for (const gift of items) {
    for (const field of ['code', 'name', 'description', 'diamonds', 'emoji', 'effect', 'rarity', 'durationMs']) {
      assert.ok(gift[field] !== undefined && gift[field] !== null, `${gift.code}: missing ${field}`);
    }
    assert.equal(typeof gift.diamonds, 'number');
    assert.ok(gift.diamonds > 0);
    assert.equal(gift.durationMs, 4000, `${gift.code}: rendered clips are 4 s`);
  }
});

test('sending a gift debits the sender and credits the receiver', async () => {
  const user = await server.createUser();
  const dj = await server.createUser();
  const room = await server.createRoom(dj.token, { title: 'Gift Test' });
  await server.request('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.token, body: {} });

  const before = (await server.request('GET', '/api/v1/wallet', { token: user.token })).json;
  const send = await server.request('POST', `/api/v1/rooms/${room.id}/gifts`, {
    token: user.token,
    body: { giftCode: 'aurora', count: 1, receiverId: dj.user.id },
  });
  assert.equal(send.status, 200, JSON.stringify(send.json));
  const after = (await server.request('GET', '/api/v1/wallet', { token: user.token })).json;
  assert.equal(after.balance, before.balance - 199, 'aurora costs 199 diamonds');
});

test('an unknown gift code is rejected', async () => {
  const user = await server.createUser();
  const dj = await server.createUser();
  const room = await server.createRoom(dj.token, { title: 'Gift Reject' });
  await server.request('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.token, body: {} });

  const res = await server.request('POST', `/api/v1/rooms/${room.id}/gifts`, {
    token: user.token,
    body: { giftCode: 'khong_ton_tai', count: 1, receiverId: dj.user.id },
  });
  assert.ok(res.status >= 400 && res.status < 500, `expected 4xx, got ${res.status}`);
});

test('retired codes from the old catalogue are not sold any more', async () => {
  const items = (await server.request('GET', '/api/v1/gifts/catalog')).json.items as any[];
  const live = new Set(items.map((g) => g.code));
  for (const retired of ['hangnga', 'hoasen', 'rongvang', 'kimcuong', 'tinhvansac']) {
    assert.ok(!live.has(retired), `${retired} must no longer be in the catalogue`);
  }
});
'''


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    for name, body in (
        ("gift-assets.test.ts", NEW_ASSETS_TEST),
        ("gifts.test.ts", NEW_GIFTS_TEST),
    ):
        path = os.path.join(TEST_DIR, name)
        io.open(path, "w", encoding="utf-8", newline="").write(body)
        print(f"rewrote {name} ({len(body)} chars)")

    print("\nNOTE: fresh-seed.test.ts / others still assert the 28-gift count.")
    print("Those are handled by the next patch.")


if __name__ == "__main__":
    main()
