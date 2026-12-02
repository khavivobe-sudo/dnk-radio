import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Painted scenes for the six gifts that shipped in v3.3.0 with plastic-looking
/// 3D sprites (`bonghoa`, `tim`, `sao`, `trangsang`, `longden`, `phuonghoang`).
///
/// Those codes are a permanent data contract — their gift history must survive —
/// so they keep their codes and only swap the renderer. Each one is a bespoke
/// composition, not a recoloured copy of a template: the flower turns, the heart
/// beats, the stars orbit, the moon waxes, the lanterns fly, the phoenix rises.
///
/// All six return their own [PaintedGiftScene], so `PaintedGiftAssets` can treat
/// them exactly like the five new tier-4 gifts.
class ClassicGiftScenes {
  ClassicGiftScenes._();

  /// Every classic scene, ready to register.
  static List<PaintedGiftScene> get all => <PaintedGiftScene>[
        const FlowerBloomScene(),
        const HeartBeatScene(),
        const StarShowerScene(),
        const MoonGlowScene(),
        const LanternRiseScene(),
        const PhoenixRiseScene(),
      ];
}

// =============================================================================
// BÔNG HOA NHỎ — 1 💎 common, 2.5 s. A single blossom unfurls and drifts up.
// =============================================================================
class FlowerBloomScene extends PaintedGiftScene {
  const FlowerBloomScene();

  @override
  String get code => 'bonghoa';

  @override
  String get name => 'Bông hoa nhỏ';

  @override
  int get durationMs => 2500;

  @override
  int get drawBudget => 26;

