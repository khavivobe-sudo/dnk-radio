import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Mưa sao băng — 249 💎 epic, 10 s.
///
/// Composition: a deep night sky (three-stop vertical gradient), a hand-placed
/// milky-way dust band, slow aurora ribbons behind it, then the meteors: each
/// one is a tapered streak with a bright head, an additive core and a fading
/// wake. Meteors launch on staggered schedules so the sky keeps moving for the
/// whole effect instead of dumping everything in the first second.
class MeteorShowerScene extends PaintedGiftScene {
  const MeteorShowerScene();

  @override
  String get code => 'saobang';

  @override
  String get name => 'Mưa sao băng';

  @override
  int get durationMs => 10000;

  @override
  int get drawBudget => 44;

  // ------------------------------------------------------------------ palette
  static const Color _skyTop = Color(0xFF05030F);
  static const Color _skyMid = Color(0xFF0B1030);
  static const Color _skyLow = Color(0xFF161B3C);
  static const Color _milky = Color(0xFF8E9BE8);
  static const Color _auroraA = Color(0xFF2FE0B0);
  static const Color _auroraB = Color(0xFF4A7BE8);
  static const Color _meteorCore = Color(0xFFFFFFFF);
  static const Color _meteorTrail = Color(0xFFCFE4FF);
  static const Color _meteorWarm = Color(0xFFFFE0A8);
  static const Color _star = Color(0xFFDDE6FF);

  /// Launch windows: (delay 0..1, travel duration 0..1, thickness, length).
  /// Fixed numbers (not random) so the rhythm of the shower can be tuned by
  /// hand — a random shower looks either empty or uniformly noisy.
  static const List<_MeteorSpec> _meteors = <_MeteorSpec>[
    _MeteorSpec(delay: 0.04, travel: 0.30, thickness: 2.6, length: 0.34, fromLeft: true),
    _MeteorSpec(delay: 0.15, travel: 0.26, thickness: 1.8, length: 0.24, fromLeft: true),
    _MeteorSpec(delay: 0.27, travel: 0.32, thickness: 3.2, length: 0.40, fromLeft: false),
    _MeteorSpec(delay: 0.36, travel: 0.22, thickness: 1.5, length: 0.20, fromLeft: true),
    _MeteorSpec(delay: 0.48, travel: 0.28, thickness: 2.4, length: 0.32, fromLeft: false),
    _MeteorSpec(delay: 0.56, travel: 0.20, thickness: 1.6, length: 0.22, fromLeft: true),
    _MeteorSpec(delay: 0.64, travel: 0.30, thickness: 3.6, length: 0.44, fromLeft: false),
    _MeteorSpec(delay: 0.72, travel: 0.24, thickness: 1.9, length: 0.26, fromLeft: true),
    _MeteorSpec(delay: 0.80, travel: 0.18, thickness: 1.4, length: 0.18, fromLeft: false),
    _MeteorSpec(delay: 0.86, travel: 0.22, thickness: 2.2, length: 0.30, fromLeft: true),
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

    _paintSky(canvas, size);
    _paintStars(canvas, size, t, detail, rng);
    _paintMilkyWay(canvas, size, detail, rng);
    _paintAurora(canvas, size, t, detail);
    _paintMeteors(canvas, size, t, detail);
    _paintVignette(canvas, size);

    canvas.restore();
  }

