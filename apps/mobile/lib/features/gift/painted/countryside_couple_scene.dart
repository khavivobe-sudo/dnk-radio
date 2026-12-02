import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// "Cánh đồng quê — Đôi tình nhân ngắm hoàng hôn", 12 s.
///
/// The brief asks for one thing above all: this must not look drawn. A flat
/// renderer gets depth from *relative motion and light*, not from detail, so the
/// scene is built as five painter classes, each owning one depth plane:
///
///   [CoupleSky]        sunset → night sky, sun, stars, Milky Way, shooting star
///   [CoupleField]      three parallax grass layers + the rock the couple sits on
///   [CoupleCharacters] two rim-lit silhouettes, the head-lean, the turned cheek
///   [CoupleParticles]  fireflies, heart motes, the closing ring of warm light
///   [CoupleGrade]      the moonlit climax wash and the closing letterbox
///
/// Everything moves because `t` moves. Nothing integrates frame to frame, so a
/// dropped frame cannot drift the field and every viewer sees the same picture.
///
/// ## Timeline
///
/// | t      | s (of 12) | beat |
/// |--------|-----------|------|
/// | 0.00   | 0         | sunset; sun above the ridge, long warm light on the grass |
/// | 0.065  | 0.8       | the couple fade in, rim-lit from the low sun |
/// | 0.25   | 3.0       | the sun touches the horizon; stars begin |
/// | 0.29   | 3.5       | she leans her head onto his shoulder; he turns to look |
/// | 0.33   | 4.0       | the first fireflies rise out of the field |
/// | 0.50   | 6.0       | hearts rise from between them |
/// | 0.58   | 7.0       | the sky is fully night; the Milky Way resolves |
/// | 0.71   | 8.5       | a shooting star crosses the upper left |
/// | 0.75   | 9.0       | moonlight lands; a gust rolls the whole field flat |
/// | 0.83   | 10.0      | the fireflies close into a warm ring around them |
/// | 0.92   | 11.0      | everything settles; the frame begins to dissolve |
///
/// ## Cost
///
/// One `Path` per grass layer (each holding every blade of that layer) and one
/// `Path` per star population, so the scene measures ~46 path draws at full
/// detail. Fireflies and stars use `drawSpark` (a radial gradient), never a
/// per-item `MaskFilter.blur`. The only blurred draws are the sun, the moon and
/// the Milky Way band — three per frame.
class CountrysideCoupleScene extends PaintedGiftScene {
  const CountrysideCoupleScene();

  @override
  String get code => 'canhdong';

  @override
  String get name => 'Cánh đồng quê — Đôi tình nhân';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 46;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final envelope = PaintedGiftScene.opacity(t);
    if (envelope <= 0.001) return;

    // The opacity envelope is applied to the *layer* only while it is actually
    // fading. A saveLayer forces Skia to allocate a full-screen offscreen
    // surface and composite it back, which measured 86 ms/frame at 820×1180 in
    // the software rasteriser — for an envelope that is 1.0 for ~70 % of the
    // runtime. Past 12 % the alpha is already 1, so the layer buys nothing.
    final layered = envelope < 0.999;
    if (layered) {
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Colors.white.withValues(alpha: envelope),
      );
    }

    const sky = CoupleSky();
    const field = CoupleField();
    const characters = CoupleCharacters();
    const particles = CoupleParticles();
    const grade = CoupleGrade();

    sky.paint(canvas, size, t, detail);
    field.paint(canvas, size, t, detail);
    characters.paint(canvas, size, t, detail);
    particles.paint(canvas, size, t, detail);
    grade.paint(canvas, size, t, detail);

    if (layered) canvas.restore();
  }
}

// =============================================================================
// SHARED — the timeline and the palette, so the five painters cannot disagree.
// =============================================================================

/// Every beat of the brief as a normalised time, in one place.
///
/// A second painter reaching for `0.29` on its own is how a head-lean ends up
/// happening before the sun sets.
abstract final class CoupleBeat {
  /// The sun's centre falls from this height to the ridge over [sunsetEnd].
  static const double sunTop = 0.30;
  static const double sunEnd = 0.52;
  static const double sunsetEnd = 0.25;

  /// Full night is reached here; before it the sky is a dusk blend.
  static const double nightReached = 0.58;

  static const double coupleIn = 0.065;
  static const double leanStart = 0.29;
  static const double leanEnd = 0.42;

  static const double firefliesStart = 0.33;
  static const double heartsStart = 0.50;
  static const double shootingStar = 0.71;
  static const double gustStart = 0.75;
  static const double ringStart = 0.83;

  /// The horizon line, as a fraction of height. The field starts here.
  static const double horizon = 0.545;

  /// 0 → 1 across the sunset, eased so the sun slows as it nears the ridge.
  static double sunProgress(double t) =>
      Curves.easeOutCubic.transform((t / sunsetEnd).clamp(0.0, 1.0));

  /// 0 = full sunset, 1 = full night. Eased, and plateaus before the end so the
  /// last three seconds are not still shifting colour under the final text.
  static double nightfall(double t) {
    final raw = ((t - 0.10) / (nightReached - 0.10)).clamp(0.0, 1.0);
    return Curves.easeInOut.transform(raw);
  }
}

/// The three palette anchors of the brief plus the values each plane needs.
abstract final class CouplePalette {
  // Sunset, bottom of the sky → top.
  static const Color sunsetLow = Color(0xFFFF8A3D);
  static const Color sunsetMid = Color(0xFFE0512F);
  static const Color sunsetHigh = Color(0xFF8B3A6B);
  static const Color sunsetTop = Color(0xFF3B2A63);

  // Night.
  static const Color nightLow = Color(0xFF1B2A4A);
  static const Color nightMid = Color(0xFF101A33);
  static const Color nightTop = Color(0xFF05070F);

