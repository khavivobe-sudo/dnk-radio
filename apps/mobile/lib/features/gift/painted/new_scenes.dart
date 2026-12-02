import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'cinematic_kit.dart';
import 'painted_gift_scene.dart';

/// v3.8.0 — five new animated gifts in the TikTok-Universe style.
///
/// Each of these is a **scene with a subject in motion**, not a texture: a
/// springtime bough with falling blossom and butterflies, a glass sea with rolling
/// waves and light-fish, a moonlit pagoda with drifting cloud and cranes, a
/// phoenix rebuilt from individual feathers, and a deep starfield with a galaxy
/// band and shooting stars.
///
/// The composition rule for all five is the same three-layer structure that makes
/// animated stickers read as cinematic:
///   1. **背景 / background** — gradient + volumetric light + slow, large shapes
///   2. **中景 / subject** — the thing that moves with rhythm and carries the idea
///   3. **前景 / foreground** — near-field particles that give parallax
///
/// Everything animates off the scene timeline `t` with different frequencies per
/// part, so nothing moves in lockstep (which is the tell of cheap animation).
abstract final class NewGiftScenes {
  static List<PaintedGiftScene> get all => const <PaintedGiftScene>[
        SpringBloomScene(),
        GlassSeaScene(),
        MoonPagodaScene(),
        PhoenixFlightScene(),
        DeepStarfieldScene(),
      ];
}

// =============================================================================
// shared helpers
// =============================================================================

void _bg(Canvas canvas, Size size, {
  required List<Color> colors,
  required List<double> stops,
  Offset? glowAt,
  Color? glowColor,
  double glowAlpha = 0.22,
}) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, colors, stops),
  );
  if (glowAt != null && glowColor != null) {
    canvas.drawCircle(
      glowAt,
      size.longestSide * 0.58,
      Paint()
        ..shader = ui.Gradient.radial(
          glowAt,
          size.longestSide * 0.58,
          [
            glowColor.withValues(alpha: glowAlpha),
            glowColor.withValues(alpha: glowAlpha * 0.35),
            glowColor.withValues(alpha: 0),
          ],
          const [0.0, 0.42, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );
  }
}

/// Layered drifting clouds / haze. `count` puffs per bank, `banks` depth layers.
void _cloudBanks(
  Canvas canvas,
  Size size,
  double t,
  int seed, {
  required int banks,
  required int count,
  required double baseY,
  required Color color,
  required double alpha,
  double drift = 0.012,
}) {
  if (banks <= 0) return;
  for (var b = 0; b < banks; b++) {
    final rng = math.Random(seed + b * 977);
    final yy = size.height * (baseY + b * 0.055);
    final a = alpha * (1.0 - b * 0.20);
    for (var i = 0; i < count; i++) {
      final sp = drift * (0.6 + b * 0.5);
      final x = ((rng.nextDouble() + t * sp) % 1.35 - 0.18) * size.width;
      final w = size.width * (0.22 + rng.nextDouble() * 0.40);
      final h = w * (0.22 + rng.nextDouble() * 0.16);
      final cy = yy + (rng.nextDouble() - 0.5) * size.height * 0.03;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, cy), width: w, height: h),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(x, cy),
            w * 0.55,
            [
              color.withValues(alpha: a),
              color.withValues(alpha: a * 0.30),
              color.withValues(alpha: 0),
            ],
            const [0.0, 0.50, 1.0],
          ),
      );
    }
  }
}

/// Vertical light shafts — soft parabolic wedges, never polygons.
void _volumetric(Canvas canvas, Size size, double t, {
  required int count,
  required Color color,
  required double alpha,
  double topY = -0.05,
  double spread = 0.55,
}) {
  for (var i = 0; i < count; i++) {
    final f = i / math.max(1, count);
    final topX = size.width * (0.5 + (f - 0.5) * spread);
    final ang = (f - 0.5) * 0.42 + math.sin(t * math.pi * 0.6 + i) * 0.03;
    final dx = math.sin(ang) * size.height;
    final wTop = size.width * 0.028;
    final wBottom = size.width * 0.15;
    canvas.drawPath(
      Path()
        ..moveTo(topX - wTop, size.height * topY)
        ..lineTo(topX + wTop, size.height * topY)
        ..lineTo(topX + dx + wBottom, size.height * 1.10)
        ..lineTo(topX + dx - wBottom, size.height * 1.10)
        ..close(),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(topX, 0),
          Offset(topX + dx, size.height),
          [
            color.withValues(alpha: 0),
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
          const [0.0, 0.55, 1.0],
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16)
        ..blendMode = BlendMode.plus,
    );
  }
}

/// A butterfly with two beating wings, heading along a Lissajous path.
void _butterfly(Canvas canvas, Offset at, double r, double flap, double angle, Color tint, double alpha) {
  if (r < 0.6 || alpha <= 0.01) return;
  final squash = 0.32 + 0.68 * flap.abs();
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  for (final dir in <double>[-1.0, 1.0]) {
    final upper = Path()
      ..moveTo(0, 0)
      ..cubicTo(dir * r * 0.55, -r * 0.95 * squash, dir * r * 1.30, -r * 0.60, dir * r * 1.05, -r * 0.10)
      ..cubicTo(dir * r * 0.88, r * 0.06, dir * r * 0.34, r * 0.05, 0, 0)
      ..close();
    final lower = Path()
      ..moveTo(0, 0)
      ..cubicTo(dir * r * 0.86, r * 0.22, dir * r * 0.80, r * 0.84, dir * r * 0.34, r * 0.78)
      ..cubicTo(dir * r * 0.12, r * 0.62, dir * r * 0.08, r * 0.26, 0, 0)
      ..close();
    final lit = Color.lerp(tint, Colors.white, 0.50)!;
    final dark = Color.lerp(tint, Colors.black, 0.32)!;
    canvas.drawPath(
      upper,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(dir * r * 0.48, -r * 0.36),
          r * 0.95,
          [lit.withValues(alpha: alpha), dark.withValues(alpha: alpha * 0.92)],
        ),
    );
    canvas.drawPath(
      lower,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(dir * r * 0.36, r * 0.46),
          r * 0.72,
          [tint.withValues(alpha: alpha * 0.92), dark.withValues(alpha: alpha * 0.86)],
        ),
    );
    // White eyespot — the detail that makes it read as a real butterfly.
    canvas.drawCircle(
      Offset(dir * r * 0.64, -r * 0.44),
      r * 0.15,
      Paint()..color = Colors.white.withValues(alpha: alpha * 0.48),
    );
  }
  canvas.drawOval(
    Rect.fromCenter(center: Offset.zero, width: r * 0.15, height: r * 0.88),
    Paint()..color = const Color(0xFF2A1A14).withValues(alpha: alpha),
  );
  // Antennae.
  final ant = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(0.5, r * 0.032)
    ..strokeCap = StrokeCap.round
    ..color = const Color(0xFF2A1A14).withValues(alpha: alpha);
  for (final dir in <double>[-1.0, 1.0]) {
    canvas.drawPath(
      Path()
        ..moveTo(0, -r * 0.42)
        ..quadraticBezierTo(dir * r * 0.26, -r * 0.78, dir * r * 0.42, -r * 0.90),
      ant,
    );
    canvas.drawCircle(
      Offset(dir * r * 0.42, -r * 0.90),
      r * 0.045,
      Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: alpha),
    );
  }
  canvas.restore();
}

