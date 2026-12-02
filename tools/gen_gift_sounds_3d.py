#!/usr/bin/env python3
"""
DNK Radio v3.5.0 — generator for the five NEW 3D-gift music stings.

Same rules as `gen_gift_sounds.py` (from which it imports every DSP helper):
numpy only, no samples, no ffmpeg, −18 LUFS, zero edges, no DC.

Output (mono, 24 kHz, 16-bit PCM WAV) written into `app/assets/audio/`:
    tinhthe.wav   8.0 s   Tinh thể pha lê        — crystalline glass bells, refraction shimmer
    hanhtinh.wav 11.0 s   Hành tinh bí ẩn        — deep space drone, orbital pings
    khoidiem.wav 12.0 s   Khối lập phương        — mechanical clicks, unfolding geometry
    nutthat.wav  12.0 s   Nút thắt vô cực        — endless rising figure, silk shimmer
    xoayoc.wav   14.0 s   Xoáy ốc ánh sáng       — ascending spiral, airy trance pad

Run:  python tools/gen_gift_sounds_3d.py
"""
from __future__ import annotations

import math
import os
import sys

import numpy as np

# Reuse the whole DSP toolkit + loudness standard from the v3.4.0 generator.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_gift_sounds import (  # noqa: E402
    OUT_DIR,
    RNG,
    SR,
    bell,
    fade,
    fft_bandpass,
    fire_crackle,
    gong_hit,
    integrated_lufs,
    midi_hz,
    n_of,
    noise,
    normalize,
    pad,
    pluck,
    reverb,
    soft_limit,
    spectral_shape,
    t_axis,
    true_peak,
    whoosh,
    write_wav,
)

# --------------------------------------------------------------------------- scales
# Bright, "science-fantasy" colours to match the 3D scenes.
Lydian = [60, 62, 64, 66, 67, 69, 71, 72, 74, 76, 78, 79, 81, 83, 84]  # C lydian
Aeolian = [57, 59, 60, 62, 64, 65, 67, 69, 71, 72, 74, 76, 77, 79, 81]  # A aeolian
WholeTone = [60, 62, 64, 66, 68, 70, 72, 74, 76, 78, 80, 82]  # dreamy / alien


def glass_bell(freq: float, dur: float, amp: float = 1.0, *,
               decay: float = 1.9, brightness: float = 1.0) -> np.ndarray:
    """Inharmonic, very bright bell — the 'crystal' voice.

    A real struck glass/quartz partial set is far from harmonic: the ratios are
    roughly 1, 2.32, 4.25, 6.63, 9.38 (plate modes). Using those instead of the
    bell's near-integer ratios is what makes it read as glass and not as metal.
    """
    n = n_of(dur)
    t = t_axis(n)
    partials = [
        (1.000, 1.00, 1.00),
        (2.320, 0.62, 1.45),
        (4.250, 0.34, 1.95),
        (6.630, 0.18, 2.55),
        (9.380, 0.09, 3.20),
        (12.75, 0.04, 3.90),
    ]
    out = np.zeros(n)
    for ratio, pamp, pdecay in partials:
        f = freq * ratio
        if f > SR * 0.46:
            continue
        phase = RNG.uniform(0, 2 * math.pi)
        out += pamp * np.sin(2 * math.pi * f * t + phase) * np.exp(-t * decay * pdecay)
    # A short filtered noise burst at the strike = the "tick" of contact.
    strike = noise(n, 2400.0 * brightness, 11000.0) * np.exp(-t * 55.0) * 0.22
    out += strike
    a = max(1, n_of(0.0015))
    out[:a] *= np.linspace(0.0, 1.0, a)
    return out * amp


