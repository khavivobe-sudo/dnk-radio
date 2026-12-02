import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// DNK Radio v6.1 — Six Transparent-Backdrop Vector Alpha Gift Scenes
/// (TikTok / Bigo Live style).
///
/// Every scene here sets `transparentBackdrop => true`, meaning **zero opaque
/// background rectangle** is painted: the Live Room seats, DJ avatars, and chat
/// remain clearly visible behind the floating vector animation.
///
/// They serve two roles:
///  1. **Instant 60 FPS GPU Vector Renderer** on Web, low-tier phones, Gift Shop
///     live preview, and offline devices (zero download delay).
///  2. **Pixel-matched Fallback** whenever a device cannot decode the bundled/CDN
///     Split-Alpha VAP MP4 (`shaders/vap_alpha.frag`).
abstract final class VapVectorGiftScenes {
  static const List<PaintedGiftScene> all = <PaintedGiftScene>[
    MeadowWindScene(),
    MemoryRainScene(),
    MoonCoupleScene(),
    GrandFireworksScene(),
    RomanticConfessionScene(),
    CosmicGalaxyScene(),
  ];

  static final Map<String, PaintedGiftScene> byCode = <String, PaintedGiftScene>{
    for (final s in all) s.code: s,
  };
}

// ---------------------------------------------------------------------------
// Shared vector primitives
// ---------------------------------------------------------------------------
Path _heartPath(Offset c, double s) {
  return Path()
    ..moveTo(c.dx, c.dy + s * 0.85)
    ..cubicTo(
      c.dx - s * 1.35,
      c.dy + s * 0.12,
      c.dx - s * 1.15,
      c.dy - s * 0.92,
      c.dx,
      c.dy - s * 0.28,
    )
    ..cubicTo(
      c.dx + s * 1.15,
      c.dy - s * 0.92,
      c.dx + s * 1.35,
      c.dy + s * 0.12,
      c.dx,
      c.dy + s * 0.85,
    )
    ..close();
}