/// A single blossom with five petals and a golden centre.
void _blossom(Canvas canvas, Offset at, double r, double rot, Color petal, double alpha) {
  if (r < 0.6 || alpha <= 0.01) return;
  for (var i = 0; i < 5; i++) {
    final a = rot + i * (math.pi * 2 / 5);
    final c = at + Offset(math.cos(a) * r * 0.56, math.sin(a) * r * 0.56);
    canvas.drawPath(
      Path()..addOval(Rect.fromCenter(center: c, width: r * 1.18, height: r * 0.88)),
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          r * 0.62,
          [
            Color.lerp(petal, Colors.white, 0.45)!.withValues(alpha: alpha),
            petal.withValues(alpha: alpha * 0.90),
          ],
        ),
    );
  }
  canvas.drawCircle(at, r * 0.28, Paint()..color = const Color(0xFFFFD86B).withValues(alpha: alpha));
  canvas.drawCircle(at, r * 0.13, Paint()..color = const Color(0xFFE8952A).withValues(alpha: alpha));
}

// =============================================================================
// 1. MÙA XUN HOA NỞ — spring blossom
// =============================================================================
class SpringBloomScene extends PaintedGiftScene {
  const SpringBloomScene();

  @override
  String get code => 'muavu';

  @override
  String get name => 'Mùa xuân hoa nở';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(11501);

    // Warm spring sky: soft pink at the horizon, pale blue above.
    _bg(
      canvas, size,
      colors: const [Color(0xFF2A1830), Color(0xFF7A4258), Color(0xFFD8A080), Color(0xFF3A2430)],
      stops: const [0.0, 0.32, 0.58, 1.0],
      glowAt: Offset(size.width * 0.72, size.height * 0.30),
      glowColor: const Color(0xFFFFE0B0),
      glowAlpha: 0.30 * exit,
    );

    // Sun disc behind the bough.
    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.30),
      size.shortestSide * 0.10,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.72, size.height * 0.30),
          size.shortestSide * 0.16,
          [const Color(0xFFFFF3D0).withValues(alpha: 0.70 * exit), const Color(0xFFFFF3D0).withValues(alpha: 0)],
        ),
    );

    if (detail.blurAllowed) {
      _volumetric(canvas, size, t, count: 3, color: const Color(0xFFFFF0C8), alpha: 0.055 * exit, spread: 0.70);
    }

    // ---- the bough: a curved branch with sub-twigs -----------------------
    final sway = organic(t * 0.18, 1.0) * 0.014;
    final boughPath = Path();
    final boughPts = <Offset>[];
    for (var i = 0; i <= 10; i++) {
      final u = i / 10.0;
      boughPts.add(Offset(
        size.width * (0.02 + u * 0.86 + sway),
        size.height * (0.10 + u * 0.30 + math.sin(u * 4.2) * 0.045),
      ));
    }
    boughPath.moveTo(boughPts.first.dx, boughPts.first.dy);
    for (var i = 1; i < boughPts.length; i++) {
      boughPath.lineTo(boughPts[i].dx, boughPts[i].dy);
    }
    canvas.drawPath(
      boughPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide * 0.020
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = ui.Gradient.linear(
          boughPts.first,
          boughPts.last,
          const [Color(0xFF3A2018), Color(0xFF6B3A28)],
        ),
    );

    // Sub-twigs + blossom clusters along the bough.
    final twigs = detail.scaled(4, 7, 10);
    for (var i = 0; i < twigs; i++) {
      final u = 0.12 + i * (0.78 / twigs);
      final base = boughPts[(u * 10).round().clamp(0, 10)];
      final dir = i.isEven ? -1.0 : 1.0;
      final len = size.shortestSide * (0.08 + rng.nextDouble() * 0.09);
      final ang = dir * (0.5 + rng.nextDouble() * 0.5);
      final tip = base + Offset(math.cos(ang) * len * dir.sign, -math.sin(ang.abs()) * len);
      canvas.drawLine(
        base,
        tip,
        Paint()
          ..strokeWidth = size.shortestSide * 0.008
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF4A2818),
      );
      // Blossoms on the twig.
      final n = detail.scaled(2, 4, 6);
      for (var k = 0; k < n; k++) {
        final at = Offset.lerp(base, tip, (k + 1) / (n + 1))! +
            Offset((rng.nextDouble() - 0.5) * len * 0.35, (rng.nextDouble() - 0.5) * len * 0.30);
        final bloom = Curves.easeOutBack.transform(((t - 0.10 - i * 0.03) / 0.40).clamp(0.0, 1.0));
        _blossom(
          canvas,
          at,
          size.shortestSide * rng.range(0.016, 0.030) * bloom,
          rng.range(0, math.pi * 2) + t * 0.5,
          const Color(0xFFFFB7CC),
          0.95 * exit,
        );
      }
    }

    // ---- falling petals: three parallax layers --------------------------
    for (var layer = 0; layer < 3; layer++) {
      final count = detail.scaled(4, 8, 12);
      final sizeMin = 0.016 + layer * 0.010;
      final sizeMax = 0.028 + layer * 0.014;
      final alpha = 0.45 + layer * 0.20;
      final speed = 0.10 + layer * 0.10;
      for (var i = 0; i < count; i++) {
        Petal(
          origin: Offset(rng.nextDouble(), rng.nextDouble()),
          size: rng.range(sizeMin, sizeMax),
          fallSpeed: rng.range(speed, speed * 1.6),
          swayAmp: rng.range(0.02, 0.07),
          swayFreq: rng.range(0.3, 1.0),
          spinSpeed: rng.range(-0.4, 0.4),
          tumbleSpeed: rng.range(0.2, 0.7),
          phase: rng.range(0, math.pi * 2),
          tint: Color.lerp(const Color(0xFFFFC8DA), const Color(0xFFFFF2F7), rng.nextDouble())!,
          flipPhase: rng.range(0, math.pi * 2),
        ).paint(canvas, size, t * 0.55, opacity: alpha * exit);
      }
    }

    // ---- butterflies ---------------------------------------------------
    if (detail != PaintedDetail.low) {
      final n = detail.scaled(2, 3, 4);
      for (var i = 0; i < n; i++) {
        final seed = i * 2.1;
        final lx = size.width * (0.30 + 0.38 * math.sin(t * math.pi * 2 * 0.23 + seed));
        final ly = size.height * (0.45 + 0.22 * math.sin(t * math.pi * 2 * 0.37 + seed * 1.7));
        final flap = math.sin(t * math.pi * 2 * (3.4 + i * 0.6) + seed);
        final angle = math.cos(t * math.pi * 2 * 0.23 + seed) * 0.5;
        _butterfly(
          canvas, Offset(lx, ly), size.shortestSide * (0.030 + i * 0.008), flap, angle,
          i.isEven ? const Color(0xFFFFB040) : const Color(0xFFE87AA8),
          0.92 * exit,
        );
      }
    }

    // ---- pollen motes --------------------------------------------------
    for (var i = 0; i < detail.scaled(16, 28, 44); i++) {
      final prog = ((rng.nextDouble() + t * (0.20 + rng.nextDouble() * 0.30)) % 1.0);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, (1.0 - prog) * size.height),
        size.shortestSide * (0.0014 + rng.nextDouble() * 0.0035),
        Paint()..color = const Color(0xFFFFE9B8).withValues(alpha: 0.55 * exit),
      );
    }

    canvas.restore();
  }
}

