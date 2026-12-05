import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'plates.dart';
import 'vfx_common.dart';

/// Ultimate VIP 15 s VFX — "Vũ Điệu Sao Băng (VIP)".
///
/// Renders 8 fluidly animated circle dancers (articulated stepping legs,
/// billowing multi-layer skirts, flowing hair & silk scarves, joined hands
/// rising/dipping in a wave) orbiting in 3D perspective around a roaring
/// multi-layer bonfire, beneath an undulating Aurora Borealis, rotating sacred
/// astrolabe star-ring, 92 multi-hued meteors, rising sky-lanterns, and a
/// 12-ray supernova finale.
class CampfireMeteorScene extends VfxScene {
  static const _fire1 = Color(0xFFFF3D14);
  static const _fire2 = Color(0xFFFF9626);
  static const _fire3 = Color(0xFFFFE48F);
  static const _fireCore = Color(0xFFFFFBE6);
  static const _gold = Color(0xFFFFD478);
  static const _violet = Color(0xFF8E62FF);
  static const _blue = Color(0xFF54B4FF);
  static const _auroraMint = Color(0xFF56F2C4);
  static const _pink = Color(0xFFFF7EC8);
  static const _dark = Color(0xFF13091E);

  static const int _dancerCount = 8;
  static const int _meteors = 92;
  static const double _tau = math.pi * 2;

  @override
  double get vignetteRadius => 0.91;

  @override
  void paint(Canvas canvas, Size size, double t) {
    final sc = size.width / 400.0;
    final mp = PlateCache.peek(PlateCache.meteor);
    if (mp == null) PlateCache.ensure(PlateCache.meteor);

    _skyAndAurora(canvas, size, sc, t, mp != null);
    if (mp != null) _meteorPlate(canvas, size, mp, t, sc);
    _astrolabeRing(canvas, size, sc, t);
    _skyLanterns(canvas, size, sc, t);
    _meteorRain(canvas, size, sc, t);
    _bonfireDanceStage(canvas, size, sc, t);
    _finaleSupernova(canvas, size, sc, t);
  }

  // ─────────────────────── 1. COSMOS & AURORA BOREALIS ───────────────────────