void _drawStar4(Canvas canvas, Offset c, double r, double rot, Paint paint) {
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

void _drawBloom(Canvas canvas, Offset c, double r, Color inner, Color outer, double alpha) {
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
// 1. CÁNH ĐỒNG HOA GIÓ — Transparent swaying meadow, wheat, wind & dandelions
// ===========================================================================
class MeadowWindScene extends PaintedGiftScene {
  const MeadowWindScene();

  @override
  String get code => 'canhdong_gio';

  @override
  String get name => 'Cánh Đồng Hoa Gió';

  @override
  int get durationMs => 6000;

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
    final rise = Curves.easeOutCubic.transform((t / 0.22).clamp(0.0, 1.0));
    final yOff = (1 - rise) * h * 0.22;

    // Warm golden-hour aura only near bottom-right meadow (upper 65% crystal transparent)
    _drawBloom(
      canvas,
      Offset(w * 0.78, h * 0.88 + yOff),
      w * 0.72,
      const Color(0xBBFFE082),
      const Color(0x55FFA84C),
      env,
    );

    // 3 swaying parallax emerald-gold vector hills at lower edge
    final hills = <(double, double, Color, Color, double)>[
      (0.83, 18, const Color(0xFF1E5B45), const Color(0xFF55A863), 0.2),
      (0.88, 15, const Color(0xFF2A7A4B), const Color(0xFF98D46A), 1.5),
      (0.93, 11, const Color(0xFF15422B), const Color(0xFFE5B94C), 2.8),
    ];
    for (final (yFrac, amp, c1, c2, ph) in hills) {
      final path = Path()..moveTo(0, h + 20);
      for (var i = 0; i <= 20; i++) {
        final nx = i / 20;
        final wy = h * yFrac +
            yOff +
            math.sin(nx * 4.2 + ph + t * 2.8) * amp +
            math.cos(nx * 2.1 - t * 1.4) * 8;
        path.lineTo(nx * w, wy);
      }
      path
        ..lineTo(w, h + 20)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, h * yFrac - 30 + yOff),
            Offset(0, h + yOff),
            [c2.withValues(alpha: env), c1.withValues(alpha: env)],
          ),
      );
    }

    // Swaying wheat stalks & wildflower heads
    final rng = SceneRng(code);
    final stalkCount = detail.scaled(18, 28, 38);
    for (var i = 0; i < stalkCount; i++) {
      final xFrac = i / math.max(1, stalkCount - 1) + (rng.next() - 0.5) * 0.03;
      final stalkH = h * (0.09 + rng.next() * 0.13);
      final ph = rng.next() * math.pi * 2;
      final isFlower = rng.next() > 0.6;
      final bx = xFrac * w;
      final by = h * (0.89 + (i % 3) * 0.035) + yOff;
      final sway = math.sin(t * 5.2 + ph + xFrac * 4.0) * (12 + stalkH * 0.12);
      final tip = Offset(bx + sway, by - stalkH);
      final p = Path()
        ..moveTo(bx, by)
        ..quadraticBezierTo(bx + sway * 0.35, by - stalkH * 0.55, tip.dx, tip.dy);
      canvas.drawPath(
        p,
        PaintedPalette.stroke(
          i % 3 == 2 ? const Color(0xFFF6D365) : const Color(0xFF8CD867),
          i % 3 == 2 ? 2.2 : 1.6,
          alpha: env * 0.95,
        ),
      );
      if (isFlower) {
        drawSpark(canvas, tip, 3.2, const Color(0xFFFFF6C2), env * 0.92, blur: detail.blurAllowed);
      } else {
        canvas.drawOval(
          Rect.fromCenter(center: tip, width: 4.5, height: 11),
          Paint()..color = const Color(0xFFFFE082).withValues(alpha: env * 0.9),
        );
      }
    }

    // Luminous wind ribbons sweeping diagonally across the Live Room
    for (var r = 0; r < 3; r++) {
      final prog = (t * 1.35 - r * 0.18) % 1.0;
      if (prog < 0) continue;
      final ra = math.sin(prog * math.pi) * 0.78 * env;
      final ribbon = Path();
      final yBase = h * (0.76 - r * 0.16);
      for (var k = 0; k <= 20; k++) {
        final u = k / 20;
        final sx = ui.lerpDouble(-60, w + 70, prog * 1.15 - (1 - u) * 0.45)!;
        final sy = yBase - u * h * 0.15 + math.sin(u * 6.5 + t * 5 + r) * 20;
        if (k == 0) {
          ribbon.moveTo(sx, sy);
        } else {
          ribbon.lineTo(sx, sy);
        }
      }
      canvas.drawPath(
        ribbon,
        PaintedPalette.stroke(
          r == 1 ? const Color(0xFFFFEA9E) : const Color(0xFFB6FFD4),
          2.6 - r * 0.4,
          alpha: ra,
        ),
      );
    }

    // Drifting dandelion puffs & golden fireflies
    final seedCount = detail.scaled(22, 38, 52);
    for (var i = 0; i < seedCount; i++) {
      final sx0 = rng.next();
      final sy0 = 0.45 + rng.next() * 0.55;
      final vx = 0.14 + rng.next() * 0.24;
      final vy = -0.18 - rng.next() * 0.26;
      final ph = rng.next() * math.pi * 2;
      final isGold = rng.next() > 0.45;
      final px = (((sx0 + vx * t * 1.7 + math.sin(t * 4 + ph) * 0.03) % 1.18) - 0.09) * w;
      final py = (((sy0 + vy * t * 1.55) % 1.1) + 1.1) % 1.1 * h;
      final pulse = 0.65 + 0.35 * math.sin(t * 9 + ph);
      if (isGold) {
        drawSpark(canvas, Offset(px, py), 3.0, const Color(0xFFFFD966), env * pulse, blur: detail.blurAllowed);
      } else {
        canvas.drawCircle(
          Offset(px, py),
          3.4,
          Paint()..color = const Color(0xFFFFFCE6).withValues(alpha: env * 0.85),
        );
      }
    }
  }
}

// ===========================================================================
// 2. CƠN MƯA KÝ ỨC — Moonlit cloud, crystal rain streaks, luminous umbrella
// ===========================================================================
class MemoryRainScene extends PaintedGiftScene {
  const MemoryRainScene();

  @override
  String get code => 'mua_saobang';

  @override
  String get name => 'Cơn Mưa Ký Ức';

  @override
  int get durationMs => 6000;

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

    final slide = Curves.easeOutCubic.transform((t / 0.18).clamp(0.0, 1.0));
    final cloudY = ui.lerpDouble(-60, h * 0.10, slide)!;

    // Luminous moon & soft silver cloud puffs at top edge ONLY
    _drawBloom(
      canvas,
      Offset(w * 0.78, cloudY - 4),
      w * 0.18,
      const Color(0xD8D7F2FF),
      const Color(0x446EC4FF),
      env,
    );
    const puffs = <(double, double, double)>[
      (0.18, 0, 42),
      (0.35, -10, 50),
      (0.52, -4, 46),
      (0.68, 2, 40),
      (0.84, 6, 36),
    ];
    for (final (px, py, rad) in puffs) {
      final c = Offset(px * w + math.sin(t * 2 + px * 8) * 8, cloudY + py);
      _drawBloom(canvas, c, rad, const Color(0xE0E1F4FF), const Color(0x8878B4EC), env);
    }

