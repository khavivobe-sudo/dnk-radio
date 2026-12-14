import json
import math
import os
import subprocess
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path("C:/dnk/tools/promo-video-studio")
DNK_ASSETS = Path("C:/dnk/apps/mobile/assets")
TIMELINE_PATH = ROOT / "timeline.json"
STEMS_DIR = ROOT / "audio" / "stems"
MASTER_WAV = ROOT / "audio" / "master_mix_48k.wav"
VIZ_JSON = ROOT / "audio" / "audio_viz.json"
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


def add_stereo_fade(buf: np.ndarray, fade_ms: float = 15.0) -> np.ndarray:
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


def synth_rhodes_note(freq: float, dur_s: float, vel: float = 0.7) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    # Warm electric piano: fundamental + 2nd + soft bell tine 7th at attack
    env_body = np.exp(-t * 1.45) * (1.0 - np.exp(-t * 220.0))
    env_tine = np.exp(-t * 18.0) * (1.0 - np.exp(-t * 420.0))
    s1 = np.sin(2.0 * np.pi * freq * t)
    s2 = 0.26 * np.sin(2.0 * np.pi * (freq * 2.0) * t) * np.exp(-t * 2.3)
    s3 = 0.08 * np.sin(2.0 * np.pi * (freq * 3.0) * t) * np.exp(-t * 4.5)
    tine = 0.14 * np.sin(2.0 * np.pi * (freq * 7.0) * t) * env_tine
    mono = vel * 0.22 * (env_body * (s1 + s2 + s3) + tine)
    return mono


def synth_pad_chord(freqs: list[float], dur_s: float, amp: float = 0.085, bright: float = 1.0) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    attack = min(0.85, dur_s * 0.28)
    release = min(0.95, dur_s * 0.30)
    env = np.ones(n, dtype=np.float32)
    na = max(1, int(SR * attack))
    nr = max(1, int(SR * release))
    env[:na] = 0.5 * (1.0 - np.cos(np.linspace(0, np.pi, na, dtype=np.float32)))
    env[-nr:] *= 0.5 * (1.0 + np.cos(np.linspace(0, np.pi, nr, dtype=np.float32)))

    left = np.zeros(n, dtype=np.float32)
    right = np.zeros(n, dtype=np.float32)
    for idx, f in enumerate(freqs):
        det = 1.0 + (0.0022 if idx % 2 == 0 else -0.0022)
        p1 = np.sin(2.0 * np.pi * f * t) + 0.22 * bright * np.sin(2.0 * np.pi * f * 2.0 * t)
        p2 = np.sin(2.0 * np.pi * (f * det) * t + 0.7) + 0.18 * bright * np.sin(2.0 * np.pi * (f * det * 2.0) * t)
        pan = 0.35 + 0.3 * ((idx % 3) / 2.0)
        left += p1 * (1.0 - pan * 0.45) + p2 * 0.35
        right += p2 * (0.55 + pan * 0.45) + p1 * 0.35
    norm = amp / max(1.0, math.sqrt(len(freqs)))
    return np.stack([left * env * norm, right * env * norm], axis=1)


def apply_hall_reverb(stereo: np.ndarray, rt60_s: float = 1.9, wet: float = 0.24) -> np.ndarray:
    ir_len = int(SR * rt60_s)
    rng = np.random.default_rng(20261210)
    t = np.arange(ir_len, dtype=np.float32) / SR
    decay = np.exp(-6.91 * t / rt60_s)
    # Build smooth filtered stereo impulse response
    ir_l = rng.standard_normal(ir_len).astype(np.float32) * decay
    ir_r = rng.standard_normal(ir_len).astype(np.float32) * decay
    b, a = signal.butter(2, 4200.0 / (SR * 0.5), btype="low")
    ir_l = signal.lfilter(b, a, ir_l)
    ir_r = signal.lfilter(b, a, ir_r)
    # Clear direct impulse, add pre-delay ~18ms
    pd = int(SR * 0.018)
    ir_l[:pd] = 0.0
    ir_r[:pd] = 0.0
    ir_l /= np.sqrt(np.sum(ir_l ** 2) + 1e-9)
    ir_r /= np.sqrt(np.sum(ir_r ** 2) + 1e-9)

    wet_l = signal.fftconvolve(stereo[:, 0], ir_l, mode="full")[: len(stereo)]
    wet_r = signal.fftconvolve(stereo[:, 1], ir_r, mode="full")[: len(stereo)]
    return stereo * (1.0 - wet * 0.35) + np.stack([wet_l, wet_r], axis=1) * wet


