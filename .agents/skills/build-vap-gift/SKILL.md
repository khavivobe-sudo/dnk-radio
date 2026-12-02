---
name: build-vap-gift
description: >-
  Guides packaging, validating, preloading, and rendering 24 FPS YYEVA Alpha-Separated MP4
  (RGB + Alpha side-by-side) and PAG/SVGA gift animations with strict 9:16 Safe Zone framing
  and anti-OOM Two-Channel Tiered Playback in Flutter + Cloudflare R2.
---

# Livestream Virtual Gifting Pipeline (YYEVA 24 FPS + 9:16 Safe Zone + Anti-OOM Queue)

See full motion & engineering handbook: [docs/GIFT_PIPELINE_YYEVA.md](../../../docs/GIFT_PIPELINE_YYEVA.md).

## 1. Virtual Gift Ladder & Format Rules (NO GIF / NO Opaque MP4 / NO Heavy Lottie)

| Tier | Rarity | Resolution (Visible / Packed) | FPS | Duration | Target Size | Playback Channel |
|---|---|---|---|---|---|---|
| **Small (Combo)** | `common` / `rare` | `512×512` (`1024×512`) or `750×750` (`1500×750`) | **24 fps** | `3.0–4.5 s` | `< 500 KB` (`< 1 MB`) | **Light Channel** + Horizontal Sliding Combo Banner (`×2, ×10, ×99`) + overload drop |
| **Medium** | `epic` | `750×1334` (`1500×1334`) / `540×960` (`1080×960`) | **24 fps** | `5.5–6.0 s` | `< 1.5 MB` | **Heavy Serial Channel** (`maxConcurrent = 1`) |
| **Big / Luxury** | `legendary` | `750×1334` (`1500×1334`) / `540×960` (`1080×960`) | **24 fps** | `6.5–8.0 s` | `< 2.5 MB` | **Heavy Serial Channel** (priority over Medium) + YYEVA `mask_image`/`mask_text` ribbon |

- **YYEVA Side-by-Side Alpha-MP4 FFmpeg Packing**:
  - `setsar=1`, `hstack=inputs=2:shortest=1`, even dimensions, `H.264 High`, `-pix_fmt yuv420p`, `-movflags +faststart`.
  - GPU Fragment Shader (`apps/mobile/shaders/vap_alpha.frag` via Flutter Impeller `ui.ImageFilter.shader`) composites RGB (left half) × Alpha Luma (right half) at 0% black-box overhead.
  - Prefer **YYEVA** or **libpag** for long-term maintenance; do not depend on archived libraries (`bytedance/AlphaPlayer`, `Tencent/vap`).

## 2. Strict 9:16 Livestream Safe Zone (`LivestreamSafeZone`)

- Exclude **Top 12%** (DJ header & viewer count), **Bottom 34%** (live chat & gift tray), **Right 12%** (floating hearts column), **Left 4%** margin.
- Primary subject & dynamic `mask_image`/`mask_text` banners MUST sit inside `x ∈ [0.04..0.88]`, `y ∈ [0.12..0.66]`.
- First and final frames MUST cleanly hit `alpha = 0`.

## 3. Anti-OOM Two-Channel Queue & Low-End Degradation (`TieredGiftQueueController`)

1. **Strict `onFinished() → clear() → playNext()`**: Never decode two heavy videos simultaneously. Explicitly clear active controllers & VRAM textures BEFORE advancing to the next queued gift.
2. **Overload Shedding**: Small-tier bursts exceeding `6/s` drop redundant mini visuals while keeping Combo Banner counts (`×N`) 100% accurate.
3. **Low-End Degradation (`GiftDegradationMode`)**: `full` (GPU YYEVA MP4) → `reduced` (single-play transparent vector scene) → `staticFallback` (static icon card + animated sender/combo badge, 0 video decode).
4. **Validation**:
   ```powershell
   node tools/render_yyeva_gifts.mjs --preview="yyeva_safezone_qa.png"
   node .agents/skills/build-vap-gift/scripts/validate-gift-assets.mjs
   ```
