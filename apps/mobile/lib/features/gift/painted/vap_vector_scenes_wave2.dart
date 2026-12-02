import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'dnk_universe_scene.dart';
import 'painted_gift_scene.dart';

/// DNK Radio v6.2 — Wave 2 Transparent-Backdrop Vector Alpha Gift Scenes:
///  1. `hoiuc_muathu`      — Hồi Ức Mùa Thu (Hồi ức)
///  2. `chuyendoita`       — Chuyện Đôi Ta (Chuyện đôi ta)
///  3. `thienduong_cotich` — Thiên Đường Cổ Tích (Thiên đường cổ tích)
///  4. `sieuxe_neon`       — Siêu Xe Thể Thao Neon (Siêu quà VIP)
///  5. `duthuyen_hoanggia` — Du Thuyền Hoàng Gia (Siêu quà VIP)
///  6. `rong_anhsang`      — Rồng Ánh Sáng Vũ Trụ (Siêu quà VIP tối thượng)
///  7. `dnk_universe`      — DNK Universe (Flagship Luxury 2899 💎)
abstract final class VapVectorGiftScenesWave2 {
  static const List<PaintedGiftScene> all = <PaintedGiftScene>[
    AutumnMemoryScene(),
    OurLoveStoryScene(),
    FairyCastleScene(),
    NeonSupercarScene(),
    RoyalYachtScene(),
    CosmicDragonScene(),
    DnkUniverseVectorScene(),
  ];

  static final Map<String, PaintedGiftScene> byCode = <String, PaintedGiftScene>{
    for (final s in all) s.code: s,
  };
}

Path _heart(Offset c, double s) {
  return Path()
    ..moveTo(c.dx, c.dy + s * 0.85)
    ..cubicTo(c.dx - s * 1.35, c.dy + s * 0.12, c.dx - s * 1.15, c.dy - s * 0.92, c.dx, c.dy - s * 0.28)
    ..cubicTo(c.dx + s * 1.15, c.dy - s * 0.92, c.dx + s * 1.35, c.dy + s * 0.12, c.dx, c.dy + s * 0.85)
    ..close();
}

void _star4(Canvas canvas, Offset c, double r, double rot, Paint paint) {
  canvas.save();
  canvas.translate(c.dx, c.dy);
  canvas.rotate(rot);
  final p = Path();
  for (var i = 0; i < 8; i++) {
    final a = (i * math.pi) / 4;
    final rad = i.isEven ? r : r * 0.24;
    final pt = Offset(math.cos(a) * rad, math.sin(a) * rad);
    if (i == 0) {
      p.moveTo(pt.dx, pt.dy);
    } else {
      p.lineTo(pt.dx, pt.dy);
    }
  }
  p.close();
  canvas.drawPath(p, paint);
  canvas.restore();
}

void _bloom(Canvas canvas, Offset c, double r, Color inner, Color outer, double alpha) {
  if (alpha <= 0.01 || r <= 0.5) return;
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = ui.Gradient.radial(
        c,
        r,
        [
          inner.withValues(alpha: (inner.a * alpha).clamp(0.0, 1.0)),
          outer.withValues(alpha: (outer.a * alpha).clamp(0.0, 1.0)),
          outer.withValues(alpha: 0),
        ],
        const [0.0, 0.42, 1.0],
      ),
  );
}

// ===========================================================================
// 1. HỒI ỨC MÙA THU — Polaroid memories, golden filmstrip & swirling maple leaves
// ===========================================================================
class AutumnMemoryScene extends PaintedGiftScene {
  const AutumnMemoryScene();

  @override
  String get code => 'hoiuc_muathu';

  @override
  String get name => 'Hồi Ức Mùa Thu';

  @override
  int get durationMs => 6500;

  @override
  int get drawBudget => 48;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final entry = Curves.easeOutBack.transform((t / 0.22).clamp(0.0, 1.0));
    final center = Offset(w * 0.5, h * 0.48);

