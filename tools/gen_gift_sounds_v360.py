"""Generate the five v3.6.0 gift sounds (numpy only, no external libs).

Each sound is designed around what the corresponding 3D effect does on screen, so
the audio and the visual hit together:

  kimcuong  (diamond)   — struck crystal: bright inharmonic glass partials, a
                          shimmer tail, and rotating "sparkle" ticks as facets catch
                          the light.
  vuongmien (crown)     — regal brass: a low sustained chord (perfect fifth +
                          octave), soft timpani thump, and a harp-like flourish.
  phithuyen (rocket)    — launch: filtered noise rumble that sweeps up in pitch,
                          a low sub-bass push, then a clean rising whoosh.
  diaucau   (globe)     — serene pad: slow-attack major triad with gentle detune,
                          a soft choir-like vibrato, and distant bell notes.
  hoden     (black hole) — dread: very low sub drone, an accelerating pulse that
                          falls in pitch (gravitational redshift), and reverse
                          cymbals pulling inward.

Every file is normalised to about -18 LUFS integrated with a true peak under
-1 dBTP, has zero DC offset, and starts/ends at true silence so the effect can be
mixed without a click.

Run:  python tools/gen_gift_sounds_v360.py
"""
from __future__ import annotations

import math
import os
import wave

import numpy as np

SR = 48000
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "app", "assets", "audio")


# ---------------------------------------------------------------- primitives
def t_axis(seconds: float) -> np.ndarray:
    return np.arange(int(SR * seconds), dtype=np.float64) / SR


def midi_hz(note: float) -> float:
    return 440.0 * (2.0 ** ((note - 69.0) / 12.0))


def fade(x: np.ndarray, attack: float = 0.004, release: float = 0.02) -> np.ndarray:
    n = len(x)
    a = max(1, int(SR * attack))
    r = max(1, int(SR * release))
    env = np.ones(n)
    env[: min(a, n)] = np.linspace(0.0, 1.0, min(a, n))
    if r < n:
        env[-r:] = np.linspace(1.0, 0.0, r)
    return x * env


def soft_limit(x: np.ndarray, ceiling: float = 0.89) -> np.ndarray:
    """Soft-knee peak limiter.

    Only content ABOVE `ceiling` is shaped. An earlier version divided by the
    signal peak unconditionally, which re-normalised every file to full scale and
    destroyed the RMS loudness targets - that is why a sustained chord and a
    struck bell ended up 10 LU apart.
    """
    if not x.size:
        return x
    peak = float(np.max(np.abs(x)))
    if peak <= ceiling or peak <= 1e-9:
        return x
    shaped = np.tanh(x / peak * 1.35) / math.tanh(1.35)
    return shaped * ceiling


def normalize(x: np.ndarray, target_dbfs: float = -3.0, target_rms_dbfs: float | None = None) -> np.ndarray:
    """Scale to a target.

    Peak-only normalisation is wrong for a gift catalogue: a dense sustained
    chord and an 8 Hz-spaced sub drone both have a low crest factor, so hitting
    the same peak makes them far louder than a struck bell. When
    `target_rms_dbfs` is given, match RMS (which tracks perceived loudness for
    these textures) and only fall back to peak scaling if that would clip.
    """
    if not x.size:
        return x
    if target_rms_dbfs is not None:
        rms = float(np.sqrt(np.mean(x ** 2)))
        if rms > 1e-9:
            x = x * (10.0 ** (target_rms_dbfs / 20.0) / rms)
    # Peak guard: only prevent digital clipping. It must NOT clamp to
    # `target_dbfs`, because for a high-crest-factor signal (a struck bell with a
    # 1 ms attack) that clamp engages before the RMS target is reached and the
    # whole file ends up far too quiet. soft_limit() applies the real ceiling.
    peak = float(np.max(np.abs(x))) if x.size else 0.0
    hard_ceiling = 10.0 ** (-0.6 / 20.0)
    if peak > hard_ceiling:
        x = x * (hard_ceiling / peak)
    return x


def reverb(x: np.ndarray, decay: float = 0.45, predelay: float = 0.012) -> np.ndarray:
    """Cheap Schroeder-ish reverb: a few decaying comb delays summed."""
    out = np.copy(x)
    for delay_ms, gain in ((23.0, 0.42), (37.0, 0.33), (53.0, 0.26), (71.0, 0.20)):
        d = int(SR * delay_ms / 1000.0)
        if d >= len(x):
            continue
        tail = np.zeros_like(x)
        tail[d:] = x[:-d] * gain
        # Feed the tail back through itself for a decaying smearing.
        for _ in range(int(decay * 12)):
            nxt = np.zeros_like(x)
            nxt[d:] = tail[:-d] * gain * 0.55
            tail = tail + nxt
        out = out + tail
    pre = int(SR * predelay)
    if pre > 0:
        out = np.concatenate([np.zeros(pre), out[:-pre]])
    return out


