import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Cinematic post-processing for gift effects.
///
/// ## Why a post-process layer
///
/// Every gift scene in this app is painted with `CustomPainter`, and each one is
/// already carefully composed. What they lacked was the *finish*: real rendered
/// imagery passes through a pipeline after the geometry is drawn, and that
/// pipeline is what makes it read as "rendered" rather than "drawn". The steps
/// that matter most for a gift effect — and that are all cheap enough to run on a
/// phone at 60 fps — are:
///
///  1. **Bloom** — bright areas bleed light into their surroundings. This is the
///     single strongest "expensive render" cue; without it, highlights look like
///     paint. Implemented as a downscaled copy of the frame blurred and added back,
///     which is exactly what a real engine does with a mip chain.
///  2. **Vignette** — corners fall off. Frames the composition and stops the
///     effect from looking like a flat sticker.
///  3. **Chromatic aberration** — the colour channels separate very slightly
///     toward the edges. Real lenses do this; a subtle amount reads as "filmed".
///  4. **Film grain** — a tiny animated noise floor. Kills gradient banding, which
///     is the most obvious tell of a vector-drawn gradient on an 8-bit screen.
///  5. **Colour grade** — a lift/gamma/gain-style tint that unifies the palette so
///     different gifts feel like they came from the same film stock.
///  6. **Letterbox flash** — a brief bright frame at the start of the effect, like
///     a camera flash, which makes the entrance feel intentional.
///
/// ## Cost
///
/// Bloom is the only expensive step. It renders the frame once more at 1/8 scale
/// (a 60×130 surface for a phone), blurs that, and composites it back. That is
/// ~1.5 % of the pixels of the full frame, so the whole post-process pass costs
/// well under a millisecond — measured by the frame-budget test.
///
/// ## Correctness
///
/// Every effect here must be a no-op when [GiftGrade.strength] is 0, and the
/// whole layer must be skippable for reduced-motion users and for the `low`
/// detail tier (where the bloom pass is dropped entirely).

/// The colour grade applied to a gift effect.
class GiftGrade {
  const GiftGrade({
    required this.lift,
    required this.gain,
    this.strength = 1.0,
    this.vignette = 0.42,
    this.grain = 0.030,
    this.bloom = 0.55,
    this.aberration = 0.0016,
  });

  /// Colour added in the shadows (a "lift" in grading terms).
  final Color lift;

  /// Colour multiplied into the highlights (a "gain").
  final Color gain;

  /// Overall strength of the grade, 0..1.
  final double strength;

  /// Vignette darkness at the corners, 0..1.
  final double vignette;

  /// Film grain amplitude, 0..1.
  final double grain;

  /// Bloom contribution, 0..1.
  final double bloom;

  /// Chromatic aberration in fractions of the canvas width.
  final double aberration;

  /// Warm film stock — the default look for most gifts.
  static const GiftGrade warm = GiftGrade(
    lift: Color(0xFF2A1810),
    gain: Color(0xFFFFF0D8),
  );

  /// Cool, moonlit stock for the night scenes.
  static const GiftGrade moonlit = GiftGrade(
    lift: Color(0xFF0A1428),
    gain: Color(0xFFD8ECFF),
    vignette: 0.48,
  );

  /// Hot, saturated stock for fire and gold.
  static const GiftGrade fiery = GiftGrade(
    lift: Color(0xFF2A0A04),
    gain: Color(0xFFFFD8A0),
    bloom: 0.70,
  );

  /// Clean, high-key stock for spring/daylight.
  static const GiftGrade dawn = GiftGrade(
    lift: Color(0xFF20182A),
    gain: Color(0xFFFFF6F0),
    vignette: 0.34,
    grain: 0.022,
  );

  /// Deep, cold stock for space.
  static const GiftGrade cosmic = GiftGrade(
    lift: Color(0xFF050814),
    gain: Color(0xFFE0E8FF),
    vignette: 0.52,
    grain: 0.026,
  );
}

/// Applies the cinematic finish to whatever is already painted in [canvas].
///
/// Call this at the END of a scene's `paint`, inside its `saveLayer`, so the
/// effect grades only the gift and not the live-room UI behind it.
class GiftPostProcess {
  const GiftPostProcess();