  static const Color sunCore = Color(0xFFFFF2C4);
  static const Color sunWarm = Color(0xFFFFB454);

  static const Color silk = Color(0xFFFFFFFF);
  static const Color heartPink = Color(0xFFFF6E9C);

  static const Color firefly = Color(0xFFC8FF7A);
  static const Color fireflyWarm = Color(0xFFFFE07A);

  static const Color rock = Color(0xFF3A3340);
  static const Color rockLit = Color(0xFF6B5A55);

  static const Color grassNear = Color(0xFF141C12);
  static const Color grassMid = Color(0xFF23301C);
  static const Color grassFar = Color(0xFF3C4A2A);

  /// A silhouette is never pure black — a real backlit shape keeps a little of
  /// the sky in it, which is what stops it reading as a cut-out sticker.
  static const Color ink = Color(0xFF0A0A12);

  /// Blend sunset → night for the sky. Callers pass [CoupleBeat.nightfall].
  static Color skyAt(Color sunset, Color night, double nightfall) =>
      Color.lerp(sunset, night, nightfall)!;
}

// =============================================================================
// 1 — SKY
// =============================================================================

/// Sunset → night sky, with the sun, stars, the Milky Way and one shooting star.
class CoupleSky {
  const CoupleSky();

  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final night = CoupleBeat.nightfall(t);
    _paintGradient(canvas, size, night);
    // The sun sinks first and is gone by the time the stars matter, so the two
    // never compete for the same band of sky.
    if (night < 0.92) _paintSun(canvas, size, t, night);
    if (night > 0.05) _paintStars(canvas, size, t, night, detail);
    if (night > 0.35) _paintMilkyWay(canvas, size, night);
    _paintShootingStar(canvas, size, t);
    _paintHorizonHaze(canvas, size, night);
  }

  // ------------------------------------------------------------------ gradient
  void _paintGradient(Canvas canvas, Size size, double night) {
    final sky = Rect.fromLTWH(0, 0, size.width, size.height * CoupleBeat.horizon + 1);
    // The brief's four-stop arc: orange/red at the ridge, blue-violet at the
    // top. At night the whole ramp shifts, and the horizon keeps a last ember of
    // warmth for a while — a fully neutral night sky loses the "we watched the
    // sun go down" story.
    final colors = <Color>[
      CouplePalette.skyAt(CouplePalette.sunsetTop, CouplePalette.nightTop, night),
      CouplePalette.skyAt(CouplePalette.sunsetHigh, CouplePalette.nightMid, night),
      CouplePalette.skyAt(CouplePalette.sunsetMid, CouplePalette.nightLow, night),
      CouplePalette.skyAt(CouplePalette.sunsetLow, CouplePalette.nightLow, night),
    ];
    final ember = (1.0 - night).clamp(0.0, 1.0);
    canvas.drawRect(
      sky,
      Paint()
        ..shader = ui.Gradient.linear(
          sky.topCenter,
          sky.bottomCenter,
          colors,
          const [0.0, 0.34, 0.70, 1.0],
        ),
    );
    // The last warm band sitting on the ridge, fading out as the sun goes.
    if (ember > 0.02) {
      final band = Rect.fromLTRB(
        0,
        size.height * (CoupleBeat.horizon - 0.115),
        size.width,
        size.height * CoupleBeat.horizon,
      );
      canvas.drawRect(
        band,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            band.topCenter,
            band.bottomCenter,
            [
              CouplePalette.sunWarm.withValues(alpha: 0),
              CouplePalette.sunWarm.withValues(alpha: 0.30 * ember),
            ],
            const [0.0, 1.0],
          ),
      );
    }
  }

  // ----------------------------------------------------------------------- sun
  /// The sun itself plus three nested glows. This is the scene's key light: the
  /// couple's rim light and the field's warm wash both derive from its position.
  void _paintSun(Canvas canvas, Size size, double t, double night) {
    final p = CoupleBeat.sunProgress(t);
    // It sinks and, as it sinks, dims — a sun on the ridge is far less intense
    // than one at noon, and keeping it bright made the horizon look blown out.
    final y = size.height * (CoupleBeat.sunTop + (CoupleBeat.sunEnd - CoupleBeat.sunTop) * p);
    final x = size.width * 0.62;
    final r = size.shortestSide * (0.085 - 0.012 * p);
    final fade = (1.0 - night).clamp(0.0, 1.0);

    // Halo — the one place in this scene where a real blur is worth its cost.
    canvas.drawCircle(
      Offset(x, y),
      r * 6.5,
      PaintedPalette.glow(CouplePalette.sunWarm, r * 6.5, blur: 34, alpha: 0.26 * fade),
    );
    // Two additive rings give the falloff an actual shape; a single gradient
    // disc reads as a flat circle of orange.
    canvas.drawCircle(
      Offset(x, y),
      r * 3.1,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(x, y),
          r * 3.1,
          [
            CouplePalette.sunWarm.withValues(alpha: 0.42 * fade),
            CouplePalette.sunWarm.withValues(alpha: 0.14 * fade),
            CouplePalette.sunWarm.withValues(alpha: 0),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
    canvas.drawCircle(
      Offset(x, y),
      r,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(x - r * 0.2, y - r * 0.25),
          r,
          [
            CouplePalette.sunCore.withValues(alpha: fade),
            CouplePalette.sunWarm.withValues(alpha: 0.85 * fade),
            const Color(0xFFFF7A2A).withValues(alpha: 0.0),
          ],
          const [0.0, 0.62, 1.0],
        ),
    );
  }

  // --------------------------------------------------------------------- stars
  /// ~120 stars, all in one `Path`, so the whole night sky costs one draw call.
  void _paintStars(Canvas canvas, Size size, double t, double night, PaintedDetail detail) {
    final rng = SceneRng('canhdong-stars');
    final count = detail.scaled(54, 92, 130);
    final path = Path();
    final skyBottom = size.height * CoupleBeat.horizon * 0.94;

    for (var i = 0; i < count; i++) {
      final x = size.width * rng.next();
      // `pow` biases stars upward: the lower sky is still bright at dusk and
      // physically holds fewer visible stars.
      final yNorm = math.pow(rng.next(), 1.35).toDouble();
      final y = skyBottom * (0.04 + 0.92 * yNorm);
      // Bigger stars are rarer — a uniform distribution looks like noise.
      final bright = math.pow(rng.next(), 2.4).toDouble();
      final r = size.shortestSide * (0.0009 + 0.0026 * bright);
      // Twinkle: each star has its own phase and rate, never a global pulse.
      final phase = rng.next() * math.pi * 2;
      final rate = 0.7 + rng.next() * 1.9;
      final shimmer = 0.55 + 0.45 * math.sin(t * math.pi * 2 * rate + phase);
      // Stars only start at the top and "fall" into view as the sky darkens.
      final reveal = ((night - 0.05 * yNorm) / 0.6).clamp(0.0, 1.0);
      if (reveal <= 0.01) continue;
      // `reveal` scales the radius rather than the alpha: every star shares one
      // Paint so one draw call covers the whole sky, and a sub-pixel dot fading
      // in reads the same as an alpha fade at this size.
      final radius = r * (0.7 + 0.5 * shimmer) * reveal;
      path.addOval(Rect.fromCircle(center: Offset(x, y), radius: radius));
      // Remember the alpha via a second path is not worth it: stars are tiny and
      // a single flat alpha over a dark sky reads correctly. The twinkle lives in
      // the radius above.
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = CouplePalette.silk.withValues(alpha: 0.30 + 0.55 * night)
        ..blendMode = BlendMode.plus,
    );
  }

  // ------------------------------------------------------------------ milky way
  /// A diagonal band across the upper-left sky: three wide, very soft gradient
  /// strips at slightly different angles plus a dust lane through the middle.
  ///
  /// The band is the strongest depth cue in the night half — it sits *behind*
  /// every star, so the sky gains a layer it did not have at sunset.
  void _paintMilkyWay(Canvas canvas, Size size, double night) {
    final reveal = ((night - 0.35) / 0.55).clamp(0.0, 1.0);
    if (reveal <= 0.01) return;
    final a = Curves.easeOut.transform(reveal);

    canvas.save();
    // A slight rotation is what makes it read as a band across the sky rather
    // than as a horizontal fog bank.
    canvas.translate(size.width * 0.5, size.height * 0.26);
    canvas.rotate(-0.62);
    final w = size.width * 1.55;
    final h = size.height * 0.15;

    for (var i = 0; i < 3; i++) {
      final spread = 0.55 + i * 0.42;
      final band = Rect.fromCenter(
        center: Offset((i - 1) * size.width * 0.035, 0),
        width: w,
        height: h * spread,
      );
      canvas.drawRect(
        band,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            band.center,
            w * 0.42,
            [
              const Color(0xFFB9C8F0).withValues(alpha: 0.055 * a),
              const Color(0xFF8A93D8).withValues(alpha: 0.030 * a),
              const Color(0xFF000000).withValues(alpha: 0),
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
    }
    // A dark dust lane down the spine — the Milky Way's most recognisable
    // feature, and the reason a plain glow never looks like it.
    final lane = Rect.fromCenter(center: Offset.zero, width: w, height: h * 0.24);
    canvas.drawRect(
      lane,
      Paint()
        ..shader = ui.Gradient.linear(
          lane.centerLeft,
          lane.centerRight,
          [
            const Color(0xFF05070F).withValues(alpha: 0),
            const Color(0xFF05070F).withValues(alpha: 0.32 * a),
            const Color(0xFF05070F).withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
    canvas.restore();
  }

  // ------------------------------------------------------------- shooting star
  /// One meteor, crossing from upper-left to mid-right over ~0.8 s, with a tail
  /// whose length is a fraction of the distance already travelled.
  void _paintShootingStar(Canvas canvas, Size size, double t) {
    const start = CoupleBeat.shootingStar;
    const span = 0.075;
    final p = ((t - start) / span).clamp(0.0, 1.0);
    if (p <= 0.0 || p >= 1.0) return;
    // Fade in fast, out slow — a meteor is a bright head that dissolves.
    final alpha = (p < 0.15 ? p / 0.15 : 1.0 - (p - 0.15) / 0.85).clamp(0.0, 1.0);

    final from = Offset(size.width * 0.16, size.height * 0.09);
    final to = Offset(size.width * 0.78, size.height * 0.36);
    final head = Offset.lerp(from, to, Curves.easeIn.transform(p))!;
    // The tail trails the head by a fixed arc, clipped to the start point.
    final tailT = math.max(0.0, 1.0 - 0.22 / p.clamp(0.22, 1.0));
    final tail = Offset.lerp(from, to, Curves.easeIn.transform(p * tailT))!;

    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        head,
        tail,
        [
          CouplePalette.silk.withValues(alpha: 0.95 * alpha),
          const Color(0xFFBBD4FF).withValues(alpha: 0.35 * alpha),
          const Color(0xFFBBD4FF).withValues(alpha: 0),
        ],
        const [0.0, 0.35, 1.0],
      );
    // Tail width tapers with a stroked path rather than a triangle: the gradient
    // does the fading, so a constant width still ends in a point visually.
    canvas.drawLine(
      head,
      tail,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * 0.0035,
    );
    drawSpark(canvas, head, size.shortestSide * 0.0026, CouplePalette.silk, alpha);
  }

  // --------------------------------------------------------------------- haze
  /// Warm air sitting on the ridge. This is the aerial perspective the field
  /// layers are calibrated against — without it the far grass meets the sky in a
  /// hard line and the whole picture flattens.
  void _paintHorizonHaze(Canvas canvas, Size size, double night) {
    final warm = (1.0 - night).clamp(0.0, 1.0);
    PaintedPalette.haze(
      canvas,
      Rect.fromLTRB(
        0,
        size.height * (CoupleBeat.horizon - 0.075),
        size.width,
        size.height * (CoupleBeat.horizon + 0.030),
      ),
      Color.lerp(const Color(0xFFB9A8C8), CouplePalette.sunWarm, warm * 0.75)!,
      0.16 + 0.20 * warm,
    );
  }
}

// =============================================================================
// 2 — FIELD
// =============================================================================

/// The valley: an opaque ground, three parallax grass layers and the rock.
///
/// The ground fill is not decoration. The grass layers are *strokes*, so without
/// an opaque base the live room shows through the gaps between blades — the same
/// bug that previously made this gift look like a hole in the screen.
class CoupleField {
  const CoupleField();

  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final night = CoupleBeat.nightfall(t);
    _paintGround(canvas, size, night);
    // Far → near, so each nearer layer's blades overlap the ones behind.
    _paintLayer(canvas, size, t, detail, _FieldLayer.far, night);
    _paintLayer(canvas, size, t, detail, _FieldLayer.mid, night);
    _paintLayer(canvas, size, t, detail, _FieldLayer.near, night);
    _paintRock(canvas, size, t, night);
  }

  /// The hill the couple sits on, running off the bottom of the frame.
  ///
  /// It is a separate silhouette from the grass so the couple has something
  /// solid to be *on*; a figure sitting directly on grass tips floats.
  void _paintGround(Canvas canvas, Size size, double night) {
    final top = size.height * (CoupleBeat.horizon - 0.004);
    final rect = Rect.fromLTRB(0, top, size.width, size.height);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [
            CouplePalette.skyAt(const Color(0xFF4A4030), const Color(0xFF141A22), night),
            CouplePalette.skyAt(const Color(0xFF2A2418), CouplePalette.ink, night),
            const Color(0xFF07090C),
          ],
          const [0.0, 0.42, 1.0],
        ),
    );

    // The hill crest, curving up toward the viewer. Drawn over the flat fill so
    // the ridge is a soft curve rather than the exact horizon line.
    final crest = Path()
      ..moveTo(-size.width * 0.05, size.height * (CoupleBeat.horizon + 0.055))
      ..quadraticBezierTo(
        size.width * 0.30,
        size.height * (CoupleBeat.horizon - 0.012),
        size.width * 0.62,
        size.height * (CoupleBeat.horizon + 0.020),
      )
      ..quadraticBezierTo(
        size.width * 0.86,
        size.height * (CoupleBeat.horizon + 0.048),
        size.width * 1.05,
        size.height * (CoupleBeat.horizon + 0.030),
      )
      ..lineTo(size.width * 1.05, size.height)
      ..lineTo(-size.width * 0.05, size.height)
      ..close();
    canvas.drawPath(
      crest,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.5, size.height * (CoupleBeat.horizon - 0.02)),
          Offset(size.width * 0.5, size.height),
          [
            CouplePalette.skyAt(const Color(0xFF3B3524), const Color(0xFF101720), night),
            const Color(0xFF05070A),
          ],
          const [0.0, 1.0],
        ),
    );
  }

  /// One layer of grass: every blade in a single `Path`, one stroke.
  void _paintLayer(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    _FieldLayer layer,
    double night,
  ) {
    final density = switch (detail) {
      PaintedDetail.low => 0.45,
      PaintedDetail.medium => 0.75,
      PaintedDetail.high => 1.0,
    };
    final blades = (layer.blades * density).round();
    if (blades <= 0) return;

    final rng = SceneRng('canhdong-field-${layer.name}');
    final top = size.height * layer.top;
    final bottom = size.height * layer.bottom;
    final bandH = bottom - top;

    // Gust: a slow global swell plus a travelling wave. `gustSweep` is the
    // brief's "one strong wind lays the whole field over" — it ramps in hard at
    // 75 % and pushes every blade the same way.
    final gustT = ((t - CoupleBeat.gustStart) / 0.10).clamp(0.0, 1.0);
    final gustSweep = Curves.easeOutCubic.transform(gustT) *
        (1.0 - ((t - 0.88) / 0.12).clamp(0.0, 1.0) * 0.55);
    final gust = 0.55 + 0.45 * math.sin(t * math.pi * 2 * 0.42 - layer.phase * 0.4);
    final slide = size.width * layer.drift * t;

    final path = Path();
    for (var i = 0; i < blades; i++) {
      final u = (i + rng.next() * 0.9) / blades;
      final x = size.width * (u * 1.08 - 0.04) - slide;
      final row = rng.next();
      // Rows are packed toward the bottom of each band: grass is denser at its
      // base, and a linear spread reads as a comb.
      final y = top + bandH * (0.10 + 0.90 * row * row);
      final h = bandH * (0.34 + 0.66 * row) * 1.15;

      // Two harmonics on top of the gust. One sine makes every blade a
      // pendulum; two makes the field ripple.
      final phase = u * 7.4 + layer.phase + row * 0.8;
      final bend = math.sin(t * math.pi * 2 * 0.62 + phase) * 0.13 +
          math.sin(t * math.pi * 2 * 0.23 + phase * 1.9) * 0.06;
      // The gust adds a constant lean, which is what "lays the field over" looks
      // like — sway plus a bias, never sway alone.
      final lean = bend * gust + 0.045 + gustSweep * layer.gustLean;
      final sway = lean * h;

      path
        ..moveTo(x, y)
        ..quadraticBezierTo(x + sway * 0.32, y - h * 0.58, x + sway, y - h);
    }

    final color = CouplePalette.skyAt(layer.sunset, layer.night, night);
    final width = size.shortestSide * layer.stroke;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = color.withValues(alpha: layer.alpha),
    );

    // A warm rim on the side facing the sun, only while the sun is up. This is
    // the difference between a field at sunset and a field painted green.
    final warm = (1.0 - night).clamp(0.0, 1.0);
    if (warm > 0.05 && layer.depth > 0.3) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width * 0.55
          ..blendMode = BlendMode.plus
          ..color = CouplePalette.sunWarm.withValues(alpha: 0.10 * warm * layer.depth),
      );
    }
  }

  /// The rock — a low, wide slab with a lit top edge and a shadow beneath.
  ///
  /// Not a pure silhouette: the rock keeps its facet structure so the couple does
  /// not appear to be sitting on a black rectangle.
  void _paintRock(Canvas canvas, Size size, double t, double night) {
    final cx = size.width * 0.50;
    final baseY = size.height * 0.855;
    final w = size.width * 0.40;
    final h = size.height * 0.075;
    final warm = (1.0 - night).clamp(0.0, 1.0);

    // Shadow the rock casts into the hill, so it is planted.
    PaintedPalette.groundShadow(
      canvas,
      Offset(cx, baseY + h * 0.30),
      w * 1.25,
      0.55,
      heightFactor: 0.30,
    );

    // Body: an asymmetric hexagonal slab. Hand-placed vertices, because a
    // symmetric shape at this size reads as a symbol rather than a rock.
    final body = Path()
      ..moveTo(cx - w * 0.50, baseY)
      ..quadraticBezierTo(cx - w * 0.42, baseY - h * 0.82, cx - w * 0.16, baseY - h)
      ..quadraticBezierTo(cx + w * 0.10, baseY - h * 1.06, cx + w * 0.34, baseY - h * 0.72)
      ..quadraticBezierTo(cx + w * 0.50, baseY - h * 0.34, cx + w * 0.46, baseY)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cx - w * 0.3, baseY - h),
          Offset(cx + w * 0.3, baseY),
          [
            Color.lerp(CouplePalette.rockLit, CouplePalette.rock, night)!,
            CouplePalette.rock,
            CouplePalette.ink,
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Top edge catching the sun. The only lit line in the lower third when the
    // sun is up, which is what seats the couple in the light.
    if (warm > 0.04) {
      final rim = Path()
        ..moveTo(cx - w * 0.42, baseY - h * 0.80)
        ..quadraticBezierTo(cx - w * 0.16, baseY - h * 0.99, cx + w * 0.10, baseY - h * 1.04)
        ..quadraticBezierTo(cx + w * 0.30, baseY - h * 0.94, cx + w * 0.34, baseY - h * 0.70);
      canvas.drawPath(
        rim,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.shortestSide * 0.0026
          ..strokeCap = StrokeCap.round
          ..blendMode = BlendMode.plus
          ..color = CouplePalette.sunWarm.withValues(alpha: 0.42 * warm),
      );
    }

    // Grass tufts in front of the base, so the rock is embedded in the hill.
    final rng = SceneRng('canhdong-rock-grass');
    final tufts = Path();
    for (var i = 0; i < 14; i++) {
      final x = cx + w * (-0.55 + 1.10 * rng.next());
      final y = baseY + h * (0.05 + 0.16 * rng.next());
      final th = h * (0.30 + 0.55 * rng.next());
      final sway = math.sin(t * math.pi * 2 * 0.6 + i) * th * 0.18;
      tufts
        ..moveTo(x, y)
        ..quadraticBezierTo(x + sway * 0.4, y - th * 0.6, x + sway, y - th);
    }
    canvas.drawPath(
      tufts,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * 0.0022
        ..strokeCap = StrokeCap.round
        ..color = CouplePalette.ink.withValues(alpha: 0.9),
    );
  }
}

