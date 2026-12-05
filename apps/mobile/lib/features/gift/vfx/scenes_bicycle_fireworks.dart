import '../gift_density_governor.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

// ───────────────────────────── BICYCLE (5 s) ─────────────────────────────

class BicycleScene extends VfxScene {
  static const _mint = Color(0xFF9FF5D6);
  static const _rose = Color(0xFFF2B8A2);
  static const _pink = Color(0xFFFF9EC6);
  static const _gold = Color(0xFFFFE6A8);

  Offset _pos(double t, Size s) {
    final eased = lerp(t, smoothstep(0.0, 1.0, t), 0.25);
    return Offset(
      lerp(s.width * 0.11, s.width * 0.89, eased),
      s.height * 0.48 + math.sin(eased * math.pi * 3) * s.height * 0.022,
    );
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    final sc = size.width / 400.0;
    final pos = _pos(t, size);

    // 1. Rainbow-mint & rose-gold stardust wake
    const n = 84;
    for (var i = 0; i < n; i++) {
      final birth = t - (i / n) * 0.45;
      final age = (t - birth) / 0.45;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final drift = Offset(
        (hash(i) - 0.5) * 18 * age * sc,
        (hash(i + 31) - 0.35) * 32 * age * sc + 24 * sc,
      );
      final o = b.translate(-38 * sc, 8 * sc) + drift;
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 36 + i * 2.1));
      final a = (1 - age) * tw;
      final col = i % 3 == 0 ? _gold : (i % 3 == 1 ? _mint : _pink);
      if (i % 4 == 0) {
        star4(canvas, o, (3.2 + 4.0 * hash(i + 7)) * sc, col, a);
      } else {
        glowDot(canvas, o, (0.95 + 1.6 * hash(i + 3)) * sc, col, a * 0.92);
      }
    }

    // 2. 18 Fluttering rose petals drifting from the front flower basket!
    for (var p = 0; p < 18; p++) {
      final birth = t - ((p / 18.0) * 0.38 + 0.02);
      final age = (t - birth) / 0.38;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final px = b.dx + (42 - age * 145) * sc + math.sin(age * 9 + p) * 6 * sc;
      final py = b.dy + (-36 + age * 46) * sc + math.cos(age * 11 + p) * 8 * sc;
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(age * 8 + p * 1.4);
      canvas.scale(sc, sc * (0.45 + 0.55 * math.sin(t * 16 + p).abs()));
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 7.5, height: 4.2),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(p.isEven ? _pink : _gold, (1 - age) * 0.85),
      );
      canvas.restore();
    }

    // 3. Silky glowing aurora trail ribbon behind rear wheel
    final trail = Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.linear(
        pos.translate(-205 * sc, 0),
        pos.translate(-28 * sc, 0),
        [withA(_mint, 0), withA(_pink, 0.14), withA(_gold, 0.26)],
        const [0, 0.6, 1],
      );
    canvas.drawOval(
      Rect.fromCenter(center: pos.translate(-115 * sc, 9 * sc), width: 185 * sc, height: 28 * sc),
      trail,
    );

    // Ground reflection & romantic aura
    softGlow(canvas, pos.translate(0, 39 * sc), 96 * sc, 13 * sc, _mint, 0.48);
    softGlow(canvas, pos.translate(0, -16 * sc), 125 * sc, 95 * sc, _pink, 0.18);

    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.scale(sc * 1.32);
    _bikeAndRider(canvas, t);
    canvas.restore();
  }

  void _bikeAndRider(Canvas c, double t) {
    const rw = Offset(-40, 0), fw = Offset(40, 0);
    const bb = Offset(-4, 2), seat = Offset(-16, -34), headTube = Offset(28, -32);
    const r = 30.0;
    final spin = t * math.pi * 2 * 9;
    final ca = spin * 0.5; // crank rotation

    Paint stroke(double w, Color col, double a, {double blur = 0, BlendMode mode = BlendMode.plus}) => pooledPaint()
      ..blendMode = mode
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w
      ..maskFilter = blur > 0 ? blurMask(blur) : null
      ..color = withA(col, a);

    // Warm vintage headlight beam shining ahead
    final lamp = Offset(headTube.dx + 6, headTube.dy - 2);
    final beam = Path()
      ..moveTo(lamp.dx, lamp.dy - 2)
      ..lineTo(lamp.dx + 68, lamp.dy - 18)
      ..lineTo(lamp.dx + 68, lamp.dy + 22)
      ..lineTo(lamp.dx, lamp.dy + 2)
      ..close();
    c.drawPath(
      beam,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          lamp,
          lamp.translate(68, 2),
          [withA(_gold, 0.34), withA(_gold, 0.0)],
        ),
    );
    glowDot(c, lamp, 2.8, const Color(0xFFFFFFFF), 0.95);

    // Pedals
    final pFar = bb + Offset(math.cos(ca + math.pi), math.sin(ca + math.pi)) * 8.5;
    final pNear = bb + Offset(math.cos(ca), math.sin(ca)) * 8.5;

    // Rider's far leg (behind bicycle frame!)
    final hip = seat.translate(-1.5, -6.5);
    Offset solveKnee(Offset h, Offset foot) {
      final mid = Offset.lerp(h, foot, 0.5)!;
      return mid.translate(8.5, -4.5); // knee bends forward toward handlebars!
    }

    final kneeFar = solveKnee(hip, pFar);
    c.drawPath(
      Path()
        ..moveTo(hip.dx, hip.dy)
        ..quadraticBezierTo(kneeFar.dx, kneeFar.dy, pFar.dx, pFar.dy),
      stroke(3.2, const Color(0xFFD99AB8), 0.72, mode: BlendMode.srcOver),
    );

    // Glowing vintage wheels + spokes
    final wheels = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r))
      ..addOval(Rect.fromCircle(center: fw, radius: r));
    c.drawPath(wheels, stroke(9, _mint, 0.36, blur: 6));
    c.drawPath(wheels, stroke(3.0, _mint, 0.80));
    c.drawPath(wheels, stroke(0.9, const Color(0xFFFFFFFF), 0.55));
    final inner = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r - 4))
      ..addOval(Rect.fromCircle(center: fw, radius: r - 4));
    c.drawPath(inner, stroke(0.75, _pink, 0.55));

    final sp = Path();
    for (final hub in [rw, fw]) {
      for (var i = 0; i < 18; i++) {
        final a = spin + i * math.pi * 2 / 18;
        sp.moveTo(hub.dx + math.cos(a) * 3, hub.dy + math.sin(a) * 3);
        sp.lineTo(hub.dx + math.cos(a) * (r - 3), hub.dy + math.sin(a) * (r - 3));
      }
    }
    c.drawPath(sp, stroke(0.7, const Color(0xFFD8FFF0), 0.55));
    glowDot(c, rw, 2.6, _gold, 0.9);
    glowDot(c, fw, 2.6, _gold, 0.9);

    // Classic step-through vintage frame
    final frame = Path()
      ..moveTo(rw.dx, rw.dy)
      ..lineTo(bb.dx, bb.dy)
      ..lineTo(seat.dx, seat.dy)
      ..lineTo(rw.dx, rw.dy)
      ..moveTo(seat.dx, seat.dy + 7)
      ..quadraticBezierTo(6, -12, headTube.dx, headTube.dy + 2)
      ..moveTo(headTube.dx, headTube.dy)
      ..lineTo(bb.dx, bb.dy)
      ..moveTo(headTube.dx, headTube.dy)
      ..lineTo(fw.dx, fw.dy)
      ..moveTo(headTube.dx - 3, headTube.dy - 10)
      ..lineTo(headTube.dx + 2, headTube.dy + 1)
      ..moveTo(headTube.dx - 8, headTube.dy - 10)
      ..quadraticBezierTo(headTube.dx - 2, headTube.dy - 12, headTube.dx + 4, headTube.dy - 9)
      ..moveTo(seat.dx - 7, seat.dy - 3)
      ..lineTo(seat.dx + 6, seat.dy - 3);
    const fb = Rect.fromLTWH(-45, -45, 95, 50);
    final grad = ui.Gradient.linear(
      fb.topLeft,
      fb.bottomRight,
      [_rose, const Color(0xFFFFE4D6), _mint],
      const [0, 0.5, 1],
    );
    c.drawPath(frame, stroke(9, _rose, 0.24, blur: 6));
    c.drawPath(frame, stroke(4.2, _rose, 1, mode: BlendMode.srcOver)..shader = grad);
    c.drawPath(frame.shift(const Offset(-0.7, -1.0)), stroke(1.0, const Color(0xFFFFFFFF), 0.48));

    // Graceful cyclist girl (flowing sundress, pedaling near leg, hair & long silk scarf!)
    final bob = math.sin(ca * 2) * 1.1;
    final shoulder = Offset(-6.5, -56.5 + bob);
    final riderHead = Offset(-2.0, -65.5 + bob);
    final hands = Offset(headTube.dx - 6.5, headTube.dy - 10.5);

    // Billowing pastel-rose skirt over the saddle
    final skirtSway = math.sin(t * 28) * 2.5;
    final skirt = Path()
      ..moveTo(shoulder.dx - 3, shoulder.dy + 8)
      ..cubicTo(-22, -40, -34 + skirtSway, -24, -30 + skirtSway, -17)
      ..quadraticBezierTo(-16, -15 + bob, -4, -22)
      ..lineTo(shoulder.dx + 3.5, shoulder.dy + 8)
      ..close();
    c.drawPath(
      skirt,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          shoulder,
          const Offset(-20, -15),
          [const Color(0xFFFFF2F7), const Color(0xFFFF9EC6), const Color(0xFFD472A8)],
          const [0.0, 0.6, 1.0],
        ),
    );

    // Near pedaling leg + dainty slipper
    final kneeNear = solveKnee(hip, pNear);
    c.drawPath(
      Path()
        ..moveTo(hip.dx + 1, hip.dy + 2)
        ..quadraticBezierTo(kneeNear.dx, kneeNear.dy, pNear.dx, pNear.dy),
      stroke(3.3, const Color(0xFFFFDFD6), 0.95, mode: BlendMode.srcOver),
    );
    glowDot(c, pNear, 2.0, _gold, 0.9);
    c.drawLine(pFar, pNear, stroke(2.0, _gold, 0.9));
    glowDot(c, bb, 3.0, _gold, 0.95);

    // Blouse torso + graceful arms reaching handlebars
    c.drawPath(
      Path()
        ..moveTo(shoulder.dx, shoulder.dy)
        ..lineTo(hip.dx + 1, hip.dy),
      stroke(6.2, const Color(0xFFFFF5FA), 0.96, mode: BlendMode.srcOver),
    );
    final elbow = Offset.lerp(shoulder, hands, 0.52)!.translate(0, 3.2);
    c.drawPath(
      Path()
        ..moveTo(shoulder.dx + 1, shoulder.dy + 1.5)
        ..quadraticBezierTo(elbow.dx, elbow.dy, hands.dx, hands.dy),
      stroke(2.6, const Color(0xFFFFE6DE), 0.95, mode: BlendMode.srcOver),
    );

    // Long fluttering golden-rose silk scarf streaming behind in the breeze!
    final w1 = math.sin(t * 32) * 4.5;
    final w2 = math.cos(t * 26) * 6.5;
    final scarf = Path()
      ..moveTo(shoulder.dx - 1, shoulder.dy - 1.5)
      ..cubicTo(-24, shoulder.dy - 5 + w1, -44, shoulder.dy + 2 - w1, -64, shoulder.dy - 3 + w2);
    c.drawPath(scarf, stroke(4.5, _pink, 0.35, blur: 3));
    c.drawPath(scarf, stroke(2.2, _gold, 0.90));

    // Flowing dark silk hair & sunlit head with straw sun-hat ribbon
    final hair = Path()
      ..moveTo(riderHead.dx - 2, riderHead.dy - 2)
      ..cubicTo(-14, riderHead.dy + 1, -24, riderHead.dy + 6 + w1 * 0.5, -33, riderHead.dy + 9 - w1 * 0.4);
    c.drawPath(hair, stroke(4.0, const Color(0xFF281838), 0.95, mode: BlendMode.srcOver));
    c.drawCircle(riderHead, 5.2, pooledPaint()..color = const Color(0xFFFFE8DF));
    // Cute woven sun-hat with pink ribbon
    c.drawOval(
      Rect.fromCenter(center: riderHead.translate(-1.2, -3.6), width: 15.5, height: 4.2),
      pooledPaint()..color = const Color(0xFFF6D9A8),
    );
    c.drawArc(
      Rect.fromCenter(center: riderHead.translate(-1.0, -3.8), width: 9.5, height: 6.5),
      math.pi,
      math.pi,
      true,
      pooledPaint()..color = const Color(0xFFFFEAC2),
    );

    // Wicker front basket overflowing with glowing roses
    final basket = RRect.fromRectAndRadius(
      const Rect.fromLTWH(33, -31, 24, 15),
      const Radius.circular(3.5),
    );
    c.drawRRect(basket, stroke(5, _gold, 0.32, blur: 4));
    c.drawRRect(basket, stroke(1.7, _gold, 0.95));
    for (var i = 0; i < 4; i++) {
      c.drawLine(Offset(39.0 + i * 5, -31), Offset(39.0 + i * 5, -16), stroke(0.65, _gold, 0.55));
    }
    const fl = [_pink, Color(0xFFFFFFFF), Color(0xFFFF7EB6), _gold];
    for (var i = 0; i < 7; i++) {
      final o = Offset(36.5 + i * 3.2, -34 + math.sin(t * 22 + i) * 1.0);
      glowDot(c, o, 3.6, fl[i % 4], 0.65 + 0.35 * (0.5 + 0.5 * math.sin(t * 24 + i)));
    }
  }
}

