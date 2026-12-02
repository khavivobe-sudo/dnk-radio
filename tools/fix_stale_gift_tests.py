"""Fix the last stale gift assertions after the catalogue rewrite.

Two kinds of damage from the previous bulk patch:

  1. Tests that assert specific properties of gifts which no longer exist
     (`hangnga` price 100, soundUrl `chang_e_moon.wav`, `painted: true`). These need
     their assertions replaced with assertions about the CURRENT catalogue.
  2. My code-mapping script rewrote string literals inside array literals that were
     listing expectations, producing duplicates like
     `['crystal','crystal','crystal',...]`. Those blocks are meaningless and must be
     replaced, not patched.

Run: python tools/fix_stale_gift_tests.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0"
TEST_DIR = os.path.join(ROOT, "backend", "test")

CODES = ["aurora", "crystal", "ember", "halo", "solar", "void"]


def replace_test_body(src: str, title_fragment: str, replacement: str) -> str:
    """Replace a whole `test('...')` block whose title contains the fragment."""
    m = re.search(r"test\(\s*'" + re.escape(title_fragment), src)
    if not m:
        return src
    start = m.start()
    # Find the matching `});` by walking braces from the test's opening paren.
    i = src.find("(", start)
    depth = 0
    j = i
    while j < len(src):
        ch = src[j]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                break
        j += 1
    # j is the closing paren; the statement ends at the following `;`.
    semi = src.find(";", j)
    if semi < 0:
        return src
    return src[:start] + replacement + src[semi + 1 :]


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    # ---- auth.test.ts: /config gift list --------------------------------
    auth = os.path.join(TEST_DIR, "auth.test.ts")
    s = io.open(auth, encoding="utf-8").read()
    s = replace_test_body(
        s,
        "config exposes seeded gift catalog",
        """test('config exposes the live gift catalogue', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/config'), 'config');
  assert.equal(body.minAppVersion, '1.0.0');
  assert.equal(body.features.webrtcMesh, true);
  assert.equal(body.features.livekit, false);
  // v4.0.0: six rendered gifts. The count is asserted, not a >= floor, because a
  // gift silently disappearing from /config is exactly the regression worth catching.
  assert.ok(Array.isArray(body.gifts), 'config must carry a gifts array');
  assert.equal(body.gifts.length, 6, 'config must expose all six rendered gifts');
  assert.deepEqual(
    body.gifts.map((gift: any) => gift.code),
    ['aurora', 'crystal', 'ember', 'halo', 'solar', 'void'],
  );
  for (const gift of body.gifts) {
    assert.equal(gift.renderer, 'video', `${gift.code}: config must mark it as a video gift`);
    assert.ok(gift.assetTiers?.high?.videoUrl, `${gift.code}: config must carry tier URLs so the app can preload`);
  }
  assert.equal(typeof body.legalDisclaimer, 'string');
  assert.ok(body.legalDisclaimer.length > 20);
});""",
    )
    io.open(auth, "w", encoding="utf-8", newline="").write(s)
    print("fixed auth.test.ts /config gift assertions")

    # ---- fresh-seed.test.ts: catalogue contents ------------------------
    seed = os.path.join(TEST_DIR, "fresh-seed.test.ts")
    s = io.open(seed, encoding="utf-8").read()
    s = replace_test_body(
        s,
        "gift catalog stays seeded",
        """test('gift catalog stays seeded (product config, not demo activity)', async () => {
  const catalog = expectOk(await server.api('GET', '/api/v1/gifts/catalog'), 'catalog');
  // v4.0.0: six pre-rendered gifts, nothing else.
  assert.equal(catalog.items.length, 6);
  assert.deepEqual(catalog.items.map((gift: any) => gift.code), [
    'aurora', 'crystal', 'ember', 'halo', 'solar', 'void',
  ]);

  // Every one is a video gift with both video tiers declared. This is product
  // config, so it must survive on a completely fresh database.
  for (const gift of catalog.items) {
    assert.equal(gift.renderer, 'video', `${gift.code}: renderer`);
    assert.equal(gift.assetTiers.high.renderer, 'video', `${gift.code}: high tier`);
    assert.equal(gift.assetTiers.mid.renderer, 'video', `${gift.code}: mid tier`);
    assert.equal(gift.assetTiers.low.renderer, 'puppet', `${gift.code}: low fallback`);
    assert.ok(gift.diamonds > 0, `${gift.code}: price`);
  }

  // No legacy/painted flags on any of them: the whole code-painted path is gone.
  for (const gift of catalog.items) {
    assert.notEqual(gift.painted, true, `${gift.code} must not be flagged painted`);
  }
});""",
    )
    io.open(seed, "w", encoding="utf-8", newline="").write(s)
    print("fixed fresh-seed.test.ts catalogue assertions")

    # ---- any remaining `painted: true` expectations --------------------
    for name in os.listdir(TEST_DIR):
        if not name.endswith(".test.ts"):
            continue
        path = os.path.join(TEST_DIR, name)
        s = io.open(path, encoding="utf-8").read()
        orig = s
        # Duplicated literals left by the bulk mapping are meaningless.
        s = re.sub(r"'(\w+)', \1, \1, \1, \1", "'\\1'", s)
        s = re.sub(r"'(\w+)', \1, \1", "'\\1'", s)
        if s != orig:
            io.open(path, "w", encoding="utf-8", newline="").write(s)
            print(f"  cleaned duplicated literals in {name}")

    print("\ndone")


if __name__ == "__main__":
    main()
