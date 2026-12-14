import json
import math
import shutil
import subprocess
from pathlib import Path

ROOT = Path("C:/dnk/tools/promo-video-studio")
GIFT_VIDEOS_DIR = Path("C:/dnk/gift-assets")
GIFT_ICONS_DIR = Path("C:/dnk/apps/mobile/assets/gifts/icons")
SPRITES_DIR = ROOT / "tiktok" / "sprites"
LOCAL_ICONS_DIR = ROOT / "assets" / "gifts"

# (name, y_crop_mode, trim_start_frames, trim_end_frames)
SPRITE_TARGETS = [
    ("phaohoa_ruc_ro", "center", 12, 10),
    ("den_long", "top", 10, 6),
    ("hoa_anh_dao", "center", 10, 12),
    ("capdoi_tinhyeu", "center", 10, 8),
    ("totinh_langman", "upper", 10, 8),
    ("phao_dang", "center", 8, 6),
    ("dnk_universe", "center", 8, 6),
    ("vutru_nganha", "center", 8, 6),
]


def probe_video(mp4_path: Path) -> tuple[float, int, int]:
    res = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_entries",
            "stream=width,height,duration",
            "-of",
            "json",
            str(mp4_path),
        ],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    info = json.loads(res.stdout)["streams"][0]
    dur = float(info.get("duration") or 5.0)
    return dur, int(info["width"]), int(info["height"])


def main():
    SPRITES_DIR.mkdir(parents=True, exist_ok=True)
    LOCAL_ICONS_DIR.mkdir(parents=True, exist_ok=True)

    if GIFT_ICONS_DIR.exists():
        for p in GIFT_ICONS_DIR.glob("*.png"):
            shutil.copy2(p, LOCAL_ICONS_DIR / p.name)

    meta = {}
    fps = 20
    tile_w = 320
    tile_h = 320
    cols = 10

    for name, crop_mode, trim_start, trim_end in SPRITE_TARGETS:
        src = GIFT_VIDEOS_DIR / f"{name}_1080.mp4"
        if not src.exists():
            src = GIFT_VIDEOS_DIR / f"{name}_720.mp4"
        if not src.exists():
            raise FileNotFoundError(f"Missing gift MP4 for {name}")

        dur, vw, vh = probe_video(src)
        total_frames = max(20, min(140, int(round(dur * fps))))
        rows = math.ceil(total_frames / cols)
        out_webp = SPRITES_DIR / f"{name}.webp"

        if crop_mode == "top":
            crop_expr = f"crop={tile_w}:{tile_h}:(iw-{tile_w})/2:0"
        elif crop_mode == "upper":
            crop_expr = f"crop={tile_w}:{tile_h}:(iw-{tile_w})/2:(ih-{tile_h})*0.22"
        else:
            crop_expr = f"crop={tile_w}:{tile_h}:(iw-{tile_w})/2:(ih-{tile_h})/2"

        if vw > vh:
            # Side-by-side RGB + Alpha matte MP4: merge alpha for clean transparency!
            fc = (
                f"fps={fps},split[a][b];"
                f"[a]crop=iw/2:ih:0:0[rgb];"
                f"[b]crop=iw/2:ih:iw/2:0,format=gray[alpha];"
                f"[rgb][alpha]alphamerge,"
                f"scale={tile_w}:{tile_h}:force_original_aspect_ratio=increase,"
                f"{crop_expr},"
                f"tile={cols}x{rows}"
            )
        else:
            fc = (
                f"fps={fps},"
                f"scale={tile_w}:{tile_h}:force_original_aspect_ratio=increase,"
                f"{crop_expr},"
                f"tile={cols}x{rows}"
            )

        subprocess.run(
            [
                "ffmpeg",
                "-hide_banner",
                "-y",
                "-i",
                str(src),
                "-filter_complex",
                fc,
                "-frames:v",
                "1",
                "-c:v",
                "libwebp",
                "-lossless",
                "0",
                "-q:v",
                "82",
                "-pix_fmt",
                "bgra",
                str(out_webp),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        # Remove stale jpg if present
        old_jpg = SPRITES_DIR / f"{name}.jpg"
        if old_jpg.exists():
            old_jpg.unlink()

        meta[name] = {
            "file": f"/tiktok/sprites/{name}.webp",
            "fps": fps,
            "tileW": tile_w,
            "tileH": tile_h,
            "cols": cols,
            "rows": rows,
            "frameCount": total_frames,
            "trimStart": trim_start,
            "trimEnd": trim_end,
            "hasAlpha": vw > vh,
            "durationSec": round(total_frames / fps, 3),
            "srcSize": [vw, vh],
        }
        print(f"[Sprite RGBA] {name}: {total_frames} frames ({cols}x{rows}, crop={crop_mode}) -> {out_webp.name}")

    for stale in ("mua_saobang.jpg", "aurora.jpg"):
        sp = SPRITES_DIR / stale
        if sp.exists():
            sp.unlink()

    meta_path = SPRITES_DIR / "sprites_meta.json"
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"[Sprites DONE] Wrote {meta_path}")


if __name__ == "__main__":
    main()