// ───────────────────────────── FIREWORKS (7 s) ─────────────────────────────

class _Shell {
  const _Shell(this.t0, this.fx, this.fy, this.kind, this.c1, this.c2);
  final double t0, fx, fy;
  // 0: peony, 1: chrysanthemum, 2: golden willow, 3: double Saturn ring, 4: rose heart
  final int kind;
  final Color c1, c2;
}

class FireworksScene extends VfxScene {
  static const _cyan = Color(0xFF55E6FF);
  static const _mag = Color(0xFFFF5CE0);
  static const _rose = Color(0xFFFF6B9D);
  static const _gold = Color(0xFFFFCC5C);
  static const _mint = Color(0xFF6EFFC8);
  static const _white = Color(0xFFFFF6DE);

  static const _shells = [
    _Shell(0.03, 0.50, 0.30, 0, _gold, _white),
    _Shell(0.14, 0.28, 0.38, 1, _cyan, _mint),
    _Shell(0.25, 0.72, 0.34, 4, _rose, _white), // romantic glowing heart shell!
    _Shell(0.37, 0.42, 0.26, 2, _gold, Color(0xFFFFEAB5)),
    _Shell(0.49, 0.66, 0.44, 3, _mag, _cyan),
    _Shell(0.60, 0.32, 0.32, 1, _rose, _gold),
    _Shell(0.70, 0.50, 0.24, 2, _gold, _white), // grand golden willow crown!
    _Shell(0.73, 0.50, 0.36, 4, _mag, _gold),   // twin finale heart!
  ];
  static const _rise = 0.09;
  static const _life = 0.28;
  static const _sparks = 112;

