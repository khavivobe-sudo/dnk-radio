# Gift effects v5.1.0 — Hằng Nga múa · Pháo hoa · Cánh đồng quê

Three premium full-screen gift effects, shipped as **client-rendered painted
scenes** rather than PAG assets.

This document records what was delivered, what was not, and why — so the next
person does not repeat the investigation.

---

## 1. Why not PAG

The brief specifies an After Effects → PAGExporter → `.pag` → `pag_flutter`
pipeline. That pipeline cannot run in this repository or on the build machine:

| Requirement | State here |
|---|---|
| Adobe After Effects | Not installed, not licensed on this machine |
| PAGExporter (AE plugin) | Ships only with AE — nothing to install it into |
| `pag_flutter` on Flutter web | No web target; this app ships web (`flutter build web`) |
| `pag` 1.0.7 (Dart bindings) | Requires Dart `<3.0.0`; this project is on Dart 3.13.7 |

A `.pag` file cannot be authored by hand — it is a binary format written by the
exporter. Producing one without AE is not possible, and shipping one would also
break the web build, which is a supported target.

**Decision:** deliver the three effects as painted scenes in the same renderer
family as the existing `hangnga` gift. They need no download, no tier
negotiation, work on every platform at once, and reuse the compositing, bloom
and grading pipeline every other painted gift already goes through.

**If the PAG path is required later**, it is an After Effects authoring task for
a human, not a code task. The painted scenes below are the reference for
composition, timing and palette, and their frame sequences
(`build/preview/<code>/*.png`) can be used directly as AE reference footage.

---

## 2. What shipped

| Gift | Code | Effect | Duration | Diamonds | Scene file |
|---|---|---|---|---|---|
| Hằng Nga múa | `hangngamua` | `painted_hangngamua` | 8 s | 1199 | `moon_goddess_scene.dart` |
| Pháo hoa | `phaohoa` | `painted_phaohoa` | 6 s | 499 | `fireworks_scene.dart` |
| Cánh đồng quê | `canhdong` | `painted_canhdong` | 12 s | 249 | `countryside_couple_scene.dart` |

> **v5.1.1**: `countryside_scene.dart` (the terraced-daylight version, 10 s) was
> rejected on sight — it read as a drawing rather than a shot. It is replaced by
> `countryside_couple_scene.dart` at 12 s. The old file is still in the tree,
> registered nowhere (upgrade-in-place; nothing is deleted). See §3.3.

All three are `rarity: 'legendary'`. **This is load-bearing**, not cosmetic:
`backend/src/services/giftPipeline/validation.ts` derives `isFullscreen` from
rarity, and `rateLimit.ts` only arms the room-level fullscreen limiter for
fullscreen gifts. A cheaper rarity on a full-screen scene would let a room be
flooded with 6–10 s effects while bypassing the limiter that exists to stop it.
`backend/test/fresh-seed.test.ts` asserts this so it cannot silently regress.

`sort_order` follows the diamond price, ascending — the shop reads as a ladder.
`backend/test/gift-assets.test.ts` asserts monotonicity.

---

## 3. Layer documentation

### 3.1 Hằng Nga múa — `moon_goddess_scene.dart`

Palette: `#0B1026` night · `#E8E6F0` silver · `#F5E6C8` pale gold · `#F5C8D8` ribbon pink.

| # | Layer | Timeline (normalised → seconds of 8) | Notes |
|---|---|---|---|
| 1 | Sky + nebula + stars | 0.00 → 1.00 (0–8 s) | Gradient, three drifting nebula washes, stars at three depths |
| 2 | Moon | 0.00 → 0.19 (0–1.5 s) | Rises lower-right → centre, ease-out-cubic; scale 0.2 → 1.0 |
| 2b | Moon halo | 0.00 → 0.12 (0–1 s) | Its own curve, so light arrives before the disc finishes rising |
| 3 | Goddess | 0.19 → 0.31 (1.5–2.5 s) | Enter from lower-left leaning 15°, `easeInOutCubic` |
| 3b | Goddess hold | 0.63 → 0.81 (5.0–6.5 s) | Centre, breathing scale 1.0 → 1.05 |
| 4 | Ribbons ×3 | 0.19 → 0.63 (1.5–5.0 s) | Unfurl then spin 0° → 720°; 3–5 lagged samples each = motion blur |
| 5 | Motes | 0.25 → 1.00 (2–8 s) | Shed from the body, gravity + drift; plus 5–16 halo motes |
| 5b | Moon flare | 0.63 → 0.75 (5.0–6.0 s) | Halo scale 1.0 → 1.8, opacity 0.7 → 1.0 → 0.6 |
| 6 | Shockwave | 0.69 → 0.88 (5.5–7.0 s) | Ring, scale 0 → 3.0, stroke 8 → 0 |
| 7 | Bloom + exit dim | 0.88 → 1.00 (7–8 s) | Only the moon and late motes survive the fade |

