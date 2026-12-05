import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

// ───────────────────────────── BICYCLE ─────────────────────────────

class BicycleScene extends VfxScene {
  static const _mint = Color(0xFF9FF5D6);
  static const _rose = Color(0xFFF2B8A2);
  static const _pink = Color(0xFFFFA6C9);
  static const _gold = Color(0xFFFFE6A8);

  Offset _pos(double t, Size s) {
    final e = t; // linear glide feels like riding
    return Offset(lerp(s.width * 0.1, s.width * 0.9, e),
        s.height * 0.46 + math.sin(e * math.pi * 3) * s.height * 0.022);
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    final sc = size.width / 400;
    final pos = _pos(t, size);

    // stardust trail
    const n = 70;
    for (var i = 0; i < n; i++) {
      final birth = t - (i / n) * 0.42;
      final age = (t - birth) / 0.42;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final drift = Offset((hash(i) - 0.5) * 16 * age * sc,
          (hash(i + 31) - 0.3) * 30 * age * sc + 26 * sc);
      final o = b.translate(-36 * sc, 8 * sc) + drift;
      final tw = 0.45 + 0.55 * math.sin(t * 38 + i * 2.1).abs();
      final a = (1 - age) * tw;
      final col = i % 3 == 0 ? _gold : (i % 3 == 1 ? _mint : _pink);
      if (i % 4 == 0) {
        star4(canvas, o, (3 + 4 * hash(i + 7)) * sc, col, a);
      } else {
        glowDot(canvas, o, (0.9 + 1.6 * hash(i + 3)) * sc, col, a * 0.9);
      }
    }
    // long soft ribbon behind
    final trail = Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.linear(pos.translate(-190 * sc, 0),
          pos.translate(-30 * sc, 0), [
        withA(_mint, 0),
        withA(_pink, 0.10),
        withA(_gold, 0.22),
      ], [
        0,
        0.6,
        1
      ]);
    canvas.drawOval(
        Rect.fromCenter(
            center: pos.translate(-110 * sc, 8 * sc),
            width: 170 * sc,
            height: 26 * sc),
        trail);

    // ground shadow glow
    softGlow(canvas, pos.translate(0, 38 * sc), 90 * sc, 12 * sc, _mint, 0.45);
    softGlow(canvas, pos, 120 * sc, 90 * sc, _pink, 0.16);

    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.scale(sc * 1.35);
    _bike(canvas, t);
    canvas.restore();
  }

