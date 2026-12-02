"""Synthesize 6 original, lightweight musical WAV soundtracks for the v6.1 VAP Vector Alpha gifts.

Writes 22050 Hz 16-bit mono PCM WAV files (~240-350 KB each) into
`apps/mobile/assets/audio/`:
  - canhdong_gio.wav    (Cánh Đồng Hoa Gió — flute + breeze + wind chimes)
  - mua_saobang.wav     (Cơn Mưa Ký Ức — gentle rain + crystal piano drops)
  - capdoi_tinhyeu.wav  (Đôi Uyên Ương Dưới Trăng — romantic harp + warm pad)
  - phaohoa_ruc_ro.wav  (Đại Tiệc Pháo Hoa — whistles + layered booms + crackle)
  - totinh_langman.wav  (Lời Tỏ Tình Ngọt Ngào — music box + bell glissando)
  - vutru_nganha.wav    (Dải Ngân Hà Vũ Trụ — deep cosmic shimmer + meteors)

Run: python tools/gen_vap_gift_sounds.py
"""
from __future__ import annotations

import math
import os
import random
import struct
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "apps", "mobile", "assets", "audio")
SR = 22050


def write_wav(name: str, samples: list[float]) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.88 / peak if peak > 0.88 else 1.0
    # 80 ms fade-in, 450 ms fade-out
    fin = min(int(0.08 * SR), len(samples) // 4)
    fout = min(int(0.45 * SR), len(samples) // 3)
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
    kb = os.path.getsize(path) / 1024.0
    print(f"  {name:<24} {len(samples)/SR:4.1f}s  {kb:6.1f} KB")


def add_tone(
    buf: list[float],
    start_s: float,
    dur_s: float,
    freq: float,
    amp: float,
    attack_s: float = 0.015,
    harmonics: tuple[tuple[float, float], ...] = ((1.0, 1.0), (2.0, 0.25)),
    vibrato_hz: float = 0.0,
    vibrato_depth: float = 0.0,
) -> None:
    i0 = max(0, int(start_s * SR))
    n = int(dur_s * SR)
    i1 = min(len(buf), i0 + n)
    att = max(1, int(attack_s * SR))
    tau = max(0.05, dur_s * 0.42)
    for i in range(i0, i1):
        dt = (i - i0) / SR
        a = (i - i0) / att if (i - i0) < att else math.exp(-(dt - attack_s) / tau)
        vib = 1.0 + vibrato_depth * math.sin(2.0 * math.pi * vibrato_hz * dt) if vibrato_hz > 0 else 1.0
        val = 0.0
        for mult, weight in harmonics:
            val += weight * math.sin(2.0 * math.pi * freq * mult * vib * dt)
        buf[i] += val * amp * a


def gen_canhdong_gio() -> list[float]:
    dur = 6.0
    buf = [0.0] * int(dur * SR)
    rng = random.Random(101)
    # Soft filtered breeze noise
    lp = 0.0
    for i in range(len(buf)):
        t = i / SR
        n = rng.uniform(-1.0, 1.0)
        lp = lp * 0.96 + n * 0.04
        swell = 0.5 + 0.5 * math.sin(2.0 * math.pi * 0.35 * t)
        buf[i] += lp * 0.16 * swell
    # Vietnamese pentatonic bamboo flute phrase (G4 A4 B4 D5 E5 G5)
    notes = [
        (0.20, 0.95, 392.00), (0.95, 0.65, 440.00), (1.45, 0.90, 493.88),
        (2.25, 1.15, 587.33), (3.25, 0.85, 659.25), (3.95, 1.45, 783.99),
    ]
    flute_h = ((1.0, 1.0), (2.0, 0.32), (3.0, 0.10))
    for st, d, f in notes:
        add_tone(buf, st, d, f, 0.28, attack_s=0.07, harmonics=flute_h, vibrato_hz=5.2, vibrato_depth=0.008)
    # Sparkling wind chimes
    chime_h = ((1.0, 1.0), (2.76, 0.35), (5.4, 0.12))
    for st, f in [(0.6, 1568.0), (1.8, 1975.5), (2.9, 2349.3), (4.2, 1760.0), (4.7, 2637.0)]:
        add_tone(buf, st, 1.1, f, 0.10, attack_s=0.005, harmonics=chime_h)
    return buf


def gen_mua_saobang() -> list[float]:
    dur = 6.0
    buf = [0.0] * int(dur * SR)
    rng = random.Random(202)
    # Crisp gentle rain shower (band-passed noise)
    lp1, lp2 = 0.0, 0.0
    for i in range(len(buf)):
        t = i / SR
        w = rng.uniform(-1.0, 1.0)
        lp1 = lp1 * 0.80 + w * 0.20
        lp2 = lp2 * 0.98 + w * 0.02
        rain = (lp1 - lp2) * 0.28
        env = min(1.0, t / 0.6) * min(1.0, (dur - t) / 0.8)
        buf[i] += rain * env
    # Crystal water-drop piano arpeggio (D minor 9 -> F major 7)
    drops = [
        (0.25, 587.33), (0.65, 698.46), (1.05, 880.00), (1.45, 1046.50),
        (2.05, 659.25), (2.45, 783.99), (2.85, 987.77), (3.30, 1174.66),
        (3.85, 698.46), (4.25, 880.00), (4.70, 1046.50),
    ]
    piano_h = ((1.0, 1.0), (2.0, 0.40), (3.0, 0.14), (4.0, 0.06))
    for st, f in drops:
        add_tone(buf, st, 1.4, f, 0.24, attack_s=0.008, harmonics=piano_h)
    return buf


def gen_capdoi_tinhyeu() -> list[float]:
    dur = 7.0
    buf = [0.0] * int(dur * SR)
    # Warm romantic pad chord (Fmaj7 -> Dm7 -> Bbmaj7 -> C9)
    pad_h = ((1.0, 1.0), (2.0, 0.20), (3.0, 0.08))
    chords = [
        (0.0, 2.0, [174.61, 220.00, 261.63, 329.63]),
        (1.8, 2.0, [146.83, 220.00, 261.63, 349.23]),
        (3.5, 2.0, [233.08, 293.66, 349.23, 440.00]),
        (5.0, 2.0, [261.63, 329.63, 392.00, 523.25]),
    ]
    for st, d, freqs in chords:
        for f in freqs:
            add_tone(buf, st, d, f, 0.085, attack_s=0.25, harmonics=pad_h)
    # Harp romantic cascade
    harp_h = ((1.0, 1.0), (2.0, 0.35), (3.0, 0.12))
    melody = [
        (0.25, 523.25), (0.55, 659.25), (0.85, 783.99), (1.15, 880.00),
        (1.75, 1046.50), (2.15, 880.00), (2.60, 783.99), (3.15, 698.46),
        (3.75, 587.33), (4.10, 698.46), (4.45, 880.00), (4.90, 1046.50),
        (5.40, 1318.51),
    ]
    for st, f in melody:
        add_tone(buf, st, 1.6, f, 0.22, attack_s=0.006, harmonics=harp_h)
    return buf


def gen_phaohoa_ruc_ro() -> list[float]:
    dur = 7.0
    buf = [0.0] * int(dur * SR)
    rng = random.Random(404)
    bursts = [0.65, 1.55, 2.35, 3.25, 4.10, 4.95, 5.55]
    for b_idx, bt in enumerate(bursts):
        # Rising whistle before each shell
        w_start = max(0.0, bt - 0.42)
        i0 = int(w_start * SR)
        i1 = min(len(buf), int(bt * SR))
        for i in range(i0, i1):
            p = (i - i0) / max(1, i1 - i0)
            freq = 650.0 + 1350.0 * p * p
            buf[i] += math.sin(2.0 * math.pi * freq * (i - i0) / SR) * 0.08 * math.sin(math.pi * p)
        # Resonant deep boom + crisp crackle scatter
        bi0 = int(bt * SR)
        boom_len = int(1.35 * SR)
        lp = 0.0
        for j in range(boom_len):
            idx = bi0 + j
            if idx >= len(buf):
                break
            dt = j / SR
            n = rng.uniform(-1.0, 1.0)
            lp = lp * 0.90 + n * 0.10
            sub = math.sin(2.0 * math.pi * (95.0 - 45.0 * min(1.0, dt * 3.0)) * dt) * math.exp(-dt * 5.8)
            crack = (n * 0.28 if (dt > 0.18 and rng.random() < 0.045) else 0.0) * math.exp(-dt * 1.9)
            power = 1.0 if b_idx in (0, 5, 6) else 0.78
            buf[idx] += (sub * 0.42 + lp * 0.50 * math.exp(-dt * 3.2) + crack) * power
        # Festive gold sparkle bell accent
        add_tone(buf, bt + 0.05, 0.9, 1046.5 * (1.0 + 0.12 * (b_idx % 3)), 0.10, attack_s=0.01)
    return buf


def gen_totinh_langman() -> list[float]:
    dur = 7.5
    buf = [0.0] * int(dur * SR)
    box_h = ((1.0, 1.0), (2.0, 0.28), (3.0, 0.15), (4.0, 0.07))
    # Romantic confession music box + blooming diamond glissando
    phrase = [
        (0.20, 659.25), (0.55, 783.99), (0.90, 987.77), (1.35, 1318.51),
        (1.85, 1174.66), (2.25, 987.77), (2.70, 880.00), (3.20, 1046.50),
        (3.65, 1174.66), (4.10, 1318.51), (4.60, 1567.98), (5.20, 1760.00),
        (5.80, 2093.00),
    ]
    for st, f in phrase:
        add_tone(buf, st, 1.5, f, 0.23, attack_s=0.005, harmonics=box_h)
    # Diamond ring open sparkle glissando at t = 2.0s
    gliss = [1046.5, 1174.7, 1318.5, 1568.0, 1760.0, 2093.0, 2349.3, 2637.0]
    for k, f in enumerate(gliss):
        add_tone(buf, 1.95 + k * 0.065, 1.2, f, 0.13, attack_s=0.004, harmonics=((1.0, 1.0), (2.7, 0.3)))
    # Warm heartbeat swell beneath
    for st, freqs in [(0.1, [261.63, 329.63, 392.00]), (3.0, [220.00, 261.63, 329.63, 392.00]), (5.0, [261.63, 329.63, 392.00, 523.25])]:
        for f in freqs:
            add_tone(buf, st, 2.5, f, 0.075, attack_s=0.35)
    return buf


def gen_vutru_nganha() -> list[float]:
    dur = 8.0
    buf = [0.0] * int(dur * SR)
    rng = random.Random(606)
    # Deep shimmering cosmic synth pad (C#m9 -> Amaj7 -> B6)
    pad_h = ((1.0, 1.0), (1.5, 0.18), (2.0, 0.25), (3.0, 0.10))
    for st, d, freqs in [
        (0.0, 3.4, [138.59, 207.65, 277.18, 329.63, 493.88]),
        (3.0, 3.0, [110.00, 164.81, 220.00, 329.63, 415.30]),
        (5.3, 2.7, [123.47, 185.00, 246.94, 369.99, 493.88]),
    ]:
        for f in freqs:
            add_tone(buf, st, d, f, 0.075, attack_s=0.45, harmonics=pad_h, vibrato_hz=2.8, vibrato_depth=0.005)
    # Shooting meteor frequency sweeps + star bells
    for mt in [1.1, 2.7, 4.4, 6.0]:
        i0 = int(mt * SR)
        n = int(0.65 * SR)
        lp = 0.0
        for j in range(n):
            idx = i0 + j
            if idx >= len(buf):
                break
            p = j / n
            env = math.sin(math.pi * p)
            freq = 1800.0 * (0.28 ** p) + 220.0
            lp = lp * 0.85 + rng.uniform(-1.0, 1.0) * 0.15
            buf[idx] += (math.sin(2.0 * math.pi * freq * j / SR) * 0.10 + lp * 0.18) * env
        add_tone(buf, mt + 0.08, 1.4, 1661.22 if mt < 3 else 1975.53, 0.14, attack_s=0.01, harmonics=((1.0, 1.0), (2.5, 0.3)))
    return buf


def main() -> None:
    print("Generating 6 original VAP gift soundtracks...")
    write_wav("canhdong_gio.wav", gen_canhdong_gio())
    write_wav("mua_saobang.wav", gen_mua_saobang())
    write_wav("capdoi_tinhyeu.wav", gen_capdoi_tinhyeu())
    write_wav("phaohoa_ruc_ro.wav", gen_phaohoa_ruc_ro())
    write_wav("totinh_langman.wav", gen_totinh_langman())
    write_wav("vutru_nganha.wav", gen_vutru_nganha())
    print("Done.")


if __name__ == "__main__":
    main()