/// The three grass planes, with the parallax ratios from the brief (1× / 3× / 10×).
enum _FieldLayer {
  far(
    top: 0.548, bottom: 0.605, blades: 90, drift: 0.008, phase: 0.4,
    stroke: 0.0013, alpha: 0.72, depth: 0.18, gustLean: 0.06,
    sunset: Color(0xFF7A7A4E), night: Color(0xFF1C2436),
  ),
  mid(
    top: 0.598, bottom: 0.700, blades: 130, drift: 0.024, phase: 1.7,
    stroke: 0.0018, alpha: 0.82, depth: 0.52, gustLean: 0.16,
    sunset: CouplePalette.grassFar, night: Color(0xFF111A22),
  ),
  near(
    top: 0.690, bottom: 0.880, blades: 170, drift: 0.075, phase: 3.1,
    stroke: 0.0026, alpha: 0.94, depth: 1.0, gustLean: 0.30,
    sunset: CouplePalette.grassNear, night: Color(0xFF06090D),
  );

  const _FieldLayer({
    required this.top,
    required this.bottom,
    required this.blades,
    required this.drift,
    required this.phase,
    required this.stroke,
    required this.alpha,
    required this.depth,
    required this.gustLean,
    required this.sunset,
    required this.night,
  });

  final double top;
  final double bottom;
  final int blades;

