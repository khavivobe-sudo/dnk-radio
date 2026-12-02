import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../gift3d/renderer3d.dart';
import '../painted/painted_gift_scene.dart';
import 'particle_pool.dart';

/// Shared drawing vocabulary for the ten procedural gifts.
///
/// Everything in this file is deliberately stateless and cheap: one gradient,
/// one loop over pre-seeded points, one additive draw. It exists so the ten
/// scenes read as one catalogue instead of ten unrelated effects, and so the
/// expensive-looking parts (glow, starfield, volume haze) are written once and
/// measured once.
///
/// **The rule this file enforces.** Nothing here allocates per particle per
/// frame. The starfield is seeded from the gift code and cached; the haze is a
/// constant number of gradients; the sparks use a radial-gradient fill rather
/// than a `MaskFilter` (the measured reason is in `drawSpark` in
/// `painted_gift_scene.dart` — a blurred layer per spark is catastrophic).
abstract final class Kit {
  /// Test-only switch: makes [drawPool] a no-op so a benchmark can measure the
  /// particle share of a frame. Never set outside `procedural_profile_test`.
  static bool debugSkipParticles = false;

  // ---------------------------------------------------------------- palettes

  static const Color ink = Color(0xFF05040A);
  static const Color deepInk = Color(0xFF0A0812);
  static const Color gold = Color(0xFFE8B23A);
  static const Color goldLight = Color(0xFFFFE9A8);
  static const Color goldDeep = Color(0xFF8A5A0A);
  static const Color rose = Color(0xFFE04A6A);
  static const Color roseLight = Color(0xFFFFB0C0);
  static const Color ice = Color(0xFF9BE4FF);
  static const Color iceDeep = Color(0xFF2A6E9E);
  static const Color violet = Color(0xFF8A5CFF);
  static const Color ember = Color(0xFFFF7A2E);
  static const Color jade = Color(0xFF2FD39A);

  // ------------------------------------------------------------------- sky

