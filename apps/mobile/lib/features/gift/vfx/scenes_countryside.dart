import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'plates.dart';
import 'vfx_common.dart';

/// Fullscreen 8 s romantic VFX — "Bình Yên Đồng Quê" (200 💎):
/// - Luminous twilight moon + rising golden-rose Heart-Constellation stars high above
///   the couple (strictly keeping top-center avatar band `y: 0.04..0.12, x: 0.4..0.6` clear!)
/// - Edge-feathered sunset meadow art plate (or poetic moonlit-twilight hills & couple fallback)
/// - Swaying Vietnamese bamboo groves framing left & right edges
/// - Tranquil shimmering lotus pond with floating emerald lily pads, blooming pink lotuses,
///   and 7 drifting glowing Vietnamese Hoa Đăng (river flower lanterns) with water reflections
/// - Gliding sunset birds, rising wishing sky lanterns, swaying golden wheat, 120+ pulsing
///   fireflies, and drifting dandelion wishes batched cleanly via `SpriteBatch`!
///
/// 60 FPS Zero-Lag Contract: ZERO `MaskFilter.blur`, hoisted static paths,
/// batched `SpriteBatch` (`drawRawAtlas`) for fireflies, lantern glows & stars.
class CountrysideScene extends VfxScene {
  static const _sun = Color(0xFFFFB266);
  static const _rose = Color(0xFFFF86B0);
  static const _lotusPink = Color(0xFFFFA8CE);
  static const _gold = Color(0xFFFFDF8E);
  static const _ivory = Color(0xFFFFF8E8);
  static const _fireflyGreen = Color(0xFFC8FF9E);

  final SpriteBatch _batch = SpriteBatch(380);

  static final Path _bambooLeaf = Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(6.5, -2.6, 15.0, 0)
    ..quadraticBezierTo(6.5, 2.6, 0, 0)
    ..close();

  static final Path _lotusPetal = Path()
    ..moveTo(0, 0)
    ..cubicTo(3.2, -2.8, 2.6, -7.2, 0, -9.0)
    ..cubicTo(-2.6, -7.2, -3.2, -2.8, 0, 0)
    ..close();

  // 14 normalized heart-constellation vertices (centred at 0,0 in -1..1)
  static const List<Offset> _heartConstellation = <Offset>[
    Offset(0.00, 0.88),
    Offset(-0.46, 0.46),
    Offset(-0.84, 0.04),
    Offset(-0.96, -0.38),
    Offset(-0.76, -0.78),
    Offset(-0.38, -0.84),
    Offset(0.00, -0.46),
    Offset(0.38, -0.84),
    Offset(0.76, -0.78),
    Offset(0.96, -0.38),
    Offset(0.84, 0.04),
    Offset(0.46, 0.46),
  ];

  @override
  double get vignetteRadius =>
      PlateCache.peek(PlateCache.couple) != null ? 0.95 : kVfxVignetteRadius;

  double _ridge(double x, double w, int layer, double t) {
    final u = x / w;
    switch (layer) {
      case 0:
        return 0.56 + 0.028 * math.sin(u * 5 + 1) + 0.015 * math.sin(u * 11);
      case 1:
        return 0.63 + 0.032 * math.sin(u * 4 + 3.1) + 0.012 * math.sin(u * 9 + 1);
      default:
        return 0.70 + 0.024 * math.sin(u * 3 + 0.4) + 0.009 * math.sin(u * 8);
    }
  }

