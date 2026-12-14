import json
import math
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path("C:/dnk/tools/promo-video-studio")
DNK_ASSETS = Path("C:/dnk/apps/mobile/assets")
GIFT_ASSETS = Path("C:/dnk/gift-assets")
TIMELINES_PATH = ROOT / "tiktok" / "tiktok_timelines.json"
MASTERS_DIR = ROOT / "audio" / "tiktok_masters"
SR = 48000


def run_ffmpeg(args: list[str], capture: bool = False) -> subprocess.CompletedProcess:
    cmd = ["ffmpeg", "-hide_banner", "-y", *args]
    return subprocess.run(
        cmd,
        check=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
        text=True,
    )


def decode_asset_48k_stereo(src_path: Path) -> np.ndarray:
    if not src_path.exists():
        return np.zeros((0, 2), dtype=np.float32)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tmp = Path(tf.name)
    try:
        subprocess.run(
            ["ffmpeg", "-hide_banner", "-y", "-i", str(src_path), "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le", str(tmp)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        data, _ = sf.read(str(tmp), dtype="float32", always_2d=True)
        return data
    finally:
        tmp.unlink(missing_ok=True)


def add_stereo_fade(buf: np.ndarray, fade_ms: float = 12.0) -> np.ndarray:
    n = len(buf)
    f = min(n // 2, int(SR * fade_ms / 1000.0))
    if f <= 1:
        return buf
    ramp_in = 0.5 * (1.0 - np.cos(np.linspace(0.0, np.pi, f, dtype=np.float32)))[:, None]
    ramp_out = 0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, f, dtype=np.float32)))[:, None]
    out = buf.copy()
    out[:f] *= ramp_in
    out[-f:] *= ramp_out
    return out


def midi_to_hz(midi: float) -> float:
    return 440.0 * (2.0 ** ((midi - 69.0) / 12.0))


