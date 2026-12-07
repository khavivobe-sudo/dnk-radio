import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

// ───────────────────────────── BICYCLE (5 s — 10 💎) ─────────────────────────────
/// Charming nostalgic Vietnamese twilight cycling scene ("Xe Đạp Mùa Thu"):
/// - Soft twilight indigo-amber boulevard backdrop with crescent moon & tree canopies
/// - 3 parallax wrought-iron streetlamps casting warm golden pools onto wet pavement
/// - Vintage step-through bicycle with spinning 18-spoke luminous wheels, wide
///   headlight cone + dust motes, graceful cyclist in fluttering silk scarf & woven
///   Nón Lá / sun-hat, and rose-and-daisy wicker basket
/// - Drifting golden autumn leaves, fluttering petals, and floating musical notes (`♪ ♫`)
///
/// 60 FPS Zero-Lag Contract: ZERO `MaskFilter.blur`, hoisted static `Path`s,
/// batched `SpriteBatch` (`drawRawAtlas`) for stardust & lamp halos.
class BicycleScene extends VfxScene {
  static const _mint = Color(0xFF9AF5DA);
  static const _rose = Color(0xFFF6BEA6);
  static const _pink = Color(0xFFFF9CC8);
  static const _gold = Color(0xFFFFE49E);
  static const _amber = Color(0xFFFFB24A);
  static const _ivory = Color(0xFFFFF8E8);

  final SpriteBatch _batch = SpriteBatch(200);

  static final Path _autumnLeaf = Path()
    ..moveTo(0, -6.5)
    ..cubicTo(5.2, -3.5, 4.8, 3.2, 0, 6.8)
    ..cubicTo(-4.8, 3.2, -5.2, -3.5, 0, -6.5)
    ..close();

  static final Path _noteSingle = Path()
    ..addOval(const Rect.fromLTWH(-4.8, 1.5, 5.4, 4.0))
    ..moveTo(0.2, 3.0)
    ..lineTo(0.2, -9.5)
    ..quadraticBezierTo(6.2, -8.5, 5.2, -3.2)
    ..quadraticBezierTo(4.0, -5.8, 1.5, -6.4)
    ..lineTo(1.5, 3.0)
    ..close();

  static final Path _noteBeamed = Path()
    ..addOval(const Rect.fromLTWH(-7.2, 2.2, 5.0, 3.8))
    ..addOval(const Rect.fromLTWH(2.2, 0.8, 5.0, 3.8))
    ..moveTo(-2.6, 3.8)
    ..lineTo(-2.6, -8.2)
    ..lineTo(7.0, -10.0)
    ..lineTo(7.0, 2.2)
    ..lineTo(5.6, 2.2)
    ..lineTo(5.6, -7.2)
    ..lineTo(-1.2, -5.6)
    ..lineTo(-1.2, 3.8)
    ..close();

  Offset _pos(double t, Size s) {
    final eased = lerp(t, smoothstep(0.0, 1.0, t), 0.25);
    return Offset(
      lerp(s.width * 0.14, s.width * 0.86, eased),
      s.height * 0.56 + math.sin(eased * math.pi * 3) * s.height * 0.015,
    );
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width, h = size.height;
    final sc = w / 400.0;
    final pos = _pos(t, size);
    final roadY = h * 0.56 + 44 * sc;

    _batch.clear();

    // 1. Soft nostalgic twilight indigo-to-amber sky wash & crescent moon
    softGlow(canvas, Offset(w * 0.50, roadY - 58 * sc), w * 0.52, h * 0.22, const Color(0xFF42276A), 0.42, mode: BlendMode.srcOver);
    softGlow(canvas, Offset(w * 0.52, roadY - 22 * sc), w * 0.44, h * 0.12, _amber, 0.18);

    final moonCtr = Offset(w * 0.72, h * 0.29);
    _batch.addColor(moonCtr.dx, moonCtr.dy, 48 * sc, _gold, 0.26);
    canvas.drawCircle(moonCtr, 11.5 * sc, pooledPaint()..color = withA(_ivory, 0.90));
    canvas.drawCircle(
      moonCtr.translate(4.6 * sc, -2.4 * sc),
      10.2 * sc,
      pooledPaint()..color = const Color(0xFF1F1638),
    );

    // 2. Parallax twilight tree canopies & 3 glowing vintage wrought-iron streetlamps
    final scroll = t * w * 0.65;
    final canopyP = pooledPaint()..color = const Color(0x701B1230);
    for (var i = 0; i < 6; i++) {
      final bx = ((i * w * 0.26 - scroll * 0.45) % (w * 1.45)) - w * 0.18;
      final r = (36 + (i % 3) * 14) * sc;
      canvas.drawCircle(Offset(bx, roadY - 76 * sc), r, canopyP);
      canvas.drawCircle(Offset(bx + r * 0.55, roadY - 66 * sc), r * 0.76, canopyP);
    }

    // Wet twilight boulevard strip & shimmering centerline reflections
    canvas.drawRect(
      Rect.fromLTWH(w * 0.04, roadY - 8 * sc, w * 0.92, 68 * sc),
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(0, roadY - 8 * sc),
          Offset(0, roadY + 60 * sc),
          const [
            Color(0x00120B24),
            Color(0x96140D28),
            Color(0x781B1232),
            Color(0x00120B24),
          ],
          const [0.0, 0.24, 0.72, 1.0],
        ),
    );