def place_clip(dst: np.ndarray, src: np.ndarray, start_sec: float, gain: float = 1.0, fade_in_s: float = 0.05, fade_out_s: float = 0.25):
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


def synth_whoosh(dur_s: float = 0.85, amp: float = 0.14) -> np.ndarray:
    n = int(SR * dur_s)
    rng = np.random.default_rng(777)
    noise = rng.standard_normal(n).astype(np.float32)
    t = np.linspace(0.0, 1.0, n, dtype=np.float32)
    env = np.maximum(0.0, np.sin(np.pi * t)) ** 1.7
    b_lo, a_lo = signal.butter(2, [180.0 / (SR * 0.5), 2400.0 / (SR * 0.5)], btype="band")
    swept = signal.lfilter(b_lo, a_lo, noise) * env * amp
    # Stereo pan sweep L -> R
    pan = np.linspace(0.25, 0.75, n, dtype=np.float32)
    return np.stack([swept * (1.0 - pan * 0.5), swept * (0.5 + pan * 0.5)], axis=1)


def synth_sub_boom(dur_s: float = 0.65, amp: float = 0.22) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    freq = 92.0 * np.exp(-t * 5.0) + 38.0
    phase = 2.0 * np.pi * np.cumsum(freq) / SR
    env = np.exp(-t * 5.8) * (1.0 - np.exp(-t * 250.0))
    mono = np.sin(phase) * env * amp
    return np.stack([mono, mono], axis=1)


def synth_shimmer_bell(freq: float, dur_s: float = 1.6, amp: float = 0.12) -> np.ndarray:
    n = int(SR * dur_s)
    t = np.arange(n, dtype=np.float32) / SR
    env = np.exp(-t * 3.1) * (1.0 - np.exp(-t * 350.0))
    s = (
        np.sin(2 * np.pi * freq * t)
        + 0.35 * np.sin(2 * np.pi * freq * 2.0 * t)
        + 0.15 * np.sin(2 * np.pi * freq * 3.01 * t)
    ) * env * amp
    return np.stack([s * 0.9, s * 0.9], axis=1)