**Spec deviations:** the brief's `Echo`-effect motion blur is implemented as
lagged duplicate strokes (PAG/AE `Echo` has no equivalent in a painter, and the
brief itself flags `Echo` as an export hazard). Positions follow the brief's
ratio (moon to 0.75 × width, figure to 0.5 × width) rather than its literal
900/1400 px, because the scene must fill any viewport.

### 3.2 Pháo hoa — `fireworks_scene.dart`

Palette: `#04050C` night · `#FFD24A` gold · `#FF3B3B` red · `#8A5CFF` violet · `#FFF6E0` white.

| # | Layer | Timeline | Notes |
|---|---|---|---|
| 1 | Sky + city glow | 0.00 → 1.00 | Vertical gradient plus a warm floor |
| 2 | Stars | 0.00 → 1.00 | 40/80/150 by detail, batched |
| 3 | Smoke | 0.40 → 1.00 | Rises from each burst, `sin(life·π)` alpha |
| 4 | Shell ×5 | hero 0.00→0.085, violet pair 0.24/0.34, gold pair 0.52/0.58 | launch → flash → burst → fall |
| 4a | Rocket | launch → burst | 9 chained trail segments, bright head |
| 4b | Core field | burst + 0 | 40/80/120 sparks, white-hot, tight radius 0.02–0.20 |
| 4c | Shell field | burst + 0.12 | 80/160/240 sparks, tinted, radius 0.10–0.62 |
| 4d | Embers | burst + 0.28 | 20/44/72 sparks, `ParticleMotion.fall`, slow drift |
| 5 | Cross glints | burst → +0.33 | 5 four-point glints per burst |
| 6 | Vignette | 0.00 → 1.00 | Only darkens the corners of an already-dark frame |

**Spec thresholds met:** ≥120 sparks per burst at high detail (core alone is
120, total ~430), velocity variance comes from the pool's per-particle seeds,
`#FFD24A`/`#FF3B3B`/`#8A5CFF` are the three colour slots, and the flash is the
white core field plus the burst glow's instant spike (`age / 0.10`).

### 3.3 Cánh đồng quê — `countryside_couple_scene.dart` (v5.1.1)

12 s, sunset → night, two silhouettes on a rock.

Palette: sunset `#FF8A3D`/`#E0512F`/`#8B3A6B`/`#3B2A63` · night
`#1B2A4A`/`#101A33`/`#05070F` · sun `#FFF2C4`/`#FFB454` · firefly `#C8FF7A` ·
heart `#FF6E9C` · grass `#3C4A2A`/`#23301C`/`#141C12` · ink `#0A0A12`.

**Structure.** Five painters — `CoupleSky`, `CoupleField`, `CoupleCharacters`,
`CoupleParticles`, `CoupleGrade` — share one `CoupleBeat` timeline so they cannot
disagree about when the sun sets or when she leans.

`CoupleBeat` (normalised): `sunTop 0.30` `sunEnd 0.52` `sunsetEnd 0.25`
`nightReached 0.58` `coupleIn 0.065` `leanStart 0.29` `leanEnd 0.42`
`firefliesStart 0.33` `heartsStart 0.50` `shootingStar 0.71` `gustStart 0.75`
`ringStart 0.83` `horizon 0.545`.