def sub_drone(dur: float, freq: float = 41.0, amp: float = 1.0,
              detune: float = 0.6) -> np.ndarray:
    """Very low two-oscillator drone with slow beating — space weight."""
    n = n_of(dur)
    t = t_axis(n)
    out = (
        np.sin(2 * math.pi * freq * t)
        + 0.8 * np.sin(2 * math.pi * (freq + detune) * t)
        + 0.45 * np.sin(2 * math.pi * (freq * 2.006) * t)
        + 0.22 * np.sin(2 * math.pi * (freq * 3.01) * t)
    )
    # Slow swell in, long tail out.
    env = np.ones(n)
    a = n_of(dur * 0.28)
    env[:a] = np.linspace(0.0, 1.0, a) ** 1.7
    d = n_of(dur * 0.42)
    env[-d:] *= np.linspace(1.0, 0.0, d) ** 1.4
    return out * env * amp / 2.5


def orbit_ping(freq: float, dur: float, amp: float = 1.0) -> np.ndarray:
    """A sonar-like ping with a long, slightly pitch-dropping tail."""
    n = n_of(dur)
    t = t_axis(n)
    f = freq * (1.0 - 0.035 * (t / max(dur, 1e-6)))
    sig = np.sin(2 * math.pi * f * t) + 0.30 * np.sin(2 * math.pi * 2.01 * f * t)
    env = np.exp(-t * 2.4)
    a = max(1, n_of(0.002))
    env[:a] *= np.linspace(0.0, 1.0, a)
    return sig * env * amp


def mechanical_click(amp: float = 1.0) -> np.ndarray:
    """One short, dry mechanical click (a cubic latch snapping into place)."""
    n = n_of(0.045)
    t = t_axis(n)
    body = np.sin(2 * math.pi * 1850.0 * t) * np.exp(-t * 190.0)
    body += 0.6 * np.sin(2 * math.pi * 720.0 * t) * np.exp(-t * 120.0)
    snap = noise(n, 1500.0, 9000.0) * np.exp(-t * 320.0)
    sig = body * 0.6 + snap * 0.7
    return sig * amp


def silk_shimmer(n: int, amp: float = 1.0, centre: float = 3200.0) -> np.ndarray:
    """Slowly moving high-frequency shimmer — 'silk / infinity' texture."""
    t = t_axis(n)
    a = noise(n, centre * 0.82, min(centre * 1.25, SR * 0.45), tilt=-0.2)
    lfo = 0.5 + 0.5 * np.sin(2 * math.pi * 0.21 * t + 0.7)
    a = a * (0.35 + 0.65 * lfo)
    b = noise(n, centre * 0.5, centre * 0.9, tilt=-0.1)
    b = b * (0.5 - 0.5 * np.sin(2 * math.pi * 0.13 * t))
    return (a * 0.7 + b * 0.3) * amp


def spiral_riser(dur: float, f0: float = 180.0, f1: float = 1500.0,
                 amp: float = 1.0) -> np.ndarray:
    """Exponentially rising tone with vibrato — the 'spiral' gesture."""
    n = n_of(dur)
    t = t_axis(n)
    u = t / max(dur, 1e-6)
    # Exponential glide (constant semitones/second feel).
    f = f0 * ((f1 / f0) ** u)
    vib = 1.0 + 0.010 * np.sin(2 * math.pi * 5.2 * t)
    phase = 2 * math.pi * np.cumsum(f * vib) / SR
    sig = np.sin(phase) + 0.35 * np.sin(phase * 2.0) + 0.16 * np.sin(phase * 3.01)
    env = np.ones(n)
    a = n_of(dur * 0.10)
    env[:a] = np.linspace(0.0, 1.0, a) ** 1.5
    d = n_of(dur * 0.20)
    env[-d:] *= np.linspace(1.0, 0.0, d) ** 1.2
    return sig * env * amp


