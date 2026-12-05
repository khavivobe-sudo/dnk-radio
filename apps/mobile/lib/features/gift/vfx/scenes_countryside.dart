import '../gift_density_governor.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'plates.dart';
import 'vfx_common.dart';

/// Fullscreen 8 s romantic VFX — "Bình Yên Đồng Quê".
///
/// Combines the edge-feathered sunset meadow art plate (or procedural hills
/// fallback) with animated swaying golden wheat ears, gliding sunset birds,
/// warm rising sky-lanterns, breathing sunbeam shafts, drifting dandelion
/// wishes, and 135 pulsing golden fireflies, while keeping the top avatar band
/// (`y < 0.14`) crystal clear.
class CountrysideScene extends VfxScene {
  static const _sun = Color(0xFFFFB067);
  static const _rose = Color(0xFFFF7FA0);
  static const _gold = Color(0xFFFFD98A);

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
    final sc = w / 400.0;
    final breathe = math.sin(t * math.pi * 2 * 4);
    final plate = PlateCache.peek(PlateCache.couple);
    if (plate == null) {
      PlateCache.ensure(PlateCache.couple);
    } else {
      _plateScene(canvas, size, plate, t, sc, breathe);
      return;
    }

    // Procedural sunset hills fallback
    softGlow(canvas, Offset(w * 0.5, h * 0.60), w * 0.55, h * 0.14, _sun, 0.55);
    softGlow(canvas, Offset(w * 0.5, h * 0.60), w * 0.3, h * 0.07, const Color(0xFFFFE3B0), 0.55);
    softGlow(canvas, Offset(w * 0.5, h * 0.55), w * 0.6, h * 0.2, _rose, 0.16);
    glowDot(canvas, Offset(w * 0.5, h * 0.598), 13 * sc, const Color(0xFFFFE0A8), 0.9);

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
        pooledPaint()
          ..shader = ui.Gradient.linear(
            Offset(0, top),
            Offset(0, h * 0.92),
            [withA(fills[l][0], 0.92), withA(fills[l][1], 0.95)],
          ),
      );
      final rim = Path();
      for (var x = 0.0; x <= w + 1; x += w / 40) {
        final y = _ridge(x, w, l, t) * h;
        x == 0 ? rim.moveTo(x, y) : rim.lineTo(x, y);
      }
      canvas.drawPath(
        rim,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 * sc
          ..maskFilter = blurMask(4)
          ..color = withA(_sun, 0.30 - l * 0.06),
      );
      canvas.drawPath(
        rim,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1 * sc
          ..color = withA(_gold, 0.7 - l * 0.12),
      );
    }

    final cx = w * 0.5;
    final cy = _ridge(cx, w, 1, t) * h + 6 * sc;
    _couple(canvas, Offset(cx - 14 * sc, cy), sc * 2.0, t, breathe);
    _livingCountrysideDetails(canvas, size, h * 0.44, h * 0.76, sc, t);
  }

  void _plateScene(
    Canvas canvas,
    Size size,
    ui.Image plate,
    double t,
    double sc,
    double breathe,
  ) {
    final w = size.width, h = size.height;
    final z = 1.0 + 0.055 * t;
    final rw = w * 1.05 * z;
    final rh = rw * plate.height / plate.width;
    final cx = w * 0.5 + math.sin(t * 2.4) * 5 * sc - t * 5 * sc;
    final cy = h * 0.53 - t * 6 * sc;
    final dst = Rect.fromCenter(center: Offset(cx, cy), width: rw, height: rh);
    final bright = 0.96 + 0.05 * math.sin(t * math.pi * 2 * 3);
    final horizon = Offset(cx, dst.top + rh * 0.43);

    softGlow(canvas, horizon, w * 0.58, h * 0.09, _sun, 0.18 + 0.06 * breathe);
    drawPlate(canvas, plate, dst, bright, 1.0);
    softGlow(canvas, horizon, w * 0.44, h * 0.055, const Color(0xFFFFD2A0), 0.16 + 0.07 * breathe);

    // Warm sunbeam shafts fanning gently across the meadow
    final sun = horizon.translate(0, -h * 0.02);
    for (var i = 0; i < 5; i++) {
      final a = -1.38 + i * 0.23 + math.sin(t * 2.5 + i) * 0.04;
      final len = h * 0.40;
      final p = Path()
        ..moveTo(sun.dx - 6 * sc, sun.dy)
        ..lineTo(sun.dx + 6 * sc, sun.dy)
        ..lineTo(sun.dx + math.cos(a) * len + 65 * sc, sun.dy + math.sin(a) * len)
        ..lineTo(sun.dx + math.cos(a) * len - 65 * sc, sun.dy + math.sin(a) * len)
        ..close();
      canvas.drawPath(
        p,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            sun,
            sun.translate(math.cos(a) * len, math.sin(a) * len),
            [withA(_gold, 0.048 + 0.02 * math.sin(t * 5 + i)), withA(_gold, 0)],
          ),
      );
    }

    _livingCountrysideDetails(canvas, size, horizon.dy, dst.top + rh * 0.80, sc, t);
  }

  /// Shared rich animated overlays (kept strictly below `y = 0.24 * h` so the
  /// upper avatar band `y: 0.04..0.12` stays 100% transparent).
  void _livingCountrysideDetails(
    Canvas canvas,
    Size size,
    double horizonY,
    double meadowBaseY,
    double sc,
    double t,
  ) {
    final w = size.width, h = size.height;

    // 1. 5 Gracefully flapping sunset birds gliding across the amber horizon
    final birdP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.25 * sc;
    for (var b = 0; b < 5; b++) {
      final bx = lerp(w * 0.22, w * 0.78, ((t * 0.45 + b * 0.13) % 1.0));
      final by = (horizonY - (26 + b * 9) * sc + math.sin(t * 6 + b) * 3 * sc)
          .clamp(h * 0.26, h * 0.62);
      final flap = math.sin(t * 28 + b * 1.4) * 3.2 * sc;
      final wingW = (5.2 - b * 0.45) * sc;
      birdP.color = withA(const Color(0xFF3D1D33), 0.65);
      final bird = Path()
        ..moveTo(bx - wingW, by - flap)
        ..quadraticBezierTo(bx - wingW * 0.4, by - 2.2 * sc, bx, by)
        ..quadraticBezierTo(bx + wingW * 0.4, by - 2.2 * sc, bx + wingW, by - flap);
      canvas.drawPath(bird, birdP);
    }

    // 2. 6 Warm glowing wishing lanterns drifting gently over the dusk valley
    for (var i = 0; i < 6; i++) {
      final ph = (t * (0.48 + 0.22 * hash(i + 33)) + i / 6.0) % 1.0;
      final lx = w * (0.20 + 0.60 * hash(i + 71)) + math.sin(ph * 7 + i) * 10 * sc;
      final ly = (horizonY + 12 * sc - ph * h * 0.22).clamp(h * 0.24, h * 0.75);
      final fade = smoothstep(0.0, 0.18, ph) * (1 - smoothstep(0.78, 1.0, ph));
      if (fade > 0.02) {
        softGlow(canvas, Offset(lx, ly), 9 * sc, 9 * sc, _sun, 0.34 * fade);
        glowDot(canvas, Offset(lx, ly), 2.1 * sc, _gold, 0.88 * fade);
      }
    }

    // 3. Swaying foreground golden wheat ears along the meadow
    final wheat = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < GiftDensityGovernor.instance.scale(68); i++) {
      final fx = w * (0.12 + 0.76 * hash(i + 410));
      final base = (meadowBaseY - 12 * sc + hash(i + 420) * 36 * sc).clamp(h * 0.56, h * 0.88);
      final hgt = (16 + 20 * hash(i + 430)) * sc;
      final sway = math.sin(t * 8 + fx * 0.03 + i) * 5.5 * sc;
      final tip = Offset(fx + sway, base - hgt);
      wheat
        ..strokeWidth = 1.05 * sc
        ..color = withA(i % 3 == 0 ? _rose : _gold, 0.38);
      canvas.drawPath(
        Path()
          ..moveTo(fx, base)
          ..quadraticBezierTo(fx + sway * 0.25, base - hgt * 0.58, tip.dx, tip.dy),
        wheat,
      );
      if (i.isEven) {
        glowDot(canvas, tip, 1.15 * sc, _gold, 0.55);
      }
    }

    // 4. 135 Pulsing golden fireflies dancing across the meadow
    for (var i = 0; i < GiftDensityGovernor.instance.scale(135); i++) {
      final fx = hash(i + 100), fy = hash(i + 200);
      final o = Offset(
        w * (0.12 + 0.76 * fx) + math.sin(t * 5.5 + i * 1.3) * 14 * sc,
        (horizonY - 10 * sc + h * 0.36 * fy + math.cos(t * 4.5 + i * 0.7) * 10 * sc)
            .clamp(h * 0.34, h * 0.88),
      );
      final pulse = math.pow(0.5 + 0.5 * math.sin(t * 16 + i * 2.4), 2).toDouble();
      glowDot(canvas, o, (0.95 + 1.25 * hash(i + 300)) * sc, _gold, pulse * 0.92);
    }

    // 5. 30 Drifting glowing dandelion seeds
    for (var i = 0; i < GiftDensityGovernor.instance.scale(30); i++) {
      final ph = (t * (0.68 + hash(i) * 0.5) + hash(i + 40)) % 1.0;
      final o = Offset(
        lerp(w * 0.12, w * 0.88, ph) + math.sin(ph * 12 + i) * 6 * sc,
        (meadowBaseY - h * 0.16 * hash(i + 60) - ph * 42 * sc + math.sin(ph * 9 + i) * 9 * sc)
            .clamp(h * 0.28, h * 0.86),
      );
      final a = smoothstep(0, 0.15, ph) * (1 - smoothstep(0.82, 1, ph));
      _seed(canvas, o, sc, a, t + i);
    }
  }

  void _seed(Canvas c, Offset o, double sc, double a, double rot) {
    if (a <= 0.02) return;
    final p = Paint()
      ..blendMode = BlendMode.plus
      ..strokeWidth = 0.6 * sc
      ..color = withA(const Color(0xFFFFFFFF), a * 0.82);
    for (var k = 0; k < 7; k++) {
      final ang = rot * 2 + k * math.pi * 2 / 7;
      c.drawLine(o, o + Offset(math.cos(ang), math.sin(ang)) * 5 * sc, p);
    }
    glowDot(c, o, 0.95 * sc, const Color(0xFFFFFFFF), a);
  }

  void _couple(Canvas c, Offset base, double s, double t, double br) {
    c.save();
    c.translate(base.dx, base.dy);
    const body = Color(0xFF1B0F22);
    final rim = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.6 * s
      ..maskFilter = blurMask(2)
      ..color = withA(_gold, 0.85);
    final fill = Paint()..color = body;

    Path person(double x, double leanX, double headY, double w) {
      return Path()
        ..moveTo(x - w, 2 * s)
        ..quadraticBezierTo(x - w * 0.9, headY * 0.45, x + leanX - w * 0.5, headY + 6 * s)
        ..arcToPoint(
          Offset(x + leanX + w * 0.5, headY + 6 * s),
          radius: Radius.circular(w * 0.6),
        )
        ..quadraticBezierTo(x + w * 0.95, headY * 0.45, x + w, 2 * s)
        ..close();
    }

    final boy = person(-2 * s, 2.2 * s, -30 * s + br * 0.4 * s, 7.5 * s);
    final girl = person(13 * s, -2.5 * s, -26 * s - br * 0.3 * s, 7.0 * s);

    final hair = Path()
      ..moveTo(13 * s, -22 * s)
      ..cubicTo(
        19 * s,
        -19 * s,
        24 * s + math.sin(t * 10) * 3 * s,
        -14 * s,
        27 * s + math.sin(t * 13) * 4 * s,
        -11 * s,
      )
      ..cubicTo(22 * s, -12 * s, 18 * s, -15 * s, 14 * s, -17 * s)
      ..close();

    for (final p in [boy, girl, hair]) {
      c.drawPath(p, rim);
    }
    final bHead = Offset(0.2 * s, -30 * s + br * 0.4 * s);
    final gHead = Offset(10.5 * s, -26 * s - br * 0.3 * s);
    c.drawCircle(bHead, 5.4 * s, rim);
    c.drawCircle(gHead, 4.9 * s, rim);

    for (final p in [boy, girl, hair]) {
      c.drawPath(p, fill);
    }
    c.drawCircle(bHead, 5.0 * s, fill);
    c.drawCircle(gHead, 4.5 * s, fill);
    c.restore();
  }
}