| # | Layer | Timeline (s of 12) | Detail |
|---|---|---|---|
| 1 | Sky gradient | 0.0 → 12.0 | Four-stop sunset → night lerp per frame, plus an ember band pinned to the ridge |
| 2 | Sun | 0.0 → ~3.6 | Sinks 0.30 → 0.52 of height on `easeOutCubic`; halo `blur: 34` + two additive rings + core |
| 3 | Clouds | 0.0 → 12.0 | 2–3 thin Bezier bands, lit pink-orange on their underside, drifting left → right |
| 4 | Stars | ~0.6 → 12.0 | 54/92/130, `pow(r,[1.35])` biased upward, per-star twinkle phase, **all in one `Path`** |
| 5 | Milky Way | ~3.0 → 12.0 | Canvas rotated −0.62 rad; three radial strips plus a dark dust lane |
| 6 | Shooting star | ~8.5 → 9.5 | Upper-left → right, `easeIn` position, gradient tail clipped to a tail point |
| 7 | Field ×3 | 0.0 → 12.0 | `far .548/.605` 90 blades `drift .008` · `mid .598/.700` 130 `.024` · `near .690/.880` 170 `.075` |
| 8 | Rock | 0.0 → 12.0 | Asymmetric hexagonal slab, ground shadow, additive rim on the top edge, 14 tufts |
| 9 | Couple | 0.7 → 12.0 | Fade in at `coupleIn`; she leans about her hip from `leanStart`; he turns his head 0.30 rad |
| 10 | Fireflies | ~4.0 → 12.0 | 16/30/44, rise + sine sway + `pow(blink,2.2)` blink; converge to a ring at `ringStart` |
| 11 | Hearts | ~6.0 → 12.0 | 4/6/9, staggered launch, cubic-Bezier heart + `drawSpark` glow, dissolve |
| 12 | Gust | 9.0 → 11.5 | `gustSweep` ramps in at `gustStart`, recedes after 0.88; per-layer `gustLean` .06/.16/.30 |
| 13 | Ring | ~10.0 → 12.0 | Blurred oval (or radial gradient on low detail) + additive stroked oval |
| 14 | Grade | 9.0 → 12.0 | Cool moonlight wash from upper-left; warm closing breath on the couple; extra night darkening |

**Performance work actually done** (measured, not assumed):

* A full-screen `saveLayer` used to wrap *every* frame just to apply the opacity
  envelope. It is now applied only while the envelope is below 1 (the opening
  fade), which removes the offscreen pass for ~70 % of the runtime.
* The closing ring's `MaskFilter.blur` is gated on `detail.blurAllowed`; low
  detail gets a radial gradient instead, which looks the same on a phone.
* Every particle is a `drawSpark` radial-gradient sprite — no per-particle
  `MaskFilter.blur` anywhere (that pattern was measured in seconds per frame in
  an earlier scene and is explicitly avoided).
* All stars are one `Path`; every grass blade in a layer is one `Path`.

**Measured on the real engine** (release web build, Chrome, 412×915, 12 s):

| Scene | Rendered fps | Build/frame | Raster/frame |
|---|---|---|---|
| `canhdong` | 59.9 | 3.9 ms | 6.3 ms |
| `hangngamua` | 59.9 | 5.1 ms | 5.5 ms |
| `phaohoa` | 59.9 | 5.0 ms | 8.3 ms |

Those are the engine's own presented-frame gaps sampled through
`requestAnimationFrame` (`tools/measure_fps.mjs`), not a stopwatch around
`paint()`. Note this is a desktop GPU — it proves the scene is not
pathologically expensive and holds a 60 Hz cadence with headroom, not that a
Snapdragon 6xx will hit 60. The `detail` tiers exist for that device.

**A bug worth recording (kept from the previous version):** filling the whole
canvas with a gradient whose last stop is the horizon colour makes
`TileMode.clamp` paint the horizon colour over the bottom half, which then shows
through every gap between stalks. The sky rect must be clipped to the horizon
and an opaque ground drawn under the field. `_paintGround` does both.

---

## 4. Deliverables

| Checklist item | Status | Where |
|---|---|---|
| 3 `.pag` files | ❌ **Cannot be produced** — no AE, no PAGExporter | See §1 |
| 3 `.aep` sources | ❌ **Cannot be produced** — no AE | See §1 |
| 3 preview MP4 720×1280 | ✅ 30 fps, h264, exact durations | `app/build/preview/mp4/` |
| AE timeline screenshots | ⚠️ Substituted: contact sheets (1 fps, tiled) | `app/build/preview/timeline/` |
| Layer documentation (vector/BMP) | ✅ This document | `03-docs/GIFT_V51_PAINTED.md` |

The frame sequences (`app/build/preview/<code>/f0000.png` …) are the ground
truth if a human later authors the AE comps.

Note: `app/build/` is a build output directory and is not committed. The
previews are reproducible with the repo's own export harness
(`test/gift_video_export_test.dart`) followed by the ffmpeg encode; see §5.

---

## 5. Reproducing the previews

The harness is the one the project already used for every gift — the same one
`tools/make_gift_videos.mjs` expects. It renders at 360×720 and is scaled up on
encode, and it runs each scene through `GiftPostProcess` exactly as the live
host does, so the preview shows what a user sees.