def compose_bgm(timeline: dict) -> np.ndarray:
    total_s = float(timeline["totalDurationSec"])
    n_total = int(math.ceil(total_s * SR))
    dry = np.zeros((n_total, 2), dtype=np.float32)
    ch_map = {c["id"]: c for c in timeline["chapters"]}

    # 86 BPM grid (1 bar = 4 beats = 2.7907s)
    bpm = 86.0
    beat_s = 60.0 / bpm
    bar_s = beat_s * 4.0

    # Rich chord progressions rotated cleanly by movement
    # Chords in MIDI notes: Fmaj9, G6, Em7, Am9, Dm9, G13, Cmaj9, C6/9
    prog_warm = [
        [53, 57, 60, 64, 67],  # Fmaj9
        [55, 59, 62, 64, 69],  # G6(9)
        [52, 55, 59, 62, 67],  # Em7(add11)
        [57, 60, 64, 67, 71],  # Am9
        [50, 53, 57, 60, 64],  # Dm9
        [55, 59, 62, 65, 69],  # G9sus/13
        [48, 55, 59, 62, 64],  # Cmaj9
        [57, 60, 64, 67, 72],  # Am7
    ]
    prog_cyber = [
        [45, 52, 57, 60, 64],  # Am
        [41, 48, 53, 57, 64],  # Fmaj7
        [48, 55, 60, 64, 67],  # C
        [43, 50, 55, 59, 62],  # G
    ]

    bar_idx = 0
    t_bar = 0.0
    while t_bar < total_s - 0.5:
        # Determine active chapter at t_bar
        active_ch = "ch01"
        for c in timeline["chapters"]:
            if c["startSec"] <= t_bar < c["endSec"]:
                active_ch = c["id"]
                break

        is_climax = active_ch in ("ch04", "ch05", "ch10")
        is_cyber = active_ch == "ch08"
        notes = prog_cyber[bar_idx % len(prog_cyber)] if is_cyber else prog_warm[bar_idx % len(prog_warm)]
        freqs = [midi_to_hz(m) for m in notes]

        # 1. Velvet pad bed
        pad = synth_pad_chord(
            freqs[:4],
            dur_s=min(bar_s + 0.35, total_s - t_bar),
            amp=0.10 if is_climax else 0.08,
            bright=1.2 if (is_climax or is_cyber) else 0.7,
        )
        place_clip(dry, pad, t_bar, gain=1.0, fade_in_s=0.15, fade_out_s=0.35)

        # 2. Rhodes rhythmic chord comping (beat 1 & gentle syncopated beat 2.5)
        for offset_beat, vel in [(0.0, 0.75), (1.5, 0.42), (3.0, 0.48)]:
            t_note = t_bar + offset_beat * beat_s
            if t_note >= total_s - 0.8:
                continue
            for n_i, f in enumerate(freqs):
                mono = synth_rhodes_note(f, dur_s=1.8, vel=vel * (0.95 if n_i == 0 else 0.72))
                pan = 0.3 + 0.4 * (n_i / max(1, len(freqs) - 1))
                st = np.stack([mono * (1.0 - pan * 0.4), mono * (0.6 + pan * 0.4)], axis=1)
                place_clip(dry, st, t_note + n_i * 0.024, gain=1.0, fade_in_s=0.005, fade_out_s=0.12)

        # 3. Delicate melodic harp/bell arpeggio on beats
        arp_pattern = [2, 3, 4, 3, 2, 4, 3, 1]
        for step_i, idx_note in enumerate(arp_pattern):
            t_arp = t_bar + step_i * (beat_s * 0.5)
            if t_arp >= total_s - 0.6:
                break
            if is_cyber or is_climax or (step_i % 2 == 0):
                f_top = freqs[idx_note % len(freqs)] * 2.0
                bell = synth_shimmer_bell(f_top, dur_s=0.9, amp=0.042 if is_cyber else 0.032)
                place_clip(dry, bell, t_arp, gain=1.0, fade_in_s=0.004, fade_out_s=0.08)

        # 4. Soft warm pulse percussion (kick on 1 & 2.5, soft brush shaker on 8ths)
        if active_ch != "ch01":
            for kb in (0.0, 2.5):
                tk = t_bar + kb * beat_s
                if tk < total_s - 0.5:
                    kick = synth_sub_boom(dur_s=0.35, amp=0.12 if is_climax else 0.085)
                    place_clip(dry, kick, tk, gain=1.0, fade_in_s=0.003, fade_out_s=0.05)

        t_bar += bar_s
        bar_idx += 1

    # Blend DNK Radio's real signature gift audio clips seamlessly into Ch 04 & Ch 05!
    beats_by_id = {b["id"]: b for b in timeline["beats"]}
    gift_pins = [
        ("beat_08", DNK_ASSETS / "gifts" / "audio" / "gift_forever_together.m4a", 0.42),
        ("beat_09", DNK_ASSETS / "gifts" / "audio" / "gift_fireworks.m4a", 0.34),
        ("beat_10", DNK_ASSETS / "gifts" / "audio" / "gift_campfire_meteor_vip.m4a", 0.38),
    ]
    for bid, gpath, ggain in gift_pins:
        if bid in beats_by_id and gpath.exists():
            clip = decode_asset_48k_stereo(gpath)
            place_clip(dry, clip, beats_by_id[bid]["startSec"], gain=ggain, fade_in_s=0.35, fade_out_s=0.9)

    print("[Audio] Applying stereo hall reverb to soundtrack...")
    wet = apply_hall_reverb(dry, rt60_s=1.85, wet=0.23)

    # Gentle intro swell & outro resolve fade
    fi = int(SR * 1.4)
    fo = int(SR * 3.4)
    wet[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)[:, None]
    wet[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)[:, None]

    # Safety peak cap before mix
    pk = float(np.max(np.abs(wet)))
    if pk > 0.78:
        wet *= 0.78 / pk
    return wet