    // Slanted glowing crystal rain streaks
    final rng = SceneRng(code);
    final dropCount = detail.scaled(36, 58, 80);
    for (var i = 0; i < dropCount; i++) {
      final dx = rng.next();
      final dy = rng.next();
      final len = 18 + rng.next() * 28;
      final spd = 1.5 + rng.next() * 1.4;
      final bright = rng.next() > 0.55;
      final prog = (dy + t * spd * 2.1) % 1.08;
      final x = (((dx - prog * 0.14) % 1.0) + 1.0) % 1.0 * w;
      final y = (prog * 0.94 + 0.08) * h;
      final p0 = Offset(x, y);
      final p1 = Offset(x - len * 0.2, y + len);
      canvas.drawLine(
        p0,
        p1,
        Paint()
          ..shader = ui.Gradient.linear(
            p0,
            p1,
            [
              const Color(0x00A0E6FF),
              (bright ? const Color(0xFFE0FAFF) : const Color(0xFF7ACEFF)).withValues(alpha: env * 0.88),
            ],
          )
          ..strokeWidth = bright ? 2.0 : 1.3
          ..strokeCap = StrokeCap.round,
      );
    }

    // Translucent cyan-lavender vector umbrella at lower center
    final openU = Curves.easeOutBack.transform(((t - 0.12) / 0.25).clamp(0.0, 1.0));
    final uCenter = Offset(w * 0.50, h * 0.72 + math.sin(t * 3.4) * 6);
    final uRad = math.min(w, h) * 0.20;
    canvas.save();
    canvas.translate(uCenter.dx, uCenter.dy);
    canvas.rotate(-0.14 + math.sin(t * 2.5) * 0.05);
    canvas.scale(openU);

    _drawBloom(canvas, Offset(0, -uRad * 0.2), uRad * 1.45, const Color(0x8887E8FF), const Color(0x3078A4FF), env);

    // Handle
    final handle = Path()
      ..moveTo(0, -uRad * 0.85)
      ..lineTo(0, uRad * 0.78)
      ..arcToPoint(Offset(uRad * 0.22, uRad * 0.78), radius: Radius.circular(uRad * 0.11), clockwise: false);
    canvas.drawPath(handle, PaintedPalette.stroke(const Color(0xFFE8F7FF), 3.4, alpha: env));

    // Iridescent dome
    final dome = Path()
      ..arcTo(Rect.fromCircle(center: Offset(0, uRad * 0.08), radius: uRad), math.pi, math.pi, false)
      ..close();
    canvas.drawPath(
      dome,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(0, -uRad * 0.65),
          uRad * 1.15,
          [
            const Color(0xFFE8FAFF).withValues(alpha: env * 0.92),
            const Color(0xFF74D6FF).withValues(alpha: env * 0.80),
            const Color(0xFF9278FF).withValues(alpha: env * 0.85),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );
    canvas.drawPath(dome, PaintedPalette.stroke(Colors.white, 1.8, alpha: env * 0.9));
    canvas.restore();

    // Expanding neon ripples along bottom edge
    final ripCount = detail.scaled(6, 10, 14);
    for (var i = 0; i < ripCount; i++) {
      final rx = (0.08 + rng.next() * 0.84) * w;
      final ry = (0.85 + rng.next() * 0.12) * h;
      final ph = rng.next();
      final p = (t * 2.2 + ph) % 1.0;
      final rad = (20 + rng.next() * 26) * p;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(rx, ry), width: rad * 2, height: rad * 0.56),
        PaintedPalette.stroke(const Color(0xFFA6EEFF), 1.8 * (1 - p * 0.4), alpha: env * (1 - p) * 0.85),
      );
    }
  }
}

// ===========================================================================
// 3. ĐÔI UYÊN ƯƠNG DƯỚI TRĂNG — Couple on golden crescent moon swing
// ===========================================================================
class MoonCoupleScene extends PaintedGiftScene {
  const MoonCoupleScene();

  @override
  String get code => 'capdoi_tinhyeu';

  @override
  String get name => 'Đôi Uyên Ương Dưới Trăng';

  @override
  int get durationMs => 7000;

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
    final swing = math.sin(t * math.pi * 2.2) * 0.085;
    final center = Offset(w * 0.5, h * 0.50);