    // 3 Vintage Saigon/Hanoi wrought-iron streetlamps standing tall in smooth parallax
    final lampPostP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4 * sc
      ..color = const Color(0xBB2E2246);
    for (var i = 0; i < 4; i++) {
      final lx = ((i * w * 0.36 + w * 0.12 - scroll * 0.75) % (w * 1.44)) - w * 0.16;
      if (lx < -30 * sc || lx > w + 30 * sc) continue;
      final lampTop = Offset(lx, roadY - 156 * sc);
      final globe = Offset(lx + 11 * sc, roadY - 149 * sc);

      // Conical warm golden streetlamp light pool softly illuminating the boulevard
      final cone = Path()
        ..moveTo(globe.dx - 4 * sc, globe.dy + 2 * sc)
        ..lineTo(globe.dx + 4 * sc, globe.dy + 2 * sc)
        ..lineTo(globe.dx + 52 * sc, roadY + 14 * sc)
        ..lineTo(globe.dx - 52 * sc, roadY + 14 * sc)
        ..close();
      canvas.drawPath(
        cone,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            globe,
            Offset(globe.dx, roadY + 14 * sc),
            [withA(_gold, 0.22), withA(_amber, 0.08), withA(_amber, 0.0)],
            const [0.0, 0.56, 1.0],
          ),
      );
      canvas.drawLine(Offset(lx, roadY + 2 * sc), lampTop, lampPostP);
      canvas.drawPath(
        Path()
          ..moveTo(lampTop.dx, lampTop.dy)
          ..quadraticBezierTo(lampTop.dx + 4 * sc, lampTop.dy - 9 * sc, globe.dx, globe.dy - 2 * sc),
        lampPostP..strokeWidth = 1.7 * sc,
      );
      canvas.drawCircle(globe, 4.4 * sc, pooledPaint()..color = _ivory);
      _batch.addColor(globe.dx, globe.dy, 26 * sc, _amber, 0.50);
      _batch.addColor(globe.dx, globe.dy, 8.5 * sc, _ivory, 0.78, tile: VfxGlowSprites.tileStar);
      softGlow(canvas, Offset(globe.dx, roadY + 12 * sc), 40 * sc, 7 * sc, _amber, 0.24);
    }

    // 3. Silky glowing twilight stardust wake + drifting golden leaves + musical notes
    final nDust = GiftDensityGovernor.instance.scale(72);
    for (var i = 0; i < nDust; i++) {
      final birth = t - (i / nDust) * 0.44;
      final age = (t - birth) / 0.44;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final drift = Offset(
        (hash(i) - 0.5) * 20 * age * sc,
        (hash(i + 31) - 0.4) * 34 * age * sc + 18 * sc,
      );
      final o = b.translate(-34 * sc, 6 * sc) + drift;
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 36 + i * 2.1));
      final a = (1 - age) * tw;
      final col = i % 3 == 0 ? _gold : (i % 3 == 1 ? _mint : _pink);
      _batch.addColor(
        o.dx,
        o.dy,
        (i % 4 == 0 ? (4.8 + 4.0 * hash(i + 7)) : (2.2 + 2.4 * hash(i + 3))) * sc,
        col,
        a * 0.90,
        tile: i % 4 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }

    // 20 Drifting golden autumn leaves & basket rose petals tumbling in the twilight breeze
    final nLeaves = GiftDensityGovernor.instance.scale(22);
    for (var p = 0; p < nLeaves; p++) {
      final birth = t - ((p / nLeaves) * 0.42 + 0.01);
      final age = (t - birth) / 0.42;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final isTreeLeaf = p % 3 == 0;
      final px = isTreeLeaf
          ? w * (0.18 + 0.72 * hash(p + 120)) - age * 110 * sc + math.sin(age * 8 + p) * 10 * sc
          : b.dx + (44 - age * 150) * sc + math.sin(age * 9 + p) * 7 * sc;
      final py = isTreeLeaf
          ? roadY - (115 - age * 125) * sc + math.cos(age * 9 + p) * 8 * sc
          : b.dy + (-36 + age * 46) * sc + math.cos(age * 11 + p) * 8 * sc;
      final fade = smoothstep(0.0, 0.14, age) * (1.0 - smoothstep(0.70, 1.0, age));
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(age * 7.5 + p * 1.4);
      canvas.scale(sc * 0.95, sc * 0.95 * (0.45 + 0.55 * math.sin(t * 15 + p).abs()));
      canvas.drawPath(
        _autumnLeaf,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(isTreeLeaf ? _amber : (p.isEven ? _pink : _gold), fade * 0.88),
      );
      canvas.restore();
    }

    // 7 Floating golden-rose musical notes (♪ ♫) drifting melodically behind the cyclist!
    for (var m = 0; m < 7; m++) {
      final ph = ((t * 1.35) + m / 7.0) % 1.0;
      final b = _pos((t - ph * 0.24).clamp(0.0, 1.0), size);
      final nx = b.dx - (16 + ph * 88) * sc + math.sin(ph * 7.5 + m) * 7 * sc;
      final ny = b.dy - (54 + ph * 58) * sc + math.cos(ph * 6.0 + m) * 5 * sc;
      final fade = smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.72, 1.0, ph));
      if (fade <= 0.02) continue;
      final col = m.isEven ? _gold : _pink;
      _batch.addColor(nx, ny, 9.5 * sc, col, fade * 0.42);
      canvas.save();
      canvas.translate(nx, ny);
      canvas.rotate(math.sin(t * 9 + m) * 0.18);
      final ns = (0.78 + 0.26 * math.sin(ph * math.pi)) * sc;
      canvas.scale(ns, ns);
      canvas.drawPath(
        m % 3 == 0 ? _noteBeamed : _noteSingle,
        pooledPaint()..color = withA(col, fade * 0.94),
      );
      canvas.restore();
    }

    // Glowing aurora ribbon behind rear wheel & wet pavement ground reflection
    canvas.drawOval(
      Rect.fromCenter(center: pos.translate(-108 * sc, 10 * sc), width: 175 * sc, height: 24 * sc),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          pos.translate(-195 * sc, 0),
          pos.translate(-22 * sc, 0),
          [withA(_mint, 0), withA(_pink, 0.18), withA(_gold, 0.30)],
          const [0, 0.58, 1],
        ),
    );
    softGlow(canvas, pos.translate(0, 42 * sc), 96 * sc, 13 * sc, _mint, 0.48);
    softGlow(canvas, pos.translate(0, -14 * sc), 120 * sc, 88 * sc, _pink, 0.18);

    // Flush batched stardust, streetlamp halos, moon & music glows in ONE drawRawAtlas!
    _batch.flush(canvas, blendMode: BlendMode.plus);

    // 4. Hero Vintage Bicycle & Vietnamese Twilight Cyclist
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
    final spin = t * math.pi * 2 * 9.5;
    final ca = spin * 0.5;

    Paint stroke(double w, Color col, double a, {BlendMode mode = BlendMode.plus}) => pooledPaint()
      ..blendMode = mode
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w
      ..color = withA(col, a);

    void drawGlowStroke(Path path, double w, Color col, double a) {
      c.drawPath(path, stroke(w * 2.1, col, a * 0.24));
      c.drawPath(path, stroke(w * 1.25, col, a * 0.52));
    }

    // Wide luminous vintage headlight beam slicing through twilight air + dust motes
    final lamp = Offset(headTube.dx + 6, headTube.dy - 2);
    final beam = Path()
      ..moveTo(lamp.dx, lamp.dy - 2.5)
      ..lineTo(lamp.dx + 108, lamp.dy - 26)
      ..lineTo(lamp.dx + 108, lamp.dy + 32)
      ..lineTo(lamp.dx, lamp.dy + 2.5)
      ..close();
    c.drawPath(
      beam,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          lamp,
          lamp.translate(108, 4),
          [withA(_ivory, 0.46), withA(_gold, 0.22), withA(_gold, 0.0)],
          const [0.0, 0.48, 1.0],
        ),
    );
    for (var d = 0; d < 6; d++) {
      final du = ((t * 1.8 + d / 6.0) % 1.0);
      final dm = Offset(
        lamp.dx + 14 + du * 74,
        lamp.dy + math.sin(du * 8 + d * 2.1) * (4 + du * 12),
      );
      glowDot(c, dm, 1.1, _ivory, (1.0 - du) * 0.72);
    }
    glowDot(c, lamp, 3.4, _ivory, 0.98);

    // Pedals & rider's far leg
    final pFar = bb + Offset(math.cos(ca + math.pi), math.sin(ca + math.pi)) * 8.5;
    final pNear = bb + Offset(math.cos(ca), math.sin(ca)) * 8.5;
    final hip = seat.translate(-1.5, -6.5);
    Offset solveKnee(Offset h, Offset foot) => Offset.lerp(h, foot, 0.5)!.translate(8.5, -4.5);

    final kneeFar = solveKnee(hip, pFar);
    c.drawPath(
      Path()
        ..moveTo(hip.dx, hip.dy)
        ..quadraticBezierTo(kneeFar.dx, kneeFar.dy, pFar.dx, pFar.dy),
      stroke(3.2, const Color(0xFFD99AB8), 0.72, mode: BlendMode.srcOver),
    );

    // Glowing vintage wheels + spinning 18 spokes
    final wheels = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r))
      ..addOval(Rect.fromCircle(center: fw, radius: r));
    drawGlowStroke(wheels, 8.5, _mint, 0.40);
    c.drawPath(wheels, stroke(3.0, _mint, 0.85));
    c.drawPath(wheels, stroke(0.95, const Color(0xFFFFFFFF), 0.62));
    final inner = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r - 4))
      ..addOval(Rect.fromCircle(center: fw, radius: r - 4));
    c.drawPath(inner, stroke(0.8, _pink, 0.58));

    final sp = Path();
    for (final hub in [rw, fw]) {
      for (var i = 0; i < 18; i++) {
        final a = spin + i * math.pi * 2 / 18;
        sp.moveTo(hub.dx + math.cos(a) * 3, hub.dy + math.sin(a) * 3);
        sp.lineTo(hub.dx + math.cos(a) * (r - 3), hub.dy + math.sin(a) * (r - 3));
      }
    }
    c.drawPath(sp, stroke(0.75, const Color(0xFFD8FFF0), 0.62));
    glowDot(c, rw, 2.8, _gold, 0.94);
    glowDot(c, fw, 2.8, _gold, 0.94);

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
    drawGlowStroke(frame, 8.5, _rose, 0.28);
    c.drawPath(frame, stroke(4.2, _rose, 1, mode: BlendMode.srcOver)..shader = grad);
    c.drawPath(frame.shift(const Offset(-0.7, -1.0)), stroke(1.0, const Color(0xFFFFFFFF), 0.52));

    // Graceful Vietnamese twilight cyclist (flowing pastel dress / Áo Dài flap, scarf & Nón Lá!)
    final bob = math.sin(ca * 2) * 1.1;
    final shoulder = Offset(-6.5, -56.5 + bob);
    final riderHead = Offset(-2.0, -65.5 + bob);
    final hands = Offset(headTube.dx - 6.5, headTube.dy - 10.5);

    final skirtSway = math.sin(t * 28) * 3.0;
    final skirt = Path()
      ..moveTo(shoulder.dx - 3, shoulder.dy + 8)
      ..cubicTo(-22, -40, -38 + skirtSway, -22, -34 + skirtSway, -15)
      ..quadraticBezierTo(-17, -14 + bob, -4, -22)
      ..lineTo(shoulder.dx + 3.5, shoulder.dy + 8)
      ..close();
    c.drawPath(
      skirt,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          shoulder,
          const Offset(-22, -14),
          [const Color(0xFFFFF5FA), const Color(0xFFFFA2CA), const Color(0xFFD672A8)],
          const [0.0, 0.58, 1.0],
        ),
    );

    final kneeNear = solveKnee(hip, pNear);
    c.drawPath(
      Path()
        ..moveTo(hip.dx + 1, hip.dy + 2)
        ..quadraticBezierTo(kneeNear.dx, kneeNear.dy, pNear.dx, pNear.dy),
      stroke(3.3, const Color(0xFFFFDFD6), 0.96, mode: BlendMode.srcOver),
    );
    glowDot(c, pNear, 2.0, _gold, 0.92);
    c.drawLine(pFar, pNear, stroke(2.0, _gold, 0.90));
    glowDot(c, bb, 3.0, _gold, 0.95);

    c.drawPath(
      Path()
        ..moveTo(shoulder.dx, shoulder.dy)
        ..lineTo(hip.dx + 1, hip.dy),
      stroke(6.2, const Color(0xFFFFF6FB), 0.96, mode: BlendMode.srcOver),
    );
    final elbow = Offset.lerp(shoulder, hands, 0.52)!.translate(0, 3.2);
    c.drawPath(
      Path()
        ..moveTo(shoulder.dx + 1, shoulder.dy + 1.5)
        ..quadraticBezierTo(elbow.dx, elbow.dy, hands.dx, hands.dy),
      stroke(2.6, const Color(0xFFFFE6DE), 0.96, mode: BlendMode.srcOver),
    );

    // Long fluttering golden-rose silk scarf streaming in the breeze
    final w1 = math.sin(t * 32) * 4.8;
    final w2 = math.cos(t * 26) * 6.8;
    final scarf = Path()
      ..moveTo(shoulder.dx - 1, shoulder.dy - 1.5)
      ..cubicTo(-24, shoulder.dy - 5 + w1, -46, shoulder.dy + 2 - w1, -68, shoulder.dy - 3 + w2);
    drawGlowStroke(scarf, 4.4, _pink, 0.38);
    c.drawPath(scarf, stroke(2.3, _gold, 0.94));

    // Flowing dark hair & charming conical Nón Lá sun-hat with pink silk chin-ribbon
    final hair = Path()
      ..moveTo(riderHead.dx - 2, riderHead.dy - 1.5)
      ..cubicTo(-15, riderHead.dy + 1, -26, riderHead.dy + 6 + w1 * 0.5, -36, riderHead.dy + 9 - w1 * 0.4);
    c.drawPath(hair, stroke(4.0, const Color(0xFF241436), 0.96, mode: BlendMode.srcOver));
    c.drawCircle(riderHead, 5.2, pooledPaint()..color = const Color(0xFFFFE8DF));
    final nonLa = Path()
      ..moveTo(riderHead.dx - 11.5, riderHead.dy - 2.2)
      ..lineTo(riderHead.dx - 0.8, riderHead.dy - 11.2)
      ..lineTo(riderHead.dx + 9.5, riderHead.dy - 2.8)
      ..quadraticBezierTo(riderHead.dx - 1.0, riderHead.dy - 0.4, riderHead.dx - 11.5, riderHead.dy - 2.2)
      ..close();
    c.drawPath(
      nonLa,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          riderHead.translate(-8, -11),
          riderHead.translate(8, -2),
          const [Color(0xFFFFF4D2), Color(0xFFEAC27C)],
        ),
    );
    c.drawLine(
      riderHead.translate(-2.5, -2.0),
      riderHead.translate(-0.8, 3.5),
      stroke(0.95, _pink, 0.92, mode: BlendMode.srcOver),
    );

    // Wicker front basket overflowing with sculpted pink roses, crimson buds & golden cúc họa mi
    // (drawn with srcOver so every tiny blossom stays crisp & vivid — zero white blowout!)
    final basket = RRect.fromRectAndRadius(
      const Rect.fromLTWH(33, -31, 24, 15),
      const Radius.circular(3.5),
    );
    // Soft warm honey-wicker fill & woven lattice
    c.drawRRect(
      basket,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          const Offset(33, -31),
          const Offset(57, -16),
          const [Color(0xD89E6830), Color(0xD85E3918)],
        ),
    );
    c.drawRRect(basket, stroke(1.7, _gold, 0.94, mode: BlendMode.srcOver));
    for (var i = 0; i < 4; i++) {
      c.drawLine(Offset(38.0 + i * 4.8, -31), Offset(38.0 + i * 4.8, -16), stroke(0.75, _gold, 0.55, mode: BlendMode.srcOver));
    }
    c.drawLine(const Offset(33, -23.5), const Offset(57, -23.5), stroke(0.75, _gold, 0.50, mode: BlendMode.srcOver));

    // Tiny emerald leaves peeking along basket rim
    for (var i = 0; i < 5; i++) {
      final lx = 36.0 + i * 4.6;
      c.drawOval(
        Rect.fromCenter(center: Offset(lx, -31.8), width: 5.5, height: 2.8),
        pooledPaint()..color = const Color(0xFF349E6E),
      );
    }
    // 7 Sculpted mini roses & golden daisies arranged in a lush bouquet mound
    const flowerSpecs = [
      (37.5, -34.0, 3.6, Color(0xFFFF5E9A), Color(0xFFFFC8DF)),
      (42.0, -37.2, 4.0, Color(0xFFE63062), Color(0xFFFF98BE)),
      (46.5, -38.0, 4.1, Color(0xFFFFC846), Color(0xFFFFF4B8)),
      (51.2, -36.6, 3.9, Color(0xFFFF6CA6), Color(0xFFFFD4E6)),
      (54.8, -33.8, 3.4, Color(0xFFF04878), Color(0xFFFFB2CE)),
      (40.0, -33.2, 3.3, Color(0xFFFFD866), Color(0xFFFFF8D6)),
      (49.2, -33.4, 3.4, Color(0xFFFF84B8), Color(0xFFFFE4F0)),
    ];
    for (var i = 0; i < flowerSpecs.length; i++) {
      final fs = flowerSpecs[i];
      final bobF = math.sin(t * 20 + i * 1.4) * 0.7;
      final fc = Offset(fs.$1, fs.$2 + bobF);
      c.drawCircle(fc, fs.$3, pooledPaint()..color = fs.$4);
      c.drawCircle(fc.translate(-0.5, -0.5), fs.$3 * 0.55, pooledPaint()..color = fs.$5);
      c.drawCircle(fc, fs.$3 * 0.24, pooledPaint()..color = _gold);
    }
    softGlow(c, const Offset(45, -35), 18, 12, _pink, 0.26);
  }
}

