#!/usr/bin/env python3
"""
DNK Radio v3.4.0 — generator for the five NEW painted-gift music stings.

Everything is synthesised from scratch with numpy only (no samples, no external
libraries, no ffmpeg), so the output is provably original and licence-free.

Output (mono, 24 kHz, 16-bit PCM WAV):
    hoasen.wav    9.0 s   Hoa sen nở          — water, plucked bells, bloom swell
    saobang.wav  10.0 s   Mưa sao băng        — airy pad, meteor swooshes, sparkles
    cauvong.wav   8.0 s   Cầu vồng nguyện ước — rising major arpeggio, hopeful pad
    tuyet.wav     7.0 s   Mưa tuyết           — crystalline bells, soft wind, icy drone
    rongvang.wav 13.0 s   Rồng vàng           — deep gong, brass swell, fire crackle

Design rules (same contract as the 2026-11-03 audio pass):
  * first and last sample are exactly 0 (no click on start / stop)
  * a fade-in (12 ms) and a long fade-out are baked in
  * integrated loudness ≈ −18 LUFS, true peak ≤ −2 dBTP
  * no DC offset, no flat-top clipping (soft limiter, not hard clamp)

24 kHz is deliberate: the content is bells/pads/noise below 11 kHz, so Nyquist at
12 kHz loses nothing audible, while the file is half the size of a 48 kHz one
(this matters because gift audio is preloaded into memory on room entry).

Run:  python tools/gen_gift_sounds.py
"""
from __future__ import annotations

import math
import os
import wave

import numpy as np

SR = 24_000
OUT_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "app", "assets", "audio",
)

RNG = np.random.default_rng(20261110)

# Target loudness for a gift music bed (matches the −18 LUFS house standard the
# audio pass established for short stingers; music beds sit slightly hotter).
TARGET_LUFS = -18.0
TRUE_PEAK_CEIL = -2.0


# --------------------------------------------------------------------------- dsp
def n_of(dur: float) -> int:
    return int(round(dur * SR))


def t_axis(n: int) -> np.ndarray:
    return np.arange(n, dtype=np.float64) / SR


def midi_hz(m: float) -> float:
    return 440.0 * (2.0 ** ((m - 69.0) / 12.0))


def spectral_shape(x: np.ndarray, weight: np.ndarray) -> np.ndarray:
    """Apply a real, non-negative spectral weight (length n//2+1) via FFT."""
    n = x.size
    spec = np.fft.rfft(x)
    spec *= weight
    return np.fft.irfft(spec, n=n)


def fft_bandpass(n: int, lo: float, hi: float, tilt: float = 0.0) -> np.ndarray:
    """Smooth band-pass weight (raised-cosine skirts) with optional spectral tilt."""
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    w = np.ones_like(freqs)
    lo = max(lo, 1.0)
    hi = min(hi, SR * 0.48)
    # low skirt
    w *= np.clip((freqs / lo) ** 2, 0.0, 1.0)
    # high skirt
    w *= np.clip((hi / np.maximum(freqs, 1e-9)) ** 2, 0.0, 1.0)
    if tilt:
        # `freqs[0] == 0`: guard the power so a negative tilt cannot raise a
        # divide-by-zero (0 ** -0.3 → inf, which poisoned the whole spectrum).
        safe = np.maximum(freqs, 1.0) / 1000.0
        w *= np.clip(safe ** tilt, 0.0, 8.0)
        w[0] = 0.0
    return w


def noise(n: int, lo: float, hi: float, tilt: float = 0.0) -> np.ndarray:
    raw = RNG.standard_normal(n)
    return spectral_shape(raw, fft_bandpass(n, lo, hi, tilt))