// =============================================================================
// 2. BIỂN THỦY TINH — glass sea
// =============================================================================
class GlassSeaScene extends PaintedGiftScene {
  const GlassSeaScene();

  @override
  String get code => 'bienthung';

  @override
  String get name => 'Biển thủy tinh';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(22301);
    final horizon = size.height * 0.46;

    // Sky: dusk with a sun sitting on the waterline.
    _bg(
      canvas, size,
      colors: const [Color(0xFF071A2E), Color(0xFF2A4A6B), Color(0xFFE8A878), Color(0xFF0A2030)],
      stops: const [0.0, 0.26, 0.46, 0.62],
      glowAt: Offset(size.width * 0.5, horizon),
      glowColor: const Color(0xFFFFD0A0),
      glowAlpha: 0.34 * exit,
    );

    // Sun on the horizon.
    canvas.drawCircle(
      Offset(size.width * 0.5, horizon),
      size.shortestSide * 0.11,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, horizon),
          size.shortestSide * 0.18,
          [const Color(0xFFFFF0D0).withValues(alpha: 0.85 * exit), const Color(0xFFFFF0D0).withValues(alpha: 0)],
        ),
    );

    // ---- three wave layers, each with a different frequency and phase --
    //
    // Waves are built as filled bands whose top edge is a sum of sines. Three
    // layers at different speeds and colours give real parallax; a single sine
    // reads as a wavy line.
    final waveLayers = <(double amp, double freq, double speed, Color c1, Color c2)>[
      (size.height * 0.030, 2.1, 0.30, const Color(0xFF1A6E7A), const Color(0xFF0A3A48)),
      (size.height * 0.045, 1.5, 0.20, const Color(0xFF2A8A96), const Color(0xFF14505E)),
      (size.height * 0.065, 1.05, 0.13, const Color(0xFF3FA8B0), const Color(0xFF1E6470)),
    ];
    for (var L = 0; L < waveLayers.length; L++) {
      final (amp, freq, speed, c1, c2) = waveLayers[L];
      final baseY = horizon + size.height * (0.05 + L * 0.11);
      final path = Path()..moveTo(0, size.height);
      path.lineTo(0, baseY);
      for (var i = 0; i <= 40; i++) {
        final x = size.width * i / 40.0;
        final u = i / 40.0;
        final yy = baseY +
            math.sin(u * math.pi * 2 * freq + t * math.pi * 2 * speed + L) * amp +
            math.sin(u * math.pi * 2 * freq * 2.3 - t * math.pi * 2 * speed * 1.4) * amp * 0.35;
        path.lineTo(x, yy);
      }
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, baseY - amp),
            Offset(0, size.height),
            [c1.withValues(alpha: 0.92 * exit), c2.withValues(alpha: 0.96 * exit)],
          ),
      );

      // Specular crest: a bright line riding the wave tops. This is what makes
      // water read as glass rather than as coloured paper.
      final crest = Path();
      var started = false;
      for (var i = 0; i <= 40; i++) {
        final x = size.width * i / 40.0;
        final u = i / 40.0;
        final yy = baseY +
            math.sin(u * math.pi * 2 * freq + t * math.pi * 2 * speed + L) * amp +
            math.sin(u * math.pi * 2 * freq * 2.3 - t * math.pi * 2 * speed * 1.4) * amp * 0.35;
        if (!started) {
          crest.moveTo(x, yy);
          started = true;
        } else {
          crest.lineTo(x, yy);
        }
      }
      canvas.drawPath(
        crest,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, size.shortestSide * (0.004 - L * 0.001))
          ..color = const Color(0xFFDFF6FF).withValues(alpha: (0.38 - L * 0.08) * exit)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
    }

    // ---- light fish swimming under the surface -------------------------
    if (detail != PaintedDetail.low) {
      final fish = detail.scaled(3, 6, 9);
      for (var i = 0; i < fish; i++) {
        final seed = i * 1.9;
        final depth = 0.5 + rng.nextDouble() * 0.45;
        final fx = size.width * ((t * (0.10 + rng.nextDouble() * 0.10) + rng.nextDouble()) % 1.2 - 0.1);
        final fy = horizon + size.height * (0.16 + depth * 0.26) +
            math.sin(t * math.pi * 2 * 0.4 + seed) * size.height * 0.018;
        final fl = size.shortestSide * (0.020 + rng.nextDouble() * 0.018);
        final dir = math.sin(t * math.pi * 2 * 0.4 + seed) >= 0 ? 1.0 : -1.0;
        canvas.save();
        canvas.translate(fx, fy);
        canvas.scale(dir, 1.0);
        // Body + tail.
        canvas.drawPath(
          Path()
            ..moveTo(fl, 0)
            ..quadraticBezierTo(0, -fl * 0.55, -fl * 0.75, 0)
            ..quadraticBezierTo(0, fl * 0.55, fl, 0)
            ..close(),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(-fl, 0),
              Offset(fl, 0),
              [
                const Color(0xFFBFF4FF).withValues(alpha: 0.70 * (1.0 - depth * 0.5) * exit),
                const Color(0xFFFFFFFF).withValues(alpha: 0.30 * exit),
              ],
            ),
        );
        canvas.drawPath(
          Path()
            ..moveTo(-fl * 0.70, 0)
            ..lineTo(-fl * 1.25, -fl * 0.40)
            ..lineTo(-fl * 1.25, fl * 0.40)
            ..close(),
          Paint()..color = const Color(0xFF9FE8F8).withValues(alpha: 0.55 * exit),
        );
        canvas.restore();
      }
    }

    // ---- foam / bubbles ------------------------------------------------
    for (var i = 0; i < detail.scaled(14, 26, 40); i++) {
      final ph = (t * 0.30 + rng.nextDouble()) % 1.0;
      final x = rng.nextDouble() * size.width;
      final y = size.height * (1.02 - ph * 0.55);
      canvas.drawCircle(
        Offset(x, y),
        size.shortestSide * (0.0018 + rng.nextDouble() * 0.0042),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45 * (1 - ph) * exit)
          ..blendMode = BlendMode.plus,
      );
    }

    // Foreground splashes.
    for (var i = 0; i < detail.scaled(5, 10, 16); i++) {
      final at = Offset(rng.nextDouble() * size.width, size.height * (0.80 + rng.nextDouble() * 0.18));
      final r = size.shortestSide * (0.004 + rng.nextDouble() * 0.008);
      canvas.drawCircle(
        at,
        r,
        Paint()..color = Colors.white.withValues(alpha: 0.30 * exit),
      );
    }

    // Sun reflection shimmer on the water.
    if (detail.blurAllowed) {
      for (var i = 0; i < detail.scaled(6, 12, 20); i++) {
        final yy = horizon + size.height * (0.02 + rng.nextDouble() * 0.42);
        final w = size.width * (0.02 + rng.nextDouble() * 0.10);
        final a = (0.10 + rng.nextDouble() * 0.16) * exit *
            (0.6 + 0.4 * math.sin(t * math.pi * 2 * 0.9 + i));
        canvas.drawRect(
          Rect.fromCenter(center: Offset(size.width * 0.5 + (rng.nextDouble() - 0.5) * size.width * 0.18, yy), width: w, height: 1.6),
          Paint()
            ..color = const Color(0xFFFFF3D0).withValues(alpha: a)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }
}

// =============================================================================
// 3. THÁNH LẦU NGUYỆT — moonlit pagoda
// =============================================================================
class MoonPagodaScene extends PaintedGiftScene {
  const MoonPagodaScene();

  @override
  String get code => 'thanhlau';

  @override
  String get name => 'Thánh lầu nguyệt';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 58;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(33401);

    // Night sky: deep indigo to black, with a cold moon glow.
    _bg(
      canvas, size,
      colors: const [Color(0xFF04060F), Color(0xFF0A1024), Color(0xFF14203A), Color(0xFF02040A)],
      stops: const [0.0, 0.30, 0.60, 1.0],
      glowAt: Offset(size.width * 0.74, size.height * 0.20),
      glowColor: const Color(0xFFCFE0FF),
      glowAlpha: 0.22 * exit,
    );

    // ---- moon -----------------------------------------------------------
    final moonAt = Offset(size.width * 0.74, size.height * 0.20);
    final moonR = size.shortestSide * 0.115;
    canvas.drawCircle(
      moonAt,
      moonR * 2.6,
      Paint()
        ..shader = ui.Gradient.radial(
          moonAt,
          moonR * 2.6,
          [
            const Color(0xFFE8F0FF).withValues(alpha: 0.24 * exit),
            const Color(0xFFE8F0FF).withValues(alpha: 0.06 * exit),
            const Color(0xFFE8F0FF).withValues(alpha: 0),
          ],
          const [0.0, 0.38, 1.0],
        ),
    );
    canvas.drawCircle(
      moonAt,
      moonR,
      Paint()
        ..shader = ui.Gradient.radial(
          moonAt + Offset(-moonR * 0.25, -moonR * 0.25),
          moonR * 1.35,
          const [Color(0xFFFFFFFF), Color(0xFFF0F4FF), Color(0xFFBFCADF)],
          const [0.0, 0.60, 1.0],
        ),
    );
    // Craters.
    for (var i = 0; i < 5; i++) {
      final a = rng.nextDouble() * math.pi * 2;
      final r = rng.nextDouble() * moonR * 0.75;
      canvas.drawCircle(
        moonAt + Offset(math.cos(a) * r, math.sin(a) * r),
        rng.nextDouble() * moonR * 0.14 + moonR * 0.04,
        Paint()..color = const Color(0xFFC8D4E8).withValues(alpha: 0.45 * exit),
      );
    }

    if (detail.blurAllowed) {
      _volumetric(canvas, size, t, count: 4, color: const Color(0xFFCFE0FF), alpha: 0.050 * exit, spread: 0.62);
    }

    // ---- distant mountain silhouettes ---------------------------------
    for (var layer = 0; layer < 2; layer++) {
      final baseY = size.height * (0.62 + layer * 0.07);
      final path = Path()..moveTo(0, size.height);
      path.lineTo(0, baseY);
      for (var i = 0; i <= 24; i++) {
        final u = i / 24.0;
        final x = size.width * u;
        final h = math.sin(u * math.pi * (2.2 + layer) + layer * 2.0) * size.height * (0.05 + layer * 0.02) +
            math.sin(u * math.pi * 5.1 + 1.4) * size.height * 0.016;
        path.lineTo(x, baseY - h);
      }
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.lerp(const Color(0xFF0A1024), const Color(0xFF14203A), layer / 2.0)!
              .withValues(alpha: (0.85 - layer * 0.15) * exit),
      );
    }

    // ---- the pagoda: five tiers, each with a roof ---------------------
    //
    // A pagoda reads as a pagoda through its ROOFS: each tier needs an upturned
    // eave wider than the storey below it. Building them as a pair of quadratics
    // per side gives that curve cheaply.
    final pagodaCx = size.width * 0.42;
    final pagodaBase = size.height * 0.80;
    final tierH = size.height * 0.070;
    final tiers = detail.scaled(3, 5, 6);
    final scaleFactor = size.shortestSide / 300.0;

    for (var tier = 0; tier < tiers; tier++) {
      final w = (size.width * 0.115) * (1.0 - tier * 0.145);
      final y = pagodaBase - tier * tierH;
      final isTop = tier == tiers - 1;

      // Storey body.
      canvas.drawRect(
        Rect.fromLTRB(pagodaCx - w * 0.52, y - tierH * 0.62, pagodaCx + w * 0.52, y),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(pagodaCx - w * 0.52, y - tierH * 0.62),
            Offset(pagodaCx + w * 0.52, y),
            const [Color(0xFF2A1A14), Color(0xFF40281C)],
          ),
      );
      // Lit windows.
      final winN = 2 + tier % 2;
      for (var k = 0; k < winN; k++) {
        final wx = pagodaCx - w * 0.30 + k * (w * 0.30);
        canvas.drawRect(
          Rect.fromLTWH(wx, y - tierH * 0.48, w * 0.13, tierH * 0.26),
          Paint()
            ..color = const Color(0xFFFFC24D).withValues(
                alpha: (0.55 + 0.35 * math.sin(t * 3 + tier * 1.7 + k).abs()) * exit),
        );
      }
      // Roof: two upturned eaves.
      final roofW = w * 0.92;
      final roofY = y - tierH * 0.62;
      final roofPath = Path()
        ..moveTo(pagodaCx - roofW, roofY + tierH * 0.10)
        ..quadraticBezierTo(pagodaCx - roofW * 0.42, roofY - tierH * 0.16, pagodaCx, roofY - tierH * 0.30)
        ..quadraticBezierTo(pagodaCx + roofW * 0.42, roofY - tierH * 0.16, pagodaCx + roofW, roofY + tierH * 0.10)
        ..quadraticBezierTo(pagodaCx + roofW * 0.40, roofY + tierH * 0.02, pagodaCx, roofY - tierH * 0.02)
        ..quadraticBezierTo(pagodaCx - roofW * 0.40, roofY + tierH * 0.02, pagodaCx - roofW, roofY + tierH * 0.10)
        ..close();
      canvas.drawPath(
        roofPath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(pagodaCx - roofW, roofY),
            Offset(pagodaCx + roofW, roofY),
            const [Color(0xFF3A2420), Color(0xFF5A3A2A), Color(0xFF3A2420)],
            const [0.0, 0.5, 1.0],
          ),
      );
      // Eave rim highlight: the moonlight catching the tile edge.
      canvas.drawPath(
        roofPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, 1.2 * scaleFactor)
          ..color = const Color(0xFFCFE0FF).withValues(alpha: 0.30 * exit),
      );
      // Hanging lantern at each eave tip.
      for (final side in <double>[-1.0, 1.0]) {
        final lx = pagodaCx + side * roofW * 0.92;
        final ly = roofY + tierH * 0.16;
        final swing = math.sin(t * math.pi * 2 * 0.5 + tier + side) * 1.6 * scaleFactor;
        canvas.drawLine(
          Offset(lx, ly),
          Offset(lx + swing, ly + tierH * 0.20),
          Paint()
            ..strokeWidth = 0.8
            ..color = const Color(0xFFCFE0FF).withValues(alpha: 0.35 * exit),
        );
        canvas.drawCircle(
          Offset(lx + swing, ly + tierH * 0.26),
          size.shortestSide * 0.010 * scaleFactor,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset(lx + swing, ly + tierH * 0.26),
              size.shortestSide * 0.026 * scaleFactor,
              [
                const Color(0xFFFFC24D).withValues(alpha: 0.85 * exit),
                const Color(0xFFFF8A2F).withValues(alpha: 0),
              ],
            )
            ..blendMode = BlendMode.plus,
        );
      }
      if (isTop) {
        // Spire.
        canvas.drawLine(
          Offset(pagodaCx, roofY - tierH * 0.30),
          Offset(pagodaCx, roofY - tierH * 0.78),
          Paint()
            ..strokeWidth = math.max(1.0, 2.0 * scaleFactor)
            ..color = const Color(0xFFE8C070).withValues(alpha: 0.85 * exit),
        );
        canvas.drawCircle(
          Offset(pagodaCx, roofY - tierH * 0.82),
          size.shortestSide * 0.012 * scaleFactor,
          Paint()..color = const Color(0xFFFFE9A0).withValues(alpha: 0.90 * exit),
        );
      }
    }

    // ---- drifting cloud across the moon ---------------------------------
    _cloudBanks(
      canvas, size, t, 4451,
      banks: 2, count: detail.scaled(3, 5, 7),
      baseY: 0.24, color: const Color(0xFF8FA8D8), alpha: 0.20 * exit, drift: 0.016,
    );

    // ---- cranes crossing the sky ---------------------------------------
    if (detail != PaintedDetail.low) {
      final cranes = detail.scaled(2, 3, 4);
      for (var i = 0; i < cranes; i++) {
        final seed = i * 2.3;
        final prog = ((t * 0.16 + i * 0.28) % 1.2) - 0.1;
        final cx = size.width * (0.05 + prog * 0.95);
        final cy = size.height * (0.30 + i * 0.06) + math.sin(t * math.pi * 2 * 0.5 + seed) * size.height * 0.012;
        final flap = math.sin(t * math.pi * 2 * 1.7 + seed);
        final s = size.shortestSide * 0.024 * scaleFactor;
        final wing = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, s * 0.16)
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF0A1024).withValues(alpha: 0.85 * exit);
        // Two wings + body.
        canvas.drawPath(
          Path()
            ..moveTo(cx - s, cy + flap * s * 0.5)
            ..quadraticBezierTo(cx - s * 0.4, cy - flap * s * 0.7, cx, cy)
            ..quadraticBezierTo(cx + s * 0.4, cy - flap * s * 0.7, cx + s, cy + flap * s * 0.5),
          wing,
        );
        canvas.drawLine(Offset(cx, cy), Offset(cx, cy + s * 0.5), wing);
      }
    }

    // ---- fireflies / motes ---------------------------------------------
    for (var i = 0; i < detail.scaled(14, 26, 40); i++) {
      final ph = (t * 0.30 + rng.nextDouble()) % 1.0;
      final x = rng.nextDouble() * size.width;
      final y = size.height * (1.0 - ph * 0.85);
      final tw = 0.4 + 0.6 * math.sin(t * 4 + i).abs();
      canvas.drawCircle(
        Offset(x + math.sin(t * 2 + i) * 4, y),
        size.shortestSide * (0.0016 + rng.nextDouble() * 0.0030),
        Paint()
          ..color = const Color(0xFFFFE9A0).withValues(alpha: 0.70 * tw * exit)
          ..blendMode = BlendMode.plus,
      );
    }

    canvas.restore();
  }
}

