import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

/// Glowing blooming rosebud + double-helix golden stardust ribbon + 14 3D-shaded
/// fluttering petals along a quadratic Bezier arc, ending in a lotus-mandala burst.
Widget buildFlowerPetalFlight({
  required Offset from,
  required Offset to,
  required Animation<double> progress,
}) {
  return IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _PetalPainter(from, to, progress),
      ),
    ),
  );
}

/// Soft multi-ring lotus aura ripple (1.5 s) at a mic seat. [progress] 0..1.
class SeatAuraRipple extends StatelessWidget {
  const SeatAuraRipple({
    super.key,
    required this.progress,
    this.color = const Color(0xFFFF8FB8),
    this.radius = 44,
  });

  final Animation<double> progress;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(radius * 3),
            painter: _RipplePainter(progress, color, radius),
          ),
        ),
      );
}

class _RipplePainter extends CustomPainter {
  _RipplePainter(this.p, this.color, this.radius) : super(repaint: p);
  final Animation<double> p;
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final t = p.value.clamp(0.0, 1.0);
    final c = size.center(Offset.zero);
    const gold = Color(0xFFFFE29E);
    for (var i = 0; i < 3; i++) {
      final lt = ((t - i * 0.13) / 0.74).clamp(0.0, 1.0);
      if (lt <= 0 || lt >= 1) continue;
      final r = radius * (0.58 + 0.95 * (1 - math.pow(1 - lt, 2)));
      final a = (1 - lt) * smoothstep(0, 0.1, lt) * 0.78;
      final col = i == 1 ? gold : color;
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5 * (1 - lt) + 1.4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
        ..color = withA(col, a);
      canvas.drawCircle(c, r, paint);
    }
    // 8-petal blooming lotus halo around avatar
    final bloom = math.sin(math.pi * t);
    if (bloom > 0.02) {
      for (var k = 0; k < 8; k++) {
        final ang = k * math.pi / 4 + t * 0.6;
        final pr = radius * (0.78 + 0.25 * t);
        final pos = c + Offset(math.cos(ang), math.sin(ang)) * pr;
        glowDot(canvas, pos, 2.2, k.isEven ? color : gold, bloom * 0.75);
      }
    }
    softGlow(canvas, c, radius * 1.45, radius * 1.45, color, 0.36 * bloom);
  }

  @override
  bool shouldRepaint(covariant _RipplePainter old) => false;
}

class _PetalPainter extends CustomPainter {
  _PetalPainter(this.from, this.to, this.p) : super(repaint: p);
  final Offset from;
  final Offset to;
  final Animation<double> p;