def place_clip(dst: np.ndarray, src: np.ndarray, start_sec: float, gain: float = 1.0, fade_in_s: float = 0.01, fade_out_s: float = 0.08):
    idx = int(round(start_sec * SR))
    if idx >= len(dst) or len(src) == 0:
        return
    if idx < 0:
        src = src[-idx:]
        idx = 0
    avail = len(dst) - idx
    seg = src[:avail].copy() * gain
    fi = min(len(seg) // 2, int(SR * fade_in_s))
    fo = min(len(seg) // 2, int(SR * fade_out_s))
    if fi > 1:
        seg[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)[:, None]
    if fo > 1:
        seg[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)[:, None]
    dst[idx : idx + len(seg)] += seg


def synth_rhodes_note(freq: float, dur_s: float, vel: float = 0.7) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    env_body = np.exp(-t * 1.8) * (1.0 - np.exp(-t * 240.0))
    env_tine = np.exp(-t * 20.0) * (1.0 - np.exp(-t * 420.0))
    s1 = np.sin(2.0 * np.pi * freq * t)
    s2 = 0.25 * np.sin(2.0 * np.pi * (freq * 2.0) * t) * np.exp(-t * 2.6)
    tine = 0.14 * np.sin(2.0 * np.pi * (freq * 7.0) * t) * env_tine
    return vel * 0.20 * (env_body * (s1 + s2) + tine)


def synth_pluck(freq: float, dur_s: float = 0.35, amp: float = 0.16, bright: float = 1.0) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    env = np.exp(-t * 8.5) * (1.0 - np.exp(-t * 500.0))
    w = np.sin(2.0 * np.pi * freq * t) + 0.35 * bright * np.sin(4.0 * np.pi * freq * t) + 0.15 * bright * np.sin(6.0 * np.pi * freq * t)
    m = w * env * amp
    return np.stack([m, m], axis=1)


def synth_pad_chord(freqs: list[float], dur_s: float, amp: float = 0.08, bright: float = 0.9) -> np.ndarray:
    n = int(SR * dur_s)
    if n < 10:
        return np.zeros((0, 2), dtype=np.float32)
    t = np.arange(n, dtype=np.float32) / SR
    na = max(1, int(SR * min(0.45, dur_s * 0.25)))
    nr = max(1, int(SR * min(0.55, dur_s * 0.28)))
    env = np.ones(n, dtype=np.float32)
    env[:na] = 0.5 * (1.0 - np.cos(np.linspace(0, np.pi, na, dtype=np.float32)))
    env[-nr:] *= 0.5 * (1.0 + np.cos(np.linspace(0, np.pi, nr, dtype=np.float32)))
    left = np.zeros(n, dtype=np.float32)
    right = np.zeros(n, dtype=np.float32)
    for idx, f in enumerate(freqs):
        det = 1.0 + (0.0023 if idx % 2 == 0 else -0.0023)
        p1 = np.sin(2.0 * np.pi * f * t) + 0.18 * bright * np.sin(4.0 * np.pi * f * t)
        p2 = np.sin(2.0 * np.pi * (f * det) * t + 0.6) + 0.16 * bright * np.sin(4.0 * np.pi * (f * det) * t)
        pan = 0.3 + 0.4 * ((idx % 3) / 2.0)
        left += p1 * (1.0 - pan * 0.45) + p2 * 0.35
        right += p2 * (0.55 + pan * 0.45) + p1 * 0.35
    norm = amp / max(1.0, math.sqrt(len(freqs)))
    return np.stack([left * env * norm, right * env * norm], axis=1)


def synth_kick(dur_s: float = 0.28, amp: float = 0.25, punch: float = 110.0) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    freq = punch * np.exp(-t * 14.0) + 42.0
    phase = 2.0 * np.pi * np.cumsum(freq) / SR
    env = np.exp(-t * 9.5) * (1.0 - np.exp(-t * 450.0))
    m = np.sin(phase) * env * amp
    return np.stack([m, m], axis=1)


def synth_hihat(dur_s: float = 0.08, amp: float = 0.055, seed: int = 11) -> np.ndarray:
    n = int(SR * dur_s)
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n).astype(np.float32)
    b, a = signal.butter(2, 6800.0 / (SR * 0.5), btype="high")
    hp = signal.lfilter(b, a, noise)
    t = np.arange(n, dtype=np.float32) / SR
    env = np.exp(-t * 38.0) * (1.0 - np.exp(-t * 800.0))
    m = hp * env * amp
    return np.stack([m * 0.9, m * 1.1], axis=1)


def synth_clap(dur_s: float = 0.16, amp: float = 0.11, seed: int = 42) -> np.ndarray:
    n = int(SR * dur_s)
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n).astype(np.float32)
    b, a = signal.butter(2, [950.0 / (SR * 0.5), 4800.0 / (SR * 0.5)], btype="band")
    bp = signal.lfilter(b, a, noise)
    t = np.arange(n, dtype=np.float32) / SR
    env = np.exp(-t * 22.0) * (1.0 - np.exp(-t * 900.0))
    m = bp * env * amp
    return np.stack([m, m], axis=1)


def synth_whoosh(dur_s: float = 0.42, amp: float = 0.16, seed: int = 77) -> np.ndarray:
    n = int(SR * dur_s)
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n).astype(np.float32)
    t = np.linspace(0.0, 1.0, n, dtype=np.float32)
    env = np.maximum(0.0, np.sin(np.pi * t)) ** 1.6
    b, a = signal.butter(2, [220.0 / (SR * 0.5), 3000.0 / (SR * 0.5)], btype="band")
    swept = signal.lfilter(b, a, noise) * env * amp
    pan = np.linspace(0.25, 0.75, n, dtype=np.float32)
    return np.stack([swept * (1.0 - pan * 0.45), swept * (0.55 + pan * 0.45)], axis=1)


def synth_shimmer_bell(freq: float, dur_s: float = 1.1, amp: float = 0.09) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    env = np.exp(-t * 3.5) * (1.0 - np.exp(-t * 350.0))
    s = (np.sin(2 * np.pi * freq * t) + 0.32 * np.sin(4 * np.pi * freq * t)) * env * amp
    return np.stack([s * 0.9, s * 1.0], axis=1)