// =============================================================================
// 4. PHƯỢNG BAY GIỮA TRỜI — phoenix built from individual feathers
// =============================================================================
class PhoenixFlightScene extends PaintedGiftScene {
  const PhoenixFlightScene();

  @override
  String get code => 'phuongbay';

  @override
  String get name => 'Phượng bay giữa trời';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(55601);
    final center = Offset(size.width * 0.5, size.height * 0.48);

    // Ember sky.
    _bg(
      canvas, size,
      colors: const [Color(0xFF12040A), Color(0xFF3A0A08), Color(0xFF7A2408), Color(0xFF180404)],
      stops: const [0.0, 0.40, 0.68, 1.0],
      glowAt: center,
      glowColor: const Color(0xFFFF8A2F),
      glowAlpha: 0.30 * exit,
    );

    // ---- rising embers behind -------------------------------------------
    for (var i = 0; i < detail.scaled(20, 36, 56); i++) {
      final prog = ((rng.nextDouble() + t * (0.40 + rng.nextDouble() * 0.60)) % 1.0);
      final x = (rng.nextDouble() + math.sin(t * 3 + i) * 0.035) * size.width;
      canvas.drawCircle(
        Offset(x, size.height * (1.10 - prog * 1.30)),
        size.shortestSide * (0.0016 + rng.nextDouble() * 0.0045) * (1 + prog * 0.7),
        Paint()
          ..color = Color.lerp(const Color(0xFFFFE9A0), const Color(0xFFFF3A10), prog)!
              .withValues(alpha: math.sin(prog * math.pi) * 0.85 * exit)
          ..blendMode = BlendMode.plus,
      );
    }

