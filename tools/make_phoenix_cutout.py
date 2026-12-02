"""Cut the phoenix sprite out of its baked-in black background.

## Why

`assets/gift3d/phuonghoang.webp` is RGBA but **fully opaque** (measured: alpha is
1.0 at every pixel, corners are the near-black `(5,3,11)`). Drawing it over the
ember sky therefore produced a hard black rectangle around the bird.

Unlike the Hằng Nga painting — which is a complete scene and is used as a
full-bleed backdrop — this one really is a *sprite*: a single bright subject
centred on flat black. So a luminance key is the correct tool here, and it works
well precisely because the background is dark and uniform.

Steps:
  1. alpha from Rec.709 luma with a soft knee, so the bird's glowing edges fade
     out instead of being cut with a hard line;
  2. a small blur to feather, then a gain so the solid body stays opaque;
  3. trim to content so the scene controls the on-screen size exactly.

Run: python tools/make_phoenix_cutout.py
"""
from __future__ import annotations

import os
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "app", "assets", "gift3d", "phuonghoang.webp")
DST = os.path.join(ROOT, "app", "assets", "gift3d", "phuonghoang_cutout.png")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    im = Image.open(SRC).convert("RGBA")
    arr = np.asarray(im).astype(np.float32) / 255.0
    rgb = arr[..., :3]

    luma = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]
    mx = rgb.max(axis=2)
    mn = rgb.min(axis=2)
    sat = np.where(mx > 1e-5, (mx - mn) / np.maximum(mx, 1e-5), 0.0)

    # The background is near-black (luma ≈ 0.014). The bird ranges from dark
    # orange (luma ≈ 0.25) to white-hot (luma ≈ 0.95), and it is always strongly
    # saturated, so combining luma with saturation catches the dim wing edges that
    # a pure luma key would eat.
    luma_key = np.clip((luma - 0.045) / 0.16, 0.0, 1.0)
    sat_key = np.clip((sat - 0.12) / 0.30, 0.0, 1.0) * np.clip((luma - 0.02) / 0.10, 0.0, 1.0)
    alpha = np.clip(np.maximum(luma_key, sat_key), 0.0, 1.0)

    # Feather, then boost so the body is solid.
    a_img = Image.fromarray((alpha * 255.0).astype(np.uint8), mode="L")
    a_img = a_img.filter(ImageFilter.GaussianBlur(radius=0.9))
    alpha = np.asarray(a_img).astype(np.float32) / 255.0
    alpha = np.clip(alpha * 1.35, 0.0, 1.0)

    out = np.dstack([rgb, alpha])
    img = Image.fromarray((out * 255.0).astype(np.uint8), mode="RGBA")

    bbox = img.getchannel("A").point(lambda v: 255 if v > 10 else 0).getbbox()
    if bbox:
        img = img.crop(bbox)

    img.save(DST, optimize=True)

    a = np.asarray(img.getchannel("A")).astype(np.float32) / 255.0
    print(f"wrote {DST}")
    print(f"  size        : {img.size[0]}x{img.size[1]}")
    print(f"  bytes       : {os.path.getsize(DST) // 1024} KB")
    print(f"  transparent : {(a < 0.05).mean() * 100:.1f} %")
    print(f"  opaque      : {(a > 0.95).mean() * 100:.1f} %")


if __name__ == "__main__":
    main()