// ───────────────────────────── FIREWORKS (7 s — 100 💎) ─────────────────────────────

class _Shell {
  const _Shell(this.t0, this.fx, this.fy, this.kind, this.c1, this.c2, {this.scale = 1.0});
  final double t0, fx, fy, scale;
  // 0: double-ring peony, 1: chrysanthemum, 2: golden willow waterfall,
  // 3: tilted Saturn ring, 4: rose heart
  final int kind;
  final Color c1, c2;
}

/// Dramatic Multi-Stage Saigon Riverfront Night Fireworks ("Pháo Hoa Bến Bạch Đằng"):
/// - Subtle iconic Saigon skyline silhouette (Landmark 81, Bitexco, Ba Son bridge)
///   resting above the Saigon River with LIVE dynamic color-matched water reflections!
/// - 10 choreographed multi-stage shells: whistling spirals -> double-ring peony,
///   chrysanthemum, glowing heart, Saturn ring -> grand 3-shell Golden Willow finale!
/// - Glittering cascading waterfall embers drifting gently toward the river.
///
/// 60 FPS Zero-Lag Contract: ALL spark heads, crackling stars, rising tails,
/// embers, and river shimmer reflections batched in ONE preallocated `SpriteBatch`!
class FireworksScene extends VfxScene {
  static const _cyan = Color(0xFF55E8FF);
  static const _mag = Color(0xFFFF5CE2);
  static const _rose = Color(0xFFFF689D);
  static const _gold = Color(0xFFFFD05C);
  static const _amber = Color(0xFFFF9838);
  static const _mint = Color(0xFF6EFFC8);
  static const _white = Color(0xFFFFF8E6);