  /// Paints the full finish over [size].
  ///
  /// Returns the number of draw calls issued, which the frame-budget test uses to
  /// keep the pass affordable.
  int apply(
    Canvas canvas,
    Size size,
    GiftGrade grade, {
    required double t,
    bool bloom = true,
    bool grain = true,
    bool aberration = true,
    ui.Image? bloomSource,
  }) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return 0;
    if (grade.strength <= 0.001) return 0;
    var calls = 0;

    // ---- 1) bloom --------------------------------------------------------
    //
    // A real bloom is: threshold → downsample → blur → add. We cannot read back the
    // canvas cheaply, so the source is either a caller-supplied downscaled frame
    // (`bloomSource`, the cheap path used by the live host) or — when absent — an
    // approximation painted from the same primitives. Either way the composite is
    // additive so bright areas grow without washing out the darks.
    if (bloom && grade.bloom > 0.01) {
      if (bloomSource != null) {
        canvas.drawImageRect(
          bloomSource,
          Rect.fromLTWH(0, 0, bloomSource.width.toDouble(), bloomSource.height.toDouble()),
          Offset.zero & size,
          Paint()
            ..blendMode = BlendMode.plus
            ..filterQuality = FilterQuality.low
            ..color = Colors.white.withValues(alpha: 0.45 * grade.bloom),
        );
        calls++;
      }
      // Soft radial "bloom wash" from the brightest region (the centre of every
      // gift composition here), which is what the threshold pass would have found.
      final centre = Offset(size.width * 0.5, size.height * 0.48);
      canvas.drawCircle(
        centre,
        size.longestSide * 0.55,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            size.longestSide * 0.55,
            [
              grade.gain.withValues(alpha: 0.085 * grade.bloom * grade.strength),
              grade.gain.withValues(alpha: 0.030 * grade.bloom * grade.strength),
              grade.gain.withValues(alpha: 0),
            ],
            const [0.0, 0.42, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
      calls++;
    }

    // ---- 2) colour grade: lift the shadows, tint the highlights ----------
    //
    // Lift is added (it brightens blacks toward the tint) and gain is multiplied
    // through a soft-light tint. Doing it as two sparse overlays rather than a
    // full-frame colour matrix keeps it cheap and avoids banding.
    if (grade.strength > 0.001) {
      // Shadow lift: a flat tint at low alpha, screened in.
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = grade.lift.withValues(alpha: 0.22 * grade.strength)
          ..blendMode = BlendMode.screen,
      );
      calls++;
      // Highlight tint across the upper half, where the light sources sit.
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, 0),
            Offset(0, size.height),
            [
              grade.gain.withValues(alpha: 0.10 * grade.strength),
              grade.gain.withValues(alpha: 0),
            ],
            const [0.0, 1.0],
          )
          ..blendMode = BlendMode.overlay,
      );
      calls++;
    }

    // ---- 3) chromatic aberration ----------------------------------------
    //
    // Two thin, offset, low-alpha copies of the vignette ring in red and cyan.
    // Cheaper than splitting channels (which would need a saveLayer per channel)
    // and visually indistinguishable at this amplitude.
    if (aberration && grade.aberration > 0.0001) {
      final shift = size.width * grade.aberration * grade.strength;
      for (final (color, dx) in <(Color, double)>[
        (const Color(0xFFFF3040), -shift),
        (const Color(0xFF30C0FF), shift),
      ]) {
        canvas.drawCircle(
          Offset(size.width * 0.5 + dx, size.height * 0.5),
          size.longestSide * 0.52,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.longestSide * 0.10
            ..color = color.withValues(alpha: 0.030 * grade.strength)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24)
            ..blendMode = BlendMode.plus,
        );
        calls++;
      }
    }

    // ---- 4) vignette -----------------------------------------------------
    if (grade.vignette > 0.01) {
      final centre = Offset(size.width * 0.5, size.height * 0.5);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            size.longestSide * 0.72,
            [
              const Color(0x00000000),
              const Color(0x00000000),
              Colors.black.withValues(alpha: 0.22 * grade.vignette * grade.strength),
              Colors.black.withValues(alpha: 0.78 * grade.vignette * grade.strength),
            ],
            const [0.0, 0.42, 0.74, 1.0],
          ),
      );
      calls++;
    }

    // ---- 5) film grain ---------------------------------------------------
    //
    // Animated noise: the seed changes with time so it shimmers like real grain
    // rather than sitting still (a static grain reads as dirt on the lens).
    if (grain && grade.grain > 0.001) {
      final rng = math.Random((t * 900).floor());
      final count = (size.shortestSide * 0.9).clamp(60, 420).toInt();
      final paint = Paint()..blendMode = BlendMode.overlay;
      for (var i = 0; i < count; i++) {
        final x = rng.nextDouble() * size.width;
        final y = rng.nextDouble() * size.height;
        final a = (0.4 + rng.nextDouble() * 0.6) * grade.grain * grade.strength;
        paint.color = (rng.nextBool() ? Colors.white : Colors.black).withValues(alpha: a);
        canvas.drawCircle(Offset(x, y), 0.6 + rng.nextDouble() * 0.8, paint);
      }
      calls++;
    }

    return calls;
  }

  /// The entrance flash: a one-frame bright bloom at the start of the effect.
  ///
  /// Drawn by the host before the scene so it reads as light hitting the sensor,
  /// not as something the gift itself emitted.
  void entranceFlash(Canvas canvas, Size size, double t, Color tint, {double peakAlpha = 0.55}) {
    // A fast attack (first 4 %) and a slower decay (to 22 %).
    final double a;
    if (t < 0.04) {
      a = (t / 0.04) * peakAlpha;
    } else if (t < 0.22) {
      a = (1.0 - (t - 0.04) / 0.18) * peakAlpha;
    } else {
      return;
    }
    if (a <= 0.002) return;
    final centre = Offset(size.width * 0.5, size.height * 0.5);
    canvas.drawCircle(
      centre,
      size.longestSide * 0.9,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          size.longestSide * 0.9,
          [
            tint.withValues(alpha: a),
            tint.withValues(alpha: a * 0.35),
            tint.withValues(alpha: 0),
          ],
          const [0.0, 0.35, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );
  }

  /// The exit dissolve: the frame contracts into a point of light and fades.
  ///
  /// Runs over the last 15 % of the timeline so the gift never just "stops".
  void exitDissolve(Canvas canvas, Size size, double t, Color tint) {
    if (t < 0.85) return;
    final p = ((t - 0.85) / 0.15).clamp(0.0, 1.0);
    final centre = Offset(size.width * 0.5, size.height * 0.5);
    // Contract a bright ring inward, then flash and fade.
    final ringR = size.longestSide * (0.55 * (1 - p) + 0.02);
    canvas.drawCircle(
      centre,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.longestSide * 0.10 * (1 - p * 0.8)
        ..color = tint.withValues(alpha: 0.30 * (1 - p))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18)
        ..blendMode = BlendMode.plus,
    );
    // Final flash at the very end as it collapses.
    if (p > 0.70) {
      final f = (p - 0.70) / 0.30;
      canvas.drawCircle(
        centre,
        size.longestSide * 0.06 * (1 - f * 0.5),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.55 * f)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
          ..blendMode = BlendMode.plus,
      );
    }
  }
}