  @override
  void paint(Canvas canvas, Size size, double t) {
    final sc = size.width / 400.0;
    for (var si = 0; si < _shells.length; si++) {
      final s = _shells[si];
      final lt = t - s.t0;
      if (lt < 0) continue;
      final target = Offset(size.width * s.fx, size.height * s.fy);
      final start = Offset(size.width * (0.5 + (s.fx - 0.5) * 0.35), size.height * 0.74);
      if (lt < _rise) {
        final u = lt / _rise;
        final e = 1 - math.pow(1 - u, 2).toDouble();
        final head = Offset.lerp(start, target, e)!.translate(math.sin(u * 18 + si) * 3.5 * sc, 0);
        for (var k = 0; k < 18; k++) {
          final kk = k / 18.0;
          final eu = (e - kk * 0.22).clamp(0.0, 1.0);
          final o = Offset.lerp(start, target, eu)!.translate(
            math.sin(eu * 24 + si) * 3 * sc + (hash(k + si * 50) - 0.5) * 6 * sc * kk,
            kk * 4 * sc,
          );
          glowDot(canvas, o, (2.3 - kk * 1.4) * sc, _gold, (1 - kk) * 0.92);
        }
        star4(canvas, head, 4.5 * sc, _white, 1.0);
        continue;
      }
      final bt = (lt - _rise) / _life;
      if (bt > 1) continue;
      final core = 0.24 + 0.76 * smoothstep(0, 0.18, bt);
      softGlow(canvas, target, 235 * sc, 235 * sc, s.c1, 0.28 * math.exp(-bt * 8) * (1 - bt));
      softGlow(canvas, target, 92 * sc, 92 * sc, _white, 0.24 * math.exp(-bt * 18));

      // Expanding shockwave halo on detonation
      if (bt < 0.45) {
        final st = bt / 0.45;
        canvas.drawCircle(
          target,
          (14 + 125 * st) * sc,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.4 * (1 - st) + 0.4) * sc
            ..color = withA(s.c2, 0.42 * (1 - st)),
        );
      }
      _burst(canvas, target, sc, s, si, bt, core);
    }