    _drawBloom(canvas, center, s * 0.45 * entry, const Color(0xA0FFB4E0), const Color(0x38B66EFF), env);

    // Orbiting luminous twin silk ribbons
    for (var idx = 0; idx < 2; idx++) {
      final ribbon = Path();
      final tilt = idx == 0 ? -0.35 : 0.32;
      for (var k = 0; k <= 48; k++) {
        final a = (k / 48) * math.pi * 2 + t * (idx == 0 ? 3.2 : -2.6) + idx * 1.4;
        final lx = math.cos(a) * s * 0.36 * entry;
        final ly = math.sin(a) * s * 0.15 * entry;
        final px = center.dx + lx * math.cos(tilt) - ly * math.sin(tilt);
        final py = center.dy + lx * math.sin(tilt) + ly * math.cos(tilt);
        if (k == 0) {
          ribbon.moveTo(px, py);
        } else {
          ribbon.lineTo(px, py);
        }
      }
      canvas.drawPath(
        ribbon,
        PaintedPalette.stroke(
          idx == 0 ? const Color(0xFFFF94CD) : const Color(0xFFFFDC84),
          3.2,
          alpha: env * 0.85,
        ),
      );
    }

    // Swinging golden crescent + couple silhouettes
    final moonR = s * 0.22;
    canvas.save();
    canvas.translate(w * 0.5, h * 0.05);
    canvas.rotate(swing);
    canvas.translate(0, h * 0.45);
    canvas.scale(entry);

    // Starlight thread
    canvas.drawLine(
      Offset(0, -h * 0.45),
      Offset(0, -moonR * 0.92),
      PaintedPalette.stroke(const Color(0xFFFFEBAF), 1.8, alpha: env * 0.78),
    );

    // Sculpted golden crescent moon
    final outerCircle = Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: moonR));
    final innerCut = Path()..addOval(Rect.fromCircle(center: Offset(moonR * 0.28, -moonR * 0.15), radius: moonR * 0.83));
    final crescent = Path.combine(PathOperation.difference, outerCircle, innerCut);
    canvas.drawPath(
      crescent,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(-moonR, -moonR),
          Offset(moonR, moonR),
          [
            const Color(0xFFFFF8D6).withValues(alpha: env),
            const Color(0xFFFFD36B).withValues(alpha: env),
            const Color(0xFFFF9A62).withValues(alpha: env),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Loving couple silhouettes nestled on the crescent
    final bodyPaint = Paint()..color = const Color(0xFF241438).withValues(alpha: env);
    final rimPaint = PaintedPalette.stroke(const Color(0xFFFFD39E), 1.8, alpha: env);
    // Boy
    canvas.drawCircle(Offset(-moonR * 0.22, -moonR * 0.04), moonR * 0.14, bodyPaint);
    canvas.drawCircle(Offset(-moonR * 0.22, -moonR * 0.04), moonR * 0.14, rimPaint);
    final boyBody = Path()
      ..moveTo(-moonR * 0.40, moonR * 0.54)
      ..quadraticBezierTo(-moonR * 0.42, moonR * 0.14, -moonR * 0.22, moonR * 0.11)
      ..quadraticBezierTo(-moonR * 0.04, moonR * 0.13, -moonR * 0.01, moonR * 0.51)
      ..close();
    canvas.drawPath(boyBody, bodyPaint);
    canvas.drawPath(boyBody, rimPaint);
    // Girl resting head on his shoulder
    canvas.drawCircle(Offset(moonR * 0.06, 0), moonR * 0.13, bodyPaint);
    canvas.drawCircle(Offset(moonR * 0.06, 0), moonR * 0.13, rimPaint);
    final girlBody = Path()
      ..moveTo(-moonR * 0.05, moonR * 0.53)
      ..quadraticBezierTo(-moonR * 0.02, moonR * 0.16, moonR * 0.09, moonR * 0.14)
      ..quadraticBezierTo(moonR * 0.26, moonR * 0.17, moonR * 0.30, moonR * 0.57)
      ..close();
    canvas.drawPath(girlBody, bodyPaint);
    canvas.drawPath(girlBody, rimPaint);

    // Pulsing neon heart above their heads
    final beat = 1.0 + 0.16 * math.sin(t * 14);
    final hc = Offset(-moonR * 0.08, -moonR * 0.36);
    _drawBloom(canvas, hc, moonR * 0.30 * beat, const Color(0xEEFF8CC6), const Color(0x55FF4894), env);
    canvas.drawPath(
      _heartPath(hc, moonR * 0.14 * beat),
      Paint()..color = const Color(0xFFFF4F9D).withValues(alpha: env),
    );
    canvas.restore();

    // Rising translucent crystal hearts
    final rng = SceneRng(code);
    final heartCount = detail.scaled(14, 22, 30);
    for (var i = 0; i < heartCount; i++) {
      final hx0 = 0.16 + rng.next() * 0.68;
      final spd = 0.18 + rng.next() * 0.24;
      final ph = rng.next() * math.pi * 2;
      final hs = 5 + rng.next() * 8;
      final pink = rng.next() > 0.35;
      final p = (t * spd * 2.2 + ph) % 1.0;
      final pos = Offset((hx0 + math.sin(p * 6 + ph) * 0.045) * w, ui.lerpDouble(h * 0.85, h * 0.12, p)!);
      canvas.drawPath(
        _heartPath(pos, hs),
        Paint()..color = (pink ? const Color(0xFFFF82C4) : const Color(0xFFFFE08A)).withValues(alpha: env * math.sin(p * math.pi)),
      );
    }
  }
}

