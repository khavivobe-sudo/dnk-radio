import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'cinematic_kit.dart';
import 'painted_gift_scene.dart';

/// Hằng Nga múa — 8 s, mixed vector + particles.
///
/// Composition, back to front, and why each layer exists:
///
///   1. **Night sky** — a deep `#0B1026` gradient with a slow nebula wash and a
///      field of stars at three depths. Without a graded background the moon's
///      glow has nothing to sit against and the whole frame looks like a sticker.
///   2. **Moon** — rises from the lower right with ease-out-cubic, carrying a
///      radial halo that brightens *independently* of the disc (a halo that just
///      scales with the moon reads as a bigger circle, not as light).
///   3. **Goddess** — the jointed [Dancer] silhouette from the cinematic kit,
///      choreographed through the requested beats: enter leaning 15°, settle,
///      hold centre with a breathing scale, exit.
///   4. **Ribbons** — three silk trails. Two follow the wrists, one trails the
///      body. Each is drawn five times at 2-frame offsets with falling opacity:
///      that is the motion-blur the spec asks for, done without AE's Echo effect.
///   5. **Particles** — motes shed from the ribbon tips, falling with gravity and
///      a per-mote drift. This is the layer a vector-only export would lose, and
///      it is the layer that makes the effect read as air rather than paper.
///   6. **Shockwave** — a white-silver ring expanding from centre at 5.5 s.
///   7. **Bloom** — additive glow over the moon and the figure, then the global
///      fade that leaves only the moon and a handful of late motes.
///
/// Every position is derived from `t`; there is no internal clock and no state,
/// so a golden test can render `t = 0.37` directly.
class MoonGoddessScene extends PaintedGiftScene {
  const MoonGoddessScene();

  @override
  String get code => 'hangngamua';

  @override
  String get name => 'Hằng Nga múa';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 58;

  // ------------------------------------------------------------------ palette
  static const Color _night = Color(0xFF0B1026);
  static const Color _nightDeep = Color(0xFF05070F);
  static const Color _silver = Color(0xFFE8E6F0);
  static const Color _paleGold = Color(0xFFF5E6C8);
  static const Color _ribbonPink = Color(0xFFF5C8D8);
  static const Color _moonCore = Color(0xFFFFFBEF);

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    _paintSky(canvas, size, t, detail);
    final moonC = _paintMoon(canvas, size, t, detail);
    _paintFigure(canvas, size, t, detail, moonC);
    _paintShockwave(canvas, size, t);
    _paintBloom(canvas, size, t, detail, moonC);