    _bloom(canvas, center, s * 0.44 * entry, const Color(0x99FFD484), const Color(0x32FF7842), env);

    // Golden vintage filmstrip ribbon
    final ribbon = Path();
    for (var k = 0; k <= 24; k++) {
      final u = k / 24;
      final x = ui.lerpDouble(-20, w + 20, u)!;
      final y = center.dy + s * 0.14 + math.sin(u * math.pi * 2.2 - t * 3.8) * s * 0.18 * entry;
      if (k == 0) {
        ribbon.moveTo(x, y);
      } else {
        ribbon.lineTo(x, y);
      }
    }
    canvas.drawPath(ribbon, PaintedPalette.stroke(const Color(0xFFFFD27A), 14, alpha: env * 0.85));
    canvas.drawPath(ribbon, PaintedPalette.stroke(const Color(0xFF411E12), 8, alpha: env * 0.72));

    // 3 floating Polaroid memory frames
    final cardW = s * 0.22;
    final cardH = cardW * 1.18;
    const cards = <(double, double, double, double, Color, Color)>[
      (-0.20, -0.05, -0.22, 0.86, Color(0xFFFF9E64), Color(0xFF6B2D5C)),
      (0.20, -0.03, 0.20, 0.86, Color(0xFFFFD166), Color(0xFF8E3B46)),
      (0.0, -0.09, 0.0, 1.04, Color(0xFFFF758F), Color(0xFF3B1F52)),
    ];
    for (final (dx, dy, ang, sc, c1, c2) in cards) {
      canvas.save();
      canvas.translate(center.dx + dx * s * entry, center.dy + dy * s * entry + math.sin(t * 3 + dx * 10) * 5);
      canvas.rotate((ang == 0 ? math.sin(t * 2.8) * 0.05 : ang) * entry);
      canvas.scale(sc * entry);
      final frame = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: cardW, height: cardH), const Radius.circular(6));
      canvas.drawRRect(frame, Paint()..color = const Color(0xFFFFF9EE).withValues(alpha: env));
      final win = Rect.fromLTWH(-cardW * 0.42, -cardH * 0.42, cardW * 0.84, cardH * 0.68);
      canvas.drawRect(
        win,
        Paint()
          ..shader = ui.Gradient.linear(win.topLeft, win.bottomRight, [c1.withValues(alpha: env), c2.withValues(alpha: env)]),
      );
      canvas.drawCircle(Offset(0, -cardH * 0.09), cardW * 0.16, Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: env));
      canvas.drawPath(_heart(Offset(0, cardH * 0.09), cardW * 0.08), Paint()..color = const Color(0xFFFFE0EB).withValues(alpha: env));
      canvas.restore();
    }

    // Autumn maple leaves drifting across the room
    final rng = SceneRng(code);
    final leafCount = detail.scaled(16, 26, 38);
    for (var i = 0; i < leafCount; i++) {
      final lx0 = rng.next();
      final ly0 = -0.15 - rng.next() * 0.5;
      final vx = (rng.next() - 0.35) * 0.20;
      final vy = 0.35 + rng.next() * 0.32;
      final rot = rng.next() * math.pi * 2;
      final ls = 6.0 + rng.next() * 7.0;
      final col = i % 3 == 0
          ? const Color(0xFFFF5E3A)
          : (i % 3 == 1 ? const Color(0xFFFFB732) : const Color(0xFFE63946));
      final x = (((lx0 + vx * t * 3.0 + math.sin(t * 4.5 + rot) * 0.05) % 1.15) + 1.15) % 1.15 * w - 20;
      final y = (((ly0 + vy * t * 2.2) % 1.25) + 1.25) % 1.25 * h - 20;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot + t * 3.6);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: ls * 1.1, height: ls * 1.5), Paint()..color = col.withValues(alpha: env * 0.92));
      canvas.restore();
    }
  }
}