  static const Color _bg = Color(0xFF1A0F16);
  static const Color _petalEdge = Color(0xFFE86A9A);
  static const Color _petalMid = Color(0xFFFFB6CE);
  static const Color _petalCore = Color(0xFFFFF0F5);
  static const Color _center = Color(0xFFFFD24D);
  static const Color _leafA = Color(0xFF2E6B45);
  static const Color _leafB = Color(0xFF57A874);

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    // Warm radial backdrop.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.52),
          size.longestSide * 0.62,
          const [Color(0xFF34192A), _bg, Color(0xFF08050A)],
          const [0.0, 0.58, 1.0],
        ),
    );

    final enter = Curves.easeOutBack.transform((t / 0.34).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final scale = 0.45 + 0.55 * enter;
    final rise = (1.0 - exit) * size.height * 0.05;
    final spin = (t - 0.5) * 0.34;
    final center = Offset(size.width * 0.5, size.height * 0.48 - rise);

    PaintedPalette.groundShadow(canvas, Offset(size.width * 0.5, size.height * 0.80), size.width * 0.36, 0.26 * exit);

    // ---- leaves
    for (final dir in const [-1.0, 1.0]) {
      final leaf = Path()
        ..moveTo(center.dx, center.dy + size.width * 0.075 * scale)
        ..cubicTo(
          center.dx + dir * size.width * 0.14 * scale,
          center.dy + size.width * 0.10 * scale,
          center.dx + dir * size.width * 0.19 * scale,
          center.dy + size.width * 0.20 * scale,
          center.dx + dir * size.width * 0.10 * scale,
          center.dy + size.width * 0.26 * scale,
        )
        ..cubicTo(
          center.dx + dir * size.width * 0.055 * scale,
          center.dy + size.width * 0.20 * scale,
          center.dx + dir * size.width * 0.02 * scale,
          center.dy + size.width * 0.13 * scale,
          center.dx,
          center.dy + size.width * 0.075 * scale,
        )
        ..close();
      canvas.drawPath(
        leaf,
        Paint()
          ..shader = ui.Gradient.linear(
            center,
            center + Offset(dir * size.width * 0.16, size.width * 0.24) * scale,
            const [_leafB, _leafA, Color(0xFF14301F)],
            const [0.0, 0.55, 1.0],
          ),
      );
    }

    // ---- petals: 5 rounded petals in two rings
    for (var ring = 1; ring >= 0; ring--) {
      final count = ring == 0 ? 5 : 5;
      final ringScale = ring == 0 ? 1.0 : 0.66;
      final ringOpen = ((enter - ring * 0.18) / (1 - ring * 0.18)).clamp(0.0, 1.0);
      for (var i = 0; i < count; i++) {
        final a = spin + (i / count) * math.pi * 2 + ring * 0.62;
        _petal(
          canvas,
          center,
          a,
          size.width * 0.115 * scale * ringScale * (0.35 + 0.65 * ringOpen),
          ring == 0 ? _petalEdge : _petalMid,
          ring == 0 ? _petalMid : _petalCore,
        );
      }
    }

    // ---- centre disc with pollen dots
    final coreR = size.width * 0.030 * scale;
    canvas.drawCircle(center, coreR * 2.6, PaintedPalette.radialGlow(
      [_center.withValues(alpha: 0.42), Colors.transparent], center, coreR * 2.6));
    canvas.drawCircle(
      center,
      coreR,
      Paint()
        ..shader = ui.Gradient.radial(center, coreR,
            const [_center, Color(0xFFE8A317), Color(0xFF9A5A06)], const [0.0, 0.62, 1.0]),
    );
    for (var i = 0; i < 9; i++) {
      final a = (i / 9) * math.pi * 2 + t * 1.4;
      canvas.drawCircle(
        center + Offset(math.cos(a) * coreR * 0.72, math.sin(a) * coreR * 0.72),
        coreR * 0.13,
        Paint()..color = const Color(0xFFFFF6D6),
      );
    }

    // ---- floating petals shed by the flower
    for (var i = 0; i < detail.scaled(5, 9, 13); i++) {
      final phase = (i * 37 % 100) / 100;
      final p = ((t * 1.25 + phase) % 1.0);
      final px = center.dx + math.sin(p * math.pi * 2 + i) * size.width * 0.24;
      final py = center.dy + size.width * 0.12 - p * size.height * 0.34;
      final a = math.sin(p * math.pi) * 0.75;
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(p * 4 + i);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: size.width * 0.026, height: size.width * 0.014),
        Paint()..color = _petalMid.withValues(alpha: a),
      );
      canvas.restore();
    }

    canvas.restore();
  }

  void _petal(Canvas canvas, Offset c, double angle, double len, Color edge, Color core) {
    final dir = Offset(math.cos(angle), math.sin(angle));
    final nrm = Offset(-dir.dy, dir.dx);
    final tip = c + dir * len;
    final w = len * 0.62;
    final path = Path()
      ..moveTo(c.dx, c.dy)
      ..cubicTo(
        c.dx + nrm.dx * w + dir.dx * len * 0.35,
        c.dy + nrm.dy * w + dir.dy * len * 0.35,
        tip.dx + nrm.dx * w * 0.55 - dir.dx * len * 0.12,
        tip.dy + nrm.dy * w * 0.55 - dir.dy * len * 0.12,
        tip.dx,
        tip.dy,
      )
      ..cubicTo(
        tip.dx - nrm.dx * w * 0.55 - dir.dx * len * 0.12,
        tip.dy - nrm.dy * w * 0.55 - dir.dy * len * 0.12,
        c.dx - nrm.dx * w + dir.dx * len * 0.35,
        c.dy - nrm.dy * w + dir.dy * len * 0.35,
        c.dx,
        c.dy,
      )
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(c, tip, [edge, core], const [0.0, 1.0]),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = edge.withValues(alpha: 0.55),
    );
  }
}

// =============================================================================
// TRÁI TIM RUNG ĐỘNG — 5 💎 common, 3 s. A heart that pulses with a real
// double-beat, with ripples and rising sparks.
// =============================================================================
class HeartBeatScene extends PaintedGiftScene {
  const HeartBeatScene();

  @override
  String get code => 'tim';

  @override
  String get name => 'Trái tim rung động';

  @override
  int get durationMs => 3000;

  @override
  int get drawBudget => 30;