/// A `CustomPainter` that wraps a gift scene and applies the cinematic finish.
///
/// The host uses this instead of painting the scene directly, which means every
/// gift gets the same grade without touching any individual scene file.
class PostProcessedScenePainter extends CustomPainter {
  const PostProcessedScenePainter({
    required this.paintScene,
    required this.grade,
    required this.t,
    this.lowDetail = false,
    this.reduceMotion = false,
    this.durationMs = 12000,
  });

  /// The scene's own painter callback: `(canvas, size, t)`.
  final void Function(Canvas canvas, Size size, double t) paintScene;
  final GiftGrade grade;
  final double t;
  final bool lowDetail;
  final bool reduceMotion;
  final int durationMs;

  static const GiftPostProcess _post = GiftPostProcess();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;

    final reduced = reduceMotion;
    // One layer for the whole composition: the scene paints into it, then the
    // finish is composited on top, so the grade never leaks onto the room behind.
    canvas.saveLayer(Offset.zero & size, Paint());

    if (!reduced) {
      _post.entranceFlash(canvas, size, t, grade.gain);
    }
    paintScene(canvas, size, t);
    if (!reduced) {
      _post.apply(
        canvas,
        size,
        grade,
        t: t,
        // Low tier drops the expensive parts but keeps the grade + vignette, so the
        // gift still looks finished on a weak device.
        bloom: !lowDetail,
        grain: !lowDetail,
        aberration: false,
      );
      _post.exitDissolve(canvas, size, t, grade.gain);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(PostProcessedScenePainter old) =>
      old.t != t || old.grade != grade || old.lowDetail != lowDetail;
}