// ===========================================================================
// 2. CHUYỆN ĐÔI TA — Starlight rainbow bridge, glowing paper boat & sky lanterns
// ===========================================================================
class OurLoveStoryScene extends PaintedGiftScene {
  const OurLoveStoryScene();

  @override
  String get code => 'chuyendoita';

  @override
  String get name => 'Chuyện Đôi Ta';

  @override
  int get durationMs => 7500;

  @override
  int get drawBudget => 48;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final entry = Curves.easeOutCubic.transform((t / 0.22).clamp(0.0, 1.0));
    final arcCenter = Offset(w * 0.5, h * 0.52 + s * 0.38);
    final arcRad = s * 0.58;

    // Pastel starlight rainbow bridge
    const colors = <Color>[Color(0xDDFF73B3), Color(0xDDFFCC70), Color(0xDD82E0FF)];
    for (var i = 0; i < 3; i++) {
      final r = arcRad - i * 8;
      canvas.drawArc(
        Rect.fromCircle(center: arcCenter, radius: r),
        math.pi * 1.18,
        (math.pi * 0.64) * entry,
        false,
        PaintedPalette.stroke(colors[i], 5.5 - i * 1.1, alpha: env * 0.85),
      );
    }

    // Glowing origami love boat gliding smoothly along the bridge
    final sailT = Curves.easeInOutCubic.transform(((t - 0.08) / 0.80).clamp(0.0, 1.0));
    final arcA = ui.lerpDouble(math.pi * 1.24, math.pi * 1.76, sailT)!;
    final boatPos = Offset(arcCenter.dx + math.cos(arcA) * (arcRad - 4), arcCenter.dy + math.sin(arcA) * (arcRad - 4) - 14);
    final bs = s * 0.14;
    canvas.save();
    canvas.translate(boatPos.dx, boatPos.dy);
    canvas.rotate((arcA - math.pi * 1.5) * 0.45);
    _bloom(canvas, Offset(0, -bs * 0.1), bs * 1.6, const Color(0xBBFFCEE8), const Color(0x38FF98C4), env);

    final hull = Path()
      ..moveTo(-bs, bs * 0.08)
      ..lineTo(bs, bs * 0.08)
      ..lineTo(bs * 0.66, bs * 0.50)
      ..lineTo(-bs * 0.66, bs * 0.50)
      ..close();
    canvas.drawPath(
      hull,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(-bs, 0),
          Offset(bs, bs * 0.5),
          [const Color(0xFFFFF8E7).withValues(alpha: env), const Color(0xFFFFD384).withValues(alpha: env), const Color(0xFFFF99C8).withValues(alpha: env)],
          const [0.0, 0.5, 1.0],
        ),
    );
    final sail = Path()
      ..moveTo(-bs * 0.55, bs * 0.08)
      ..lineTo(0, -bs * 1.02)
      ..lineTo(bs * 0.55, bs * 0.08)
      ..close();
    canvas.drawPath(sail, Paint()..color = const Color(0xE0FFF4FA).withValues(alpha: env * 0.88));
    // Twin silhouettes + pulsing shared heart
    final sil = Paint()..color = const Color(0xFF2B1542).withValues(alpha: env);
    canvas.drawCircle(Offset(-bs * 0.20, -bs * 0.28), bs * 0.14, sil);
    canvas.drawCircle(Offset(bs * 0.20, -bs * 0.25), bs * 0.13, sil);
    final beat = 1.0 + 0.18 * math.sin(t * 14);
    canvas.drawPath(_heart(Offset(0, -bs * 0.62), bs * 0.18 * beat), Paint()..color = const Color(0xFFFF4D94).withValues(alpha: env));
    canvas.restore();

    // Rising golden sky lanterns
    final rng = SceneRng(code);
    final count = detail.scaled(10, 16, 22);
    for (var i = 0; i < count; i++) {
      final lx0 = 0.08 + rng.next() * 0.84;
      final spd = 0.16 + rng.next() * 0.18;
      final ph = rng.next() * math.pi * 2;
      final ls = 6.0 + rng.next() * 7.0;
      final p = (t * spd * 2.0 + ph) % 1.0;
      final pos = Offset((lx0 + math.sin(p * 5 + ph) * 0.04) * w, ui.lerpDouble(h * 0.92, h * 0.08, p)!);
      final a = env * math.sin(p * math.pi);
      _bloom(canvas, pos, ls * 2.0, const Color(0xDDFFE89B), const Color(0x55FF9442), a);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: pos, width: ls * 0.9, height: ls * 1.2), const Radius.circular(3)),
        Paint()..color = const Color(0xFFFFCF70).withValues(alpha: a),
      );
    }
  }
}

