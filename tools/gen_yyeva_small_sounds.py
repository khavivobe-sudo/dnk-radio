"""Synthesize 4 crisp, lightweight WAV stinger sounds for Small Tier (Quà nhỏ) gifts.

Writes 22050 Hz 16-bit mono PCM WAV files (~40-80 KB each) into
`apps/mobile/assets/audio/`:
  - hoahong.wav         (Bông Hồng Đỏ — soft harp bloom)
  - timbay.wav          (Chùm Tim Bay — bright bubbly heart chime)
  - bongbay_tinhyeu.wav (Bóng Bay Tình Yêu — playful pop + sparkle rise)
  - hopnhan_nho.wav     (Hộp Nhẫn Lấp Lánh — crystal diamond glissando)

Run: python tools/gen_yyeva_small_sounds.py
"""
from __future__ import annotations

import math
import os
import struct
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "apps", "mobile", "assets", "audio")
SR = 22050


def write_wav(name: str, samples: list[float]) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.85 / peak if peak > 0.85 else 1.0
    fin = min(int(0.02 * SR), len(samples) // 4)
    fout = min(int(0.20 * SR), len(samples) // 3)
    buf = bytearray(len(samples) * 2)
    for i, raw in enumerate(samples):
        env = 1.0
        if i < fin:
            env = i / max(1, fin)
        elif i > len(samples) - fout:
            env = max(0.0, (len(samples) - i) / max(1, fout))
        val = max(-1.0, min(1.0, raw * scale * env))
        struct.pack_into("<h", buf, i * 2, int(val * 32767))
    path = os.path.join(OUT_DIR, name)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(buf)
    print(f"  {name:<24} {len(samples)/SR:4.2f}s  {os.path.getsize(path)/1024:5.1f} KB")


def add_note(buf: list[float], st: float, dur: float, freq: float, amp: float, h=((1.0, 1.0), (2.0, 0.3))) -> None:
    i0 = max(0, int(st * SR))
    i1 = min(len(buf), i0 + int(dur * SR))
    att = max(1, int(0.006 * SR))
    tau = max(0.04, dur * 0.38)
    for i in range(i0, i1):
        dt = (i - i0) / SR
        a = (i - i0) / att if (i - i0) < att else math.exp(-(dt - 0.006) / tau)
        buf[i] += sum(w * math.sin(2.0 * math.pi * freq * m * dt) for m, w in h) * amp * a


def main() -> None:
    print("Generating 4 Small-Tier YYEVA gift stingers...")
    # 1. hoahong — warm blooming chord
    b = [0.0] * int(1.4 * SR)
    for k, f in enumerate((523.25, 659.25, 783.99, 1046.50)):
        add_note(b, k * 0.07, 1.0, f, 0.28)
    write_wav("hoahong.wav", b)

    # 2. timbay — joyful rising heart chimes
    b = [0.0] * int(1.6 * SR)
    for k, f in enumerate((659.25, 880.00, 1046.50, 1318.51, 1567.98)):
        add_note(b, k * 0.08, 0.9, f, 0.26, ((1.0, 1.0), (2.7, 0.25)))
    write_wav("timbay.wav", b)

    # 3. bongbay_tinhyeu — gentle playful pop + airy float bells
    b = [0.0] * int(1.8 * SR)
    for i in range(int(0.08 * SR)):
        p = i / (0.08 * SR)
        b[i] += math.sin(2.0 * math.pi * (280 + 520 * p) * (i / SR)) * 0.35 * (1 - p)
    for k, f in enumerate((587.33, 739.99, 880.00, 1174.66)):
        add_note(b, 0.12 + k * 0.12, 1.0, f, 0.24)
    write_wav("bongbay_tinhyeu.wav", b)

    # 4. hopnhan_nho — sparkling crystal diamond glissando
    b = [0.0] * int(2.2 * SR)
    for k, f in enumerate((783.99, 987.77, 1174.66, 1567.98, 1975.53, 2349.32)):
        add_note(b, 0.05 + k * 0.09, 1.3, f, 0.22, ((1.0, 1.0), (2.75, 0.32), (5.4, 0.1)))
    write_wav("hopnhan_nho.wav", b)
    print("Done.")


if __name__ == "__main__":
    main()