def apply_hall_reverb(stereo: np.ndarray, rt60_s: float = 1.4, wet: float = 0.20) -> np.ndarray:
    ir_len = int(SR * rt60_s)
    rng = np.random.default_rng(20261210)
    t = np.arange(ir_len, dtype=np.float32) / SR
    decay = np.exp(-6.91 * t / rt60_s)
    ir_l = rng.standard_normal(ir_len).astype(np.float32) * decay
    ir_r = rng.standard_normal(ir_len).astype(np.float32) * decay
    b, a = signal.butter(2, 4200.0 / (SR * 0.5), btype="low")
    ir_l = signal.lfilter(b, a, ir_l)
    ir_r = signal.lfilter(b, a, ir_r)
    pd = int(SR * 0.015)
    ir_l[:pd] = 0.0
    ir_r[:pd] = 0.0
    ir_l /= np.sqrt(np.sum(ir_l ** 2) + 1e-9)
    ir_r /= np.sqrt(np.sum(ir_r ** 2) + 1e-9)
    wet_l = signal.fftconvolve(stereo[:, 0], ir_l, mode="full")[: len(stereo)]
    wet_r = signal.fftconvolve(stereo[:, 1], ir_r, mode="full")[: len(stereo)]
    return stereo * (1.0 - wet * 0.35) + np.stack([wet_l, wet_r], axis=1) * wet