def reverb(x: np.ndarray, seconds: float = 2.6, wet: float = 0.34,
           bright_hz: float = 5200.0) -> np.ndarray:
    """FFT-convolution reverb with a synthesised exponentially decaying IR."""
    ir_n = max(1, n_of(seconds))
    ir_t = np.arange(ir_n, dtype=np.float64) / SR
    ir = RNG.standard_normal(ir_n) * np.exp(-ir_t * (3.2 / max(seconds, 0.2)))
    ir = spectral_shape(ir, fft_bandpass(ir_n, 90.0, bright_hz, tilt=-0.15))
    ir[: max(1, n_of(0.004))] *= np.linspace(0.0, 1.0, max(1, n_of(0.004)))
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-12

    n = x.size
    total = n + ir_n - 1
    nfft = 1 << (total - 1).bit_length()
    wet_sig = np.fft.irfft(np.fft.rfft(x, nfft) * np.fft.rfft(ir, nfft), n=nfft)[:n]
    return x * (1.0 - wet) + wet_sig * wet * 1.8


def bell(freq: float, dur: float, amp: float = 1.0, partials=None,
         decay: float = 2.4, detune: float = 0.0, attack: float = 0.004) -> np.ndarray:
    """Additive struck-bell / chime voice."""
    n = n_of(dur)
    t = t_axis(n)
    if partials is None:
        partials = [(1.0, 1.0, 1.0), (2.004, 0.42, 1.5), (2.99, 0.22, 2.1),
                    (4.21, 0.13, 2.9), (5.43, 0.07, 3.6)]
    out = np.zeros(n)
    for ratio, pamp, pdecay in partials:
        f = freq * ratio * (1.0 + detune)
        if f > SR * 0.47:
            continue
        phase = RNG.uniform(0, 2 * math.pi)
        out += pamp * np.sin(2 * math.pi * f * t + phase) * np.exp(-t * (decay * pdecay))
    a = max(1, n_of(attack))
    out[:a] *= np.linspace(0.0, 1.0, a)
    return out * amp


def pluck(freq: float, dur: float, amp: float = 1.0, bright: float = 0.55) -> np.ndarray:
    """Karplus-Strong-ish plucked string (noise excitation + averaging loop)."""
    n = n_of(dur)
    period = max(2, int(SR / freq))
    buf = RNG.uniform(-1.0, 1.0, period)
    out = np.empty(n)
    idx = 0
    prev = 0.0
    damp = bright
    for i in range(n):
        cur = buf[idx]
        out[i] = cur
        nxt = 0.5 * (cur + prev) * damp
        buf[idx] = nxt
        prev = cur
        idx = (idx + 1) % period
    a = max(1, n_of(0.002))
    out[:a] *= np.linspace(0.0, 1.0, a)
    env = np.exp(-t_axis(n) * 3.0)
    return out * env * amp


def pad(notes, dur: float, amp: float = 1.0, swell: float = 0.35,
        detune_cents: float = 6.0, brightness: float = 2600.0) -> np.ndarray:
    """Warm detuned additive pad with a slow swell and a gentle LFO."""
    n = n_of(dur)
    t = t_axis(n)
    out = np.zeros(n)
    for k, m in enumerate(notes):
        base = midi_hz(m)
        for d in (-detune_cents, 0.0, detune_cents):
            f = base * (2.0 ** (d / 1200.0))
            vib = 1.0 + 0.0018 * np.sin(2 * math.pi * (0.18 + 0.05 * k) * t + RNG.uniform(0, 6.28))
            ph = RNG.uniform(0, 6.28)
            sig = np.sin(2 * math.pi * f * vib * t + ph)
            sig += 0.28 * np.sin(2 * math.pi * 2 * f * vib * t + ph * 1.7)
            sig += 0.12 * np.sin(2 * math.pi * 3 * f * vib * t + ph * 2.3)
            out += sig / 3.0
    out /= max(1, len(notes))
    # slow amplitude motion
    lfo = 1.0 + 0.12 * np.sin(2 * math.pi * 0.13 * t + 1.1)
    env = np.ones(n)
    a = max(1, n_of(swell))
    env[:a] = np.linspace(0.0, 1.0, a) ** 1.6
    env[a:] = 1.0
    tail = max(1, n_of(dur * 0.45))
    env[-tail:] *= np.linspace(1.0, 0.0, tail) ** 1.3
    out = out * env * lfo
    return spectral_shape(out, fft_bandpass(n, 60.0, brightness, tilt=-0.1)) * amp