    // ---- the bird: wings built from individual feathers -----------------
    //
    // A phoenix is 90 % wings. Each wing is a FAN of feathers, each feather a
    // tapered ribbon with its own curl, colour and highlight. Drawing 14 feathers
    // per wing (instead of one triangle) is the whole difference between "bird"
    // and "orange blob".
    final flap = math.sin(t * math.pi * 2 * 1.35);
    final rise = -size.height * 0.055 * easeInOutCubic(t.clamp(0.0, 1.0));
    final bodyAt = center + Offset(0, rise);
    final bodyH = size.shortestSide * 0.35;

    // Warm body glow.
    canvas.drawCircle(
      bodyAt,
      bodyH * 1.9,
      Paint()
        ..shader = ui.Gradient.radial(
          bodyAt,
          bodyH * 1.9,
          [
            const Color(0xFFFFC24D).withValues(alpha: 0.26 * exit),
            const Color(0xFFFF4020).withValues(alpha: 0.07 * exit),
            const Color(0xFF7A2408).withValues(alpha: 0),
          ],
          const [0.0, 0.45, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );

    // Far wing first (dimmer, behind the body).
    for (final near in <bool>[false, true]) {
      for (final dir in <double>[-1.0, 1.0]) {
        // Render order: far dir first.
        if (near && dir < 0) continue;
        if (!near && dir > 0) continue;
        _wing(
          canvas,
          bodyAt,
          bodyH,
          dir,
          flap,
          t,
          detail,
          exit,
          near: near,
          rng: CinematicRng(6000 + dir.toInt() * 13 + (near ? 0 : 999)),
        );
      }
    }

    // ---- body: a teardrop with a neck, not an egg -------------------------
    //
    // The first version was a symmetric oval with a circle on top, which read as
    // an egg with a head stuck on it. A bird's silhouette is asymmetric: a deep
    // breast, a narrow waist, a neck that curves up and forward, and a head that
    // is small relative to the body. Those four beats are what the eye uses to
    // classify the shape as "bird" before it sees any detail.
    final body = Path()
      // breast (front, deep)
      ..moveTo(bodyAt.dx, bodyAt.dy - bodyH * 0.40)
      ..cubicTo(
        bodyAt.dx + bodyH * 0.30, bodyAt.dy - bodyH * 0.24,
        bodyAt.dx + bodyH * 0.34, bodyAt.dy + bodyH * 0.16,
        bodyAt.dx + bodyH * 0.10, bodyAt.dy + bodyH * 0.38,
      )
      // belly → tail root
      ..cubicTo(
        bodyAt.dx - bodyH * 0.06, bodyAt.dy + bodyH * 0.46,
        bodyAt.dx - bodyH * 0.16, bodyAt.dy + bodyH * 0.30,
        bodyAt.dx - bodyH * 0.20, bodyAt.dy + bodyH * 0.12,
      )
      // back / folded wing line
      ..cubicTo(
        bodyAt.dx - bodyH * 0.26, bodyAt.dy - bodyH * 0.10,
        bodyAt.dx - bodyH * 0.14, bodyAt.dy - bodyH * 0.30,
        bodyAt.dx, bodyAt.dy - bodyH * 0.40,
      )
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          bodyAt + Offset(bodyH * 0.10, -bodyH * 0.40),
          bodyAt + Offset(-bodyH * 0.10, bodyH * 0.40),
          [
            const Color(0xFFFFF8E8).withValues(alpha: exit),
            const Color(0xFFFFC24D).withValues(alpha: exit),
            const Color(0xFFE0500F).withValues(alpha: exit),
            const Color(0xFF8A1A04).withValues(alpha: exit),
          ],
          const [0.0, 0.42, 0.74, 1.0],
        ),
    );