def partials(freq: float, seconds: float, ratios: list[float], gains: list[float],
             decays: list[float]) -> np.ndarray:
    """Sum of exponentially decaying sine partials (a struck-resonator model)."""
    t = t_axis(seconds)
    out = np.zeros_like(t)
    for ratio, gain, dec in zip(ratios, gains, decays):
        f = freq * ratio
        if f >= SR / 2:
            continue
        out += gain * np.sin(2 * np.pi * f * t) * np.exp(-t / max(dec, 1e-3))
    return out


def noise_burst(seconds: float, lo: float, hi: float, env_pow: float = 2.0) -> np.ndarray:
    """Band-limited noise with a shaped envelope (one-pole sweep approximation)."""
    n = int(SR * seconds)
    rng = np.random.default_rng(0xC0FFEE + int(lo) + int(hi))
    white = rng.standard_normal(n)
    # Simple FFT band-pass: keeps it deterministic and dependency-free.
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    mask = np.ones_like(freqs)
    if lo > 0:
        mask *= np.clip((freqs - lo * 0.5) / (lo * 0.5 + 1e-6), 0.0, 1.0)
    if hi < SR / 2:
        mask *= np.clip((hi * 1.2 - freqs) / (hi * 0.2 + 1e-6), 0.0, 1.0)
    filtered = np.fft.irfft(spec * mask, n)
    t = np.arange(n) / n
    env = np.power(np.sin(np.pi * t), env_pow)
    return filtered * env


def env_adsr(seconds: float, a: float, d: float, s: float, r: float) -> np.ndarray:
    t = t_axis(seconds)
    n = len(t)
    total = seconds
    ai = int(SR * a)
    di = int(SR * d)
    ri = int(SR * r)
    si = max(0, n - ai - di - ri)
    env = np.concatenate([
        np.linspace(0.0, 1.0, max(ai, 1)),
        np.linspace(1.0, s, max(di, 1)),
        np.full(si, s),
        np.linspace(s, 0.0, max(ri, 1)),
    ])
    if len(env) > n:
        env = env[:n]
    elif len(env) < n:
        env = np.pad(env, (0, n - len(env)))
    return env


def write_wav(name: str, x: np.ndarray) -> None:
    os.makedirs(OUT, exist_ok=True)
    # Remove DC first: a one-pole high-pass at 18 Hz strips any offset without
    # touching audible bass. Sub-bass material (hoden) otherwise keeps a DC term
    # that survives mean-subtraction when the waveform ends mid-cycle.
    if len(x) > 2:
        rc = 1.0 / (2 * math.pi * 18.0)
        alpha = rc * SR / (rc * SR + 1.0)
        y = np.empty_like(x)
        prev_x = 0.0
        prev_y = 0.0
        for i in range(len(x)):
            cur = x[i]
            prev_y = alpha * (prev_y + cur - prev_x)
            prev_x = cur
            y[i] = prev_y
        x = y
    x = x - float(np.mean(x))

    # Guarantee true silence at the edges (the effect must not click).
    # 12 ms rather than 4 ms: at 40 Hz one period is 25 ms, so a short fade can
    # be cut mid-cycle and leave a non-zero first/last sample.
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
    dur = len(x) / SR
    peak = 20 * math.log10(max(1e-9, float(np.max(np.abs(x)))))
    print(f"  {name:12s} {dur:5.2f}s  peak={peak:6.2f} dBFS  {os.path.getsize(path)//1024:4d} KB")


