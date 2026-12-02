"""Add the Blender-rendered gift `tinhvansac` to GIFT_SEED with video tiers.

Unlike every other gift in this catalogue, this one is **not** drawn by a
CustomPainter: it plays a pre-rendered MP4 through `GiftVideoEffect`. That is the
architecture the reference prompt calls for, and the app already supports it —
`GiftRenderAssets(renderer: 'video', tiers: {high, mid, low})` plus the
`/gift-assets/` static route.

The declared `bytes` are the real encoded file sizes (read from disk), not the
documented upper bounds the older entries use: the app pre-checks size before
caching, so a truthful number prevents a needless re-download.

Run: python tools/add_video_gift_seed.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = os.path.join(ROOT, "backend", "src", "db", "seed.ts")
ASSETS = os.path.join(ROOT, "gift-assets")


def file_size(name: str) -> int:
    path = os.path.join(ASSETS, name)
    if os.path.exists(path):
        return os.path.getsize(path)
    return 0


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    s = io.open(SEED, encoding="utf-8").read()
    if "code: 'tinhvansac'" in s:
        print("tinhvansac already seeded — nothing to do")
        return

    size_1080 = file_size("tinhvansac_1080.mp4")
    size_720 = file_size("tinhvansac_720.mp4")
    print(f"1080 tier: {size_1080/1024/1024:.2f} MB")
    print(f" 720 tier: {size_720/1024/1024:.2f} MB")
    if size_1080 == 0:
        print("WARNING: 1080 file not found — encode before seeding, sizes will be 0")

    entry = f"""
  // ===========================================================================
  // v3.11.0 — Blender-rendered gift.
  //
  // This gift is a **pre-rendered 4 s MP4**, not a CustomPainter. It is rendered
  // offline with `tools/blender/render_gift.py` (Cycles, volumetric-free backdrop
  // glow + bloom + dust, cinematic grades) and encoded to two tiers by
  // `tools/encode_gift_video.mjs`. The app simply plays it via `GiftVideoEffect`.
  //
  // Why video instead of live 3D: a phone cannot path-trace a nebula at 60 fps, and
  // the effects that make a render read as real (bloom, DoF, grade, grain) are
  // post-processes that cost nothing to bake. This is also exactly how the
  // reference clip — and TikTok gifts in general — are built.
  //
  // The clip loops: the last frame matches the first within 0.1 %, so a repeated
  // send has no visible seam.
  // ===========================================================================
  {{
    code: 'tinhvansac',
    name: 'Tinh vân sắc',
    description: 'Cổng năng lượng tím giữa tinh vân, bụi sao bay qua và quầng sáng loang ra.',
    diamonds: 899,
    emoji: '🔮',
    effect: 'video_gate',
    soundUrl: '/assets/audio/tinhtoi.wav',
    rarity: 'legendary',
    durationMs: 4000,
    sortOrder: 96,
    // Real measured sizes. `low` deliberately falls back to the painted scene so a
    // weak device still gets an effect instead of a stalled decoder.
    assetTiers: [
      {{ tier: 'high', renderer: 'video', videoFile: 'tinhvansac_1080.mp4', audioFile: null, bytes: {size_1080}, width: 1080, height: 1920, fps: 30 }},
      {{ tier: 'mid', renderer: 'video', videoFile: 'tinhvansac_720.mp4', audioFile: null, bytes: {size_720}, width: 720, height: 1280, fps: 30 }},
      {{ tier: 'low', renderer: 'puppet' }},
    ],
  }},
"""

    # Insert before the closing `];` of GIFT_SEED.
    seed_start = s.find("const GIFT_SEED")
    close = s.find("\n];", seed_start)
    assert close > seed_start, "GIFT_SEED closing not found"
    tail = s[:close]
    brace = tail.rfind("\n  },")
    assert brace > seed_start, "last seed entry not found"

    s = s[: brace + len("\n  },")] + entry + s[close:]
    io.open(SEED, "w", encoding="utf-8", newline="").write(s)

    codes = re.findall(
        r"code: '([a-z0-9_]+)'",
        s[s.find("const GIFT_SEED") : s.find("\n];", s.find("const GIFT_SEED"))],
    )
    print(f"seed now has {len(codes)} gifts; tinhvansac added at the end")


if __name__ == "__main__":
    main()