// ===========================================================================
// 3. THIÊN ĐƯỜNG CỔ TÍCH — Crystal castle on cloud island, rainbow & butterflies
// ===========================================================================
class FairyCastleScene extends PaintedGiftScene {
  const FairyCastleScene();

  @override
  String get code => 'thienduong_cotich';

  @override
  String get name => 'Thiên Đường Cổ Tích';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 52;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final entry = Curves.easeOutBack.transform((t / 0.22).clamp(0.0, 1.0));
    final center = Offset(w * 0.5, h * 0.52 + math.sin(t * 2.6) * 8);
    final u = s * 0.0014;

    _bloom(canvas, Offset(center.dx, center.dy - 24), s * 0.46 * entry, const Color(0xAADAB2FF), const Color(0x3874D6FF), env);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(entry);

    // Magic pastel rainbow behind castle
    const rbCols = <Color>[Color(0xD0FF86C8), Color(0xD0FFDE82), Color(0xD082F5D7), Color(0xD09BA5FF)];
    for (var i = 0; i < 4; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset(0, 20 * u), radius: (230 - i * 11) * u),
        math.pi * 1.05,
        math.pi * 0.90,
        false,
        PaintedPalette.stroke(rbCols[i], 4.5, alpha: env * 0.85),
      );
    }

    // 5 Crystal fairytale spires
    const towers = <(double, double, double, double, Color, Color)>[
      (-128, -56, 36, 118, Color(0xFFB8E8FF), Color(0xFFFF8AD4)),
      (-72, -108, 44, 170, Color(0xFFE8DCFF), Color(0xFFA08CFF)),
      (0, -168, 56, 230, Color(0xFFFFF6FF), Color(0xFFFFD56B)),
      (72, -108, 44, 170, Color(0xFFE8DCFF), Color(0xFFA08CFF)),
      (128, -56, 36, 118, Color(0xFFB8E8FF), Color(0xFFFF8AD4)),
    ];
    for (final (tx, ty, tw, th, bodyC, roofC) in towers) {
      final rect = Rect.fromLTWH((tx - tw / 2) * u, ty * u, tw * u, th * u);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.topLeft,
            rect.bottomRight,
            [Colors.white.withValues(alpha: env), bodyC.withValues(alpha: env), const Color(0xFF7B68EE).withValues(alpha: env)],
            const [0.0, 0.5, 1.0],
          ),
      );
      final roof = Path()
        ..moveTo((tx - tw * 0.68) * u, ty * u)
        ..lineTo(tx * u, (ty - tw * 1.42) * u)
        ..lineTo((tx + tw * 0.68) * u, ty * u)
        ..close();
      canvas.drawPath(roof, Paint()..color = roofC.withValues(alpha: env));
    }

    // Golden castle gate + luminous cloud island
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(-28 * u, 20 * u, 56 * u, 48 * u),
        topLeft: Radius.circular(28 * u),
        topRight: Radius.circular(28 * u),
      ),
      Paint()..color = const Color(0xFFFFF2A6).withValues(alpha: env),
    );
    const puffs = <(double, double, double)>[
      (-164, 72, 56), (-98, 84, 72), (-26, 90, 80), (44, 88, 76), (114, 82, 66), (168, 70, 52),
    ];
    for (final (px, py, r) in puffs) {
      _bloom(canvas, Offset(px * u, py * u), r * u, Colors.white, const Color(0xDDE8E2FF), env);
    }
    canvas.restore();

    // Orbiting fairy butterflies
    final rng = SceneRng(code);
    final bfCount = detail.scaled(8, 12, 16);
    for (var i = 0; i < bfCount; i++) {
      final a0 = rng.next() * math.pi * 2;
      final rad = (0.20 + rng.next() * 0.25) * s * entry;
      final spd = 0.7 + rng.next() * 0.8;
      final col = i % 3 == 0 ? const Color(0xFF7CEBFF) : (i % 3 == 1 ? const Color(0xFFFF9CE6) : const Color(0xFFFFE484));
      final a = a0 + t * spd * 2.5;
      final pos = Offset(center.dx + math.cos(a) * rad, center.dy - 24 + math.sin(a) * rad * 0.72);
      final flap = 0.35 + 0.65 * math.sin(t * 18 + a0).abs();
      canvas.drawOval(Rect.fromCenter(center: pos + Offset(-5 * flap, 0), width: 8 * flap, height: 6), Paint()..color = col.withValues(alpha: env));
      canvas.drawOval(Rect.fromCenter(center: pos + Offset(5 * flap, 0), width: 8 * flap, height: 6), Paint()..color = col.withValues(alpha: env));
    }
  }
}

