import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Rồng vàng thịnh vượng — 599 💎 legendary, 13 s.
///
/// Composition (back to front):
///   1. ember sky + rolling cloud banks (5 layers, parallax by depth);
///   2. a distant sun disc behind the clouds;
///   3. the dragon body: a sine spine sampled into a tapered ribbon, with
///      scale rows, dorsal fin, mane, horns, whiskers, claws and a pearl;
///   4. fire embers rising; 5. additive bloom + golden haze.
///
/// The dragon is a *ribbon* rather than a set of circles: for each sample `i`
/// along the spine the code computes the tangent, the normal, and a width from
/// a tapered profile, then emits the left/right edge points into a single Path.
/// That is what makes the body read as one continuous serpent instead of a
/// sausage of ellipses.
class GoldenDragonScene extends PaintedGiftScene {
  const GoldenDragonScene();

  @override
  String get code => 'rongvang';

  @override
  String get name => 'Rồng vàng thịnh vượng';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 52;

  // ------------------------------------------------------------------ palette
  static const Color _goldDark = Color(0xFF7A4A08);
  static const Color _gold = Color(0xFFE8A317);
  static const Color _goldBright = Color(0xFFFFD86B);
  static const Color _goldWhite = Color(0xFFFFF6D6);
  static const Color _emberRed = Color(0xFFE85D1F);
  static const Color _skyTop = Color(0xFF1A0A0E);
  static const Color _skyBottom = Color(0xFF3D1608);
  static const Color _cloudLight = Color(0xFF8A4A1C);
  static const Color _cloudDark = Color(0xFF2A1108);

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final rng = SceneRng(code);
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(
      Offset.zero & size,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );

    _paintSky(canvas, size);
    _paintSun(canvas, size, t);
    _paintClouds(canvas, size, t, detail, rng);
    _paintDragon(canvas, size, t, detail, rng);
    _paintEmbers(canvas, size, t, detail, rng);
    _paintHaze(canvas, size, t);