// ===========================================================================
// 4. ĐẠI TIỆC PHÁO HOA — 7 multi-style fireworks (heart, chrysanthemum, willow)
// ===========================================================================
class GrandFireworksScene extends PaintedGiftScene {
  const GrandFireworksScene();

  @override
  String get code => 'phaohoa_ruc_ro';

  @override
  String get name => 'Đại Tiệc Pháo Hoa';

  @override
  int get durationMs => 7000;

  @override
  int get drawBudget => 56;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  static const _shells = <(double, double, double, double, double, bool, Color, Color)>[
    (0.02, 0.13, 0.50, 0.30, 0.30, true, Color(0xFFFF70B8), Color(0xFFFFE58F)),
    (0.12, 0.24, 0.24, 0.36, 0.24, false, Color(0xFFFFD54F), Color(0xFFFF5722)),
    (0.22, 0.34, 0.76, 0.32, 0.25, false, Color(0xFF64FFDA), Color(0xFFB388FF)),
    (0.35, 0.47, 0.48, 0.24, 0.32, false, Color(0xFFFFF176), Color(0xFFFF4081)),
    (0.46, 0.58, 0.28, 0.44, 0.22, true, Color(0xFFFF80AB), Color(0xFFFFFFFF)),
    (0.54, 0.66, 0.72, 0.42, 0.24, false, Color(0xFFFFD740), Color(0xFFFFAB40)),
    (0.62, 0.74, 0.50, 0.35, 0.34, false, Color(0xFF80D8FF), Color(0xFFFF80AB)),
  ];

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final sparksPerShell = detail.scaled(28, 44, 64);

    for (var idx = 0; idx < _shells.length; idx++) {
      final (t0, tb, xf, yf, rf, isHeart, c1, c2) = _shells[idx];
      final bx = xf * w;
      final by = yf * h;
      final rad = rf * s;

      if (t >= t0 && t < tb) {
        final p = (t - t0) / (tb - t0);
        final cy = ui.lerpDouble(h * 0.96, by, Curves.easeOutCubic.transform(p))!;
        canvas.drawLine(
          Offset(bx, cy),
          Offset(bx, cy + 52),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(bx, cy),
              Offset(bx, cy + 52),
              [Colors.white.withValues(alpha: env), c1.withValues(alpha: 0)],
            )
            ..strokeWidth = 3.0
            ..strokeCap = StrokeCap.round,
        );
        drawSpark(canvas, Offset(bx, cy), 4.5, c1, env, blur: detail.blurAllowed);
      } else if (t >= tb) {
        final age = (t - tb) / 0.36;
        if (age > 1.15) continue;
        final p = age.clamp(0.0, 1.0);
        if (p < 0.25) {
          _drawBloom(canvas, Offset(bx, by), rad * (0.45 + p * 2.0), Colors.white, c1, env * (1 - p / 0.25) * 0.85);
        }
        final rng = SceneRng('${code}_$idx');
        final spread = Curves.easeOutCubic.transform(p);
        final prevSpread = Curves.easeOutCubic.transform((p - 0.08).clamp(0.0, 1.0));
        final fade = (1 - math.pow(p, 1.8)).clamp(0.0, 1.0).toDouble();

        for (var i = 0; i < sparksPerShell; i++) {
          final jitter = 0.82 + rng.next() * 0.34;
          double dx, dy;
          if (isHeart) {
            final a = (i / sparksPerShell) * math.pi * 2;
            dx = (16 * math.pow(math.sin(a), 3)) / 16 * rad * jitter;
            dy = -(13 * math.cos(a) - 5 * math.cos(2 * a) - 2 * math.cos(3 * a) - math.cos(4 * a)) / 16 * rad * jitter;
          } else {
            final a = (i / sparksPerShell) * math.pi * 2 + (rng.next() - 0.5) * 0.08;
            final ring = i % 3 == 0 ? 0.58 : 1.0;
            dx = math.cos(a) * rad * ring * jitter;
            dy = math.sin(a) * rad * ring * jitter;
          }
          final pCur = Offset(bx + dx * spread, by + dy * spread + 54 * p * p);
          final pPrev = Offset(bx + dx * prevSpread, by + dy * prevSpread + 54 * math.pow((p - 0.08).clamp(0.0, 1.0), 2));
          canvas.drawLine(
            pPrev,
            pCur,
            PaintedPalette.stroke(i.isEven ? c1 : c2, 2.4 * (1 - p * 0.4), alpha: env * fade),
          );
        }
      }
    }
  }
}