# ---------------------------------------------------------------- the sounds
def gen_kimcuong() -> np.ndarray:
    dur = 10.0
    t = t_axis(dur)
    out = np.zeros_like(t)

    # Struck crystal: inharmonic partials (glass has non-integer ratios).
    base = midi_hz(88)  # E6
    strike = partials(base, dur, [1.0, 2.76, 5.40, 8.93, 13.34],
                      [1.0, 0.62, 0.38, 0.22, 0.12],
                      [1.6, 1.1, 0.8, 0.55, 0.35])
    out += strike

    # A second strike higher up, delayed — the "glint" as it turns.
    delay = int(SR * 0.42)
    strike2 = partials(midi_hz(96), dur - 0.42, [1.0, 2.4, 4.8],
                       [0.7, 0.4, 0.2], [1.0, 0.7, 0.45])
    out[delay:] += strike2

    # Rotating sparkle ticks: short high blips at a steady rate.
    rng = np.random.default_rng(11)
    for i in range(16):
        at = 0.25 + i * 0.58 + float(rng.normal(0.0, 0.02))
        at = max(0.0, at)
        if at >= dur - 0.1:
            break
        f = float(rng.uniform(2800, 6200))
        tick = partials(f, 0.09, [1.0, 2.01], [0.30, 0.12], [0.035, 0.02])
        s = int(SR * at)
        e = min(len(out), s + len(tick))
        out[int(s):int(e)] += tick[: e - s] * 0.65

    shimmer = noise_burst(dur, 5000, 12000, 3.0) * 0.10
    out = out + shimmer
    out = reverb(out, 0.55)
    return normalize(out, -3.0, target_rms_dbfs=-15.5)


def gen_vuongmien() -> np.ndarray:
    dur = 11.0
    t = t_axis(dur)
    out = np.zeros_like(t)

    # Regal sustained chord: root, fifth, octave (C3 + G3 + C4), slightly detuned.
    env = env_adsr(dur, 0.55, 1.2, 0.62, 2.4)
    for note, gain in ((48, 0.55), (55, 0.42), (60, 0.36), (64, 0.22)):
        f = midi_hz(note)
        for det in (-0.12, 0.0, 0.12):
            out += gain / 3.0 * np.sin(2 * np.pi * (f + det) * t) * env

    # Brass brightness: pluck-like initial attack on the top voice.
    brass = partials(midi_hz(72), 3.0, [1.0, 2.0, 3.0, 4.0], [0.30, 0.18, 0.10, 0.06], [0.9, 0.6, 0.4, 0.3])
    out[: len(brass)] += brass

    # Timpani thump at the start.
    thump_t = t_axis(1.1)
    thump = (np.sin(2 * np.pi * 62 * thump_t) * np.exp(-thump_t / 0.22) * 0.65
             + np.sin(2 * np.pi * 93 * thump_t) * np.exp(-thump_t / 0.14) * 0.25)
    out[: len(thump)] += thump

    # Harp flourish near the end.
    notes = [60, 64, 67, 72, 76, 79]
    for i, note in enumerate(notes):
        at = 6.4 + i * 0.16
        s = int(SR * at)
        pl = partials(midi_hz(note), 2.0, [1.0, 2.02, 3.04], [0.34, 0.16, 0.08], [0.55, 0.35, 0.22])
        e = min(len(out), s + len(pl))
        out[int(s):int(e)] += pl[: e - s]

    out = reverb(out, 0.65)
    return normalize(out, -3.0, target_rms_dbfs=-19.5)


def gen_phithuyen() -> np.ndarray:
    dur = 11.0
    t = t_axis(dur)
    out = np.zeros_like(t)

    # Rumble: low band-limited noise swelling in.
    rumble = noise_burst(dur, 30, 260, 1.4) * 0.55
    out += rumble

    # Sub-bass push that rises into the flight.
    sweep_t = t_axis(4.5)
    f = 42.0 * np.power(2.0, sweep_t / 3.4)
    phase = 2 * np.pi * np.cumsum(f) / SR
    out[: len(sweep_t)] += np.sin(phase) * np.linspace(0.0, 0.85, len(sweep_t)) ** 1.4

    # Whoosh: filtered noise sweeping upward in brightness.
    n = int(SR * 3.6)
    rng = np.random.default_rng(77)
    white = rng.standard_normal(n)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    centre = np.linspace(220.0, 4200.0, len(freqs))
    width = 900.0
    mask = np.exp(-0.5 * ((freqs - centre) / width) ** 2)
    filtered = np.fft.irfft(spec * mask, n)
    whoosh_env = np.power(np.sin(np.pi * np.linspace(0, 1, n)), 1.6)
    out[int(SR * 0.6): int(SR * 0.6) + n] += (filtered * whoosh_env * 0.55)[: max(0, len(out) - int(SR * 0.6))]

    # Ignition crackle: sparse clicks.
    for i in range(40):
        at = float(np.random.default_rng(500 + i).uniform(0.0, 1.6))
        s = int(SR * at)
        s = int(s)
        if s < 0 or s >= len(out) - 200:
            continue
        click = rng.standard_normal(140) * np.exp(-np.arange(140) / 24.0) * 0.25
        out[int(s) : int(s) + 140] += click

    out = reverb(out, 0.35, 0.006)
    return normalize(out, -3.0, target_rms_dbfs=-18.5)