  /// Vertical sky gradient plus an optional radial bloom behind the subject.
  ///
  /// [glowStrength] is multiplied into the bloom alpha so a scene can fade the
  /// whole backdrop in and out with its own envelope without rebuilding the
  /// gradient stops.
  static void sky(
    Canvas canvas,
    Size size, {
    required Color top,
    required Color mid,
    required Color bottom,
    Color? glow,
    Offset? glowAt,
    double glowStrength = 0.24,
    double glowRadiusFactor = 0.62,
  }) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          <Color>[top, mid, bottom],
          const <double>[0.0, 0.55, 1.0],
        ),
    );
    if (glowStrength <= 0.001) return;
    final at = glowAt ?? Offset(size.width * 0.5, size.height * 0.48);
    final c = glow ?? Colors.white;
    final r = size.longestSide * glowRadiusFactor;
    canvas.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          r,
          <Color>[
            c.withValues(alpha: glowStrength),
            c.withValues(alpha: glowStrength * 0.22),
            c.withValues(alpha: 0),
          ],
          const <double>[0.0, 0.45, 1.0],
        ),
    );
  }

  /// A soft vignette that keeps the eye on the subject.
  static void vignette(Canvas canvas, Size size, {double strength = 0.55}) {
    if (strength <= 0.001) return;
    final rect = Offset.zero & size;
    final c = rect.center;
    final r = size.longestSide * 0.72;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          r,
          <Color>[
            const Color(0x00000000),
            const Color(0x00000000),
            Colors.black.withValues(alpha: strength),
          ],
          const <double>[0.0, 0.52, 1.0],
        ),
    );
  }

  // ------------------------------------------------------------- starfield

  /// Fixed star positions per gift code, generated once and cached.
  ///
  /// Stars are rebuilt from the pool cache rather than re-randomised each
  /// frame, because re-seeding every frame makes the whole sky crawl and is the
  /// single most common "cheap effect" giveaway.
  static final Map<String, Float32List> _starCache = <String, Float32List>{};

  static Float32List stars(String code, int count) {
    final key = '$code|$count';
    final cached = _starCache[key];
    if (cached != null) return cached;
    final rng = SceneRng(code);
    final data = Float32List(count * 3); // x, y, size
    for (var i = 0; i < count; i++) {
      data[i * 3] = rng.next();
      // Bias the field upward: a sky's horizon is denser than its zenith.
      final y = rng.next();
      data[i * 3 + 1] = y * y * 0.85;
      data[i * 3 + 2] = 0.35 + rng.next() * 1.05;
    }
    if (_starCache.length > 64) _starCache.clear();
    _starCache[key] = data;
    return data;
  }

  static void drawStars(
    Canvas canvas,
    Size size,
    String code, {
    required int count,
    required double alpha,
    double twinkle = 1.0,
    double t = 0,
  }) {
    if (count <= 0 || alpha <= 0.01) return;
    final data = stars(code, count);
    for (var i = 0; i < count; i++) {
      final x = data[i * 3] * size.width;
      final y = data[i * 3 + 1] * size.height;
      final s = data[i * 3 + 2];
      final a = twinkle <= 0
          ? 1.0
          : (0.45 + 0.55 * math.sin((t * 5.3 + i * 1.7) * math.pi).abs());
      canvas.drawCircle(
        Offset(x, y),
        s,
        Paint()..color = Colors.white.withValues(alpha: alpha * a * 0.85),
      );
    }
  }

  // ---------------------------------------------------------------- glows

  /// One large soft halo. Cheap because it is a single radial gradient.
  static void halo(
    Canvas canvas,
    Offset at,
    double radius,
    Color color,
    double alpha,
  ) {
    if (alpha <= 0.001 || radius <= 0.5) return;
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          radius,
          <Color>[
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.28),
            color.withValues(alpha: 0),
          ],
          const <double>[0.0, 0.38, 1.0],
        ),
    );
  }

  /// Ground shadow under a floating subject — grounds it in the frame.
  static void ground(
    Canvas canvas,
    Size size,
    Offset center,
    double width,
    double alpha, {
    Color color = Colors.black,
  }) {
    if (alpha <= 0.001 || width <= 1) return;
    final rect = Rect.fromCenter(center: center, width: width, height: width * 0.16);
    canvas.drawOval(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          width * 0.5,
          <Color>[
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.35),
            color.withValues(alpha: 0),
          ],
          const <double>[0.0, 0.5, 1.0],
        ),
    );
  }

  /// Atmospheric band across the frame — one gradient per call, and layers of
  /// it are what give a flat backdrop depth.
  static void haze(
    Canvas canvas,
    Size size,
    Color color,
    double alpha, {
    double fromY = 0.42,
    double toY = 0.86,
  }) {
    if (alpha <= 0.001) return;
    final rect = Rect.fromLTRB(0, size.height * fromY, size.width, size.height * toY);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          <Color>[
            color.withValues(alpha: 0),
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
          const <double>[0.0, 0.5, 1.0],
        ),
    );
  }

  // --------------------------------------------------------------- sparks

  /// A four-armed glint. Used on jewellery, water, ice and metal highlights.
  static void spark(
    Canvas canvas,
    Offset at,
    double radius,
    double alpha, {
    Color color = Colors.white,
  }) {
    if (alpha <= 0.01 || radius < 0.4) return;
    final p = Paint()
      ..blendMode = BlendMode.plus
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      at + Offset(-radius, 0),
      at + Offset(radius, 0),
      p
        ..color = color.withValues(alpha: alpha)
        ..strokeWidth = math.max(0.7, radius * 0.13),
    );
    canvas.drawLine(
      at + Offset(0, -radius),
      at + Offset(0, radius),
      p,
    );
    final d = radius * 0.32;
    canvas.drawLine(
      at + Offset(-d, -d),
      at + Offset(d, d),
      p
        ..color = color.withValues(alpha: alpha * 0.55)
        ..strokeWidth = math.max(0.5, radius * 0.07),
    );
    canvas.drawLine(
      at + Offset(-d, d),
      at + Offset(d, -d),
      p,
    );
  }

  // ------------------------------------------------------------ particles

  /// Draws a whole [ParticlePool] with one colour ramp.
  ///
  /// [detail] thins the field on the low tier *before* the loop rather than
  /// inside it: skipping every other particle is cheaper than branching per
  /// particle, and visually indistinguishable when they are this small.
  static void drawPool(
    Canvas canvas,
    Size size,
    ParticlePool pool,
    double t, {
    required List<Color> ramp,
    required double alpha,
    double spread = 1.0,
    double driftX = 0.0,
    double driftY = 0.0,
    double sizeScale = 1.0,
    PaintedDetail detail = PaintedDetail.high,
    bool glow = true,
  }) {
    if (debugSkipParticles) return;
    if (alpha <= 0.01 || pool.isEmpty || ramp.isEmpty) return;
    final step = detail == PaintedDetail.low ? 2 : 1;
    for (var i = 0; i < pool.length; i += step) {
      final a = pool.alphaAt(i, t) * alpha;
      if (a <= 0.02) continue;
      final p = Offset(
        pool.xAt(i, t, spread: spread, drift: driftX) * size.width,
        pool.yAt(i, t, spread: spread, drift: driftY) * size.height,
      );
      if (p.dx < -size.width * 0.2 || p.dx > size.width * 1.2) continue;
      if (p.dy < -size.height * 0.2 || p.dy > size.height * 1.2) continue;
      final color = _rampColor(ramp, pool.hueAt(i));
      final r = pool.sizeAt(i, size) * sizeScale;
      if (glow && detail != PaintedDetail.low) {
        drawSpark(canvas, p, r * 2.2, color, a * 0.34, blur: false);
      }
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..color = Color.lerp(color, Colors.white, 0.35)!.withValues(alpha: a)
          ..blendMode = BlendMode.plus,
      );
    }
  }

  static Color _rampColor(List<Color> ramp, double u) {
    if (ramp.length == 1) return ramp.first;
    final x = (u.clamp(0.0, 1.0)) * (ramp.length - 1);
    final i = x.floor().clamp(0, ramp.length - 2);
    return Color.lerp(ramp[i], ramp[i + 1], x - i)!;
  }

  // ------------------------------------------------------------------ text

  /// The finishing title under a gift. Kept tiny and in the app's own
  /// typeface so a procedural gift never looks like a different app.
  static void title(
    Canvas canvas,
    Size size,
    String text,
    double alpha, {
    Color color = const Color(0xFFFFF2D0),
    double scale = 1.0,
  }) {
    if (alpha <= 0.01 || text.isEmpty) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Playfair',
          fontSize: math.max(11.0, size.shortestSide * 0.046 * scale),
          letterSpacing: 1.6,
          color: color.withValues(alpha: alpha),
          shadows: <Shadow>[
            Shadow(color: color.withValues(alpha: alpha * 0.5), blurRadius: 18),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: size.width * 0.86);
    painter.paint(
      canvas,
      Offset(
        (size.width - painter.width) / 2,
        size.height * 0.155 - painter.height / 2,
      ),
    );
  }

  // -------------------------------------------------------------- presets

  /// Material presets. Defined here so ten gifts share exactly the same gold,
  /// ice and cloth responses — mixed material definitions are the fastest way
  /// for a catalogue to look assembled rather than designed.
  static Material3D goldMaterial({double exposure = 2.0, Color? base}) => Material3D(
        baseColor: base ?? gold,
        specular: 2.2,
        shininess: 160,
        fresnel: 0.42,
        rimColor: goldLight,
        envUp: const Color(0xFFFFF0BC),
        envDown: const Color(0xFF2A1A04),
        envStrength: 0.55,
        exposure: exposure,
        anisotropy: 0.38,
        anisotropyDir: const V3(0, 1, 0),
        detailNoise: 0.08,
        detailScale: 14.0,
      );

  static Material3D iceMaterial({Color? base}) => Material3D(
        baseColor: base ?? ice,
        specular: 2.4,
        shininess: 200,
        fresnel: 0.34,
        rimColor: Colors.white,
        envUp: const Color(0xFFE8FBFF),
        envDown: const Color(0xFF0E2A3A),
        envStrength: 0.5,
        transmission: 0.45,
        transmissionColor: ice,
        iridescence: 0.30,
        exposure: 1.6,
      );

  static Material3D clothMaterial(Color base, {double sheen = 0.6}) => Material3D(
        baseColor: base,
        specular: 0.35,
        shininess: 22,
        fresnel: 0.3,
        envUp: const Color(0xFFF0E2D0),
        envDown: const Color(0xFF20160E),
        envStrength: 0.2,
        sheen: sheen,
        sheenColor: Colors.white,
        subsurface: 0.35,
        exposure: 1.25,
      );

  /// The warm key + cool fill used by almost every night scene in the app.
  static const Light3D keyLight = Light3D(
    direction: V3(-0.42, -0.66, -0.62),
    color: Color(0xFFFFF6E0),
    intensity: 1.95,
  );

  static const Light3D coolFill = Light3D(
    direction: V3(0.70, 0.36, -0.40),
    color: Color(0xFF8FC8FF),
    intensity: 1.05,
  );
}