// ===========================================================================
// 5. LỜI TỎ TÌNH NGỌT NGÀO — Love Envelope -> Diamond Ring -> Rose Heart Arch
// ===========================================================================
class RomanticConfessionScene extends PaintedGiftScene {
  const RomanticConfessionScene();

  @override
  String get code => 'totinh_langman';

  @override
  String get name => 'Lời Tỏ Tình Ngọt Ngào';

  @override
  int get durationMs => 7500;

  @override
  int get drawBudget => 54;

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

    // Act 1: Flying wax-sealed love envelope
    if (t < 0.30) {
      final p = (t / 0.20).clamp(0.0, 1.0);
      final fadeOut = t > 0.22 ? (1 - (t - 0.22) / 0.08).clamp(0.0, 1.0) : 1.0;
      final ey = ui.lerpDouble(h * 0.90, center.dy, Curves.easeOutBack.transform(p))!;
      final open = ((t - 0.12) / 0.12).clamp(0.0, 1.0);
      final ew = s * 0.34;
      final eh = ew * 0.64;
      canvas.save();
      canvas.translate(center.dx, ey);
      _drawBloom(canvas, Offset.zero, ew * 0.85, const Color(0xBBFF9ACC), const Color(0x38FF5A98), env * fadeOut);
      final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: ew, height: eh), const Radius.circular(10));
      canvas.drawRRect(body, Paint()..color = const Color(0xFFFFF5F8).withValues(alpha: env * fadeOut));
      canvas.drawRRect(body, PaintedPalette.stroke(const Color(0xFFFFD08A), 2.4, alpha: env * fadeOut));
      final flap = Path()
        ..moveTo(-ew / 2, -eh / 2)
        ..lineTo(0, ui.lerpDouble(eh * 0.12, -eh * 0.95, open)!)
        ..lineTo(ew / 2, -eh / 2)
        ..close();
      canvas.drawPath(flap, Paint()..color = const Color(0xFFFFE3EE).withValues(alpha: env * fadeOut));
      canvas.drawPath(
        _heartPath(Offset(0, ui.lerpDouble(eh * 0.08, -eh * 0.85, open)!), ew * 0.09),
        Paint()..color = const Color(0xFFFF3377).withValues(alpha: env * fadeOut),
      );
      canvas.restore();
    }

    // Act 2 & 3: Neon Rose Heart Arch + Faceted Diamond Solitaire Ring
    if (t >= 0.18) {
      final p = Curves.easeOutBack.transform(((t - 0.18) / 0.22).clamp(0.0, 1.0));
      final pulse = 1.0 + 0.04 * math.sin(t * 10);
      final archR = s * 0.27;
      _drawBloom(canvas, center, s * 0.44 * p, const Color(0xAAFF8CC6), const Color(0x32FF3C88), env);

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(p * pulse);
      canvas.drawPath(_heartPath(Offset.zero, archR), PaintedPalette.stroke(const Color(0xFFFF5CA8), 6.0, alpha: env * 0.92));
      canvas.drawPath(_heartPath(Offset.zero, archR * 0.88), PaintedPalette.stroke(const Color(0xFFFFE39C), 2.4, alpha: env * 0.92));

      // Ring of blooming roses around heart rim
      for (var k = 0; k < 12; k++) {
        final a = (k / 12) * math.pi * 2;
        final rx = (16 * math.pow(math.sin(a), 3)) / 16 * archR;
        final ry = -(13 * math.cos(a) - 5 * math.cos(2 * a) - 2 * math.cos(3 * a) - math.cos(4 * a)) / 16 * archR;
        canvas.drawCircle(Offset(rx, ry), 7.5, Paint()..color = (k.isEven ? const Color(0xFFFF2A7A) : const Color(0xFFFF7EB6)).withValues(alpha: env));
        canvas.drawCircle(Offset(rx - 2, ry - 2), 3.2, Paint()..color = const Color(0xFFFFD4E8).withValues(alpha: env));
      }

      // Gold ring band + faceted diamond solitaire
      canvas.save();
      canvas.translate(0, archR * 0.08);
      canvas.rotate(math.sin(t * 5.2) * 0.22);
      final bandR = archR * 0.30;
      canvas.drawCircle(Offset(0, bandR * 0.45), bandR, PaintedPalette.stroke(const Color(0xFFF6C667), 7.5, alpha: env));
      final dTop = Offset(0, -bandR * 0.85);
      _drawBloom(canvas, dTop, bandR * 1.4, Colors.white, const Color(0x779BEBFF), env);
      final diamond = Path()
        ..moveTo(dTop.dx - bandR * 0.62, dTop.dy - bandR * 0.40)
        ..lineTo(dTop.dx + bandR * 0.62, dTop.dy - bandR * 0.40)
        ..lineTo(dTop.dx + bandR * 0.92, dTop.dy)
        ..lineTo(dTop.dx, dTop.dy + bandR * 0.82)
        ..lineTo(dTop.dx - bandR * 0.92, dTop.dy)
        ..close();
      canvas.drawPath(
        diamond,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(dTop.dx - bandR, dTop.dy - bandR * 0.5),
            Offset(dTop.dx + bandR, dTop.dy + bandR),
            [
              Colors.white.withValues(alpha: env),
              const Color(0xFFC8F4FF).withValues(alpha: env),
              const Color(0xFFFFE3F5).withValues(alpha: env),
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
      canvas.drawPath(diamond, PaintedPalette.stroke(Colors.white, 1.6, alpha: env));
      _drawStar4(canvas, Offset(dTop.dx - bandR * 0.7, dTop.dy - bandR * 0.5), 11, t * 3, Paint()..color = Colors.white.withValues(alpha: env));
      canvas.restore();
      canvas.restore();
    }

    // Falling rose petals
    final rng = SceneRng(code);
    final petalCount = detail.scaled(18, 30, 42);
    final fallP = ((t - 0.16) * 1.15).clamp(0.0, 1.0);
    if (fallP > 0) {
      for (var i = 0; i < petalCount; i++) {
        final px0 = rng.next();
        final py0 = -0.1 - rng.next() * 0.5;
        final vx = (rng.next() - 0.5) * 0.14;
        final vy = 0.45 + rng.next() * 0.35;
        final rot = rng.next() * math.pi * 2;
        final ps = 4.5 + rng.next() * 5.5;
        final col = rng.next() > 0.5 ? const Color(0xFFFF4F9A) : const Color(0xFFFF99C8);
        final x = (((px0 + vx * fallP * 3 + math.sin(t * 5 + rot) * 0.04) % 1.0) + 1.0) % 1.0 * w;
        final y = ((py0 + vy * fallP * 2.1) % 1.25) * h;
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(rot + t * 4);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: ps * 0.9, height: ps * 1.7),
          Paint()..color = col.withValues(alpha: env * 0.9),
        );
        canvas.restore();
      }
    }
  }
}