    // ---- neck: a tapered curve from breast to head ------------------------
    final neckBase = bodyAt + Offset(bodyH * 0.055, -bodyH * 0.30);
    final head = bodyAt + Offset(bodyH * 0.115, -bodyH * 0.62);
    paintRibbon(
      canvas,
      neckBase,
      neckBase + Offset(bodyH * 0.055, -bodyH * 0.16),
      head + Offset(0, bodyH * 0.055),
      bodyH * 0.088,
      const Color(0xFFFFF8E8),
      const Color(0xFFFFD98A),
      exit,
    );

    // Head: small, with a crest of swept plumes above it.
    canvas.drawCircle(
      head,
      bodyH * 0.082,
      Paint()..color = const Color(0xFFFFF8E8).withValues(alpha: exit),
    );
    // Beak: two tapered halves with a hook, not one triangle.
    final beakBase = head + Offset(bodyH * 0.062, -bodyH * 0.004);
    canvas.drawPath(
      Path()
        ..moveTo(beakBase.dx, beakBase.dy - bodyH * 0.022)
        ..cubicTo(
          beakBase.dx + bodyH * 0.085, beakBase.dy - bodyH * 0.014,
          beakBase.dx + bodyH * 0.135, beakBase.dy + bodyH * 0.004,
          beakBase.dx + bodyH * 0.120, beakBase.dy + bodyH * 0.020,
        )
        ..cubicTo(
          beakBase.dx + bodyH * 0.090, beakBase.dy + bodyH * 0.012,
          beakBase.dx + bodyH * 0.040, beakBase.dy + bodyH * 0.016,
          beakBase.dx, beakBase.dy + bodyH * 0.024,
        )
        ..close(),
      Paint()
        ..shader = ui.Gradient.linear(
          beakBase,
          beakBase + Offset(bodyH * 0.13, bodyH * 0.02),
          [
            const Color(0xFFFFE9A0).withValues(alpha: exit),
            const Color(0xFFE8A317).withValues(alpha: exit),
            const Color(0xFFB5651D).withValues(alpha: exit),
          ],
          // Stops are mandatory for 3+ colours: Flutter only permits a 2-colour
          // gradient when they are omitted. Without this the beak threw on every
          // frame after the first, so the whole scene never rendered.
          const <double>[0.0, 0.55, 1.0],
        ),
    );
    // Eye with a highlight — a single dark dot reads as a bead, two pixels of
    // specular read as an eye.
    final eye = head + Offset(bodyH * 0.030, -bodyH * 0.020);
    canvas.drawCircle(eye, bodyH * 0.016, Paint()..color = const Color(0xFF12040A).withValues(alpha: exit));
    canvas.drawCircle(
      eye + Offset(-bodyH * 0.005, -bodyH * 0.005),
      bodyH * 0.006,
      Paint()..color = Colors.white.withValues(alpha: 0.85 * exit),
    );
    // Crest: three plumes that trail back with independent sway.
    for (var i = 0; i < 3; i++) {
      final a = -0.55 + i * 0.30 + math.sin(t * 3 + i) * 0.09;
      paintRibbon(
        canvas,
        head + Offset(-bodyH * 0.010, -bodyH * 0.070),
        head + Offset(math.sin(a) * bodyH * 0.055 - bodyH * 0.030, -bodyH * 0.155),
        head + Offset(math.sin(a) * bodyH * 0.120 - bodyH * 0.090, -bodyH * 0.245 + i * bodyH * 0.022),
        bodyH * 0.026,
        const Color(0xFFFFF8E8),
        const Color(0xFFFF6A20),
        exit,
      );
    }

    // Tail: a small number of BROAD, strongly curved plumes.
    //
    // Density was the problem: 15 thin feathers across ~110 px merge into a
    // cone, so the tail read as a broom no matter how each feather curved. Real
    // plumage silhouettes are few and wide — 5–7 broad plumes with clear gaps
    // between them read as a tail, 15 hairlines never will. Width therefore goes
    // UP as the count goes DOWN.
    final tailCount = detail.scaled(5, 6, 7);
    for (var i = 0; i < tailCount; i++) {
      final spread = (i - (tailCount - 1) / 2.0) /
          math.max(1.0, (tailCount - 1) / 2.0); // -1 .. 1
      final phase = i * 0.9;
      final sway = organic(t * 0.7 + phase, i.toDouble()) * bodyH * 0.06;
      // SHORT relative to the body (0.62, not 1.18): a phoenix tail is a compact
      // fan behind the body, not a set of limbs. Long thin plumes always read as
      // legs, which was what still looked wrong after the first two passes.
      final lengthScale = (i.isEven ? 1.0 : 0.80) * (1.0 - spread.abs() * 0.12);
      final len = bodyH * 0.62 * lengthScale;
      final root = bodyAt +
          Offset(spread * bodyH * 0.24, bodyH * (0.22 + (i % 2) * 0.04));
      // Moderate splay so neighbouring plumes overlap — a fan is a surface, not
      // a set of separate spokes.
      final tip = root + Offset(spread * bodyH * 0.58 + sway, len);
      final control = root + Offset(spread * bodyH * 0.40 + sway * 0.5, len * 0.42);
      paintRibbon(
        canvas,
        root,
        control,
        tip,
        // Broad: neighbouring plumes touch, so the fan fills in.
        bodyH * (0.150 - spread.abs() * 0.024),
        const Color(0xFFFFE9A0),
        Color.lerp(const Color(0xFFFF6A20), const Color(0xFFD82A08), spread.abs())!,
        0.92 * exit,
      );
      // A darker inner vane along each plume gives it a spine.
      paintRibbon(
        canvas,
        root + Offset(0, bodyH * 0.02),
        Offset(lerpD(root.dx, control.dx, 0.5), lerpD(root.dy, control.dy, 0.5)),
        Offset(lerpD(root.dx, tip.dx, 0.80), lerpD(root.dy, tip.dy, 0.80)),
        bodyH * 0.036,
        const Color(0xFFFFC24D),
        const Color(0xFFC82A08),
        0.42 * exit,
      );
    }

