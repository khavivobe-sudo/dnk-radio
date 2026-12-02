import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../gift_safe_zone.dart';
import 'painted_gift_scene.dart';

/// DNK Radio v6.3 — Four Lightweight Small-Tier Transparent Vector Scenes
/// (`hoahong`, `timbay`, `bongbay_tinhyeu`, `hopnhan_nho`), framed strictly
/// inside [LivestreamSafeZone] with zero opaque backdrop.
abstract final class YyevaSmallGiftScenes {
  static const List<PaintedGiftScene> all = <PaintedGiftScene>[
    RedRoseSmallScene(),
    HeartClusterSmallScene(),
    LoveBalloonsSmallScene(),
    RingBoxSmallScene(),
  ];

  static final Map<String, PaintedGiftScene> byCode = <String, PaintedGiftScene>{
    for (final s in all) s.code: s,
  };
}

Path _smallHeart(Offset c, double s) {
  return Path()
    ..moveTo(c.dx, c.dy + s * 0.85)
    ..cubicTo(c.dx - s * 1.35, c.dy + s * 0.12, c.dx - s * 1.15, c.dy - s * 0.92, c.dx, c.dy - s * 0.28)
    ..cubicTo(c.dx + s * 1.15, c.dy - s * 0.92, c.dx + s * 1.35, c.dy + s * 0.12, c.dx, c.dy + s * 0.85)
    ..close();
}

void _smallBloom(Canvas canvas, Offset c, double r, Color inner, Color outer, double alpha) {
  if (alpha <= 0.01 || r <= 0.5) return;
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = ui.Gradient.radial(
        c,
        r,
        [inner.withValues(alpha: (inner.a * alpha).clamp(0.0, 1.0)), outer.withValues(alpha: (outer.a * alpha).clamp(0.0, 1.0)), outer.withValues(alpha: 0)],
        const [0.0, 0.45, 1.0],
      ),
  );
}

// 1. Bông Hồng Đỏ (1 💎 · 3.0s)
class RedRoseSmallScene extends PaintedGiftScene {
  const RedRoseSmallScene();

  @override
  String get code => 'hoahong';
  @override
  String get name => 'Bông Hồng Đỏ';
  @override
  int get durationMs => 3000;
  @override
  int get drawBudget => 28;
  @override
  bool get transparentBackdrop => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final sz = LivestreamSafeZone.rectFor(size);
    final c = sz.center;
    final u = sz.shortestSide / 260.0;
    final e = Curves.easeOutBack.transform((t / 0.25).clamp(0.0, 1.0));

    _smallBloom(canvas, c, 90 * u * e, const Color(0xAAFF6EA4), const Color(0x30FF2868), env);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(math.sin(t * 5) * 0.08);
    canvas.scale(e);
    canvas.drawPath(
      Path()
        ..moveTo(0, 8 * u)
        ..quadraticBezierTo(10 * u, 48 * u, -4 * u, 82 * u),
      PaintedPalette.stroke(const Color(0xFF38C172), 5.5 * u, alpha: env),
    );
    canvas.drawOval(Rect.fromCenter(center: Offset(-22 * u, 46 * u), width: 34 * u, height: 15 * u), Paint()..color = const Color(0xFF52DE89).withValues(alpha: env));
    canvas.drawOval(Rect.fromCenter(center: Offset(22 * u, 54 * u), width: 32 * u, height: 14 * u), Paint()..color = const Color(0xFF52DE89).withValues(alpha: env));
    for (var ring = 2; ring >= 0; ring--) {
      final cnt = ring == 2 ? 7 : (ring == 1 ? 5 : 4);
      final rad = (ring == 2 ? 32.0 : (ring == 1 ? 22.0 : 12.0)) * u;
      final col = ring == 2 ? const Color(0xFFC81D4E) : (ring == 1 ? const Color(0xFFFF3874) : const Color(0xFFFF85B3));
      for (var i = 0; i < cnt; i++) {
        final a = (i / cnt) * math.pi * 2 + ring * 0.4 + t * 0.4;
        canvas.drawCircle(Offset(math.cos(a) * rad * 0.55, -18 * u + math.sin(a) * rad * 0.48), rad * 0.55, Paint()..color = col.withValues(alpha: env));
      }
    }
    canvas.restore();
  }
}

// 2. Chùm Tim Bay (10 💎 · 3.5s)
class HeartClusterSmallScene extends PaintedGiftScene {
  const HeartClusterSmallScene();

  @override
  String get code => 'timbay';
  @override
  String get name => 'Chùm Tim Bay';
  @override
  int get durationMs => 3500;
  @override
  int get drawBudget => 28;
  @override
  bool get transparentBackdrop => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final sz = LivestreamSafeZone.rectFor(size);
    final c = sz.center;
    final u = sz.shortestSide / 260.0;
    final e = Curves.easeOutBack.transform((t / 0.22).clamp(0.0, 1.0));
    final beat = 1.0 + 0.14 * math.sin(t * 14);