  void _bike(Canvas c, double t) {
    const rw = Offset(-40, 0), fw = Offset(40, 0);
    const bb = Offset(-4, 2), seat = Offset(-16, -34), head = Offset(28, -32);
    const r = 30.0;
    final spin = t * math.pi * 2 * 9;

    Paint stroke(double w, Color col, double a, {double blur = 0}) => Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w
      ..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null
      ..color = withA(col, a);

    // wheels
    final wheels = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r))
      ..addOval(Rect.fromCircle(center: fw, radius: r));
    c.drawPath(wheels, stroke(9, _mint, 0.35, blur: 6));
    c.drawPath(wheels, stroke(3.0, _mint, 0.75));
    c.drawPath(wheels, stroke(0.9, const Color(0xFFFFFFFF), 0.5));
    // tyre inner
    final inner = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r - 4))
      ..addOval(Rect.fromCircle(center: fw, radius: r - 4));
    c.drawPath(inner, stroke(0.7, _pink, 0.5));
    // spokes
    final sp = Path();
    for (final hub in [rw, fw]) {
      for (var i = 0; i < 18; i++) {
        final a = spin + i * math.pi * 2 / 18;
        sp.moveTo(hub.dx + math.cos(a) * 3, hub.dy + math.sin(a) * 3);
        sp.lineTo(hub.dx + math.cos(a) * (r - 3), hub.dy + math.sin(a) * (r - 3));
      }
    }
    c.drawPath(sp, stroke(0.7, const Color(0xFFD8FFF0), 0.55));
    // motion blur ghost of spokes
    c.drawCircle(rw, r - 5, stroke(5, _mint, 0.06));
    c.drawCircle(fw, r - 5, stroke(5, _mint, 0.06));
    glowDot(c, rw, 2.6, _gold, 0.9);
    glowDot(c, fw, 2.6, _gold, 0.9);

    // frame
    final frame = Path()
      ..moveTo(rw.dx, rw.dy)
      ..lineTo(bb.dx, bb.dy)
      ..lineTo(seat.dx, seat.dy)
      ..lineTo(rw.dx, rw.dy)
      ..moveTo(seat.dx, seat.dy)
      ..lineTo(head.dx, head.dy)
      ..lineTo(bb.dx, bb.dy)
      ..moveTo(head.dx, head.dy)
      ..lineTo(fw.dx, fw.dy)
      ..moveTo(head.dx - 3, head.dy - 9)
      ..lineTo(head.dx + 3, head.dy + 2)
      ..moveTo(head.dx - 6, head.dy - 9)
      ..lineTo(head.dx + 8, head.dy - 10)
      ..moveTo(seat.dx - 8, seat.dy - 3)
      ..lineTo(seat.dx + 6, seat.dy - 3);
    final fb = Rect.fromLTWH(-45, -45, 95, 50);
    final grad = ui.Gradient.linear(fb.topLeft, fb.bottomRight,
        [_rose, const Color(0xFFFFE0D0), _mint], [0, 0.5, 1]);
    c.drawPath(frame, stroke(9, _rose, 0.22, blur: 6));
    c.drawPath(frame, stroke(4.4, _rose, 1)..shader = grad..blendMode = BlendMode.srcOver);
    c.drawPath(
        frame.shift(const Offset(-0.8, -1.1)),
        stroke(1.0, const Color(0xFFFFFFFF), 0.45)); // specular rim
    // crank + pedals
    final ca = -spin * 0.5;
    final p1 = bb + Offset(math.cos(ca), math.sin(ca)) * 8;
    final p2 = bb - Offset(math.cos(ca), math.sin(ca)) * 8;
    c.drawLine(p1, p2, stroke(2, _gold, 0.9));
    glowDot(c, bb, 3, _gold, 0.9);
    glowDot(c, p1, 1.8, _pink, 0.8);
    glowDot(c, p2, 1.8, _pink, 0.8);

    // basket with glowing flowers
    final basket = RRect.fromRectAndRadius(
        const Rect.fromLTWH(34, -30, 24, 15), const Radius.circular(3));
    c.drawRRect(basket, stroke(5, _gold, 0.3, blur: 4));
    c.drawRRect(basket, stroke(1.6, _gold, 0.95));
    for (var i = 0; i < 4; i++) {
      c.drawLine(Offset(40.0 + i * 5, -30), Offset(40.0 + i * 5, -15),
          stroke(0.6, _gold, 0.5));
    }
    const fl = [_pink, Color(0xFFFFFFFF), Color(0xFFFFD0E6), Color(0xFFFFC2A0)];
    for (var i = 0; i < 6; i++) {
      final o = Offset(38.0 + i * 3.8, -33 + math.sin(t * 20 + i) * 0.8);
      glowDot(c, o, 3.4, fl[i % 4], 0.55 + 0.4 * math.sin(t * 25 + i).abs());
    }
  }
}

// ───────────────────────────── FIREWORKS ─────────────────────────────

class _Shell {
  const _Shell(this.t0, this.fx, this.fy, this.kind, this.c1, this.c2);
  final double t0, fx, fy;
  final int kind; // 0 peony 1 chrysanthemum 2 willow 3 ring
  final Color c1, c2;
}

class FireworksScene extends VfxScene {
  static const _cyan = Color(0xFF55E6FF);
  static const _mag = Color(0xFFFF4FD8);
  static const _gold = Color(0xFFFFC85A);
  static const _white = Color(0xFFFFF4D6);

  static const _shells = [
    _Shell(0.04, 0.50, 0.30, 0, _gold, _white),
    _Shell(0.20, 0.30, 0.40, 1, _cyan, _white),
    _Shell(0.36, 0.70, 0.34, 2, _gold, Color(0xFFFFE9B0)),
    _Shell(0.52, 0.44, 0.50, 3, _mag, _cyan),
  ];
  static const _rise = 0.10;
  static const _life = 0.34;
  static const _sparks = 120;