  static const Color _bg = Color(0xFF1C0710);

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.50),
          size.longestSide * 0.68,
          const [Color(0xFF4A0F26), _bg, Color(0xFF08040A)],
          const [0.0, 0.55, 1.0],
        ),
    );

    final enter = Curves.easeOutBack.transform((t / 0.26).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);

    // A real heartbeat is a double thump: two quick pulses then rest.
    // Phase within each 1 s cycle: big beat at 0.0, small at 0.22.
    final cycle = (t * 2.6) % 1.0;
    final big = math.exp(-math.pow((cycle - 0.06) / 0.09, 2).toDouble());
    final small = math.exp(-math.pow((cycle - 0.26) / 0.07, 2).toDouble()) * 0.55;
    final pulse = 1.0 + 0.16 * (big + small);

    final scale = (0.4 + 0.6 * enter) * pulse;
    final center = Offset(size.width * 0.5, size.height * 0.48);
    final heartW = size.width * 0.30 * scale;
    final heartH = heartW * 0.92;

    // Concentric ripples driven by the same pulse.
    for (var i = 0; i < detail.scaled(2, 3, 4); i++) {
      final p = ((t * 1.5 + i / 4) % 1.0);
      final r = heartW * (0.7 + p * 1.5);
      final a = (1 - p) * 0.28 * big;
      if (a <= 0.01) continue;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * (1 - p)
          ..color = const Color(0xFFFF6B95).withValues(alpha: a),
      );
    }

    // Outer glow that breathes with the beat.
    canvas.drawCircle(
      center,
      heartW * 1.35,
      PaintedPalette.radialGlow(
        [
          const Color(0xFFFF3D6E).withValues(alpha: 0.36 * (0.6 + 0.4 * big)),
          const Color(0xFFB8184A).withValues(alpha: 0.16),
          Colors.transparent,
        ],
        center,
        heartW * 1.35,
        stops: const [0.0, 0.42, 1.0],
      ),
    );

    // The heart: two lobes + a V, built from cubics so it stays smooth.
    final path = Path()
      ..moveTo(center.dx, center.dy + heartH * 0.42)
      ..cubicTo(
        center.dx - heartW * 0.95, center.dy - heartH * 0.10,
        center.dx - heartW * 0.62, center.dy - heartH * 0.78,
        center.dx, center.dy - heartH * 0.24,
      )
      ..cubicTo(
        center.dx + heartW * 0.62, center.dy - heartH * 0.78,
        center.dx + heartW * 0.95, center.dy - heartH * 0.10,
        center.dx, center.dy + heartH * 0.42,
      )
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          center + Offset(0, -heartH * 0.7),
          center + Offset(0, heartH * 0.6),
          const [Color(0xFFFF8FB0), Color(0xFFE22B57), Color(0xFF8A0E2E)],
          const [0.0, 0.48, 1.0],
        ),
    );

    // Specular highlight on the upper-left lobe.
    canvas.save();
    canvas.clipPath(path);
    canvas.drawCircle(
      center + Offset(-heartW * 0.26, -heartH * 0.30),
      heartW * 0.20,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.34)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
    canvas.restore();

    // Rim light so it separates from the glow.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFFFFB6CE).withValues(alpha: 0.55),
    );

    // Rising sparks.
    for (var i = 0; i < detail.scaled(8, 14, 22); i++) {
      final phase = (i * 41 % 100) / 100;
      final p = ((t * 1.5 + phase) % 1.0);
      final fromLeft = i.isEven;
      final x = center.dx +
          (fromLeft ? -1 : 1) * heartW * (0.45 + 0.5 * p) +
          math.sin(p * math.pi * 3 + i) * size.width * 0.02;
      final y = center.dy + heartH * 0.30 - p * size.height * 0.36;
      drawSpark(
        canvas,
        Offset(x, y),
        size.width * 0.0042 * (0.7 + p),
        const Color(0xFFFF8FB0),
        math.sin(p * math.pi) * 0.8 * exit,
        blur: detail.blurAllowed,
      );
    }

    canvas.restore();
  }
}

// =============================================================================
// NGÔI SAO MAY MẮN — 20 💎 rare, 4 s. A five-point star turns, flares and sheds
// orbiting sparkles.
// =============================================================================
class StarShowerScene extends PaintedGiftScene {
  const StarShowerScene();

  @override
  String get code => 'sao';

  @override
  String get name => 'Ngôi sao may mắn';

  @override
  int get durationMs => 4000;

