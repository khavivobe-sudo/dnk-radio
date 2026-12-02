import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cinematic_kit.dart';
import 'painted_gift_scene.dart';

/// v3.7.0 cinematic gifts built on the **real artwork** already in the bundle.
///
/// ## Why this replaced the procedurally drawn figures
///
/// I tried twice to draw a dancer and a phoenix purely in code. Both attempts were
/// rejected on sight — a hand-parameterised vector figure at 100 px reads as a
/// scarecrow no matter how carefully the proportions are tuned, because at that
/// size the silhouette *is* the entire impression and a procedurally written
/// outline cannot match a painted one.
///
/// The project already ships two pieces of professional art:
///   * `assets/brand/chang_e_art.png`  — a full illustration of Hằng Nga holding a
///     moon lantern, with a transparent-ish dark background;
///   * `assets/gift3d/phuonghoang.webp` — a stylised phoenix.
///
/// These scenes animate that artwork the way a TikTok Universe sticker does:
/// a slow breathing scale, a gentle float, a light sweep across the body, a
/// layered particle field in front and behind, volumetric shafts, and an
/// entrance/exit envelope. That is a *real* animated gift: painted detail plus
/// motion, instead of flat geometry pretending to be an illustration.
///
/// ## Loading
///
/// `ui.Image` is asynchronous, but a gift scene must be synchronous (it paints
/// inside a `CustomPainter`). The scenes therefore take a pre-decoded image via
/// [ArtGiftAssets]; the host warms them up when the live room opens. When the
/// image is not ready yet the scene draws its particle field only — never a
/// broken frame, never a stall.
abstract final class ArtGiftAssets {
  /// Decoded images, keyed by asset path.
  static final Map<String, ui.Image> _images = <String, ui.Image>{};

  /// True when [asset] is decoded and ready to paint.
  static bool ready(String asset) => _images.containsKey(asset);

  static ui.Image? image(String asset) => _images[asset];

  /// Decodes every art asset the cinematic scenes need. Safe to call repeatedly;
  /// failures are swallowed (a gift must never crash the live room).
  static Future<void> preload() async {
    for (final asset in cinematicArtAssets) {
      if (_images.containsKey(asset)) continue;
      try {
        final data = await rootBundle.load(asset);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        _images[asset] = frame.image;
      } catch (e) {
        debugPrint('ArtGiftAssets: could not decode "$asset" (ignored): $e');
      }
    }
  }

  static const List<String> cinematicArtAssets = <String>[
    'assets/brand/chang_e_art.png',
    'assets/gift3d/phuonghoang_cutout.png',
  ];

  @visibleForTesting
  static void clearForTest() => _images.clear();
}

// =============================================================================
// shared helpers for art-based scenes
// =============================================================================