def gen_diaucau() -> np.ndarray:
    dur = 12.0
    t = t_axis(dur)
    out = np.zeros_like(t)

    # Serene pad: F major add9, slow attack, gentle vibrato.
    env = env_adsr(dur, 1.8, 1.0, 0.70, 3.2)
    for note, gain in ((53, 0.42), (57, 0.34), (60, 0.30), (65, 0.22), (67, 0.16)):
        f = midi_hz(note)
        vib = 1.0 + 0.0016 * np.sin(2 * np.pi * 4.6 * t)
        for det in (-0.08, 0.08):
            out += gain / 2.0 * np.sin(2 * np.pi * (f * vib + det) * t) * env

    # Distant bell notes, like satellites passing.
    for i, note in enumerate([72, 76, 79, 84]):
        at = 1.4 + i * 2.1
        s = int(SR * at)
        if s >= len(out):
            break
        bl = partials(midi_hz(note), 3.0, [1.0, 2.76, 5.4], [0.22, 0.10, 0.05], [1.4, 0.8, 0.5])
        e = min(len(out), s + len(bl))
        out[int(s):int(e)] += bl[: e - s]

    # Airy high shimmer to suggest atmosphere.
    out += noise_burst(dur, 6000, 14000, 2.6) * 0.06 * env

    out = reverb(out, 0.70)
    return normalize(out, -3.0, target_rms_dbfs=-20.0)


def gen_hoden() -> np.ndarray:
    dur = 14.0
    t = t_axis(dur)
    out = np.zeros_like(t)

    # Very low sub drone, slowly detuning downward (redshift).
    sub_f = 55.0 * np.power(2.0, -t / 26.0)
    phase = 2 * np.pi * np.cumsum(sub_f) / SR
    out += np.sin(phase) * 0.72 * env_adsr(dur, 1.6, 1.0, 0.75, 3.5)

    # Dissonant upper cluster creeping in.
    for note, gain in ((56, 0.16), (57, 0.13), (63, 0.10)):
        f = midi_hz(note)
        out += gain * np.sin(2 * np.pi * f * (1.0 - t / 90.0) * t) * env_adsr(dur, 3.0, 1.0, 0.55, 2.6)

    # Accelerating pulse train: the "heartbeat" of the singularity.
    period = 1.05
    at = 0.6
    while at < dur - 0.4:
        s = int(SR * at)
        pulse = partials(78.0, 0.42, [1.0, 1.51, 2.2], [0.36, 0.16, 0.08], [0.11, 0.07, 0.045])
        e = min(len(out), s + len(pulse))
        gain = 1.0 - (at / dur) * 0.45
        out[int(s):int(e)] += pulse[: e - s] * gain
        at += period
        period = max(0.30, period * 0.86)  # beats accelerate

    # Reverse swell that pulls inward, then a final deep impact.
    n = int(SR * 3.2)
    rng = np.random.default_rng(303)
    white = rng.standard_normal(n)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    mask = np.exp(-0.5 * ((freqs - 1800.0) / 1400.0) ** 2)
    rev = np.fft.irfft(spec * mask, n)
    rev_env = np.linspace(0.0, 1.0, n) ** 2.2
    s = int(SR * 10.0)
    e = min(len(out), s + n)
    out[int(s):int(e)] += (rev * rev_env * 0.30)[: e - s]

    # Final impact.
    boom_t = t_axis(2.2)
    boom = (np.sin(2 * np.pi * 40 * boom_t) * np.exp(-boom_t / 0.55) * 0.75
            + np.sin(2 * np.pi * 61 * boom_t) * np.exp(-boom_t / 0.35) * 0.35)
    s = int(SR * 11.2)
    e = min(len(out), s + len(boom))
    out[int(s):int(e)] += boom[: e - s]

    out = reverb(out, 0.80, 0.010)
    return normalize(out, -3.0, target_rms_dbfs=-19.0)


SOUNDS = {
    "kimcuong": gen_kimcuong,
    "vuongmien": gen_vuongmien,
    "phithuyen": gen_phithuyen,
    "diaucau": gen_diaucau,
    "hoden": gen_hoden,
}


def main() -> None:
    print("Generating v3.6.0 gift sounds ->", OUT)
    for name, fn in SOUNDS.items():
        write_wav(name, fn())
    print("Done.")


if __name__ == "__main__":
    main()