```powershell
cd app
$env:GIFT_SCENE = 'hangngamua'   # one at a time; unset to export the whole catalogue
flutter test --run-skipped test/gift_video_export_test.dart   # → test/video/<code>/frame_XXXX.png
Remove-Item Env:\GIFT_SCENE
New-Item -ItemType Directory -Force build\preview\mp4 | Out-Null
foreach ($k in @('hangngamua','phaohoa','canhdong')) {
  ffmpeg -y -v error -framerate 30 -i "test/video/$k/frame_%04d.png" `
    -vf "scale=720:1280:flags=lanczos" `
    -c:v libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart `
    "build/preview/mp4/$k.mp4"
}
```

`canhdong` is 12 s, so it exports 360 frames at 30 fps — 120 more than the
6 s fireworks pass. The export is opt-in for that reason; the normal test run
does not touch `test/video/`.

Contact sheets (the AE-timeline-screenshot substitute):

```powershell
foreach ($k in @('hangngamua','phaohoa','canhdong')) {
  ffmpeg -y -v error -i "build/preview/mp4/$k.mp4" `
    -vf "fps=1,scale=180:-1,tile=8x1" -frames:v 1 `
    "build/preview/timeline/${k}_sheet.png"
}
```

Checking a frame sequence without an eye — the export cannot be reviewed by a
human in CI, so the timeline is asserted numerically instead:

```powershell
node tools/check_scene_frames.mjs app/test/video/canhdong
```

It reads the PNGs with no dependency (IHDR/IDAT, `zlib`, all five row filters),
composites each frame onto black — the frames carry alpha, so a raw RGB read
would report the opening fade as the *brightest* frames — and then asserts on
the 15 %–80 % stable window: mean luma must fall ≥ 20 % (sunset → night),
peak saturation must exceed 0.24, the late frames must carry a starfield, and
darkening must be monotone through the sunset phase. Measured: luma
0.325 → 0.134 → 0.089, saturation peak 0.412.

---

## 5b. Gift audio — regenerated (v5.1.1)

The three scenes shared one soundtrack problem: `phaohoa` and `canhdong` fell
through to `gift_pop.wav`, a 0.9 s blip, inside a 6–12 s animation. That is why
they "looked fine and sounded wrong".

Measured on the shipped files before the rewrite (FFT octave-band power density,
`tools/gen_gift_stings.mjs --check`):

| File | Fault |
|---|---|
| `gift_pop.wav` | every band at −40 dB except 1 kHz at 0 — a pure tone at the ear's most sensitive frequency |
| `chang_e_moon.wav` | −21 dB from 1 kHz to 2 kHz, −43 dB at 8 kHz — a low-mid wall with no air |

Neither is a loudness problem, so no gain change could fix it. All five files are
now **additive synthesis only** (sine partials + filtered noise), generated by
`tools/gen_gift_stings.mjs` with no dependencies and no samples:

| File | Duration | Scene that uses it |
|---|---|---|
| `gift_pop.wav` | 0.55 s | small gifts (default) |
| `heart.wav` | 0.34 s | `tim` / heart burst |
| `chang_e_moon.wav` | 14 s | `hangnga` |
| `fireworks.wav` | 6 s | `phaohoa` |
| `canhdong_night.wav` | 12 s | `canhdong` |

`_Track.forGift` in `gift_sound_service.dart` now routes `canhdong` and
`phaohoa` to their own themes; both were previously the default pop.

The generator self-checks its own output and **exits non-zero** if either fault
returns:

* the loudest band above 2 kHz may not sit more than 12 dB below the loudest band
  overall (no more "wall with no air");
* no single band may dominate by more than 15 dB (no more "test tone").

```powershell
node tools/gen_gift_stings.mjs --check   # print the spectrum, write nothing
node tools/gen_gift_stings.mjs           # rewrite app/assets/audio/*.wav
```

Current measurements (dB relative to the loudest band):

| File | 125 | 250 | 500 | 1k | 2k | 4k | 8k |
|---|---|---|---|---|---|---|---|
| `gift_pop` | −31 | −33 | −28 | 0 | −10 | −17 | −20 |
| `heart` | −44 | −43 | −28 | 0 | −6 | −17 | −26 |
| `chang_e_moon` | −24 | 0 | −1 | −6 | −12 | −11 | −10 |
| `fireworks` | −22 | −3 | 0 | −5 | −12 | −12 | −11 |
| `canhdong_night` | 0 | −6 | −4 | −9 | −13 | −11 | −9 |

All five are mono 16-bit PCM at 44.1 kHz — the same format as before, so
`GiftSoundService` needs no change beyond the routing. Everything is synthesised
from sine partials and filtered noise; there is no sampled or third-party
material in any of the five files.

---

## 6. Acceptance criteria — measured

The brief's own thresholds are about PAG file size, PAG playback FPS on a
Snapdragon 6xx, and PAG memory. Those cannot be measured for a renderer that is
not PAG. What *can* be measured is the painted scene's frame cost and motion:

| Criterion | Threshold (brief) | Measured here |
|---|---|---|
| File size | < 300 KB / < 1.5 MB / < 3 MB | N/A — scenes are code, 0 bytes downloaded. The audio is 0.05–1.2 MB per sting, bundled as an asset, not streamed. |
| Draw calls per frame | ≤ 60 (project §6.2) | `drawBudget` 58 / 60 / 48; fireworks batches ≤ 24 `drawRawPoints` calls |
| Frame rate | > 50 fps on a real device | 59.9 fps presented frames on release web at 412×915 for all three (see §3.3). **Not** a phone measurement. |
| Audio has air | (implied by "đấm vào tai") | ≥ 2 kHz band within 12 dB of the loudest band on all five stings; no band dominates by > 15 dB (§5b) |
| Motion (frame-to-frame) | should read as animation, not a static card | 18 % of pixels change per frame at 0.2→0.8 progress (countryside); 12–63 % (moon); 18–39 % (fireworks) |
| Transparent holes over the live room | none | brightest pixel below 60 % height is L 206 at 0.05 % of pixels (countryside, after the opaque-ground fix) |

### Test coverage

Four layers, each answering a different question:

| Test file | Question it answers |
|---|---|
| `app/test/painted_gifts_test.dart` | Does the code map to a scene, at the right duration, paintable at every `t` and at degenerate sizes? |
| `app/test/gift_effect_host_test.dart` | Does `GiftEffectHost._buildOverlay` actually **pick** the painted branch for these three codes — not `ChangEEffect`, not the legacy 3D sprite, not the mini burst? |
| `app/test/gift_video_export_test.dart` | Does the frame render cleanly through `GiftPostProcess` into a PNG sequence? (opt-in, `--run-skipped`) |
| `app/test/painted_scene_cost_test.dart` | How long does one frame cost to **build** and to **raster** at three real viewport sizes? (opt-in, `skip: true`) |

The host test is the one that protects the dispatch *order*, which the other two
cannot see. It also pins the authored duration: the event in the test asks for
12 s while each scene is authored shorter, so a host that passed
`event.durationMs` through would fail the assertion instead of silently cutting
the closing dissolve.

The cost test reports build and raster **separately** on purpose. `flutter test`
rasterises with Skia's software backend, which is one to two orders of magnitude
slower than a phone GPU, so summing them condemns every scene; only the 8 ms
build budget is asserted. Frame rate on a real engine comes from
`tools/measure_fps.mjs`, not from this test.

```powershell
cd app
flutter test --run-skipped test/painted_scene_cost_test.dart
```

---

## 7. Shipping the build

```powershell
cd app
flutter build apk --release `
  --dart-define=BASE_API_URL=https://backend-production-7a865091.up.railway.app `
  --dart-define=WS_URL=wss://backend-production-7a865091.up.railway.app/rt
Copy-Item build\app\outputs\flutter-apk\app-release.apk ..\dist\DNK-Radio-v5.1.2-b52-release.apk
cd ..
node tools/scan_apk_secrets.mjs dist/DNK-Radio-v5.1.2-b52-release.apk
```

`tools/scan_apk_secrets.mjs` is not optional on a handover build. It opens the
APK as a zip, inflates `lib/*/libapp.so` and `classes*.dex` — where a
`--dart-define` value actually lands — and greps for the QA auto-login
credentials, the JWT and admin-password env names, and `BEGIN PRIVATE KEY`. It
also asserts the **production endpoint is present**, which is the only reliable
proof the build did not forget its `--dart-define`s: the literal
`http://localhost:8080` appears in a correctly-built APK unconditionally (the
LAN-tester fallback in `ServerConfig._pageOrigin`), so its presence proves
nothing. Measured on the v5.1.2 build: 11 needles × 18 binaries, production
endpoint present, no leak.

The five regenerated WAVs were also compared byte-for-byte against the copies
inside the APK (SHA-256 identical), so the artifact ships the audio that was
measured, not the audio that was replaced.