    // Reflected fire on the air beneath the bird: a wide, very soft ellipse.
    // Without it the phoenix floats in a vacuum instead of burning in the sky.
    canvas.drawOval(
      Rect.fromCenter(
        center: bodyAt + Offset(0, bodyH * 1.10),
        width: bodyH * 2.6,
        height: bodyH * 0.55,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          bodyAt + Offset(0, bodyH * 1.10),
          bodyH * 1.3,
          [
            const Color(0xFFFF8A2F).withValues(alpha: 0.20 * exit),
            const Color(0xFFFF4020).withValues(alpha: 0),
          ],
        )
        ..blendMode = BlendMode.plus,
    );

    // ---- ash falling up -------------------------------------------------
    for (var i = 0; i < detail.scaled(10, 18, 28); i++) {
      final prog = ((rng.nextDouble() + t * (0.25 + rng.nextDouble() * 0.35)) % 1.0);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, size.height * (1.05 - prog * 1.20)),
        size.shortestSide * (0.0012 + rng.nextDouble() * 0.0028),
        Paint()..color = const Color(0xFFFFD9A8).withValues(alpha: 0.55 * exit),
      );
    }

    canvas.restore();
  }

  /// One wing as a fan of individual feathers.
  void _wing(
    Canvas canvas,
    Offset bodyAt,
    double bodyH,
    double dir,
    double flap,
    double t,
    PaintedDetail detail,
    double exit, {
    required bool near,
    required CinematicRng rng,
  }) {
    final count = detail.scaled(10, 14, 18);
    // ---- swept wing anatomy ------------------------------------------------
    //
    // The first version rooted EVERY feather at one point and swept a narrow
    // angle range, so the wing rendered as a spiky sunburst — reading as a
    // hedgehog, not a bird. A real wing is a *leading edge* with feathers
    // hanging off it at increasing length and droop:
    //
    //  * the root walks outward along the shoulder→wrist line, so the fan has
    //    width instead of radiating from a dot;
    //  * the primary feathers (outer) are long and sweep back; the secondaries
    //    (inner) are short and trail downward;
    //  * each feather curls, and the curl grows toward the tip — that curve is
    //    what the eye reads as "feather" rather than "line".
    final shoulder = bodyAt + Offset(dir * bodyH * 0.08, -bodyH * 0.10);
    final wrist = shoulder +
        Offset(dir * bodyH * 0.62, -bodyH * (0.30 + 0.20 * flap.abs()));
    // Two-bone wing fold: as the flap rises the wing tip tucks in.
    final tuck = 1.0 - flap.abs() * 0.22;

    for (var i = 0; i < count; i++) {
      final u = i / (count - 1);
      // Root slides along the shoulder→wrist bone.
      final root = Offset(
        lerpD(shoulder.dx, wrist.dx, u),
        lerpD(shoulder.dy, wrist.dy, u),
      );
      // Primaries: long, swept back and slightly up at the wrist.
      final len = bodyH * (0.72 + 0.62 * u) * tuck;
      // Feather angle: inner feathers point back-down, outer ones sweep back.
      final droop = 0.30 + u * 0.62; // radians below horizontal
      final sweep = 0.22 + u * 0.30; // extra backward lean at the tip
      final tip = root +
          Offset(
            dir * -math.cos(droop) * len * (1.0 - sweep * 0.25),
            math.sin(droop) * len * 1.05,
          );
      // Curl: mid-point bows *forward* of the straight line so the feather
      // curves like a scythe instead of being a ruler.
      final mid = Offset(
        lerpD(root.dx, tip.dx, 0.52) + dir * bodyH * 0.055 * (0.4 + u),
        lerpD(root.dy, tip.dy, 0.52) - bodyH * 0.085 * (0.3 + u),
      );
      final c1 = Color.lerp(const Color(0xFFFFF8E8), const Color(0xFFFFD98A), u)!;
      final c2 = Color.lerp(const Color(0xFFFF8A2F), const Color(0xFFC82A08), u)!;
      final width = bodyH * (0.070 - u * 0.030);
      paintRibbon(
        canvas, root, mid, tip,
        width,
        c1, c2,
        (near ? 0.95 : 0.50) * exit,
      );
      // Secondary covert: a shorter feather layered on top of the inner half,
      // giving the wing two overlapping rows instead of one flat fan.
      if (u < 0.55) {
        final covertTip = root +
            Offset(dir * -math.cos(droop * 0.55) * len * 0.42,
                math.sin(droop * 0.55) * len * 0.48);
        paintRibbon(
          canvas,
          root,
          Offset(lerpD(root.dx, covertTip.dx, 0.5), lerpD(root.dy, covertTip.dy, 0.5) - bodyH * 0.04),
          covertTip,
          bodyH * 0.048,
          const Color(0xFFFFF8E8),
          const Color(0xFFFFC24D),
          (near ? 0.78 : 0.40) * exit,
        );
      }
      // Molten rim on the leading edge of the near wing.
      if (near && u > 0.35) {
        canvas.drawCircle(
          tip,
          bodyH * 0.017 * (0.7 + 0.3 * math.sin(t * 5 + i)),
          Paint()
            ..color = const Color(0xFFFFE9A0).withValues(alpha: 0.40 * exit)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
            ..blendMode = BlendMode.plus,
        );
      }
    }
  }
}

// =============================================================================
// 5. TINH TÚ TỐI — deep starfield with a galaxy band
// =============================================================================
class DeepStarfieldScene extends PaintedGiftScene {
  const DeepStarfieldScene();

  @override
  String get code => 'tinhtoi';

  @override
  String get name => 'Tinh tú tối';