// ===========================================================================
// 6. DẢI NGÂN HÀ VŨ TRỤ — Crystal Saturn, 3D dual rings, spiral nebula, meteors
// ===========================================================================
class CosmicGalaxyScene extends PaintedGiftScene {
  const CosmicGalaxyScene();

  @override
  String get code => 'vutru_nganha';

  @override
  String get name => 'Dải Ngân Hà Vũ Trụ';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 56;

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
    final entry = Curves.easeOutBack.transform((t / 0.20).clamp(0.0, 1.0));
    final center = Offset(w * 0.5, h * 0.47);
    const tilt = -0.34;
    final planetR = s * 0.165;

    // Translucent spiral nebula arms (feathered to 0 alpha at edges!)
    final nebulaSteps = detail.scaled(6, 10, 14);
    for (var arm = 0; arm < 3; arm++) {
      final baseCol = arm == 0
          ? const Color(0x55825AFF)
          : (arm == 1 ? const Color(0x4D3ED8FF) : const Color(0x4DFF64D0));
      for (var k = 0; k < nebulaSteps; k++) {
        final u = k / nebulaSteps;
        final a = u * 2.7 + t * 0.65 + (arm * math.pi * 2) / 3;
        final d = (planetR * 0.5 + u * s * 0.34) * entry;
        final pt = Offset(center.dx + math.cos(a) * d, center.dy + math.sin(a) * d * 0.68);
        _drawBloom(canvas, pt, s * 0.11 * (1 - u * 0.45), baseCol, const Color(0x104628A0), env);
      }
    }