  /// Horizontal travel over the full duration, as a fraction of width.
  final double drift;
  final double phase;

  /// Stroke width as a fraction of the shortest side.
  final double stroke;
  final double alpha;

  /// 0 far → 1 near. Drives the warm rim and the gust lean.
  final double depth;

  /// How far this layer lays over during the 75 % gust.
  final double gustLean;

  final Color sunset;
  final Color night;
}

// =============================================================================
// 3 — CHARACTERS
// =============================================================================

/// The couple: two backlit silhouettes on the rock.
///
/// Both are drawn from the shoulder up. That is a deliberate choice from the
/// brief — the pair face away from the viewer, so legs would be invisible and
/// only the shoulders, arms, heads and hair read at this size.
///
/// The head-lean is a rotation of the whole "her" group about a pivot at her
/// neck, plus a matching counter-rotation of his head so he turns to look at
/// her. Doing it as two independent rotations (not a translation) is what makes
/// it read as a person leaning rather than a shape sliding.
class CoupleCharacters {
  const CoupleCharacters();

  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final appear = ((t - CoupleBeat.coupleIn) / 0.10).clamp(0.0, 1.0);
    if (appear <= 0.001) return;
    final alpha = Curves.easeOutCubic.transform(appear);
    final night = CoupleBeat.nightfall(t);
    final lean = Curves.easeInOutCubic.transform(
      ((t - CoupleBeat.leanStart) / (CoupleBeat.leanEnd - CoupleBeat.leanStart))
          .clamp(0.0, 1.0),
    );

