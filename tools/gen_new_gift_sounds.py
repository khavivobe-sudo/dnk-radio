"""Generate the five v3.8.0 animated-gift sounds (numpy only).

Each sound is composed to match what the scene does on screen:

  muavu      spring bough — soft marimba/pluck melody in a pentatonic scale, wind
             chimes, and a light airy wash. Bright, gentle, optimistic.
  bienthung  glass sea — filtered noise swells shaped like breaking waves, a warm
             low pad underneath, and high glassy droplets.
  thanhlau   moonlit pagoda — a low temple bell with long beating partials, a
             bamboo flute line, and distant wind.
  phuongbay  phoenix flight — a rising whoosh, bright brass-like chord swell,
             feather-flutter ticks, and a fire crackle bed.
  tinhtoi    starfield — very slow evolving pad with shimmer, sparse bell pings
             panned wide, and a deep sub drone.

QA contract (measured by verify_new_sounds.py): integrated loudness near -18 LUFS,
true peak under -1 dBTP, DC ~ 0, silent edges, and low cross-correlation between
files so two gifts can play together.

Run: python tools/gen_new_gift_sounds.py
"""
from __future__ import annotations

import math
import os
import wave

import numpy as np

SR = 48000
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app", "assets", "audio")


# ---------------------------------------------------------------- primitives
def t_axis(seconds: float) -> np.ndarray:
    return np.arange(int(SR * seconds), dtype=np.float64) / SR


def midi_hz(note: float) -> float:
    return 440.0 * (2.0 ** ((note - 69.0) / 12.0))


def env_adsr(n: int, a: float, d: float, s: float, r: float) -> np.ndarray:
    ai, di, ri = int(SR * a), int(SR * d), int(SR * r)
    si = max(0, n - ai - di - ri)
    env = np.concatenate([
        np.linspace(0.0, 1.0, max(ai, 1)),
        np.linspace(1.0, s, max(di, 1)),
        np.full(si, s),
        np.linspace(s, 0.0, max(ri, 1)),
    ])
    if len(env) > n:
        return env[:n]
    return np.pad(env, (0, n - len(env)))


def partials(freq: float, seconds: float, ratios, gains, decays) -> np.ndarray:
    t = t_axis(seconds)
    out = np.zeros_like(t)
    for ratio, gain, dec in zip(ratios, gains, decays):
        f = freq * ratio
        if f >= SR / 2:
            continue
        out += gain * np.sin(2 * np.pi * f * t) * np.exp(-t / max(dec, 1e-3))
    return out


def noise_shape(seconds: float, lo: float, hi: float, seed: int) -> np.ndarray:
    """Band-limited noise (deterministic), length = seconds."""
    n = int(SR * seconds)
    rng = np.random.default_rng(seed)
    white = rng.standard_normal(n)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    mask = np.ones_like(freqs)
    if lo > 0:
        mask *= np.clip((freqs - lo * 0.55) / (lo * 0.55 + 1e-6), 0.0, 1.0)
    if hi < SR / 2:
        mask *= np.clip((hi * 1.15 - freqs) / (hi * 0.2 + 1e-6), 0.0, 1.0)
    return np.fft.irfft(spec * mask, n)


def reverb(x: np.ndarray, decay: float = 0.45, predelay: float = 0.012) -> np.ndarray:
    out = np.copy(x)
    for delay_ms, gain in ((23.0, 0.40), (37.0, 0.32), (53.0, 0.25), (71.0, 0.19)):
        d = int(SR * delay_ms / 1000.0)
        if d >= len(x):
            continue
        tail = np.zeros_like(x)
        tail[d:] = x[:-d] * gain
        for _ in range(int(decay * 12)):
            nxt = np.zeros_like(x)
            nxt[d:] = tail[:-d] * gain * 0.55
            tail = tail + nxt
        out = out + tail
    pre = int(SR * predelay)
    if pre > 0:
        out = np.concatenate([np.zeros(pre), out[:-pre]])
    return out


def soft_limit(x: np.ndarray, ceiling: float = 0.89) -> np.ndarray:
    """Soft-knee limiter — only shapes content ABOVE the ceiling.

    A previous generator divided by the peak unconditionally, which re-normalised
    every file to full scale and destroyed the loudness targets.
    """
    if not x.size:
        return x
    peak = float(np.max(np.abs(x)))
    if peak <= ceiling or peak <= 1e-9:
        return x
    shaped = np.tanh(x / peak * 1.35) / math.tanh(1.35)
    return shaped * ceiling


