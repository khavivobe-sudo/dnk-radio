import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'plates.dart';
import 'vfx_common.dart';

class CampfireMeteorScene extends VfxScene {
  static const _fire1 = Color(0xFFFF4A1C);
  static const _fire2 = Color(0xFFFF9A2A);
  static const _fire3 = Color(0xFFFFE08A);
  static const _gold = Color(0xFFFFD27A);
  static const _violet = Color(0xFF8A5CFF);
  static const _blue = Color(0xFF4FA8FF);
  static const _pink = Color(0xFFFF7EC8);
  static const _dark = Color(0xFF140A1C);

  static const _meteors = 72;

  @override
  double get vignetteRadius =>
      PlateCache.peek(PlateCache.campfire) != null ? 0.95 : kVfxVignetteRadius;

  @override
  void paint(Canvas canvas, Size size, double t) {
    final w = size.width, h = size.height;
    final sc = w / 400;
    final fp = PlateCache.peek(PlateCache.campfire);
    final mp = PlateCache.peek(PlateCache.meteor);
    if (fp == null) PlateCache.ensure(PlateCache.campfire);
    if (mp == null) PlateCache.ensure(PlateCache.meteor);
    _sky(canvas, size, sc, t, mp != null);
    if (mp != null) _meteorPlate(canvas, size, mp, t, sc);
    if (fp != null) {
      _firePlate(canvas, size, fp, sc, t);
    } else {
      _fire(canvas, size, sc, t);
    }
    _meteorRain(canvas, size, sc, t);
    // finale burst
    if (t > 0.9) {
      final ft = (t - 0.9) / 0.1;
      final ctr = Offset(w * 0.5, h * 0.3);
      softGlow(canvas, ctr, w * 0.5, w * 0.35, _gold, 0.5 * math.sin(math.pi * ft));
      for (var i = 0; i < 70; i++) {
        final a = hash(i + 900) * math.pi * 2;
        final r = (20 + 120 * hash(i + 910)) * sc * (1 - math.exp(-ft * 4));
        final o = ctr + Offset(math.cos(a) * r, math.sin(a) * r * 0.7);
        final al = 1 - smoothstep(0.3, 1, ft);
        glowDot(canvas, o, 1.5 * sc, i % 2 == 0 ? _gold : _pink, al);
      }
    }
  }

