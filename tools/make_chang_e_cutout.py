"""Cut the painted Hằng Nga figure out of its dark backdrop.

## Why this step exists

`assets/brand/chang_e_art.png` is a lovely illustration, but it ships with a
**painted dark backdrop baked into the pixels**: the alpha channel is mostly
semi-transparent, so drawing it over the gift's own night sky produces a visible
grey rectangle with hard edges (measured: 3 % fully transparent, 22 % fully
opaque, the rest in between).

Rather than asking for new art, this script recovers a proper cutout:

  1. **Luminance key** — the backdrop is uniformly dark and low-saturation, while
     the figure (robe, gold, skin, lantern) is bright or saturated. For each pixel
     compute alpha from `max(luma_norm, sat_boost)`, then bias it so only the
     background goes transparent.
  2. **Spatial mask** — the illustration is centred; fade out a thin border band so
     no rectangle edge survives.
  3. **Edge feather** — a small blur on alpha removes the halo that a hard key
     leaves around hair and ribbon.
  4. **Alpha-trim** — crop to the remaining content so the scene controls the
     figure's on-screen height exactly.

Output: `assets/brand/chang_e_cutout.png` (RGBA, trimmed, feathered).

Run: python tools/make_chang_e_cutout.py
"""
from __future__ import annotations

import os
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "app", "assets", "brand", "chang_e_art.png")
DST = os.path.join(ROOT, "app", "assets", "brand", "chang_e_cutout.png")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    im = Image.open(SRC).convert("RGBA")
    w, h = im.size
    arr = np.asarray(im).astype(np.float32) / 255.0
    rgb = arr[..., :3]
    src_alpha = arr[..., 3]

    # --- 1) luminance + saturation key ------------------------------------
    # Rec. 709 luma.
    luma = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]
    mx = rgb.max(axis=2)
    mn = rgb.min(axis=2)
    sat = np.where(mx > 1e-5, (mx - mn) / np.maximum(mx, 1e-5), 0.0)

    # Background is dark (luma < ~0.22) and nearly neutral. A pixel is subject if
    # it is brighter than that OR strongly saturated (the gold and teal robes).
    luma_key = np.clip((luma - 0.18) / 0.42, 0.0, 1.0)
    sat_key = np.clip((sat - 0.22) / 0.35, 0.0, 1.0) * np.clip(luma / 0.25, 0.0, 1.0)
    key = np.maximum(luma_key, sat_key)

    # Keep whatever alpha the artist already had, but never let it re-add the box.
    alpha = np.clip(key * np.clip(src_alpha / 0.85, 0.0, 1.0), 0.0, 1.0)

    # --- 2) border falloff -------------------------------------------------
    # A soft rectangular window so the illustration's edges dissolve instead of
    # ending in a line.
    ys = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    xs = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :]
    edge = 0.085
    fade_x = np.clip(np.minimum(xs, 1.0 - xs) / edge, 0.0, 1.0)
    fade_y = np.clip(np.minimum(ys, 1.0 - ys) / edge, 0.0, 1.0)
    alpha *= np.minimum(fade_x, fade_y) ** 0.65

    # --- 3) feather the alpha ---------------------------------------------
    alpha_img = Image.fromarray((alpha * 255.0).astype(np.uint8), mode="L")
    alpha_img = alpha_img.filter(ImageFilter.GaussianBlur(radius=1.4))
    alpha = np.asarray(alpha_img).astype(np.float32) / 255.0

    # Slight gain so the core of the figure is fully opaque after the blur.
    alpha = np.clip(alpha * 1.22, 0.0, 1.0)

    out = np.dstack([rgb, alpha])
    img = Image.fromarray((out * 255.0).astype(np.uint8), mode="RGBA")

    # --- 4) trim to content -----------------------------------------------
    bbox = img.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    if bbox:
        img = img.crop(bbox)

    img.save(DST, optimize=True)

    a = np.asarray(img.getchannel("A")).astype(np.float32) / 255.0
    print(f"wrote {DST}")
    print(f"  size        : {img.size[0]}x{img.size[1]}")
    print(f"  bytes       : {os.path.getsize(DST) // 1024} KB")
    print(f"  transparent : {(a < 0.05).mean() * 100:.1f} %")
    print(f"  opaque      : {(a > 0.95).mean() * 100:.1f} %")
    print(f"  mean alpha  : {a.mean():.3f}")


if __name__ == "__main__":
    main()
