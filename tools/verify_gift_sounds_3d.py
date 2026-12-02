#!/usr/bin/env python3
"""QA verify for the 5 new v3.5.0 3D-gift WAVs.

Checks the same house standard as `verify_gift_sounds.py`, plus:
  * cross-correlation among the five new tracks (they must be mutually independent);
  * cross-correlation against the five v3.4.0 painted tracks (must not duplicate).

Run:  python tools/verify_gift_sounds_3d.py
"""
from __future__ import annotations

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from gen_gift_sounds import integrated_lufs, true_peak  # noqa: E402
from verify_gift_sounds import (  # noqa: E402
    AUDIO_DIR,
    band_energy_ratio,
    read_wav,
    spectral_centroid,
)

NEW = ["tinhthe", "hanhtinh", "khoidiem", "nutthat", "xoayoc"]
OLD = ["hoasen", "saobang", "cauvong", "tuyet", "rongvang"]


def main() -> int:
    print("=" * 116)
    print("DNK v3.5.0 — 3D gift sound QA")
    print("=" * 116)
    ok = True
    waves: dict[str, np.ndarray] = {}

    for code in NEW:
        path = os.path.join(AUDIO_DIR, code + ".wav")
        if not os.path.exists(path):
            print(f"{code:10s} MISSING")
            ok = False
            continue
        x, sr = read_wav(path)
        waves[code] = x
        lufs = integrated_lufs(x)
        tp = true_peak(x)
        dc = float(np.mean(x))
        centroid = spectral_centroid(x, sr)
        bands = band_energy_ratio(x, sr)
        size_kb = os.path.getsize(path) / 1024
        clipped = int(np.sum(np.abs(x) >= 0.999))
        checks = {
            "lufs": abs(lufs - (-18.0)) <= 1.5,
            "true_peak": tp <= -1.0,
            "dc": abs(dc) < 1e-3,
            "edge": abs(float(x[0])) < 1e-4 and abs(float(x[-1])) < 1e-4,
            "clip": clipped == 0,
            "size": size_kb < 700,
            "centroid": 200.0 <= centroid <= 6000.0,
        }
        bad = [k for k, v in checks.items() if not v]
        if bad:
            ok = False
        verdict = "PASS" if not bad else "FAIL " + ",".join(bad)
        print(
            f"{code:10s} {x.size / sr:5.2f}s  LUFS={lufs:7.2f}  TP={tp:6.2f}  "
            f"DC={dc:+.6f}  centroid={centroid:6.0f}Hz  {size_kb:6.0f}KB  clip={clipped}  {verdict}"
        )
        print("           bands: " + "  ".join(f"{k}={v * 100:5.1f}%" for k, v in bands.items()))

    print("-" * 116)
    print("cross-correlation among the five NEW tracks (must be < 0.35):")
    worst = 0.0
    for i in range(len(NEW)):
        for j in range(i + 1, len(NEW)):
            a, b = waves.get(NEW[i]), waves.get(NEW[j])
            if a is None or b is None:
                continue
            n = min(a.size, b.size)
            aa, bb = a[:n], b[:n]
            denom = math.sqrt(float(np.sum(aa * aa)) * float(np.sum(bb * bb))) + 1e-12
            corr = float(np.sum(aa * bb) / denom)
            worst = max(worst, abs(corr))
            flag = "OK" if abs(corr) < 0.35 else "HIGH"
            if flag == "HIGH":
                ok = False
            print(f"  {NEW[i]:10s} x {NEW[j]:10s} = {corr:+.4f}  {flag}")
    print(f"  worst = {worst:.4f}")

    print("-" * 116)
    print("cross-correlation vs the five v3.4.0 painted tracks (must be < 0.25):")
    high = 0
    for code in NEW:
        a = waves.get(code)
        if a is None:
            continue
        for other in OLD:
            path = os.path.join(AUDIO_DIR, other + ".wav")
            if not os.path.exists(path):
                continue
            b, _ = read_wav(path)
            n = min(a.size, b.size)
            aa, bb = a[:n], b[:n]
            denom = math.sqrt(float(np.sum(aa * aa)) * float(np.sum(bb * bb))) + 1e-12
            corr = float(np.sum(aa * bb) / denom)
            if abs(corr) > 0.25:
                print(f"  {code:10s} x {other:10s} = {corr:+.4f}  HIGH")
                high += 1
                ok = False
    print(f"  ({high} pair(s) above 0.25 — silence means all independent)")

    print("-" * 116)
    print("cross-correlation vs the 10 shipped UI/ambience tracks (must be < 0.25):")
    high2 = 0
    for code in NEW:
        a = waves.get(code)
        if a is None:
            continue
        for other in ["chang_e_moon", "gift_pop", "heart", "seat_up", "door_open",
                      "ui_chime", "ui_paper", "ui_tap", "amb_night", "amb_water"]:
            path = os.path.join(AUDIO_DIR, other + ".wav")
            if not os.path.exists(path):
                continue
            b, _ = read_wav(path)
            # A bed compared against a 0.3 s tick is a statistical artefact: only
            # compare material of at least 1 s on both sides.
            if min(a.size, b.size) / 24000.0 < 1.0:
                continue
            n = min(a.size, b.size)
            aa, bb = a[:n], b[:n]
            denom = math.sqrt(float(np.sum(aa * aa)) * float(np.sum(bb * bb))) + 1e-12
            corr = float(np.sum(aa * bb) / denom)
            if abs(corr) > 0.25:
                print(f"  {code:10s} x {other:10s} = {corr:+.4f}  HIGH")
                high2 += 1
                ok = False
    print(f"  ({high2} pair(s) above 0.25)")

    print("=" * 116)
    print("RESULT:", "ALL PASS" if ok else "FAILURES PRESENT")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