  @override
  int get drawBudget => 32;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.46),
          size.longestSide * 0.70,
          const [Color(0xFF2B2410), Color(0xFF120E06), Color(0xFF06050A)],
          const [0.0, 0.52, 1.0],
        ),
    );

    // Distant starfield.
    final rng = SceneRng(code);
    for (var i = 0; i < detail.scaled(30, 55, 85); i++) {
      final x = rng.next() * size.width;
      final y = rng.next() * size.height;
      final tw = 0.4 + 0.6 * math.sin((t * 2.4 + rng.next() * 7)).abs();
      canvas.drawCircle(Offset(x, y), rng.range(0.5, 1.5),
          Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: 0.35 * tw));
    }

    final enter = Curves.easeOutBack.transform((t / 0.28).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.47);
    final rx = size.width * 0.20 * (0.4 + 0.6 * enter);

    // Big cross flare behind the star.
    final flare = (0.5 + 0.5 * math.sin(t * math.pi * 5)).clamp(0.0, 1.0);
    for (final rot in const [0.0, math.pi / 4]) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(rot + t * 0.25);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: rx * 5.2, height: rx * 0.06 * (0.7 + flare)),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(-rx * 2.6, 0),
            Offset(rx * 2.6, 0),
            [
              Colors.transparent,
              const Color(0xFFFFE9A0).withValues(alpha: 0.55),
              Colors.transparent,
            ],
            const [0.0, 0.5, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
      canvas.restore();
    }

    canvas.drawCircle(
      center,
      rx * 2.4,
      PaintedPalette.radialGlow(
        [
          const Color(0xFFFFD24D).withValues(alpha: 0.42),
          const Color(0xFFE8A317).withValues(alpha: 0.14),
          Colors.transparent,
        ],
        center,
        rx * 2.4,
        stops: const [0.0, 0.38, 1.0],
      ),
    );

    // The star polygon, slowly turning.
    final star = Path();
    const points = 5;
    for (var i = 0; i < points * 2; i++) {
      final rr = i.isEven ? rx : rx * 0.42;
      final a = -math.pi / 2 + (i / (points * 2)) * math.pi * 2 + t * 0.55;
      final p = center + Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();

    canvas.drawPath(
      star,
      Paint()
        ..shader = ui.Gradient.linear(
          center + Offset(-rx, -rx),
          center + Offset(rx, rx),
          const [Color(0xFFFFF6D6), Color(0xFFFFD24D), Color(0xFFC77A08)],
          const [0.0, 0.5, 1.0],
        ),
    );
    canvas.drawPath(
      star,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFFFFF3C4).withValues(alpha: 0.65),
    );

    // Orbiting sparkles.
    for (var i = 0; i < detail.scaled(10, 18, 26); i++) {
      final a = t * 2.2 + (i / 18) * math.pi * 2;
      final orbit = rx * (1.25 + 0.55 * ((i % 3) / 2));
      final p = center + Offset(math.cos(a) * orbit, math.sin(a) * orbit * 0.62);
      drawSpark(
        canvas,
        p,
        size.width * 0.0045,
        const Color(0xFFFFE9A0),
        (0.45 + 0.55 * math.sin(a * 2).abs()) * exit,
        blur: detail.blurAllowed,
      );
    }

    // Falling star trail (the "shower" half of the name).
    for (var i = 0; i < detail.scaled(4, 7, 10); i++) {
      final phase = (i * 31 % 100) / 100;
      final p = ((t * 1.1 + phase) % 1.0);
      final x = size.width * (0.12 + 0.76 * ((i * 53 % 100) / 100));
      final y = -size.height * 0.05 + p * size.height * 1.1;
      final a = math.sin(p * math.pi) * 0.7;
      canvas.drawLine(
        Offset(x, y),
        Offset(x - size.width * 0.012, y - size.height * 0.075),
        Paint()
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(
            Offset(x, y),
            Offset(x - size.width * 0.012, y - size.height * 0.075),
            [const Color(0xFFFFF3C4).withValues(alpha: a), Colors.transparent],
          ),
      );
    }

    canvas.restore();
  }
}

// =============================================================================
// TRĂNG SÁNG — 50 💎 rare, 5 s. A waxing moon with a halo and drifting clouds.
// =============================================================================
class MoonGlowScene extends PaintedGiftScene {
  const MoonGlowScene();

  @override
  String get code => 'trangsang';

  @override
  String get name => 'Trăng sáng';

  @override
  int get durationMs => 5000;

