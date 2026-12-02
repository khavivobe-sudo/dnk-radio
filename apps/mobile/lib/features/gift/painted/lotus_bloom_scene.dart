import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Hoa sen nở — 199 💎 epic, 9 s.
///
/// Composition: a still dark pond (vertical gradient + drifting ripple rings),
/// a broad lily pad behind the flower, the lotus itself opening petal by petal
/// in three depth rings, a golden stamen cup, then fireflies and a mirrored
/// reflection of the bloom on the water.
///
/// The petals are the whole trick: each petal is a cubic path whose control
/// points use the opening progress so the shape *unfurls* (narrow at t=0, wide
/// at t=1) instead of scaling up. A petal also rotates out from the flower
/// centre by an angle that depends on its ring, and the outer rings lag behind
/// the inner one — that lag is what reads as "nở" rather than "phóng to".
class LotusBloomScene extends PaintedGiftScene {
  const LotusBloomScene();

  @override
  String get code => 'hoasen';

  @override
  String get name => 'Hoa sen nở';

  @override
  int get durationMs => 9000;

  @override
  int get drawBudget => 48;

  // ------------------------------------------------------------------ palette
  static const Color _waterTop = Color(0xFF06121A);
  static const Color _waterBottom = Color(0xFF020609);
  static const Color _petalDeep = Color(0xFF9B1B4A);
  static const Color _petalMid = Color(0xFFE84A7F);
  static const Color _petalLight = Color(0xFFFFB3CD);
  static const Color _petalTip = Color(0xFFFFE3EE);
  static const Color _leaf = Color(0xFF14452F);
  static const Color _leafLight = Color(0xFF2F7A52);
  static const Color _stamen = Color(0xFFFFC94D);
  static const Color _stamenDeep = Color(0xFFE08A14);
  static const Color _firefly = Color(0xFFFFE9A0);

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

    _paintWater(canvas, size, t, detail, rng);
    _paintLilyPad(canvas, size, t);
    _paintStem(canvas, size, t);
    _paintReflection(canvas, size, t, detail);
    _paintLotus(canvas, size, t, detail);
    _paintFireflies(canvas, size, t, detail, rng);
    _paintMoonGlow(canvas, size, t);

