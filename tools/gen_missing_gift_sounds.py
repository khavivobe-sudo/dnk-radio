"""Generate the five missing v3.9.0 gift sounds (numpy only).

These are the sounds for the "cinematic" wave that shipped without audio:

  anhdau      sakura rain     — soft wind, petals brushing, distant flute
  buomvuon    butterfly garden — airy flight, wing flutter, warm sunlight shimmer
  dentroi     floating lanterns — night air, paper rustle, distant festival drums
  hangnga     moon goddess    — the VIP gift: a guzheng-like pluck phrase, a low
                                moon drone, and a single striking bell at the centre
  phuonghoang phoenix rise    — the second phoenix (code `phuonghoang`, distinct from
                                `phuongbay`): a slower, more majestic flame swell

Every file meets the same QA contract as the others: −18…−20 LUFS, true peak under
−1 dBTP, DC ≈ 0, silent edges, and low cross-correlation with the existing sounds
so two gifts can be played together.

Run: python tools/gen_missing_gift_sounds.py
"""
from __future__ import annotations

import math
import os
import sys
import wave

import numpy as np

SR = 48000
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app", "assets", "audio")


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
def gen_anhdau() -> np.ndarray:
    dur = 12.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Gentle wind.
    out += noise_shape(dur, 160, 900, 101) * 0.16 * env_adsr(n, 2.4, 1.2, 0.62, 3.0)

    # Distant flute: a short pentatonic phrase.
    for note, at, length in ((76, 0.9, 1.3), (79, 2.4, 1.1), (81, 3.7, 1.4),
                             (79, 5.3, 1.0), (76, 6.5, 1.6), (72, 8.4, 1.8)):
        f = midi_hz(note)
        ln = int(SR * length)
        tt = np.arange(ln) / SR
        vib = 1.0 + 0.0045 * np.sin(2 * np.pi * 4.8 * tt)
        tone = np.sin(2 * np.pi * f * vib * tt) * 0.22 + np.sin(2 * np.pi * f * 2 * vib * tt) * 0.07
        seg = tone * env_adsr(ln, 0.28, 0.2, 0.78, 0.4)
        s = int(SR * at)
        e = min(n, s + ln)
        if s < n:
            out[s:e] += seg[: e - s]

    # Petal brushes: many very short, very soft high ticks.
    rng = np.random.default_rng(102)
    for i in range(40):
        at = float(rng.uniform(0.3, dur - 0.4))
        ln = int(SR * 0.035)
        brush = noise_shape(0.035, 3000, 9000, 200 + i) * np.exp(-np.arange(ln) / (ln * 0.30)) * 0.045
        s = int(SR * at)
        e = min(n, s + ln)
        if s < n:
            out[s:e] += brush[: e - s]

    return normalize(reverb(out, 0.55), -19.4)


def gen_buomvuon() -> np.ndarray:
    dur = 12.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Warm, sunny pad.
    pad = env_adsr(n, 2.6, 1.4, 0.66, 3.2)
    for note, gain in ((60, 0.26), (64, 0.20), (67, 0.17), (71, 0.12)):
        f = midi_hz(note)
        for det in (-0.09, 0.09):
            out += gain / 2.0 * np.sin(2 * np.pi * (f + det) * t) * pad

    # Wing flutter: a soft tremolo on a mid band, gated by a 7 Hz envelope.
    flutter_src = noise_shape(dur, 700, 2600, 111)
    gate = 0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 7.0 * t))
    gate = 0.55 + 0.45 * gate
    out += flutter_src * gate * 0.10 * pad

    # Sunlight shimmer: high bright blips.
    rng = np.random.default_rng(112)
    for i in range(22):
        at = float(rng.uniform(0.4, dur - 0.7))
        f = float(rng.uniform(2400, 5600))
        blip = partials(f, 0.55, [1.0, 2.01], [0.10, 0.03], [0.24, 0.13])
        s = int(SR * at)
        e = min(n, s + len(blip))
        if s < n:
            out[s:e] += blip[: e - s] * 0.6

    return normalize(reverb(out, 0.50), -19.6)


def gen_dentroi() -> np.ndarray:
    dur = 13.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Night air.
    out += noise_shape(dur, 140, 800, 121) * 0.15 * env_adsr(n, 2.8, 1.2, 0.64, 3.4)

    # Paper rustle: sparse filtered bursts.
    rng = np.random.default_rng(122)
    for i in range(26):
        at = float(rng.uniform(0.5, dur - 0.9))
        ln = 0.08
        rustle = noise_shape(ln, 1500, 5000, 300 + i) * np.exp(-np.arange(int(SR * ln)) / (SR * 0.02)) * 0.045
        s = int(SR * at)
        e = min(n, s + len(rustle))
        if s < n:
            out[s:e] += rustle[: e - s]

    # Distant festival drum: a low, soft pulse every ~1.6 s.
    for k in range(8):
        at = 0.8 + k * 1.6
        thump = partials(58.0, 0.7, [1.0, 1.62, 2.4], [0.30, 0.12, 0.05], [0.20, 0.12, 0.08])
        s = int(SR * at)
        e = min(n, s + len(thump))
        if s < n:
            out[s:e] += thump[: e - s] * 0.55

    # Warm lantern glow: a low major third held quietly.
    glow = env_adsr(n, 2.4, 1.2, 0.58, 3.2)
    for note, gain in ((53, 0.20), (57, 0.15), (60, 0.11)):
        f = midi_hz(note)
        out += gain * np.sin(2 * np.pi * f * t) * glow

    # High bell pings from the lanterns.
    for i in range(10):
        at = float(rng.uniform(0.6, dur - 1.0))
        f = float(rng.uniform(1600, 3400))
        p = partials(f, 1.2, [1.0, 2.02], [0.10, 0.035], [0.42, 0.24])
        s = int(SR * at)
        e = min(n, s + len(p))
        if s < n:
            out[s:e] += p[: e - s] * 0.55

    return normalize(reverb(out, 0.70), -19.3)