    void drawSaturnRings(bool front) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(tilt);
      canvas.scale(entry);
      final startA = front ? 0.0 : math.pi;
      const rings = <(double, double, double, Color)>[
        (2.15, 0.64, 9.0, Color(0xD080ECFF)),
        (1.90, 0.56, 6.0, Color(0xE0FFA0EA)),
        (1.66, 0.48, 3.6, Color(0xEEFFEB9E)),
      ];
      for (final (rxM, ryM, sw, col) in rings) {
        final rect = Rect.fromCenter(center: Offset.zero, width: planetR * 2 * rxM, height: planetR * 2 * ryM);
        canvas.drawArc(rect, startA, math.pi, false, PaintedPalette.stroke(col, sw, alpha: env * col.a));
      }
      canvas.restore();
    }

    // Back half of 3D rings
    drawSaturnRings(false);

    // Crystal 3D-shaded planet sphere
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(entry);
    canvas.drawCircle(
      Offset.zero,
      planetR,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(-planetR * 0.36, -planetR * 0.40),
          planetR * 1.15,
          [
            const Color(0xFFE8FBFF).withValues(alpha: env),
            const Color(0xFF6BD8FF).withValues(alpha: env),
            const Color(0xFF6C4BFF).withValues(alpha: env),
            const Color(0xFF261059).withValues(alpha: env),
          ],
          const [0.0, 0.28, 0.65, 1.0],
        ),
    );
    canvas.drawCircle(Offset.zero, planetR, PaintedPalette.stroke(const Color(0xFFD2F8FF), 2.0, alpha: env * 0.85));
    canvas.restore();

    // Front half of 3D rings (occludes planet cleanly!)
    drawSaturnRings(true);

    // Orbiting moon
    final moonA = t * math.pi * 2.4;
    final moonPos = Offset(center.dx + math.cos(moonA) * s * 0.39 * entry, center.dy + math.sin(moonA) * s * 0.16 * entry);
    _drawBloom(canvas, moonPos, 22, Colors.white, const Color(0xAAFFE28A), env);
    canvas.drawCircle(moonPos, 6.5 * entry, Paint()..color = const Color(0xFFFFF9D6).withValues(alpha: env));

    // Swirling starfield
    final rng = SceneRng(code);
    final starCount = detail.scaled(24, 40, 56);
    for (var i = 0; i < starCount; i++) {
      final a = rng.next() * math.pi * 2 + t * 1.15;
      final d = (planetR * 0.85 + rng.next() * s * 0.36) * entry;
      final stSize = 2.0 + rng.next() * 4.5;
      final ph = rng.next() * math.pi * 2;
      final col = i % 3 == 0 ? const Color(0xFF9BE8FF) : (i % 3 == 1 ? const Color(0xFFFF9CF6) : const Color(0xFFFFF4C2));
      final tw = 0.55 + 0.45 * math.sin(t * 11 + ph);
      _drawStar4(
        canvas,
        Offset(center.dx + math.cos(a) * d, center.dy + math.sin(a) * d * 0.72),
        stSize * 1.6,
        a,
        Paint()..color = col.withValues(alpha: env * tw),
      );
    }

    // Diagonal shooting meteors
    for (var i = 0; i < 8; i++) {
      final t0 = 0.05 + i * 0.10;
      final p = (t - t0) / 0.22;
      if (p < 0 || p > 1) continue;
      final x0 = (0.30 + ((i * 19) % 65) / 100.0) * w;
      final y0 = (0.06 + ((i * 23) % 40) / 100.0) * h;
      final head = Offset(x0 - p * w * 0.58, y0 + p * h * 0.25);
      final tail = Offset(head.dx + 84, head.dy - 62);
      canvas.drawLine(
        head,
        tail,
        Paint()
          ..shader = ui.Gradient.linear(
            head,
            tail,
            [Colors.white.withValues(alpha: env), const Color(0x008CEBFF)],
          )
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round,
      );
      drawSpark(canvas, head, 4.0, const Color(0xFF8CEBFF), env * math.sin(p * math.pi), blur: detail.blurAllowed);
    }
  }
}
