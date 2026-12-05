import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

/// Glowing petals + sparkle trail along a quadratic Bezier, then an arrival
/// aura ripple. [progress] 0..1.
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

/// Soft aura ripple (1.5 s) at a mic seat. [progress] 0..1.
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
    for (var i = 0; i < 3; i++) {
      final lt = ((t - i * 0.14) / 0.72).clamp(0.0, 1.0);
      if (lt <= 0 || lt >= 1) continue;
      final r = radius * (0.6 + 0.9 * (1 - math.pow(1 - lt, 2)));
      final a = (1 - lt) * smoothstep(0, 0.1, lt) * 0.75;
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * (1 - lt) + 1.5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
        ..color = withA(color, a);
      canvas.drawCircle(c, r, paint);
    }
    softGlow(canvas, c, radius * 1.4, radius * 1.4, color,
        0.35 * math.sin(math.pi * t));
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
        (to.dy - from.dy) * -0.18, -(from - to).distance * 0.35 - 30);
    final a = 1 - u;
    return from * (a * a) + ctrl * (2 * a * u) + to * (u * u);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = p.value.clamp(0.0, 1.0);
    if (t <= 0) return;
    const flight = 0.78;
    final ft = (t / flight).clamp(0.0, 1.0);
    final ease = 1 - math.pow(1 - ft, 2.2).toDouble();
    const pink = Color(0xFFFF9EC4);
    const gold = Color(0xFFFFE2A0);
    // sparkle trail
    for (var i = 0; i < 28; i++) {
      final back = i / 28 * 0.35;
      final u = (ease - back).clamp(0.0, 1.0);
      if (u <= 0 || ft >= 1) continue;
      final o = _at(u) +
          Offset((hash(i) - 0.5) * 18 * (i / 28), (hash(i + 99) - 0.5) * 18);
      final tw = 0.5 + 0.5 * math.sin(t * 40 + i);
      glowDot(canvas, o, 1.3 + 1.6 * (1 - i / 28), i.isEven ? gold : pink,
          (1 - i / 28) * tw);
    }
    // petals
    if (ft < 1) {
      for (var k = 0; k < 4; k++) {
        final u = (ease - k * 0.03).clamp(0.0, 1.0);
        final o = _at(u) +
            Offset(math.sin(t * 9 + k * 1.7) * 7, math.cos(t * 7 + k) * 5);
        final ang = t * 8 + k * 1.6;
        canvas.save();
        canvas.translate(o.dx, o.dy);
        canvas.rotate(ang);
        canvas.scale(1, 0.55 + 0.45 * math.sin(t * 12 + k));
        final path = Path()
          ..moveTo(0, -9)
          ..cubicTo(8, -6, 7, 6, 0, 10)
          ..cubicTo(-7, 6, -8, -6, 0, -9);
        canvas.drawPath(
            path,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(Offset.zero, 11, [
                const Color(0xFFFFFFFF),
                withA(pink, 0.85),
                withA(pink, 0.1),
              ], [
                0,
                0.5,
                1
              ]));
        canvas.restore();
        glowDot(canvas, o, 6, pink, 0.5);
      }
    }
    // arrival flash
    if (t > flight) {
      final at = (t - flight) / (1 - flight);
      softGlow(canvas, to, 50 * (0.5 + at), 50 * (0.5 + at), pink,
          0.6 * (1 - at));
      for (var i = 0; i < 10; i++) {
        final a = hash(i) * math.pi * 2;
        final r = 12 + 34 * at * (0.5 + hash(i + 5));
        star4(canvas, to + Offset(math.cos(a) * r, math.sin(a) * r), 5,
            gold, (1 - at));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PetalPainter old) =>
      old.from != from || old.to != to;
}