    // Floating golden brocade embers
    for (var i = 0; i < GiftDensityGovernor.instance.scale(34); i++) {
      final st = hash(i + 700) * 0.72 + 0.08;
      final age = (t - st) / 0.28;
      if (age < 0 || age > 1) continue;
      final o = Offset(
        size.width * (0.20 + 0.60 * hash(i + 10)) + math.sin(t * 7 + i) * 9 * sc,
        size.height * (0.24 + 0.24 * hash(i + 20)) + age * 92 * sc,
      );
      glowDot(canvas, o, 1.45 * sc, _gold, (1 - age) * 0.75);
    }
  }

  void _burst(Canvas c, Offset ctr, double sc, _Shell s, int si, double bt, double core) {
    final maxR = (s.kind == 2 ? 178 : (s.kind == 1 ? 168 : 148)) * sc;
    final grav = (s.kind == 2 ? 105 : 40) * sc;
    final decay = s.kind == 2 ? 2.3 : 3.6;

    for (var i = 0; i < _sparks; i++) {
      final seed = si * 1000 + i;
      final aParam = i / _sparks * math.pi * 2;
      double dx, dy;

      if (s.kind == 4) {
        // Parametric glowing heart shell!
        final hx = 16 * math.pow(math.sin(aParam), 3).toDouble();
        final hy = -(13 * math.cos(aParam) -
            5 * math.cos(2 * aParam) -
            2 * math.cos(3 * aParam) -
            math.cos(4 * aParam));
        final spread = 0.88 + 0.16 * hash(seed + 9);
        dx = (hx / 17.0) * spread;
        dy = (hy / 17.0) * spread;
      } else if (s.kind == 3) {
        // Double Saturn ring + central sphere
        if (i % 3 == 0) {
          final ang = hash(seed) * math.pi * 2;
          final sp = 0.45 * math.sqrt(hash(seed + 4));
          dx = math.cos(ang) * sp;
          dy = math.sin(ang) * sp;
        } else {
          dx = math.cos(aParam) * 1.05;
          dy = math.sin(aParam) * 0.36 + math.cos(aParam) * 0.18;
        }
      } else {
        final ang = hash(seed) * math.pi * 2;
        var sp = math.sqrt(hash(seed + 11)) * (s.kind == 1 ? 1.0 : 0.92) + 0.1;
        if (s.kind == 0 && i.isEven) sp = 0.96;
        final tilt = 0.58 + 0.42 * hash(seed + 5);
        dx = math.cos(ang) * sp;
        dy = math.sin(ang) * sp * tilt;
      }

      double radAt(double u) => (1 - math.exp(-u * decay)) * maxR;
      Offset at(double u) {
        final r = radAt(u);
        return ctr.translate(dx * r, dy * r + grav * u * u);
      }

      final life = s.kind == 2 ? 1.0 : 0.76 + 0.24 * hash(seed + 3);
      final a = 1 - smoothstep(0.34 * life, life, bt);
      if (a <= 0.01) continue;
      final head = at(bt);
      final col = mix(s.c1, s.c2, i % 3 == 0 ? 0.82 : hash(seed + 8) * 0.42);
      final tailBack = s.kind == 2 ? 0.22 : 0.15;
      streak(c, at((bt - tailBack).clamp(0, 1)), head, (2.1 + 1.5 * a) * sc, col, a * 0.72 * core);
      final tw = s.kind == 1 ? 0.55 + 0.45 * math.sin(bt * 52 + i) : 1.0;
      glowDot(c, head, 2.35 * sc, col, a * tw * 0.82 * core);

      if (i % 4 == 0 && bt > 0.42 && bt < 0.95) {
        final cr = 0.5 + 0.5 * math.sin(bt * 72 + i * 3);
        if (cr > 0.58) star4(c, head.translate(2 * sc, 2.5 * sc), 4.2 * sc, _white, a * cr);
      }
    }
  }
}