def whoosh(dur: float, f_start: float, f_end: float, amp: float = 1.0,
           bw: float = 2.2) -> np.ndarray:
    """Noise swept through a moving band (meteor / wind / wing)."""
    n = n_of(dur)
    t = t_axis(n)
    # piecewise spectral filtering in 12 blocks — cheap and vectorised enough
    blocks = 14
    out = np.zeros(n)
    edges = np.linspace(0, n, blocks + 1).astype(int)
    for i in range(blocks):
        s, e = edges[i], edges[i + 1]
        if e <= s:
            continue
        frac = (i + 0.5) / blocks
        f = f_start * ((f_end / f_start) ** frac)
        seg = RNG.standard_normal(e - s)
        seg = spectral_shape(seg, fft_bandpass(e - s, f / bw, f * bw))
        out[s:e] = seg
    # amplitude envelope: quick swell, long decay
    env = np.ones(n)
    a = max(1, n_of(dur * 0.18))
    env[:a] = np.linspace(0.0, 1.0, a) ** 1.4
    d = max(1, n - a)
    env[a:] = np.exp(-np.linspace(0.0, 1.0, d) * 3.4)
    return out * env * amp


def gong_hit(dur: float, amp: float = 1.0) -> np.ndarray:
    """Deep tam-tam style gong: low inharmonic partials + noise transient."""
    n = n_of(dur)
    t = t_axis(n)
    out = np.zeros(n)
    base = 61.7
    for ratio, pamp, pdecay in [
        (1.0, 1.00, 0.55), (2.03, 0.55, 0.85), (2.98, 0.40, 1.10),
        (4.15, 0.26, 1.45), (5.62, 0.18, 1.85), (7.31, 0.11, 2.30),
        (9.83, 0.07, 2.80),
    ]:
        out += pamp * np.sin(2 * math.pi * base * ratio * t + RNG.uniform(0, 6.28)) * np.exp(-t * pdecay)
    transient = noise(n, 180.0, 3600.0, tilt=-0.6) * np.exp(-t * 26.0)
    out += transient * 0.5
    out[: max(1, n_of(0.006))] *= np.linspace(0.0, 1.0, max(1, n_of(0.006)))
    return out * amp


def fire_crackle(n: int, density: float = 30.0, amp: float = 1.0) -> np.ndarray:
    """Sparse short noise pops (burning embers)."""
    out = np.zeros(n)
    count = int(density)
    for _ in range(count):
        pos = int(RNG.uniform(0, max(1, n - 400)))
        dur = int(RNG.uniform(0.004, 0.022) * SR)
        dur = max(8, min(dur, n - pos))
        env = np.exp(-np.arange(dur) / (dur * 0.35))
        pop = RNG.standard_normal(dur) * env
        out[pos:pos + dur] += pop * RNG.uniform(0.2, 1.0)
    return spectral_shape(out, fft_bandpass(n, 900.0, 7200.0)) * amp


def soft_limit(x: np.ndarray, ceiling: float) -> np.ndarray:
    """Tanh knee limiter — rounds peaks instead of hard-clipping them."""
    peak = float(np.max(np.abs(x))) + 1e-12
    drive = peak / ceiling
    if drive <= 1.0:
        return x
    return np.tanh(x * (1.0 / ceiling) * 0.98) * ceiling / 0.98 * 0.98


def fade(x: np.ndarray, fade_in: float = 0.012, fade_out: float = 0.35) -> np.ndarray:
    n = x.size
    a = min(n, max(1, n_of(fade_in)))
    x[:a] *= np.linspace(0.0, 1.0, a) ** 1.2
    b = min(n, max(1, n_of(fade_out)))
    x[-b:] *= np.linspace(1.0, 0.0, b) ** 1.6
    x[0] = 0.0
    x[-1] = 0.0
    return x


