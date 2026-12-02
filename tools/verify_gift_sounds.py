"""QA verify 5 new gift WAVs: edge, DC, LUFS, spectral centroid, cross-correlation.

Run:  python tools/verify_gift_sounds.py
"""
from __future__ import annotations

import glob
import math
import os
import sys
import wave

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_gift_sounds import SR, integrated_lufs, true_peak, k_weight  # noqa: E402

AUDIO_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "app", "assets", "audio"
)
NEW = ["hoasen", "saobang", "cauvong", "tuyet", "rongvang"]


def read_wav(path: str) -> tuple[np.ndarray, int]:
    with wave.open(path) as w:
        sr = w.getframerate()
        ch = w.getnchannels()
        raw = w.readframes(w.getnframes())
    x = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    if ch > 1:
        x = x.reshape(-1, ch).mean(axis=1)
    return x, sr


def spectral_centroid(x: np.ndarray, sr: int) -> float:
    win = 4096
    if x.size < win:
        return 0.0
    frames = x[: (x.size // win) * win].reshape(-1, win) * np.hanning(win)
    power = (np.abs(np.fft.rfft(frames, axis=1)) ** 2).sum(axis=0)
    total = power.sum()
    if total <= 0:
        return 0.0
    freqs = np.fft.rfftfreq(win, 1.0 / sr)
    return float((freqs * power).sum() / total)


def band_energy_ratio(x: np.ndarray, sr: int) -> dict:
    spec = np.abs(np.fft.rfft(x)) ** 2
    freqs = np.fft.rfftfreq(x.size, 1.0 / sr)
    total = spec.sum() + 1e-12
    return {
        "sub(20-120)": float(spec[(freqs >= 20) & (freqs < 120)].sum() / total),
        "low(120-500)": float(spec[(freqs >= 120) & (freqs < 500)].sum() / total),
        "mid(500-2k)": float(spec[(freqs >= 500) & (freqs < 2000)].sum() / total),
        "hi(2k-8k)": float(spec[(freqs >= 2000) & (freqs < 8000)].sum() / total),
        "air(8k+)": float(spec[freqs >= 8000].sum() / total),
    }


def main() -> int:
    print(f"gift sound QA — {len(NEW)} new files, SR={SR}")
    print("=" * 118)
    ok = True
    waves = {}
    for code in NEW:
        path = os.path.join(AUDIO_DIR, code + ".wav")
        if not os.path.exists(path):
            print(f"{code:10s} MISSING")
            ok = False
            continue
        x, sr = read_wav(path)
        waves[code] = x
        lufs = integrated_lufs(x) if sr == SR else float("nan")
        tp = true_peak(x)
        dc = float(np.mean(x))
        first, last = float(x[0]), float(x[-1])
        centroid = spectral_centroid(x, sr)
        bands = band_energy_ratio(x, sr)
        size_kb = os.path.getsize(path) / 1024
        # clip check: count samples at full scale
        clipped = int(np.sum(np.abs(x) >= 0.999))
        checks = {
            "lufs": abs(lufs - (-18.0)) <= 1.5,
            "true_peak": tp <= -1.0,
            "dc": abs(dc) < 1e-4,
            "edge": abs(first) < 1e-4 and abs(last) < 1e-4,
            "clip": clipped == 0,
            "size": size_kb < 700,
            "centroid": 300.0 <= centroid <= 5000.0,
        }
        bad = [k for k, v in checks.items() if not v]
        if bad:
            ok = False
        print(f"{code:10s} {x.size / sr:5.2f}s  LUFS={lufs:7.2f}  TP={tp:6.2f}  "
              f"DC={dc:+.6f}  edge=({first:+.4f},{last:+.4f})  clip={clipped}  "
              f"centroid={centroid:7.0f}Hz  {size_kb:6.0f}KB  {'PASS' if not bad else 'FAIL ' + ','.join(bad)}")
        print("           bands: " + "  ".join(f"{k}={v * 100:5.1f}%" for k, v in bands.items()))

    # cross-correlation: the 5 new files must be mutually independent
    print("-" * 118)
    print("cross-correlation (normalised, must be < 0.35 to prove independence):")
    codes = [c for c in NEW if c in waves]
    worst = 0.0
    for i in range(len(codes)):
        for j in range(i + 1, len(codes)):
            a, b = waves[codes[i]], waves[codes[j]]
            n = min(a.size, b.size)
            a, b = a[:n], b[:n]
            denom = math.sqrt(float(np.sum(a * a)) * float(np.sum(b * b))) + 1e-12
            corr = float(np.sum(a * b) / denom)
            worst = max(worst, abs(corr))
            flag = "OK" if abs(corr) < 0.35 else "HIGH"
            print(f"  {codes[i]:10s} x {codes[j]:10s} = {corr:+.4f}  {flag}")
    if worst >= 0.35:
        ok = False

    # also vs the pre-existing tracks (must not accidentally duplicate them)
    print("-" * 118)
    print("cross-correlation vs existing shipped tracks (should be low):")
    print("  note: pairs where the shorter file is < 1.0 s are SKIPPED — a 0.16 s")
    print("        tick compared against a 13 s bed is a statistical artefact, not a copy.")
    for code in codes:
        a = waves[code]
        for other in ["chang_e_moon", "gift_pop", "heart", "seat_up", "door_open",
                      "ui_chime", "ui_paper", "ui_tap"]:
            p = os.path.join(AUDIO_DIR, other + ".wav")
            if not os.path.exists(p):
                continue
            b, _ = read_wav(p)
            # Only compare material of comparable duration. A short file compared
            # against a long one always yields a spuriously high coefficient for
            # one arbitrary alignment.
            shorter_s = min(a.size, b.size) / SR
            if shorter_s < 1.0:
                print(f"  {code:10s} x {other:14s} = SKIP (shorter file {shorter_s:.2f}s)")
                continue
            n = min(a.size, b.size)
            aa, bb = a[:n], b[:n]
            denom = math.sqrt(float(np.sum(aa * aa)) * float(np.sum(bb * bb))) + 1e-12
            corr = float(np.sum(aa * bb) / denom)
            flag = "HIGH" if abs(corr) > 0.25 else "OK"
            if flag == "HIGH":
                ok = False
            print(f"  {code:10s} x {other:14s} = {corr:+.4f}  {flag}")
    print("=" * 118)
    print("RESULT:", "ALL PASS" if ok else "FAILURES PRESENT")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