def normalize(x: np.ndarray, target_rms_dbfs: float) -> np.ndarray:
    if not x.size:
        return x
    rms = float(np.sqrt(np.mean(x ** 2)))
    if rms > 1e-9:
        x = x * (10.0 ** (target_rms_dbfs / 20.0) / rms)
    hard = 10.0 ** (-0.6 / 20.0)
    peak = float(np.max(np.abs(x)))
    if peak > hard:
        x = x * (hard / peak)
    return x


def write_wav(name: str, x: np.ndarray) -> None:
    os.makedirs(OUT, exist_ok=True)
    # DC high-pass at 18 Hz.
    if len(x) > 2:
        rc = 1.0 / (2 * math.pi * 18.0)
        alpha = rc * SR / (rc * SR + 1.0)
        y = np.empty_like(x)
        px = 0.0
        py = 0.0
        for i in range(len(x)):
            cur = x[i]
            py = alpha * (py + cur - px)
            px = cur
            y[i] = py
        x = y
    x = x - float(np.mean(x))
    n_edge = min(int(SR * 0.012), len(x) // 3)
    if n_edge > 0:
        x[:n_edge] *= np.linspace(0.0, 1.0, n_edge)
        x[-n_edge:] *= np.linspace(1.0, 0.0, n_edge)
    x = soft_limit(x, 0.89)
    data = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2")
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    peak = 20 * math.log10(max(1e-9, float(np.max(np.abs(x)))))
    print(f"  {name:12s} {len(x)/SR:5.2f}s  peak={peak:6.2f} dBFS  {os.path.getsize(path)//1024:4d} KB")


# ---------------------------------------------------------------- the sounds
def gen_muavu() -> np.ndarray:
    dur = 12.0
    out = np.zeros(int(SR * dur))
    # Pentatonic melody: plucked marimba notes with soft attacks.
    scale = [72, 74, 76, 79, 81, 84, 86, 88]
    t_notes = [0.10, 0.62, 1.15, 1.62, 2.20, 2.75, 3.30, 3.95, 4.60, 5.35,
               6.10, 6.85, 7.60, 8.40, 9.20, 10.05]
    rng = np.random.default_rng(11)
    for i, at in enumerate(t_notes):
        note = scale[int(rng.integers(0, len(scale)))]
        f = midi_hz(note)
        # Marimba: strong 1st + 4th harmonic (the bar's characteristic partial).
        pl = partials(f, 1.9, [1.0, 3.93, 9.2], [0.55, 0.16, 0.05], [0.55, 0.22, 0.10])
        s = int(SR * at)
        e = min(len(out), s + len(pl))
        if s < len(out):
            out[s:e] += pl[: e - s] * (0.80 - i * 0.02)
        # A soft octave above for airiness.
        pl2 = partials(f * 2, 1.2, [1.0, 2.01], [0.18, 0.05], [0.32, 0.16])
        e2 = min(len(out), s + len(pl2))
        if s < len(out):
            out[s:e2] += pl2[: e2 - s] * 0.5

    # Wind chimes: high inharmonic pings.
    for i in range(14):
        at = float(rng.uniform(0.3, dur - 1.2))
        f = float(rng.uniform(2200, 5200))
        ch = partials(f, 0.9, [1.0, 2.76, 5.40], [0.20, 0.08, 0.03], [0.30, 0.16, 0.09])
        s = int(SR * at)
        e = min(len(out), s + len(ch))
        if s < len(out):
            out[s:e] += ch[: e - s] * 0.6

    # Airy wash.
    out += noise_shape(dur, 5000, 14000, 12) * 0.045 * env_adsr(len(out), 2.2, 1.0, 0.65, 3.0)
    out = reverb(out, 0.55)
    return normalize(out, -18.5)


def gen_bienthung() -> np.ndarray:
    dur = 12.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Warm low pad (water body).
    pad_env = env_adsr(n, 2.4, 1.2, 0.68, 3.2)
    for note, gain in ((48, 0.34), (55, 0.24), (60, 0.18)):
        f = midi_hz(note)
        for det in (-0.10, 0.10):
            out += gain / 2.0 * np.sin(2 * np.pi * (f + det) * t) * pad_env

    # Wave swells: band noise whose amplitude rises and falls like breaking water.
    swell = noise_shape(dur, 180, 2600, 21)
    # Four swells across the effect.
    env = np.zeros(n)
    for k in range(4):
        centre = 1.2 + k * 2.9
        width = 1.35
        env += np.exp(-0.5 * ((t - centre) / width) ** 2)
    env = np.clip(env, 0.0, 1.4)
    out += swell * env * 0.55

    # Foam hiss after each crest.
    hiss = noise_shape(dur, 3500, 12000, 22)
    henv = np.zeros(n)
    for k in range(4):
        centre = 1.9 + k * 2.9
        henv += np.exp(-0.5 * ((t - centre) / 0.75) ** 2)
    out += hiss * np.clip(henv, 0, 1.2) * 0.20

    # Glassy droplets.
    rng = np.random.default_rng(23)
    for i in range(18):
        at = float(rng.uniform(0.4, dur - 0.8))
        f = float(rng.uniform(1400, 4200))
        d = partials(f, 0.55, [1.0, 2.01, 3.02], [0.20, 0.07, 0.03], [0.16, 0.10, 0.06])
        s = int(SR * at)
        e = min(len(out), s + len(d))
        if s < len(out):
            out[s:e] += d[: e - s] * 0.55

    out = reverb(out, 0.50)
    return normalize(out, -18.8)


def gen_thanhlau() -> np.ndarray:
    dur = 13.0
    n = int(SR * dur)
    out = np.zeros(n)

    # Temple bell: low fundamental with slow-beating inharmonic partials.
    bell = partials(midi_hz(45), dur * 0.85, [1.0, 2.02, 2.98, 4.15, 5.43],
                    [0.60, 0.30, 0.18, 0.09, 0.05],
                    [4.2, 3.0, 2.2, 1.5, 1.0])
    s0 = int(SR * 0.15)
    e0 = min(n, s0 + len(bell))
    out[s0:e0] += bell[: e0 - s0]

    # Bamboo flute: a soft breathy line.
    flute_notes = [(69, 1.4), (72, 1.1), (74, 1.3), (76, 1.0), (74, 1.2), (69, 1.6)]
    at = 2.0
    for note, length in flute_notes:
        f = midi_hz(note)
        ln = int(SR * length)
        tt = np.arange(ln) / SR
        vib = 1.0 + 0.004 * np.sin(2 * np.pi * 5.2 * tt)
        tone = (np.sin(2 * np.pi * f * vib * tt) * 0.28 +
                np.sin(2 * np.pi * f * 2 * vib * tt) * 0.10 +
                np.sin(2 * np.pi * f * 3 * vib * tt) * 0.04)
        env = env_adsr(ln, 0.22, 0.15, 0.80, 0.30)
        seg = tone * env
        s = int(SR * at)
        e = min(n, s + ln)
        if s < n and e > s:
            out[s:e] += seg[: e - s]
        at += length + 0.12

    # Distant wind.
    out += noise_shape(dur, 200, 1800, 31) * 0.075 * env_adsr(n, 2.0, 1.0, 0.60, 3.0)

    # Sparse high bell pings (moonlight).
    rng = np.random.default_rng(32)
    for i in range(9):
        at2 = float(rng.uniform(0.6, dur - 1.0))
        f = float(rng.uniform(1800, 3600))
        p = partials(f, 1.4, [1.0, 2.02], [0.14, 0.05], [0.50, 0.28])
        s = int(SR * at2)
        e = min(n, s + len(p))
        if s < n:
            out[s:e] += p[: e - s] * 0.65

    out = reverb(out, 0.72)
    return normalize(out, -19.2)


def gen_phuongbay() -> np.ndarray:
    dur = 13.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Rising whoosh: noise whose band centre sweeps upward.
    wl = int(SR * 3.4)
    rng = np.random.default_rng(41)
    white = rng.standard_normal(wl)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(wl, 1.0 / SR)
    centre = np.linspace(240.0, 5200.0, len(freqs))
    mask = np.exp(-0.5 * ((freqs - centre) / 1000.0) ** 2)
    whoosh = np.fft.irfft(spec * mask, wl)
    whoosh *= np.power(np.sin(np.pi * np.linspace(0, 1, wl)), 1.5)
    s = int(SR * 0.3)
    e = min(n, s + wl)
    out[s:e] += whoosh[: e - s] * 0.60

    # Brass-like chord swell.
    chord_env = env_adsr(n, 1.1, 1.4, 0.62, 3.4)
    for note, gain in ((48, 0.36), (55, 0.28), (60, 0.24), (64, 0.16), (67, 0.12)):
        f = midi_hz(note)
        for det in (-0.13, 0.0, 0.13):
            out += gain / 3.0 * np.sin(2 * np.pi * (f + det) * t) * chord_env
        # Brassy 3rd/4th harmonic for edge.
        out += gain * 0.14 * np.sin(2 * np.pi * f * 3 * t) * chord_env

    # Feather flutter: rapid soft ticks.
    for i in range(46):
        at = float(rng.uniform(0.6, 7.0))
        tick = rng.standard_normal(90) * np.exp(-np.arange(90) / 18.0) * 0.14
        si = int(SR * at)
        ei = min(n, si + 90)
        if si < n:
            out[si:ei] += tick[: ei - si]

    # Fire crackle bed.
    crackle = noise_shape(dur, 400, 7000, 42)
    cen = np.zeros(n)
    for i in range(70):
        at = float(rng.uniform(0.2, dur - 0.5))
        idx = int(SR * at)
        if idx < n:
            ln = int(SR * 0.05)
            cen[idx : min(n, idx + ln)] += float(rng.uniform(0.2, 1.0))
    out += crackle * cen * 0.28

    # Deep sub push.
    f_sub = 44.0 * np.power(2.0, t / 9.0)
    phase = 2 * np.pi * np.cumsum(f_sub) / SR
    out += np.sin(phase) * 0.30 * env_adsr(n, 1.4, 1.0, 0.55, 3.0)

    out = reverb(out, 0.42)
    return normalize(out, -18.9)


def gen_tinhtoi() -> np.ndarray:
    dur = 14.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Very slow evolving pad: a minor 9th chord with detune.
    pad_env = env_adsr(n, 3.4, 1.4, 0.72, 3.8)
    for note, gain in ((45, 0.30), (52, 0.24), (57, 0.20), (60, 0.16), (64, 0.12), (67, 0.09)):
        f = midi_hz(note)
        for det in (-0.07, 0.0, 0.07):
            vib = 1.0 + 0.0012 * np.sin(2 * np.pi * (0.7 + note * 0.01) * t)
            out += gain / 3.0 * np.sin(2 * np.pi * (f * vib + det) * t) * pad_env

    # Deep sub drone (the void).
    out += np.sin(2 * np.pi * 32.7 * t) * 0.26 * env_adsr(n, 3.0, 1.0, 0.66, 3.6)

    # Sparkle shimmer: high, quiet, slowly sweeping.
    shim = noise_shape(dur, 6000, 15000, 51)
    sweep = 0.5 + 0.5 * np.sin(2 * np.pi * 0.11 * t)
    out += shim * 0.055 * sweep * pad_env

    # Sparse bell pings, wide apart.
    rng = np.random.default_rng(52)
    for i in range(14):
        at = float(rng.uniform(0.6, dur - 1.4))
        f = float(rng.uniform(1200, 4800))
        p = partials(f, 2.2, [1.0, 2.01, 3.02], [0.16, 0.055, 0.022], [0.75, 0.40, 0.24])
        s = int(SR * at)
        e = min(n, s + len(p))
        if s < n:
            out[s:e] += p[: e - s] * 0.60

    out = reverb(out, 0.78, 0.014)
    return normalize(out, -19.0)


SOUNDS = {
    "muavu": gen_muavu,
    "bienthung": gen_bienthung,
    "thanhlau": gen_thanhlau,
    "phuongbay": gen_phuongbay,
    "tinhtoi": gen_tinhtoi,
}


def main() -> None:
    print("Generating v3.8.0 gift sounds ->", OUT)
    for name, fn in SOUNDS.items():
        write_wav(name, fn())
    print("Done.")


if __name__ == "__main__":
    main()