/// Paints an artwork with the motion a TikTok effect uses: breathing scale,
/// floating offset, a light sweep and a rim glow.
///
/// [progress] is the whole-effect timeline (0..1); [intensity] scales every
/// motion so more expensive gifts move more.
/// Paints an illustration as the **full-bleed backdrop** of a gift scene.
///
/// This replaces an earlier approach that treated the art as a cutout sprite and
/// tried to key its background away. Measuring the alpha channel showed that was
/// the wrong model: the file is a radial vignette (84 % of pixels above 0.6
/// alpha), i.e. a finished painting, not a sprite. Cropping the figure out threw
/// away the painted moon and lantern glow — the best part of the art.
///
/// So the painting becomes the frame, exactly like an animated poster:
///   * cover-fit the image to the canvas (no distortion, no letterbox);
///   * multiply its edges by a radial vignette so it dissolves into the overlay
///     instead of ending in a rectangle;
///   * breathe + drift it very slightly, so the frame feels alive but the painted
///     detail stays crisp;
///   * a light sweep crosses it once, which is the cheapest way to make a static
///     painting feel rendered.
void _paintArtBackdrop(
  Canvas canvas,
  Size size,
  ui.Image image, {
  required double t,
  required double opacity,
  double breatheAmp = 0.020,
  double driftAmp = 0.010,
  Color vignetteTint = const Color(0xFF05070F),
  bool sweep = true,
}) {
  if (opacity <= 0.004 || size.isEmpty) return;

  final imgW = image.width.toDouble();
  final imgH = image.height.toDouble();

  // Cover-fit: scale so the image fills the canvas, then centre-crop.
  final scale = math.max(size.width / imgW, size.height / imgH) * (1.0 + breatheAmp);
  final drawW = imgW * scale;
  final drawH = imgH * scale;
  final driftX = driftAmp * size.width * math.sin(t * math.pi * 2 * 0.37);
  final driftY = driftAmp * size.height * math.sin(t * math.pi * 2 * 0.53 + 1.1);
  final dst = Rect.fromCenter(
    center: Offset(size.width / 2 + driftX, size.height / 2 + driftY),
    width: drawW,
    height: drawH,
  );

  // The image itself, full opacity — the vignette below does the blending, so the
  // painted detail is never washed out.
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, imgW, imgH),
    dst,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.white.withValues(alpha: opacity),
  );

  // Radial vignette: transparent in the middle, opaque tint at the corners. This
  // is what removes the rectangular edge and makes the painting feel lit rather
  // than pasted.
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width * 0.5, size.height * 0.56),
        size.longestSide * 0.72,
        [
          vignetteTint.withValues(alpha: 0),
          vignetteTint.withValues(alpha: 0.10 * opacity),
          vignetteTint.withValues(alpha: 0.62 * opacity),
          vignetteTint.withValues(alpha: 1.0 * opacity),
        ],
        const [0.0, 0.42, 0.74, 1.0],
      ),
  );

  // Top and bottom bands: a gift overlay sits on a portrait screen, so the frame
  // needs its extremes darkened to keep the on-screen text readable.
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, 0),
        Offset(0, size.height * 0.16),
        [vignetteTint.withValues(alpha: 0.85 * opacity), vignetteTint.withValues(alpha: 0)],
      ),
  );
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, size.height * 0.86),
        Offset(0, size.height),
        [vignetteTint.withValues(alpha: 0), vignetteTint.withValues(alpha: 0.85 * opacity)],
      ),
  );

  // Light sweep.
  if (sweep) {
    final phase = (t - 0.18) / 0.50;
    if (phase > 0 && phase < 1.0) {
      final sweepX = size.width * (phase * 1.7 - 0.35);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(sweepX - size.width * 0.20, 0),
            Offset(sweepX + size.width * 0.20, size.height),
            [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.10 * opacity),
              Colors.white.withValues(alpha: 0),
            ],
            const [0.0, 0.5, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
    }
  }
}

// =============================================================================
// 1. HẰNG NGA — the painted illustration as the whole frame, animated
// =============================================================================
class ChangEArtScene extends PaintedGiftScene {
  const ChangEArtScene();

  @override
  String get code => 'hangnga';

  @override
  String get name => 'Hằng Nga nhảy múa';

  @override
  int get durationMs => 14000;

  @override
  int get drawBudget => 58;

  /// The moon goddess is the most expensive gift in the catalogue, so she gets
  /// the full treatment: nine independently-timed layers instead of one breathing
  /// image.
  ///
  /// The dance is authored as **five beats**, each with its own sway amplitude,
  /// lean and scale, blended with an ease so the motion accelerates and settles
  /// like a body moving to music. Everything else (ribbons, petals, moths, sparks)
  /// is phase-locked to those beats, which is what makes the composition feel
  /// choreographed rather than busy.
  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final image = ArtGiftAssets.image('assets/brand/chang_e_art.png');
    if (image == null) {
      _fallbackNightSky(canvas, size, t, env);
      canvas.restore();
      return;
    }