# --------------------------------------------------------------- loudness (BS.1770)
def _biquad(x: np.ndarray, b0: float, b1: float, b2: float,
            a1: float, a2: float) -> np.ndarray:
    y = np.empty_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i in range(x.size):
        xi = x[i]
        yi = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, xi
        y2, y1 = y1, yi
        y[i] = yi
    return y


def k_weight(x: np.ndarray) -> np.ndarray:
    """ITU-R BS.1770 K-weighting (high shelf + high pass) at SR."""
    # high shelf ~ +4 dB above 1.7 kHz
    f0, gain_db, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    A = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * f0 / SR
    alpha = math.sin(w0) / (2.0 * q)
    cw = math.cos(w0)
    sa = 2.0 * math.sqrt(A) * alpha
    b0 = A * ((A + 1) + (A - 1) * cw + sa)
    b1 = -2 * A * ((A - 1) + (A + 1) * cw)
    b2 = A * ((A + 1) + (A - 1) * cw - sa)
    a0 = (A + 1) - (A - 1) * cw + sa
    a1 = 2 * ((A - 1) - (A + 1) * cw)
    a2 = (A + 1) - (A - 1) * cw - sa
    y = _biquad(x, b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
    # high pass @ 38 Hz
    f0, q = 38.13547087602444, 0.5003270373238773
    w0 = 2.0 * math.pi * f0 / SR
    alpha = math.sin(w0) / (2.0 * q)
    cw = math.cos(w0)
    b0 = (1 + cw) / 2.0
    b1 = -(1 + cw)
    b2 = (1 + cw) / 2.0
    a0 = 1 + alpha
    a1 = -2 * cw
    a2 = 1 - alpha
    return _biquad(y, b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)


def integrated_lufs(x: np.ndarray) -> float:
    if x.size < int(0.4 * SR):
        return -120.0
    y = k_weight(x)
    block = int(round(0.4 * SR))
    hop = int(round(0.1 * SR))
    ms = []
    for s in range(0, y.size - block + 1, hop):
        ms.append(float(np.mean(y[s:s + block] ** 2)))
    ms = np.array(ms)
    ms = ms[ms > 0]
    if ms.size == 0:
        return -120.0
    loud = -0.691 + 10.0 * np.log10(ms)
    keep = loud > -70.0
    if not np.any(keep):
        return -120.0
    loud, ms = loud[keep], ms[keep]
    rel = -0.691 + 10.0 * math.log10(float(np.mean(ms))) - 10.0
    keep2 = loud > rel
    if not np.any(keep2):
        keep2 = np.ones_like(loud, dtype=bool)
    ms = ms[keep2]
    return float(-0.691 + 10.0 * math.log10(float(np.mean(ms))))


def true_peak(x: np.ndarray, oversample: int = 4) -> float:
    n = x.size
    if n < 2:
        return 20.0 * math.log10(abs(float(x[0])) + 1e-12)
    grid = np.linspace(0.0, n - 1.0, n * oversample)
    up = np.interp(grid, np.arange(n, dtype=np.float64), x)
    peak = float(np.max(np.abs(up)))
    return 20.0 * math.log10(peak + 1e-12)


def normalize(x: np.ndarray, target_lufs: float = TARGET_LUFS,
              tp_ceil: float = TRUE_PEAK_CEIL) -> np.ndarray:
    cur = integrated_lufs(x)
    if cur > -119.0:
        x = x * (10.0 ** ((target_lufs - cur) / 20.0))
    x = soft_limit(x, 10.0 ** (tp_ceil / 20.0))
    # one more gentle pass if the limiter pushed loudness up
    cur = integrated_lufs(x)
    if cur > -119.0 and abs(cur - target_lufs) > 0.4:
        x = x * (10.0 ** ((target_lufs - cur) / 20.0))
        x = soft_limit(x, 10.0 ** (tp_ceil / 20.0))
    return x


def write_wav(path: str, x: np.ndarray) -> None:
    data = np.clip(x, -1.0, 1.0)
    pcm = np.round(data * 32767.0).astype('<i2')
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# --------------------------------------------------------------------------- scenes
# D major pentatonic (D E F# A B) — warm, "cổ phong", no semitone rubbing.
PENTA_D = [62, 64, 66, 69, 71, 74, 76, 78, 81]
PENTA_C = [60, 62, 64, 67, 69, 72, 74, 76, 79]  # C major pentatonic (hopeful)


def gen_hoasen() -> np.ndarray:
    """Hoa sen nở — 9 s. Water bed → plucked pentatonic bells → bloom swell."""
    dur = 9.0
    n = n_of(dur)
    out = np.zeros(n)

    # 1) still water: very soft filtered noise with slow amplitude motion
    water = noise(n, 120.0, 1400.0, tilt=-0.35)
    t = t_axis(n)
    water *= 0.10 * (1.0 + 0.35 * np.sin(2 * math.pi * 0.09 * t + 0.6))
    out += water

    # 2) bloom swell: filtered noise rising in brightness 0.8 → 3.0 s
    swell_n = n_of(3.4)
    swell = np.zeros(swell_n)
    blocks = 16
    edges = np.linspace(0, swell_n, blocks + 1).astype(int)
    for i in range(blocks):
        s, e = edges[i], edges[i + 1]
        frac = (i + 1) / blocks
        seg = RNG.standard_normal(e - s)
        seg = spectral_shape(seg, fft_bandpass(e - s, 300.0, 700.0 + 4200.0 * frac))
        swell[s:e] = seg
    env = np.ones(swell_n)
    a = n_of(1.5)
    env[:a] = np.linspace(0.0, 1.0, a) ** 2.0
    d = swell_n - a
    env[a:] = np.exp(-np.linspace(0.0, 1.0, d) * 4.2)
    out[n_of(0.9):n_of(0.9) + swell_n] += (swell * env) * 0.13

    # 3) warm pad (D2 A2 D3 F#3) swelling under everything
    out += pad([50, 57, 62, 66], dur, amp=0.16, swell=2.6, brightness=1900.0)

    # 4) plucked bells: a slow, sparse melodic figure
    figure = [(0.00, 74), (0.55, 78), (1.15, 81), (1.95, 76), (2.60, 74),
              (3.30, 71), (4.05, 74), (4.85, 78), (5.55, 81), (6.40, 83),
              (7.15, 81), (7.85, 78)]
    for start, m in figure:
        v = bell(midi_hz(m), 3.6, amp=0.26, decay=1.5, detune=RNG.uniform(-0.0012, 0.0012))
        body = pluck(midi_hz(m - 12), 3.6, amp=0.10)
        v += body[: v.size]
        s = n_of(start)
        e = min(n, s + v.size)
        out[s:e] += v[: e - s]

    # 5) water droplets (short downward chirps), scattered
    for _ in range(9):
        start = RNG.uniform(0.4, dur - 1.2)
        f0 = RNG.uniform(900.0, 1800.0)
        f1 = f0 * RNG.uniform(0.42, 0.62)
        dn = n_of(0.16)
        tt = t_axis(dn)
        inst = np.sin(2 * math.pi * (f0 + (f1 - f0) * (tt / 0.16) ** 0.6) * tt)
        inst *= np.exp(-tt * 26.0) * RNG.uniform(0.06, 0.15)
        s = n_of(start)
        e = min(n, s + dn)
        out[s:e] += inst[: e - s]

    # 6) firefly shimmer at the top
    shimmer = noise(n, 5200.0, 11000.0) * 0.020
    shimmer *= 0.5 + 0.5 * np.sin(2 * math.pi * 0.31 * t + 2.0)
    out += shimmer

    out = reverb(out, seconds=2.9, wet=0.40, bright_hz=6000.0)
    return fade(normalize(out), 0.02, 0.9)


def gen_saobang() -> np.ndarray:
    """Mưa sao băng — 10 s. Night-air pad + 6 meteor whooshes + sparkle tails."""
    dur = 10.0
    n = n_of(dur)
    out = np.zeros(n)
    t = t_axis(n)

    # 1) night air: breathy high pad
    air = noise(n, 700.0, 9000.0, tilt=-0.25)
    air *= 0.075 * (0.65 + 0.35 * np.sin(2 * math.pi * 0.07 * t + 0.4))
    out += air

    # 2) deep sub swell at the very start (the "sky opening")
    sub = np.sin(2 * math.pi * 46.0 * t) * np.exp(-t * 1.1) * 0.16
    out += sub

    # 3) ethereal pad in A minor-ish colour (A2 E3 A3 C4)
    out += pad([45, 52, 57, 60, 64], dur, amp=0.15, swell=3.2, brightness=2400.0)

    # 4) meteors: 6 swooshes with rising-then-falling brightness
    meteors = [(0.55, 3200.0, 780.0, 1.15, 0.32),
               (1.85, 4200.0, 900.0, 0.95, 0.26),
               (3.05, 2600.0, 620.0, 1.40, 0.30),
               (4.60, 5000.0, 1100.0, 0.80, 0.22),
               (6.10, 3600.0, 820.0, 1.25, 0.28),
               (7.75, 3000.0, 700.0, 1.10, 0.24)]
    for start, f_hi, f_lo, length, amp in meteors:
        w = whoosh(length, f_hi, f_lo, amp=amp, bw=2.6)
        # a small "impact" ping when it fades out
        s = n_of(start)
        e = min(n, s + w.size)
        out[s:e] += w[: e - s]
        ping_at = start + length * 0.72
        p = bell(midi_hz(RNG.choice([86, 88, 91, 93])), 2.2, amp=0.10, decay=2.6)
        ps = n_of(ping_at)
        pe = min(n, ps + p.size)
        if pe > ps:
            out[ps:pe] += p[: pe - ps]

    # 5) sparse sparkle bells falling from the sky
    for _ in range(22):
        start = RNG.uniform(0.3, dur - 1.6)
        m = int(RNG.choice([84, 86, 88, 91, 93, 96]))
        b = bell(midi_hz(m), 1.6, amp=RNG.uniform(0.03, 0.085), decay=3.0)
        s = n_of(start)
        e = min(n, s + b.size)
        out[s:e] += b[: e - s]

    # 6) aurora shimmer: slow-moving narrow noise band
    for k, centre in enumerate([880.0, 1320.0, 1760.0]):
        band = noise(n, centre * 0.92, centre * 1.08)
        band *= 0.014 * (0.5 + 0.5 * np.sin(2 * math.pi * (0.11 + 0.03 * k) * t + k))
        out += band

    out = reverb(out, seconds=3.4, wet=0.46, bright_hz=7200.0)
    return fade(normalize(out), 0.02, 1.0)


def gen_cauvong() -> np.ndarray:
    """Cầu vồng nguyện ước — 8 s. Rising major arpeggio, bells, hopeful pad."""
    dur = 8.0
    n = n_of(dur)
    out = np.zeros(n)

    # 1) clearing-rain bed: soft noise that fades as the rainbow appears
    rain = noise(n, 400.0, 6200.0, tilt=-0.3)
    t = t_axis(n)
    rain *= 0.11 * np.exp(-t * 0.55) * (0.7 + 0.3 * np.sin(2 * math.pi * 3.1 * t) ** 2)
    out += rain

    # 2) hopeful pad: C major add9 (C3 G3 C4 E4 D4)
    out += pad([48, 55, 60, 64, 62], dur, amp=0.19, swell=1.9, brightness=2800.0)

    # 3) rising arpeggio — the "wish" climbing
    rising = [60, 64, 67, 71, 72, 76, 79, 84]
    for i, m in enumerate(rising):
        start = 0.35 + i * 0.42
        b = bell(midi_hz(m), 3.2, amp=0.20 - i * 0.008, decay=1.7)
        s = n_of(start)
        e = min(n, s + b.size)
        out[s:e] += b[: e - s]

    # 4) golden sparkle layer at the top of the arc
    for _ in range(26):
        start = RNG.uniform(2.6, 7.0)
        m = int(RNG.choice([88, 91, 93, 96, 98]))
        b = bell(midi_hz(m), 1.4, amp=RNG.uniform(0.02, 0.06), decay=3.4)
        s = n_of(start)
        e = min(n, s + b.size)
        out[s:e] += b[: e - s]

    # 5) two soft "chime" accents at the ends of the rainbow
    for at in (2.2, 5.4):
        c = bell(midi_hz(84), 3.0, amp=0.11, decay=1.3, detune=0.002)
        s = n_of(at)
        e = min(n, s + c.size)
        out[s:e] += c[: e - s]

    out = reverb(out, seconds=2.7, wet=0.38, bright_hz=6800.0)
    return fade(normalize(out), 0.02, 0.8)


def gen_tuyet() -> np.ndarray:
    """Mưa tuyết — 7 s. Soft wind, sparse crystalline bells, icy drone."""
    dur = 7.0
    n = n_of(dur)
    t = t_axis(n)
    out = np.zeros(n)

    # 1) wind: slow, band-limited noise with drifting amplitude
    wind = noise(n, 180.0, 2600.0, tilt=-0.4)
    wind *= 0.13 * (0.55 + 0.45 * np.sin(2 * math.pi * 0.11 * t + 1.3))
    out += wind

    # 2) icy drone: two high sines with slow beating
    drone = (np.sin(2 * math.pi * midi_hz(88) * t + 0.3)
             + 0.7 * np.sin(2 * math.pi * midi_hz(95) * t + 1.9))
    drone *= 0.030 * (0.6 + 0.4 * np.sin(2 * math.pi * 0.17 * t))
    out += drone

    # 3) crystalline bells — sparse, high, with long tails
    times = [0.25, 0.95, 1.45, 2.30, 2.95, 3.60, 4.30, 4.85, 5.50, 6.05]
    for start in times:
        m = int(RNG.choice([84, 86, 88, 91, 93, 96]))
        b = bell(midi_hz(m), 2.4, amp=RNG.uniform(0.08, 0.15), decay=2.2,
                 partials=[(1.0, 1.0, 1.0), (2.76, 0.30, 1.8), (5.40, 0.12, 2.6),
                           (8.93, 0.05, 3.4)])
        s = n_of(start)
        e = min(n, s + b.size)
        out[s:e] += b[: e - s]

    # 4) soft low pad to keep it warm underneath
    out += pad([57, 62, 64], dur, amp=0.10, swell=1.6, brightness=1500.0)

    # 5) "snow landing" soft ticks
    for _ in range(14):
        start = RNG.uniform(0.6, dur - 0.4)
        dn = n_of(0.05)
        inst = noise(dn, 2200.0, 7000.0) * np.exp(-np.arange(dn) / (dn * 0.28))
        inst *= RNG.uniform(0.02, 0.05)
        s = n_of(start)
        e = min(n, s + dn)
        out[s:e] += inst[: e - s]

    out = reverb(out, seconds=2.8, wet=0.42, bright_hz=7800.0)
    return fade(normalize(out), 0.02, 0.75)


def gen_rongvang() -> np.ndarray:
    """Rồng vàng thịnh vượng — 13 s. Gong, brass swell, pentatonic fanfare, embers."""
    dur = 13.0
    n = n_of(dur)
    t = t_axis(n)
    out = np.zeros(n)

    # 1) opening gong (padded to the full length so it can be summed directly)
    g = gong_hit(6.0, amp=0.42)
    out[: g.size] += g

    # 2) brass swell: detuned saw stack through a rising low-pass
    brass = np.zeros(n)
    chord = [38, 45, 50, 57]  # D2 A2 D3 A3
    for m in chord:
        f = midi_hz(m)
        for d in (-7.0, 0.0, 7.0):
            ff = f * (2.0 ** (d / 1200.0))
            ph = RNG.uniform(0, 6.28)
            saw = np.zeros(n)
            for h in range(1, 14):
                if ff * h > SR * 0.46:
                    break
                saw += np.sin(2 * math.pi * ff * h * t + ph * h) / h
            brass += saw
    brass /= 12.0
    # rising filter: 12 blocks, 400 Hz → 5.5 kHz
    blocks = 26
    edges = np.linspace(0, n, blocks + 1).astype(int)
    filtered = np.zeros(n)
    for i in range(blocks):
        s, e = edges[i], edges[i + 1]
        if e <= s:
            continue
        frac = (i + 0.5) / blocks
        cutoff = 400.0 + 5100.0 * (frac ** 1.4)
        filtered[s:e] = spectral_shape(brass[s:e], fft_bandpass(e - s, 90.0, cutoff))
    env = np.ones(n)
    a = n_of(2.4)
    env[:a] = np.linspace(0.0, 1.0, a) ** 2.2
    d = n - a
    env[a:] = np.exp(-np.linspace(0.0, 1.0, d) * 2.6)
    out += filtered * env * 0.20

    # 3) fanfare: pentatonic hits, strong at the reveal
    fanfare = [(0.60, 62, 0.18), (0.95, 66, 0.16), (1.30, 69, 0.17),
               (1.70, 74, 0.20), (2.55, 71, 0.14), (2.90, 74, 0.15),
               (3.30, 78, 0.18), (4.10, 81, 0.20), (5.20, 78, 0.13),
               (6.30, 74, 0.12), (7.40, 69, 0.10)]
    for start, m, amp in fanfare:
        b = bell(midi_hz(m), 3.4, amp=amp, decay=1.35,
                 partials=[(1.0, 1.0, 1.0), (2.0, 0.55, 1.4), (3.02, 0.32, 1.9),
                           (4.05, 0.18, 2.5), (5.10, 0.09, 3.1)])
        body = pluck(midi_hz(m), 3.4, amp=amp * 0.35)
        b += body[: b.size]
        s = n_of(start)
        e = min(n, s + b.size)
        out[s:e] += b[: e - s]

    # 4) dragon roar: low formant-ish noise swell with slow pitch motion
    roar_n = n_of(4.2)
    roar = np.zeros(roar_n)
    rblocks = 18
    redges = np.linspace(0, roar_n, rblocks + 1).astype(int)
    for i in range(rblocks):
        s, e = redges[i], redges[i + 1]
        if e <= s:
            continue
        frac = (i + 0.5) / rblocks
        # two moving formant bands
        seg = RNG.standard_normal(e - s)
        f1 = 240.0 + 300.0 * frac
        seg = spectral_shape(seg, fft_bandpass(e - s, f1 * 0.55, f1 * 1.7))
        seg2 = RNG.standard_normal(e - s)
        f2 = 720.0 + 900.0 * frac
        seg2 = spectral_shape(seg2, fft_bandpass(e - s, f2 * 0.7, f2 * 1.5))
        roar[s:e] = seg * 0.7 + seg2 * 0.45
    renv = np.ones(roar_n)
    ra = n_of(0.55)
    renv[:ra] = np.linspace(0.0, 1.0, ra) ** 1.6
    rd = roar_n - ra
    renv[ra:] = np.exp(-np.linspace(0.0, 1.0, rd) * 3.0)
    rs = n_of(1.15)
    re_ = min(n, rs + roar_n)
    out[rs:re_] += (roar * renv)[: re_ - rs] * 0.115

    # 5) fire embers crackling through the tail
    out[n_of(3.0):] += fire_crackle(n - n_of(3.0), density=34.0, amp=0.055)

    # 6) final shimmer — prosperity sparkle
    shim = noise(n, 4200.0, 10800.0) * 0.030
    shim *= np.clip((t - 2.4) / 2.0, 0.0, 1.0) * np.clip((dur - t) / 3.0, 0.0, 1.0)
    out += shim

    out = reverb(out, seconds=3.6, wet=0.40, bright_hz=6400.0)
    return fade(normalize(out), 0.025, 1.3)


# --------------------------------------------------------------------------- main
SCENES = {
    "hoasen": gen_hoasen,
    "saobang": gen_saobang,
    "cauvong": gen_cauvong,
    "tuyet": gen_tuyet,
    "rongvang": gen_rongvang,
}


def main() -> int:
    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"DNK gift sound generator — SR={SR} Hz, mono, 16-bit")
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