  // ------------------------------------------------------------------ 1. sky
  void _paintSky(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [_skyTop, _skyMid, _skyLow, Color(0xFF090B1C)],
          const [0.0, 0.42, 0.78, 1.0],
        ),
    );
  }

  // ---------------------------------------------------------------- 2. stars
  void _paintStars(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    final count = detail.scaled(70, 140, 220);
    for (var i = 0; i < count; i++) {
      final x = rng.next() * size.width;
      final y = rng.range(0.02, 0.82) * size.height;
      final r = rng.range(0.5, 1.9);
      final phase = rng.next();
      // Twinkle: most stars are steady, a few breathe.
      final twinkle = rng.next() < 0.22
          ? 0.45 + 0.55 * math.sin((t * 2.6 + phase) * math.pi * 2).abs()
          : 1.0;
      final alpha = rng.range(0.25, 0.95) * twinkle;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = _star.withValues(alpha: alpha),
      );
      // The brightest few get a glow, which is what sells "night sky".
      if (r > 1.55 && detail.blurAllowed) {
        canvas.drawCircle(
          Offset(x, y),
          r * 3.4,
          Paint()
            ..color = _star.withValues(alpha: alpha * 0.16)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
    }
  }

  // ------------------------------------------------------------- 3. milky way
  void _paintMilkyWay(
    Canvas canvas,
    Size size,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    // A tilted band of dust: instead of one shape, draw many soft dots clustered
    // around a diagonal centre line. That is cheap and reads as a galaxy.
    final count = detail.scaled(120, 240, 380);
    final start = Offset(-size.width * 0.15, size.height * 0.86);
    final end = Offset(size.width * 1.15, size.height * 0.02);
    final axis = end - start;
    final normal = Offset(-axis.dy, axis.dx) / axis.distance;

    for (var i = 0; i < count; i++) {
      final u = rng.next();
      // Gaussian-ish spread across the band.
      final spread = (rng.next() + rng.next() + rng.next() - 1.5) * size.width * 0.10;
      final p = start + axis * u + normal * spread;
      final r = rng.range(0.4, 1.7);
      final a = (1.0 - (spread.abs() / (size.width * 0.20))).clamp(0.0, 1.0);
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..color = _milky.withValues(alpha: 0.055 + 0.16 * a)
          ..blendMode = BlendMode.plus,
      );
    }
  }

  // ---------------------------------------------------------------- 4. aurora
  void _paintAurora(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final ribbons = detail.scaled(2, 3, 4);
    for (var layer = 0; layer < ribbons; layer++) {
      final depth = layer / math.max(1, ribbons - 1);
      final baseY = size.height * (0.16 + depth * 0.20);
      final amp = size.height * (0.055 + depth * 0.03);
      final sway = t * (0.7 + depth * 0.5);
      final path = Path();
      final steps = detail.scaled(16, 26, 34);

      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = u * size.width;
        final y = baseY +
            math.sin(u * 4.2 + sway + layer * 1.3) * amp +
            math.sin(u * 9.1 - sway * 1.4) * amp * 0.35;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      // Give the ribbon vertical thickness that fades downwards.
      final band = Path.from(path);
      for (var i = steps; i >= 0; i--) {
        final u = i / steps;
        final x = u * size.width;
        final y = baseY +
            math.sin(u * 4.2 + sway + layer * 1.3) * amp +
            math.sin(u * 9.1 - sway * 1.4) * amp * 0.35 +
            size.height * (0.13 + depth * 0.06);
        band.lineTo(x, y);
      }
      band.close();

      final colorA = Color.lerp(_auroraA, _auroraB, depth)!;
      canvas.drawPath(
        band,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, baseY - amp),
            Offset(0, baseY + size.height * 0.22),
            [
              colorA.withValues(alpha: 0.20 - depth * 0.05),
              _auroraB.withValues(alpha: 0.07),
              Colors.transparent,
            ],
            const [0.0, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus
          ..maskFilter = detail.blurAllowed
              ? const MaskFilter.blur(BlurStyle.normal, 8)
              : null,
      );
    }
  }

  // --------------------------------------------------------------- 5. meteors
  void _paintMeteors(Canvas canvas, Size size, double t, PaintedDetail detail) {
    for (final m in _meteors) {
      // Progress of this meteor: starts at its delay, runs for `travel`.
      final p = (t - m.delay) / m.travel;
      if (p <= 0 || p >= 1) continue;

      // Ease-in so the meteor accelerates like a falling rock.
      final e = p * p * (0.6 + 0.4 * p);

      // Travel diagonally: top-left → bottom-right (or mirrored).
      final sx = m.fromLeft ? -0.20 : 1.20;
      final ex = m.fromLeft ? 1.10 : -0.10;
      final sy = 0.02;
      final ey = 0.62;

      final headX = (sx + (ex - sx) * e) * size.width;
      final headY = (sy + (ey - sy) * e) * size.height;
      final head = Offset(headX, headY);

      // Direction of travel, used for the tail.
      final dirX = (ex - sx) * size.width;
      final dirY = (ey - sy) * size.height;
      final dirLen = math.sqrt(dirX * dirX + dirY * dirY);
      final dir = Offset(dirX / dirLen, dirY / dirLen);

      // Tail length: grows as the meteor falls, then shrinks near the end.
      final grow = math.min(1.0, p * 3.0);
      final shrink = p > 0.72 ? (1.0 - p) / 0.28 : 1.0;
      final tailLen = size.width * m.length * grow * shrink;
      if (tailLen <= 1) continue;

      final opacity = (shrink * PaintedGiftScene.opacity(t)).clamp(0.0, 1.0);

      // The tail is a tapered triangle from head to a point behind it.
      final tailTip = head - dir * tailLen;
      final perp = Offset(-dir.dy, dir.dx) * (m.thickness * grow);
      final tail = Path()
        ..moveTo(head.dx + perp.dx, head.dy + perp.dy)
        ..lineTo(tailTip.dx, tailTip.dy)
        ..lineTo(head.dx - perp.dx, head.dy - perp.dy)
        ..close();

      canvas.drawPath(
        tail,
        Paint()
          ..shader = ui.Gradient.linear(
            head,
            tailTip,
            [
              _meteorCore.withValues(alpha: 0.85 * opacity),
              _meteorTrail.withValues(alpha: 0.30 * opacity),
              _meteorTrail.withValues(alpha: 0.0),
            ],
            const [0.0, 0.35, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );

      // Additive halo around the head (radial gradient — up to 10 meteors per
      // frame, so a per-head blurred layer is too expensive).
      if (detail.blurAllowed) {
        final haloR = m.thickness * 5.0;
        canvas.drawCircle(
          head,
          haloR,
          Paint()
            ..shader = ui.Gradient.radial(
              head,
              haloR,
              [
                _meteorTrail.withValues(alpha: 0.30 * opacity),
                _meteorTrail.withValues(alpha: 0.08 * opacity),
                _meteorTrail.withValues(alpha: 0),
              ],
              const [0.0, 0.42, 1.0],
            )
            ..blendMode = BlendMode.plus,
        );
      }
      // Bright core.
      canvas.drawCircle(
        head,
        m.thickness * 1.25,
        Paint()..color = Colors.white.withValues(alpha: 0.95 * opacity),
      );
      // Warm fringe (meteors burn, so a hint of orange sells the heat).
      canvas.drawCircle(
        head,
        m.thickness * 2.1,
        Paint()
          ..color = _meteorWarm.withValues(alpha: 0.30 * opacity)
          ..blendMode = BlendMode.plus,
      );

      // Sparks shed along the tail.
      if (detail != PaintedDetail.low) {
        final sparks = detail.scaled(2, 4, 6);
        for (var s = 0; s < sparks; s++) {
          final u = (s + 1) / (sparks + 1);
          final sp = head - dir * tailLen * u;
          final jitter = Offset(
            math.sin((t * 40 + s * 3.1) + m.delay * 9) * tailLen * 0.03,
            math.cos((t * 33 + s * 2.3) + m.delay * 7) * tailLen * 0.03,
          );
          drawSpark(
            canvas,
            sp + jitter,
            m.thickness * 0.55,
            _meteorWarm,
            0.55 * opacity * (1 - u),
            blur: detail.blurAllowed,
          );
        }
      }
    }
  }

  // --------------------------------------------------------------- 6. vignette
  void _paintVignette(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.42),
          size.longestSide * 0.78,
          [Colors.transparent, _skyTop.withValues(alpha: 0.62)],
          const [0.55, 1.0],
        ),
    );
  }
}

class _MeteorSpec {
  const _MeteorSpec({
    required this.delay,
    required this.travel,
    required this.thickness,
    required this.length,
    required this.fromLeft,
  });

  final double delay;
  final double travel;
  final double thickness;
  final double length;
  final bool fromLeft;
}