  Path _hill(Size s, int layer, double t) {
    final p = Path()..moveTo(0, s.height);
    const steps = 40;
    for (var i = 0; i <= steps; i++) {
      final x = s.width * (i / steps);
      p.lineTo(x, _ridge(x, s.width, layer, t) * s.height);
    }
    p.lineTo(s.width, s.height);
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width, h = size.height;
    final sc = w / 400.0;
    final breathe = math.sin(t * math.pi * 2 * 4);
    _batch.clear();

    final plate = PlateCache.peek(PlateCache.couple);
    if (plate == null) {
      PlateCache.ensure(PlateCache.couple);
    } else {
      _plateScene(canvas, size, plate, t, sc, breathe);
      return;
    }

    // Procedural poetic Vietnamese countryside twilight fallback
    softGlow(canvas, Offset(w * 0.5, h * 0.56), w * 0.55, h * 0.14, _sun, 0.52);
    softGlow(canvas, Offset(w * 0.5, h * 0.56), w * 0.30, h * 0.07, const Color(0xFFFFE3B0), 0.52);
    softGlow(canvas, Offset(w * 0.5, h * 0.50), w * 0.58, h * 0.18, _rose, 0.18);

    const fills = [
      [Color(0xFF5D3464), Color(0xFF261530)],
      [Color(0xFF442748), Color(0xFF1C1226)],
      [Color(0xFF2A1934), Color(0xFF120B1A)],
    ];
    for (var l = 0; l < 3; l++) {
      final path = _hill(size, l, t);
      final top = (_ridge(w * 0.5, w, l, t) - 0.04) * h;
      canvas.drawPath(
        path,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            Offset(0, top),
            Offset(0, h * 0.88),
            [withA(fills[l][0], 0.92), withA(fills[l][1], 0.95)],
          ),
      );
      final rim = Path();
      const rimSteps = 40;
      for (var i = 0; i <= rimSteps; i++) {
        final x = w * (i / rimSteps);
        final y = _ridge(x, w, l, t) * h;
        i == 0 ? rim.moveTo(x, y) : rim.lineTo(x, y);
      }
      canvas.drawPath(
        rim,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9.0 * sc
          ..color = withA(_sun, (0.30 - l * 0.06) * 0.28),
      );
      canvas.drawPath(
        rim,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.4 * sc
          ..color = withA(_sun, (0.30 - l * 0.06) * 0.56),
      );
      canvas.drawPath(
        rim,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1 * sc
          ..color = withA(_gold, 0.72 - l * 0.12),
      );
    }

    final cx = w * 0.5;
    final cy = _ridge(cx, w, 1, t) * h + 6 * sc;
    _couple(canvas, Offset(cx - 14 * sc, cy), sc * 2.05, t, breathe);
    _livingCountrysideDetails(canvas, size, h * 0.44, h * 0.74, sc, t);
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

