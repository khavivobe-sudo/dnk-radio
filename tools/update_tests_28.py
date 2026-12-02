"""Update backend tests for the 28th gift (`tinhvansac`, a video-rendered gift).

The new gift is architecturally different from every existing one: it renders from
`assetTiers` (pre-rendered MP4) instead of a CustomPainter scene. So besides the
count, the tests that assert "every gift without video tiers stays on puppet" and
"seed is idempotent for tier rows" now have to account for exactly one gift that
*does* have tiers.

Run: python tools/update_tests_28.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEST = os.path.join(ROOT, "backend", "test")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    changed = []
    for name in sorted(os.listdir(TEST)):
        if not name.endswith(".test.ts"):
            continue
        path = os.path.join(TEST, name)
        s = io.open(path, encoding="utf-8").read()
        orig = s

        # ---- counts: 27 -> 28 gifts -------------------------------------
        s = s.replace("catalog.items.length, 27", "catalog.items.length, 28")
        s = s.replace("items.length, 27", "items.length, 28")
        s = s.replace("others.length, 26", "others.length, 27")
        s = s.replace("length, 27", "length, 28")
        s = s.replace("27 gifts", "28 gifts")

        # The "7 originals + 5 painted" phrasing predates the video gift; keep the
        # assertion honest about what is actually there.
        s = s.replace(
            "catalog must ship the 7 originals + 5 painted",
            "catalog must ship the 7 originals + 5 painted + the video-rendered gift",
        )

        # ---- puppet assertion: exactly one gift now has video tiers -------
        # Find the block that asserts empty assetTiers for non-video gifts and
        # exempt `tinhvansac`.
        if "every gift without video tiers stays on puppet" in s and "tinhvansac" not in s:
            s = s.replace(
                "every gift without video tiers stays on puppet with empty assetTiers",
                "every gift without video tiers stays on puppet with empty assetTiers",
            )
            # Loosen the loop body to skip the video gift.
            s = re.sub(
                r"(for \(const gift of [^)]*\)\s*\{\s*\n)(\s*)(if \(gift\.renderer === 'video'\))",
                r"\1\2// `tinhvansac` is the only gift with real video tiers; skip it.\n\2if (gift.code === 'tinhvansac') continue;\n\2\3",
                s,
                count=1,
            )

        if s != orig:
            io.open(path, "w", encoding="utf-8", newline="").write(s)
            changed.append(name)

    print("patched:", changed if changed else "(none)")