  @override
  void paint(Canvas canvas, Size size, double t) {
    final sc = size.width / 400;
    for (var si = 0; si < _shells.length; si++) {
      final s = _shells[si];
      final lt = t - s.t0;
      if (lt < 0) continue;
      final target = Offset(size.width * s.fx, size.height * s.fy);
      final start = Offset(size.width * (0.5 + (s.fx - 0.5) * 0.35),
          size.height * 0.72);
      if (lt < _rise) {
        final u = lt / _rise;
        final e = 1 - math.pow(1 - u, 2).toDouble();
        final head = Offset.lerp(start, target, e)!
            .translate(math.sin(u * 14 + si) * 3 * sc, 0);
        for (var k = 0; k < 18; k++) {
          final kk = k / 18;
          final eu = (e - kk * 0.2).clamp(0.0, 1.0);
          final o = Offset.lerp(start, target, eu)!.translate(
              (hash(k + si * 50) - 0.5) * 8 * sc * kk, kk * 4 * sc);
          glowDot(canvas, o, (2.2 - kk * 1.4) * sc, _gold, (1 - kk) * 0.9);
        }
        glowDot(canvas, head, 3.2 * sc, _white, 1);
        continue;
      }
      final bt = (lt - _rise) / _life; // 0..1 burst age
      if (bt > 1) continue;
      // flash
      final core = 0.22 + 0.78 * smoothstep(0, 0.2, bt);
      softGlow(canvas, target, 230 * sc, 230 * sc, s.c1,
          0.28 * math.exp(-bt * 9) * (1 - bt));
      softGlow(canvas, target, 90 * sc, 90 * sc, _white,
          0.22 * math.exp(-bt * 20));
      _burst(canvas, target, sc, s, si, bt, core);
    }
    // drifting embers
    for (var i = 0; i < 26; i++) {
      final st = hash(i + 700) * 0.7 + 0.1;
      final age = (t - st) / 0.3;
      if (age < 0 || age > 1) continue;
      final o = Offset(
          size.width * (0.22 + 0.56 * hash(i + 10)) +
              math.sin(t * 6 + i) * 8 * sc,
          size.height * (0.28 + 0.2 * hash(i + 20)) + age * 90 * sc);
      glowDot(canvas, o, 1.4 * sc, _gold, (1 - age) * 0.7);
    }
  }

  void _burst(Canvas c, Offset ctr, double sc, _Shell s, int si, double bt, double core) {
    final maxR = (s.kind == 1 ? 170 : 150) * sc;
    final grav = (s.kind == 2 ? 95 : 42) * sc;
    final decay = s.kind == 2 ? 2.4 : 3.6;
    for (var i = 0; i < _sparks; i++) {
      final seed = si * 1000 + i;
      double ang, sp;
      if (s.kind == 3) {
        ang = i / _sparks * math.pi * 2;
        sp = 0.85 + (i % 2) * 0.1;
      } else {
        ang = hash(seed) * math.pi * 2;
        sp = math.sqrt(hash(seed + 11)) * (s.kind == 1 ? 1.0 : 0.9) + 0.1;
        if (s.kind == 0 && i % 2 == 0) sp = 0.95;
      }
      final tilt = 0.55 + 0.45 * hash(seed + 5);
      // spherical projection: y compressed by random elevation
      double pos(double u) => (1 - math.exp(-u * decay)) * maxR * sp;
      Offset at(double u) {
        final r = pos(u);
        return ctr.translate(math.cos(ang) * r,
            math.sin(ang) * r * tilt + grav * u * u);
      }

      final life = s.kind == 2 ? 1.0 : 0.75 + 0.25 * hash(seed + 3);
      final a = 1 - smoothstep(0.35 * life, life, bt);
      if (a <= 0.01) continue;
      final head = at(bt);
      final col = mix(s.c1, s.c2, i % 3 == 0 ? 0.8 : hash(seed + 8) * 0.4);
      // tail
      streak(c, at((bt - 0.16).clamp(0, 1)), head, (2.2 + 1.6 * a) * sc, col,
          a * 0.7 * core);
      final tw = s.kind == 1 ? 0.6 + 0.4 * math.sin(bt * 50 + i) : 1.0;
      glowDot(c, head, 2.4 * sc, col, a * tw * 0.8 * core);
      // secondary crackle
      if (i % 4 == 0 && bt > 0.45 && bt < 0.95) {
        final cr = 0.5 + 0.5 * math.sin(bt * 70 + i * 3);
        if (cr > 0.6) star4(c, head.translate(2 * sc, 3 * sc), 4 * sc, _white, a * cr);
      }
    }
  }
}