// ===========================================================================
// 4. SIÊU XE THỂ THAO NEON — Cyber Hypercar diagonal drift & laser headlights
// ===========================================================================
class NeonSupercarScene extends PaintedGiftScene {
  const NeonSupercarScene();

  @override
  String get code => 'sieuxe_neon';

  @override
  String get name => 'Siêu Xe Thể Thao Neon';

  @override
  int get durationMs => 7500;

  @override
  int get drawBudget => 44;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final u = s * 0.0016;

    double px, py, rot, sc;
    if (t < 0.28) {
      final p = Curves.easeOutCubic.transform(t / 0.28);
      px = ui.lerpDouble(-w * 0.35, w * 0.48, p)!;
      py = ui.lerpDouble(h * 0.80, h * 0.54, p)!;
      rot = ui.lerpDouble(-0.28, -0.10, p)!;
      sc = ui.lerpDouble(0.70, 1.02, p)!;
    } else if (t < 0.72) {
      final p = (t - 0.28) / 0.44;
      px = w * 0.48 + math.sin(p * math.pi * 2) * 10;
      py = h * 0.54 + math.cos(p * math.pi * 4) * 4;
      rot = -0.10 + math.sin(p * math.pi * 2) * 0.04;
      sc = 1.02 + 0.04 * math.sin(p * math.pi);
    } else {
      final p = Curves.easeInOutCubic.transform((t - 0.72) / 0.28);
      px = ui.lerpDouble(w * 0.48, w * 1.42, p)!;
      py = ui.lerpDouble(h * 0.54, h * 0.26, p)!;
      rot = ui.lerpDouble(-0.10, -0.26, p)!;
      sc = ui.lerpDouble(1.02, 1.20, p)!;
    }

    // Diagonal cyber neon speed lines
    for (var k = 0; k < 10; k++) {
      final prog = (t * 2.6 + k * 0.1) % 1.0;
      final lx = ui.lerpDouble(-60, w + 90, prog)!;
      final ly = h * (0.35 + (k % 5) * 0.08) - (lx - w * 0.5) * 0.22;
      canvas.drawLine(
        Offset(lx, ly),
        Offset(lx - 90, ly + 20),
        PaintedPalette.stroke(k.isEven ? const Color(0xFF40EEFF) : const Color(0xFFFF42B8), 2.4, alpha: env * 0.78),
      );
    }