    canvas.restore();
  }

  // ------------------------------------------------------------------ 1. sky
  void _paintSky(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [_skyTop, Color(0xFF2A0F0A), _skyBottom],
          const [0.0, 0.55, 1.0],
        ),
    );
    // A warm glow low on the horizon, as if something enormous is burning.
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 1.02),
      size.width * 0.95,
      PaintedPalette.radialGlow(
        [
          _emberRed.withValues(alpha: 0.30),
          _emberRed.withValues(alpha: 0.10),
          Colors.transparent,
        ],
        Offset(size.width * 0.5, size.height * 1.02),
        size.width * 0.95,
        stops: const [0.0, 0.45, 1.0],
      ),
    );
  }

  // -------------------------------------------------------------- 2. sun disc
  void _paintSun(Canvas canvas, Size size, double t) {
    // The sun rises slightly and warms up as the dragon approaches.
    final rise = Curves.easeOutCubic.transform(
      (t / 0.35).clamp(0.0, 1.0),
    );
    final center = Offset(
      size.width * 0.5,
      size.height * (0.50 - 0.06 * rise),
    );
    final radius = size.width * (0.20 + 0.03 * rise);
    canvas.drawCircle(
      center,
      radius * 2.6,
      PaintedPalette.radialGlow(
        [
          _goldBright.withValues(alpha: 0.32),
          _emberRed.withValues(alpha: 0.14),
          Colors.transparent,
        ],
        center,
        radius * 2.6,
        stops: const [0.0, 0.35, 1.0],
      ),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [_goldWhite, _goldBright.withValues(alpha: 0.92), _gold.withValues(alpha: 0.30)],
          const [0.0, 0.55, 1.0],
        ),
    );
  }

  // ---------------------------------------------------------------- 3. clouds
  void _paintClouds(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    final bands = detail.scaled(3, 4, 5);
    for (var band = 0; band < bands; band++) {
      // Far bands drift slowly and sit high; near bands are faster and lower.
      final depth = band / math.max(1, bands - 1); // 0 = far, 1 = near
      final drift = t * (12.0 + depth * 42.0);
      final baseY = size.height * (0.30 + depth * 0.44);
      final scale = 0.55 + depth * 0.75;
      final alpha = 0.10 + depth * 0.20;

      final path = Path();
      final steps = detail.scaled(14, 22, 30);
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = (u * 1.35 - 0.18) * size.width + drift * (depth + 0.4);
        final y = baseY +
            math.sin(u * 9.0 + band * 1.7 + t * 1.2) * size.height * 0.035 * scale +
            math.sin(u * 23.0 + band * 3.1) * size.height * 0.012 * scale;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      // Close the bank downwards into a soft bulk.
      path
        ..lineTo(size.width * 2.0, baseY + size.height * 0.16 * scale)
        ..lineTo(-size.width, baseY + size.height * 0.16 * scale)
        ..close();

      final color = Color.lerp(_cloudDark, _cloudLight, depth)!;
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, baseY - size.height * 0.06),
            Offset(0, baseY + size.height * 0.16 * scale),
            [
              color.withValues(alpha: alpha + 0.08),
              color.withValues(alpha: alpha * 0.55),
              Colors.transparent,
            ],
            const [0.0, 0.45, 1.0],
          ),
      );

      // Rim light on the top edge of each bank: the classic volumetric cue.
      if (detail.blurAllowed && depth > 0.45) {
        final rim = Path();
        for (var i = 0; i <= steps; i++) {
          final u = i / steps;
          final x = (u * 1.35 - 0.18) * size.width + drift * (depth + 0.4);
          final y = baseY +
              math.sin(u * 9.0 + band * 1.7 + t * 1.2) * size.height * 0.035 * scale +
              math.sin(u * 23.0 + band * 3.1) * size.height * 0.012 * scale;
          if (i == 0) {
            rim.moveTo(x, y);
          } else {
            rim.lineTo(x, y);
          }
        }
        canvas.drawPath(
          rim,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2 * scale
            ..color = _goldBright.withValues(alpha: 0.20 * depth)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
        );
      }
    }
  }

  // ---------------------------------------------------------------- 4. dragon
  void _paintDragon(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    // Entrance: the dragon sweeps in from the left over the first 25 %.
    final enter = Curves.easeOutCubic.transform((t / 0.30).clamp(0.0, 1.0));
    // Living motion: a slow serpentine undulation.
    final swim = t * math.pi * 2.2;

    final samples = detail.scaled(26, 42, 58);
    // Body thickness. The first pass used 0.052 × width and the dragon read as a
    // ribbon rather than a creature — at a phone's width the serpent was thinner
    // than the player's thumb. 0.085 gives the head room to be a head.
    final bodyWidth = size.width * 0.085;

    // Spine: x sweeps left→right, y serpentines around the vertical middle.
    final points = <_SpinePoint>[];
    for (var i = 0; i <= samples; i++) {
      final u = i / samples;
      // Reveal the body progressively (head first).
      final reveal = ((enter * 1.35) - u * 0.35).clamp(0.0, 1.0);
      if (reveal <= 0) continue;

      // Stop the sweep at 0.74 so the head (which extends ~0.10 width past
      // the last spine point) stays inside the frame instead of being cut
      // off by the right edge.
      final x = size.width * (0.08 + u * 0.66);
      // The spine is a single low-frequency wave, not a sum of two competing
      // ones. Adding a second sine at 3.7× the frequency produced visible kinks
      // at the joints of the ribbon — the body read as folded paper instead of a
      // serpent. One gentle S plus a small breathing component is enough.
      final y = size.height * 0.50 +
          math.sin(u * math.pi * 1.75 - swim) * size.height * 0.155 +
          math.sin(u * math.pi * 1.75 - swim + 1.2) * size.height * 0.020;
      // Taper: thick through the middle, thin at head and tail.
      final taper = math.sin(math.pow(u, 0.82) * math.pi).clamp(0.10, 1.0);
      points.add(_SpinePoint(Offset(x, y), bodyWidth * (0.45 + 0.55 * taper)));
    }
    if (points.length < 3) return;

    // Build the body ribbon (left edge forward, right edge back).
    final left = <Offset>[];
    final right = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final prev = points[math.max(0, i - 1)];
      final next = points[math.min(points.length - 1, i + 1)];
      final dir = next.pos - prev.pos;
      final len = dir.distance == 0 ? 1.0 : dir.distance;
      // Normal = perpendicular to the tangent.
      final n = Offset(-dir.dy / len, dir.dx / len);
      left.add(p.pos + n * p.width);
      right.add(p.pos - n * p.width);
    }

    final body = Path()..moveTo(left.first.dx, left.first.dy);
    for (var i = 1; i < left.length; i++) {
      body.lineTo(left[i].dx, left[i].dy);
    }
    for (var i = right.length - 1; i >= 0; i--) {
      body.lineTo(right[i].dx, right[i].dy);
    }
    body.close();

    // Ground shadow so the dragon floats above the clouds, not inside them.
    PaintedPalette.groundShadow(
      canvas,
      Offset(size.width * 0.5, size.height * 0.78),
      size.width * 0.85,
      0.30,
    );

    // Body fill: a metal gradient across the ribbon's bounding box.
    final bounds = body.getBounds();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          bounds.topLeft,
          bounds.bottomRight,
          const [_goldDark, _gold, _goldBright, _gold],
          const [0.0, 0.32, 0.62, 1.0],
        ),
    );

    // Dorsal fin: a row of curved spikes along the top edge.
    if (detail != PaintedDetail.low) {
      final fin = Path();
      final step = math.max(2, (points.length / detail.scaled(8, 14, 18)).round());
      for (var i = step; i < points.length - step; i += step) {
        final p = points[i];
        final prev = points[i - 1];
        final dir = p.pos - prev.pos;
        final len = dir.distance == 0 ? 1.0 : dir.distance;
        final n = Offset(-dir.dy / len, dir.dx / len);
        final base = p.pos + n * p.width;
        final tip = base + n * p.width * 0.95 + Offset(dir.dx / len, dir.dy / len) * p.width * 0.25;
        fin
          ..moveTo(base.dx - dir.dx / len * p.width * 0.7, base.dy - dir.dy / len * p.width * 0.7)
          ..quadraticBezierTo(tip.dx, tip.dy, base.dx + dir.dx / len * p.width * 0.7,
              base.dy + dir.dy / len * p.width * 0.7);
      }
      canvas.drawPath(
        fin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = bodyWidth * 0.22
          ..strokeCap = StrokeCap.round
          ..color = _goldBright.withValues(alpha: 0.85),
      );
    }

    // Scale rows: small arcs that follow the ribbon normal.
    if (detail != PaintedDetail.low) {
      final rows = detail.scaled(1, 2, 3);
      final step = math.max(2, (points.length / detail.scaled(9, 16, 22)).round());
      for (var i = step; i < points.length - 1; i += step) {
        final p = points[i];
        final prev = points[i - 1];
        final dir = p.pos - prev.pos;
        final len = dir.distance == 0 ? 1.0 : dir.distance;
        final n = Offset(-dir.dy / len, dir.dx / len);
        for (var r = 0; r < rows; r++) {
          final offset = (r / (rows + 1) - 0.5) * 1.6;
          final c = p.pos + n * p.width * offset;
          final arc = Path()
            ..moveTo(c.dx - p.width * 0.42, c.dy)
            ..quadraticBezierTo(
              c.dx,
              c.dy + p.width * 0.30,
              c.dx + p.width * 0.42,
              c.dy,
            );
          canvas.drawPath(
            arc,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.1
              ..color = _goldDark.withValues(alpha: 0.40),
          );
        }
      }
    }

    // Specular highlight along the spine: makes the body look lacquered.
    final highlight = Path()..moveTo(points.first.pos.dx, points.first.pos.dy);
    for (var i = 1; i < points.length; i++) {
      highlight.lineTo(points[i].pos.dx, points[i].pos.dy - points[i].width * 0.42);
    }
    canvas.drawPath(
      highlight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = bodyWidth * 0.30
        ..strokeCap = StrokeCap.round
        ..color = _goldWhite.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );

    _paintHead(canvas, size, points.last, t, detail);
    _paintPearl(canvas, size, points.last, t, detail, swim);
    _paintWhiskers(canvas, size, points.last, t, swim);
  }

  void _paintHead(
    Canvas canvas,
    Size size,
    _SpinePoint tail,
    double t,
    PaintedDetail detail,
  ) {
    // The head is at the *last* spine point (it leads the sweep).
    final head = tail.pos + Offset(size.width * 0.030, -size.height * 0.015);
    // Head is deliberately larger than the body radius: a serpent with a thin
    // head reads as a squiggle, not as a dragon.
    // The head must be sized from the BODY thickness, not from the last
    // spine point (the taper drives that to ~10 % of the body, which made
    // the head a pinprick).
    final r = size.width * 0.052;

    // Skull: a rounded wedge, wider at the jaw.
    final skull = Path()
      ..moveTo(head.dx - r * 1.15, head.dy - r * 0.15)
      ..cubicTo(
        head.dx - r * 0.35, head.dy - r * 1.25,
        head.dx + r * 1.05, head.dy - r * 0.95,
        head.dx + r * 1.25, head.dy - r * 0.10,
      )
      ..cubicTo(
        head.dx + r * 1.32, head.dy + r * 0.62,
        head.dx + r * 0.55, head.dy + r * 0.98,
        head.dx - r * 0.55, head.dy + r * 0.72,
      )
      ..cubicTo(
        head.dx - r * 0.95, head.dy + r * 0.55,
        head.dx - r * 1.25, head.dy + r * 0.20,
        head.dx - r * 1.15, head.dy - r * 0.15,
      )
      ..close();
    canvas.drawPath(
      skull,
      Paint()
        ..shader = PaintedPalette.metal(
          skull.getBounds(),
          const [_goldDark, _gold, _goldBright, _goldWhite],
          stops: const [0.0, 0.30, 0.68, 1.0],
          from: Alignment.topLeft,
          to: Alignment.bottomRight,
        ),
    );

    // Snout + nostril.
    final snout = Path()
      ..moveTo(head.dx + r * 0.55, head.dy - r * 0.20)
      ..quadraticBezierTo(head.dx + r * 1.62, head.dy - r * 0.05,
          head.dx + r * 1.55, head.dy + r * 0.42)
      ..quadraticBezierTo(head.dx + r * 1.05, head.dy + r * 0.52,
          head.dx + r * 0.62, head.dy + r * 0.40)
      ..close();
    canvas.drawPath(
      snout,
      Paint()..color = _gold.withValues(alpha: 0.95),
    );
    canvas.drawCircle(
      Offset(head.dx + r * 1.15, head.dy + r * 0.10),
      r * 0.10,
      Paint()..color = _goldDark,
    );

    // Eye: white-hot slit, the focal point of the whole effect.
    final eye = Offset(head.dx + r * 0.42, head.dy - r * 0.34);
    canvas.drawCircle(
      eye,
      r * 0.30,
      Paint()
        ..color = const Color(0xFFFF3B1F).withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.30),
    );
    canvas.drawCircle(
      eye,
      r * 0.16,
      Paint()..color = const Color(0xFFFFE9A8),
    );
    canvas.drawOval(
      Rect.fromCenter(center: eye, width: r * 0.10, height: r * 0.26),
      Paint()..color = const Color(0xFF2A0A00),
    );

    // Horns: two swept antlers.
    for (final dir in const [-1.0, 1.0]) {
      final horn = Path()
        ..moveTo(head.dx - r * 0.18, head.dy - r * 0.68)
        ..cubicTo(
          head.dx - r * 0.05 + r * 0.55 * dir, head.dy - r * 1.55,
          head.dx - r * 0.55 + r * 0.95 * dir, head.dy - r * 2.05,
          head.dx - r * 0.95 + r * 1.15 * dir, head.dy - r * 1.95,
        );
      canvas.drawPath(
        horn,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.16
          ..strokeCap = StrokeCap.round
          ..color = _goldBright.withValues(alpha: 0.95),
      );
    }

    // Mane: flame-like tufts behind the skull.
    if (detail != PaintedDetail.low) {
      for (var i = 0; i < 7; i++) {
        final a = math.pi * (0.75 + i * 0.11);
        final len = r * (1.1 + 0.35 * math.sin(i * 1.7));
        final tuft = Path()
          ..moveTo(head.dx - r * 0.55, head.dy - r * 0.55)
          ..quadraticBezierTo(
            head.dx + math.cos(a) * len * 0.7,
            head.dy + math.sin(a) * len * 0.7,
            head.dx + math.cos(a) * len,
            head.dy + math.sin(a) * len,
          );
        canvas.drawPath(
          tuft,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.13
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFF7A1A)
                .withValues(alpha: 0.75 - i * 0.06),
        );
      }
    }
  }

  void _paintPearl(
    Canvas canvas,
    Size size,
    _SpinePoint tail,
    double t,
    PaintedDetail detail,
    double swim,
  ) {
    // The luminous pearl hovers just ahead of the snout, bobbing.
    final head = tail.pos + Offset(size.width * 0.030, -size.height * 0.015);
    // Head is deliberately larger than the body radius: a serpent with a thin
    // head reads as a squiggle, not as a dragon.
    // The head must be sized from the BODY thickness, not from the last
    // spine point (the taper drives that to ~10 % of the body, which made
    // the head a pinprick).
    final r = size.width * 0.052;
    final bob = math.sin(swim * 1.6) * size.height * 0.016;
    final center = Offset(head.dx + r * 2.35, head.dy + bob);
    final pulse = 0.82 + 0.18 * math.sin(t * math.pi * 6.0);

    canvas.drawCircle(
      center,
      r * 2.3 * pulse,
      PaintedPalette.radialGlow(
        [
          _goldWhite.withValues(alpha: 0.34),
          _goldBright.withValues(alpha: 0.16),
          Colors.transparent,
        ],
        center,
        r * 2.3 * pulse,
        stops: const [0.0, 0.30, 1.0],
      ),
    );
    canvas.drawCircle(
      center,
      r * 0.52,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          r * 0.52,
          [Colors.white, _goldWhite, _goldBright.withValues(alpha: 0.5)],
          const [0.0, 0.62, 1.0],
        ),
    );
    // Orbiting sparks around the pearl.
    if (detail != PaintedDetail.low) {
      final orbits = detail.scaled(3, 5, 7);
      for (var i = 0; i < orbits; i++) {
        final a = swim * 1.4 + i * (math.pi * 2 / orbits);
        final rad = r * 1.05;
        drawSpark(
          canvas,
          center + Offset(math.cos(a) * rad, math.sin(a) * rad * 0.55),
          r * 0.075,
          _goldWhite,
          0.85,
        );
      }
    }
  }

  void _paintWhiskers(
    Canvas canvas,
    Size size,
    _SpinePoint tail,
    double t,
    double swim,
  ) {
    final head = tail.pos + Offset(size.width * 0.030, -size.height * 0.015);
    // Head is deliberately larger than the body radius: a serpent with a thin
    // head reads as a squiggle, not as a dragon.
    // The head must be sized from the BODY thickness, not from the last
    // spine point (the taper drives that to ~10 % of the body, which made
    // the head a pinprick).
    final r = size.width * 0.052;
    for (final dir in const [-1.0, 1.0]) {
      final path = Path()
        ..moveTo(head.dx + r * 1.05, head.dy + r * (dir > 0 ? 0.35 : 0.05));
      for (var i = 1; i <= 4; i++) {
        final u = i / 4.0;
        path.lineTo(
          head.dx + r * (1.05 + 1.5 * u),
          head.dy +
              r * (dir > 0 ? 0.35 : 0.05) +
              math.sin(swim * 1.8 + u * 3.5) * r * 0.45 * dir,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.055
          ..strokeCap = StrokeCap.round
          ..color = _goldBright.withValues(alpha: 0.85),
      );
    }
  }

  // ---------------------------------------------------------------- 5. embers
  void _paintEmbers(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    final motes = <Mote>[];
    final count = detail.scaled(20, 40, 64);
    for (var i = 0; i < count; i++) {
      motes.add(
        Mote(
          baseX: rng.next(),
          baseY: rng.next(),
          // Negative speed = rising.
          speed: -rng.range(0.16, 0.55),
          size: rng.range(0.0016, 0.0052),
          phase: rng.next(),
          sway: rng.range(0.004, 0.020),
        ),
      );
    }
    for (final m in motes) {
      final pos = m.positionAt(t, size);
      final flicker = 0.55 + 0.45 * math.sin((t * 9 + m.phase) * math.pi * 2);
      final r = m.size * size.width * (0.7 + 0.5 * flicker);
      final color = Color.lerp(_emberRed, _goldBright, flicker)!;
      drawSpark(
        canvas,
        pos,
        r,
        color,
        (0.35 + 0.5 * flicker) * PaintedGiftScene.opacity(t),
        blur: detail.blurAllowed,
      );
    }
  }

  // ----------------------------------------------------------------- 6. haze
  void _paintHaze(Canvas canvas, Size size, double t) {
    final glow = Curves.easeInOut.transform(
      (math.sin(t * math.pi) * 0.6 + 0.4).clamp(0.0, 1.0),
    );
    // Golden vignette that breathes with the animation.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.52),
          size.longestSide * 0.72,
          [
            Colors.transparent,
            _goldDark.withValues(alpha: 0.10 * glow),
            _skyTop.withValues(alpha: 0.55),
          ],
          const [0.0, 0.62, 1.0],
        ),
    );
  }
}

/// One sampled point on the dragon's spine: position plus local half-width.
class _SpinePoint {
  const _SpinePoint(this.pos, this.width);

  final Offset pos;
  final double width;
}