# --------------------------------------------------------------------------- scenes
def gen_tinhthe() -> np.ndarray:
    """Tinh thể pha lê — 8 s. Glass bells in a Lydian cluster + refraction air."""
    dur = 8.0
    n = n_of(dur)
    out = np.zeros(n)
    t = t_axis(n)

    # 1) crystal air: high, very soft, slightly detuned noise bed
    air = noise(n, 5200.0, 10500.0, tilt=-0.15)
    air *= 0.055 * (0.65 + 0.35 * np.sin(2 * math.pi * 0.11 * t))
    out += air

    # 2) a very soft low bed so the highs are not floating in nothing
    out += sub_drone(dur, freq=46.0, amp=0.075)

    # 3) the crystal itself: three glass bells a fifth apart, staggered
    cluster = [(0.00, 84), (0.06, 91), (1.10, 88), (2.05, 96), (3.10, 91),
               (4.20, 93), (5.35, 88), (6.40, 96)]
    for start, m in cluster:
        v = glass_bell(midi_hz(m), 3.4, amp=0.26, decay=1.55)
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 4) refraction: bright chirps that sweep up and vanish
    for i in range(14):
        start = RNG.uniform(0.3, dur - 1.4)
        f0 = RNG.uniform(2600.0, 5200.0)
        up = whoosh(0.26, f0, f0 * RNG.uniform(1.35, 1.9), amp=0.075, bw=3.4)
        s = n_of(start)
        e = min(n, s + up.size)
        out[s:e] += up[: e - s]

    out = reverb(out, seconds=3.1, wet=0.44, bright_hz=9500.0)
    return fade(normalize(out), 0.02, 0.85)


def gen_hanhtinh() -> np.ndarray:
    """Hành tinh bí ẩn — 11 s. Deep space drone + orbital pings + solar wind."""
    dur = 11.0
    n = n_of(dur)
    out = np.zeros(n)
    t = t_axis(n)

    # 1) the planet's mass: two drones a fifth apart, very low
    out += sub_drone(dur, freq=38.0, amp=0.22)
    out += sub_drone(dur, freq=57.0, amp=0.11, detune=-0.4)

    # 2) solar wind: wide band noise with a slow filter sweep (block-based)
    wind = np.zeros(n)
    blocks = 22
    edges = np.linspace(0, n, blocks + 1).astype(int)
    for i in range(blocks):
        s, e = edges[i], edges[i + 1]
        if e <= s:
            continue
        u = (i + 0.5) / blocks
        centre = 260.0 + 900.0 * u
        seg = RNG.standard_normal(e - s)
        seg = spectral_shape(seg, fft_bandpass(e - s, centre * 0.6, centre * 1.6, tilt=-0.25))
        wind[s:e] = seg
    wenv = np.ones(n)
    wa = n_of(dur * 0.30)
    wenv[:wa] = np.linspace(0.0, 1.0, wa) ** 1.6
    wd = n_of(dur * 0.38)
    wenv[-wd:] *= np.linspace(1.0, 0.0, wd)
    out += wind * wenv * 0.085

    # 3) orbital pings — like a satellite crossing the terminator line
    for start, m, amp in [(0.9, 84, 0.12), (2.6, 91, 0.10), (4.4, 88, 0.11),
                          (6.1, 96, 0.09), (7.9, 91, 0.10), (9.4, 99, 0.07)]:
        v = orbit_ping(midi_hz(m), 2.6, amp=amp)
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 4) a distant, slow pad to glue it together
    out += pad([45, 52, 57, 64], dur, amp=0.10, swell=3.4, brightness=1900.0)

    # 5) ring dust: tiny sparkles that pan across (mono, so vary amplitude only)
    for _ in range(26):
        start = RNG.uniform(1.0, dur - 1.6)
        m = int(RNG.choice([93, 96, 98, 100, 103]))
        v = glass_bell(midi_hz(m), 1.5, amp=RNG.uniform(0.02, 0.055), decay=2.8)
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    out = reverb(out, seconds=4.2, wet=0.50, bright_hz=7200.0)
    return fade(normalize(out), 0.03, 1.1)