def build_sfx(timeline: dict) -> np.ndarray:
    n_total = int(math.ceil(float(timeline["totalDurationSec"]) * SR))
    sfx = np.zeros((n_total, 2), dtype=np.float32)

    ui_chime = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "ui_chime.m4a")
    gift_pop = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "gift_pop.m4a")
    seat_up = decode_asset_48k_stereo(DNK_ASSETS / "audio" / "seat_up.m4a")

    # Opening portal bloom shimmer
    place_clip(sfx, synth_whoosh(1.2, amp=0.14), 0.35, gain=1.0, fade_in_s=0.1, fade_out_s=0.3)
    place_clip(sfx, synth_shimmer_bell(midi_to_hz(77), 2.2, amp=0.11), 0.9, gain=1.0)
    place_clip(sfx, synth_shimmer_bell(midi_to_hz(84), 2.4, amp=0.09), 1.35, gain=1.0)

    # 3D Transition SFX at every chapter cut
    for idx, ch in enumerate(timeline["chapters"]):
        if idx == 0:
            continue
        t_cut = float(ch["startSec"])
        place_clip(sfx, synth_whoosh(0.75, amp=0.16), max(0.0, t_cut - 0.32), gain=1.0, fade_in_s=0.05, fade_out_s=0.15)
        place_clip(sfx, synth_sub_boom(0.55, amp=0.18), t_cut - 0.04, gain=1.0, fade_in_s=0.01, fade_out_s=0.12)
        if idx % 3 == 1 and len(ui_chime) > 0:
            place_clip(sfx, ui_chime, t_cut + 0.02, gain=0.22, fade_in_s=0.01, fade_out_s=0.15)
        elif idx % 3 == 2 and len(gift_pop) > 0:
            place_clip(sfx, gift_pop, t_cut + 0.02, gain=0.26, fade_in_s=0.01, fade_out_s=0.1)
        elif len(seat_up) > 0:
            place_clip(sfx, seat_up, t_cut + 0.02, gain=0.18, fade_in_s=0.01, fade_out_s=0.15)

    pk = float(np.max(np.abs(np.nan_to_num(sfx, nan=0.0))))
    if pk > 0.72:
        sfx *= 0.72 / pk
    return np.nan_to_num(sfx, nan=0.0)


def compute_audio_viz(vo_path: Path, master_path: Path, timeline: dict) -> None:
    vo, _ = sf.read(str(vo_path), dtype="float32", always_2d=True)
    mix, _ = sf.read(str(master_path), dtype="float32", always_2d=True)
    vo_m = vo.mean(axis=1)
    mix_m = mix.mean(axis=1)

    fps = 30
    total_frames = int(timeline["totalFrames"])
    hop = SR // fps  # 1600 samples per frame
    win_len = 2048
    hann = np.hanning(win_len).astype(np.float32)
    freqs = np.fft.rfftfreq(win_len, 1.0 / SR)

    # 16 log-spaced frequency bands from 45 Hz to 14 kHz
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
        smooth_vo = smooth_vo * 0.55 + vo_norm * 0.45

        spec = np.abs(np.fft.rfft(chunk * hann)) / (win_len * 0.35)
        raw_bands = np.array([float(np.mean(spec[m])) if np.any(m) else 0.0 for m in band_masks], dtype=np.float32)
        log_bands = np.clip(np.log1p(raw_bands * 22.0) / 2.2, 0.0, 1.0)
        smooth_bands = smooth_bands * 0.50 + log_bands * 0.50

        bass = float(np.mean(smooth_bands[:3]))
        smooth_bass = smooth_bass * 0.60 + bass * 0.40

        frames_out.append([
            int(round(smooth_vo * 255)),
            int(round(smooth_bass * 255)),
            *[int(round(v * 255)) for v in smooth_bands],
        ])

    payload = {
        "fps": fps,
        "totalFrames": total_frames,
        "bands": 16,
        "frames": frames_out,
    }
    VIZ_JSON.write_text(json.dumps(payload, separators=(",", ":")), encoding="utf-8")
    print(f"[Audio] Wrote 30 FPS visualizer telemetry -> {VIZ_JSON} ({len(frames_out)} frames)")