    canvas.save();
    canvas.translate(px, py);
    canvas.rotate(rot);
    canvas.scale(sc);

    _bloom(canvas, Offset(0, 48 * u), 210 * u, const Color(0xBB22E8FF), const Color(0x55BA3EFF), env);

    // Front laser headlight beam
    final beam = Path()
      ..moveTo(190 * u, -4 * u)
      ..lineTo(420 * u, -62 * u)
      ..lineTo(420 * u, 44 * u)
      ..lineTo(190 * u, 20 * u)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(190 * u, 0),
          Offset(420 * u, 0),
          [const Color(0xDDE0FCFF).withValues(alpha: env), const Color(0x0048E2FF)],
        ),
    );

    // Rear nitro flame
    final flameLen = (80 + math.sin(t * 60) * 28) * u;
    final flame = Path()
      ..moveTo(-195 * u, 10 * u)
      ..lineTo(-195 * u - flameLen, 22 * u)
      ..lineTo(-195 * u, 36 * u)
      ..close();
    canvas.drawPath(flame, Paint()..color = const Color(0xFF4CEEFF).withValues(alpha: env * 0.92));

    // Sleek cyber hypercar chassis
    final body = Path()
      ..moveTo(-210 * u, 28 * u)
      ..lineTo(-200 * u, -16 * u)
      ..lineTo(-132 * u, -26 * u)
      ..quadraticBezierTo(-56 * u, -86 * u, 48 * u, -74 * u)
      ..lineTo(148 * u, -22 * u)
      ..quadraticBezierTo(214 * u, -10 * u, 216 * u, 28 * u)
      ..lineTo(196 * u, 42 * u)
      ..lineTo(-196 * u, 42 * u)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(-210 * u, -75 * u),
          Offset(210 * u, 45 * u),
          [
            const Color(0xFF1C0D38).withValues(alpha: env),
            const Color(0xFF5928B8).withValues(alpha: env),
            const Color(0xFF26A8E8).withValues(alpha: env),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
    canvas.drawPath(body, PaintedPalette.stroke(const Color(0xFF6CF2FF), 2.4, alpha: env));

    // Windshield + gold trim + spinning neon wheels
    final glass = Path()
      ..moveTo(-98 * u, -24 * u)
      ..quadraticBezierTo(-36 * u, -68 * u, 42 * u, -62 * u)
      ..lineTo(106 * u, -24 * u)
      ..close();
    canvas.drawPath(glass, Paint()..color = const Color(0xFF9EEBFF).withValues(alpha: env * 0.85));
    for (final wx in const [-126.0, 128.0]) {
      canvas.drawCircle(Offset(wx * u, 40 * u), 36 * u, Paint()..color = const Color(0xFF0D0818).withValues(alpha: env));
      canvas.drawCircle(Offset(wx * u, 40 * u), 36 * u, PaintedPalette.stroke(const Color(0xFF5CF2FF), 3.0, alpha: env));
      canvas.drawCircle(Offset(wx * u, 40 * u), 14 * u, PaintedPalette.stroke(const Color(0xFFFFD970), 2.0, alpha: env));
    }
    canvas.restore();
  }
}

// ===========================================================================
// 5. DU THUYỀN HOÀNG GIA — Multi-deck golden yacht over glowing cyan waves
// ===========================================================================
class RoyalYachtScene extends PaintedGiftScene {
  const RoyalYachtScene();

  @override
  String get code => 'duthuyen_hoanggia';

  @override
  String get name => 'Du Thuyền Hoàng Gia';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 44;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final u = s * 0.00155;