  @override
  int get drawBudget => 28;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          const [Color(0xFF070A18), Color(0xFF101A33), Color(0xFF1B2A44)],
          const [0.0, 0.55, 1.0],
        ),
    );

    final rng = SceneRng(code);
    for (var i = 0; i < detail.scaled(40, 75, 120); i++) {
      final x = rng.next() * size.width;
      final y = rng.next() * size.height * 0.72;
      final tw = 0.35 + 0.65 * math.sin((t * 2 + rng.next() * 9)).abs();
      canvas.drawCircle(Offset(x, y), rng.range(0.4, 1.4),
          Paint()..color = const Color(0xFFDDE6FF).withValues(alpha: 0.45 * tw));
    }

    final enter = Curves.easeOutCubic.transform((t / 0.30).clamp(0.0, 1.0));
    final center = Offset(size.width * 0.5, size.height * (0.34 + 0.05 * (1 - enter)));
    final r = size.width * 0.155 * (0.55 + 0.45 * enter);

    // Halo: several concentric soft rings, breathing.
    final breathe = 1.0 + 0.05 * math.sin(t * math.pi * 2.4);
    for (var i = 3; i >= 1; i--) {
      canvas.drawCircle(
        center,
        r * (1.5 + i * 0.55) * breathe,
        PaintedPalette.radialGlow(
          [
            const Color(0xFFE8F0FF).withValues(alpha: 0.10 / i),
            const Color(0xFF9FC4FF).withValues(alpha: 0.05 / i),
            Colors.transparent,
          ],
          center,
          r * (1.5 + i * 0.55) * breathe,
          stops: const [0.0, 0.5, 1.0],
        ),
      );
    }

    // The moon disc: bright centre, slightly cooler limb.
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          center + Offset(-r * 0.18, -r * 0.20),
          r * 1.15,
          const [Color(0xFFFFFDF2), Color(0xFFF4EFD8), Color(0xFFCFC9AE)],
          const [0.0, 0.62, 1.0],
        ),
    );

    // Craters: deterministic positions, soft grey, low contrast.
    const craters = <List<double>>[
      [-0.34, -0.22, 0.17],
      [0.20, -0.36, 0.11],
      [0.34, 0.16, 0.14],
      [-0.12, 0.30, 0.10],
      [0.02, 0.02, 0.075],
      [-0.46, 0.20, 0.08],
    ];
    for (final c in craters) {
      canvas.drawCircle(
        center + Offset(c[0] * r, c[1] * r),
        c[2] * r,
        Paint()
          ..color = const Color(0xFFB9B4A0).withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    // Rim light on the lit edge.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi * 0.95,
      math.pi * 1.25,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white.withValues(alpha: 0.60)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // Clouds drifting across the face — the thing that makes a moon look real.
    for (var i = 0; i < detail.scaled(2, 4, 6); i++) {
      final depth = i / math.max(1, detail.scaled(2, 4, 6) - 1);
      final drift = (t * (0.35 + depth * 0.5) + i * 0.37) % 1.4 - 0.2;
      final cx = size.width * drift;
      final cy = center.dy + r * (-0.55 + depth * 1.1);
      final w = size.width * (0.30 + depth * 0.22);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, cy), width: w, height: w * 0.20),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(cx, cy),
            w * 0.5,
            [
              const Color(0xFF2A3A5C).withValues(alpha: 0.55 - depth * 0.18),
              const Color(0xFF16233C).withValues(alpha: 0.30),
              Colors.transparent,
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
    }

    // Moonlight reflection at the bottom.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.72, size.width, size.height * 0.28),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.72),
          Offset(0, size.height),
          [const Color(0xFFBFD4FF).withValues(alpha: 0.14), Colors.transparent],
        ),
    );

    canvas.restore();
  }
}

// =============================================================================
// LỒNG ĐÈN TRUNG THU — 99 💎 epic, 8 s. Lanterns rise, each with its own sway.
// =============================================================================
class LanternRiseScene extends PaintedGiftScene {
  const LanternRiseScene();

  @override
  String get code => 'longden';

  @override
  String get name => 'Lồng đèn trung thu';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 36;