  Offset _at(double u) {
    final mid = Offset.lerp(from, to, 0.5)!;
    final ctrl = mid.translate(
      (to.dy - from.dy) * -0.18,
      -(from - to).distance * 0.36 - 34,
    );
    final a = 1 - u;
    return from * (a * a) + ctrl * (2 * a * u) + to * (u * u);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = p.value.clamp(0.0, 1.0);
    if (t <= 0) return;
    const flight = 0.76;
    final ft = (t / flight).clamp(0.0, 1.0);
    final ease = 1 - math.pow(1 - ft, 2.2).toDouble();
    const roseDeep = Color(0xFFFF5E99);
    const pink = Color(0xFFFFA6C9);
    const gold = Color(0xFFFFE5A3);

    // 1. Double-helix golden & sakura fairy-dust trail
    if (ft < 1) {
      for (var i = 0; i < 42; i++) {
        final frac = i / 42.0;
        final u = (ease - frac * 0.42).clamp(0.0, 1.0);
        if (u <= 0) continue;
        final base = _at(u);
        final helix = math.sin(u * 22 + t * 18 + (i.isEven ? 0 : math.pi)) * 11 * frac;
        final o = base + Offset(helix, math.cos(u * 18 + i) * 7 * frac);
        final tw = 0.45 + 0.55 * math.sin(t * 42 + i * 1.7);
        final a = (1 - frac) * tw;
        if (i % 6 == 0) {
          star4(canvas, o, 4.2 * (1 - frac * 0.4), gold, a * 0.9);
        } else {
          glowDot(canvas, o, 1.2 + 1.8 * (1 - frac), i.isEven ? gold : pink, a * 0.92);
        }
      }

      // 2. 14 fluttering 3D-shaded rose petals trailing the flight
      for (var k = 0; k < 14; k++) {
        final back = k * 0.026;
        final u = (ease - back).clamp(0.0, 1.0);
        if (u <= 0) continue;
        final spread = (k == 0 ? 0.0 : 1.0) * (6.0 + (k % 3) * 4.5);
        final o = _at(u) +
            Offset(
              math.sin(t * 11 + k * 1.9) * spread,
              math.cos(t * 9 + k * 1.4) * spread * 0.8,
            );
        final ang = t * 9.5 + k * 1.45;
        final pScale = (1.05 - k * 0.04).clamp(0.48, 1.1);
        canvas.save();
        canvas.translate(o.dx, o.dy);
        canvas.rotate(ang);
        canvas.scale(pScale, pScale * (0.48 + 0.52 * math.sin(t * 14 + k * 1.1).abs()));
        final petal = Path()
          ..moveTo(0, -10)
          ..cubicTo(9, -6, 8, 6, 0, 10.5)
          ..cubicTo(-8, 6, -9, -6, 0, -10);
        final cMain = k % 3 == 0 ? gold : (k.isEven ? pink : roseDeep);
        canvas.drawPath(
          petal,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              const Offset(0, -2),
              11.5,
              [const Color(0xFFFFFFFF), withA(cMain, 0.90), withA(roseDeep, 0.15)],
              const [0.0, 0.52, 1.0],
            ),
        );
        canvas.restore();
      }

      // 3. Blooming multi-petal crystal rosebud at the leading head!
      final head = _at(ease);
      softGlow(canvas, head, 22, 22, pink, 0.65);
      canvas.save();
      canvas.translate(head.dx, head.dy);
      canvas.rotate(t * 4.5);
      for (var layer = 0; layer < 2; layer++) {
        final count = layer == 0 ? 6 : 5;
        final rad = layer == 0 ? 9.5 : 5.8;
        for (var i = 0; i < count; i++) {
          canvas.save();
          canvas.rotate(i * math.pi * 2 / count + layer * 0.5);
          final rp = Path()
            ..moveTo(0, -2)
            ..cubicTo(rad * 0.75, -rad * 1.1, rad * 0.9, -rad * 0.2, 0, rad * 0.35)
            ..cubicTo(-rad * 0.9, -rad * 0.2, -rad * 0.75, -rad * 1.1, 0, -2);
          canvas.drawPath(
            rp,
            Paint()
              ..blendMode = BlendMode.plus
              ..color = withA(layer == 0 ? roseDeep : const Color(0xFFFFEEF5), layer == 0 ? 0.82 : 0.95),
          );
          canvas.restore();
        }
      }
      glowDot(canvas, Offset.zero, 3.2, gold, 1.0);
      canvas.restore();
    }

    // 4. Arrival blooming rose-lotus burst & sparkling stars
    if (t > flight) {
      final at = ((t - flight) / (1 - flight)).clamp(0.0, 1.0);
      final fade = 1 - at;
      softGlow(canvas, to, 62 * (0.45 + at), 62 * (0.45 + at), pink, 0.65 * fade);
      // Expanding petal crown
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi * 2 / 12 + at * 0.5;
        final r = 10 + 44 * (1 - math.pow(1 - at, 2));
        final pos = to + Offset(math.cos(a) * r, math.sin(a) * r);
        if (i.isEven) {
          star4(canvas, pos, 5.5 * fade + 1.5, gold, fade);
        } else {
          glowDot(canvas, pos, 3.2 * fade + 0.8, pink, fade * 0.95);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PetalPainter old) =>
      old.from != from || old.to != to;
}