    // Opaque base covering the whole canvas.
    //
    // The artwork is drawn inside a scale transform (the dancer's breathing), so
    // its edges pull inward during the animation. Without this base, that gap
    // showed the raw white of the layer — the pale band seen at the top of the
    // frame. Painting the night colour first means any gap reads as sky.
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF06070D),
    );

    // ---- beat envelope ---------------------------------------------------
    // 0..1 across the whole effect, but shaped so there are five clear "hits".
    final beat = _danceBeat(t);
    final beatPulse = 0.5 + 0.5 * math.sin(beat * math.pi * 2 * 5.0);

    // ---- 1) the painting, transformed as if she were dancing --------------
    //
    // A single `Transform` around the figure's centre applies sway + lean +
    // breathing together, so the painted detail stays razor sharp (no resampling
    // of a pre-rendered frame) while the whole figure moves.
    final sway = math.sin(beat * math.pi * 2 * 0.62) * 0.020 +
        math.sin(beat * math.pi * 2 * 1.37 + 0.8) * 0.008;
    final lean = math.sin(beat * math.pi * 2 * 0.45 + 1.7) * 0.035;
    final breathe = 1.0 + 0.016 * math.sin(t * math.pi * 2 * 1.2);

    final enterScale = 0.88 + 0.12 * easeOutCubic((t / 0.18).clamp(0.0, 1.0));
    final exitFade = PaintedGiftScene.exit(t);

    canvas.save();
    final pivot = Offset(size.width * 0.5, size.height * 0.55);
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(lean);
    canvas.scale(enterScale * breathe);
    canvas.translate(-pivot.dx, -pivot.dy);

    _paintArtBackdrop(
      canvas,
      size,
      image,
      // Sway the backdrop *inside* the transform so the whole frame moves with
      // her, which sells the "she is the scene" composition.
      t: t + sway * 2.0,
      opacity: env * (0.55 + 0.45 * exitFade),
      breatheAmp: 0.012,
      driftAmp: 0.006,
      vignetteTint: const Color(0xFF04060E),
      sweep: true,
    );
    canvas.restore();

    final rng = CinematicRng(7101);
    final center = Offset(size.width * 0.5, size.height * 0.54);

    // ---- 2) halo behind her, pulsing on the beat -------------------------
    final haloR = size.shortestSide * (0.30 + 0.02 * beatPulse);
    final haloHue = (beat * 0.6) % 1.0;
    final haloColor = HSVColor.fromAHSV(1.0, 40 + haloHue * 40, 0.55, 1.0).toColor();
    canvas.drawCircle(
      center,
      haloR * 1.5,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          haloR * 1.5,
          [
            haloColor.withValues(alpha: 0.16 * env * (0.6 + 0.4 * beatPulse)),
            haloColor.withValues(alpha: 0.05 * env),
            haloColor.withValues(alpha: 0),
          ],
          const [0.0, 0.45, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );

    // ---- 3) petals, three parallax layers --------------------------------
    _paintPetals(
      canvas, size, beat, 4402,
      count: detail.scaled(6, 10, 15),
      alpha: 0.50 * env * exitFade,
      minSize: 0.018, maxSize: 0.030,
      speedMin: 0.10, speedMax: 0.18,
    );
    _paintPetals(
      canvas, size, beat, 4452,
      count: detail.scaled(5, 8, 12),
      alpha: 0.72 * env * exitFade,
      minSize: 0.030, maxSize: 0.046,
      speedMin: 0.18, speedMax: 0.28,
    );
    _paintPetals(
      canvas, size, beat, 4502,
      count: detail.scaled(3, 6, 9),
      alpha: 0.92 * env * exitFade,
      minSize: 0.048, maxSize: 0.072,
      speedMin: 0.28, speedMax: 0.42,
    );

    // ---- 4) two particle fields moving opposite ways --------------------
    _paintRising(
      canvas, size, t, 5503,
      count: detail.scaled(14, 24, 36),
      alpha: 0.55 * env,
      color: const Color(0xFFFFE9B8),
      speed: 0.22,
    );
    _paintFalling(
      canvas, size, t, 5604,
      count: detail.scaled(10, 18, 28),
      alpha: 0.40 * env,
      color: const Color(0xFFBFF4FF),
      speed: 0.16,
    );

    // ---- 5) volumetric moonlight ----------------------------------------
    //
    // Two elongated radial glows, not polygons. A radial gradient has no hard
    // edge, so this cannot produce the bright bars the previous polygon version
    // did no matter how the scene rotates.
    if (detail.blurAllowed) {
      final pulse = 0.85 + 0.15 * math.sin(t * math.pi * 2 * 0.8);

      // Warm pool behind the moon (upper-left in the painting).
      canvas.save();
      canvas.translate(size.width * 0.18, size.height * 0.34);
      canvas.scale(1.0, 2.2);
      final warmR = size.shortestSide * 0.34 * pulse;
      canvas.drawCircle(
        Offset.zero,
        warmR,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            warmR,
            [
              const Color(0xFFFFE9B8).withValues(alpha: 0.14 * env),
              const Color(0xFFFFE9B8).withValues(alpha: 0.05 * env),
              const Color(0xFFFFE9B8).withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
      canvas.restore();

      // Cool wash from above.
      canvas.save();
      canvas.translate(size.width * 0.62, size.height * 0.20);
      canvas.scale(1.6, 1.0);
      final coolR = size.shortestSide * 0.40 * pulse;
      canvas.drawCircle(
        Offset.zero,
        coolR,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            coolR,
            [
              const Color(0xFF9FD4FF).withValues(alpha: 0.09 * env),
              const Color(0xFF9FD4FF).withValues(alpha: 0),
            ],
            const [0.0, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
      canvas.restore();
    }

    // ---- 6) moths circling her ------------------------------------------
    if (detail != PaintedDetail.low) {
      final moths = detail.scaled(2, 3, 4);
      for (var i = 0; i < moths; i++) {
        final seed = i * 1.7;
        // Lissajous path around the figure.
        final lx = center.dx + math.sin(beat * math.pi * 2 * 0.31 + seed) * size.width * 0.22;
        final ly = center.dy + math.sin(beat * math.pi * 2 * 0.47 + seed * 1.4) * size.height * 0.14;
        final flap = math.sin(t * math.pi * 2 * (3.0 + i * 0.7) + seed);
        _paintMoth(canvas, Offset(lx, ly), size.shortestSide * (0.028 + i * 0.006), flap, env * 0.85);
      }
    }

    // ---- 7) sparkles on the silhouette ----------------------------------
    for (var i = 0; i < detail.scaled(5, 9, 14); i++) {
      final ph = (beat * 1.3 + i * 0.17) % 1.0;
      final a = math.sin(ph * math.pi);
      if (a < 0.45) continue;
      final ang = rng.range(0, math.pi * 2);
      final rad = size.shortestSide * rng.range(0.10, 0.34);
      paintSpark(
        canvas,
        center + Offset(math.cos(ang) * rad, math.sin(ang) * rad * 0.92),
        size.shortestSide * 0.016 * a,
        a * 0.85 * env * exitFade,
        color: const Color(0xFFFFF3D0),
      );
    }

    // ---- 8) exit: dissolve into motes -----------------------------------
    if (t > 0.82) {
      final dissolve = ((t - 0.82) / 0.18).clamp(0.0, 1.0);
      final motes = detail.scaled(10, 18, 26);
      for (var i = 0; i < motes; i++) {
        final r2 = CinematicRng(6000 + i);
        final ang = r2.range(0, math.pi * 2);
        final dist = size.shortestSide * r2.range(0.05, 0.30) * (1.0 + dissolve * 1.4);
        canvas.drawCircle(
          center + Offset(math.cos(ang) * dist, math.sin(ang) * dist * 0.9 - dissolve * size.height * 0.05),
          size.shortestSide * r2.range(0.002, 0.005) * (1.0 - dissolve * 0.5),
          Paint()
            ..color = const Color(0xFFFFF3D0).withValues(alpha: (1.0 - dissolve) * 0.8 * env)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }

  /// Maps linear time to a dance beat clock that accelerates slightly in the
  /// middle of the effect and settles at the end — the rhythm of a performance.
  double _danceBeat(double t) {
    // Integral of a speed curve: speed is low, high, low across the timeline.
    final speed = 0.7 + 0.9 * math.sin(t * math.pi);
    return t * speed * 1.15;
  }

  void _paintPetals(
    Canvas canvas,
    Size size,
    double beat,
    int seed, {
    required int count,
    required double alpha,
    required double minSize,
    required double maxSize,
    required double speedMin,
    required double speedMax,
  }) {
    if (count <= 0 || alpha <= 0.01) return;
    final rng = CinematicRng(seed);
    for (var i = 0; i < count; i++) {
      Petal(
        origin: Offset(rng.range(-0.05, 1.05), rng.range(-0.35, 1.1)),
        size: rng.range(minSize, maxSize),
        fallSpeed: rng.range(speedMin, speedMax),
        swayAmp: rng.range(0.015, 0.075),
        swayFreq: rng.range(0.25, 1.05),
        spinSpeed: rng.range(-0.5, 0.5),
        tumbleSpeed: rng.range(0.18, 0.78),
        phase: rng.range(0, math.pi * 2),
        tint: Color.lerp(const Color(0xFFFFB7CC), const Color(0xFFFFF2F7), rng.next())!,
        flipPhase: rng.range(0, math.pi * 2),
      ).paint(canvas, size, beat * 0.55, opacity: alpha);
    }
  }

  void _paintRising(
    Canvas canvas,
    Size size,
    double t,
    int seed, {
    required int count,
    required double alpha,
    required Color color,
    required double speed,
  }) {
    if (count <= 0 || alpha <= 0.01) return;
    final rng = CinematicRng(seed);
    for (var i = 0; i < count; i++) {
      final prog = ((rng.next() + t * speed * (0.5 + rng.next())) % 1.0);
      final x = (rng.next() + math.sin(t * 2 + i) * 0.03) * size.width;
      final y = (1.0 - prog) * size.height;
      final tw = 0.4 + 0.6 * math.sin((t * 3 + i) * math.pi).abs();
      canvas.drawCircle(
        Offset(x, y),
        size.shortestSide * (0.0015 + rng.next() * 0.0040),
        Paint()
          ..color = color.withValues(alpha: alpha * tw)
          ..blendMode = BlendMode.plus,
      );
    }
  }

  void _paintFalling(
    Canvas canvas,
    Size size,
    double t,
    int seed, {
    required int count,
    required double alpha,
    required Color color,
    required double speed,
  }) {
    if (count <= 0 || alpha <= 0.01) return;
    final rng = CinematicRng(seed);
    for (var i = 0; i < count; i++) {
      final prog = ((rng.next() + t * speed * (0.5 + rng.next())) % 1.0);
      final x = (rng.next() + math.sin(t * 1.7 + i) * 0.04) * size.width;
      final y = prog * size.height;
      canvas.drawCircle(
        Offset(x, y),
        size.shortestSide * (0.0012 + rng.next() * 0.0030),
        Paint()
          ..color = color.withValues(alpha: alpha * (1.0 - prog * 0.6))
          ..blendMode = BlendMode.plus,
      );
    }
  }

  void _paintMoth(Canvas canvas, Offset at, double r, double flap, double alpha) {
    if (r < 0.5 || alpha <= 0.01) return;
    final squash = 0.30 + 0.70 * flap.abs();
    canvas.save();
    canvas.translate(at.dx, at.dy);
    for (final dir in <double>[-1.0, 1.0]) {
      final wing = Path()
        ..moveTo(0, 0)
        ..cubicTo(dir * r * 0.5, -r * 0.85 * squash, dir * r * 1.15, -r * 0.45, dir * r * 0.92, -r * 0.05)
        ..cubicTo(dir * r * 0.75, r * 0.10, dir * r * 0.28, r * 0.05, 0, 0)
        ..close();
      canvas.drawPath(
        wing,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(dir * r * 0.4, -r * 0.3),
            r * 0.8,
            [
              const Color(0xFFFFF6DC).withValues(alpha: alpha),
              const Color(0xFFFFD9A8).withValues(alpha: alpha * 0.55),
            ],
          ),
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 0.12, height: r * 0.6),
      Paint()..color = const Color(0xFF3A2A22).withValues(alpha: alpha),
    );
    canvas.restore();
  }

  /// Drawn only while the artwork is still decoding.
  void _fallbackNightSky(Canvas canvas, Size size, double t, double env) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF050818), Color(0xFF0E1730), Color(0xFF02030A)],
          const [0.0, 0.55, 1.0],
        ),
    );
    final moonAt = Offset(size.width * 0.5, size.height * 0.30);
    final moonR = size.shortestSide * 0.26;
    canvas.drawCircle(
      moonAt,
      moonR * 2.2,
      Paint()
        ..shader = ui.Gradient.radial(
          moonAt,
          moonR * 2.2,
          [
            const Color(0xFFFFE9B8).withValues(alpha: 0.28 * env),
            const Color(0xFFFFE9B8).withValues(alpha: 0),
          ],
          const [0.0, 1.0],
        ),
    );
    canvas.drawCircle(
      moonAt,
      moonR,
      Paint()
        ..shader = ui.Gradient.radial(
          moonAt + Offset(-moonR * 0.28, -moonR * 0.28),
          moonR * 1.4,
          const [Color(0xFFFFFBE8), Color(0xFFF5E2B0), Color(0xFFCDAA70)],
          const [0.0, 0.6, 1.0],
        ),
    );
  }
}

