"""Regenerate `app/assets/audio/chang_e_moon.wav` — the Chang'e gift theme.

`GiftSoundService.changEAsset` and `assets/audio/README_AUDIO.md` both reference
this file, but it was missing from the bundle: the Hằng Nga gift played its 14 s
animation in silence. This script rebuilds it with the same generator that
produced the other gift tracks (`gen_missing_gift_sounds.py`), so the timbre
stays in-family and the file is original DSP work, not sampled material.

Run with the repo's runtime Python (numpy required):

    & $py -I tools/gen_chang_e_moon.py          # write the file
    & $py -I tools/gen_chang_e_moon.py --check  # report only, write nothing

The 44.1 kHz / -16 LUFS target from README_AUDIO.md is applied here: the
generator's native 48 kHz output is resampled and levelled so the file matches
the spec table in that document.
"""

from __future__ import annotations

import argparse
import math
import os
import sys
import wave

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from gen_missing_gift_sounds import SR, gen_hangnga  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_PATH = os.path.join(ROOT, "app", "assets", "audio", "chang_e_moon.wav")
TARGET_SR = 44_100
TARGET_LUFS = -16.0


def integrated_lufs(x: np.ndarray, sr: int) -> float:
    """K-weighted integrated loudness, absolute-gated (BS.1770, short form)."""
    # K-weighting: a high shelf at 1.5 kHz plus a 38 Hz high-pass, applied as
    # two biquads in cascade (coefficients for 48 kHz scaled from the spec).
    k = _k_weight(x, sr)
    block = int(0.4 * sr)
    hop = int(0.1 * sr)
    if len(k) < block:
        return -70.0
    powers: list[float] = []
    for start in range(0, len(k) - block + 1, hop):
        seg = k[start : start + block]
        powers.append(float(np.mean(seg * seg)))
    if not powers:
        return -70.0
    p = np.asarray(powers)
    loud = -0.691 + 10.0 * np.log10(np.maximum(p, 1e-12))
    gated = p[loud > -70.0]
    if gated.size == 0:
        return -70.0
    mean_power = float(np.mean(gated))
    rel = -0.691 + 10.0 * np.log10(max(mean_power, 1e-12)) - 10.0
    gated2 = p[(loud > -70.0) & (loud > rel)]
    if gated2.size == 0:
        gated2 = gated
    return -0.691 + 10.0 * np.log10(max(float(np.mean(gated2)), 1e-12))


def _k_weight(x: np.ndarray, sr: int) -> np.ndarray:
    y = _biquad(x, *_high_shelf(sr, 1681.974450955533, 3.999843853973347, 0.7071752369554196))
    return _biquad(y, *_high_pass(sr, 38.13547087602444, 0.5003270373238773))


def _high_shelf(sr: int, f0: float, gain_db: float, q: float):
    a = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * f0 / sr
    alpha = math.sin(w0) / (2.0 * q)
    cosw = math.cos(w0)
    b0 = a * ((a + 1) + (a - 1) * cosw + 2 * math.sqrt(a) * alpha)
    b1 = -2 * a * ((a - 1) + (a + 1) * cosw)
    b2 = a * ((a + 1) + (a - 1) * cosw - 2 * math.sqrt(a) * alpha)
    a0 = (a + 1) - (a - 1) * cosw + 2 * math.sqrt(a) * alpha
    a1 = 2 * ((a - 1) - (a + 1) * cosw)
    a2 = (a + 1) - (a - 1) * cosw - 2 * math.sqrt(a) * alpha
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def _high_pass(sr: int, f0: float, q: float):
    w0 = 2.0 * math.pi * f0 / sr
    alpha = math.sin(w0) / (2.0 * q)
    cosw = math.cos(w0)
    b0 = (1 + cosw) / 2
    b1 = -(1 + cosw)
    b2 = (1 + cosw) / 2
    a0 = 1 + alpha
    a1 = -2 * cosw
    a2 = 1 - alpha
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def _biquad(x: np.ndarray, b0, b1, b2, a1, a2) -> np.ndarray:
    y = np.empty_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, cur in enumerate(x):
        out = b0 * cur + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        y[i] = out
        x2, x1 = x1, cur
        y2, y1 = y1, out
    return y


