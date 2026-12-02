import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Mưa tuyết — 79 💎 rare, 7 s.
///
/// Composition: a cold indigo sky, three depth layers of drifting snow (far ones
/// small/blurred/slow, near ones large/sharp/fast), a few fully drawn six-armed
/// snowflake crystals rotating as they fall, snow accumulating on a faint ridge
/// at the bottom, and a cold halo along the top edge.
///
/// Depth is the entire point: the three layers use different speeds *and*
/// different alphas, which the eye reads as distance. A single layer of dots
/// looks like a starfield.
class SnowfallScene extends PaintedGiftScene {
  const SnowfallScene();

  @override
  String get code => 'tuyet';

  @override
  String get name => 'Mưa tuyết';

  @override
  int get durationMs => 7000;

  @override
  int get drawBudget => 46;

  // ------------------------------------------------------------------ palette
  static const Color _skyTop = Color(0xFF0A1424);
  static const Color _skyMid = Color(0xFF16283F);
  static const Color _skyLow = Color(0xFF2A4560);
  static const Color _snow = Color(0xFFF2F8FF);
  static const Color _snowBlue = Color(0xFFB8D4EC);
  static const Color _ice = Color(0xFF7FB8D9);
  static const Color _ridge = Color(0xFF1B3148);

  /// Snow layers: (count at high detail, speed, radius, alpha, glow).
  ///
  /// The counts are deliberately high: a first pass used 70/44/22 and the result
  /// read as a starfield, not as snow — there simply were not enough flakes to
  /// fill the frame. Density is what communicates "storm"; the three layers still
  /// differ in speed and softness so depth survives.
  static const List<_SnowLayer> _layers = <_SnowLayer>[
    _SnowLayer(count: 150, speed: 0.22, radius: 0.0018, alpha: 0.32, blur: 2.4),
    _SnowLayer(count: 95, speed: 0.46, radius: 0.0034, alpha: 0.62, blur: 1.1),
    _SnowLayer(count: 46, speed: 0.82, radius: 0.0060, alpha: 0.95, blur: 0.0),
  ];

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final rng = SceneRng(code);
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(
      Offset.zero & size,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );

    _paintSky(canvas, size, t);
    _paintDistantRidge(canvas, size, t);
    _paintSnowLayers(canvas, size, t, detail, rng);
    _paintCrystals(canvas, size, t, detail, rng);
    _paintColdHalo(canvas, size, t);

