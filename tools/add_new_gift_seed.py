"""Add the five v3.8.0 animated gifts to the backend seed.

Every gift needs a row in `GIFT_SEED` (backend/src/db/seed.ts) or the client can
never send it: the catalog is served from the database, and the app resolves the
visual by `code`. This script appends the five new codes with prices, rarity and
duration chosen to sit in the existing price ladder.

Run once: python tools/add_new_gift_seed.py
"""
from __future__ import annotations

import io
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = os.path.join(ROOT, "backend", "src", "db", "seed.ts")

NEW_GIFTS = """
  // ===========================================================================
  // v3.8.0 - five new animated gifts (TikTok-Universe style scenes).
  //
  // Each is a three-layer cinematic composition built on the cinematic kit:
  // muavu (spring bough + blossom + butterflies), bienthung (glass sea with
  // rolling waves and light-fish), thanhlau (moonlit pagoda with lanterns and
  // cranes), phuongbay (phoenix rebuilt from individual feathers), tinhtoi (deep
  // starfield with a galaxy band and shooting stars).
  // ===========================================================================
  {
    code: 'muavu',
    name: 'Mùa xuân hoa nở',
    description: 'Cành mai nở rộ trong nắng xuân, cánh hoa bay và bướm lượn quanh.',
    diamonds: 129,
    emoji: '🌸',
    effect: 'painted_spring',
    soundUrl: '/assets/audio/muavu.wav',
    rarity: 'rare',
    durationMs: 12000,
    sortOrder: 91,
  },
  {
    code: 'bienthung',
    name: 'Biển thủy tinh',
    description: 'Sóng biển trong vắt cuộn ba lớp dưới hoàng hôn, cá ánh sáng bơi bên dưới.',
    diamonds: 349,
    emoji: '🌊',
    effect: 'painted_glass_sea',
    soundUrl: '/assets/audio/bienthung.wav',
    rarity: 'epic',
    durationMs: 12000,
    sortOrder: 92,
  },
  {
    code: 'thanhlau',
    name: 'Thánh lầu nguyệt',
    description: 'Ngôi tháp cổ sáu tầng toả sáng dưới trăng, hạc bay ngang trời đêm.',
    diamonds: 549,
    emoji: '🏯',
    effect: 'painted_pagoda',
    soundUrl: '/assets/audio/thanhlau.wav',
    rarity: 'epic',
    durationMs: 13000,
    sortOrder: 93,
  },
  {
    code: 'phuongbay',
    name: 'Phượng bay giữa trời',
    description: 'Phượng hoàng tung cánh giữa biển lửa, từng sợi lông rực cháy.',
    diamonds: 799,
    emoji: '🔥',
    effect: 'painted_phoenix_flight',
    soundUrl: '/assets/audio/phuongbay.wav',
    rarity: 'legendary',
    durationMs: 13000,
    sortOrder: 94,
  },
  {
    code: 'tinhtoi',
    name: 'Tinh tú tối',
    description: 'Bầu trời đêm sâu thẳm với dải ngân hà, tinh vân và sao băng vụt sáng.',
    diamonds: 1499,
    emoji: '🌌',
    effect: 'painted_starfield',
    soundUrl: '/assets/audio/tinhtoi.wav',
    rarity: 'legendary',
    durationMs: 14000,
    sortOrder: 95,
  },
"""


def main() -> None:
    s = io.open(SEED, encoding="utf-8").read()

    existing = set(re.findall(r"code: '([a-z0-9_]+)'", s[s.find("const GIFT_SEED") : s.find("\n];", s.find("const GIFT_SEED"))]))
    print("gifts already seeded:", len(existing))

    to_add = [c for c in ("muavu", "bienthung", "thanhlau", "phuongbay", "tinhtoi") if c not in existing]
    if not to_add:
        print("nothing to add")
        return

    # Insert before the closing `];` of the GIFT_SEED array: find the LAST `\n];`
    # that follows `const GIFT_SEED`.
    seed_start = s.find("const GIFT_SEED")
    assert seed_start > 0, "GIFT_SEED not found"
    close = s.find("\n];", seed_start)
    assert close > seed_start, "GIFT_SEED closing not found"

    # Walk back to the last object's closing "}," so the insertion keeps the comma
    # structure valid.
    tail = s[:close]
    brace = tail.rfind("\n  },")
    assert brace > seed_start, "last seed entry not found"

    s = s[: brace + len("\n  },")] + NEW_GIFTS + s[close:]
    io.open(SEED, "w", encoding="utf-8", newline="").write(s)

    codes = re.findall(
        r"code: '([a-z0-9_]+)'",
        s[s.find("const GIFT_SEED") : s.find("\n];", s.find("const GIFT_SEED"))],
    )
    print(f"seed now has {len(codes)} gifts")
    print("added:", to_add)
    print(codes)


if __name__ == "__main__":
    main()