  @override
  int get durationMs => 14000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.001) return;
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: env));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(66701);

    // Deep space gradient.
    _bg(
      canvas, size,
      colors: const [Color(0xFF02030A), Color(0xFF0A0820), Color(0xFF120A28), Color(0xFF02030A)],
      stops: const [0.0, 0.35, 0.62, 1.0],
    );

    // ---- nebulae: large, very soft colour fields ------------------------
    final nebulaColors = <Color>[
      const Color(0xFF7A3FA8),
      const Color(0xFF2F5FB8),
      const Color(0xFF3FA8A8),
      const Color(0xFFB83F6B),
    ];
    for (var i = 0; i < nebulaColors.length; i++) {
      final nr = math.Random(700 + i * 131);
      final cx = size.width * (0.15 + nr.nextDouble() * (0.85 - 0.15));
      final cy = size.height * (0.20 + nr.nextDouble() * (0.80 - 0.20));
      final rad = size.longestSide * (0.22 + nr.nextDouble() * (0.42 - 0.22));
      final drift = math.sin(t * math.pi * 2 * (0.10 + i * 0.03) + i) * size.width * 0.02;
      canvas.drawCircle(
        Offset(cx + drift, cy),
        rad,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(cx + drift, cy),
            rad,
            [
              nebulaColors[i].withValues(alpha: 0.11 * exit),
              nebulaColors[i].withValues(alpha: 0.04 * exit),
              nebulaColors[i].withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
    }

    // ---- the galaxy band: a diagonal river of stars ---------------------
    //
    // ONE rect, ONE fill, blurred. I tried a strip-of-rects approach twice and it
    // always striped: adjacent semi-transparent fills cannot blend into a continuous
    // ramp, and any overlap double-fills into bright lines. A single shape has no
    // interior boundary, so the blur is the only thing creating the falloff — which
    // is exactly what we want.
    const bandAngle = -0.42;
    final bandLen = size.longestSide * 1.55;
    final bandHalfWidth = size.longestSide * 0.150;

    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.52);
    canvas.rotate(bandAngle);

    // The band's long core, fading outward along its whole length by using a
    // gradient that runs ACROSS the band while the rect's own alpha is uniform.
    // The end falloff comes from the blur plus the fact that the rect is wider than
    // the canvas, so its ends are off-screen.
    canvas.drawRect(
      Rect.fromCenter(center: Offset.zero, width: bandLen, height: bandHalfWidth * 1.5),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -bandHalfWidth * 0.75),
          Offset(0, bandHalfWidth * 0.75),
          [
            const Color(0xFF8F9FE8).withValues(alpha: 0),
            const Color(0xFFCFD8FF).withValues(alpha: 0.10 * exit),
            const Color(0xFFB8A8F0).withValues(alpha: 0.10 * exit),
            const Color(0xFF8F9FE8).withValues(alpha: 0),
          ],
          const [0.0, 0.34, 0.62, 1.0],
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.longestSide * 0.055),
    );

    // A second, narrower and brighter core line adds the "Milky Way spine".
    canvas.drawRect(
      Rect.fromCenter(center: Offset.zero, width: bandLen, height: bandHalfWidth * 0.55),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -bandHalfWidth * 0.28),
          Offset(0, bandHalfWidth * 0.28),
          [
            const Color(0xFFFFFFFF).withValues(alpha: 0),
            const Color(0xFFE8F0FF).withValues(alpha: 0.06 * exit),
            const Color(0xFFFFFFFF).withValues(alpha: 0),
          ],
          const [0.0, 0.50, 1.0],
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.longestSide * 0.030),
    );

    // Dense micro-stars inside the band. Triangular distribution across the width.
    final bandStars = detail.scaled(90, 160, 250);
    for (var i = 0; i < bandStars; i++) {
      final x = (rng.nextDouble() - 0.5) * bandLen;
      final y = (rng.nextDouble() + rng.nextDouble() - 1.0) * bandHalfWidth * 0.75;
      final falloff = math.exp(-math.pow(y / (bandHalfWidth * 0.55), 2).toDouble());
      if (falloff < 0.06) continue;
      canvas.drawCircle(
        Offset(x, y),
        rng.nextDouble() * 0.9 + 0.22,
        Paint()..color = Colors.white.withValues(alpha: (0.16 + rng.nextDouble() * 0.42) * falloff * exit),
      );
    }
    canvas.restore();

    // ---- star layers: three depths, different twinkle rates ------------
    for (var layer = 0; layer < 3; layer++) {
      final count = detail.scaled(40, 75, 120) - layer * 18;
      if (count <= 0) continue;
      final lr = math.Random(8800 + layer * 313);
      final rMin = 0.35 + layer * 0.35;
      final rMax = 0.85 + layer * 0.70;
      for (var i = 0; i < count; i++) {
        final x = lr.nextDouble() * size.width;
        final y = lr.nextDouble() * size.height;
        final rate = 1.5 + layer * 1.6;
        final tw = 0.35 + 0.65 * math.sin(t * math.pi * 2 * rate * 0.25 + i * 0.7).abs();
        final r = lr.nextDouble() * (rMax - rMin) + rMin;
        // Halo on the brighter stars.
        if (r > 1.2 && detail.blurAllowed) {
          canvas.drawCircle(
            Offset(x, y),
            r * 2.8,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.10 * tw * exit)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 1.6)
              ..blendMode = BlendMode.plus,
          );
        }
        canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()..color = Colors.white.withValues(alpha: tw * exit),
        );
      }
    }

    // ---- shooting stars -------------------------------------------------
    if (detail != PaintedDetail.low) {
      final meteors = detail.scaled(1, 2, 3);
      for (var i = 0; i < meteors; i++) {
        // Each meteor cycles: a fast streak then a long pause.
        final cycle = ((t * 0.75 + i * 0.47) % 1.0);
        final active = cycle < 0.22;
        if (!active) continue;
        final p = cycle / 0.22;
        final mr = math.Random(9900 + i * 71);
        final sx = size.width * (0.05 + mr.nextDouble() * (0.75 - 0.05));
        final sy = size.height * (0.02 + mr.nextDouble() * (0.35 - 0.02));
        final ang = (0.6 + mr.nextDouble() * (1.1 - 0.6));
        final travel = size.longestSide * 0.55 * p;
        final head = Offset(sx + math.cos(ang) * travel, sy + math.sin(ang) * travel);
        final tailLen = size.longestSide * 0.22;
        final tail = Offset(
          head.dx - math.cos(ang) * tailLen,
          head.dy - math.sin(ang) * tailLen,
        );
        final a = math.sin(p * math.pi) * 0.95;
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round
            ..shader = ui.Gradient.linear(
              tail,
              head,
              [
                const Color(0xFFCFE8FF).withValues(alpha: 0),
                const Color(0xFFFFFFFF).withValues(alpha: a * exit),
              ],
            )
            ..blendMode = BlendMode.plus,
        );
        // Bright head with a glow.
        canvas.drawCircle(
          head,
          size.shortestSide * 0.008,
          Paint()
            ..color = Colors.white.withValues(alpha: a * exit)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    // ---- foreground dust motes -----------------------------------------
    for (var i = 0; i < detail.scaled(12, 22, 34); i++) {
      final prog = ((rng.nextDouble() + t * (0.05 + rng.nextDouble() * 0.10)) % 1.0);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, (1.0 - prog) * size.height),
        size.shortestSide * (0.0016 + rng.nextDouble() * 0.0035),
        Paint()
          ..color = const Color(0xFFDDE6FF).withValues(alpha: 0.40 * exit)
          ..blendMode = BlendMode.plus,
      );
    }

    canvas.restore();
  }
}