    canvas.restore();
  }

  // ------------------------------------------------------------------ 1. sky
  void _paintSky(Canvas canvas, Size size, double t) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [_skyTop, _skyMid, _skyLow, Color(0xFF122132)],
          const [0.0, 0.40, 0.74, 1.0],
        ),
    );
    // A pale moon behind the cloud haze, drifting very slowly.
    final moon = Offset(size.width * 0.74, size.height * 0.14 + t * size.height * 0.008);
    canvas.drawCircle(
      moon,
      size.width * 0.16,
      PaintedPalette.radialGlow(
        [_snow.withValues(alpha: 0.20), _ice.withValues(alpha: 0.08), Colors.transparent],
        moon,
        size.width * 0.16,
        stops: const [0.0, 0.35, 1.0],
      ),
    );
    canvas.drawCircle(
      moon,
      size.width * 0.035,
      Paint()
        ..shader = ui.Gradient.radial(
          moon,
          size.width * 0.035,
          [_snow, _snowBlue.withValues(alpha: 0.9)],
        ),
    );
  }

  // ----------------------------------------------------------- 2. snow ridge
  void _paintDistantRidge(Canvas canvas, Size size, double t) {
    // A soft silhouette of a far hillside, barely visible through the snow.
    final path = Path()..moveTo(0, size.height * 0.86);
    final steps = 12;
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = u * size.width;
      final y = size.height * (0.86 -
          math.sin(u * 3.1 + 0.6) * 0.045 -
          math.sin(u * 7.4 + 1.7) * 0.018);
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.80),
          Offset(0, size.height),
          [
            _ridge.withValues(alpha: 0.55),
            const Color(0xFF0B1826).withValues(alpha: 0.9),
          ],
        ),
    );
    // Snow on the crest: a bright line that gets thicker over time (snow builds).
    final build = (t * 1.4).clamp(0.0, 1.0);
    final crest = Path()..moveTo(0, size.height * 0.86);
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = u * size.width;
      final y = size.height * (0.86 -
          math.sin(u * 3.1 + 0.6) * 0.045 -
          math.sin(u * 7.4 + 1.7) * 0.018);
      crest.lineTo(x, y);
    }
    canvas.drawPath(
      crest,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 + 3.0 * build
        ..strokeCap = StrokeCap.round
        ..color = _snowBlue.withValues(alpha: 0.30 + 0.30 * build)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
  }

  // --------------------------------------------------------- 3. snow layers
  void _paintSnowLayers(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    for (var li = 0; li < _layers.length; li++) {
      final layer = _layers[li];
      // Low detail keeps only the near layer: it is the one the eye reads as
      // "snow", and together with the ridge it already fills the frame.
      if (detail == PaintedDetail.low && li == 0) continue;

      final count = detail.scaled(layer.count ~/ 3, layer.count * 2 ~/ 3, layer.count);
      for (var i = 0; i < count; i++) {
        // Pre-computed deterministic flakes.
        final baseX = rng.next();
        final phase = rng.next();
        final sway = rng.range(0.004, 0.030) * (1 + li);
        final sizeJitter = rng.range(0.75, 1.35);

        // Falling: wrap around so the snow never runs out.
        final y = ((phase + t * layer.speed) % 1.0) * size.height;
        // Horizontal drift: snow does not fall straight.
        final x = (baseX * size.width +
                math.sin((t * (1.4 + li * 0.5) + phase) * math.pi * 2) * sway * size.width)
            .clamp(0.0, size.width);

        final r = layer.radius * size.width * sizeJitter;
        final center = Offset(x, y);
        // Depth haze without MaskFilter: a radial-gradient disc is one draw and
        // looks the same at flake sizes (a per-flake blur allocates an offscreen
        // layer per particle, which is the single most expensive thing a painter
        // can do — see `drawSpark`).
        if (layer.blur > 0 && detail.blurAllowed) {
          canvas.drawCircle(
            center,
            r * 2.6,
            Paint()
              ..shader = ui.Gradient.radial(
                center,
                r * 2.6,
                [
                  _snow.withValues(alpha: layer.alpha * 0.30),
                  _snow.withValues(alpha: layer.alpha * 0.08),
                  _snow.withValues(alpha: 0),
                ],
                const [0.0, 0.45, 1.0],
              ),
          );
        }
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..color = _snow.withValues(
              alpha: layer.alpha * (detail == PaintedDetail.low ? 0.9 : 1.0),
            ),
        );

        // The nearest layer gets a tiny sparkle cross on the biggest flakes.
        if (li == _layers.length - 1 && r > size.width * 0.005 && detail != PaintedDetail.low) {
          final p = Paint()
            ..color = Colors.white.withValues(alpha: 0.30)
            ..strokeWidth = 0.8;
          canvas.drawLine(Offset(x - r * 2.2, y), Offset(x + r * 2.2, y), p);
          canvas.drawLine(Offset(x, y - r * 2.2), Offset(x, y + r * 2.2), p);
        }
      }
    }
  }

  // ------------------------------------------------------------ 4. crystals
  void _paintCrystals(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    if (detail == PaintedDetail.low) return;
    final count = detail.scaled(0, 5, 9);

    for (var i = 0; i < count; i++) {
      // Crystals drift down more slowly than the snow and rotate.
      final baseX = rng.next();
      final phase = rng.next();
      final startY = rng.next();
      final radius = size.width * rng.range(0.020, 0.038);
      final spin = rng.range(-1.0, 1.0);

      final y = ((startY + t * 0.34) % 1.15 - 0.06) * size.height;
      final x = baseX * size.width +
          math.sin((t * 0.9 + phase) * math.pi * 2) * size.width * 0.03;
      final c = Offset(x, y);
      final angle = t * math.pi * 2 * spin + phase * math.pi * 2;
      // Fade in/out so crystals never pop at the screen edges.
      final edge = math.min(
        math.min(y / (size.height * 0.10), (size.height - y) / (size.height * 0.10)),
        1.0,
      ).clamp(0.0, 1.0);

      _drawCrystal(canvas, c, radius, angle, 0.72 * edge);
    }
  }

  /// A six-armed snowflake: 6 spokes, each with two side branches, plus a core.
  void _drawCrystal(
    Canvas canvas,
    Offset center,
    double radius,
    double rotation,
    double alpha,
  ) {
    if (alpha <= 0.01) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, radius * 0.075)
      ..strokeCap = StrokeCap.round
      ..color = _snow.withValues(alpha: alpha);

    for (var arm = 0; arm < 6; arm++) {
      final a = rotation + arm * (math.pi / 3);
      final dir = Offset(math.cos(a), math.sin(a));
      final tip = center + dir * radius;
      canvas.drawLine(center, tip, paint);

      // Side branches at 40 % and 65 % along the arm.
      for (final at in const [0.42, 0.66]) {
        final base = center + dir * radius * at;
        for (final side in const [-1.0, 1.0]) {
          final sa = a + side * (math.pi / 3.6);
          final sdir = Offset(math.cos(sa), math.sin(sa));
          canvas.drawLine(base, base + sdir * radius * (0.30 - at * 0.18), paint);
        }
      }
    }
    // Bright core so the crystal catches the light.
    canvas.drawCircle(
      center,
      radius * 0.13,
      Paint()..color = Colors.white.withValues(alpha: alpha * 0.9),
    );
  }

  // ------------------------------------------------------------ 5. cold halo
  void _paintColdHalo(Canvas canvas, Size size, double t) {
    // Icy breath from the top edge + a vignette at the bottom.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height * 0.28),
          [_ice.withValues(alpha: 0.16), Colors.transparent],
        ),
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.48),
          size.longestSide * 0.72,
          [Colors.transparent, const Color(0xFF050C15).withValues(alpha: 0.55)],
          const [0.58, 1.0],
        ),
    );
  }
}

class _SnowLayer {
  const _SnowLayer({
    required this.count,
    required this.speed,
    required this.radius,
    required this.alpha,
    required this.blur,
  });

  final int count;
  final double speed;
  final double radius;
  final double alpha;
  final double blur;
}
