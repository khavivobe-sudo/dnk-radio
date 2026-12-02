"""Synthesize 6 original, lightweight musical WAV soundtracks for Wave 2 (v6.2) VAP gifts.

Writes 22050 Hz 16-bit mono PCM WAV files (~260-360 KB each) into
`apps/mobile/assets/audio/`:
  - hoiuc_muathu.wav       (Hồi Ức Mùa Thu — warm acoustic guitar + shutter click + chimes)
  - chuyendoita.wav        (Chuyện Đôi Ta — romantic piano ballad + wind bells)
  - thienduong_cotich.wav  (Thiên Đường Cổ Tích — magical fairy harp + celesta sparkle)
  - sieuxe_neon.wav        (Siêu Xe Thể Thao Neon — hypercar engine rev + drift + synth drop)
  - duthuyen_hoanggia.wav  (Du Thuyền Hoàng Gia — yacht horn + gentle ocean + strings)
  - rong_anhsang.wav       (Rồng Ánh Sáng Vũ Trụ — taiko drums + dragon roar + epic brass)

Run: python tools/gen_vap_gift_sounds_wave2.py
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
    fin = min(int(0.06 * SR), len(samples) // 4)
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
    print(f"  {name:<26} {len(samples)/SR:4.1f}s  {kb:6.1f} KB")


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


def gen_hoiuc_muathu() -> list[float]:
    dur = 6.5
    buf = [0.0] * int(dur * SR)
    rng = random.Random(701)
    # Vintage camera shutter double-click at t = 0.55s
    for click_t in (0.52, 0.61):
        c0 = int(click_t * SR)
        for j in range(int(0.035 * SR)):
            if c0 + j < len(buf):
                buf[c0 + j] += rng.uniform(-1.0, 1.0) * 0.32 * math.exp(-j / (0.006 * SR))
    # Warm nostalgic acoustic guitar fingerpicking (Am7 -> Fmaj7 -> C -> G)
    gtr_h = ((1.0, 1.0), (2.0, 0.48), (3.0, 0.20), (4.0, 0.08))
    notes = [
        (0.15, 220.00), (0.45, 261.63), (0.75, 329.63), (1.05, 392.00), (1.35, 523.25),
        (1.80, 174.61), (2.10, 261.63), (2.40, 329.63), (2.70, 440.00), (3.05, 523.25),
        (3.55, 261.63), (3.85, 329.63), (4.15, 392.00), (4.50, 587.33),
        (4.95, 196.00), (5.25, 293.66), (5.55, 392.00), (5.85, 493.88),
    ]
    for st, f in notes:
        add_tone(buf, st, 1.45, f, 0.22, attack_s=0.008, harmonics=gtr_h)
    # Soft autumn chime shimmer
    for st, f in [(1.5, 1318.5), (3.2, 1568.0), (4.8, 1760.0)]:
        add_tone(buf, st, 1.3, f, 0.09, attack_s=0.006, harmonics=((1.0, 1.0), (2.75, 0.3)))
    return buf


def gen_chuyendoita() -> list[float]:
    dur = 7.5
    buf = [0.0] * int(dur * SR)
    # Lush romantic piano ballad + warm sustained strings (Gmaj7 -> Em7 -> Cmaj7 -> D9)
    piano_h = ((1.0, 1.0), (2.0, 0.36), (3.0, 0.14), (4.0, 0.05))
    chords = [
        (0.0, 2.1, [196.00, 246.94, 293.66, 369.99]),
        (1.9, 2.1, [164.81, 246.94, 293.66, 392.00]),
        (3.8, 2.1, [261.63, 329.63, 392.00, 493.88]),
        (5.5, 2.0, [293.66, 369.99, 440.00, 587.33]),
    ]
    for st, d, fs in chords:
        for f in fs:
            add_tone(buf, st, d, f, 0.075, attack_s=0.22)
    mel = [
        (0.25, 587.33), (0.65, 659.25), (1.05, 739.99), (1.45, 783.99),
        (2.05, 987.77), (2.55, 783.99), (3.05, 659.25), (3.60, 587.33),
        (4.10, 659.25), (4.55, 783.99), (5.05, 987.77), (5.60, 1174.66),
        (6.20, 1479.98),
    ]
    for st, f in mel:
        add_tone(buf, st, 1.55, f, 0.24, attack_s=0.008, harmonics=piano_h)
    return buf


def gen_thienduong_cotich() -> list[float]:
    dur = 8.0
    buf = [0.0] * int(dur * SR)
    # Enchanted fairy-tale sweeping harp glissandos + sparkling celesta bells
    harp_h = ((1.0, 1.0), (2.0, 0.35), (3.0, 0.15))
    cel_h = ((1.0, 1.0), (2.7, 0.38), (5.1, 0.14))
    scale = [523.25, 587.33, 659.25, 739.99, 783.99, 880.00, 987.77, 1046.50, 1174.66, 1318.51, 1479.98, 1567.98]
    # Upward magical Lydian sweep at start
    for k, f in enumerate(scale):
        add_tone(buf, 0.10 + k * 0.075, 1.6, f, 0.16, attack_s=0.005, harmonics=harp_h)
    # Second shimmering crest at castle bloom (t=2.8s)
    for k, f in enumerate(reversed(scale[2:])):
        add_tone(buf, 2.75 + k * 0.08, 1.5, f, 0.13, attack_s=0.005, harmonics=cel_h)
    # Dreamy celestial choir pad
    for st, d, fs in [
        (0.2, 4.2, [261.63, 329.63, 392.00, 493.88]),
        (3.8, 4.2, [293.66, 369.99, 440.00, 587.33]),
    ]:
        for f in fs:
            add_tone(buf, st, d, f, 0.08, attack_s=0.45, vibrato_hz=4.0, vibrato_depth=0.006)
    # Finale fairy bells
    for st, f in [(5.2, 1567.98), (5.65, 1975.53), (6.15, 2093.00), (6.70, 2637.02)]:
        add_tone(buf, st, 1.6, f, 0.16, attack_s=0.004, harmonics=cel_h)
    return buf


def gen_sieuxe_neon() -> list[float]:
    dur = 7.5
    buf = [0.0] * int(dur * SR)
    rng = random.Random(704)
    # Hypercar twin-turbo V12 rev + neon cyber drift + punchy EDM synth drop!
    phase = 0.0
    for i in range(len(buf)):
        t = i / SR
        if t < 3.6:
            # Accelerating engine rev with gear shift at t = 1.8s
            gear = t / 1.8 if t < 1.8 else (t - 1.8) / 1.8
            rpm_hz = 58.0 + 145.0 * (gear ** 1.35)
            phase += 2.0 * math.pi * rpm_hz / SR
            eng = (
                0.55 * math.sin(phase)
                + 0.35 * math.sin(2.0 * phase)
                + 0.22 * math.sin(3.0 * phase)
                + 0.14 * math.sin(5.0 * phase)
            )
            env = min(1.0, t / 0.25) * (1.0 - max(0.0, (t - 3.1) / 0.5))
            buf[i] += math.tanh(eng * 1.4) * 0.28 * env
        # Tire screech drift accent around t = 2.0..3.1s
        if 1.95 < t < 3.15:
            dp = (t - 1.95) / 1.2
            screech = math.sin(2.0 * math.pi * (1450.0 + 220.0 * math.sin(dp * 12)) * t)
            buf[i] += (screech * 0.08 + rng.uniform(-1, 1) * 0.06) * math.sin(math.pi * dp)
    # Cyber neon synth bass & arpeggio drop (t = 1.6..7.2s)
    synth_h = ((1.0, 1.0), (2.0, 0.42), (3.0, 0.24))
    bass_seq = [(1.6, 82.41), (2.4, 98.00), (3.2, 110.00), (4.0, 82.41), (4.8, 123.47), (5.6, 110.00)]
    for st, f in bass_seq:
        add_tone(buf, st, 0.85, f, 0.26, attack_s=0.01, harmonics=synth_h)
    arp = [329.63, 440.00, 493.88, 659.25, 783.99, 987.77, 1318.51]
    for k in range(16):
        add_tone(buf, 2.6 + k * 0.24, 0.45, arp[k % len(arp)], 0.14, attack_s=0.005, harmonics=synth_h)
    return buf


def gen_duthuyen_hoanggia() -> list[float]:
    dur = 8.0
    buf = [0.0] * int(dur * SR)
    rng = random.Random(705)
    # Gentle ocean waves wash throughout
    lp = 0.0
    for i in range(len(buf)):
        t = i / SR
        lp = lp * 0.94 + rng.uniform(-1.0, 1.0) * 0.06
        swell = 0.45 + 0.55 * math.sin(2.0 * math.pi * 0.28 * t)
        buf[i] += lp * 0.22 * swell
    # Deep majestic luxury yacht horn chord (t = 0.45..2.4s)
    horn_h = ((1.0, 1.0), (2.0, 0.50), (3.0, 0.30), (4.0, 0.15))
    for f in (130.81, 164.81, 196.00):
        add_tone(buf, 0.45, 2.1, f, 0.15, attack_s=0.20, harmonics=horn_h)
    # Champagne pop & sparkle cascade (t = 3.2..7.5s)
    pop_i = int(3.15 * SR)
    for j in range(int(0.06 * SR)):
        if pop_i + j < len(buf):
            buf[pop_i + j] += rng.uniform(-1.0, 1.0) * 0.45 * math.exp(-j / (0.012 * SR))
    # Luxurious orchestral strings & golden chimes
    for st, d, fs in [
        (2.0, 3.2, [261.63, 329.63, 392.00, 523.25]),
        (4.8, 3.2, [293.66, 392.00, 493.88, 587.33]),
    ]:
        for f in fs:
            add_tone(buf, st, d, f, 0.085, attack_s=0.35, vibrato_hz=4.5, vibrato_depth=0.005)
    for k, f in enumerate([1046.5, 1318.5, 1568.0, 1975.5, 2093.0, 2637.0]):
        add_tone(buf, 3.35 + k * 0.22, 1.4, f, 0.14, attack_s=0.006, harmonics=((1.0, 1.0), (2.7, 0.3)))
    return buf


def gen_rong_anhsang() -> list[float]:
    dur = 8.5
    buf = [0.0] * int(dur * SR)
    rng = random.Random(706)
    # Epic Taiko drum impacts
    for bt in (0.15, 0.95, 1.75, 2.55, 3.35, 4.50, 5.70, 6.80):
        i0 = int(bt * SR)
        for j in range(int(0.55 * SR)):
            if i0 + j >= len(buf):
                break
            dt = j / SR
            f = 120.0 * (0.42 ** min(1.0, dt * 4.0)) + 48.0
            buf[i0 + j] += math.sin(2.0 * math.pi * f * dt) * 0.44 * math.exp(-dt * 6.5)
    # Majestic Dragon Energy Roar / Whoosh (t = 1.5..3.6s)
    lp = 0.0
    for i in range(int(1.4 * SR), int(3.8 * SR)):
        dt = (i - int(1.4 * SR)) / SR
        p = dt / 2.4
        env = math.sin(math.pi * p)
        lp = lp * 0.88 + rng.uniform(-1.0, 1.0) * 0.12
        roar_hz = 165.0 - 55.0 * p + 18.0 * math.sin(dt * 28.0)
        buf[i] += (math.tanh(math.sin(2.0 * math.pi * roar_hz * dt) * 2.2) * 0.18 + lp * 0.30) * env
    # Heroic cinematic brass + cosmic pentatonic finale (D minor -> Bb -> C -> D major!)
    brass_h = ((1.0, 1.0), (2.0, 0.55), (3.0, 0.35), (4.0, 0.20))
    for st, d, fs in [
        (0.2, 2.6, [146.83, 220.00, 293.66, 349.23]),
        (2.6, 2.4, [116.54, 174.61, 233.08, 349.23]),
        (4.8, 1.7, [130.81, 196.00, 261.63, 392.00]),
        (6.2, 2.3, [146.83, 220.00, 293.66, 369.99, 587.33]),
    ]:
        for f in fs:
            add_tone(buf, st, d, f, 0.09, attack_s=0.18, harmonics=brass_h)
    for k, f in enumerate([587.33, 698.46, 880.00, 1046.50, 1174.66, 1479.98, 1760.00]):
        add_tone(buf, 4.9 + k * 0.32, 1.6, f, 0.16, attack_s=0.008, harmonics=((1.0, 1.0), (2.0, 0.4), (3.0, 0.2)))
    return buf


def main() -> None:
    print("Generating 6 original Wave 2 (v6.2) VAP gift soundtracks...")
    write_wav("hoiuc_muathu.wav", gen_hoiuc_muathu())
    write_wav("chuyendoita.wav", gen_chuyendoita())
    write_wav("thienduong_cotich.wav", gen_thienduong_cotich())
    write_wav("sieuxe_neon.wav", gen_sieuxe_neon())
    write_wav("duthuyen_hoanggia.wav", gen_duthuyen_hoanggia())
    write_wav("rong_anhsang.wav", gen_rong_anhsang())
    print("Done.")


if __name__ == "__main__":
    main()
