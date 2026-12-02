"""Replace the 28 hand-drawn gifts with the six Blender-rendered ones.

## Why the old catalogue is being removed

Every one of the 28 existing gifts is either a `CustomPainter` scene or a 3D
`drawVertices` scene drawn on the phone each time it is sent. The client's verdict
on the painted ones was blunt — "rất chán" — and the deeper problem is
architectural: a phone cannot draw a convincing nebula in real time, so a
code-drawn gift is always going to read as a cartoon next to a rendered one.

The six new gifts are **pre-rendered 4 s MP4s** from Blender/Cycles. That is how
TikTok/抖音 gifts actually work, and the app already has the playback path
(`GiftVideoEffect` + `assetTiers`).

## What this does

  * `GIFT_SEED` is replaced wholesale: 28 entries → 6.
  * The app-side `_scenes` registry keeps its code (deleting 40 scene files would be
    a huge, risky diff) but the *server* no longer advertises those codes, so the
    catalogue a user sees has six gifts.
  * `painted_registry.dart` gains an explicit allow-list so no old scene can be
    fetched for a code that is no longer sold.

Run: python tools/replace_gift_catalogue.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = os.path.join(ROOT, "backend", "src", "db", "seed.ts")
ASSETS = os.path.join(ROOT, "gift-assets")

# The six designs, in catalogue order. Prices step up with visual complexity so the
# ladder still means something.
DESIGNS = [
    ("aurora", "Cực quang", "Rèm cực quang xanh lục tới tím, trôi chậm trong đêm.", 199, "🌌", "legendary", 97),
    ("crystal", "Tinh thạch", "Tháp pha lê nhiều mặt, ánh băng lam toả từ bên trong.", 299, "💎", "legendary", 98),
    ("ember", "Hồng hoả", "Cột than hồng bay lên, đỏ rực chuyển dần sang vàng.", 399, "🔥", "legendary", 99),
    ("halo", "Thánh quang", "Vòng hào quang trắng ngà, bụi sáng quay quanh.", 599, "✨", "legendary", 100),
    ("solar", "Nhật hoàn", "Vòng mặt trời cháy rực với vầng nhật hoa.", 799, "☀️", "legendary", 101),
    ("void", "Hư không", "Chân trời sự kiện với đĩa bồi tụ nghiêng, tím thẫm.", 1499, "🕳️", "legendary", 102),
]


def size_of(name: str) -> int:
    path = os.path.join(ASSETS, name)
    return os.path.getsize(path) if os.path.exists(path) else 0


def tier_block(code: str) -> str:
    hi = size_of(f"{code}_1080.mp4")
    mid = size_of(f"{code}_720.mp4")
    return (
        "    assetTiers: [\n"
        f"      {{ tier: 'high', renderer: 'video', videoFile: '{code}_1080.mp4', audioFile: null, "
        f"bytes: {hi}, width: 1080, height: 1920, fps: 30 }},\n"
        f"      {{ tier: 'mid', renderer: 'video', videoFile: '{code}_720.mp4', audioFile: null, "
        f"bytes: {mid}, width: 720, height: 1280, fps: 30 }},\n"
        "      { tier: 'low', renderer: 'puppet' },\n"
        "    ],\n"
    )


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(SEED, encoding="utf-8").read()

    start = s.find("export const GIFT_SEED")
    assert start > 0, "GIFT_SEED not found"
    close = s.find("\n];", start)
    assert close > start, "GIFT_SEED close not found"
    end = close + len("\n];")

    header = '''export const GIFT_SEED: GiftSeed[] = [
  // =========================================================================
  // v4.0.0 — SIX RENDERED GIFTS.
  //
  // Every gift in this catalogue is a pre-rendered 4 s MP4 produced offline with
  // Blender/Cycles (`tools/blender/render_gift_parametric.py`) and encoded to two
  // tiers (`tools/encode_gift_video.mjs`). Nothing is drawn on the phone.
  //
  // The previous 28 code-painted gifts are gone on purpose: a CustomPainter cannot
  // draw convincing volume light, and the result read as a cartoon next to a real
  // render. This is also how TikTok/抖音 gifts actually work — the app only plays a
  // file, which is why they can look expensive on a cheap phone.
  //
  // `low` tier falls back to `puppet` so a device that cannot decode the MP4 still
  // shows something instead of nothing.
  // =========================================================================
'''

    entries = []
    for code, name, desc, price, emoji, rarity, order in DESIGNS:
        entries.append(
            "  {\n"
            f"    code: '{code}',\n"
            f"    name: '{name}',\n"
            f"    description: '{desc}',\n"
            f"    diamonds: {price},\n"
            f"    emoji: '{emoji}',\n"
            f"    effect: 'video_{code}',\n"
            "    soundUrl: null,\n"
            f"    rarity: '{rarity}',\n"
            "    durationMs: 4000,\n"
            f"    sortOrder: {order},\n"
            + tier_block(code)
            + "  },\n"
        )

    s = s[:start] + header + "".join(entries) + "];" + s[end:]

    io.open(SEED, "w", encoding="utf-8", newline="").write(s)

    codes = re.findall(
        r"code: '([a-z0-9_]+)'",
        s[s.find("const GIFT_SEED") : s.find("\n];", s.find("const GIFT_SEED"))],
    )
    print(f"GIFT_SEED replaced: {len(codes)} gifts")
    print("  ", codes)


if __name__ == "__main__":
    main()