def gen_khoidiem() -> np.ndarray:
    """Khối lập phương ma thuật — 12 s. Mechanical unfurl: clicks, latches, glowing hum."""
    dur = 12.0
    n = n_of(dur)
    out = np.zeros(n)
    t = t_axis(n)

    # 1) base hum: the cube's stored energy
    hum = np.sin(2 * math.pi * 110.0 * t) + 0.4 * np.sin(2 * math.pi * 165.0 * t)
    hum += 0.2 * np.sin(2 * math.pi * 220.0 * t + 1.1)
    henv = np.ones(n)
    ha = n_of(dur * 0.12)
    henv[:ha] = np.linspace(0.0, 1.0, ha) ** 1.4
    hd = n_of(dur * 0.30)
    henv[-hd:] *= np.linspace(1.0, 0.0, hd) ** 1.2
    out += hum * henv * 0.085

    # 2) mechanical clicks: 27 cubes unlocking in a burst pattern, then re-locking
    unlock_times = sorted(RNG.uniform(0.25, 4.2, 27).tolist())
    for start in unlock_times:
        v = mechanical_click(amp=RNG.uniform(0.18, 0.42))
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]
    relock_times = sorted(RNG.uniform(7.6, 11.2, 27).tolist())
    for start in relock_times:
        v = mechanical_click(amp=RNG.uniform(0.14, 0.34))
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 3) the magic: a rising 4-note figure as the cube assembles
    for i, m in enumerate([72, 76, 79, 84]):
        start = 4.4 + i * 0.62
        v = bell(midi_hz(m), 3.6, amp=0.20, decay=1.35)
        v += pluck(midi_hz(m - 12), 3.6, amp=0.09)[: v.size]
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 4) a mechanical whoosh sweeping through the whole assembly (the "settle")
    w = whoosh(2.2, 900.0, 3200.0, amp=0.14, bw=2.2)
    s = n_of(6.2)
    e = min(n, s + w.size)
    out[s:e] += w[: e - s]

    # 5) final impact: a short gong when the cube locks
    g = gong_hit(3.0, amp=0.16)
    s = n_of(5.55)
    e = min(n, s + g.size)
    out[s:e] += g[: e - s]

    out = reverb(out, seconds=3.0, wet=0.36, bright_hz=6400.0)
    return fade(normalize(out), 0.02, 1.0)


def gen_nutthat() -> np.ndarray:
    """Nút thắt vô cực — 12 s. Endlessly rising figure + silk shimmer (Shepard-like)."""
    dur = 12.0
    n = n_of(dur)
    out = np.zeros(n)
    t = t_axis(n)

    # 1) silk shimmer bed — the "silk rope" of the knot
    out += silk_shimmer(n, amp=0.085, centre=3400.0)

    # 2) Shepard-tone-like endless rise: every 3 s a bell fires and the next is
    #    a fourth higher, but the octave folds back so the listener never hears
    #    it "start over". That is the musical metaphor for a knot with no ends.
    order = [60, 65, 69, 72, 77, 81, 84, 89, 93, 96]
    for i, m in enumerate(order):
        start = 0.30 + i * 1.12
        if start > dur - 2.0:
            break
        # Envelope peaks mid-effect so the beginning and end fade naturally.
        u = start / dur
        amp = 0.17 * (0.45 + 0.55 * math.sin(math.pi * min(1.0, u * 1.15)))
        v = glass_bell(midi_hz(m), 3.2, amp=amp, decay=1.3)
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]
        # a sub-octave body under each to give it weight
        v2 = pluck(midi_hz(m) / 2.0, 3.2, amp=amp * 0.45)
        e2 = min(n, s + v2.size)
        out[s:e2] += v2[: e2 - s]

    # 3) a soft pad in A aeolian, breathing
    out += pad([57, 64, 69, 71], dur, amp=0.13, swell=2.8, brightness=2600.0)

    # 4) thread tension: very quiet high string plucks with long gaps
    for start in [1.8, 4.1, 6.4, 8.7, 10.2]:
        v = pluck(midi_hz(96), 2.4, amp=0.05, bright=0.72)
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    out = reverb(out, seconds=3.8, wet=0.46, bright_hz=8600.0)
    return fade(normalize(out), 0.02, 1.1)