    _smallBloom(canvas, c, 96 * u * e, const Color(0xBBFF82C4), const Color(0x30FF3282), env);
    canvas.drawPath(_smallHeart(c + Offset(-12 * u, 6 * u), 48 * u * e * beat), Paint()..color = const Color(0xFFFF4D94).withValues(alpha: env));
    canvas.drawPath(_smallHeart(c + Offset(28 * u, -16 * u), 30 * u * e * beat), Paint()..color = const Color(0xFFFF94C8).withValues(alpha: env));
    final rng = SceneRng(code);
    for (var i = 0; i < 12; i++) {
      final p = (t * (1.2 + rng.next() * 0.7) + rng.next()) % 1.0;
      final x = c.dx + (rng.next() - 0.5) * sz.width * 0.65;
      final y = ui.lerpDouble(sz.bottom - 14, sz.top + 14, p)!;
      canvas.drawPath(
        _smallHeart(Offset(x, y), (6 + (i % 3) * 3) * u),
        Paint()..color = (i.isEven ? const Color(0xFFFF66B2) : const Color(0xFFFFE082)).withValues(alpha: env * math.sin(p * math.pi)),
      );
    }
  }
}

// 3. Bóng Bay Tình Yêu (29 💎 · 4.0s)
class LoveBalloonsSmallScene extends PaintedGiftScene {
  const LoveBalloonsSmallScene();

  @override
  String get code => 'bongbay_tinhyeu';
  @override
  String get name => 'Bóng Bay Tình Yêu';
  @override
  int get durationMs => 4000;
  @override
  int get drawBudget => 24;
  @override
  bool get transparentBackdrop => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final sz = LivestreamSafeZone.rectFor(size);
    final c = sz.center;
    final u = sz.shortestSide / 260.0;
    final rise = Curves.easeOutBack.transform((t / 0.25).clamp(0.0, 1.0));
    const defs = <(double, double, double, Color)>[
      (-40, -18, 32, Color(0xFFFF5C9E)),
      (38, -12, 30, Color(0xFF6CE4FF)),
      (0, -38, 38, Color(0xFFFFD166)),
    ];
    for (final (dx, dy, rad, col) in defs) {
      final bx = c.dx + dx * u + math.sin(t * 4 + dx) * 6 * u;
      final by = c.dy + ui.lerpDouble(86 * u, dy * u, rise)!;
      canvas.drawLine(Offset(bx, by + rad * 1.1 * u), Offset(c.dx, c.dy + 82 * u), PaintedPalette.stroke(const Color(0xFFFFF4D2), 1.6, alpha: env * 0.85));
      canvas.drawOval(Rect.fromCenter(center: Offset(bx, by), width: rad * 1.8 * u, height: rad * 2.2 * u), Paint()..color = col.withValues(alpha: env * 0.92));
      canvas.drawOval(Rect.fromCenter(center: Offset(bx, by), width: rad * 1.8 * u, height: rad * 2.2 * u), PaintedPalette.stroke(Colors.white, 1.4, alpha: env * 0.8));
    }
    canvas.drawPath(_smallHeart(Offset(c.dx, c.dy + 80 * u), 12 * u), Paint()..color = const Color(0xFFFF4D94).withValues(alpha: env));
  }
}

// 4. Hộp Nhẫn Lấp Lánh (99 💎 · 4.5s)
class RingBoxSmallScene extends PaintedGiftScene {
  const RingBoxSmallScene();

  @override
  String get code => 'hopnhan_nho';
  @override
  String get name => 'Hộp Nhẫn Lấp Lánh';
  @override
  int get durationMs => 4500;
  @override
  int get drawBudget => 28;
  @override
  bool get transparentBackdrop => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.01) return;
    final sz = LivestreamSafeZone.rectFor(size);
    final c = sz.center;
    final u = sz.shortestSide / 260.0;
    final e = Curves.easeOutBack.transform((t / 0.22).clamp(0.0, 1.0));
    final open = Curves.easeOutBack.transform(((t - 0.16) / 0.24).clamp(0.0, 1.0));

    _smallBloom(canvas, c, 108 * u * e, const Color(0xBBAFF0FF), const Color(0x38FF70B8), env);
    canvas.save();
    canvas.translate(c.dx, c.dy + 16 * u);
    canvas.scale(e);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-52 * u, 6 * u, 104 * u, 46 * u), Radius.circular(10 * u)), Paint()..color = const Color(0xFF521442).withValues(alpha: env));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-52 * u, 6 * u, 104 * u, 46 * u), Radius.circular(10 * u)), PaintedPalette.stroke(const Color(0xFFFFD978), 2.0, alpha: env));
    final ry = ui.lerpDouble(14 * u, -28 * u, open)!;
    canvas.drawCircle(Offset(0, ry + 12 * u), 20 * u, PaintedPalette.stroke(const Color(0xFFFFD970), 5.5 * u, alpha: env));
    final gem = Path()
      ..moveTo(-14 * u, ry - 20 * u)
      ..lineTo(14 * u, ry - 20 * u)
      ..lineTo(22 * u, ry - 9 * u)
      ..lineTo(0, ry + 8 * u)
      ..lineTo(-22 * u, ry - 9 * u)
      ..close();
    canvas.drawPath(gem, Paint()..color = const Color(0xFFC8F6FF).withValues(alpha: env));
    canvas.drawPath(gem, PaintedPalette.stroke(Colors.white, 1.6, alpha: env));
    canvas.restore();
  }
}