  static const Color _night = Color(0xFF0A0612);
  static const Color _lanternCore = Color(0xFFFFE9A0);
  static const Color _lanternGlow = Color(0xFFFF8A1F);
  static const Color _lanternRed = Color(0xFFD62B2B);
  static const Color _gold = Color(0xFFFFD24D);

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          const [_night, Color(0xFF1A0F22), Color(0xFF2A1520)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // A big full moon low in the sky (Trung Thu = harvest moon).
    final moon = Offset(size.width * 0.78, size.height * 0.20);
    canvas.drawCircle(
      moon,
      size.width * 0.20,
      PaintedPalette.radialGlow(
        [
          const Color(0xFFFFF3C4).withValues(alpha: 0.30),
          const Color(0xFFFFD24D).withValues(alpha: 0.10),
          Colors.transparent,
        ],
        moon,
        size.width * 0.20,
        stops: const [0.0, 0.42, 1.0],
      ),
    );
    canvas.drawCircle(
      moon,
      size.width * 0.070,
      Paint()
        ..shader = ui.Gradient.radial(moon, size.width * 0.070,
            const [Color(0xFFFFFDF2), Color(0xFFF4EBC8)], const [0.0, 1.0]),
    );

    // Lanterns: each has its own lane, speed and phase so the sky never marches.
    const lanes = <List<double>>[
      [0.10, 0.55, 0.00, 1.15],
      [0.26, 0.42, 0.18, 0.85],
      [0.44, 0.62, 0.35, 1.30],
      [0.60, 0.38, 0.10, 0.78],
      [0.76, 0.50, 0.27, 1.05],
      [0.90, 0.46, 0.44, 0.92],
      [0.34, 0.68, 0.55, 0.70],
      [0.68, 0.72, 0.62, 0.62],
    ];
    final count = detail.scaled(5, 8, lanes.length);
    for (var i = 0; i < count; i++) {
      final lane = lanes[i];
      final p = ((t * lane[1] + lane[2]) % 1.0);
      final x = size.width * lane[0] + math.sin(p * math.pi * 2.6 + i) * size.width * 0.035;
      final y = size.height * (1.08 - p * 1.30);
      final s = size.width * 0.052 * lane[3];
      final fade = math.min(math.min(p / 0.12, (1 - p) / 0.18), 1.0).clamp(0.0, 1.0);
      _lantern(canvas, Offset(x, y), s, fade * PaintedGiftScene.opacity(t), detail);
    }

    // Distant floating lights (tiny, no detail) to fill the depth.
    final rng = SceneRng(code);
    for (var i = 0; i < detail.scaled(10, 18, 26); i++) {
      final p = ((t * 0.35 + rng.next()) % 1.0);
      final x = rng.next() * size.width;
      final y = size.height * (1.05 - p * 1.2);
      drawSpark(canvas, Offset(x, y), size.width * 0.0035,
          _lanternGlow, math.sin(p * math.pi) * 0.5, blur: detail.blurAllowed);
    }

    // Bottom vignette so lanterns emerge out of darkness.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.82),
          Offset(0, size.height),
          [Colors.transparent, _night.withValues(alpha: 0.9)],
        ),
    );

    canvas.restore();
  }

  void _lantern(Canvas canvas, Offset c, double s, double alpha, PaintedDetail detail) {
    if (alpha <= 0.01) return;
    // Glow (radial gradient, not MaskFilter — there can be 8 lanterns per frame
    // and each blurred layer would allocate an offscreen surface).
    if (detail.blurAllowed) {
      canvas.drawCircle(
        c,
        s * 2.4,
        Paint()
          ..shader = ui.Gradient.radial(
            c,
            s * 2.4,
            [
              _lanternGlow.withValues(alpha: 0.30 * alpha),
              _lanternGlow.withValues(alpha: 0.09 * alpha),
              _lanternGlow.withValues(alpha: 0),
            ],
            const [0.0, 0.42, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
    }
    // Body: a rounded barrel.
    final body = Path()
      ..moveTo(c.dx - s * 0.42, c.dy - s * 0.10)
      ..cubicTo(c.dx - s * 0.62, c.dy - s * 0.55, c.dx + s * 0.62, c.dy - s * 0.55,
          c.dx + s * 0.42, c.dy - s * 0.10)
      ..cubicTo(c.dx + s * 0.50, c.dy + s * 0.48, c.dx - s * 0.50, c.dy + s * 0.48,
          c.dx - s * 0.42, c.dy - s * 0.10)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          s * 0.75,
          [
            _lanternCore.withValues(alpha: alpha),
            _lanternGlow.withValues(alpha: 0.92 * alpha),
            _lanternRed.withValues(alpha: 0.92 * alpha),
          ],
          const [0.0, 0.48, 1.0],
        ),
    );
    // Gold ribs.
    for (var i = -1; i <= 1; i++) {
      canvas.drawArc(
        Rect.fromCenter(center: c, width: s * 1.0, height: s * 0.95),
        math.pi / 2,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = _gold.withValues(alpha: 0.55 * alpha),
      );
    }
    // Caps + tassel.
    canvas.drawRect(
      Rect.fromCenter(center: Offset(c.dx, c.dy - s * 0.50), width: s * 0.42, height: s * 0.10),
      Paint()..color = _gold.withValues(alpha: alpha),
    );
    canvas.drawRect(
      Rect.fromCenter(center: Offset(c.dx, c.dy + s * 0.46), width: s * 0.34, height: s * 0.09),
      Paint()..color = _gold.withValues(alpha: alpha),
    );
    canvas.drawLine(
      Offset(c.dx, c.dy + s * 0.50),
      Offset(c.dx, c.dy + s * 0.78),
      Paint()
        ..strokeWidth = 1.6
        ..color = _lanternRed.withValues(alpha: alpha),
    );
  }
}