def main():
    if not TIMELINE_PATH.exists():
        raise FileNotFoundError(f"Missing timeline.json at {TIMELINE_PATH}")
    timeline = json.loads(TIMELINE_PATH.read_text(encoding="utf-8"))
    STEMS_DIR.mkdir(parents=True, exist_ok=True)
    n_total = int(math.ceil(float(timeline["totalDurationSec"]) * SR))

    # 1. Assemble dry VO master track
    vo_raw = np.zeros((n_total, 2), dtype=np.float32)
    for b in timeline["beats"]:
        wdata, wsr = sf.read(b["wavPath"], dtype="float32", always_2d=True)
        if wdata.shape[1] == 1:
            wdata = np.repeat(wdata, 2, axis=1)
        wdata = add_stereo_fade(wdata, fade_ms=12.0)
        place_clip(vo_raw, wdata, float(b["startSec"]), gain=1.0, fade_in_s=0.012, fade_out_s=0.015)

    vo_raw_path = STEMS_DIR / "vo_raw.wav"
    vo_master_path = STEMS_DIR / "vo_master.wav"
    sf.write(str(vo_raw_path), np.clip(vo_raw, -0.99, 0.99), SR, subtype="PCM_16")
    # Clean studio vocal polish
    run_ffmpeg([
        "-i", str(vo_raw_path),
        "-af", "highpass=f=65,equalizer=f=3200:t=q:w=1.2:g=1.4,acompressor=threshold=-16dB:ratio=2.3:attack=10:release=140:makeup=1.5dB",
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        str(vo_master_path),
    ])

    # 2. Compose original BGM + DNK gift motifs
    bgm = compose_bgm(timeline)
    bgm_path = STEMS_DIR / "bgm_master.wav"
    sf.write(str(bgm_path), np.clip(bgm, -0.99, 0.99), SR, subtype="PCM_16")

    # 3. Build 3D transition SFX
    sfx = build_sfx(timeline)
    sfx_path = STEMS_DIR / "sfx_master.wav"
    sf.write(str(sfx_path), np.clip(sfx, -0.99, 0.99), SR, subtype="PCM_16")

    # 4. Sidechain-duck BGM against VO, mix all 3 stems, then Two-Pass EBU R128 -14 LUFS Master
    pre_norm_path = STEMS_DIR / "pre_norm_mix.wav"
    filter_graph = (
        "[1:a]asplit=2[vo_sc][vo_mix];"
        "[0:a][vo_sc]sidechaincompress=threshold=0.022:ratio=4.8:attack=18:release=340:makeup=1.0[bgm_ducked];"
        "[bgm_ducked]volume=0.34[bgm_lvl];"
        "[2:a]volume=0.45[sfx_lvl];"
        "[vo_mix][bgm_lvl][sfx_lvl]amix=inputs=3:duration=longest:normalize=0,alimiter=limit=0.95[out]"
    )
    run_ffmpeg([
        "-i", str(bgm_path),
        "-i", str(vo_master_path),
        "-i", str(sfx_path),
        "-filter_complex", filter_graph,
        "-map", "[out]",
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        str(pre_norm_path),
    ])

    # Pass 1 loudnorm measurement
    print("[Audio] Measuring integrated LUFS (Pass 1)...")
    res1 = subprocess.run(
        ["ffmpeg", "-hide_banner", "-y", "-i", str(pre_norm_path), "-af", "loudnorm=I=-14:TP=-1.0:LRA=9:print_format=json", "-f", "null", "-"],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    stderr_txt = res1.stderr
    json_start = stderr_txt.rfind("{")
    json_end = stderr_txt.rfind("}")
    stats = json.loads(stderr_txt[json_start : json_end + 1])

    # Pass 2 loudnorm linear master -> master_mix_48k.wav
    ln_filter = (
        f"loudnorm=I=-14:TP=-1.0:LRA=9:linear=true:"
        f"measured_I={stats['input_i']}:measured_LRA={stats['input_lra']}:"
        f"measured_TP={stats['input_tp']}:measured_thresh={stats['input_thresh']}:offset={stats['target_offset']}"
    )
    run_ffmpeg([
        "-i", str(pre_norm_path),
        "-af", ln_filter,
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le",
        str(MASTER_WAV),
    ])

    # Verify final LUFS
    res_ver = subprocess.run(
        ["ffmpeg", "-hide_banner", "-y", "-i", str(MASTER_WAV), "-af", "loudnorm=I=-14:TP=-1.0:LRA=9:print_format=json", "-f", "null", "-"],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    v_txt = res_ver.stderr
    vstats = json.loads(v_txt[v_txt.rfind("{") : v_txt.rfind("}") + 1])
    print(f"[Audio DONE] Master LUFS={vstats['input_i']} dB, TruePeak={vstats['input_tp']} dBTP, LRA={vstats['input_lra']} LU -> {MASTER_WAV}")

    # 5. Compute 30 FPS visualizer telemetry
    compute_audio_viz(vo_master_path, MASTER_WAV, timeline)


if __name__ == "__main__":
    main()
