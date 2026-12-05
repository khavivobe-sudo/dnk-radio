import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'plates.dart';
import 'vfx_common.dart';

class CountrysideScene extends VfxScene {
  static const _sun = Color(0xFFFFB067);
  static const _rose = Color(0xFFFF7FA0);
  static const _gold = Color(0xFFFFD98A);
  static const _dark = Color(0xFF1B0F22);

  @override
  double get vignetteRadius =>
      PlateCache.peek(PlateCache.couple) != null ? 0.95 : kVfxVignetteRadius;

  double _ridge(double x, double w, int layer, double t) {
    final u = x / w;
    switch (layer) {
      case 0:
        return 0.60 + 0.030 * math.sin(u * 5 + 1) + 0.016 * math.sin(u * 11);
      case 1:
        return 0.67 + 0.035 * math.sin(u * 4 + 3.1) + 0.012 * math.sin(u * 9 + 1);
      default:
        return 0.745 + 0.028 * math.sin(u * 3 + 0.4) + 0.010 * math.sin(u * 8);
    }
  }

  Path _hill(Size s, int layer, double t) {
    final p = Path()..moveTo(0, s.height);
    for (var x = 0.0; x <= s.width + 1; x += s.width / 40) {
      p.lineTo(x, _ridge(x, s.width, layer, t) * s.height);
    }
    p.lineTo(s.width, s.height);
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    final w = size.width, h = size.height;
    final sc = w / 400;
    final breathe = math.sin(t * math.pi * 2 * 4);
    final plate = PlateCache.peek(PlateCache.couple);
    if (plate == null) {
      PlateCache.ensure(PlateCache.couple);
    } else {
      _plateScene(canvas, size, plate, t, sc, breathe);
      return;
    }
    // sunset glow
    softGlow(canvas, Offset(w * 0.5, h * 0.60), w * 0.55, h * 0.14, _sun, 0.55);
    softGlow(canvas, Offset(w * 0.5, h * 0.60), w * 0.3, h * 0.07,
        const Color(0xFFFFE3B0), 0.55);
    softGlow(canvas, Offset(w * 0.5, h * 0.55), w * 0.6, h * 0.2, _rose, 0.16);
    // sun disc
    glowDot(canvas, Offset(w * 0.5, h * 0.598), 13 * sc, const Color(0xFFFFE0A8), 0.9);

    // hills (far → near)
    const fills = [
      [Color(0xFF6A3A62), Color(0xFF2A1830)],
      [Color(0xFF4C2C45), Color(0xFF1F1426)],
      [Color(0xFF2E1D32), Color(0xFF130C19)],
    ];
    for (var l = 0; l < 3; l++) {
      final path = _hill(size, l, t);
      final top = (_ridge(w * 0.5, w, l, t) - 0.04) * h;
      canvas.drawPath(
          path,
          Paint()
            ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, h * 0.92),
                [withA(fills[l][0], 0.92), withA(fills[l][1], 0.95)]));
      // rim light along ridge
      final rim = Path();
      for (var x = 0.0; x <= w + 1; x += w / 40) {
        final y = _ridge(x, w, l, t) * h;
        x == 0 ? rim.moveTo(x, y) : rim.lineTo(x, y);
      }
      canvas.drawPath(
          rim,
          Paint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5 * sc
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
            ..color = withA(_sun, 0.30 - l * 0.06));
      canvas.drawPath(
          rim,
          Paint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1 * sc
            ..color = withA(_gold, 0.7 - l * 0.12));
    }

    // wheat / grass on the two front layers
    final wheat = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus;
    for (var i = 0; i < 110; i++) {
      final layer = i % 2 == 0 ? 1 : 2;
      final x = hash(i) * w;
      final base = _ridge(x, w, layer, t) * h + (4 + hash(i + 3) * 10) * sc;
      final hgt = (14 + 16 * hash(i + 9)) * sc * (layer == 2 ? 1.25 : 0.9);
      final sway = math.sin(t * 7 + x * 0.04 + i) * 5 * sc +
          math.sin(t * 3 + x * 0.01) * 4 * sc;
      final tip = Offset(x + sway, base - hgt);
      final path = Path()
        ..moveTo(x, base)
        ..quadraticBezierTo(x + sway * 0.2, base - hgt * 0.6, tip.dx, tip.dy);
      wheat.strokeWidth = 1.0 * sc;
      wheat.color = withA(_gold, layer == 2 ? 0.55 : 0.35);
      canvas.drawPath(path, wheat);
      glowDot(canvas, tip, 1.1 * sc, _gold, layer == 2 ? 0.7 : 0.4);
    }

    // couple
    final cx = w * 0.5;
    final cy = _ridge(cx, w, 1, t) * h + 6 * sc;
    _couple(canvas, Offset(cx - 14 * sc, cy), sc * 2.0, t, breathe);

    for (var i = 0; i < 26; i++) {
      final gx = cx - 60 * sc + hash(i + 800) * 120 * sc;
      final gh = (10 + 16 * hash(i + 810)) * sc;
      final sw = math.sin(t * 6 + i) * 3 * sc;
      wheat
        ..strokeWidth = 1.8 * sc
        ..blendMode = BlendMode.srcOver
        ..color = const Color(0xFF1B0F22);
      canvas.drawPath(
          Path()
            ..moveTo(gx, cy + 4 * sc)
            ..quadraticBezierTo(gx + sw * 0.3, cy - gh * 0.6, gx + sw, cy - gh),
          wheat);
      wheat.blendMode = BlendMode.plus;
    }
    // front foreground grass blades
    for (var i = 0; i < 40; i++) {
      final x = hash(i + 500) * w;
      final base = _ridge(x, w, 2, t) * h + 14 * sc;
      final hgt = (18 + 22 * hash(i + 510)) * sc;
      final sway = math.sin(t * 6 + i) * 6 * sc;
      final path = Path()
        ..moveTo(x, base)
        ..quadraticBezierTo(x + sway * 0.3, base - hgt * 0.6, x + sway, base - hgt);
      wheat
        ..strokeWidth = 1.4 * sc
        ..color = withA(_rose, 0.35);
      canvas.drawPath(path, wheat);
    }

    // fireflies
    for (var i = 0; i < 150; i++) {
      final fx = hash(i + 100);
      final fy = hash(i + 200);
      final o = Offset(
          w * (0.15 + 0.7 * fx) + math.sin(t * 5 + i * 1.3) * 14 * sc,
          h * (0.50 + 0.30 * fy) + math.cos(t * 4 + i * 0.7) * 10 * sc);
      final pulse = math.pow(0.5 + 0.5 * math.sin(t * 16 + i * 2.4), 2).toDouble();
      glowDot(canvas, o, (1.0 + 1.2 * hash(i + 300)) * sc, _gold, pulse * 0.95);
    }
    // dandelion seeds
    for (var i = 0; i < 28; i++) {
      final ph = (t * (0.7 + hash(i) * 0.5) + hash(i + 40)) % 1.0;
      final o = Offset(
          lerp(w * 0.1, w * 0.9, ph) + math.sin(ph * 12 + i) * 6 * sc,
          h * (0.72 - 0.2 * hash(i + 60)) -
              ph * 40 * sc +
              math.sin(ph * 9 + i) * 9 * sc);
      final a = smoothstep(0, 0.15, ph) * (1 - smoothstep(0.8, 1, ph));
      _seed(canvas, o, sc, a, t + i);
    }
  }

  void _plateScene(Canvas canvas, Size size, ui.Image plate, double t, double sc,
      double breathe) {
    final w = size.width, h = size.height;
    // Ken-Burns: slow zoom 1.0 -> 1.06 with a tiny drift
    final z = 1.0 + 0.06 * t;
    final rw = w * 1.05 * z;
    final rh = rw * plate.height / plate.width;
    final cx = w * 0.5 + math.sin(t * 2.2) * 5 * sc - t * 6 * sc;
    final cy = h * 0.52 - t * 8 * sc;
    final dst = Rect.fromCenter(center: Offset(cx, cy), width: rw, height: rh);
    final bright = 0.96 + 0.05 * math.sin(t * math.pi * 2 * 3);
    // horizon position inside the plate (~0.42 of its height)
    final horizon = Offset(cx, dst.top + rh * 0.43);
    softGlow(canvas, horizon, w * 0.6, h * 0.1, _sun, 0.18 + 0.06 * breathe);
    drawPlate(canvas, plate, dst, bright, 1.0);
    // warm breathing glow on the horizon, over the plate
    softGlow(canvas, horizon, w * 0.45, h * 0.06, const Color(0xFFFFD2A0),
        0.16 + 0.07 * breathe);
    // drifting light shafts from the sun
    final sun = horizon.translate(0, -h * 0.02);
    for (var i = 0; i < 4; i++) {
      final a = -1.35 + i * 0.28 + math.sin(t * 2 + i) * 0.04;
      final len = h * 0.42;
      final p = Path()
        ..moveTo(sun.dx - 6 * sc, sun.dy)
        ..lineTo(sun.dx + 6 * sc, sun.dy)
        ..lineTo(sun.dx + math.cos(a) * len + 70 * sc, sun.dy + math.sin(a) * len)
        ..lineTo(sun.dx + math.cos(a) * len - 70 * sc, sun.dy + math.sin(a) * len)
        ..lineTo(sun.dx + math.cos(a) * len + 70 * sc, sun.dy + math.sin(a) * len)
        ..close();
      canvas.drawPath(
          p,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.linear(
                sun,
                sun.translate(math.cos(a) * len, math.sin(a) * len),
                [withA(_gold, 0.045 + 0.02 * math.sin(t * 5 + i)), withA(_gold, 0)]));
    }
    // extra pulsing fireflies on top of the plate
    for (var i = 0; i < 110; i++) {
      final fx = hash(i + 100), fy = hash(i + 200);
      final o = Offset(
          w * (0.12 + 0.76 * fx) + math.sin(t * 5 + i * 1.3) * 14 * sc,
          dst.top + rh * (0.38 + 0.5 * fy) + math.cos(t * 4 + i * 0.7) * 10 * sc);
      final pulse = math.pow(0.5 + 0.5 * math.sin(t * 16 + i * 2.4), 2).toDouble();
      glowDot(canvas, o, (0.9 + 1.2 * hash(i + 300)) * sc, _gold, pulse * 0.9);
    }
    for (var i = 0; i < 26; i++) {
      final ph = (t * (0.7 + hash(i) * 0.5) + hash(i + 40)) % 1.0;
      final o = Offset(
          lerp(w * 0.1, w * 0.9, ph) + math.sin(ph * 12 + i) * 6 * sc,
          dst.top + rh * (0.75 - 0.3 * hash(i + 60)) - ph * 40 * sc +
              math.sin(ph * 9 + i) * 9 * sc);
      final a = smoothstep(0, 0.15, ph) * (1 - smoothstep(0.8, 1, ph));
      _seed(canvas, o, sc, a, t + i);
    }
  }
  void _seed(Canvas c, Offset o, double sc, double a, double rot) {
    if (a <= 0.02) return;
    final p = Paint()
      ..blendMode = BlendMode.plus
      ..strokeWidth = 0.6 * sc
      ..color = withA(const Color(0xFFFFFFFF), a * 0.8);
    for (var k = 0; k < 7; k++) {
      final ang = rot * 2 + k * math.pi * 2 / 7;
      c.drawLine(o, o + Offset(math.cos(ang), math.sin(ang)) * 5 * sc, p);
    }
    glowDot(c, o, 0.9 * sc, const Color(0xFFFFFFFF), a);
  }

  void _couple(Canvas c, Offset base, double s, double t, double br) {
    c.save();
    c.translate(base.dx, base.dy);
    c.scale(s, s * (1 + 0.010 * br));
    final wind = math.sin(t * 9);

    // Seen from behind, sitting on the hill, girl's head resting on his shoulder.
    final boy = Path()
      ..moveTo(-13, 3)
      ..cubicTo(-14, -14, -12, -28, -9, -33)
      ..cubicTo(-5, -37, 5, -37, 9, -33)
      ..cubicTo(12, -28, 14, -14, 13, 3)
      ..close();
    final boyHead = Rect.fromCenter(center: const Offset(-1, -45), width: 15, height: 17);
    final girl = Path()
      ..moveTo(10, 3)
      ..cubicTo(10, -12, 12, -24, 15, -29)
      ..cubicTo(18, -32, 26, -32, 29, -28)
      ..cubicTo(32, -22, 34, -10, 40, 3)
      ..close();
    final girlHead = Rect.fromCenter(center: const Offset(18, -40), width: 13.5, height: 15.5);
    // hair: long, flowing in the wind to the right
    final hair = <Path>[];
    for (var k = 0; k < 7; k++) {
      final wv = math.sin(t * 8 + k * 0.8) * 2.5 + wind * 3.2;
      final sx = 21.5 + k * 0.7;
      hair.add(Path()
        ..moveTo(sx, -46 + k * 1.6)
        ..cubicTo(sx + 5, -40 + wv * 0.4, sx + 6 + wv, -30.0 + k, sx + 9 + wv * 1.7 + k * 1.2,
            -16.0 + k * 2.2));
    }

    // rim light (warm sun from the right/behind)
    c.save();
    c.translate(1.4, -1.0);
    final rimPaint = Paint()
      ..color = withA(_sun, 0.95)
      ..blendMode = BlendMode.plus;
    c.drawPath(boy, rimPaint);
    c.drawPath(girl, rimPaint);
    c.drawOval(boyHead, rimPaint);
    c.drawOval(girlHead, rimPaint);
    for (final h in hair) {
      c.drawPath(
          h,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2.6
            ..blendMode = BlendMode.plus
            ..color = withA(_gold, 0.8));
    }
    c.restore();

    // dark silhouettes with subtle vertical shading
    final dark = Paint()
      ..shader = ui.Gradient.linear(const Offset(0, -45), const Offset(0, 3),
          [const Color(0xFF2A1830), _dark]);
    c.drawPath(boy, dark);
    c.drawPath(girl, dark);
    c.drawOval(boyHead, dark);
    c.drawOval(girlHead, dark);
    final hp = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4
      ..color = const Color(0xFF1E1026);
    for (final h in hair) {
      c.drawPath(h, hp);
    }
    // boy's arm around her
    c.drawPath(
        Path()
          ..moveTo(7, -30)
          ..quadraticBezierTo(18, -24, 26, -22),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5
          ..color = _dark);
    // warm bounce glow where they touch
    glowDot(c, const Offset(10, -36), 5, _rose, 0.28 + 0.1 * br);
    c.restore();
  }
}