def compose_video_bgm(vid: dict) -> np.ndarray:
    total_s = float(vid["totalDurationSec"])
    n_total = int(math.ceil(total_s * SR))
    dry = np.zeros((n_total, 2), dtype=np.float32)

    style = vid["bgmStyle"]
    bpm = float(vid.get("bpm", 104))
    beat_s = 60.0 / bpm
    bar_s = beat_s * 4.0

    chords_map = {
        "lofi_night": [[53, 57, 60, 64, 67], [52, 55, 59, 62, 67], [50, 53, 57, 60, 64], [48, 55, 59, 62, 64]],
        "hype_future": [[45, 52, 57, 60, 64], [41, 48, 53, 57, 64], [48, 55, 60, 64, 67], [43, 50, 55, 59, 62]],
        "upbeat_pop": [[53, 57, 60, 64], [55, 59, 62, 67], [57, 60, 64, 69], [48, 55, 59, 64]],
        "romantic_piano": [[53, 57, 60, 64, 69], [55, 59, 62, 67], [52, 55, 59, 64], [57, 60, 64, 67]],
        "epic_cinema": [[45, 52, 57, 64], [41, 48, 53, 60], [48, 55, 60, 67], [43, 50, 55, 62]],
        "groove_club": [[50, 53, 57, 60], [55, 58, 62, 65], [48, 52, 55, 60], [45, 48, 52, 57]],
        "cyber_pulse": [[45, 52, 57, 60], [43, 50, 55, 59], [41, 48, 53, 57], [40, 47, 52, 59]],
    }
    prog = chords_map.get(style, chords_map["upbeat_pop"])

    bar_idx = 0
    t_bar = 0.0
    while t_bar < total_s - 0.15:
        notes = prog[bar_idx % len(prog)]
        freqs = [midi_to_hz(m) for m in notes]

        # Pad bed
        pad = synth_pad_chord(
            freqs[:4],
            dur_s=min(bar_s + 0.15, total_s - t_bar),
            amp=0.075 if style == "lofi_night" else 0.095,
            bright=1.25 if style in ("hype_future", "cyber_pulse", "groove_club") else 0.75,
        )
        place_clip(dry, pad, t_bar, gain=1.0, fade_in_s=0.08, fade_out_s=0.18)

        # Melodic / harmonic comping
        if style in ("lofi_night", "romantic_piano"):
            for ob, vel in [(0.0, 0.72), (1.5, 0.45), (2.75, 0.48)]:
                tn = t_bar + ob * beat_s
                if tn >= total_s - 0.3:
                    continue
                for ni, f in enumerate(freqs):
                    m = synth_rhodes_note(f, dur_s=1.4, vel=vel * (0.95 if ni == 0 else 0.7))
                    pan = 0.3 + 0.4 * (ni / max(1, len(freqs) - 1))
                    st = np.stack([m * (1.0 - pan * 0.4), m * (0.6 + pan * 0.4)], axis=1)
                    place_clip(dry, st, tn + ni * 0.02, gain=1.0, fade_in_s=0.004, fade_out_s=0.08)
        else:
            # Energetic rhythmic 8th plucks / bass
            pattern = [0, 2, 3, 2, 1, 3, 4, 2]
            for si, ni in enumerate(pattern):
                tp = t_bar + si * (beat_s * 0.5)
                if tp >= total_s - 0.2:
                    break
                f = freqs[ni % len(freqs)] * (2.0 if si % 2 == 1 else 1.0)
                place_clip(dry, synth_pluck(f, dur_s=0.28, amp=0.085, bright=1.2), tp, fade_in_s=0.003, fade_out_s=0.04)

        # Bass root pulse
        bass_f = freqs[0] * 0.5
        for kb in ([0.0, 2.0] if style in ("lofi_night", "romantic_piano") else [0.0, 1.0, 2.0, 3.0]):
            tb = t_bar + kb * beat_s
            if tb < total_s - 0.2:
                if style in ("hype_future", "groove_club", "cyber_pulse", "upbeat_pop"):
                    place_clip(dry, synth_kick(0.24, amp=0.22 if style == "hype_future" else 0.16), tb, fade_in_s=0.002, fade_out_s=0.03)
                else:
                    place_clip(dry, synth_kick(0.30, amp=0.11, punch=75.0), tb, fade_in_s=0.003, fade_out_s=0.04)

        # Snappy claps & hi-hats for kinetic TikTok genres
        if style in ("hype_future", "upbeat_pop", "groove_club", "cyber_pulse"):
            for cb in (1.0, 3.0):
                tc = t_bar + cb * beat_s
                if tc < total_s - 0.2:
                    place_clip(dry, synth_clap(0.14, amp=0.095, seed=bar_idx * 7 + int(cb)), tc, fade_in_s=0.001, fade_out_s=0.02)
            for hb in range(8):
                th = t_bar + hb * (beat_s * 0.5)
                if th < total_s - 0.15:
                    place_clip(dry, synth_hihat(0.06, amp=0.042 if hb % 2 == 1 else 0.025, seed=bar_idx * 13 + hb), th, fade_in_s=0.001, fade_out_s=0.01)

        t_bar += bar_s
        bar_idx += 1

    # Blend real DNK signature gift music if configured
    if vid.get("giftAudio"):
        gpath = DNK_ASSETS / "gifts" / "audio" / vid["giftAudio"]
        if gpath.exists():
            clip = decode_asset_48k_stereo(gpath)
            t_pin = min(total_s * 0.35, vid["beats"][1]["startSec"] if len(vid["beats"]) > 1 else 2.0)
            place_clip(dry, clip, t_pin, gain=0.42, fade_in_s=0.25, fade_out_s=0.8)

    if vid["id"] == "tiktok_05_vudieusaobang_vn":
        u_path = GIFT_ASSETS / "dnk_universe.m4a"
        if u_path.exists():
            clip = decode_asset_48k_stereo(u_path)
            place_clip(dry, clip, max(0.5, total_s - len(clip) / SR - 0.5), gain=0.30, fade_in_s=0.3, fade_out_s=0.6)

    wet = apply_hall_reverb(dry, rt60_s=1.25, wet=0.18)
    fo = min(int(SR * 1.4), len(wet) // 3)
    if fo > 1:
        wet[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)[:, None]

    pk = float(np.max(np.abs(wet)))
    if pk > 0.78:
        wet *= 0.78 / pk
    return wet


def build_tiktok_sfx(vid: dict) -> np.ndarray:
    total_s = float(vid["totalDurationSec"])
    n_total = int(math.ceil(total_s * SR))
    sfx = np.zeros((n_total, 2), dtype=np.float32)

    ui_chime = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "ui_chime.m4a")
    ui_tap = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "ui_tap.m4a")
    gift_pop = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "gift_pop.m4a")
    seat_up = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "seat_up.m4a")
    heart = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "heart.m4a")

    # 3-SECOND HOOK IMPACT AT t=0.02s!
    place_clip(sfx, synth_kick(0.32, amp=0.24, punch=95.0), 0.02, fade_in_s=0.002, fade_out_s=0.05)
    place_clip(sfx, synth_whoosh(0.38, amp=0.18), 0.02, fade_in_s=0.01, fade_out_s=0.08)
    if vid["style"] in ("romance_skit",) and len(heart) > 0:
        place_clip(sfx, heart, 0.08, gain=0.42, fade_in_s=0.005, fade_out_s=0.08)
    elif vid["style"] in ("hype_blast", "squad_fomo") and len(gift_pop) > 0:
        place_clip(sfx, gift_pop, 0.06, gain=0.45, fade_in_s=0.005, fade_out_s=0.08)
    elif len(ui_chime) > 0:
        place_clip(sfx, ui_chime, 0.06, gain=0.32, fade_in_s=0.005, fade_out_s=0.10)

    # Beat jump-cut SFX
    for i, b in enumerate(vid["beats"]):
        if i == 0:
            continue
        tc = max(0.0, float(b["startSec"]) - 0.14)
        place_clip(sfx, synth_whoosh(0.28, amp=0.13, seed=i * 19 + 3), tc, fade_in_s=0.01, fade_out_s=0.06)
        cam = b.get("camera", "")
        if cam == "tap_demo" and len(ui_tap) > 0:
            place_clip(sfx, ui_tap, float(b["startSec"]) + 0.18, gain=0.45, fade_in_s=0.002, fade_out_s=0.05)
        elif i % 3 == 1 and len(gift_pop) > 0:
            place_clip(sfx, gift_pop, float(b["startSec"]), gain=0.28, fade_in_s=0.005, fade_out_s=0.08)
        elif i % 3 == 2 and len(seat_up) > 0:
            place_clip(sfx, seat_up, float(b["startSec"]), gain=0.22, fade_in_s=0.005, fade_out_s=0.08)
        else:
            place_clip(sfx, synth_shimmer_bell(midi_to_hz(84), 0.7, amp=0.07), float(b["startSec"]), fade_in_s=0.004, fade_out_s=0.08)

    pk = float(np.max(np.abs(np.nan_to_num(sfx, nan=0.0))))
    if pk > 0.72:
        sfx *= 0.72 / pk
    return np.nan_to_num(sfx, nan=0.0)