  static const _shells = [
    // Stage 1: Opening whistling salvo
    _Shell(0.02, 0.48, 0.28, 0, _gold, _white, scale: 1.02),
    _Shell(0.11, 0.26, 0.36, 1, _cyan, _mint, scale: 0.94),
    _Shell(0.20, 0.72, 0.33, 4, _rose, _white, scale: 0.98),
    // Stage 2: Rich mid-festival variety (willow + Saturn + chrysanthemum)
    _Shell(0.31, 0.38, 0.25, 2, _gold, Color(0xFFFFEDBA), scale: 1.06),
    _Shell(0.41, 0.68, 0.40, 3, _mag, _cyan, scale: 0.98),
    _Shell(0.50, 0.28, 0.30, 0, _rose, _gold, scale: 0.96),
    _Shell(0.57, 0.54, 0.34, 1, _cyan, _white, scale: 0.96),
    // Stage 3: Grand Triple-Salvo Saigon Finale (all 3 blossom together at t = 0.72..0.94!)
    _Shell(0.64, 0.50, 0.24, 2, _gold, _white, scale: 1.24),
    _Shell(0.65, 0.25, 0.33, 0, _mag, _gold, scale: 1.00),
    _Shell(0.66, 0.75, 0.32, 1, _cyan, _mint, scale: 1.00),
  ];