    canvas.restore();
  }

  // ---------------------------------------------------------------- 1. water
  void _paintWater(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [_waterTop, Color(0xFF08131C), _waterBottom],
          const [0.0, 0.5, 1.0],
        ),
    );

    // A faint vertical light shaft from above, as if a lantern lights the pond.
    final shaft = Path()
      ..moveTo(size.width * 0.34, 0)
      ..lineTo(size.width * 0.66, 0)
      ..lineTo(size.width * 0.82, size.height)
      ..lineTo(size.width * 0.20, size.height)
      ..close();
    canvas.drawPath(
      shaft,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.5, 0),
          Offset(size.width * 0.5, size.height),
          [
            const Color(0xFF7FD9E8).withValues(alpha: 0.055),
            Colors.transparent,
          ],
        ),
    );

    // Concentric ripples spreading from the flower — three rings, out of phase.
    final rings = detail.scaled(3, 5, 7);
    final center = Offset(size.width * 0.5, size.height * 0.72);
    for (var i = 0; i < rings; i++) {
      final progress = ((t * 0.9 + i / rings) % 1.0);
      final radius = size.width * (0.10 + progress * 0.62);
      final alpha = (1.0 - progress) * 0.16;
      if (alpha <= 0.005) continue;
      canvas.drawOval(
        Rect.fromCenter(center: center, width: radius * 2.1, height: radius * 0.52),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = const Color(0xFF9FE8F5).withValues(alpha: alpha),
      );
    }

    // Sparse glints on the surface.
    final glints = detail.scaled(10, 18, 28);
    for (var i = 0; i < glints; i++) {
      final x = rng.next() * size.width;
      final y = size.height * rng.range(0.58, 1.0);
      final phase = rng.next();
      final flicker = math.sin((t * 2.2 + phase) * math.pi * 2);
      if (flicker <= 0) continue;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: size.width * 0.045 * flicker,
          height: 1.6,
        ),
        Paint()..color = const Color(0xFFBFEFFF).withValues(alpha: 0.16 * flicker),
      );
    }
  }

  // ------------------------------------------------------------ 2. lily pad
  void _paintLilyPad(Canvas canvas, Size size, double t) {
    final center = Offset(size.width * 0.5, size.height * 0.745);
    final radius = size.width * 0.215;
    final bob = math.sin(t * math.pi * 2) * size.height * 0.004;
    final c = center + Offset(0, bob);

    // The pad: a circle with a wedge notch, so it reads as a lily pad.
    final pad = Path();
    final notch = math.pi * 0.30;
    pad
      ..moveTo(c.dx, c.dy)
      ..arcTo(
        Rect.fromCenter(center: c, width: radius * 2, height: radius * 0.78),
        notch,
        math.pi * 2 - notch * 2,
        false,
      )
      ..close();

    canvas.drawPath(
      pad,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          radius,
          const [_leafLight, _leaf, Color(0xFF0A2A1C)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Veins radiating from the notch.
    final veins = 9;
    for (var i = 0; i <= veins; i++) {
      final a = notch + (math.pi * 2 - notch * 2) * (i / veins);
      canvas.drawLine(
        c,
        c + Offset(math.cos(a) * radius * 0.94, math.sin(a) * radius * 0.94 * 0.39),
        Paint()
          ..strokeWidth = 1.0
          ..color = _leafLight.withValues(alpha: 0.35),
      );
    }
    // Rim light on the pad's front edge.
    canvas.drawArc(
      Rect.fromCenter(center: c, width: radius * 2, height: radius * 0.78),
      notch + math.pi * 0.15,
      math.pi * 1.1,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xFF6FD9A8).withValues(alpha: 0.30)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
  }

  // ---------------------------------------------------------------- 3. stem
  void _paintStem(Canvas canvas, Size size, double t) {
    final top = Offset(size.width * 0.5, size.height * 0.50);
    final bottom = Offset(size.width * 0.5, size.height * 0.76);
    final sway = math.sin(t * math.pi * 2 + 0.6) * size.width * 0.006;
    final stem = Path()
      ..moveTo(bottom.dx + sway, bottom.dy)
      ..cubicTo(
        bottom.dx + sway * 1.4, bottom.dy - (bottom.dy - top.dy) * 0.4,
        top.dx - sway * 1.2, top.dy + (bottom.dy - top.dy) * 0.4,
        top.dx, top.dy,
      );
    canvas.drawPath(
      stem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.013
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          bottom,
          top,
          const [Color(0xFF0C3323), _leaf, _leafLight],
          const [0.0, 0.6, 1.0],
        ),
    );
  }

  // ------------------------------------------------------- 4. water reflection
  void _paintReflection(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (!detail.blurAllowed) return;
    // A cheap, convincing reflection: an upside-down blurred ellipse of the
    // petal colours under the flower, fading out quickly.
    final center = Offset(size.width * 0.5, size.height * 0.80);
    final open = Curves.easeOutCubic.transform((t / 0.42).clamp(0.0, 1.0));
    final width = size.width * (0.10 + 0.13 * open);
    canvas.saveLayer(
      Rect.fromLTWH(0, center.dy - 20, size.width, size.height * 0.22),
      Paint()..color = Colors.white.withValues(alpha: 0.5),
    );
    canvas.drawOval(
      Rect.fromCenter(center: center, width: width * 2, height: width * 0.85),
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          width,
          [
            _petalMid.withValues(alpha: 0.30 * PaintedGiftScene.exit(t).clamp(0.4, 1.0)),
            _petalDeep.withValues(alpha: 0.12),
            Colors.transparent,
          ],
          const [0.0, 0.5, 1.0],
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.restore();
  }

  // ---------------------------------------------------------------- 5. lotus
  void _paintLotus(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final center = Offset(size.width * 0.5, size.height * 0.665);
    // Opening progress: the flower unfurls over the first 45 % of the effect
    // and keeps a slow breathing motion afterwards.
    final open = Curves.easeOutBack.transform((t / 0.45).clamp(0.0, 1.0));
    final breathe = 1.0 + math.sin(t * math.pi * 2.4) * 0.018;

    // ---- outer ring: 8 big petals, the ones that open first
    final outerCount = detail.scaled(6, 8, 10);
    for (var i = 0; i < outerCount; i++) {
      final angle = -math.pi / 2 + (i / outerCount) * math.pi * 2;
      // Outer ring lags: it only starts opening after 20 %.
      final ringOpen = ((open - 0.18) / 0.82).clamp(0.0, 1.0);
      _drawPetal(
        canvas,
        center,
        angle,
        ringOpen,
        size.width * 0.165 * breathe,
        size.width * 0.070,
        // Outer petals lean far out.
        lean: 1.05,
        deep: _petalDeep,
        mid: _petalMid,
        light: _petalLight,
      );
    }

    // ---- mid ring: 6 petals, slightly smaller, more upright
    final midCount = detail.scaled(4, 6, 7);
    for (var i = 0; i < midCount; i++) {
      final angle = -math.pi / 2 + (i / midCount) * math.pi * 2 + math.pi / midCount;
      final ringOpen = ((open - 0.34) / 0.66).clamp(0.0, 1.0);
      _drawPetal(
        canvas,
        center,
        angle,
        ringOpen,
        size.width * 0.125 * breathe,
        size.width * 0.056,
        lean: 0.72,
        deep: _petalDeep,
        mid: _petalLight,
        light: _petalTip,
      );
    }

    // ---- inner ring: 4 petals, nearly vertical, opening last
    final innerCount = detail.scaled(3, 4, 4);
    for (var i = 0; i < innerCount; i++) {
      final angle = -math.pi / 2 + (i / innerCount) * math.pi * 2;
      final ringOpen = ((open - 0.55) / 0.45).clamp(0.0, 1.0);
      _drawPetal(
        canvas,
        center,
        angle,
        ringOpen,
        size.width * 0.086 * breathe,
        size.width * 0.040,
        lean: 0.38,
        deep: _petalMid,
        mid: _petalLight,
        light: _petalTip,
      );
    }

    // ---- stamen cup: golden disc with anthers
    final cupR = size.width * 0.042 * (0.35 + 0.65 * open);
    if (cupR > 1) {
      canvas.drawCircle(
        center,
        cupR * 2.4,
        PaintedPalette.radialGlow(
          [_stamen.withValues(alpha: 0.45), Colors.transparent],
          center,
          cupR * 2.4,
        ),
      );
      canvas.drawCircle(
        center,
        cupR,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            cupR,
            const [_stamen, _stamenDeep, Color(0xFF9A5A06)],
            const [0.0, 0.6, 1.0],
          ),
      );
      final anthers = detail.scaled(7, 11, 15);
      for (var i = 0; i < anthers; i++) {
        final a = (i / anthers) * math.pi * 2 + t * 0.8;
        final rr = cupR * (0.75 + 0.35 * math.sin(i * 2.3));
        canvas.drawCircle(
          center + Offset(math.cos(a) * rr, math.sin(a) * rr * 0.85),
          cupR * 0.11,
          Paint()..color = const Color(0xFFFFF3C4),
        );
      }
    }
  }

  /// Draws one petal as a curved leaf shape originating at [origin].
  ///
  /// [openness] 0 → a thin closed sliver, 1 → a fully spread petal. The width of
  /// the path interpolates with openness, which is what makes it "bloom".
  void _drawPetal(
    Canvas canvas,
    Offset origin,
    double angle,
    double openness,
    double length,
    double halfWidth, {
    required double lean,
    required Color deep,
    required Color mid,
    required Color light,
  }) {
    if (openness <= 0.001) return;
    // Closed petals point straight up; open ones fan out by `lean`.
    final baseAngle = -math.pi / 2;
    final a = baseAngle + (angle - baseAngle) * lean * openness;
    final dir = Offset(math.cos(a), math.sin(a));
    final normal = Offset(-dir.dy, dir.dx);

    final tip = origin + dir * length * (0.55 + 0.45 * openness);
    final w = halfWidth * (0.16 + 0.84 * openness);

    final path = Path()..moveTo(origin.dx, origin.dy);
    // Left edge: curves out to the widest point, then in to the tip.
    path.cubicTo(
      origin.dx + normal.dx * w + dir.dx * length * 0.30,
      origin.dy + normal.dy * w + dir.dy * length * 0.30,
      tip.dx + normal.dx * w * 0.72 - dir.dx * length * 0.10,
      tip.dy + normal.dy * w * 0.72 - dir.dy * length * 0.10,
      tip.dx,
      tip.dy,
    );
    // Right edge back down.
    path.cubicTo(
      tip.dx - normal.dx * w * 0.72 - dir.dx * length * 0.10,
      tip.dy - normal.dy * w * 0.72 - dir.dy * length * 0.10,
      origin.dx - normal.dx * w + dir.dx * length * 0.30,
      origin.dy - normal.dy * w + dir.dy * length * 0.30,
      origin.dx,
      origin.dy,
    );
    path.close();

    // Petal colour: darker at the base, near-white at the tip — the gradient
    // runs along the petal axis, not the screen axis, so every petal looks lit
    // from the centre.
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          origin,
          tip,
          [deep, mid, light],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Soft highlight down the middle of the petal.
    canvas.drawPath(
      Path()
        ..moveTo(origin.dx, origin.dy)
        ..quadraticBezierTo(
          origin.dx + dir.dx * length * 0.45,
          origin.dy + dir.dy * length * 0.45,
          tip.dx,
          tip.dy,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, w * 0.22)
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.20),
    );

    // Subtle outline so petals stay separated against each other.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = deep.withValues(alpha: 0.55),
    );
  }

  // ------------------------------------------------------------ 6. fireflies
  void _paintFireflies(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    final count = detail.scaled(10, 20, 32);
    for (var i = 0; i < count; i++) {
      final mote = Mote(
        baseX: rng.next(),
        baseY: rng.next(),
        speed: -rng.range(0.05, 0.22),
        size: rng.range(0.0014, 0.0038),
        phase: rng.next(),
        sway: rng.range(0.006, 0.026),
      );
      final pos = mote.positionAt(t, size);
      final blink = math.sin((t * 3.3 + mote.phase) * math.pi * 2);
      if (blink <= -0.2) continue;
      final a = (blink + 0.2) / 1.2;
      drawSpark(
        canvas,
        pos,
        mote.size * size.width * (0.8 + 0.4 * a),
        _firefly,
        a.clamp(0.0, 1.0) * 0.85 * PaintedGiftScene.opacity(t),
        blur: detail.blurAllowed,
      );
    }
  }

  // ---------------------------------------------------------------- 7. moon
  void _paintMoonGlow(Canvas canvas, Size size, double t) {
    // A cool top light that keeps the dark pond from going flat black.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.78, size.height * 0.06),
          size.longestSide * 0.70,
          [
            const Color(0xFF9FD8FF).withValues(alpha: 0.10),
            const Color(0xFF3A6E8A).withValues(alpha: 0.04),
            Colors.transparent,
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
    // Bottom vignette so the reflection fades into the dark.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.78),
          Offset(0, size.height),
          [Colors.transparent, _waterBottom.withValues(alpha: 0.85)],
        ),
    );
  }
}