def resample(x: np.ndarray, src_sr: int, dst_sr: int) -> np.ndarray:
    if src_sr == dst_sr:
        return x
    n = int(round(len(x) * dst_sr / src_sr))
    spec = np.fft.rfft(x)
    src_freqs = np.fft.rfftfreq(len(x), 1.0 / src_sr)
    dst_freqs = np.fft.rfftfreq(n, 1.0 / dst_sr)
    real = np.interp(dst_freqs, src_freqs, spec.real)
    imag = np.interp(dst_freqs, src_freqs, spec.imag)
    out = np.fft.irfft(real + 1j * imag, n)
    return out * (n / len(x))


def master(x: np.ndarray) -> np.ndarray:
    x = x - float(np.mean(x))
    x = resample(x, SR, TARGET_SR)

    # Spec: 250 ms fade-in, 400–600 ms fade-out (README_AUDIO.md, "Nhạc hiệu").
    n_in = int(TARGET_SR * 0.25)
    n_out = int(TARGET_SR * 0.5)
    x[:n_in] *= np.linspace(0.0, 1.0, n_in) ** 1.4
    x[-n_out:] *= np.linspace(1.0, 0.0, n_out) ** 1.2

    loud = integrated_lufs(x, TARGET_SR)
    gain = 10.0 ** ((TARGET_LUFS - loud) / 20.0)
    x = x * gain

    # True peak ceiling −1 dBTP (README: "Nhạc quà" ≤ −1 dBTP).
    ceiling = 10.0 ** (-1.0 / 20.0)
    peak = float(np.max(np.abs(x))) if x.size else 0.0
    if peak > ceiling:
        x = np.tanh(x / peak * 1.2) / math.tanh(1.2) * ceiling
    return x


def write(x: np.ndarray) -> None:
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    data = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(OUT_PATH, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(TARGET_SR)
        w.writeframes(data.tobytes())
    loud = integrated_lufs(np.asarray([v / 32767.0 for v in data], dtype=np.float64), TARGET_SR)
    peak_db = 20.0 * math.log10(max(1e-9, float(np.max(np.abs(x)))))
    size_kb = os.path.getsize(OUT_PATH) // 1024
    print(
        f"chang_e_moon.wav  {len(x) / TARGET_SR:5.2f}s  {TARGET_SR} Hz  "
        f"{loud:6.2f} LUFS  peak={peak_db:6.2f} dBFS  {size_kb:5d} KB"
    )


def report() -> int:
    if not os.path.exists(OUT_PATH):
        print(f"MISSING: {OUT_PATH}")
        return 1
    with wave.open(OUT_PATH, "rb") as w:
        frames = w.getnframes()
        sr = w.getframerate()
        raw = w.readframes(frames)
    x = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32767.0
    loud = integrated_lufs(x, sr)
    peak_db = 20.0 * math.log10(max(1e-9, float(np.max(np.abs(x)))))
    first = abs(float(x[0])) if x.size else 0.0
    last = abs(float(x[-1])) if x.size else 0.0
    ok = loud > -18.5 and loud < -13.5 and peak_db <= -0.9 and first < 0.01 and last < 0.01
    print(
        f"{'PASS' if ok else 'FAIL'}  {frames / sr:5.2f}s  {sr} Hz  "
        f"{loud:6.2f} LUFS  peak={peak_db:6.2f} dBFS  "
        f"edges={first:.4f}/{last:.4f}  {os.path.getsize(OUT_PATH) // 1024} KB"
    )
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="measure only, write nothing")
    args = parser.parse_args()
    if args.check:
        return report()
    print("Generating the Chang'e theme ->", OUT_PATH)
    write(master(gen_hangnga()))
    return report()


if __name__ == "__main__":
    sys.exit(main())
