#!/usr/bin/env python3
"""
Generate 14 crisp 256x256 luminous gift icons + 14 studio AAC-LC .m4a tracks
for DNK Radio v8.8.0 (zero external bloat, -movflags +faststart, baked fades,
-17 LUFS mastering with 1-3.5 kHz voice-headroom scoop).
"""
import math
import os
import subprocess
import tempfile
import wave
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ICONS_DIR = ROOT / "apps" / "mobile" / "assets" / "gifts" / "icons"
AUDIO_DIR = ROOT / "apps" / "mobile" / "assets" / "gifts" / "audio"

ICONS_DIR.mkdir(parents=True, exist_ok=True)
AUDIO_DIR.mkdir(parents=True, exist_ok=True)

SR = 44100


# ==============================================================================
# 1. LUMINOUS 256x256 ICON GENERATOR (pure black bg for removeBlackBackground)
# ==============================================================================
def new_canvas():
    return Image.new("RGB", (256, 256), (0, 0, 0))


def add_radial_glow(img: Image.Image, cx: float, cy: float, radius: float, color: tuple, intensity: float = 1.0):
    arr = np.array(img, dtype=np.float32)
    yy, xx = np.mgrid[0:256, 0:256]
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / max(1.0, radius)
    falloff = np.clip(1.0 - dist, 0.0, 1.0) ** 2.2 * intensity
    for c in range(3):
        arr[:, :, c] = np.clip(arr[:, :, c] + color[c] * falloff, 0, 255)
    return Image.fromarray(arr.astype(np.uint8))


def add_star_sparkle(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float, color: tuple):
    pts = [
        (cx, cy - r),
        (cx + r * 0.22, cy - r * 0.22),
        (cx + r, cy),
        (cx + r * 0.22, cy + r * 0.22),
        (cx, cy + r),
        (cx - r * 0.22, cy + r * 0.22),
        (cx - r, cy),
        (cx - r * 0.22, cy - r * 0.22),
    ]
    draw.polygon(pts, fill=color)


def bloom_composite(base: Image.Image, fg: Image.Image, blur_r: float = 9.0, gain: float = 0.75):
    glow = fg.filter(ImageFilter.GaussianBlur(radius=blur_r))
    a = np.array(base, dtype=np.float32)
    b = np.array(fg, dtype=np.float32)
    g = np.array(glow, dtype=np.float32)
    out = np.clip(a + b + g * gain, 0, 255).astype(np.uint8)
    return Image.fromarray(out)


def draw_icon_raindrop():
    bg = add_radial_glow(new_canvas(), 128, 134, 96, (50, 160, 255), 0.7)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Teardrop
    pts = []
    for i in range(64):
        t = i / 64.0 * 2 * math.pi
        x = 128 + 46 * math.sin(t) * (0.65 + 0.35 * math.sin(t / 2))
        y = 148 - 64 * math.cos(t) - 18 * (1 - math.cos(t)) * 0.2
        pts.append((x, y))
    # Cleaner teardrop polygon
    drop = [(128, 52)]
    for i in range(1, 32):
        u = i / 32.0
        w = 48 * math.sin(u * math.pi * 0.85) ** 0.8
        y = 52 + u * 136
        drop.append((128 + w, y))
    for i in range(31, 0, -1):
        u = i / 32.0
        w = 48 * math.sin(u * math.pi * 0.85) ** 0.8
        y = 52 + u * 136
        drop.append((128 - w, y))
    d.polygon(drop, fill=(80, 195, 255), outline=(210, 245, 255), width=3)
    d.ellipse([104, 118, 126, 152], fill=(205, 245, 255))
    # Water ripple rings at bottom
    d.ellipse([66, 182, 190, 212], outline=(110, 225, 255), width=4)
    d.ellipse([88, 188, 168, 206], outline=(210, 250, 255), width=3)
    add_star_sparkle(d, 164, 84, 14, (235, 252, 255))
    return bloom_composite(bg, fg, 10, 0.7)