def compute_viz(vo_path: Path, master_path: Path, vid: dict, viz_path: Path):
    vo, _ = sf.read(str(vo_path), dtype="float32", always_2d=True)
    mix, _ = sf.read(str(master_path), dtype="float32", always_2d=True)
    vo_m = vo.mean(axis=1)
    mix_m = mix.mean(axis=1)

    fps = 30
    total_frames = int(vid["totalFrames"])
    hop = SR // fps
    win_len = 2048
    hann = np.hanning(win_len).astype(np.float32)
    freqs = np.fft.rfftfreq(win_len, 1.0 / SR)
    edges = np.geomspace(45.0, 14000.0, 17)
    band_masks = [(freqs >= edges[b]) & (freqs < edges[b + 1]) for b in range(16)]

    frames_out = []
    smooth_bands = np.zeros(16, dtype=np.float32)
    smooth_vo = 0.0
    smooth_bass = 0.0

    for f in range(total_frames):
        center = f * hop + hop // 2
        s0 = max(0, center - win_len // 2)
        s1 = s0 + win_len
        if s1 > len(mix_m):
            chunk = np.pad(mix_m[s0:], (0, s1 - len(mix_m)))
        else:
            chunk = mix_m[s0:s1]

        vs0 = max(0, f * hop)
        vs1 = min(len(vo_m), vs0 + hop)
        vo_rms = float(np.sqrt(np.mean(vo_m[vs0:vs1] ** 2))) if vs1 > vs0 else 0.0
        vo_norm = min(1.0, vo_rms * 4.2)
        smooth_vo = smooth_vo * 0.48 + vo_norm * 0.52

        spec = np.abs(np.fft.rfft(chunk * hann)) / (win_len * 0.35)
        raw_bands = np.array([float(np.mean(spec[m])) if np.any(m) else 0.0 for m in band_masks], dtype=np.float32)
        log_bands = np.clip(np.log1p(raw_bands * 24.0) / 2.2, 0.0, 1.0)
        smooth_bands = smooth_bands * 0.45 + log_bands * 0.55
        bass = float(np.mean(smooth_bands[:3]))
        smooth_bass = smooth_bass * 0.55 + bass * 0.45

        frames_out.append([
            int(round(smooth_vo * 255)),
            int(round(smooth_bass * 255)),
            *[int(round(v * 255)) for v in smooth_bands],
        ])

    viz_path.write_text(
        json.dumps({"fps": fps, "totalFrames": total_frames, "bands": 16, "frames": frames_out}, separators=(",", ":")),
        encoding="utf-8",
    )


def master_one(vid: dict):
    vid_id = vid["id"]
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    work_dir = MASTERS_DIR / vid_id
    work_dir.mkdir(parents=True, exist_ok=True)

    n_total = int(math.ceil(float(vid["totalDurationSec"]) * SR))
    vo_raw = np.zeros((n_total, 2), dtype=np.float32)
    for b in vid["beats"]:
        wdata, _ = sf.read(b["wavPath"], dtype="float32", always_2d=True)
        if wdata.shape[1] == 1:
            wdata = np.repeat(wdata, 2, axis=1)
        wdata = add_stereo_fade(wdata, fade_ms=10.0)
        place_clip(vo_raw, wdata, float(b["startSec"]), gain=1.0, fade_in_s=0.008, fade_out_s=0.012)

    vo_raw_path = work_dir / "vo_raw.wav"
    vo_master_path = work_dir / "vo_master.wav"
    sf.write(str(vo_raw_path), np.clip(vo_raw, -0.99, 0.99), SR, subtype="PCM_16")
    run_ffmpeg([
        "-i", str(vo_raw_path),
        "-af", "highpass=f=65,equalizer=f=3200:t=q:w=1.2:g=1.5,acompressor=threshold=-16dB:ratio=2.4:attack=8:release=120:makeup=1.6dB",
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        str(vo_master_path),
    ])

    bgm = compose_video_bgm(vid)
    bgm_path = work_dir / "bgm.wav"
    sf.write(str(bgm_path), np.clip(bgm, -0.99, 0.99), SR, subtype="PCM_16")

    sfx = build_tiktok_sfx(vid)
    sfx_path = work_dir / "sfx.wav"
    sf.write(str(sfx_path), np.clip(sfx, -0.99, 0.99), SR, subtype="PCM_16")

    pre_norm = work_dir / "pre_norm.wav"
    filter_graph = (
        "[1:a]asplit=2[vo_sc][vo_mix];"
        "[0:a][vo_sc]sidechaincompress=threshold=0.022:ratio=4.6:attack=15:release=260:makeup=1.0[bgm_ducked];"
        "[bgm_ducked]volume=0.36[bgm_lvl];"
        "[2:a]volume=0.52[sfx_lvl];"
        "[vo_mix][bgm_lvl][sfx_lvl]amix=inputs=3:duration=longest:normalize=0,alimiter=limit=0.95[out]"
    )
    run_ffmpeg([
        "-i", str(bgm_path),
        "-i", str(vo_master_path),
        "-i", str(sfx_path),
        "-filter_complex", filter_graph,
        "-map", "[out]",
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        str(pre_norm),
    ])

    res1 = subprocess.run(
        ["ffmpeg", "-hide_banner", "-y", "-i", str(pre_norm), "-af", "loudnorm=I=-14:TP=-1.0:LRA=8:print_format=json", "-f", "null", "-"],
        check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    )
    st = json.loads(res1.stderr[res1.stderr.rfind("{") : res1.stderr.rfind("}") + 1])

    master_wav = MASTERS_DIR / f"{vid_id}_48k.wav"
    ln_filter = (
        f"loudnorm=I=-14:TP=-1.0:LRA=8:linear=true:"
        f"measured_I={st['input_i']}:measured_LRA={st['input_lra']}:"
        f"measured_TP={st['input_tp']}:measured_thresh={st['input_thresh']}:offset={st['target_offset']}"
    )
    run_ffmpeg([
        "-i", str(pre_norm),
        "-af", ln_filter,
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        str(master_wav),
    ])

    viz_path = MASTERS_DIR / f"{vid_id}_viz.json"
    compute_viz(vo_master_path, master_wav, vid, viz_path)
    print(f"[Audio OK] {vid_id} -> {master_wav.name} ({vid['totalDurationSec']:.2f}s)")


def main():
    if not TIMELINES_PATH.exists():
        raise FileNotFoundError(f"Missing {TIMELINES_PATH}")
    timelines = json.loads(TIMELINES_PATH.read_text(encoding="utf-8"))
    only_id = None
    for arg in sys.argv[1:]:
        if arg.startswith("--only="):
            only_id = arg.split("=", 1)[1]

    for vid in timelines["videos"]:
        if only_id and vid["id"] != only_id:
            continue
        master_one(vid)
    print("\n[TikTok Audio DONE]")


if __name__ == "__main__":
    main()