  static const _rise = 0.085;
  static const _life = 0.29;

  final SpriteBatch _batch = SpriteBatch(1024);

  @override
  double get vignetteRadius => 0.94;

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width, h = size.height;
    final sc = w / 400.0;
    final riverY = h * 0.695;
    final sparksPerShell = GiftDensityGovernor.instance.scale(92);

    _batch.clear();

    // 1. Subtle Saigon twilight river & skyline silhouette (softly framed inside vignette)
    _paintSaigonRiverfront(canvas, size, riverY, sc, t);

    // 2. Choreographed 10-shell barrage + live water reflections!
    for (var si = 0; si < _shells.length; si++) {
      final s = _shells[si];
      final lt = t - s.t0;
      if (lt < 0) continue;
      final target = Offset(w * s.fx, h * s.fy);
      final start = Offset(w * (0.5 + (s.fx - 0.5) * 0.48), riverY + 6 * sc);

      if (lt < _rise) {
        final u = lt / _rise;
        final e = 1.0 - math.pow(1.0 - u, 2).toDouble();
        final head = Offset.lerp(start, target, e)!.translate(math.sin(u * 20 + si) * 3.8 * sc, 0);
        // Whistling comet tail
        for (var k = 0; k < 14; k++) {
          final kk = k / 14.0;
          final eu = (e - kk * 0.24).clamp(0.0, 1.0);
          final o = Offset.lerp(start, target, eu)!.translate(
            math.sin(eu * 24 + si) * 3.2 * sc + (hash(k + si * 50) - 0.5) * 5.5 * sc * kk,
            kk * 4.5 * sc,
          );
          _batch.addColor(o.dx, o.dy, (3.8 - kk * 2.2) * sc, _gold, (1.0 - kk) * 0.92);
        }
        _batch.addColor(head.dx, head.dy, 10.5 * sc, _white, 0.98, tile: VfxGlowSprites.tileStar);
        continue;
      }

      final bt = (lt - _rise) / _life;
      if (bt > 1.0) continue;
      final core = 0.28 + 0.72 * smoothstep(0.0, 0.16, bt);
      final flash = math.exp(-bt * 6.5) * (1.0 - bt);

      // Luminous night-sky flash illumination around the detonating shell
      softGlow(canvas, target, 210 * sc * s.scale, 210 * sc * s.scale, s.c1, 0.34 * flash);
      softGlow(canvas, target, 78 * sc * s.scale, 78 * sc * s.scale, _white, 0.28 * math.exp(-bt * 16));

      // Soft feathered detonation air-pulse (fades rapidly by bt=0.28 so it never looks like a solid circle!)
      if (bt < 0.28) {
        final st = bt / 0.28;
        final pulseA = (1.0 - st) * (1.0 - st) * 0.26;
        canvas.drawCircle(
          target,
          (16 + 110 * st) * sc * s.scale,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.8 * (1.0 - st) + 0.3) * sc
            ..color = withA(s.c2, pulseA),
        );
      }