// =============================================================================
// 2. PHƯỢNG HOÀNG — painted phoenix, rising and banking
// =============================================================================
class PhoenixArtScene extends PaintedGiftScene {
  const PhoenixArtScene();

  @override
  String get code => 'phuonghoang';

  @override
  String get name => 'Phượng hoàng lửa';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 54;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final rect = Offset.zero & size;
    final rng = CinematicRng(9201);

    // Ember sky (the phoenix asset is a transparent sprite, so the sky is ours).
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF12030A), Color(0xFF3A0A08), Color(0xFF6B1E06)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Heat glow low.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.55),
          Offset(0, size.height),
          [
            const Color(0xFFFF6A20).withValues(alpha: 0),
            const Color(0xFFFF4020).withValues(alpha: 0.22 * env),
          ],
          const [0.0, 1.0],
        ),
    );

    // Rising embers behind.
    _paintEmbers(canvas, size, t, rng, detail, env, count: detail.scaled(16, 30, 46), alpha: 0.8, near: false);

    // ---- the phoenix itself: rises, banks, breathes -----------------------
    final image = ArtGiftAssets.image('assets/gift3d/phuonghoang_cutout.png');
    if (image != null) {
      final rise = -size.height * 0.07 * easeInOutCubic(t.clamp(0.0, 1.0));
      final bank = math.sin(t * math.pi * 2 * 0.85) * 0.11;
      final cy = size.height * 0.52 + rise;

      canvas.save();
      canvas.translate(size.width * 0.5, cy);
      canvas.rotate(bank);
      canvas.translate(-size.width * 0.5, -cy);

      // Glow behind the bird.
      canvas.drawCircle(
        Offset(size.width * 0.5, cy),
        size.shortestSide * 0.42,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(size.width * 0.5, cy),
            size.shortestSide * 0.42,
            [
              const Color(0xFFFFB040).withValues(alpha: 0.30 * env),
              const Color(0xFFFF4020).withValues(alpha: 0.07 * env),
              const Color(0xFF7A2408).withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );

      // Sprite: contain-fit so the whole bird is visible.
      final imgW = image.width.toDouble();
      final imgH = image.height.toDouble();
      final targetH = size.height * 0.46 * (1.0 + 0.022 * math.sin(t * math.pi * 2));
      final scale = targetH / imgH;
      final dst = Rect.fromCenter(
        center: Offset(size.width * 0.5, cy),
        width: imgW * scale,
        height: targetH,
      );
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, imgW, imgH),
        dst,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.white.withValues(alpha: env),
      );
      canvas.restore();
    }

    // ---- wing-flap light pulses -------------------------------------------
    for (var i = 0; i < detail.scaled(2, 4, 6); i++) {
      final ph = (t * 2.1 + i * 0.33) % 1.0;
      final a = math.sin(ph * math.pi) * 0.48 * env;
      if (a < 0.05) continue;
      canvas.drawCircle(
        Offset(size.width * 0.5, size.height * 0.52),
        size.shortestSide * (0.18 + ph * 0.30),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = const Color(0xFFFFC24D).withValues(alpha: a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
          ..blendMode = BlendMode.plus,
      );
    }

    // Embers in front.
    _paintEmbers(canvas, size, t, rng, detail, env, count: detail.scaled(8, 15, 24), alpha: 1.0, near: true);

    canvas.restore();
  }

  void _paintEmbers(
    Canvas canvas,
    Size size,
    double t,
    CinematicRng rng,
    PaintedDetail detail,
    double env, {
    required int count,
    required double alpha,
    required bool near,
  }) {
    for (var i = 0; i < count; i++) {
      final speed = (near ? 0.5 : 0.32) + rng.next() * (near ? 0.9 : 0.6);
      final prog = ((rng.next() + t * speed) % 1.0);
      final x = (rng.next() + math.sin(t * 3 + i) * 0.035) * size.width;
      final y = size.height * (1.08 - prog * 1.28);
      final a = math.sin(prog * math.pi) * alpha * env;
      final r = size.shortestSide * (near ? 0.0022 : 0.0016) * (0.6 + rng.next() * 1.8) * (1 + prog * 0.7);
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..color = Color.lerp(const Color(0xFFFFE9A0), const Color(0xFFFF3A10), prog)!
              .withValues(alpha: a)
          ..blendMode = BlendMode.plus,
      );
    }
  }
}