    canvas.restore();
  }

  // ------------------------------------------------------------------- 1 sky
  void _paintSky(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [_night, Color(0xFF0E1430), _nightDeep],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Anebula wash drifting slowly behind everything: three soft ellipses in
    // cool violet, each at a different speed so the wash never pulses as one.
    final washes = detail.scaled(2, 3, 3);
    for (var i = 0; i < washes; i++) {
      final phase = i * 0.37;
      final cx = size.width * (0.30 + 0.42 * ((i * 0.61 + t * 0.06 + phase) % 1.0));
      final cy = size.height * (0.18 + 0.22 * i);
      final r = size.width * (0.55 - 0.09 * i);
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(cx, cy),
            r,
            [
              const Color(0xFF4B3A8F).withValues(alpha: 0.13),
              const Color(0xFF2A2260).withValues(alpha: 0.05),
              Colors.transparent,
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
    }

    // Stars at three depths. Depth is expressed as size + twinkle rate, which is
    // what makes the field read as three-dimensional rather than as dust.
    final rng = SceneRng(code);
    final stars = detail.scaled(46, 90, 170);
    for (var i = 0; i < stars; i++) {
      final depth = rng.next();
      final x = rng.next() * size.width;
      final y = rng.next() * size.height * 0.82;
      final r = (0.5 + depth * 1.5) * size.shortestSide * 0.0035;
      final twinkle = 0.55 + 0.45 * math.sin((t * (0.6 + depth * 1.9) + rng.next()) * math.pi * 2);
      drawSpark(
        canvas,
        Offset(x, y),
        r * twinkle,
        Color.lerp(_silver, _paleGold, depth * 0.6)!,
        (0.25 + 0.6 * depth) * twinkle,
        blur: detail.blurAllowed && depth > 0.75,
      );
    }
  }

  // ------------------------------------------------------------------ 2 moon
  /// Paints the moon and returns its current centre, so later layers can track it.
  Offset _paintMoon(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // 0.0–1.5 s: rise from the lower right, ease-out cubic.
    final rise = easeOutCubic((t / 0.1875).clamp(0.0, 1.0));
    final from = Offset(size.width * 0.75, size.height * 1.03);
    final to = Offset(size.width * 0.5, size.height * 0.30);
    final c = lerpOffset(from, to, rise);
    final radius = size.shortestSide * 0.155 * (0.2 + 0.8 * rise);
    if (radius < 2) return c;

    // Halo: its own curve, so the light arrives before the disc finishes rising.
    final haloIn = Curves.easeOut.transform((t / 0.12).clamp(0.0, 1.0));
    // 5.0–6.0 s: the moon flares (`scale 1.0 → 1.8`, opacity 0.7 → 1.0 → 0.6).
    final flareT = ((t - 0.625) / 0.125).clamp(0.0, 1.0);
    final flare = flareT <= 0 ? 0.0 : (flareT < 0.5 ? flareT * 2 : (1 - flareT) * 2);
    final haloScale = 1.0 + 0.8 * flare;
    final haloAlpha = (0.7 + 0.3 * flare) * haloIn;

    canvas.drawCircle(
      c,
      radius * 4.6 * haloScale,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          radius * 4.6 * haloScale,
          [
            _silver.withValues(alpha: 0.30 * haloAlpha),
            _paleGold.withValues(alpha: 0.16 * haloAlpha),
            const Color(0xFF7E8FD0).withValues(alpha: 0.05 * haloAlpha),
            Colors.transparent,
          ],
          const [0.0, 0.26, 0.58, 1.0],
        ),
    );

    // Body: a slightly off-white disc with a terminator — a flat white circle
    // reads as a hole punched in the sky.
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          c + Offset(-radius * 0.3, -radius * 0.32),
          radius * 1.35,
          const [_moonCore, _silver, Color(0xFFC8C6DA)],
          const [0.0, 0.62, 1.0],
        ),
    );

    // Maria — three soft grey patches, clipped to the disc.
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: radius)));
    final maria = detail.scaled(2, 3, 4);
    final rng = SceneRng('moon-maria');
    for (var i = 0; i < maria; i++) {
      final p = c + Offset(rng.range(-0.5, 0.5) * radius, rng.range(-0.5, 0.5) * radius);
      canvas.drawCircle(
        p,
        radius * rng.range(0.12, 0.26),
        Paint()..color = const Color(0xFFA9A6BE).withValues(alpha: 0.24),
      );
    }
    canvas.restore();

    // Rim: a thin bright edge on the lit side reads as atmosphere.
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, radius * 0.03)
        ..color = Colors.white.withValues(alpha: 0.32 * haloAlpha),
    );

    return c;
  }

  // --------------------------------------------------------------- 3 figure
  void _paintFigure(Canvas canvas, Size size, double t, PaintedDetail detail, Offset moonC) {
    // Enter 1.5–2.5 s, dance 2.5–5.0 s, hold 5.0–6.5 s, exit with the fade.
    final enter = easeInOutCubic(((t - 0.1875) / 0.125).clamp(0.0, 1.0));
    if (enter <= 0.001) return;

    final from = Offset(-size.width * 0.30, size.height * 0.78);
    final rest = Offset(size.width * 0.5, size.height * 0.72);
    final bodyC = lerpOffset(from, rest, enter);

    // Tilt: 15° in, 0° at rest.
    final lean = lerpD(-15 * math.pi / 180, 0.0, enter);

    // Breathing hold (5.0–6.5 s → 0.625..0.8125): a 1.0 → 1.05 scale.
    final holdT = ((t - 0.625) / 0.1875).clamp(0.0, 1.0);
    final breathe = 1.0 + 0.05 * (0.5 - 0.5 * math.cos(holdT * math.pi * 2));
    final height = size.height * 0.40 * (0.72 + 0.28 * enter) * breathe;

    // Dance: arms rise and turn through the middle third. The pose keyframes are
    // the choreography — four named moments, eased between, never noise.
    final dance = ((t - 0.3125) / 0.3125).clamp(0.0, 1.0);
    final lift = math.sin(dance * math.pi) * 0.85;

    final pose = DancerPose(
      spineLean: -0.05 + 0.06 * math.sin(t * math.pi * 3),
      headTilt: 0.05 * math.sin(t * math.pi * 2.2),
      leftUpperArm: -0.55 - lift * 0.85,
      leftForearm: 0.42 + lift * 0.55,
      rightUpperArm: 0.55 + lift * 0.85,
      rightForearm: -0.42 - lift * 0.55,
      leftThigh: 0.10 + 0.05 * math.sin(t * math.pi * 2.6),
      leftShin: -0.16,
      rightThigh: -0.10 - 0.05 * math.sin(t * math.pi * 2.6),
      rightShin: 0.16,
      floorY: -math.sin(dance * math.pi) * 6,
      rotation: lean,
    );

    // Ground shadow — without it she floats over nothing.
    PaintedPalette.groundShadow(
      canvas,
      Offset(bodyC.dx, bodyC.dy + height * 0.02),
      size.width * 0.30,
      0.30 * enter,
    );

    // Ribbons first (behind the body), then the body, then the wrist trails.
    _paintTrails(canvas, size, t, bodyC, height, detail);

    _dancer().paint(canvas, bodyC, height, pose, opacity: enter);

    _paintMotes(canvas, size, t, bodyC, height, detail, moonC);
  }

  Dancer _dancer() => const Dancer(
        robeColor: Color(0xFFCFD6F2),
        robeShadow: Color(0xFF3A3F6B),
        skinColor: Color(0xFFF3E6DA),
        hairColor: Color(0xFF151226),
        sashColor: Color(0xFFF5C8D8),
      );

  // -------------------------------------------------------------- 4 ribbons
  ///
  /// Three silk trails drawn at five time offsets each. A trail is the path the
  /// tip traced over the last ~0.12 of the effect, so `Echo`-style motion blur
  /// becomes five cheap strokes instead of a render layer.
  void _paintTrails(
    Canvas canvas,
    Size size,
    double t,
    Offset bodyC,
    double height,
    PaintedDetail detail,
  ) {
    final samples = detail.scaled(3, 4, 5);
    // The ribbon unfurls over 1.5–2.5 s and then keeps spinning to 5.0 s.
    final unfurl = ((t - 0.1875) / 0.125).clamp(0.0, 1.0);
    if (unfurl <= 0.001) return;
    final spin = ((t - 0.3125) / 0.3125).clamp(0.0, 1.0) * math.pi * 4; // 0 → 720°

    for (var trail = 0; trail < 3; trail++) {
      final dir = trail == 0 ? -1.0 : 1.0;
      final side = trail == 2 ? 0.0 : dir;
      for (var k = samples - 1; k >= 0; k--) {
        // Older samples are more transparent: 0.30 max, fading to ~0.06.
        final lag = k * 0.045;
        final alpha = 0.34 - k * 0.055;
        if (alpha <= 0.01) continue;
        final tt = (t - lag).clamp(0.0, 1.0);

        final wristY = bodyC.dy - height * (0.30 + 0.16 * math.sin(tt * math.pi * 2 + trail));
        final wristX = bodyC.dx + side * height * 0.34 * (0.4 + 0.6 * math.sin(tt * math.pi * 2 + trail * 1.7));
        final start = Offset(wristX, wristY);

        final curl = spin + k * 0.22;
        final control = start +
            Offset(
              dir * height * 0.26 * math.sin(curl * 0.5),
              -height * 0.16 * math.cos(curl * 0.4),
            );
        final end = start +
            Offset(
              dir * height * (0.22 + 0.16 * unfurl) * math.sin(curl),
              height * (0.16 + 0.22 * unfurl) * math.cos(curl * 0.85),
            );

        paintRibbon(
          canvas,
          start,
          control,
          end,
          math.max(1.2, height * 0.030 * (1.0 - k * 0.12)),
          _silver,
          trail == 1 ? _ribbonPink : _paleGold,
          alpha,
        );
      }
    }
  }

  // ------------------------------------------------------------ 5 particles
  void _paintMotes(
    Canvas canvas,
    Size size,
    double t,
    Offset bodyC,
    double height,
    PaintedDetail detail,
    Offset moonC,
  ) {
    final count = detail.scaled(28, 60, 110);
    final rng = SceneRng('moon-motes');
    for (var i = 0; i < count; i++) {
      final phase = rng.next();
      final birth = ((t - 0.25 - phase * 0.30) / 0.30).clamp(0.0, 1.0);
      if (birth <= 0.001 || birth >= 0.999) continue;

      // Spawn along the body's waist and fall with gravity.
      final spawn = Offset(
        bodyC.dx + rng.range(-0.34, 0.34) * height,
        bodyC.dy - rng.range(-0.18, 0.42) * height,
      );
      final fall = birth * birth * height * 0.42;
      final drift = organic(t * 1.4 + phase * 6.0, phase * 3.0) * height * 0.05;
      final p = spawn + Offset(drift, fall);
      if (p.dy > size.height * 1.05) continue;

      final fade = math.sin(birth * math.pi);
      drawSpark(
        canvas,
        p,
        math.max(0.6, size.shortestSide * 0.0055 * rng.range(0.6, 1.5)),
        Color.lerp(_silver, _paleGold, rng.next())!,
        fade * 0.85,
        blur: detail.blurAllowed,
      );
    }

    // A handful of motes displaced around the moon too, so the light source
    // itself feels dusty rather than perfectly clean.
    final haloMotes = detail.scaled(5, 10, 16);
    for (var i = 0; i < haloMotes; i++) {
      final a = rng.next() * math.pi * 2 + t * 0.5;
      final r = size.shortestSide * (0.18 + rng.next() * 0.14);
      final p = moonC + Offset(math.cos(a) * r, math.sin(a) * r * 0.8);
      final tw = 0.4 + 0.6 * math.sin((t * 2.4 + rng.next()) * math.pi * 2).abs();
      drawSpark(canvas, p, size.shortestSide * 0.004, _paleGold, tw * 0.55);
    }
  }

  // ----------------------------------------------------------- 6 shockwave
  void _paintShockwave(Canvas canvas, Size size, double t) {
    // 5.5–7.0 s → 0.6875..0.875, scale 0 → 3.0, stroke 8 → 0, opacity 1 → 0.
    final s = ((t - 0.6875) / 0.1875).clamp(0.0, 1.0);
    if (s <= 0.001 || s >= 0.999) return;
    final e = easeOutCubic(s);
    final c = Offset(size.width * 0.5, size.height * 0.62);
    final radius = size.shortestSide * 0.10 + size.shortestSide * 0.62 * e;
    canvas.drawCircle(
      c,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.4, size.shortestSide * 0.022 * (1 - e))
        ..color = _silver.withValues(alpha: (1 - s) * 0.72)
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.shortestSide * 0.012),
    );
  }

  // --------------------------------------------------------------- 7 bloom
  void _paintBloom(Canvas canvas, Size size, double t, PaintedDetail detail, Offset moonC) {
    // Additive light over the moon: the flare should *spill* onto the frame.
    final flareT = ((t - 0.625) / 0.125).clamp(0.0, 1.0);
    if (flareT > 0 && flareT < 1) {
      final f = flareT < 0.5 ? flareT * 2 : (1 - flareT) * 2;
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            moonC,
            size.longestSide * 0.85,
            [
              _silver.withValues(alpha: 0.18 * f),
              _paleGold.withValues(alpha: 0.06 * f),
              Colors.transparent,
            ],
            const [0.0, 0.35, 1.0],
          ),
      );
    }

    // Exit: at 7.0–8.0 s everything but the moon and a few motes fades. The
    // scene-level opacity already fades the whole layer, so this only deepens the
    // darkness at the edges so the moon appears to remain.
    final dim = ((t - 0.875) / 0.125).clamp(0.0, 1.0);
    if (dim > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(
            moonC,
            size.longestSide * 0.6,
            [
              Colors.transparent,
              _nightDeep.withValues(alpha: 0.55 * dim),
            ],
            const [0.35, 1.0],
          ),
      );
    }
  }
}