      // Live shimmering water reflection directly beneath each detonating shell!
      final refFade = (1.0 - smoothstep(0.32, 0.96, bt)) * (0.55 + 0.45 * core);
      if (refFade > 0.02) {
        _paintWaterReflection(canvas, target.dx, riverY, sc, s.c1, s.c2, refFade, t, si);
      }

      _burst(canvas, target, sc, s, si, bt, core, sparksPerShell);
    }

    // 3. Cascading glittering golden waterfall embers drifting smoothly toward Saigon River
    final emberN = GiftDensityGovernor.instance.scale(54);
    for (var i = 0; i < emberN; i++) {
      final st = hash(i + 700) * 0.68 + 0.12;
      final age = (t - st) / 0.32;
      if (age < 0 || age > 1) continue;
      final x = w * (0.14 + 0.72 * hash(i + 10)) + math.sin(t * 7.5 + i) * 10 * sc;
      final y = h * (0.22 + 0.26 * hash(i + 20)) + age * 135 * sc;
      final tw = 0.45 + 0.55 * math.sin(t * 38 + i * 2.3);
      final col = i % 3 == 0 ? _white : (i.isEven ? _gold : _amber);
      _batch.addColor(
        x,
        y,
        (2.8 + 2.4 * hash(i + 30)) * sc * (1.0 - age * 0.35),
        col,
        (1.0 - age) * tw * 0.90,
        tile: i % 4 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileEmber,
      );
    }

    // Flush ALL firework sparks, crackles, embers & river reflections in ONE drawRawAtlas!
    _batch.flush(canvas, blendMode: BlendMode.plus);
  }

  void _paintSaigonRiverfront(Canvas c, Size size, double riverY, double sc, double t) {
    final w = size.width, h = size.height;

    // Soft dark-indigo Saigon River water sheen band (keeps corners clean inside vignette)
    c.drawRect(
      Rect.fromLTWH(0, riverY, w, h * 0.22),
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(0, riverY),
          Offset(0, riverY + h * 0.22),
          const [
            Color(0xA60E0A22),
            Color(0x88140F2E),
            Color(0x000A0618),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );

    // Subtle iconic Saigon silhouette: Ba Son bridge pylon (left), Bitexco (center-left), Landmark 81 (right)
    final skyP = pooledPaint()..color = const Color(0xB80E0A1F);
    final skyline = Path()
      ..moveTo(w * 0.04, riverY + 2 * sc)
      ..lineTo(w * 0.04, riverY - 14 * sc)
      ..lineTo(w * 0.14, riverY - 14 * sc)
      ..lineTo(w * 0.14, riverY - 26 * sc)
      ..lineTo(w * 0.20, riverY - 26 * sc)
      ..lineTo(w * 0.20, riverY - 16 * sc)
      // Bitexco Financial Tower with curved helipad silhouette
      ..lineTo(w * 0.30, riverY - 16 * sc)
      ..lineTo(w * 0.315, riverY - 58 * sc)
      ..lineTo(w * 0.348, riverY - 54 * sc)
      ..lineTo(w * 0.365, riverY - 46 * sc)
      ..lineTo(w * 0.355, riverY - 42 * sc)
      ..lineTo(w * 0.362, riverY - 14 * sc)
      // Mid riverfront towers
      ..lineTo(w * 0.48, riverY - 14 * sc)
      ..lineTo(w * 0.48, riverY - 30 * sc)
      ..lineTo(w * 0.56, riverY - 30 * sc)
      ..lineTo(w * 0.56, riverY - 18 * sc)
      ..lineTo(w * 0.68, riverY - 18 * sc)
      // Landmark 81 tiered needle spire
      ..lineTo(w * 0.69, riverY - 44 * sc)
      ..lineTo(w * 0.705, riverY - 44 * sc)
      ..lineTo(w * 0.71, riverY - 68 * sc)
      ..lineTo(w * 0.725, riverY - 68 * sc)
      ..lineTo(w * 0.732, riverY - 94 * sc)
      ..lineTo(w * 0.742, riverY - 94 * sc)
      ..lineTo(w * 0.748, riverY - 62 * sc)
      ..lineTo(w * 0.764, riverY - 62 * sc)
      ..lineTo(w * 0.772, riverY - 38 * sc)
      ..lineTo(w * 0.79, riverY - 38 * sc)
      ..lineTo(w * 0.795, riverY - 16 * sc)
      ..lineTo(w * 0.96, riverY - 16 * sc)
      ..lineTo(w * 0.96, riverY + 2 * sc)
      ..close();
    c.drawPath(skyline, skyP);

    // Ba Son cable-stayed bridge arch silhouette (left-center)
    final bridgeP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * sc
      ..color = const Color(0xAA4A3C72);
    final pylonTop = Offset(w * 0.21, riverY - 48 * sc);
    c.drawLine(Offset(w * 0.19, riverY), pylonTop, bridgeP..strokeWidth = 2.4 * sc);
    bridgeP.strokeWidth = 0.8 * sc;
    for (var k = 1; k <= 4; k++) {
      c.drawLine(pylonTop, Offset(w * (0.21 + k * 0.025), riverY - 6 * sc), bridgeP);
      c.drawLine(pylonTop, Offset(w * (0.19 - k * 0.020), riverY - 6 * sc), bridgeP);
    }

    // Crisp illuminated skyline edge & glowing golden Saigon city windows!
    c.drawPath(
      skyline,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 * sc
        ..color = const Color(0x426E84C8),
    );
    for (var i = 0; i < 28; i++) {
      final wx = w * (0.10 + 0.80 * hash(i + 811));
      final wy = riverY - (4 + 22 * hash(i + 841)) * sc;
      final tw = 0.55 + 0.45 * math.sin(t * 9 + i * 2.1);
      _batch.addColor(wx, wy, 2.6 * sc, i % 4 == 0 ? _cyan : _gold, 0.70 * tw);
    }
    // Landmark 81 vertical architectural light ribs + Bitexco helipad beacon
    for (var tier = 0; tier < 5; tier++) {
      _batch.addColor(w * 0.737, riverY - (24 + tier * 15) * sc, 3.6 * sc, _gold, 0.68);
    }
    _batch.addColor(w * 0.737, riverY - 96 * sc, 7.5 * sc, _cyan, 0.88, tile: VfxGlowSprites.tileStar);
    _batch.addColor(w * 0.355, riverY - 45 * sc, 4.5 * sc, _gold, 0.75);

    // Subtle river horizon highlight line
    c.drawLine(
      Offset(w * 0.08, riverY),
      Offset(w * 0.92, riverY),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..strokeWidth = 1.0 * sc
        ..shader = ui.Gradient.linear(
          Offset(w * 0.08, riverY),
          Offset(w * 0.92, riverY),
          [withA(_gold, 0.0), withA(_gold, 0.34), withA(_cyan, 0.28), withA(_gold, 0.0)],
          const [0.0, 0.35, 0.68, 1.0],
        ),
    );
  }

  void _paintWaterReflection(
    Canvas c,
    double x,
    double riverY,
    double sc,
    Color c1,
    Color c2,
    double fade,
    double t,
    int si,
  ) {
    // Soft broad atmospheric color pool on the Saigon River
    softGlow(c, Offset(x, riverY + 36 * sc), 52 * sc, 28 * sc, c1, fade * 0.24);
    // 10 crisp shimmering horizontal water-wave reflection ribbons!
    final ripP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var r = 0; r < 10; r++) {
      final frac = r / 9.0;
      final ry = riverY + (5 + frac * 78) * sc;
      final sway = math.sin(t * 22 + r * 2.1 + si) * (4 + frac * 11) * sc;
      final halfW = (28 - frac * 14 + math.sin(t * 18 + r * 3.1) * 5) * sc;
      final col = r.isEven ? c1 : c2;
      final a = fade * (1.0 - frac * 0.65);
      ripP
        ..strokeWidth = (2.6 - frac * 1.1) * sc
        ..color = withA(col, a * 0.56);
      c.drawLine(Offset(x + sway - halfW, ry), Offset(x + sway + halfW, ry), ripP);
      if (r % 2 == 0) {
        ripP
          ..strokeWidth = 1.0 * sc
          ..color = withA(_white, a * 0.48);
        c.drawLine(Offset(x + sway - halfW * 0.45, ry), Offset(x + sway + halfW * 0.45, ry), ripP);
      }
    }
  }

  void _burst(
    Canvas c,
    Offset ctr,
    double sc,
    _Shell s,
    int si,
    double bt,
    double core,
    int sparkCount,
  ) {
    final maxR = (s.kind == 2 ? 192 : (s.kind == 1 ? 174 : 154)) * sc * s.scale;
    final grav = (s.kind == 2 ? 124 : 44) * sc;
    final decay = s.kind == 2 ? 2.15 : 3.5;

    for (var i = 0; i < sparkCount; i++) {
      final seed = si * 1000 + i;
      final aParam = i / sparkCount * math.pi * 2;
      double dx, dy;

      if (s.kind == 4) {
        // Parametric glowing heart shell
        final hx = 16 * math.pow(math.sin(aParam), 3).toDouble();
        final hy = -(13 * math.cos(aParam) -
            5 * math.cos(2 * aParam) -
            2 * math.cos(3 * aParam) -
            math.cos(4 * aParam));
        final spread = 0.90 + 0.14 * hash(seed + 9);
        dx = (hx / 17.0) * spread;
        dy = (hy / 17.0) * spread;
      } else if (s.kind == 3) {
        // Double Saturn ring + central star sphere
        if (i % 3 == 0) {
          final ang = hash(seed) * math.pi * 2;
          final sp = 0.46 * math.sqrt(hash(seed + 4));
          dx = math.cos(ang) * sp;
          dy = math.sin(ang) * sp;
        } else {
          dx = math.cos(aParam) * 1.08;
          dy = math.sin(aParam) * 0.34 + math.cos(aParam) * 0.20;
        }
      } else if (s.kind == 0) {
        // Double-ring Imperial Peony (outer ring + vibrant contrasting inner ring!)
        final isInner = i % 3 == 0;
        final ang = aParam + (hash(seed + 1) - 0.5) * 0.08;
        final sp = isInner ? (0.56 + 0.08 * hash(seed + 11)) : (0.94 + 0.10 * hash(seed + 11));
        final tilt = 0.72 + 0.28 * hash(seed + 5);
        dx = math.cos(ang) * sp;
        dy = math.sin(ang) * sp * tilt;
      } else {
        final ang = hash(seed) * math.pi * 2;
        final sp = math.sqrt(hash(seed + 11)) * (s.kind == 1 ? 1.02 : 0.96) + 0.10;
        final tilt = 0.62 + 0.38 * hash(seed + 5);
        dx = math.cos(ang) * sp;
        dy = math.sin(ang) * sp * tilt;
      }

      double radAt(double u) => (1.0 - math.exp(-u * decay)) * maxR;
      Offset at(double u) {
        final r = radAt(u);
        return ctr.translate(dx * r, dy * r + grav * u * u);
      }

      final life = s.kind == 2 ? 1.0 : 0.78 + 0.22 * hash(seed + 3);
      final a = 1.0 - smoothstep(0.36 * life, life, bt);
      if (a <= 0.01) continue;
      final head = at(bt);
      final isInnerPeony = s.kind == 0 && i % 3 == 0;
      final col = isInnerPeony
          ? s.c2
          : mix(s.c1, s.c2, i % 3 == 0 ? 0.78 : hash(seed + 8) * 0.42);
      final tailBack = s.kind == 2 ? 0.26 : 0.16;

      // Crisp silky gradient filament streak
      streak(c, at((bt - tailBack).clamp(0.0, 1.0)), head, (2.2 + 1.6 * a) * sc, col, a * 0.78 * core);

      // Batched spark head + crackling diamond strobe stars (ZERO glowDot overhead!)
      final tw = s.kind == 1 ? 0.55 + 0.45 * math.sin(bt * 52 + i) : 1.0;
      _batch.addColor(
        head.dx,
        head.dy,
        (s.kind == 2 ? 5.8 : 4.8) * sc,
        col,
        a * tw * 0.92 * core,
        tile: s.kind == 2 ? VfxGlowSprites.tileEmber : VfxGlowSprites.tileRadial,
      );
      if (i % 4 == 0 && bt > 0.38 && bt < 0.95) {
        final cr = 0.5 + 0.5 * math.sin(bt * 76 + i * 3);
        if (cr > 0.56) {
          _batch.addColor(
            head.dx + 2 * sc,
            head.dy + 2.5 * sc,
            7.2 * sc,
            _white,
            a * cr * 0.96,
            tile: VfxGlowSprites.tileStar,
          );
        }
      }
    }
  }
}