    final double yx;
    if (t < 0.25) {
      yx = ui.lerpDouble(w * 1.35, w * 0.50, Curves.easeOutCubic.transform(t / 0.25))!;
    } else if (t < 0.78) {
      yx = w * 0.50 - (t - 0.25) * 24;
    } else {
      yx = ui.lerpDouble(w * 0.50 - 13, -w * 0.42, Curves.easeInOutCubic.transform((t - 0.78) / 0.22))!;
    }
    final yy = h * 0.58 + math.sin(t * 4.5) * 6;

    // Translucent cyan ocean strip at lower third ONLY
    final wavePath = Path()..moveTo(0, h * 0.88);
    for (var i = 0; i <= 20; i++) {
      final nx = i / 20;
      wavePath.lineTo(nx * w, h * 0.68 + math.sin(nx * 6.5 + t * 4.5) * 10);
    }
    wavePath
      ..lineTo(w, h * 0.88)
      ..close();
    canvas.drawPath(
      wavePath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.65),
          Offset(0, h * 0.88),
          [const Color(0xCC40E8FF).withValues(alpha: env * 0.82), const Color(0x000A3076)],
        ),
    );

    // Multi-deck golden-white Royal Yacht
    canvas.save();
    canvas.translate(yx, yy);
    canvas.rotate(math.sin(t * 4.5) * 0.025);
    _bloom(canvas, Offset(0, -16 * u), 220 * u, const Color(0x88FFECAC), const Color(0x3244DCFF), env);

    // Upper deck
    final upper = Path()
      ..moveTo(-64 * u, -84 * u)
      ..lineTo(96 * u, -84 * u)
      ..lineTo(132 * u, -46 * u)
      ..lineTo(-104 * u, -46 * u)
      ..close();
    canvas.drawPath(upper, Paint()..color = const Color(0xFFFFF9EC).withValues(alpha: env));
    // Mid deck
    final mid = Path()
      ..moveTo(-142 * u, -46 * u)
      ..lineTo(156 * u, -46 * u)
      ..lineTo(188 * u, 0)
      ..lineTo(-180 * u, 0)
      ..close();
    canvas.drawPath(mid, Paint()..color = Colors.white.withValues(alpha: env));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-124 * u, -36 * u, 256 * u, 22 * u), Radius.circular(10 * u)),
      Paint()..color = const Color(0xFF6AEBFF).withValues(alpha: env * 0.9),
    );
    // Hull
    final hull = Path()
      ..moveTo(-250 * u, -4 * u)
      ..lineTo(220 * u, -4 * u)
      ..lineTo(204 * u, 60 * u)
      ..lineTo(-172 * u, 60 * u)
      ..quadraticBezierTo(-220 * u, 38 * u, -250 * u, -4 * u)
      ..close();
    canvas.drawPath(hull, Paint()..color = const Color(0xFFE8F6FF).withValues(alpha: env));
    canvas.drawPath(hull, PaintedPalette.stroke(const Color(0xFFFFD166), 2.2, alpha: env));
    canvas.drawLine(Offset(-220 * u, 18 * u), Offset(208 * u, 18 * u), PaintedPalette.stroke(const Color(0xFFF5B841), 3.4, alpha: env));
    canvas.restore();

    // Champagne gold stars rising above the yacht
    final rng = SceneRng(code);
    for (var i = 0; i < 12; i++) {
      final p = (t * 1.6 + rng.next()) % 1.0;
      final sx = yx + (rng.next() - 0.5) * s * 0.52;
      final sy = yy - 40 - p * h * 0.22;
      _star4(
        canvas,
        Offset(sx, sy),
        7 + (i % 3) * 2.5,
        t * 4 + i,
        Paint()..color = (i.isEven ? const Color(0xFFFFE68A) : const Color(0xFF8CF2FF)).withValues(alpha: env * math.sin(p * math.pi)),
      );
    }
  }
}

// ===========================================================================
// 6. RỒNG ÁNH SÁNG VŨ TRỤ — Luminous Golden-Jade Dragon coiling cosmic pearl
// ===========================================================================
class CosmicDragonScene extends PaintedGiftScene {
  const CosmicDragonScene();