def draw_icon_phin_coffee():
    bg = add_radial_glow(new_canvas(), 128, 140, 100, (255, 165, 65), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Saucer
    d.ellipse([54, 186, 202, 212], fill=(195, 140, 82), outline=(255, 215, 145), width=3)
    # Glass cup
    d.polygon([(78, 118), (178, 118), (164, 192), (92, 192)], fill=(140, 72, 32), outline=(255, 210, 150), width=4)
    # Coffee crema top
    d.ellipse([78, 110, 178, 128], fill=(235, 165, 85), outline=(255, 232, 185), width=2)
    # Cup handle
    d.arc([168, 130, 202, 172], -90, 90, fill=(255, 215, 155), width=6)
    # Aluminum Phin filter on top
    d.polygon([(82, 74), (174, 74), (166, 110), (90, 110)], fill=(210, 222, 238), outline=(255, 246, 220), width=3)
    d.rounded_rectangle([72, 66, 184, 76], radius=4, fill=(242, 246, 255))
    d.ellipse([118, 56, 138, 68], fill=(255, 230, 165))
    # Steam wisps
    for sx in (104, 128, 152):
        d.arc([sx - 10, 30, sx + 10, 62], 110, 260, fill=(255, 235, 195), width=3)
    return bloom_composite(bg, fg, 9, 0.7)


def draw_icon_dew_rose():
    bg = add_radial_glow(new_canvas(), 128, 120, 96, (255, 70, 125), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Stem & leaves
    d.line([(128, 146), (128, 218)], fill=(65, 195, 110), width=7)
    d.polygon([(128, 184), (82, 162), (96, 192)], fill=(75, 210, 120))
    d.polygon([(128, 172), (174, 152), (162, 184)], fill=(75, 210, 120))
    # Outer rose petals
    for ang, r, col in [
        (-0.8, 52, (215, 38, 92)),
        (0.8, 52, (215, 38, 92)),
        (0.0, 56, (245, 58, 118)),
        (-0.45, 40, (255, 108, 158)),
        (0.45, 40, (255, 108, 158)),
    ]:
        cx = 128 + math.sin(ang) * 24
        cy = 104 - math.cos(ang) * 10
        d.ellipse([cx - r * 0.78, cy - r * 0.72, cx + r * 0.78, cy + r * 0.72], fill=col, outline=(255, 195, 220), width=2)
    # Inner spiral core
    d.ellipse([104, 82, 152, 124], fill=(255, 155, 195), outline=(255, 235, 245), width=2)
    d.arc([110, 88, 146, 118], 20, 300, fill=(255, 245, 250), width=3)
    # Dew drops
    d.ellipse([90, 96, 102, 108], fill=(220, 250, 255))
    d.ellipse([152, 112, 162, 122], fill=(220, 250, 255))
    add_star_sparkle(d, 172, 72, 14, (255, 245, 220))
    return bloom_composite(bg, fg, 9, 0.75)


def draw_icon_firefly_lamp():
    bg = add_radial_glow(new_canvas(), 128, 134, 100, (195, 245, 85), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Lantern glass body
    d.rounded_rectangle([78, 78, 178, 196], radius=24, fill=(45, 72, 55), outline=(255, 222, 130), width=5)
    # Brass cap & handle
    d.rounded_rectangle([88, 62, 168, 82], radius=8, fill=(235, 185, 90), outline=(255, 242, 180), width=2)
    d.arc([94, 34, 162, 76], 180, 360, fill=(255, 220, 125), width=5)
    d.rounded_rectangle([82, 192, 174, 208], radius=6, fill=(220, 168, 78))
    # Glowing fireflies inside
    for fx, fy, fr in [(110, 120, 10), (144, 108, 9), (128, 148, 12), (104, 164, 8), (150, 158, 9)]:
        d.ellipse([fx - fr, fy - fr, fx + fr, fy + fr], fill=(215, 255, 110))
        d.ellipse([fx - fr * 0.45, fy - fr * 0.45, fx + fr * 0.45, fy + fr * 0.45], fill=(255, 255, 235))
    add_star_sparkle(d, 68, 94, 12, (230, 255, 160))
    add_star_sparkle(d, 192, 118, 10, (255, 245, 175))
    return bloom_composite(bg, fg, 11, 0.8)


def draw_icon_music_box():
    bg = add_radial_glow(new_canvas(), 128, 130, 98, (255, 185, 95), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Wooden chest base
    d.rounded_rectangle([58, 134, 198, 198], radius=12, fill=(165, 86, 52), outline=(255, 215, 125), width=4)
    d.rectangle([62, 148, 194, 156], fill=(255, 210, 110))
    # Open lid
    d.polygon([(58, 134), (78, 86), (198, 72), (198, 134)], fill=(120, 56, 38), outline=(255, 215, 125), width=4)
    # Golden note & ballerina star
    d.ellipse([114, 106, 132, 124], fill=(255, 238, 155))
    d.line([(130, 114), (130, 74), (156, 68), (156, 104)], fill=(255, 238, 155), width=5)
    d.ellipse([140, 96, 158, 114], fill=(255, 238, 155))
    add_star_sparkle(d, 92, 72, 13, (255, 245, 195))
    add_star_sparkle(d, 180, 102, 11, (255, 210, 155))
    return bloom_composite(bg, fg, 9, 0.75)


def draw_icon_rain_umbrella():
    bg = add_radial_glow(new_canvas(), 128, 118, 100, (125, 195, 255), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Umbrella handle
    d.line([(128, 64), (128, 186)], fill=(255, 224, 140), width=5)
    d.arc([128, 174, 154, 200], 0, 180, fill=(255, 224, 140), width=5)
    # Translucent lit dome
    d.chord([48, 66, 208, 174], 180, 360, fill=(88, 168, 255), outline=(255, 230, 150), width=4)
    d.chord([78, 66, 178, 174], 180, 360, fill=(140, 212, 255), outline=(255, 238, 185), width=2)
    # Rain streaks
    for rx, ry in [(64, 52), (96, 42), (168, 46), (192, 58), (76, 158), (180, 152)]:
        d.line([(rx, ry), (rx - 8, ry + 18)], fill=(195, 240, 255), width=3)
    add_star_sparkle(d, 128, 56, 12, (255, 246, 200))
    return bloom_composite(bg, fg, 10, 0.75)


def draw_icon_paper_crane():
    bg = add_radial_glow(new_canvas(), 128, 126, 98, (255, 145, 195), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Origami crane wings & body
    d.polygon([(128, 140), (42, 76), (108, 112)], fill=(255, 185, 215), outline=(255, 240, 248), width=3)
    d.polygon([(128, 140), (214, 74), (148, 112)], fill=(255, 150, 198), outline=(255, 240, 248), width=3)
    d.polygon([(98, 126), (158, 126), (128, 174)], fill=(255, 212, 230), outline=(255, 245, 250), width=3)
    # Neck & head
    d.polygon([(148, 130), (178, 72), (196, 82), (160, 140)], fill=(255, 224, 170), outline=(255, 248, 225), width=2)
    # Tail
    d.polygon([(98, 130), (54, 178), (112, 154)], fill=(255, 175, 210), outline=(255, 240, 248), width=2)
    add_star_sparkle(d, 128, 66, 13, (255, 240, 185))
    return bloom_composite(bg, fg, 9, 0.75)


def draw_icon_hoian_lantern():
    bg = add_radial_glow(new_canvas(), 128, 122, 102, (255, 135, 55), 0.8)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Water ripples & sampan boat
    d.polygon([(52, 168), (204, 168), (182, 198), (74, 198)], fill=(155, 88, 48), outline=(255, 215, 125), width=3)
    d.line([(44, 206), (212, 206)], fill=(110, 205, 255), width=4)
    # Glowing Hoi An silk lantern
    d.ellipse([86, 68, 170, 160], fill=(255, 78, 62), outline=(255, 224, 120), width=4)
    d.ellipse([104, 70, 152, 158], fill=(255, 175, 75), outline=(255, 235, 165), width=2)
    d.rounded_rectangle([108, 56, 148, 72], radius=4, fill=(255, 215, 110))
    d.rounded_rectangle([110, 156, 146, 168], radius=4, fill=(255, 215, 110))
    d.line([(128, 40), (128, 58)], fill=(255, 225, 140), width=4)
    add_star_sparkle(d, 68, 86, 11, (255, 235, 160))
    add_star_sparkle(d, 190, 96, 12, (255, 235, 160))
    return bloom_composite(bg, fg, 11, 0.8)


def draw_icon_dalat_fireflies():
    bg = add_radial_glow(new_canvas(), 128, 126, 102, (115, 235, 185), 0.78)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Glowing crescent moon
    d.ellipse([66, 56, 190, 180], fill=(255, 238, 165))
    d.ellipse([96, 48, 204, 162], fill=(0, 0, 0))
    # Luminous butterfly of fireflies
    d.ellipse([92, 92, 140, 146], fill=(120, 255, 205), outline=(235, 255, 245), width=3)
    d.ellipse([136, 98, 180, 144], fill=(175, 255, 130), outline=(240, 255, 225), width=3)
    d.ellipse([104, 138, 140, 174], fill=(95, 230, 255))
    d.ellipse([136, 138, 168, 172], fill=(140, 255, 185))
    add_star_sparkle(d, 74, 154, 12, (205, 255, 150))
    add_star_sparkle(d, 182, 72, 14, (255, 248, 195))
    return bloom_composite(bg, fg, 11, 0.8)


def draw_icon_dongson_drum():
    bg = add_radial_glow(new_canvas(), 128, 128, 102, (255, 195, 72), 0.8)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Bronze sun disk
    d.ellipse([54, 54, 202, 202], fill=(140, 92, 34), outline=(255, 220, 115), width=5)
    d.ellipse([70, 70, 186, 186], outline=(245, 195, 88), width=3)
    d.ellipse([92, 92, 164, 164], outline=(255, 235, 155), width=3)
    # 12-ray central star
    pts = []
    for i in range(24):
        ang = i * math.pi / 12.0
        r = 34 if i % 2 == 0 else 15
        pts.append((128 + math.cos(ang) * r, 128 + math.sin(ang) * r))
    d.polygon(pts, fill=(255, 235, 145))
    add_star_sparkle(d, 128, 128, 18, (255, 252, 220))
    return bloom_composite(bg, fg, 10, 0.78)


def draw_icon_biolum_camp():
    bg = add_radial_glow(new_canvas(), 128, 136, 104, (65, 220, 255), 0.75)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Bioluminescent wave base
    d.chord([44, 156, 212, 220], 0, 180, fill=(45, 185, 255), outline=(170, 248, 255), width=4)
    # Cozy illuminated tent
    d.polygon([(128, 58), (58, 166), (198, 166)], fill=(235, 242, 255), outline=(255, 222, 138), width=4)
    d.polygon([(128, 86), (102, 166), (154, 166)], fill=(255, 165, 68))
    # Campfire flame in front
    d.ellipse([116, 140, 140, 174], fill=(255, 210, 88))
    add_star_sparkle(d, 74, 78, 12, (165, 245, 255))
    add_star_sparkle(d, 182, 84, 12, (255, 235, 165))
    return bloom_composite(bg, fg, 10, 0.8)


def draw_icon_cloud_train():
    bg = add_radial_glow(new_canvas(), 128, 128, 104, (195, 125, 255), 0.78)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Moon & clouds
    d.ellipse([140, 48, 200, 108], fill=(255, 236, 175))
    d.ellipse([48, 164, 120, 198], fill=(185, 150, 235))
    d.ellipse([96, 158, 180, 200], fill=(215, 175, 248))
    d.ellipse([144, 164, 212, 198], fill=(185, 150, 235))
    # Luminous glass-brass locomotive
    d.rounded_rectangle([72, 102, 184, 156], radius=16, fill=(105, 195, 255), outline=(255, 220, 125), width=4)
    d.rounded_rectangle([136, 78, 180, 126], radius=8, fill=(255, 210, 115), outline=(255, 246, 205), width=3)
    d.rectangle([86, 76, 102, 104], fill=(255, 215, 125))
    for wx in (92, 128, 164):
        d.ellipse([wx - 12, 148, wx + 12, 172], fill=(255, 226, 145), outline=(255, 248, 215), width=2)
    add_star_sparkle(d, 74, 62, 14, (255, 240, 195))
    return bloom_composite(bg, fg, 10, 0.8)


def draw_icon_aurora_symphony():
    bg = add_radial_glow(new_canvas(), 128, 124, 108, (85, 255, 195), 0.8)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Aurora ribbon waves
    d.arc([42, 46, 214, 152], 190, 350, fill=(85, 255, 195), width=14)
    d.arc([50, 62, 206, 168], 190, 350, fill=(185, 125, 255), width=12)
    d.arc([58, 78, 198, 184], 190, 350, fill=(255, 145, 205), width=9)
    # Crystal twin rings
    d.ellipse([76, 122, 144, 190], outline=(255, 224, 120), width=6)
    d.ellipse([112, 122, 180, 190], outline=(165, 245, 255), width=6)
    add_star_sparkle(d, 128, 112, 20, (255, 252, 235))
    add_star_sparkle(d, 72, 92, 12, (165, 255, 225))
    add_star_sparkle(d, 184, 92, 12, (255, 185, 235))
    return bloom_composite(bg, fg, 12, 0.85)


def draw_icon_galaxy_wedding():
    bg = add_radial_glow(new_canvas(), 128, 124, 110, (255, 165, 225), 0.82)
    fg = new_canvas()
    d = ImageDraw.Draw(fg)
    # Zodiac halo ring
    d.ellipse([48, 52, 208, 212], outline=(255, 218, 120), width=4)
    # Crystal castle spires
    d.polygon([(128, 48), (108, 112), (148, 112)], fill=(255, 235, 252), outline=(255, 220, 130), width=3)
    d.polygon([(88, 78), (74, 134), (102, 134)], fill=(205, 230, 255), outline=(255, 220, 130), width=2)
    d.polygon([(168, 78), (154, 134), (182, 134)], fill=(205, 230, 255), outline=(255, 220, 130), width=2)
    d.rounded_rectangle([76, 112, 180, 184], radius=12, fill=(235, 195, 255), outline=(255, 226, 140), width=4)
    # Palace arch gate
    d.chord([108, 136, 148, 196], 180, 360, fill=(255, 238, 168))
    d.rectangle([108, 164, 148, 184], fill=(255, 238, 168))
    add_star_sparkle(d, 128, 44, 16, (255, 250, 215))
    add_star_sparkle(d, 64, 96, 13, (255, 195, 235))
    add_star_sparkle(d, 192, 96, 13, (175, 235, 255))
    return bloom_composite(bg, fg, 12, 0.85)


ICON_BUILDERS = {
    "gift_raindrop": draw_icon_raindrop,
    "gift_phin_coffee": draw_icon_phin_coffee,
    "gift_dew_rose": draw_icon_dew_rose,
    "gift_firefly_lamp": draw_icon_firefly_lamp,
    "gift_music_box": draw_icon_music_box,
    "gift_rain_umbrella": draw_icon_rain_umbrella,
    "gift_paper_crane": draw_icon_paper_crane,
    "gift_hoian_lantern": draw_icon_hoian_lantern,
    "gift_dalat_fireflies": draw_icon_dalat_fireflies,
    "gift_dongson_drum": draw_icon_dongson_drum,
    "gift_biolum_camp": draw_icon_biolum_camp,
    "gift_cloud_train": draw_icon_cloud_train,
    "gift_aurora_symphony": draw_icon_aurora_symphony,
    "gift_galaxy_wedding": draw_icon_galaxy_wedding,
}


# ==============================================================================
# 2. STUDIO M4A AUDIO GENERATOR (ITU-R BS.1770-5 / -17 LUFS / +faststart)
# ==============================================================================
def synth_chime_track(dur_s: float, notes_hz: list[float], pad_hz: list[float],
                      noise_amp: float = 0.015, burst_times: list[float] | None = None,
                      shimmer: float = 0.25) -> np.ndarray:
    n = int(round(dur_s * SR))
    t = np.linspace(0, dur_s, n, endpoint=False, dtype=np.float64)
    left = np.zeros(n, dtype=np.float64)
    right = np.zeros(n, dtype=np.float64)

    # Warm ambient stereo pad
    for idx, f in enumerate(pad_hz):
        det = 1.0 + (idx % 2 * 2 - 1) * 0.0025
        wave_l = np.sin(2 * math.pi * f * t) + 0.35 * np.sin(2 * math.pi * f * 2 * t)
        wave_r = np.sin(2 * math.pi * f * det * t + 0.4) + 0.35 * np.sin(2 * math.pi * f * 2 * det * t + 0.4)
        left += 0.14 * wave_l
        right += 0.14 * wave_r

    # Melodic plucked/bell notes spaced nicely
    step = (dur_s - 0.9) / max(1, len(notes_hz))
    for i, f in enumerate(notes_hz):
        t0 = 0.25 + i * step
        mask = t >= t0
        dt = t[mask] - t0
        env = np.exp(-dt * (2.2 if dur_s < 5 else 1.4)) * (1.0 - np.exp(-dt * 120.0))
        tone = (
            0.55 * np.sin(2 * math.pi * f * dt)
            + shimmer * np.sin(2 * math.pi * f * 2.0 * dt) * np.exp(-dt * 3.0)
            + 0.12 * np.sin(2 * math.pi * f * 3.0 * dt) * np.exp(-dt * 5.0)
        )
        pan = 0.5 + 0.32 * math.sin(i * 1.4)
        left[mask] += env * tone * (1.0 - pan * 0.5)
        right[mask] += env * tone * (0.5 + pan * 0.5)

    # Soft filtered ambient noise (rain / waves / wind / steam)
    if noise_amp > 0:
        rng = np.random.default_rng(int(dur_s * 1000) + len(notes_hz))
        nl = rng.normal(0, 1, n)
        nr = rng.normal(0, 1, n)
        # Simple 1-pole lowpass for silky texture
        for arr in (nl, nr):
            for k in range(1, min(n, 200)):
                arr[k] = 0.85 * arr[k - 1] + 0.15 * arr[k]
        # Vectorized smoothing via convolution
        kern = np.ones(12) / 12.0
        nl = np.convolve(nl, kern, mode="same") * noise_amp
        nr = np.convolve(nr, kern, mode="same") * noise_amp
        left += nl
        right += nr

    # Optional celebratory firework pops / bursts
    if burst_times:
        rng = np.random.default_rng(777)
        for bt in burst_times:
            mask = (t >= bt) & (t < bt + 0.75)
            dt = t[mask] - bt
            pop_env = np.exp(-dt * 8.5)
            pop = rng.normal(0, 0.35, dt.shape[0]) * pop_env
            sparkle = 0.25 * np.sin(2 * math.pi * (880 + 440 * np.sin(dt * 24)) * dt) * np.exp(-dt * 4.0)
            left[mask] += pop + sparkle
            right[mask] += pop * 0.9 + sparkle

    # Normalize safely before ffmpeg loudnorm + baked 500ms fade-in & 800ms fade-out
    peak = max(np.max(np.abs(left)), np.max(np.abs(right)), 1e-6)
    left = left / peak * 0.65
    right = right / peak * 0.65

    fade_in_n = min(int(0.50 * SR), n // 3)
    fade_out_n = min(int(0.80 * SR), n // 2)
    if fade_in_n > 0:
        fi = np.linspace(0.0, 1.0, fade_in_n) ** 1.5
        left[:fade_in_n] *= fi
        right[:fade_in_n] *= fi
    if fade_out_n > 0:
        fo = np.linspace(1.0, 0.0, fade_out_n) ** 1.5
        left[-fade_out_n:] *= fo
        right[-fade_out_n:] *= fo

    stereo = np.stack([left, right], axis=1)
    pcm = np.clip(stereo * 32767.0, -32767, 32767).astype(np.int16)
    return pcm


AUDIO_SPECS = {
    "gift_raindrop": (2.4, [587.33, 783.99, 987.77, 1174.66], [196.0, 293.66], 0.04, None, 0.30),
    "gift_phin_coffee": (2.6, [392.00, 493.88, 587.33, 739.99], [146.83, 220.00], 0.015, None, 0.18),
    "gift_dew_rose": (2.8, [523.25, 659.25, 783.99, 1046.50], [261.63, 392.00], 0.012, None, 0.35),
    "gift_firefly_lamp": (3.0, [659.25, 783.99, 987.77, 1318.51], [220.00, 329.63], 0.014, None, 0.38),
    "gift_music_box": (4.0, [659.25, 783.99, 880.00, 783.99, 659.25, 587.33, 659.25], [261.63, 329.63], 0.008, None, 0.42),
    "gift_rain_umbrella": (4.5, [440.00, 523.25, 659.25, 587.33, 523.25], [174.61, 261.63], 0.055, None, 0.22),
    "gift_paper_crane": (4.2, [523.25, 659.25, 783.99, 987.77, 1046.50], [261.63, 392.00], 0.020, None, 0.32),
    "gift_hoian_lantern": (6.5, [440.00, 523.25, 587.33, 783.99, 880.00, 783.99, 587.33], [146.83, 220.00, 293.66], 0.035, None, 0.28),
    "gift_dalat_fireflies": (7.0, [392.00, 493.88, 587.33, 739.99, 880.00, 987.77, 783.99], [196.00, 293.66], 0.025, None, 0.35),
    "gift_dongson_drum": (7.5, [196.00, 293.66, 392.00, 587.33, 392.00, 293.66], [98.00, 146.83, 196.00], 0.015, [0.4, 3.2], 0.45),
    "gift_biolum_camp": (8.0, [329.63, 440.00, 523.25, 659.25, 783.99, 659.25], [130.81, 196.00, 261.63], 0.065, None, 0.25),
    "gift_cloud_train": (9.0, [293.66, 440.00, 587.33, 659.25, 880.00, 783.99, 587.33], [146.83, 220.00, 329.63], 0.040, [0.6], 0.30),
    "gift_aurora_symphony": (8.5, [440.00, 554.37, 659.25, 880.00, 1108.73, 1318.51, 880.00], [110.00, 220.00, 329.63], 0.018, [3.8], 0.40),
    "gift_galaxy_wedding": (12.0, [392.00, 493.88, 587.33, 783.99, 987.77, 1174.66, 987.77, 783.99, 1046.50], [130.81, 196.00, 261.63], 0.016, [6.5, 7.5, 8.5], 0.42),
}


def encode_m4a(gift_id: str, spec):
    dur_s, notes, pads, noise_amp, bursts, shimmer = spec
    pcm = synth_chime_track(dur_s, notes, pads, noise_amp, bursts, shimmer)
    out_m4a = AUDIO_DIR / f"{gift_id}.m4a"
    bitrate = "80k" if dur_s <= 4.6 else "56k"
    with tempfile.TemporaryDirectory() as td:
        wav_path = Path(td) / f"{gift_id}.wav"
        with wave.open(str(wav_path), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(SR)
            wf.writeframes(pcm.tobytes())

        # Mid-scoop (-3 dB @ 2.2 kHz) for DJ voice headroom, target -17 LUFS,
        # baked 500ms fade-in & 800ms fade-out, AAC-LC +faststart!
        fade_out_start = max(0.2, dur_s - 0.80)
        af = (
            f"equalizer=f=2200:t=q:w=1.2:g=-3.5,"
            f"loudnorm=I=-17:TP=-1.5:LRA=7,"
            f"afade=t=in:st=0:d=0.50,"
            f"afade=t=out:st={fade_out_start:.2f}:d=0.80,"
            f"atrim=0:{dur_s:.2f}"
        )
        cmd = [
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(wav_path),
            "-af", af,
            "-c:a", "aac", "-profile:a", "aac_low", "-b:a", bitrate, "-ar", "44100",
            "-movflags", "+faststart",
            str(out_m4a),
        ]
        subprocess.run(cmd, check=True)
    return out_m4a.stat().st_size


def main():
    print("Generating 14 luminous 256x256 PNG gift icons...")
    for gid, fn in ICON_BUILDERS.items():
        img = fn()
        out_png = ICONS_DIR / f"{gid}.png"
        img.save(out_png, format="PNG", optimize=True)
        print(f"  icon {gid}.png -> {out_png.stat().st_size} bytes")

    print("Generating 14 studio AAC-LC .m4a gift tracks...")
    total_audio = 0
    for gid, spec in AUDIO_SPECS.items():
        sz = encode_m4a(gid, spec)
        total_audio += sz
        print(f"  audio {gid}.m4a -> {sz} bytes")
    print(f"Done! 14 new audio bytes = {total_audio} ({total_audio/1024:.1f} KB)")


if __name__ == "__main__":
    main()