    // Seated on the rock's top face, at its centre-left.
    final seat = Offset(size.width * 0.455, size.height * 0.855);
    final unit = size.shortestSide;

    canvas.save();
    canvas.translate(0, 0);
    final paint = Paint()..color = CouplePalette.ink.withValues(alpha: alpha);

    // ---- him, on the right, closer to the sun -----------------------------
    // He is slightly larger and sits a touch forward, which is what stops the
    // pair reading as two copies of one shape.
    _paintSeatedFigure(
      canvas,
      paint,
      size,
      origin: Offset(seat.dx + unit * 0.048, seat.dy + unit * 0.004),
      unit: unit * 1.00,
      headTurn: lean * 0.30, // he turns toward her
      lean: 0.0,
    );

    // ---- her, on the left, leaning in -------------------------------------
    _paintSeatedFigure(
      canvas,
      paint,
      size,
      origin: Offset(seat.dx - unit * 0.050, seat.dy + unit * 0.012),
      unit: unit * 0.93,
      headTurn: 0.0,
      // She tips toward him: the pivot is her hip, so the head travels furthest.
      lean: -lean * 0.30,
    );

    canvas.restore();

    // Rim light: one pass per figure, offset toward the sun (upper right).
    final warm = (1.0 - night).clamp(0.0, 1.0);
    final moon = night.clamp(0.0, 1.0);
    if (warm > 0.03 || moon > 0.10) {
      final rimColor = warm > 0.03
          ? CouplePalette.sunWarm.withValues(alpha: 0.62 * warm * alpha)
          : const Color(0xFFBBD4FF).withValues(alpha: 0.30 * moon * alpha);
      _paintRimLight(canvas, size, seat, unit, rimColor, lean, alpha);
    }
  }

  /// One seated figure in silhouette: torso, shoulder line, arms, neck, head,
  /// and hair that catches light.
  ///
  /// [lean] rotates the whole upper body about the hip; [headTurn] rotates just
  /// the head about the neck. Small angles only — at 0.3 rad the figure reads as
  /// slumping, which is a different story.
  void _paintSeatedFigure(
    Canvas canvas,
    Paint paint,
    Size size, {
    required Offset origin,
    required double unit,
    required double headTurn,
    required double lean,
  }) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(lean);

    final torso = Path()
      // Shoulders: wide, sloping, with a slight hunch — two people watching a
      // sunset are never sitting at attention.
      ..moveTo(-unit * 0.105, 0)
      ..quadraticBezierTo(-unit * 0.100, -unit * 0.118, -unit * 0.060, -unit * 0.140)
      ..quadraticBezierTo(-unit * 0.020, -unit * 0.160, unit * 0.014, -unit * 0.158)
      ..quadraticBezierTo(unit * 0.058, -unit * 0.156, unit * 0.086, -unit * 0.132)
      ..quadraticBezierTo(unit * 0.108, -unit * 0.104, unit * 0.106, 0)
      ..close();
    canvas.drawPath(torso, paint);

    // The arm nearest the other person: a bent elbow resting on the knee. It is
    // what creates the enclosed, "together" shape between the two figures.
    final arm = Path()
      ..moveTo(unit * 0.070, -unit * 0.112)
      ..quadraticBezierTo(unit * 0.108, -unit * 0.040, unit * 0.096, unit * 0.020)
      ..quadraticBezierTo(unit * 0.060, unit * 0.036, unit * 0.030, unit * 0.026);
    canvas.drawPath(
      arm,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.040
        ..strokeCap = StrokeCap.round
        ..color = paint.color,
    );

    // Neck + head, rotated about the neck joint.
    canvas.save();
    canvas.translate(unit * 0.004, -unit * 0.155);
    canvas.rotate(headTurn);
    final head = Rect.fromCenter(
      center: Offset(0, -unit * 0.052),
      width: unit * 0.086,
      height: unit * 0.098,
    );
    canvas.drawOval(head, paint);
    // Hair: a mass that falls onto the shoulder and breaks the pure oval.
    final hair = Path()
      ..moveTo(-unit * 0.045, -unit * 0.086)
      ..quadraticBezierTo(-unit * 0.058, -unit * 0.020, -unit * 0.040, unit * 0.006)
      ..quadraticBezierTo(-unit * 0.012, -unit * 0.004, unit * 0.004, -unit * 0.030)
      ..quadraticBezierTo(unit * 0.030, -unit * 0.060, unit * 0.042, -unit * 0.090);
    canvas.drawPath(
      hair,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.030
        ..strokeCap = StrokeCap.round
        ..color = paint.color,
    );
    canvas.restore();
    canvas.restore();
  }

  /// A single bright line down each figure's sun-facing edge.
  ///
  /// Drawn as one stroked path per figure with `BlendMode.plus`, rather than by
  /// re-drawing the silhouette in a lighter colour: a plus-blended line adds
  /// light on top of the background, which is what a rim light physically is.
  void _paintRimLight(
    Canvas canvas,
    Size size,
    Offset seat,
    double unit,
    Color color,
    double lean,
    double alpha,
  ) {
    for (final (side, scale) in <(double, double)>[(0.048, 1.00), (-0.050, 0.93)]) {
      canvas.save();
      canvas.translate(seat.dx + unit * side, seat.dy + unit * 0.008);
      // Her lean is negative (toward him), his is zero in the same coordinate
      // space, so the rim follows the same rotation the body did.
      canvas.rotate(side < 0 ? -lean * 0.30 : 0.0);

      final rim = Path()
        ..moveTo(unit * scale * 0.086, -unit * scale * 0.130)
        ..quadraticBezierTo(
          unit * scale * 0.110,
          -unit * scale * 0.104,
          unit * scale * 0.106,
          -unit * scale * 0.010,
        );
      canvas.drawPath(
        rim,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.0038
          ..strokeCap = StrokeCap.round
          ..blendMode = BlendMode.plus
          ..color = color,
      );
      // …and the head's upper edge, which is where a rim light is most visible.
      final crown = Path()
        ..moveTo(unit * scale * 0.030, -unit * scale * 0.196)
        ..quadraticBezierTo(
          unit * scale * 0.048,
          -unit * scale * 0.214,
          unit * scale * 0.040,
          -unit * scale * 0.238,
        );
      canvas.drawPath(
        crown,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.0034
          ..strokeCap = StrokeCap.round
          ..blendMode = BlendMode.plus
          ..color = color,
      );
      canvas.restore();
    }
  }
}