  @override
  String get code => 'rong_anhsang';

  @override
  String get name => 'Rồng Ánh Sáng Vũ Trụ';

  @override
  int get durationMs => 8500;

  @override
  int get drawBudget => 58;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final center = Offset(w * 0.5, h * 0.48);

    // Center radiant dragon energy pearl + shockwave ring
    final pearlScale = Curves.easeOutBack.transform((t / 0.20).clamp(0.0, 1.0)) * (1 + 0.08 * math.sin(t * 12));
    _bloom(canvas, center, s * 0.25 * pearlScale, Colors.white, const Color(0x8848F0FF), env);
    canvas.drawCircle(center, s * 0.06 * pearlScale, Paint()..color = const Color(0xFF86F6FF).withValues(alpha: env));
    final rp = (t * 1.8) % 1.0;
    canvas.drawCircle(
      center,
      s * (0.08 + rp * 0.36),
      PaintedPalette.stroke(const Color(0xFFFFE07D), 2.4 * (1 - rp * 0.5), alpha: env * (1 - rp) * 0.72),
    );

    // Articulated Golden-Jade Dragon body segments
    final segCount = detail.scaled(26, 36, 46);
    final pts = <Offset>[];
    for (var i = 0; i < segCount; i++) {
      final u = i / (segCount - 1);
      final phase = t * 5.8 - u * 4.4;
      final rad = ui.lerpDouble(s * 0.29, s * 0.35, math.sin(u * math.pi))! * (0.85 + 0.15 * math.sin(phase * 0.5));
      pts.add(
        Offset(
          center.dx + math.cos(phase) * rad + math.sin(phase * 2.0) * s * 0.055,
          center.dy + math.sin(phase) * rad * 1.15 + math.cos(u * 4.0 - t * 3.0) * s * 0.075,
        ),
      );
    }

    for (var i = segCount - 1; i >= 1; i--) {
      final p = pts[i];
      final prev = pts[i - 1];
      final u = i / (segCount - 1);
      final ang = math.atan2(prev.dy - p.dy, prev.dx - p.dx);
      final r = ui.lerpDouble(s * 0.048, s * 0.010, math.pow(u, 0.85).toDouble())!;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(ang);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 2.3, height: r * 2.0),
        Paint()..color = (i % 4 == 0 ? const Color(0xFF68F6FF) : const Color(0xFFFFD24C)).withValues(alpha: env),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 2.3, height: r * 2.0),
        PaintedPalette.stroke(const Color(0xFFFFFAD2), 1.2, alpha: env * 0.85),
      );
      canvas.restore();
    }

    // Sculpted luminous Dragon Head
    final head = pts.first;
    final neck = pts[1];
    final hAng = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    final hs = s * 0.068;
    canvas.save();
    canvas.translate(head.dx, head.dy);
    canvas.rotate(hAng);
    _bloom(canvas, Offset(hs * 0.2, 0), hs * 2.2, const Color(0xDDFFF4AF), const Color(0x5552EEFF), env);
    final snout = Path()
      ..moveTo(-hs * 0.6, -hs * 0.52)
      ..lineTo(hs * 0.3, -hs * 0.48)
      ..lineTo(hs * 1.1, -hs * 0.18)
      ..lineTo(hs * 1.15, hs * 0.18)
      ..lineTo(hs * 0.35, hs * 0.48)
      ..lineTo(-hs * 0.6, hs * 0.52)
      ..close();
    canvas.drawPath(snout, Paint()..color = const Color(0xFFFFD048).withValues(alpha: env));
    canvas.drawPath(snout, PaintedPalette.stroke(Colors.white, 1.8, alpha: env));
    canvas.drawCircle(Offset(hs * 0.22, -hs * 0.20), hs * 0.14, Paint()..color = const Color(0xFF5CF8FF).withValues(alpha: env));
    canvas.restore();
  }
}
