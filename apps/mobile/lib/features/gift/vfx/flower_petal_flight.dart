import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

/// Enchanting 1-diamond Flower gift flight:
/// - Silky ease-out multi-strand golden-sakura silk ribbon trail
/// - Double-helix champagne-gold & rose fairy-dust sparkles
/// - 18 3D-tumbling dual-tone rose & lotus petals
/// - 3-tier blooming crystal lotus/rose bouquet head unfurling in flight
/// - Grand arrival lotus-rose bouquet bloom burst with concentric golden halos
///
/// 60 FPS Zero-Lag Contract: ZERO `MaskFilter.blur`, hoisted static `Path`s,
/// `pooledPaint()` reuse.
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

/// Soft multi-ring blooming lotus aura ripple (1.5 s) at a mic seat. [progress] 0..1.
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

  static final Path _lotusPetal = Path()
    ..moveTo(0, 0)
    ..cubicTo(0.42, -0.35, 0.38, -0.82, 0, -1.0)
    ..cubicTo(-0.38, -0.82, -0.42, -0.35, 0, 0)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !size.isFinite || radius <= 0 || !p.value.isFinite) {
      return;
    }
    final t = p.value.clamp(0.0, 1.0);
    final c = size.center(Offset.zero);
    const gold = Color(0xFFFFE59E);

    // 1. Expanding zero-blur concentric lotus ripples
    for (var i = 0; i < 3; i++) {
      final lt = ((t - i * 0.12) / 0.76).clamp(0.0, 1.0);
      if (lt <= 0 || lt >= 1) continue;
      final r = radius * (0.54 + 0.98 * (1 - math.pow(1 - lt, 2.2)));
      final a = (1 - lt) * smoothstep(0, 0.1, lt) * 0.82;
      final col = i == 1 ? gold : color;
      final baseW = 5.0 * (1 - lt) + 1.3;
      final paint = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = baseW * 2.2
        ..color = withA(col, a * 0.22);
      canvas.drawCircle(c, r, paint);
      paint
        ..strokeWidth = baseW
        ..color = withA(col, a * 0.88);
      canvas.drawCircle(c, r, paint);
    }

    // 2. Unfolding 8-petal crystal lotus crown around seat avatar
    final bloom = math.sin(math.pi * t);
    if (bloom > 0.02) {
      final petalLen = radius * (0.42 + 0.32 * Curves.easeOut.transform(t));
      final ringR = radius * (0.64 + 0.24 * t);
      for (var k = 0; k < 8; k++) {
        final ang = k * math.pi / 4 + t * 0.65;
        canvas.save();
        canvas.translate(c.dx + math.cos(ang) * ringR * 0.55, c.dy + math.sin(ang) * ringR * 0.55);
        canvas.rotate(ang + math.pi / 2);
        canvas.scale(petalLen * 0.55, petalLen * 0.68);
        canvas.drawPath(
          _lotusPetal,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..color = withA(k.isEven ? color : gold, bloom * 0.38),
        );
        canvas.restore();

        final pos = c + Offset(math.cos(ang), math.sin(ang)) * (ringR * 1.05);
        if (k.isEven) {
          star4(canvas, pos, 3.6 * bloom, gold, bloom * 0.88);
        } else {
          glowDot(canvas, pos, 2.0, color, bloom * 0.78);
        }
      }
    }
    softGlow(canvas, c, radius * 1.5, radius * 1.5, color, 0.38 * bloom);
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
      (to.dy - from.dy) * -0.20,
      -(from - to).distance * 0.38 - 38,
    );
    final a = 1 - u;
    return from * (a * a) + ctrl * (2 * a * u) + to * (u * u);
  }

  static final Path _unitPetal = Path()
    ..moveTo(0, -10.5)
    ..cubicTo(9.2, -6.2, 8.2, 5.8, 0, 10.5)
    ..cubicTo(-8.2, 5.8, -9.2, -6.2, 0, -10.5)
    ..close();

  static final Path _lotusOuterPetal = Path()
    ..moveTo(0, 2)
    ..cubicTo(11.5, -4.5, 10.5, -14.5, 0, -18.5)
    ..cubicTo(-10.5, -14.5, -11.5, -4.5, 0, 2)
    ..close();

  static final Path _lotusMidPetal = Path()
    ..moveTo(0, 1.5)
    ..cubicTo(8.4, -3.2, 7.6, -10.6, 0, -13.5)
    ..cubicTo(-7.6, -10.6, -8.4, -3.2, 0, 1.5)
    ..close();

  static final Path _lotusInnerPetal = Path()
    ..moveTo(0, 1.0)
    ..cubicTo(5.2, -2.0, 4.8, -6.8, 0, -8.8)
    ..cubicTo(-4.8, -6.8, -5.2, -2.0, 0, 1.0)
    ..close();

  static final Path _leafUnit = Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(5.5, -4.2, 13.0, -1.5)
    ..quadraticBezierTo(6.2, 3.8, 0, 0)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty ||
        !size.isFinite ||
        !from.isFinite ||
        !to.isFinite ||
        !p.value.isFinite) {
      return;
    }
    final t = p.value.clamp(0.0, 1.0);
    if (t <= 0) return;

    const flight = 0.70;
    final ft = (t / flight).clamp(0.0, 1.0);
    final ease = Curves.easeOutCubic.transform(ft);
    const roseCrimson = Color(0xFFFF3D7F);
    const roseDeep = Color(0xFFFF649E);
    const sakura = Color(0xFFFFB4D2);
    const ivory = Color(0xFFFFF4FA);
    const gold = Color(0xFFFFE598);
    const leafGreen = Color(0xFF66E2A8);

    // 1. Silky Ease-Out Luminous Ribbon Trail + Double-Helix Fairy Dust
    final trailFade = ft < 1.0 ? 1.0 : (1.0 - smoothstep(flight, flight + 0.16, t));
    if (trailFade > 0.01) {
      const segs = 24;
      final tailU = math.max(0.0, ease - 0.50);
      final ribbon = Path();
      for (var i = 0; i <= segs; i++) {
        final u = lerp(tailU, ease, i / segs);
        final pt = _at(u);
        i == 0 ? ribbon.moveTo(pt.dx, pt.dy) : ribbon.lineTo(pt.dx, pt.dy);
      }
      final tailPt = _at(tailU);
      final headPt = _at(ease);
      // Outer soft rose-gold silk aura + crisp luminous golden core thread (ZERO blur!)
      // Guard non-degenerate gradient span so CanvasKit never sees zero-length linear gradients.
      if ((headPt - tailPt).distanceSquared > 1e-4) {
        canvas.drawPath(
          ribbon,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 10.5
            ..shader = ui.Gradient.linear(
              tailPt,
              headPt,
              [withA(roseDeep, 0.0), withA(sakura, 0.22 * trailFade), withA(gold, 0.42 * trailFade)],
              const [0.0, 0.55, 1.0],
            ),
        );
        canvas.drawPath(
          ribbon,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 3.0
            ..shader = ui.Gradient.linear(
              tailPt,
              headPt,
              [withA(gold, 0.0), withA(gold, 0.65 * trailFade), withA(ivory, 0.95 * trailFade)],
              const [0.0, 0.52, 1.0],
            ),
        );
      }

      // Twin intertwining champagne-gold & sakura fairy-dust sparkles
      for (var i = 0; i < 40; i++) {
        final frac = i / 40.0;
        final u = (ease - frac * 0.46).clamp(0.0, 1.0);
        if (u <= 0) continue;
        final base = _at(u);
        final helix = math.sin(u * 24 + t * 18 + (i.isEven ? 0 : math.pi)) * (13 * frac + 2);
        final o = base + Offset(helix, math.cos(u * 18 + i) * 8 * frac);
        final tw = 0.45 + 0.55 * math.sin(t * 42 + i * 1.7);
        final a = (1 - frac) * tw * trailFade;
        if (i % 5 == 0) {
          star4(canvas, o, 5.2 * (1 - frac * 0.35), gold, a * 0.95);
        } else {
          glowDot(canvas, o, 1.3 + 1.9 * (1 - frac), i.isEven ? gold : sakura, a * 0.90);
        }
      }

      // 18 3D-tumbling dual-tone rose & lotus petals swirling in the slipstream
      for (var k = 0; k < 18; k++) {
        final back = k * 0.023;
        final u = (ease - back).clamp(0.0, 1.0);
        if (u <= 0) continue;
        final spread = (k == 0 ? 0.0 : 1.0) * (7.0 + (k % 4) * 5.2);
        final o = _at(u) +
            Offset(
              math.sin(t * 11 + k * 1.9) * spread,
              math.cos(t * 9.5 + k * 1.4) * spread * 0.85,
            );
        final ang = t * 9.0 + k * 1.38;
        final pScale = (1.12 - k * 0.032).clamp(0.46, 1.15);
        final pAlpha = (1.0 - k / 22.0) * trailFade;
        canvas.save();
        canvas.translate(o.dx, o.dy);
        canvas.rotate(ang);
        canvas.scale(pScale, pScale * (0.45 + 0.55 * math.sin(t * 14 + k * 1.1).abs()));
        final cMain = k % 4 == 0 ? gold : (k.isEven ? sakura : roseDeep);
        canvas.drawPath(
          _unitPetal,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..color = withA(cMain, 0.84 * pAlpha),
        );
        canvas.scale(0.55, 0.55);
        canvas.drawPath(
          _unitPetal,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..color = withA(ivory, 0.65 * pAlpha),
        );
        canvas.restore();
      }
    }

    // 2. Blooming 3-Tier Crystal Lotus/Rose Bouquet Head gliding to target
    if (ft < 1.0) {
      final head = _at(ease);
      final headOpen = 0.72 + 0.36 * smoothstep(0.0, 0.85, ft);
      _paintLotusRoseBouquet(
        canvas,
        head,
        scale: headOpen * 1.15,
        rotation: t * 3.8,
        alpha: 1.0,
        crimson: roseCrimson,
        sakura: sakura,
        ivory: ivory,
        gold: gold,
        leafGreen: leafGreen,
      );
    }

    // 3. Grand Arrival Blooming Multi-Layer Lotus/Rose Bouquet Burst (`t >= 0.66`)
    if (t >= flight - 0.04) {
      final at = ((t - (flight - 0.04)) / (1.0 - (flight - 0.04))).clamp(0.0, 1.0);
      final pop = Curves.easeOutBack.transform(at.clamp(0.0, 0.55) / 0.55).clamp(0.0, 1.12);
      final fade = 1.0 - smoothstep(0.55, 1.0, at);

      // Radiant warm rose-gold aura flash
      softGlow(canvas, to, 84 * (0.48 + 0.85 * at), 84 * (0.48 + 0.85 * at), roseDeep, 0.62 * fade);
      softGlow(canvas, to, 48 * (0.4 + 0.6 * at), 48 * (0.4 + 0.6 * at), gold, 0.52 * fade);

      // Soft double expanding rose-gold silk aura rings (feathered, never rigid!)
      for (var ring = 0; ring < 2; ring++) {
        final rt = ((at - ring * 0.14) / 0.86).clamp(0.0, 1.0);
        if (rt <= 0 || rt >= 1) continue;
        final rr = 18 + (ring == 0 ? 70 : 50) * Curves.easeOutCubic.transform(rt);
        final ra = (1 - rt) * (1 - rt) * 0.52;
        final col = ring == 0 ? gold : sakura;
        canvas.drawCircle(
          to,
          rr,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (5.0 * (1 - rt) + 1.2)
            ..color = withA(col, ra * 0.30),
        );
        canvas.drawCircle(
          to,
          rr,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.4 * (1 - rt) + 0.4)
            ..color = withA(col, ra * 0.85),
        );
      }

      // Blooming full-size hero lotus/rose blossom opening gracefully at receiver!
      _paintLotusRoseBouquet(
        canvas,
        to,
        scale: (0.85 + 0.88 * pop),
        rotation: at * 1.4,
        alpha: fade,
        crimson: roseCrimson,
        sakura: sakura,
        ivory: ivory,
        gold: gold,
        leafGreen: leafGreen,
      );

      // 16 Swirling outward rose petals & golden sparkles crowning the bouquet
      for (var i = 0; i < 16; i++) {
        final a = i * math.pi * 2 / 16 + at * 1.1;
        final r = 16 + (54 + (i % 3) * 14) * Curves.easeOutCubic.transform(at);
        final pos = to + Offset(math.cos(a) * r, math.sin(a) * r);
        if (i % 3 == 0) {
          star4(canvas, pos, (6.5 * fade + 1.5), gold, fade);
        } else {
          canvas.save();
          canvas.translate(pos.dx, pos.dy);
          canvas.rotate(a + math.pi / 2 + at * 3.5);
          canvas.scale(0.85 * (0.5 + 0.5 * fade), 0.72 * (0.5 + 0.5 * fade));
          canvas.drawPath(
            _unitPetal,
            pooledPaint()
              ..blendMode = BlendMode.plus
              ..color = withA(i.isEven ? sakura : roseDeep, 0.90 * fade),
          );
          canvas.restore();
        }
      }
    }
  }

  void _paintLotusRoseBouquet(
    Canvas canvas,
    Offset center, {
    required double scale,
    required double rotation,
    required double alpha,
    required Color crimson,
    required Color sakura,
    required Color ivory,
    required Color gold,
    required Color leafGreen,
  }) {
    if (alpha <= 0.01) return;
    softGlow(canvas, center, 34 * scale, 34 * scale, sakura, 0.42 * alpha);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale, scale);
    canvas.rotate(rotation);

    // Sculpted jade-emerald sepals cradling the blossom (srcOver -> crisp petals!)
    for (var i = 0; i < 4; i++) {
      canvas.save();
      canvas.rotate(i * math.pi / 2 + 0.4);
      canvas.scale(1.38, 1.38);
      canvas.drawPath(
        _leafUnit,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(13, 0),
            [withA(const Color(0xFF1D6E52), 0.92 * alpha), withA(leafGreen, 0.88 * alpha)],
          ),
      );
      canvas.restore();
    }

    // Tier 1: 7 Outer velvety crimson-to-sakura 3D sculpted lotus petals (zero white blowout!)
    final outerGrad = ui.Gradient.linear(
      const Offset(0, 2),
      const Offset(0, -18.5),
      [withA(const Color(0xFF9E1448), 0.96 * alpha), withA(crimson, 0.94 * alpha), withA(sakura, 0.96 * alpha)],
      const [0.0, 0.55, 1.0],
    );
    final rimStroke = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..color = withA(ivory, 0.65 * alpha);
    for (var i = 0; i < 7; i++) {
      canvas.save();
      canvas.rotate(i * math.pi * 2 / 7);
      canvas.drawPath(_lotusOuterPetal, pooledPaint()..shader = outerGrad);
      canvas.drawPath(_lotusOuterPetal, rimStroke);
      canvas.restore();
    }

    // Tier 2: 6 Mid luminous rose-pink petals with pearl tip highlight
    final midGrad = ui.Gradient.linear(
      const Offset(0, 1.5),
      const Offset(0, -13.5),
      [withA(const Color(0xFFD62B6E), 0.96 * alpha), withA(const Color(0xFFFF7EB4), 0.95 * alpha), withA(ivory, 0.92 * alpha)],
      const [0.0, 0.55, 1.0],
    );
    for (var i = 0; i < 6; i++) {
      canvas.save();
      canvas.rotate(i * math.pi * 2 / 6 + 0.35);
      canvas.drawPath(_lotusMidPetal, pooledPaint()..shader = midGrad);
      canvas.drawPath(_lotusMidPetal, rimStroke);
      canvas.restore();
    }

    // Tier 3: 5 Inner blush-gold petals cradling golden lotus pistil & pollen crown
    final innerGrad = ui.Gradient.linear(
      const Offset(0, 1.0),
      const Offset(0, -8.8),
      [withA(const Color(0xFFFF5E9A), 0.95 * alpha), withA(const Color(0xFFFFC4DE), 0.96 * alpha), withA(ivory, 0.96 * alpha)],
      const [0.0, 0.55, 1.0],
    );
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.rotate(i * math.pi * 2 / 5 + 0.15);
      canvas.drawPath(_lotusInnerPetal, pooledPaint()..shader = innerGrad);
      canvas.restore();
    }

    // Warm golden stamen crown & ruby-gold nectar center
    canvas.drawCircle(Offset.zero, 3.6, pooledPaint()..color = withA(const Color(0xFFD97E1A), 0.95 * alpha));
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawCircle(
        Offset(math.cos(a) * 4.2, math.sin(a) * 4.2),
        1.15,
        pooledPaint()..color = withA(gold, 0.96 * alpha),
      );
    }
    canvas.drawCircle(Offset.zero, 2.0, pooledPaint()..color = withA(const Color(0xFFFFF4C8), 0.96 * alpha));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PetalPainter old) =>
      old.from != from || old.to != to;
}