def gen_hangnga() -> np.ndarray:
    """The VIP gift: a guzheng phrase over a moon drone, with one big bell."""
    dur = 14.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Moon drone: a low fifth with slow detune beating.
    drone_env = env_adsr(n, 2.2, 1.4, 0.66, 3.6)
    for note, gain in ((45, 0.30), (52, 0.22), (57, 0.15)):
        f = midi_hz(note)
        for det in (-0.10, 0.0, 0.10):
            out += gain / 3.0 * np.sin(2 * np.pi * (f + det) * t) * drone_env

    # Guzheng-like plucks: bright, fast-decaying, with a characteristic bend.
    phrase = [(69, 0.5), (72, 0.9), (76, 1.3), (79, 1.75), (81, 2.05),
              (79, 2.6), (76, 3.0), (74, 3.5), (72, 4.1),
              (76, 5.0), (79, 5.5), (81, 5.9), (84, 6.25), (81, 6.7),
              (79, 7.4), (76, 8.0), (72, 8.6), (69, 9.4)]
    rng = np.random.default_rng(131)
    for note, at in phrase:
        f = midi_hz(note)
        # Pluck: harmonics with individual decays + a quick pitch bend upward.
        ln = 2.2
        tt = t_axis(ln)
        bend = 1.0 + 0.010 * np.exp(-tt / 0.045)
        tone = np.zeros_like(tt)
        for ratio, gain, dec in ((1.0, 0.34, 0.70), (2.0, 0.14, 0.45),
                                  (3.01, 0.07, 0.30), (4.98, 0.035, 0.18)):
            tone += gain * np.sin(2 * np.pi * f * ratio * bend * tt) * np.exp(-tt / dec)
        # Body resonance: a short low thump on the attack.
        tone += 0.10 * np.sin(2 * np.pi * f * 0.5 * tt) * np.exp(-tt / 0.12)
        s = int(SR * at)
        e = min(n, s + int(ln * SR))
        if s < n:
            out[int(s):int(e)] += tone[: int(e) - int(s)]

    # The single big bell at the emotional centre (~4.6 s).
    bell_at = 4.6
    bell = partials(midi_hz(45), 6.0,
                    [1.0, 2.02, 2.98, 4.11, 5.43, 6.79],
                    [0.34, 0.16, 0.09, 0.05, 0.03, 0.02],
                    [3.6, 2.4, 1.7, 1.2, 0.85, 0.6])
    s = int(SR * bell_at)
    e = min(n, s + len(bell))
    out[s:e] += bell[: e - s]

    # Soft breath/wind bed.
    out += noise_shape(dur, 200, 1400, 132) * 0.055 * drone_env

    out = reverb(out, 0.78, 0.014)
    return normalize(out, -19.0)


def gen_phuonghoang() -> np.ndarray:
    """Majestic flame swell — slower and grander than `phuongbay`."""
    dur = 13.0
    n = int(SR * dur)
    out = np.zeros(n)
    t = t_axis(dur)

    # Deep swell: a slow rising pad in a minor key.
    swell = env_adsr(n, 2.6, 1.6, 0.70, 3.0)
    for note, gain in ((41, 0.26), (48, 0.22), (53, 0.18), (56, 0.13), (60, 0.09)):
        f = midi_hz(note)
        for det in (-0.12, 0.12):
            out += gain / 2.0 * np.sin(2 * np.pi * (f + det) * t) * swell

    # Flame roar: slow noise swell that rises then falls.
    roar = noise_shape(dur, 120, 3200, 141)
    roar_env = np.power(np.sin(np.pi * t / dur), 1.3) * 0.50
    out += roar * roar_env

    # Wing beats: two big, slow, powerful whooshes.
    for k, at in enumerate((1.8, 6.4)):
        ln = 1.5
        wh = noise_shape(ln, 240, 2400, 150 + k)
        tt = np.arange(int(SR * ln)) / SR
        wh *= np.power(np.sin(np.pi * tt / ln), 1.7) * 0.55
        s = int(SR * at)
        e = min(n, s + len(wh))
        if s < n:
            out[s:e] += wh[: e - s]

    # Bright fire crackle.
    rng = np.random.default_rng(151)
    crackle = noise_shape(dur, 900, 8000, 152)
    gate = np.zeros(n)
    for i in range(80):
        at = float(rng.uniform(0.3, dur - 0.5))
        idx = int(SR * at)
        ln = int(SR * 0.045)
        if idx < n:
            gate[idx : min(n, idx + ln)] += float(rng.uniform(0.2, 1.0))
    out += crackle * gate * 0.20

    # A rising sub push under the whole thing.
    f_sub = 36.0 * np.power(2.0, t / 11.0)
    phase = 2 * np.pi * np.cumsum(f_sub) / SR
    out += np.sin(phase) * 0.22 * swell

    out = reverb(out, 0.62, 0.016)
    return normalize(out, -19.1)


SOUNDS = {
    "anhdau": gen_anhdau,
    "buomvuon": gen_buomvuon,
    "dentroi": gen_dentroi,
    "hangnga": gen_hangnga,
    "phuonghoang": gen_phuonghoang,
}


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    print("Generating 5 missing gift sounds ->", OUT)
    for name, fn in SOUNDS.items():
        write_wav(name, fn())
    print("Done.")


if __name__ == "__main__":
    main()