  void _skyAndAurora(Canvas c, Size s, double sc, double t, bool hasPlate) {
    final w = s.width, h = s.height;
    // Deep cosmic nebula washes
    softGlow(c, Offset(w * 0.48, h * 0.23), w * 0.56, h * 0.21, _violet, 0.16);
    softGlow(c, Offset(w * 0.34, h * 0.18), w * 0.36, h * 0.14, _blue, 0.11);
    softGlow(c, Offset(w * 0.66, h * 0.27), w * 0.34, h * 0.13, _pink, 0.11);

    // 3-curtain undulating Aurora Borealis
    final auroraCols = [_auroraMint, _blue, _pink];
    for (var cur = 0; cur < 3; cur++) {
      final baseY = h * (0.14 + cur * 0.045);
      final col = auroraCols[cur];
      final path = Path()..moveTo(w * 0.08, baseY + 12 * sc);
      for (var step = 0; step <= 24; step++) {
        final u = step / 24.0;
        final x = w * (0.08 + 0.84 * u);
        final y = baseY +
            math.sin(u * 5.5 + t * _tau * 2 + cur * 1.3) * 14 * sc +
            math.cos(u * 9.0 - t * _tau * 3 + cur) * 6 * sc;
        path.lineTo(x, y);
      }
      c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (22 - cur * 4) * sc
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 9 * sc)
          ..color = withA(col, 0.095 - cur * 0.015),
      );
    }

    // Swirling Milky Way silk ribbon
    final ph = t * _tau;
    final ribbonK = hasPlate ? 0.52 : 1.0;
    final path = Path()..moveTo(w * 0.10, h * 0.34);
    path.cubicTo(
      w * 0.30,
      h * (0.11 + 0.02 * math.sin(ph)),
      w * 0.56,
      h * (0.35 + 0.02 * math.cos(ph)),
      w * 0.90,
      h * 0.12,
    );
    final widths = [32.0, 18.0, 8.0, 2.6];
    final cols = [_violet, _blue, _pink, const Color(0xFFFFFFFF)];
    final alp = [0.15, 0.18, 0.18, 0.15];
    for (var i = 0; i < 4; i++) {
      c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = widths[i] * sc
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, (7.5 - i * 1.4) * sc)
          ..color = withA(cols[i], alp[i] * ribbonK),
      );
    }

    // Twinkling starfield + 4-point diamond stars
    for (var i = 0; i < 75; i++) {
      final o = Offset(
        w * (0.10 + 0.80 * hash(i + 300)),
        h * (0.05 + 0.40 * hash(i + 400)),
      );
      final tw = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(t * _tau * 6 + i * 2.3));
      if (i % 6 == 0) {
        star4(c, o, (2.8 + 3.2 * hash(i)) * sc, const Color(0xFFFFF3D4), tw * 0.9);
      } else {
        glowDot(
          c,
          o,
          (0.65 + 0.85 * hash(i + 7)) * sc,
          i % 4 == 0 ? _pink : const Color(0xFFE5EEFF),
          tw * 0.85,
        );
      }
    }
  }

  /// Rotating sacred golden astrolabe / constellation halo in the upper sky.
  void _astrolabeRing(Canvas c, Size s, double sc, double t) {
    final ctr = Offset(s.width * 0.5, s.height * 0.25);
    final rx = s.width * 0.29;
    final ry = s.height * 0.055;
    final spin = t * _tau * 1.2;

    c.save();
    c.translate(ctr.dx, ctr.dy);
    final ringPaint = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * sc
      ..color = withA(_gold, 0.22);
    c.drawOval(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2), ringPaint);
    c.drawOval(
      Rect.fromCenter(center: Offset.zero, width: rx * 1.52, height: ry * 1.48),
      ringPaint..color = withA(_pink, 0.16),
    );

    for (var i = 0; i < 12; i++) {
      final a = spin + i * _tau / 12;
      final p = Offset(math.cos(a) * rx, math.sin(a) * ry);
      final pulse = 0.5 + 0.5 * math.sin(t * _tau * 5 + i);
      if (i % 3 == 0) {
        star4(c, p, 3.6 * sc, _gold, 0.45 + 0.40 * pulse);
      } else {
        glowDot(c, p, 1.1 * sc, _gold, 0.35 + 0.35 * pulse);
      }
    }
    c.restore();
  }

  /// Warm wishing sky-lanterns drifting gently upward from behind the meadow.
  void _skyLanterns(Canvas c, Size s, double sc, double t) {
    final w = s.width, h = s.height;
    for (var i = 0; i < 14; i++) {
      final ph = (t * (0.55 + 0.35 * hash(i + 61)) + hash(i + 17)) % 1.0;
      final x = w * (0.16 + 0.68 * hash(i + 83)) +
          math.sin(ph * 8 + i * 1.4) * 14 * sc;
      final y = h * (0.56 - 0.38 * ph);
      final fade = smoothstep(0.0, 0.15, ph) * (1 - smoothstep(0.82, 1.0, ph));
      if (fade <= 0.02) continue;
      final lsc = (0.55 + 0.55 * (1 - ph * 0.4)) * sc;
      final o = Offset(x, y);
      softGlow(c, o, 9 * lsc, 9 * lsc, _fire2, 0.32 * fade);
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: o, width: 5.2 * lsc, height: 6.8 * lsc),
        Radius.circular(2.0 * lsc),
      );
      c.drawRRect(
        rrect,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(_fire3, 0.72 * fade),
      );
      glowDot(c, o.translate(0, 1.2 * lsc), 1.4 * lsc, _fireCore, 0.9 * fade);
    }
  }

  void _meteorPlate(Canvas c, Size s, ui.Image img, double t, double sc) {
    final fade = smoothstep(0.24, 0.42, t) * (1 - smoothstep(0.90, 1.0, t));
    if (fade <= 0.01) return;
    final w = s.width, h = s.height;
    final rw = w * 1.24 * (1 + 0.03 * t);
    final rh = rw * img.height / img.width;
    final dst = Rect.fromCenter(
      center: Offset(w * 0.5 + (t - 0.5) * 24 * sc, h * 0.21 + math.sin(t * _tau) * 3 * sc),
      width: rw,
      height: rh,
    );
    drawPlate(c, img, dst, 0.88 + 0.08 * math.sin(t * 18), fade * 0.78);
  }

  void _meteorRain(Canvas c, Size s, double sc, double t) {
    final w = s.width, h = s.height;
    for (var i = 0; i < _meteors; i++) {
      final u = i / _meteors;
      final start = 0.04 + 0.84 * math.pow(u, 0.72) + (hash(i + 2) - 0.5) * 0.02;
      const dur = 0.11;
      final lt = (t - start) / dur;
      if (lt < 0 || lt > 1.35) continue;
      final head0 = Offset(w * (0.34 + 0.56 * hash(i + 11)), h * (0.04 + 0.22 * hash(i + 22)));
      final dir = Offset(-0.78, 0.61 + 0.10 * hash(i + 5));
      final len = w * (0.28 + 0.12 * hash(i + 33));
      final k = lt.clamp(0.0, 1.0);
      final head = head0 + dir * (len * k);
      final tailLen = len * (0.42 + 0.22 * hash(i + 44));
      final tail = head - dir * math.min(tailLen, len * k + tailLen * 0.2);
      final a = (lt < 1 ? 1.0 : 1 - (lt - 1) / 0.35) * smoothstep(0, 0.10, lt);
      final col = i % 3 == 0 ? _pink : (i % 3 == 1 ? const Color(0xFFBFE6FF) : _gold);
      streak(c, tail, head, (3.4 + 2.0 * hash(i + 66)) * sc, col, a * 0.38);
      streak(c, tail, head, 1.5 * sc, col, a);
      if (i % 4 == 0) {
        star4(c, head, 4.2 * sc, _fireCore, a * 0.95);
      } else {
        glowDot(c, head, 2.0 * sc, const Color(0xFFFFFFFF), a);
      }
      for (var j = 0; j < 3; j++) {
        final f = (j + 1) / 4;
        final o = Offset.lerp(head, tail, f)!.translate(
          (hash(i * 4 + j) - 0.5) * 6 * sc,
          (hash(i * 4 + j + 7) - 0.5) * 6 * sc,
        );
        glowDot(c, o, 0.85 * sc, _gold, a * (1 - f) * 0.82);
      }
    }
  }

  // ─────────────── 2. ANIMATED CIRCLE DANCERS & ROARING BONFIRE ───────────────

  void _bonfireDanceStage(Canvas c, Size s, double sc, double t) {
    final w = s.width, h = s.height;
    final ctr = Offset(w * 0.5, h * 0.675);
    final inten = 0.72 + 0.28 * smoothstep(0, 0.25, t);
    final flicker = 1.0 + 0.08 * math.sin(t * _tau * 22) + 0.05 * math.cos(t * _tau * 37);

    // Enchanted starlit meadow mound + warm firelight ground pool
    final meadowRect = Rect.fromCenter(
      center: ctr.translate(0, 18 * sc),
      width: w * 0.76,
      height: h * 0.14,
    );
    c.drawOval(
      meadowRect,
      Paint()
        ..shader = ui.Gradient.radial(
          ctr.translate(0, 12 * sc),
          w * 0.38,
          [
            withA(const Color(0xFF3E2238), 0.82),
            withA(const Color(0xFF1A102A), 0.70),
            withA(const Color(0xFF0E081A), 0.0),
          ],
          const [0.0, 0.65, 1.0],
        ),
    );
    softGlow(c, ctr.translate(0, 10 * sc), w * 0.36, h * 0.068, _fire2, 0.48 * inten * flicker);
    softGlow(c, ctr.translate(0, -24 * sc), w * 0.25, h * 0.13, _fire1, 0.30 * inten * flicker);

    // Sacred golden dance-circle rune ring on the meadow floor
    final rx = w * 0.285;
    final ry = h * 0.044;
    final floorCenter = ctr.translate(0, 10 * sc);
    c.drawOval(
      Rect.fromCenter(center: floorCenter, width: rx * 2.06, height: ry * 2.06),
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * sc
        ..color = withA(_gold, 0.26 + 0.08 * math.sin(t * _tau * 6)),
    );
    c.drawOval(
      Rect.fromCenter(center: floorCenter, width: rx * 1.72, height: ry * 1.72),
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7 * sc
        ..color = withA(_pink, 0.18),
    );

    // Compute 8 dancers' 3D elliptical orbit positions & clasped hand anchors
    final rot = t * _tau * 1.65; // smooth continuous orbital dance!
    final angles = List<double>.generate(_dancerCount, (i) => rot + i * _tau / _dancerCount);
    final bases = List<Offset>.generate(
      _dancerCount,
      (i) => Offset(
        floorCenter.dx + math.cos(angles[i]) * rx,
        floorCenter.dy + math.sin(angles[i]) * ry,
      ),
    );

    // Sort back-to-front by sin(angle) (-1 = farthest behind fire, +1 = closest foreground)
    final order = List<int>.generate(_dancerCount, (i) => i)
      ..sort((a, b) => math.sin(angles[a]).compareTo(math.sin(angles[b])));

    // Compute each dancer's left/right hand world positions so neighbors truly hold hands!
    final leftHands = List<Offset>.filled(_dancerCount, Offset.zero);
    final rightHands = List<Offset>.filled(_dancerCount, Offset.zero);
    for (var i = 0; i < _dancerCount; i++) {
      final depth = math.sin(angles[i]); // -1..1
      final k = (0.78 + 0.22 * ((depth + 1) * 0.5)) * sc * 1.55;
      final beat = t * _tau * 18 + i * (math.pi * 0.5);
      final hop = (0.5 - 0.5 * math.cos(beat * 2)) * 4.2 * k;
      final shoulderY = bases[i].dy - hop - 21.5 * k;
      final wave = math.sin(t * _tau * 9 + i * (_tau / _dancerCount) * 2) * 3.8 * k;
      // Tangent vectors toward previous (i-1) and next (i+1) dancer
      final prev = bases[(i - 1 + _dancerCount) % _dancerCount];
      final next = bases[(i + 1) % _dancerCount];
      final toPrev = (prev - bases[i]);
      final toNext = (next - bases[i]);
      final dPrev = toPrev.distance == 0 ? 1.0 : toPrev.distance;
      final dNext = toNext.distance == 0 ? 1.0 : toNext.distance;
      leftHands[i] = Offset(bases[i].dx, shoulderY) +
          (toPrev / dPrev) * (12.5 * k) +
          Offset(0, 1.5 * k - wave);
      rightHands[i] = Offset(bases[i].dx, shoulderY) +
          (toNext / dNext) * (12.5 * k) +
          Offset(0, 1.5 * k + wave * 0.8);
    }

    var firePainted = false;
    for (final i in order) {
      final depth = math.sin(angles[i]);
      if (!firePainted && depth >= 0) {
        _paintBonfireAndVortex(c, ctr, sc, t, inten, flicker);
        firePainted = true;
      }
      // Draw luminous joined-hand silk energy link to neighbor (i -> i+1) at matching depth
      final nextIdx = (i + 1) % _dancerCount;
      final linkDepth = 0.5 * (depth + math.sin(angles[nextIdx]));
      if ((depth < 0 && linkDepth < 0) || (depth >= 0 && linkDepth >= 0)) {
        _paintHandLink(c, rightHands[i], leftHands[nextIdx], sc, t, i, linkDepth);
      }
      _paintAnimatedDancer(
        c,
        base: bases[i],
        fire: ctr,
        leftHand: leftHands[i],
        rightHand: rightHands[i],
        angle: angles[i],
        depth: depth,
        sc: sc,
        t: t,
        index: i,
      );
    }
    if (!firePainted) {
      _paintBonfireAndVortex(c, ctr, sc, t, inten, flicker);
    }

    // Foreground swaying firelit meadow grass & glowing blossoms
    final grassP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1 * sc;
    for (var i = 0; i < 34; i++) {
      final gx = ctr.dx + (hash(i + 510) - 0.5) * w * 0.68;
      final gy = ctr.dy + (16 + 24 * hash(i + 520)) * sc;
      final gh = (8 + 11 * hash(i + 530)) * sc;
      final sw = math.sin(t * _tau * 4 + i * 0.9) * 3.2 * sc;
      grassP.color = withA(i % 3 == 0 ? _gold : const Color(0xFF6B3E5E), 0.36);
      c.drawPath(
        Path()
          ..moveTo(gx, gy)
          ..quadraticBezierTo(gx + sw * 0.3, gy - gh * 0.5, gx + sw, gy - gh),
        grassP,
      );
      if (i % 4 == 0) {
        glowDot(c, Offset(gx + sw, gy - gh), 1.1 * sc, i.isEven ? _gold : _pink, 0.55);
      }
    }
  }

  /// Luminous stardust clasp between adjacent dancers' hands.
  void _paintHandLink(
    Canvas c,
    Offset h1,
    Offset h2,
    double sc,
    double t,
    int i,
    double depth,
  ) {
    final clasp = Offset.lerp(h1, h2, 0.5)!.translate(
      0,
      -1.8 * sc + math.sin(t * _tau * 18 + i) * 1.4 * sc,
    );
    final alpha = 0.32 + 0.22 * ((depth + 1) * 0.5);
    final ribbon = Path()
      ..moveTo(h1.dx, h1.dy)
      ..quadraticBezierTo(clasp.dx, clasp.dy, h2.dx, h2.dy);
    c.drawPath(
      ribbon,
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6 * sc
        ..color = withA(_gold, alpha),
    );
    final tw = 0.5 + 0.5 * math.sin(t * _tau * 12 + i * 1.7);
    glowDot(c, clasp, 1.8 * sc, i.isEven ? _gold : _pink, alpha * (0.6 + 0.4 * tw));
  }

  /// Paints one graceful, articulated 60fps dancer (alternating girl in flaring
  /// multi-layer dress & boy in tunic + scarf).
  void _paintAnimatedDancer(
    Canvas c, {
    required Offset base,
    required Offset fire,
    required Offset leftHand,
    required Offset rightHand,
    required double angle,
    required double depth,
    required double sc,
    required double t,
    required int index,
  }) {
    final isGirl = index.isEven;
    final depth01 = (depth + 1) * 0.5; // 0 (back) .. 1 (front)
    final k = (0.76 + 0.26 * depth01) * sc * 1.55;

    // Smooth 72-BPM dance rhythm (18 full cycles per 15s, zero sharp .abs() corners!)
    final beat = t * _tau * 18 + index * (math.pi * 0.5);
    final hop = (0.5 - 0.5 * math.cos(beat * 2)) * 4.2 * k;
    final sway = math.sin(beat) * 2.2 * k;
    final lag1 = math.sin(beat - 0.75);
    final lag2 = math.sin(beat - 1.45);

    // Orbital tangent direction (-sin(angle), cos(angle)): tells which way dancer is stepping
    final tangentX = -math.sin(angle);
    final dirToFire = (fire.dx - base.dx).clamp(-40.0, 40.0) / 40.0;

    // Soft ground shadow oval on the meadow
    c.drawOval(
      Rect.fromCenter(center: base.translate(0, 2.2 * k), width: 15 * k, height: 4.2 * k),
      Paint()..color = withA(const Color(0xFF07030E), 0.42 * (0.5 + 0.5 * depth01)),
    );

    final hip = Offset(base.dx + sway * 0.45, base.dy - hop - 11.5 * k);
    final shoulder = Offset(base.dx + sway, base.dy - hop - 22.5 * k);
    final head = Offset(shoulder.dx + sway * 0.22, shoulder.dy - 5.6 * k);

    // Palette per dancer: warm silhouette + rich costume tint + intense firelight rim!
    final bodyCol = Color.lerp(const Color(0xFF28173D), _dark, depth01)!;
    final dressA = index % 4 == 0
        ? const Color(0xFFFF7EB6)
        : (index % 4 == 2 ? const Color(0xFF9B7BFF) : const Color(0xFF5AD8FF));
    final rimAlpha = 0.55 + 0.38 * depth01;
    final rimShift = Offset(dirToFire * 1.35 * k, -0.4 * k);

    // 1. Flowing back silk scarf / pibo ribbon trailing orbital motion
    final trailDir = -tangentX;
    final ribbonPath = Path()
      ..moveTo(shoulder.dx, shoulder.dy + 1.0 * k)
      ..cubicTo(
        shoulder.dx + trailDir * 8 * k + lag1 * 3 * k,
        shoulder.dy - 2 * k - lag1 * 2 * k,
        shoulder.dx + trailDir * 15 * k + lag2 * 5 * k,
        shoulder.dy + 3 * k + lag2 * 2.5 * k,
        shoulder.dx + trailDir * 21 * k + lag2 * 6.5 * k,
        shoulder.dy - 1 * k - lag1 * 3 * k,
      );
    c.drawPath(
      ribbonPath,
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (isGirl ? 2.1 : 1.7) * k
        ..color = withA(isGirl ? dressA : _gold, 0.52),
    );

    // 2. Articulated 2-segment dancing legs (hip -> knee -> ankle/foot)
    final stepL = math.sin(beat);
    final stepR = -stepL;
    final liftL = math.max(0.0, math.cos(beat)) * 3.8 * k;
    final liftR = math.max(0.0, -math.cos(beat)) * 3.8 * k;

    final footL = Offset(base.dx - 3.0 * k + stepL * 4.4 * k, base.dy - liftL);
    final footR = Offset(base.dx + 3.0 * k + stepR * 4.4 * k, base.dy - liftR);
    final kneeL = Offset.lerp(hip, footL, 0.52)!.translate(tangentX * 1.8 * k, -liftL * 0.45);
    final kneeR = Offset.lerp(hip, footR, 0.52)!.translate(tangentX * 1.8 * k, -liftR * 0.45);

    final legPath = Path()
      ..moveTo(hip.dx - 1.8 * k, hip.dy)
      ..quadraticBezierTo(kneeL.dx, kneeL.dy, footL.dx, footL.dy)
      ..moveTo(hip.dx + 1.8 * k, hip.dy)
      ..quadraticBezierTo(kneeR.dx, kneeR.dy, footR.dx, footR.dy);

    Paint strokeP(double w, Color col, {bool plus = false}) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w
      ..blendMode = plus ? BlendMode.plus : BlendMode.srcOver
      ..color = col;

    // Firelit rim on legs + solid legs + dainty shoes
    c.drawPath(legPath.shift(rimShift), strokeP(2.7 * k, withA(_fire2, rimAlpha * 0.72), plus: true));
    c.drawPath(legPath, strokeP(2.2 * k, bodyCol));
    glowDot(c, footL, 1.1 * k, _gold, 0.45);
    glowDot(c, footR, 1.1 * k, _gold, 0.45);

    // 3. Torso + Twirling Multi-Layer Skirt (Girls) or Tunic Coat (Boys)
    if (isGirl) {
      final flare = (9.8 + 2.4 * (0.5 + 0.5 * math.sin(beat * 2))) * k;
      final skirtSway = (lag1 * 3.8 + trailDir * 3.2) * k;
      final hemY = hip.dy + 6.8 * k;
      final skirt = Path()
        ..moveTo(shoulder.dx - 2.6 * k, shoulder.dy + 1.5 * k)
        ..lineTo(hip.dx - 3.2 * k, hip.dy - 2.0 * k)
        ..cubicTo(
          hip.dx - flare * 0.85 + skirtSway * 0.5,
          hip.dy + 2.2 * k,
          hip.dx - flare + skirtSway,
          hemY - 1.0 * k,
          hip.dx - flare * 0.92 + skirtSway,
          hemY,
        )
        ..quadraticBezierTo(
          hip.dx + skirtSway * 1.1,
          hemY + 2.8 * k + math.sin(beat * 2) * 1.0 * k,
          hip.dx + flare * 0.92 + skirtSway,
          hemY - 0.6 * k,
        )
        ..cubicTo(
          hip.dx + flare + skirtSway * 0.6,
          hip.dy + 2.0 * k,
          hip.dx + 3.8 * k,
          hip.dy - 2.0 * k,
          shoulder.dx + 2.6 * k,
          shoulder.dy + 1.5 * k,
        )
        ..close();

      // Firelight rim glow behind skirt
      c.drawPath(
        skirt.shift(rimShift),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(_fire2, rimAlpha * 0.65),
      );
      // Rich gradient dress body
      c.drawPath(
        skirt,
        Paint()
          ..shader = ui.Gradient.linear(
            shoulder,
            Offset(hip.dx, hemY + 3 * k),
            [
              Color.lerp(bodyCol, dressA, 0.38)!,
              Color.lerp(bodyCol, dressA, 0.68)!,
              Color.lerp(_fire2, dressA, 0.45)!,
            ],
            const [0.0, 0.68, 1.0],
          ),
      );
      // Luminous gold-trimmed wavy dress hem
      c.drawPath(
        Path()
          ..moveTo(hip.dx - flare * 0.92 + skirtSway, hemY)
          ..quadraticBezierTo(
            hip.dx + skirtSway * 1.1,
            hemY + 2.8 * k,
            hip.dx + flare * 0.92 + skirtSway,
            hemY - 0.6 * k,
          ),
        strokeP(1.1 * k, withA(_fire3, 0.85), plus: true),
      );
    } else {
      // Graceful fitted tunic with flaring coat-tails
      final coatSway = (lag1 * 2.4 + trailDir * 2.2) * k;
      final tunic = Path()
        ..moveTo(shoulder.dx - 3.4 * k, shoulder.dy + 1.0 * k)
        ..lineTo(hip.dx - 4.8 * k + coatSway, hip.dy + 2.8 * k)
        ..quadraticBezierTo(hip.dx + coatSway, hip.dy + 4.2 * k, hip.dx + 4.8 * k + coatSway, hip.dy + 2.8 * k)
        ..lineTo(shoulder.dx + 3.4 * k, shoulder.dy + 1.0 * k)
        ..close();
      c.drawPath(
        tunic.shift(rimShift),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(_fire2, rimAlpha * 0.68),
      );
      c.drawPath(
        tunic,
        Paint()
          ..shader = ui.Gradient.linear(
            shoulder,
            hip.translate(0, 4 * k),
            [bodyCol, Color.lerp(bodyCol, _blue, 0.35)!],
          ),
      );
    }

    // 4. Curved articulated arms clasping neighbors' hands
    final elbowL = Offset.lerp(shoulder.translate(-2.8 * k, 1.0 * k), leftHand, 0.5)!
        .translate(0, 2.6 * k);
    final elbowR = Offset.lerp(shoulder.translate(2.8 * k, 1.0 * k), rightHand, 0.5)!
        .translate(0, 2.6 * k);
    final arms = Path()
      ..moveTo(leftHand.dx, leftHand.dy)
      ..quadraticBezierTo(elbowL.dx, elbowL.dy, shoulder.dx - 2.6 * k, shoulder.dy + 1.2 * k)
      ..lineTo(shoulder.dx + 2.6 * k, shoulder.dy + 1.2 * k)
      ..quadraticBezierTo(elbowR.dx, elbowR.dy, rightHand.dx, rightHand.dy);
    c.drawPath(arms.shift(rimShift), strokeP(2.1 * k, withA(_fire2, rimAlpha * 0.8), plus: true));
    c.drawPath(arms, strokeP(1.7 * k, bodyCol));

    // 5. Head, firelit halo & flowing hair
    c.drawCircle(
      head + rimShift,
      3.9 * k,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = withA(_fire3, rimAlpha * 0.85),
    );
    c.drawCircle(head, 3.5 * k, Paint()..color = bodyCol);

    if (isGirl) {
      // Flowing long hair streaming as she dances + glowing flower hair-ornament
      final hair = Path()
        ..moveTo(head.dx - 2.2 * k, head.dy - 1.5 * k)
        ..cubicTo(
          head.dx + trailDir * 5 * k,
          head.dy + 1 * k,
          head.dx + trailDir * 9 * k + lag1 * 3.5 * k,
          head.dy + 6 * k,
          head.dx + trailDir * 12 * k + lag2 * 4.5 * k,
          head.dy + 10.5 * k,
        );
      c.drawPath(hair, strokeP(2.4 * k, bodyCol));
      glowDot(c, head.translate(-trailDir * 2.0 * k, -2.2 * k), 1.2 * k, _pink, 0.85);
    }
  }

  /// Crossed glowing logs, white-hot coal bed, 4-layer organic Bezier flames,
  /// and a 90-particle 3D helical ember vortex.
  void _paintBonfireAndVortex(
    Canvas c,
    Offset ctr,
    double sc,
    double t,
    double inten,
    double flicker,
  ) {
    // Glowing coal bed
    softGlow(c, ctr.translate(0, 3 * sc), 38 * sc, 10 * sc, _fire1, 0.75 * inten * flicker);
    softGlow(c, ctr.translate(0, 2 * sc), 22 * sc, 6 * sc, _fire3, 0.85 * inten);

    // Crossed oak logs with glowing ember cracks
    final logP = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5 * sc
      ..color = const Color(0xFF2B1410);
    final crackP = Paint()
      ..blendMode = BlendMode.plus
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4 * sc
      ..color = withA(_fire2, 0.85 * inten);
    for (final spec in const [
      [-24.0, 6.0, 22.0, -2.0],
      [-20.0, -2.0, 25.0, 7.0],
      [-12.0, 8.0, 14.0, 1.0],
    ]) {
      final a = ctr.translate(spec[0] * sc, spec[1] * sc);
      final b = ctr.translate(spec[2] * sc, spec[3] * sc);
      c.drawLine(a, b, logP);
      c.drawLine(Offset.lerp(a, b, 0.25)!, Offset.lerp(a, b, 0.75)!, crackP);
    }

    // 4-layer organic roaring Bezier flames
    const layers = [
      [158.0, 42.0, _fire1, 0.62],
      [124.0, 31.0, _fire2, 0.80],
      [84.0, 20.0, _fire3, 0.92],
      [46.0, 11.0, _fireCore, 0.95],
    ];
    for (var l = 0; l < layers.length; l++) {
      final H = layers[l][0] as double;
      final W = layers[l][1] as double;
      final col = layers[l][2] as Color;
      final al = layers[l][3] as double;
      final n = 6 - l;
      final shape = Path();
      for (var k = 0; k < n; k++) {
        final f = n == 1 ? 0.0 : k / (n - 1) * 2 - 1;
        final seed = k + l * 10;
        final flick = 0.74 + 0.26 * math.sin(t * 52 + seed * 2.1) * math.cos(t * 29 + seed);
        final hh = H * (1 - f.abs() * 0.44) * flick * inten * sc;
        final bx = ctr.dx + f * W * 0.86 * sc;
        final sway = math.sin(t * 36 + seed * 1.3) * 6.5 * sc;
        final tip = Offset(bx + sway + f * 3.5 * sc, ctr.dy - hh);
        final half = W * 0.38 * sc;
        shape
          ..moveTo(bx - half, ctr.dy)
          ..cubicTo(
            bx - half * 1.1,
            ctr.dy - hh * 0.45,
            tip.dx - half * 0.2 + sway * 0.3,
            tip.dy + hh * 0.35,
            tip.dx,
            tip.dy,
          )
          ..cubicTo(
            tip.dx + half * 0.3,
            tip.dy + hh * 0.4,
            bx + half * 1.1,
            ctr.dy - hh * 0.45,
            bx + half,
            ctr.dy,
          )
          ..close();
      }
      c.drawPath(
        shape,
        Paint()
          ..blendMode = BlendMode.plus
          ..maskFilter = l < 3 ? MaskFilter.blur(BlurStyle.normal, (3.2 - l * 0.8) * sc) : null
          ..shader = ui.Gradient.linear(
            ctr,
            ctr.translate(0, -H * sc),
            [withA(col, al), withA(col, al * 0.58), withA(col, 0.04)],
            const [0.0, 0.58, 1.0],
          ),
      );
    }

    // 90-particle 3D Helical Ember Vortex spiraling from the fire into the cosmos
    for (var i = 0; i < 90; i++) {
      final ph = (t * (1.15 + hash(i) * 0.95) + hash(i + 20)) % 1.0;
      final spiralAng = ph * 10.5 + i * 0.75 + t * _tau * 2;
      final spiralRad = (8 + 44 * ph + 14 * hash(i + 5)) * sc;
      final o = Offset(
        ctr.dx + math.cos(spiralAng) * spiralRad,
        ctr.dy - 8 * sc - ph * 255 * sc,
      );
      final col = ph < 0.45
          ? mix(_fireCore, _fire2, ph / 0.45)
          : mix(_fire2, i % 3 == 0 ? _pink : _gold, (ph - 0.45) / 0.55);
      final alpha = (1 - ph) * smoothstep(0, 0.06, ph) * inten;
      glowDot(c, o, (0.85 + 1.15 * hash(i + 8)) * sc, col, alpha);
    }
  }

  // ───────────────────────── 3. SUPERNOVA FINALE ─────────────────────────

  void _finaleSupernova(Canvas c, Size s, double sc, double t) {
    if (t <= 0.86) return;
    final ft = ((t - 0.86) / 0.14).clamp(0.0, 1.0);
    final ctr = Offset(s.width * 0.5, s.height * 0.28);
    final env = math.sin(math.pi * ft);

    softGlow(c, ctr, s.width * 0.48, s.width * 0.34, _gold, 0.46 * env);
    softGlow(c, ctr, s.width * 0.26, s.width * 0.20, _pink, 0.36 * env);

    // Expanding golden shockwave ring
    final ringR = (18 + 135 * (1 - math.exp(-ft * 3.5))) * sc;
    c.drawCircle(
      ctr,
      ringR,
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = (3.5 * (1 - ft) + 0.6) * sc
        ..color = withA(_gold, 0.65 * (1 - ft)),
    );

    // 12-ray celestial starburst
    for (var r = 0; r < 12; r++) {
      final a = r * _tau / 12 + ft * 0.25;
      final len = (r.isEven ? 95.0 : 56.0) * sc * env;
      streak(c, ctr + Offset(math.cos(a), math.sin(a)) * len, ctr, 2.2 * sc, _gold, 0.75 * env);
    }

    // 85 cascading diamond-gold & rose stardust sparks
    for (var i = 0; i < 85; i++) {
      final a = hash(i + 900) * _tau;
      final r = (16 + 138 * hash(i + 910)) * sc * (1 - math.exp(-ft * 4));
      final o = ctr + Offset(math.cos(a) * r, math.sin(a) * r * 0.72 + ft * ft * 18 * sc);
      final al = (1 - smoothstep(0.28, 1.0, ft));
      if (i % 4 == 0) {
        star4(c, o, 3.8 * sc, _fireCore, al);
      } else {
        glowDot(c, o, 1.55 * sc, i.isEven ? _gold : _pink, al);
      }
    }
  }
}