  void _sky(Canvas c, Size s, double sc, double t, bool hasPlate) {
    final w = s.width, h = s.height;
    // faint nebula wash
    softGlow(c, Offset(w * 0.5, h * 0.24), w * 0.55, h * 0.2, _violet, 0.14);
    // milky-way ribbon swirling
    final ph = t * 2.0;
    final ribbonK = hasPlate ? 0.35 : 1.0;
    final path = Path()..moveTo(w * 0.12, h * 0.33);
    path.cubicTo(w * 0.3, h * (0.10 + 0.02 * math.sin(ph)), w * 0.55,
        h * (0.36 + 0.02 * math.cos(ph)), w * 0.88, h * 0.12);
    final widths = [34.0, 20.0, 9.0, 3.0];
    final cols = [_violet, _blue, _pink, const Color(0xFFFFFFFF)];
    final alp = [0.16, 0.2, 0.2, 0.16];
    for (var i = 0; i < 4; i++) {
      c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = widths[i] * sc
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, (8 + i * -1.5) * sc)
            ..color = withA(cols[i], alp[i] * ribbonK));
    }
    // star dust along ribbon
    final pm = path.computeMetrics().first;
    for (var i = 0; i < 90; i++) {
      final d = hash(i + 1) * pm.length;
      final tan = pm.getTangentForOffset(d)!;
      final n = Offset(-tan.vector.dy, tan.vector.dx);
      final spread = (hash(i + 77) - 0.5) * 34 * sc * (0.4 + hash(i + 9));
      final o = tan.position + n * spread;
      final tw = 0.4 + 0.6 * math.sin(t * 20 + i * 1.7).abs();
      glowDot(c, o, (0.6 + 1.1 * hash(i + 5)) * sc, i % 3 == 0 ? _pink : const Color(0xFFDDE6FF), tw * 0.8);
    }
    // twinkling stars
    for (var i = 0; i < 60; i++) {
      final o = Offset(w * (0.12 + 0.76 * hash(i + 300)),
          h * (0.04 + 0.4 * hash(i + 400)));
      final tw = math.pow(0.5 + 0.5 * math.sin(t * 24 + i * 2.3), 2).toDouble();
      if (i % 5 == 0) {
        star4(c, o, (3 + 3 * hash(i)) * sc, const Color(0xFFFFF2D0), tw);
      } else {
        glowDot(c, o, 0.9 * sc, const Color(0xFFFFFFFF), tw * 0.9);
      }
    }
    // gold dust
    for (var i = 0; i < 30; i++) {
      final ph2 = (t * 0.6 + hash(i)) % 1.0;
      final o = Offset(w * (0.2 + 0.6 * hash(i + 50)) + math.sin(ph2 * 7 + i) * 10 * sc,
          h * (0.42 - 0.3 * ph2));
      glowDot(c, o, 1.1 * sc, _gold, math.sin(ph2 * math.pi) * 0.6);
    }
  }

  void _meteorRain(Canvas c, Size s, double sc, double t) {
    final w = s.width, h = s.height;
    for (var i = 0; i < _meteors; i++) {
      final u = i / _meteors;
      final start = 0.08 + 0.78 * math.pow(u, 0.65) + (hash(i + 2) - 0.5) * 0.02;
      const dur = 0.12;
      final lt = (t - start) / dur;
      if (lt < 0 || lt > 1.35) continue;
      final head0 = Offset(w * (0.38 + 0.5 * hash(i + 11)), h * (0.03 + 0.2 * hash(i + 22)));
      final dir = Offset(-0.78, 0.62 + 0.1 * hash(i + 5));
      final len = w * (0.26 + 0.1 * hash(i + 33));
      final k = lt.clamp(0.0, 1.0);
      final head = head0 + dir * (len * k);
      final tailLen = len * (0.4 + 0.2 * hash(i + 44));
      final tail = head - dir * math.min(tailLen, len * k + tailLen * 0.2);
      final a = (lt < 1 ? 1.0 : 1 - (lt - 1) / 0.35) * smoothstep(0, 0.1, lt);
      final col = i % 3 == 0 ? _pink : (i % 3 == 1 ? const Color(0xFFBFE2FF) : _gold);
      streak(c, tail, head, (3.2 + 1.8 * hash(i + 66)) * sc, col, a * 0.35);
      streak(c, tail, head, 1.5 * sc, col, a);
      glowDot(c, head, 1.9 * sc, const Color(0xFFFFFFFF), a);
      // sparkles shed from the tail
      for (var j = 0; j < 4; j++) {
        final f = (j + 1) / 5;
        final o = Offset.lerp(head, tail, f)!.translate(
            (hash(i * 4 + j) - 0.5) * 6 * sc, (hash(i * 4 + j + 7) - 0.5) * 6 * sc);
        glowDot(c, o, 0.8 * sc, _gold, a * (1 - f) * 0.8);
      }
    }
  }

  void _meteorPlate(Canvas c, Size s, ui.Image img, double t, double sc) {
    final fade = smoothstep(0.36, 0.5, t) * (1 - smoothstep(0.93, 1.0, t));
    if (fade <= 0.01) return;
    final w = s.width, h = s.height;
    final rw = w * 1.3 * (1 + 0.03 * t);
    final rh = rw * img.height / img.width;
    final dst = Rect.fromCenter(
        center: Offset(w * 0.5 + (t - 0.5) * 30 * sc, h * 0.21 + math.sin(t * 3) * 3 * sc),
        width: rw,
        height: rh);
    drawPlate(c, img, dst, 0.95 + 0.08 * math.sin(t * 20), fade);
  }

  void _firePlate(Canvas c, Size s, ui.Image img, double sc, double t) {
    final w = s.width, h = s.height;
    final noise = math.sin(t * 90) * 0.5 + math.sin(t * 47 + 1.3) * 0.3 +
        math.sin(t * 131) * 0.2;
    final inten = 0.65 + 0.35 * smoothstep(0, 0.4, t);
    final bright = (1.0 + 0.1 * noise) * (0.85 + 0.15 * inten);
    final rw = w * 1.02;
    final rh = rw * img.height / img.width;
    final center = Offset(w * 0.5, h * 0.58 + math.sin(t * 25) * 1.2 * sc);
    final dst = Rect.fromCenter(center: center, width: rw, height: rh);
    final fire = Offset(dst.left + rw * 0.5, dst.top + rh * 0.65);
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(math.sin(t * 6) * 0.012);
    c.translate(-center.dx, -center.dy);
    softGlow(c, fire, w * 0.5, h * 0.12, _fire2, 0.22 * inten * (1 + 0.2 * noise));
    drawPlate(c, img, dst, bright, 1.0);
    c.restore();
    // procedural flame tongues + heat glow on top of the plate's fire
    softGlow(c, fire.translate(0, -rh * 0.04), w * 0.2, h * 0.09, _fire1,
        0.22 * inten);
    _flames(c, fire.translate(0, rh * 0.02), sc * 0.5, t, inten);
    for (var i = 0; i < 50; i++) {
      final ph = (t * (1.3 + hash(i) * 0.8) + hash(i + 20)) % 1.0;
      final o = Offset(
          fire.dx + (hash(i + 5) - 0.5) * 60 * sc + math.sin(ph * 9 + i) * 16 * sc * ph,
          fire.dy - 10 * sc - ph * 230 * sc);
      glowDot(c, o, (0.9 + hash(i + 8)) * sc, mix(_fire3, _fire1, ph),
          (1 - ph) * smoothstep(0, 0.06, ph) * inten);
    }
  }
  void _fire(Canvas c, Size s, double sc, double t) {
    final w = s.width, h = s.height;
    final ctr = Offset(w * 0.5, h * 0.67);
    final inten = 0.65 + 0.35 * smoothstep(0, 0.4, t);
    // ground glow + heat haze
    softGlow(c, ctr.translate(0, 6 * sc), w * 0.32, h * 0.06, _fire2, 0.45 * inten);
    softGlow(c, ctr.translate(0, -20 * sc), w * 0.22, h * 0.12, _fire1, 0.28 * inten);

    // dancers: back half first
    final rot = t * math.pi * 2 * 1.4;
    final order = List<int>.generate(7, (i) => i)
      ..sort((a, b) => math
          .sin(rot + a * math.pi * 2 / 7)
          .compareTo(math.sin(rot + b * math.pi * 2 / 7)));
    final pts = <int, Offset>{};
    for (var i = 0; i < 7; i++) {
      final a = rot + i * math.pi * 2 / 7;
      pts[i] = Offset(ctr.dx + math.cos(a) * w * 0.27,
          ctr.dy + 8 * sc + math.sin(a) * h * 0.035);
    }
    // flames (behind front dancers, in front of back ones)
    var flamesDone = false;
    for (final i in order) {
      final a = rot + i * math.pi * 2 / 7;
      if (!flamesDone && math.sin(a) > 0) {
        _flames(c, ctr, sc, t, inten);
        flamesDone = true;
      }
      _dancer(c, pts[i]!, ctr, sc, t, i, math.sin(a));
    }
    if (!flamesDone) _flames(c, ctr, sc, t, inten);
    // hand links
    for (var i = 0; i < 7; i++) {
      final p = pts[i]!, q = pts[(i + 1) % 7]!;
      final m = Offset.lerp(p, q, 0.5)!.translate(0, -2 * sc);
      final path = Path()
        ..moveTo(p.dx, p.dy - 30 * sc)
        ..quadraticBezierTo(m.dx, m.dy - 12 * sc, q.dx, q.dy - 30 * sc);
      c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0 * sc
            ..strokeCap = StrokeCap.round
            ..blendMode = BlendMode.plus
            ..color = withA(_fire2, 0.3));
    }
    // embers
    for (var i = 0; i < 46; i++) {
      final ph = (t * (1.4 + hash(i) * 0.8) + hash(i + 20)) % 1.0;
      final o = Offset(
          ctr.dx + (hash(i + 5) - 0.5) * 50 * sc + math.sin(ph * 9 + i) * 14 * sc * ph,
          ctr.dy - 10 * sc - ph * 150 * sc);
      glowDot(c, o, (0.9 + hash(i + 8)) * sc, mix(_fire3, _fire1, ph),
          (1 - ph) * smoothstep(0, 0.06, ph) * inten);
    }
  }

  void _flames(Canvas c, Offset ctr, double sc, double t, double inten) {
    const layers = [
      [150.0, 38.0, _fire1, 0.6],
      [116.0, 28.0, _fire2, 0.78],
      [72.0, 17.0, _fire3, 0.95],
    ];
    for (var l = 0; l < 3; l++) {
      final H = layers[l][0] as double;
      final W = layers[l][1] as double;
      final col = layers[l][2] as Color;
      final al = layers[l][3] as double;
      final n = 6 - l;
      final shape = Path();
      for (var k = 0; k < n; k++) {
        final f = n == 1 ? 0.0 : k / (n - 1) * 2 - 1; // -1..1
        final seed = k + l * 10;
        final flick = 0.7 + 0.3 * math.sin(t * 55 + seed * 2.1) * math.sin(t * 31 + seed);
        final hh = H * (1 - f.abs() * 0.45) * flick * inten * sc;
        final bx = ctr.dx + f * W * 0.9 * sc;
        final sway = math.sin(t * 40 + seed * 1.3) * 5 * sc;
        final tip = Offset(bx + sway + f * 4 * sc, ctr.dy - hh);
        final half = W * 0.38 * sc;
        shape.moveTo(bx - half, ctr.dy);
        shape.cubicTo(bx - half * 1.1, ctr.dy - hh * 0.45, tip.dx - half * 0.2 + sway * 0.3,
            tip.dy + hh * 0.35, tip.dx, tip.dy);
        shape.cubicTo(tip.dx + half * 0.3, tip.dy + hh * 0.4, bx + half * 1.1,
            ctr.dy - hh * 0.45, bx + half, ctr.dy);
        shape.close();
      }
      c.drawPath(
          shape,
          Paint()
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, (3 - l) * sc)
            ..shader = ui.Gradient.linear(ctr, ctr.translate(0, -H * sc), [
              withA(col, al),
              withA(col, al * 0.6),
              withA(col, 0.05),
            ], [
              0,
              0.55,
              1
            ]));
    }
    glowDot(c, ctr.translate(0, -6 * sc), 9 * sc, _fire3, 0.8 * inten);
  }

  void _dancer(Canvas c, Offset base, Offset fire, double sc, double t, int i,
      double depth) {
    final k = (0.82 + 0.18 * depth) * sc * 1.7;
    final bob = math.sin(t * 60 + i * 1.9).abs() * 3.5 * sc;
    final p = base.translate(0, -bob);
    final lean = math.sin(t * 30 + i) * 1.5;
    final dirToFire = fire.dx > p.dx ? 1.0 : -1.0;
    final body = Path()
      ..moveTo(p.dx, p.dy)
      ..quadraticBezierTo(p.dx + lean * k, p.dy - 10 * k, p.dx + lean * k, p.dy - 20 * k);
    final legs = Path()
      ..moveTo(p.dx, p.dy - 5 * k)
      ..lineTo(p.dx - 3.5 * k, p.dy + 3 * k)
      ..moveTo(p.dx, p.dy - 5 * k)
      ..lineTo(p.dx + 3.5 * k + math.sin(t * 60 + i) * 1.5 * k, p.dy + 3 * k);
    final head = Offset(p.dx + lean * k, p.dy - 25 * k);
    final armUp = 3 * k + math.sin(t * 60 + i) * 2 * k;
    final arms = Path()
      ..moveTo(p.dx - 8 * k, p.dy - 19 * k - armUp)
      ..quadraticBezierTo(p.dx - 3 * k, p.dy - 12 * k, p.dx, p.dy - 17 * k)
      ..quadraticBezierTo(p.dx + 3 * k, p.dy - 12 * k, p.dx + 8 * k, p.dy - 19 * k - armUp);
    Paint line(double wd, Color col, {bool plus = false}) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = wd
      ..blendMode = plus ? BlendMode.plus : BlendMode.srcOver
      ..color = col;
    final dark = withA(_dark, 0.55 + 0.4 * (0.5 + 0.5 * depth));
    // rim lit by the fire (toward centre)
    c.save();
    c.translate(-dirToFire * 1.2 * k, 0);
    c.drawPath(body, line(5.2 * k, withA(_fire2, 0.85), plus: true));c.drawPath(arms, line(1.8 * k, withA(_fire2, 0.8), plus: true));
    c.drawPath(legs, line(2.8 * k, withA(_fire2, 0.7), plus: true));
    c.drawCircle(head, 4.4 * k, Paint()..color = withA(_fire3, 0.8)..blendMode = BlendMode.plus);
    c.restore();
    c.drawPath(body, line(4.8 * k, dark));c.drawPath(arms, line(1.5 * k, dark));
    c.drawPath(legs, line(2.4 * k, dark));
    c.drawCircle(head, 4.1 * k, Paint()..color = dark);
  }
}