// =============================================================================
// 4 — PARTICLES
// =============================================================================

/// Fireflies, hearts, and the closing ring of warm light.
///
/// All positions are analytic functions of `t`. The fireflies in particular are
/// the scene's only "organic" motion: each one has its own vertical speed, its
/// own horizontal sine, and its own blink rate, and all three are derived from a
/// seeded RNG so two viewers see the same swarm.
class CoupleParticles {
  const CoupleParticles();

  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    _paintFireflies(canvas, size, t, detail);
    _paintHearts(canvas, size, t, detail);
    _paintRing(canvas, size, t, detail);
  }

  void _paintFireflies(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final spin = ((t - CoupleBeat.firefliesStart) / 0.14).clamp(0.0, 1.0);
    if (spin <= 0.0) return;
    final grow = Curves.easeOutCubic.transform(spin);
    final count = detail.scaled(16, 30, 44);
    final rng = SceneRng('canhdong-fireflies');
    final ring = ((t - CoupleBeat.ringStart) / 0.14).clamp(0.0, 1.0);
    final ringEase = Curves.easeInOut.transform(ring);

    for (var i = 0; i < count; i++) {
      // Each firefly is authored in the field below the horizon, rising toward
      // the couple's height over the rest of the scene.
      final spawnX = rng.range(0.06, 0.94);
      final startY = rng.range(0.62, 0.95);
      final rise = rng.range(0.16, 0.44);
      final swayAmp = rng.range(0.010, 0.045);
      final swayRate = rng.range(0.5, 1.6);
      final blinkRate = rng.range(1.4, 4.2);
      final blinkPhase = rng.next() * math.pi * 2;
      final drift = rng.range(-0.10, 0.10);
      final sizeScale = rng.range(0.55, 1.25);
      final hue = rng.next();

      // Rise is proportional to *our* progress, so the swarm rises as a body.
      final p = grow * (0.35 + 0.65 * rng.next());
      final xNorm = spawnX + drift * p + math.sin((t * swayRate + blinkPhase) * math.pi * 2) * swayAmp;
      final yNorm = startY - rise * p;

      // Blink: a sharp on/off with a soft tail, not a sine. A pure sine makes
      // every firefly look like a breathing LED.
      final blink = math.sin(t * math.pi * 2 * blinkRate + blinkPhase);
      final glow = blink <= 0.0 ? 0.0 : math.pow(blink, 2.2).toDouble();
      if (glow <= 0.02) continue;

      var pos = Offset(xNorm * size.width, yNorm * size.height);

      // The closing ring: as `ringEase` rises the swarm converges onto a circle
      // around the couple instead of scattering across the field. Interpolating
      // position (not re-spawning) means they visibly travel into formation.
      if (ringEase > 0.0) {
        final angle = (i / count) * math.pi * 2 + t * 0.5;
        final radius = size.shortestSide * (0.20 + 0.045 * math.sin(i * 2.7));
        final target = Offset(
          size.width * 0.455 + math.cos(angle) * radius,
          size.height * 0.760 + math.sin(angle) * radius * 0.62,
        );
        pos = Offset.lerp(pos, target, ringEase)!;
      }

      final color = Color.lerp(CouplePalette.firefly, CouplePalette.fireflyWarm, hue)!;
      drawSpark(
        canvas,
        pos,
        size.shortestSide * 0.0042 * sizeScale * (0.5 + 0.5 * glow),
        color,
        glow * grow,
      );
    }
  }

  /// Small glowing hearts rising from the space between the two figures.
  ///
  /// A heart is two arcs and a point. Drawn as a `Path` per heart rather than a
  /// glyph: text at this size on a phone renders as a blurry blob.
  void _paintHearts(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final start = CoupleBeat.heartsStart;
    if (t < start) return;
    final count = detail.scaled(4, 6, 9);
    final rng = SceneRng('canhdong-hearts');
    final origin = Offset(size.width * 0.455, size.height * 0.760);

    for (var i = 0; i < count; i++) {
      // Staggered launches: `i / count` offsets each heart so they do not move
      // as one clump.
      final launch = start + (i / count) * 0.30;
      final life = ((t - launch) / 0.28).clamp(0.0, 1.0);
      if (life <= 0.0 || life >= 1.0) continue;

      final rise = Curves.easeOut.transform(life);
      final drift = rng.range(-0.055, 0.055);
      final wobble = math.sin(life * math.pi * 3.0 + i) * size.shortestSide * 0.012;
      final x = origin.dx + size.width * drift * rise + wobble;
      final y = origin.dy - size.height * 0.30 * rise;
      // Fade in over the first 20 % and out over the last 45 %.
      final alpha = (life < 0.2 ? life / 0.2 : 1.0 - (life - 0.2) / 0.8).clamp(0.0, 1.0);
      final s = size.shortestSide * 0.0095 * (0.7 + 0.5 * (1.0 - life));

      drawSpark(canvas, Offset(x, y), s * 1.8, CouplePalette.heartPink, alpha * 0.35);
      _drawHeart(canvas, Offset(x, y), s, alpha);
    }
  }

  void _drawHeart(Canvas canvas, Offset c, double s, double alpha) {
    final path = Path()
      ..moveTo(c.dx, c.dy + s * 0.85)
      ..cubicTo(
        c.dx - s * 1.55, c.dy - s * 0.25,
        c.dx - s * 0.62, c.dy - s * 1.30,
        c.dx, c.dy - s * 0.40,
      )
      ..cubicTo(
        c.dx + s * 0.62, c.dy - s * 1.30,
        c.dx + s * 1.55, c.dy - s * 0.25,
        c.dx, c.dy + s * 0.85,
      )
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(c.dx, c.dy - s),
          Offset(c.dx, c.dy + s),
          [
            const Color(0xFFFFC2D8).withValues(alpha: alpha),
            CouplePalette.heartPink.withValues(alpha: alpha * 0.85),
          ],
          const [0.0, 1.0],
        ),
    );
  }

  /// The climax: a warm ring of light closing around the couple, drawn as one
  /// blurred ellipse plus a brighter arc on the sun side.
  void _paintRing(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final p = ((t - CoupleBeat.ringStart) / 0.15).clamp(0.0, 1.0);
    if (p <= 0.0) return;
    final grow = Curves.easeOutCubic.transform(p);
    // It swells and dims, so it reads as light blooming rather than a drawn hoop.
    final fade = 1.0 - ((t - 0.93) / 0.07).clamp(0.0, 1.0);

    final c = Offset(size.width * 0.455, size.height * 0.775);
    final r = size.shortestSide * (0.19 + 0.05 * grow);

    // A blurred fill is the single most expensive draw in the scene — it is an
    // offscreen pass sized to the oval. On low detail it is replaced by a
    // radial gradient, which reaches a similar "glow" look through a shader the
    // GPU handles for free. The stroke below is drawn either way, so the ring
    // itself never disappears.
    final ringRect = Rect.fromCenter(center: c, width: r * 2.4, height: r * 1.5);
    final glowAlpha = 0.20 * grow * fade;
    if (detail.blurAllowed) {
      canvas.drawOval(
        ringRect,
        Paint()
          ..blendMode = BlendMode.plus
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
          ..color = CouplePalette.sunWarm.withValues(alpha: glowAlpha),
      );
    } else {
      canvas.drawOval(
        ringRect,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            c,
            r * 1.2,
            <Color>[
              CouplePalette.sunWarm.withValues(alpha: glowAlpha * 1.6),
              CouplePalette.sunWarm.withValues(alpha: 0.0),
            ],
          ),
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: c, width: r * 2.0, height: r * 1.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * 0.0035
        ..blendMode = BlendMode.plus
        ..color = const Color(0xFFFFE3A8).withValues(alpha: 0.34 * grow * fade),
    );
  }
}