// =============================================================================
// PHƯỢNG HOÀNG LỬA — 500 💎 legendary, 15 s. A phoenix rises on spread wings.
// =============================================================================
class PhoenixRiseScene extends PaintedGiftScene {
  const PhoenixRiseScene();

  @override
  String get code => 'phuonghoang';

  @override
  String get name => 'Phượng hoàng lửa';

  @override
  int get durationMs => 15000;

  @override
  int get drawBudget => 56;

  static const Color _skyTop = Color(0xFF12030A);
  static const Color _skyLow = Color(0xFF3D0A08);
  static const Color _fire = Color(0xFFFF6B1A);
  static const Color _fireHot = Color(0xFFFFC94D);
  static const Color _fireWhite = Color(0xFFFFF3C4);
  static const Color _feather = Color(0xFFE8451F);

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          const [_skyTop, Color(0xFF2A0709), _skyLow, Color(0xFF120306)],
          const [0.0, 0.34, 0.66, 1.0],
        ),
    );

    // Heat glow from below.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 1.05),
          size.width * 0.95,
          [
            _fire.withValues(alpha: 0.34),
            _fire.withValues(alpha: 0.10),
            Colors.transparent,
          ],
          const [0.0, 0.45, 1.0],
        ),
    );

    final rise = Curves.easeOutCubic.transform((t / 0.40).clamp(0.0, 1.0));
    final settle = 1.0 - 0.06 * math.sin(t * math.pi * 2.2);
    final wing = Curves.easeOutBack.transform((t / 0.45).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);

    final center = Offset(
      size.width * 0.5,
      size.height * (0.62 - 0.18 * rise) + (1 - exit) * size.height * 0.04,
    );
    final bodyH = size.width * 0.34 * (0.55 + 0.45 * rise) * settle;

    // ---- tail: three long flame plumes trailing down
    for (var i = -1; i <= 1; i++) {
      final tail = Path();
      final wobble = math.sin(t * math.pi * 3 + i) * bodyH * 0.06;
      tail
        ..moveTo(center.dx + i * bodyH * 0.10, center.dy + bodyH * 0.30)
        ..cubicTo(
          center.dx + i * bodyH * 0.22 + wobble,
          center.dy + bodyH * 0.72,
          center.dx + i * bodyH * 0.40 - wobble,
          center.dy + bodyH * 1.10,
          center.dx + i * bodyH * 0.60,
          center.dy + bodyH * 1.42,
        );
      canvas.drawPath(
        tail,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = bodyH * (0.10 - i.abs() * 0.02)
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(
            center,
            Offset(center.dx, center.dy + bodyH * 1.45),
            [
              _fireHot.withValues(alpha: 0.95),
              _fire.withValues(alpha: 0.65),
              _feather.withValues(alpha: 0.0),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );
    }

    // ---- wings: layered feather fans
    for (final side in const [-1.0, 1.0]) {
      final spread = wing * bodyH * 1.55;
      final feathers = detail.scaled(5, 8, 11);
      for (var f = 0; f < feathers; f++) {
        final u = f / math.max(1, feathers - 1);
        // Feathers fan from the shoulder outward and slightly up.
        final ang = -0.35 - u * 0.95;
        final len = spread * (1.0 - u * 0.42);
        final base = center + Offset(side * bodyH * 0.13, -bodyH * 0.04);
        final tip = base +
            Offset(side * math.cos(ang) * len, math.sin(ang) * len - len * 0.10);
        final feather = Path()
          ..moveTo(base.dx, base.dy)
          ..cubicTo(
            base.dx + side * len * 0.30,
            base.dy - len * 0.28,
            tip.dx - side * len * 0.10,
            tip.dy - len * 0.16,
            tip.dx,
            tip.dy,
          )
          ..cubicTo(
            tip.dx - side * len * 0.18,
            tip.dy + len * 0.10,
            base.dx + side * len * 0.10,
            base.dy + len * 0.16,
            base.dx,
            base.dy,
          )
          ..close();
        final hot = 1.0 - u * 0.55;
        canvas.drawPath(
          feather,
          Paint()
            ..shader = ui.Gradient.linear(
              base,
              tip,
              [
                _fireWhite.withValues(alpha: 0.85 * hot),
                _fireHot.withValues(alpha: 0.90 * hot),
                _feather.withValues(alpha: 0.55),
              ],
              const [0.0, 0.42, 1.0],
            ),
        );
      }
    }

    // ---- body: a tapering flame silhouette
    final body = Path()
      ..moveTo(center.dx, center.dy - bodyH * 0.40)
      ..cubicTo(
        center.dx + bodyH * 0.19, center.dy - bodyH * 0.22,
        center.dx + bodyH * 0.17, center.dy + bodyH * 0.16,
        center.dx, center.dy + bodyH * 0.36,
      )
      ..cubicTo(
        center.dx - bodyH * 0.17, center.dy + bodyH * 0.16,
        center.dx - bodyH * 0.19, center.dy - bodyH * 0.22,
        center.dx, center.dy - bodyH * 0.40,
      )
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          center + Offset(0, -bodyH * 0.4),
          center + Offset(0, bodyH * 0.4),
          const [_fireWhite, _fireHot, _fire, _feather],
          const [0.0, 0.32, 0.66, 1.0],
        ),
    );

    // ---- head + crest
    final head = center + Offset(0, -bodyH * 0.52);
    canvas.drawCircle(head, bodyH * 0.115,
        Paint()..color = _fireHot.withValues(alpha: 0.98));
    // Beak.
    final beak = Path()
      ..moveTo(head.dx + bodyH * 0.06, head.dy - bodyH * 0.02)
      ..lineTo(head.dx + bodyH * 0.24, head.dy + bodyH * 0.035)
      ..lineTo(head.dx + bodyH * 0.06, head.dy + bodyH * 0.075)
      ..close();
    canvas.drawPath(beak, Paint()..color = _fire.withValues(alpha: 0.95));
    // Eye.
    canvas.drawCircle(head + Offset(bodyH * 0.035, -bodyH * 0.02), bodyH * 0.020,
        Paint()..color = const Color(0xFF2A0700));
    // Crest feathers.
    for (var i = -1; i <= 1; i++) {
      canvas.drawLine(
        head + Offset(0, -bodyH * 0.09),
        head + Offset(i * bodyH * 0.11, -bodyH * 0.30 - i.abs() * bodyH * 0.03),
        Paint()
          ..strokeWidth = bodyH * 0.022
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(
            head,
            head + Offset(0, -bodyH * 0.30),
            [_fireWhite.withValues(alpha: 0.9), _fire.withValues(alpha: 0.2)],
          ),
      );
    }

    // ---- rising embers
    for (var i = 0; i < detail.scaled(18, 34, 54); i++) {
      final rng = SceneRng('$code-$i');
      final p = ((t * (0.7 + rng.next() * 0.9) + rng.next()) % 1.0);
      final x = size.width * rng.next() +
          math.sin(p * math.pi * 3 + i) * size.width * 0.04;
      final y = size.height * 1.05 - p * size.height * 1.15;
      final a = math.sin(p * math.pi);
      drawSpark(
        canvas,
        Offset(x, y),
        size.width * rng.range(0.0022, 0.0058) * (1 + p),
        Color.lerp(_fire, _fireHot, rng.next())!,
        a * 0.85,
        blur: detail.blurAllowed,
      );
    }

    // ---- full-screen fire bloom on the beat
    final beat = (0.5 + 0.5 * math.sin(t * math.pi * 4)).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          size.longestSide * 0.60,
          [
            _fire.withValues(alpha: 0.10 * beat),
            Colors.transparent,
            const Color(0xFF120306).withValues(alpha: 0.55),
          ],
          const [0.0, 0.50, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );

    canvas.restore();
  }
}