    // Soft feathery warm sun-haze rays (3-stop gradient fading smoothly from 0 at
    // origin -> gentle mist -> 0 so there is NEVER a hard wedge seam in the sky!)
    final sun = horizon.translate(0, 12 * sc);
    for (var i = 0; i < 5; i++) {
      final a = -math.pi * 0.5 + (i - 2) * 0.24 + math.sin(t * 2.2 + i) * 0.03;
      final len = h * 0.30;
      final tip = sun.translate(math.cos(a) * len, math.sin(a) * len);
      final perp = Offset(-math.sin(a), math.cos(a));
      final p = Path()
        ..moveTo(sun.dx - perp.dx * 10 * sc, sun.dy - perp.dy * 10 * sc)
        ..lineTo(sun.dx + perp.dx * 10 * sc, sun.dy + perp.dy * 10 * sc)
        ..lineTo(tip.dx + perp.dx * 46 * sc, tip.dy + perp.dy * 46 * sc)
        ..lineTo(tip.dx - perp.dx * 46 * sc, tip.dy - perp.dy * 46 * sc)
        ..close();
      final peakA = 0.038 + 0.015 * math.sin(t * 5 + i);
      canvas.drawPath(
        p,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            sun,
            tip,
            [withA(_gold, 0.0), withA(_gold, peakA), withA(_gold, 0.0)],
            const [0.0, 0.35, 1.0],
          ),
      );
    }

    _livingCountrysideDetails(canvas, size, horizon.dy, dst.top + rh * 0.78, sc, t);
  }

  /// Shared poetic Vietnamese countryside details — keeps top-centre avatar zone
  /// (`y: 0.04..0.12, x: 0.40..0.60`) 100% transparent!
  void _livingCountrysideDetails(
    Canvas canvas,
    Size size,
    double horizonY,
    double meadowBaseY,
    double sc,
    double t,
  ) {
    final w = size.width, h = size.height;

    // 1. Luminous Warm Champagne-Gold Full Moon in upper-right sky (clear of x: 0.40..0.60, y < 0.14!)
    final moonCtr = Offset(w * 0.77, h * 0.215);
    final moonR = 16.0 * sc;
    _batch.addColor(moonCtr.dx, moonCtr.dy, moonR * 4.2, _gold, 0.28);
    _batch.addColor(moonCtr.dx, moonCtr.dy, moonR * 2.1, _ivory, 0.44);
    canvas.drawCircle(
      moonCtr,
      moonR,
      pooledPaint()
        ..shader = ui.Gradient.radial(
          moonCtr.translate(-moonR * 0.25, -moonR * 0.25),
          moonR * 1.25,
          const [Color(0xFFFFFFF6), Color(0xFFFFF0C2), Color(0xFFFFCE76), Color(0xFFE09F46)],
          const [0.0, 0.48, 0.82, 1.0],
        ),
    );
    canvas.drawCircle(
      moonCtr,
      moonR - 0.5,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8 * sc
        ..color = withA(_ivory, 0.72),
    );

    // 2. Rising Celestial Heart-Constellation Stars above the couple (`y: 0.20..0.37`)
    final constEnv = smoothstep(0.14, 0.38, t) * (1.0 - smoothstep(0.88, 1.0, t));
    if (constEnv > 0.01) {
      final hCtr = Offset(w * 0.50, h * 0.285 - t * 14 * sc);
      final hRad = 44.0 * sc * (0.86 + 0.14 * smoothstep(0.14, 0.55, t));
      final revealCount = (_heartConstellation.length * smoothstep(0.16, 0.62, t)).clamp(0.0, _heartConstellation.length.toDouble());
      final threadP = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05 * sc
        ..color = withA(_gold, 0.38 * constEnv);

      for (var i = 0; i < _heartConstellation.length; i++) {
        final starVis = (revealCount - i).clamp(0.0, 1.0);
        if (starVis <= 0.01) continue;
        final pt = hCtr + Offset(_heartConstellation[i].dx * hRad, _heartConstellation[i].dy * hRad);
        final nextIdx = (i + 1) % _heartConstellation.length;
        final nextVis = (revealCount - nextIdx).clamp(0.0, 1.0);
        if (nextVis > 0.15) {
          final nextPt = hCtr + Offset(_heartConstellation[nextIdx].dx * hRad, _heartConstellation[nextIdx].dy * hRad);
          canvas.drawLine(pt, Offset.lerp(pt, nextPt, nextVis)!, threadP);
        }
        final tw = 0.55 + 0.45 * math.sin(t * 18 + i * 1.7);
        _batch.addColor(
          pt.dx,
          pt.dy,
          (6.5 + 3.0 * tw) * sc,
          i.isEven ? _gold : _rose,
          constEnv * starVis * 0.94,
          tile: VfxGlowSprites.tileStar,
        );
      }
    }

    // 3. 5 Gracefully flapping twilight birds gliding across the amber horizon
    final birdP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.25 * sc;
    for (var b = 0; b < 5; b++) {
      final bx = lerp(w * 0.20, w * 0.80, ((t * 0.45 + b * 0.13) % 1.0));
      final by = (horizonY - (24 + b * 9) * sc + math.sin(t * 6 + b) * 3 * sc)
          .clamp(h * 0.25, h * 0.60);
      final flap = math.sin(t * 28 + b * 1.4) * 3.2 * sc;
      final wingW = (5.2 - b * 0.45) * sc;
      birdP.color = withA(const Color(0xFF3D1D33), 0.68);
      final bird = Path()
        ..moveTo(bx - wingW, by - flap)
        ..quadraticBezierTo(bx - wingW * 0.4, by - 2.2 * sc, bx, by)
        ..quadraticBezierTo(bx + wingW * 0.4, by - 2.2 * sc, bx + wingW, by - flap);
      canvas.drawPath(bird, birdP);
    }

    // 4. 6 Warm glowing wishing sky lanterns lifting softly from the valley
    for (var i = 0; i < 6; i++) {
      final ph = (t * (0.48 + 0.22 * hash(i + 33)) + i / 6.0) % 1.0;
      final lx = w * (0.18 + 0.64 * hash(i + 71)) + math.sin(ph * 7 + i) * 10 * sc;
      final ly = (horizonY + 12 * sc - ph * h * 0.22).clamp(h * 0.24, h * 0.72);
      final fade = smoothstep(0.0, 0.18, ph) * (1 - smoothstep(0.78, 1.0, ph));
      if (fade > 0.02) {
        _batch.addColor(lx, ly, 12.0 * sc, _sun, 0.46 * fade);
        _batch.addColor(lx, ly, 4.2 * sc, _ivory, 0.90 * fade);
      }
    }

    // 5. Swaying Vietnamese Bamboo Silhouettes framing left & right edges
    _paintSwayingBamboo(canvas, Offset(w * 0.06, h * 0.86), h * 0.42, 1.0, sc, t);
    _paintSwayingBamboo(canvas, Offset(w * 0.105, h * 0.88), h * 0.34, 0.85, sc, t + 0.4);
    _paintSwayingBamboo(canvas, Offset(w * 0.94, h * 0.86), h * 0.44, -1.0, sc, t + 0.2);
    _paintSwayingBamboo(canvas, Offset(w * 0.895, h * 0.88), h * 0.35, -0.82, sc, t + 0.6);

    // 6. Swaying golden meadow wheat ears catching warm twilight rim light
    final wheat = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < GiftDensityGovernor.instance.scale(56); i++) {
      final fx = w * (0.12 + 0.76 * hash(i + 410));
      final base = (meadowBaseY - 20 * sc + hash(i + 420) * 26 * sc).clamp(h * 0.56, h * 0.74);
      final hgt = (15 + 18 * hash(i + 430)) * sc;
      final sway = math.sin(t * 8 + fx * 0.03 + i) * 5.2 * sc;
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
        _batch.addColor(tip.dx, tip.dy, 2.8 * sc, _gold, 0.62);
      }
    }

    // 7. Tranquil Moonlit Countryside Lotus Pond + 7 Floating River Flower Lanterns (Hoa Đăng)
    _paintLotusPondAndLanterns(canvas, size, h * 0.745, sc, t);

    // 8. 125 Pulsing emerald-gold fireflies dancing across meadow & lotus pond (batched!)
    final ffCount = GiftDensityGovernor.instance.scale(125);
    for (var i = 0; i < ffCount; i++) {
      final fx = hash(i + 100), fy = hash(i + 200);
      final o = Offset(
        w * (0.10 + 0.80 * fx) + math.sin(t * 5.5 + i * 1.3) * 14 * sc,
        (horizonY - 10 * sc + h * 0.38 * fy + math.cos(t * 4.5 + i * 0.7) * 10 * sc)
            .clamp(h * 0.30, h * 0.88),
      );
      final pulse = math.pow(0.5 + 0.5 * math.sin(t * 16 + i * 2.4), 2).toDouble();
      final col = i % 3 == 0 ? _fireflyGreen : _gold;
      _batch.addColor(
        o.dx,
        o.dy,
        (2.4 + 2.6 * hash(i + 300)) * sc,
        col,
        pulse * 0.94,
        tile: i % 7 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }

    // 9. 18 Delicate drifting gossamer dandelion wishes framing the sides & sky (keeping couple clear!)
    for (var i = 0; i < GiftDensityGovernor.instance.scale(18); i++) {
      final ph = (t * (0.52 + hash(i) * 0.4) + hash(i + 40)) % 1.0;
      final onLeft = i.isEven;
      final ox = onLeft
          ? lerp(w * 0.08, w * 0.36, ph) + math.sin(ph * 10 + i) * 6 * sc
          : lerp(w * 0.64, w * 0.92, ph) + math.sin(ph * 10 + i) * 6 * sc;
      final oy = (horizonY + h * 0.14 * hash(i + 60) - ph * 56 * sc + math.cos(ph * 8 + i) * 7 * sc)
          .clamp(h * 0.24, h * 0.72);
      final a = smoothstep(0, 0.18, ph) * (1 - smoothstep(0.78, 1, ph));
      _seed(canvas, Offset(ox, oy), sc, a, t + i);
    }

    // Flush ALL fireflies, constellation stars, moon glow, lotus & river lantern halos in ONE call!
    _batch.flush(canvas, blendMode: BlendMode.plus);
  }

  void _paintSwayingBamboo(
    Canvas c,
    Offset base,
    double height,
    double leanSign,
    double sc,
    double t,
  ) {
    final sway = math.sin(t * 4.2 + base.dx * 0.02) * 9.0 * sc;
    final tip = Offset(base.dx + leanSign * 44 * sc + sway, base.dy - height);
    final ctrl = Offset(base.dx + leanSign * 10 * sc + sway * 0.28, base.dy - height * 0.62);

    c.drawPath(
      Path()
        ..moveTo(base.dx, base.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.0 * sc
        ..color = const Color(0xBB142828),
    );
    // Subtle moonlit rim highlight along stalk
    c.drawPath(
      Path()
        ..moveTo(base.dx + 1.0 * sc, base.dy)
        ..quadraticBezierTo(ctrl.dx + 1.0 * sc, ctrl.dy, tip.dx + 1.0 * sc, tip.dy),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8 * sc
        ..color = withA(_gold, 0.26),
    );

    final leafP = pooledPaint()..color = const Color(0xC01A3634);
    for (var n = 2; n <= 6; n++) {
      final u = n / 6.4;
      final mu = 1.0 - u;
      final px = mu * mu * base.dx + 2 * mu * u * ctrl.dx + u * u * tip.dx;
      final py = mu * mu * base.dy + 2 * mu * u * ctrl.dy + u * u * tip.dy;
      for (var lf = 0; lf < 3; lf++) {
        final ang = leanSign * (0.35 + lf * 0.38) - 0.5 + math.sin(t * 6 + n + lf) * 0.08;
        c.save();
        c.translate(px, py);
        c.rotate(ang);
        c.scale(sc * (0.9 + lf * 0.14), sc);
        c.drawPath(_bambooLeaf, leafP);
        c.restore();
      }
    }
  }

  void _paintLotusPondAndLanterns(Canvas c, Size size, double pondTopY, double sc, double t) {
    final w = size.width, h = size.height;
    final pondH = h * 0.145;

    // Shimmering tranquil twilight river/pond gradient
    c.drawRect(
      Rect.fromLTWH(w * 0.04, pondTopY, w * 0.92, pondH),
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(0, pondTopY),
          Offset(0, pondTopY + pondH),
          const [
            Color(0x00121830),
            Color(0x98131B36),
            Color(0xA6192240),
            Color(0x000E1024),
          ],
          const [0.0, 0.22, 0.72, 1.0],
        ),
    );

    // Moonlit water ripple lines
    final ripP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.95 * sc;
    for (var i = 0; i < 8; i++) {
      final rx = w * (0.16 + 0.68 * hash(i + 911)) + math.sin(t * 5.0 + i) * 7 * sc;
      final ry = pondTopY + (12 + i * 10.5) * sc;
      final len = (18 + 20 * hash(i + 921)) * sc;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * 10 + i * 1.9));
      ripP.color = withA(i.isEven ? _gold : const Color(0xFF9AC8FF), 0.26 * tw);
      c.drawLine(Offset(rx - len * 0.5, ry), Offset(rx + len * 0.5, ry), ripP);
    }

    // Floating emerald lily pads & blooming pink lotus blossoms
    const pads = [
      (0.19, 0.28, 1.0),
      (0.32, 0.68, 1.15),
      (0.71, 0.36, 1.05),
      (0.82, 0.62, 0.95),
    ];
    for (var i = 0; i < pads.length; i++) {
      final px = w * pads[i].$1 + math.sin(t * 3.5 + i) * 2.5 * sc;
      final py = pondTopY + pondH * pads[i].$2;
      final ps = pads[i].$3 * sc;
      c.drawOval(
        Rect.fromCenter(center: Offset(px, py + 2.5 * ps), width: 22 * ps, height: 8.5 * ps),
        pooledPaint()..color = const Color(0xBB19443A),
      );
      // Small blooming lotus petals on alternating lily pads
      if (i.isEven) {
        c.save();
        c.translate(px, py + 1.0 * ps);
        for (var k = -2; k <= 2; k++) {
          c.save();
          c.rotate(k * 0.36);
          c.scale(ps * 0.92, ps * 0.92);
          c.drawPath(_lotusPetal, pooledPaint()..color = withA(_lotusPink, 0.85));
          c.restore();
        }
        c.restore();
      }
    }

    // 7 Glowing Floating River Flower Lanterns (Hoa Đăng) drifting gently left -> right!
    for (var i = 0; i < 7; i++) {
      final drift = ((t * (0.20 + 0.06 * hash(i + 501)) + i / 7.0) % 1.0);
      final lx = lerp(w * 0.14, w * 0.86, drift);
      final depthFrac = 0.20 + 0.62 * hash(i + 521);
      final ly = pondTopY + pondH * depthFrac + math.sin(t * 7.0 + i * 2.1) * 1.8 * sc;
      final ls = (0.72 + 0.42 * depthFrac) * sc;
      final fade = smoothstep(0.0, 0.12, drift) * (1.0 - smoothstep(0.86, 1.0, drift));
      if (fade <= 0.02) continue;
      final flick = 0.82 + 0.18 * math.sin(t * 26 + i * 3.1);

      // Soft lotus reflection shimmering below the floating lantern
      _batch.addColor(lx, ly + 8.5 * ls, 14.5 * ls, _sun, 0.32 * fade * flick, tile: VfxGlowSprites.tileMist);
      _batch.addColor(lx, ly - 1.5 * ls, 16.0 * ls, _lotusPink, 0.34 * fade * flick);
      _batch.addColor(lx, ly - 3.0 * ls, 6.2 * ls, _gold, 0.92 * fade * flick);

      // Sculpted blooming lotus cup + warm golden candle heart
      c.save();
      c.translate(lx, ly);
      for (var p = -2; p <= 2; p++) {
        c.save();
        c.rotate(p * 0.40);
        c.scale(ls * 1.05, ls * 0.95);
        c.drawPath(
          _lotusPetal,
          pooledPaint()..color = withA(p.abs() == 2 ? _rose : _lotusPink, 0.92 * fade),
        );
        c.restore();
      }
      c.drawCircle(Offset(0, -3.2 * ls), 2.0 * ls, pooledPaint()..color = withA(_ivory, 0.96 * fade * flick));
      c.restore();
    }
  }

  void _seed(Canvas c, Offset o, double sc, double a, double rot) {
    if (a <= 0.02) return;
    // Delicate gossamer dandelion pappus fan + tiny warm seed tail (never a flat asterisk!)
    final stemP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.55 * sc
      ..color = withA(_ivory, a * 0.44);
    final tilt = math.sin(rot * 1.6) * 0.28;
    final tail = o + Offset(math.sin(tilt) * 5.2 * sc, math.cos(tilt) * 5.2 * sc);
    c.drawLine(o, tail, stemP);
    for (var k = -2; k <= 2; k++) {
      final ang = -math.pi * 0.5 + tilt + k * 0.34;
      c.drawLine(o, o + Offset(math.cos(ang), math.sin(ang)) * 3.8 * sc, stemP);
    }
    _batch.addColor(o.dx, o.dy - 1.5 * sc, 4.2 * sc, _gold, a * 0.46);
    _batch.addColor(o.dx, o.dy - 1.0 * sc, 1.8 * sc, _ivory, a * 0.72);
  }

  void _couple(Canvas c, Offset base, double s, double t, double br) {
    c.save();
    c.translate(base.dx, base.dy);
    const body = Color(0xFF1B0F22);
    final rimOuter = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4.6 * s
      ..color = withA(_gold, 0.26);
    final rim = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4 * s
      ..color = withA(_gold, 0.78);
    final fill = pooledPaint()..color = body;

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
      c.drawPath(p, rimOuter);
      c.drawPath(p, rim);
    }
    final bHead = Offset(0.2 * s, -30 * s + br * 0.4 * s);
    final gHead = Offset(10.5 * s, -26 * s - br * 0.3 * s);
    c.drawCircle(bHead, 5.4 * s, rimOuter);
    c.drawCircle(gHead, 4.9 * s, rimOuter);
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