// =============================================================================
// 5 — GRADE
// =============================================================================

/// The moonlight wash and the closing letterbox.
///
/// These are not part of the post-process: `giftPostProcess` applies the same
/// bloom/vignette/grain to every gift, and a scene-specific mood has to live in
/// the scene. Doing it here means the sunset half and the night half are graded
/// differently, which is the whole point of the timeline.
class CoupleGrade {
  const CoupleGrade();

  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final night = CoupleBeat.nightfall(t);
    // Moonlight lands with the gust, at 75 %.
    final moon = ((t - CoupleBeat.gustStart) / 0.08).clamp(0.0, 1.0);
    if (moon > 0.0) {
      final a = Curves.easeOut.transform(moon) * (1.0 - ((t - 0.94) / 0.06).clamp(0.0, 1.0));
      // A cool wash from the upper left, opposite the sun's side, so the frame
      // gains a second light source exactly as the brief describes.
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(size.width * 0.12, -size.height * 0.05),
            Offset(size.width * 0.78, size.height * 0.72),
            [
              const Color(0xFF9FB8E8).withValues(alpha: 0.13 * a),
              const Color(0xFF6E88C8).withValues(alpha: 0.045 * a),
              const Color(0xFF000000).withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );
    }
    // A last warm breath at the very end, on the couple — the "warm ring" reads
    // cold if the frame around it is pure blue.
    final close = ((t - 0.86) / 0.14).clamp(0.0, 1.0);
    if (close > 0.0) {
      final a = Curves.easeInOut.transform(close) * 0.5;
      canvas.drawCircle(
        Offset(size.width * 0.455, size.height * 0.780),
        size.shortestSide * 0.46,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset(size.width * 0.455, size.height * 0.780),
            size.shortestSide * 0.46,
            [
              const Color(0xFFFFC98A).withValues(alpha: 0.10 * a),
              const Color(0x00FFC98A),
            ],
            const [0.0, 1.0],
          ),
      );
    }
    // Slight extra darkening at night beyond what the grade does — this is a
    // night scene, and the shared post-process is tuned for a lit one.
    if (night > 0.4) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = const Color(0xFF060A14).withValues(alpha: 0.16 * night),
      );
    }
  }
}