def gen_xoayoc() -> np.ndarray:
    """Xoáy ốc ánh sáng — 14 s. Ascending spiral: riser + trance pad + particle sparkle."""
    dur = 14.0
    n = n_of(dur)
    out = np.zeros(n)
    t = t_axis(n)

    # 1) the spiral: a long exponential riser, split into two overlapping passes
    r1 = spiral_riser(6.5, f0=110.0, f1=880.0, amp=0.14)
    s = n_of(0.6)
    e = min(n, s + r1.size)
    out[s:e] += r1[: e - s]
    r2 = spiral_riser(7.5, f0=220.0, f1=1400.0, amp=0.10)
    s = n_of(6.0)
    e = min(n, s + r2.size)
    out[s:e] += r2[: e - s]

    # 2) trance pad climbing through whole-tone steps (dreamlike, no leading tone)
    prog = [[48, 55, 60, 62], [50, 57, 62, 64], [52, 59, 64, 66], [54, 60, 66, 68]]
    seg = dur / len(prog)
    for i, chord in enumerate(prog):
        v = pad(chord, seg + 1.6, amp=0.135, swell=0.9, brightness=3200.0)
        s = n_of(i * seg)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 3) particle sparkles rising with the spiral (density increases over time)
    for _ in range(52):
        start = RNG.uniform(0.5, dur - 1.5)
        u = start / dur
        m = int(RNG.choice([84, 86, 88, 91, 93, 96, 98]))
        v = glass_bell(midi_hz(m), 1.7, amp=RNG.uniform(0.012, 0.045) * (0.5 + u))
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 4) airy top layer that opens up in the second half
    open_ = noise(n, 6000.0, 11500.0, tilt=-0.1)
    open_ *= 0.05 * np.clip((t - 4.0) / 6.0, 0.0, 1.0)
    out += open_

    # 5) a low anchor so the riser does not feel thin
    out += sub_drone(dur, freq=44.0, amp=0.075)

    # 6) final bloom: one big glass hit at the peak
    peak = glass_bell(midi_hz(96), 4.0, amp=0.22, decay=1.05)
    s = n_of(11.4)
    e = min(n, s + peak.size)
    out[s:e] += peak[: e - s]

    out = reverb(out, seconds=4.5, wet=0.48, bright_hz=9200.0)
    return fade(normalize(out), 0.025, 1.25)


SCENES = {
    "tinhthe": gen_tinhthe,
    "hanhtinh": gen_hanhtinh,
    "khoidiem": gen_khoidiem,
    "nutthat": gen_nutthat,
    "xoayoc": gen_xoayoc,
}


def main() -> int:
    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"DNK 3D gift sounds — SR={SR} Hz, mono, 16-bit")
    print(f"output: {OUT_DIR}")
    print("-" * 96)
    total = 0
    for code, fn in SCENES.items():
        x = fn()
        path = os.path.join(OUT_DIR, f"{code}.wav")
        write_wav(path, x)
        size = os.path.getsize(path)
        total += size
        lufs = integrated_lufs(x)
        tp = true_peak(x)
        dc = float(np.mean(x))
        first = float(x[0])
        last = float(x[-1])
        print(f"{code:10s} {x.size / SR:6.2f}s  LUFS={lufs:7.2f}  "
              f"TP={tp:6.2f}dBTP  peak={20 * math.log10(np.max(np.abs(x)) + 1e-12):6.2f}dBFS  "
              f"DC={dc:+.5f}  edge=({first:.4f},{last:.4f})  "
              f"{size / 1024:7.0f} KB")
    print("-" * 96)
    print(f"total {total / 1024:.0f} KB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
