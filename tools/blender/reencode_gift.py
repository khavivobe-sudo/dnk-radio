"""Re-run only the encoder against frames that are already on disk.

Rendering is the expensive half of the gift pipeline (minutes), and the encode is
the part most likely to need a fix (filter strings, tier sizing, the alpha
contract). This lets the encode be iterated in seconds without re-rendering, which
is how the hstack height mismatch was found and closed.

Run:  blender -b -P tools/blender/reencode_gift.py -- \
        --gift cau_vong_sao --frames 24 --fps 24 --width 750 --height 1334 \
        --out <dir containing frames/>
"""
from __future__ import annotations

import os
import sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)

# The render script is a script, not a library: exec it with our own argv so its
# argparse sees the same flags, then reuse its encoder.
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
src_path = os.path.join(here, "render_dnk_gift.py")
src = open(src_path, encoding="utf-8").read()
src = src.split('if __name__ == "__main__":')[0]

sys.argv = [src_path, "--", *argv]
namespace = {"__name__": "render_dnk_gift", "__file__": src_path}
exec(compile(src, src_path, "exec"), namespace)

frames_dir = os.path.join(namespace["OUT_DIR"], "frames")
if not os.path.isdir(frames_dir):
    print(f"RECODE no frames at {frames_dir}")
    raise SystemExit(1)

print(f"RECODE encoding from {frames_dir}")
namespace["encode_alpha_separated"](frames_dir, namespace["ARGS"].gift)
