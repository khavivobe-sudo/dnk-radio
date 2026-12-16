/// Ultra-lightweight Tier 1 & Tier 2 procedural 60 FPS gift scenes:
/// - `gift_raindrop`       (Giọt Mưa Đêm, 2.4 s)
/// - `gift_phin_coffee`    (Tách Cà Phê Phin, 2.6 s)
/// - `gift_dew_rose`       (Đóa Hồng Sương, 2.8 s)
/// - `gift_firefly_lamp`   (Đèn Đom Đóm, 3.0 s)
/// - `gift_music_box`      (Hộp Nhạc Ký Ức, 4.0 s)
/// - `gift_paper_crane`    (Bức Thư Tình Gấp Hạc, 4.2 s)
///
/// Performance architecture:
/// - ZERO `MaskFilter.blur` in per-frame `paint()`.
/// - ZERO offscreen `saveLayer` in `paint()`.
/// - All particles batched via ONE `SpriteBatch.flush()` GPU `drawRawAtlas` call.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

/// 1. Giọt Mưa Đêm (`gift_raindrop`, 2.4 s)
class RaindropNightScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(140);

  @override
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 2.4;
    final target = (ctx?.receiverOffset != null && ctx!.receiverOffset!.isFinite)
        ? Offset(ctx.receiverOffset!.dx.clamp(w * 0.15, w * 0.85), ctx.receiverOffset!.dy.clamp(h * 0.15, h * 0.72))
        : Offset(w * 0.50, h * 0.36);

    _batch.clear();
    softGlow(canvas, target, 96 * sc, 72 * sc, const Color(0xFF4CC6FF), 0.38);

    // Soft silver moonbeam cone illuminating the target seat
    canvas.drawPath(
      Path()
        ..moveTo(target.dx - 26 * sc, 0)
        ..lineTo(target.dx + 26 * sc, 0)
        ..lineTo(target.dx + 88 * sc, target.dy + 22 * sc)
        ..lineTo(target.dx - 88 * sc, target.dy + 22 * sc)
        ..close(),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(target.dx, 0),
          Offset(target.dx, target.dy + 22 * sc),
          const [Color(0x18D8F4FF), Color(0x2278D8FF), Color(0x0078D8FF)],
          const [0.0, 0.6, 1.0],
        ),
    );

    // Falling silver moonlight rain streaks
    final rainCount = GiftDensityGovernor.instance.scale(26);
    for (var i = 0; i < rainCount; i++) {
      final ph = (t * (1.7 + 0.6 * hash(i + 3)) + hash(i * 19)) % 1.0;
      final rx = w * (0.14 + 0.72 * hash(i * 11 + 7)) - ph * 18 * sc;
      final ry = h * (0.06 + ph * 0.64);
      final alpha = smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.78, 1.0, ph)) * 0.68;
      if (alpha <= 0.02) continue;
      streak(canvas, Offset(rx + 6 * sc, ry - 20 * sc), Offset(rx, ry), 1.4 * sc, const Color(0xFF9BE6FF), alpha);
    }

    // Hero crystal raindrop falling into target center & spawning crown splash droplets
    final dropPh = (sec / 0.85).clamp(0.0, 1.0);
    if (dropPh < 1.0) {
      final dy = lerp(target.dy - 140 * sc, target.dy, Curves.easeInQuad.transform(dropPh));
      _batch.addColor(target.dx, dy, 16 * sc, const Color(0xFF8BE2FF), 0.85, tile: VfxGlowSprites.tileOrb);
      _batch.addColor(target.dx, dy - 8 * sc, 8 * sc, const Color(0xFFFFFFFF), 0.95, tile: VfxGlowSprites.tileStar);
    } else if (sec < 1.65) {
      final sp = ((sec - 0.85) / 0.80).clamp(0.0, 1.0);
      for (var k = 0; k < 8; k++) {
        final a = -math.pi * (0.15 + 0.70 * k / 7.0);
        final sx = target.dx + math.cos(a) * (14 + sp * 42) * sc;
        final sy = target.dy + math.sin(a) * (24 * (1.0 - sp) + 12) * sc + sp * sp * 22 * sc;
        _batch.addColor(sx, sy, 5.2 * sc, const Color(0xFFC8F4FF), (1.0 - sp) * 0.90, tile: VfxGlowSprites.tileOrb);
      }
    }

    // Concentric moonlight ripples & bokeh droplets
    final rippleCount = GiftDensityGovernor.instance.scale(14);
    for (var i = 0; i < 4; i++) {
      final rp = ((sec - 0.55 - i * 0.32) / 1.1).clamp(0.0, 1.0);
      if (rp <= 0 || rp >= 1) continue;
      final rad = (12.0 + 76.0 * Curves.easeOutCubic.transform(rp)) * sc;
      _batch.addColor(target.dx, target.dy, rad, const Color(0xFF7ADFFF), (1.0 - rp) * 0.65, tile: VfxGlowSprites.tileRing);
    }
    for (var i = 0; i < rippleCount; i++) {
      final ang = hash(i + 41) * math.pi * 2;
      final dist = (18.0 + 62.0 * ((t * 1.4 + hash(i + 71)) % 1.0)) * sc;
      final bx = target.dx + math.cos(ang) * dist;
      final by = target.dy + math.sin(ang) * dist * 0.55;
      _batch.addColor(bx, by, (4.0 + 4.5 * hash(i + 9)) * sc, const Color(0xFFBAEFFF), 0.55, tile: VfxGlowSprites.tileStar);
    }
    _batch.flush(canvas);
  }
}

/// 2. Tách Cà Phê Phin (`gift_phin_coffee`, 2.6 s)
class PhinCoffeeScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(120);

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.44);
    _batch.clear();

    softGlow(canvas, c, 105 * sc, 95 * sc, const Color(0xFFFFAE52), 0.38);

    final pop = Curves.easeOutBack.transform((t / 0.25).clamp(0.0, 1.0));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(pop * sc, pop * sc);

    // Saucer & glass cup
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 44), width: 92, height: 18), pooledPaint()..color = const Color(0xFFD69A58));
    final cup = Path()
      ..moveTo(-30, -8)
      ..lineTo(30, -8)
      ..lineTo(22, 42)
      ..lineTo(-22, 42)
      ..close();
    canvas.drawPath(
      cup,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -8),
          const Offset(0, 42),
          const [Color(0xFF6B3618), Color(0xFF3E1C0A), Color(0xFFFFE4B5)],
          const [0.0, 0.68, 1.0],
        ),
    );
    // Golden stirring spoon & warm specular rim
    canvas.drawLine(const Offset(10, -2), const Offset(28, -32), pooledPaint()..strokeWidth = 2.6..color = const Color(0xFFFFD87A));
    canvas.drawPath(
      cup,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = const Color(0xFFFFDBA8),
    );
    // Phin aluminum filter
    final phin = Path()
      ..moveTo(-26, -34)
      ..lineTo(26, -34)
      ..lineTo(22, -12)
      ..lineTo(-22, -12)
      ..close();
    canvas.drawPath(
      phin,
      pooledPaint()
        ..shader = ui.Gradient.linear(const Offset(-26, -34), const Offset(26, -12), const [Color(0xFFEEF3FF), Color(0xFF9FB2CC)]),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-32, -39, 64, 6), const Radius.circular(3)),
      pooledPaint()..color = const Color(0xFFFFF4DC),
    );
    // Dripping coffee drop
    final drip = (t * 3.0) % 1.0;
    canvas.drawCircle(Offset(0, -10 + drip * 16), 3.0, pooledPaint()..color = const Color(0xFF8C4418));
    canvas.restore();

    // Rising aromatic steam curls + golden coffee sparkles
    final mistCount = GiftDensityGovernor.instance.scale(18);
    for (var i = 0; i < mistCount; i++) {
      final ph = (t * 0.95 + i / mistCount) % 1.0;
      final sx = c.dx + math.sin(ph * 6.2 + i) * 18 * sc + (hash(i + 5) - 0.5) * 16 * sc;
      final sy = c.dy - (40 + ph * 105) * sc;
      final a = smoothstep(0.0, 0.25, ph) * (1.0 - smoothstep(0.65, 1.0, ph)) * 0.42;
      _batch.addColor(sx, sy, (14 + 14 * ph) * sc, const Color(0xFFFFE5C2), a, tile: VfxGlowSprites.tileMist);
    }
    for (var i = 0; i < 12; i++) {
      final ang = t * 2.5 + i * 0.52;
      final r = (48 + 18 * math.sin(i * 1.7)) * sc;
      _batch.addColor(
        c.dx + math.cos(ang) * r,
        c.dy + math.sin(ang) * r * 0.55,
        7 * sc,
        const Color(0xFFFFD88A),
        0.72,
        tile: VfxGlowSprites.tileStar,
      );
    }
    _batch.flush(canvas);
  }
}

/// 3. Đóa Hồng Sương (`gift_dew_rose`, 2.8 s)
class DewRoseScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(160);

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.42);
    _batch.clear();

    softGlow(canvas, c, 110 * sc, 100 * sc, const Color(0xFFFF4D8D), 0.42);
    final bloom = Curves.easeOutBack.transform((t / 0.35).clamp(0.0, 1.0));

    // Layered blooming crimson rose petals
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(bloom * sc, bloom * sc);
    // Emerald rose leaves behind petals
    for (final ang in const [-2.3, 2.3]) {
      canvas.save();
      canvas.rotate(ang);
      canvas.drawOval(
        const Rect.fromLTWH(-10, -52, 20, 34),
        pooledPaint()..color = const Color(0xFF2E9A62),
      );
      canvas.restore();
    }
    for (var ring = 0; ring < 3; ring++) {
      final count = 7 - ring;
      final rad = (34.0 - ring * 9.0);
      final col = ring == 0
          ? const Color(0xFFD82464)
          : (ring == 1 ? const Color(0xFFFF4F8B) : const Color(0xFFFF9CC0));
      for (var i = 0; i < count; i++) {
        final a = i * (2 * math.pi / count) + ring * 0.4 + t * 0.35;
        canvas.save();
        canvas.rotate(a);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(0, -rad * 0.55), width: rad * 0.95, height: rad * 1.15),
          pooledPaint()..color = col,
        );
        canvas.restore();
      }
    }
    canvas.drawCircle(Offset.zero, 9, pooledPaint()..color = const Color(0xFFFFD6E6));
    canvas.drawCircle(const Offset(-14, -18), 3.4, pooledPaint()..color = const Color(0xFFFFFFFF));
    canvas.restore();

    // Swirling rose petals & dew sparkles via single drawRawAtlas
    final petalCount = GiftDensityGovernor.instance.scale(34);
    for (var i = 0; i < petalCount; i++) {
      final ph = (t * (0.7 + 0.5 * hash(i + 3)) + hash(i * 17)) % 1.0;
      final ang = hash(i + 13) * math.pi * 2 + ph * 3.8;
      final dist = (28 + ph * 115) * sc;
      final px = c.dx + math.cos(ang) * dist;
      final py = c.dy + math.sin(ang) * dist * 0.72 - ph * 24 * sc;
      final a = smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.75, 1.0, ph)) * 0.85;
      _batch.addColor(
        px,
        py,
        (7 + 5 * hash(i + 29)) * sc,
        i.isEven ? const Color(0xFFFF7AA8) : const Color(0xFFFFC2D9),
        a,
        tile: VfxGlowSprites.tilePetal,
        rotation: ang + ph * 2.0,
      );
      if (i % 3 == 0) {
        _batch.addColor(px + 6 * sc, py - 4 * sc, 5.5 * sc, const Color(0xFFD6F7FF), a * 0.85, tile: VfxGlowSprites.tileStar);
      }
    }
    _batch.flush(canvas);
  }
}

/// 4. Đèn Đom Đóm (`gift_firefly_lamp`, 3.0 s)
class FireflyLampScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(160);

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.43);
    _batch.clear();

    softGlow(canvas, c, 118 * sc, 118 * sc, const Color(0xFFC5FF66), 0.36);

    // Vintage glass jar lantern
    final sway = math.sin(t * math.pi * 2) * 0.04;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(sway);
    canvas.scale(sc, sc);
    final jar = RRect.fromRectAndRadius(const Rect.fromLTWH(-32, -40, 64, 82), const Radius.circular(18));
    canvas.drawRRect(
      jar,
      pooledPaint()
        ..shader = ui.Gradient.radial(Offset.zero, 44, const [Color(0xAA3A5834), Color(0x881A2C22)]),
    );
    canvas.drawRRect(
      jar,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..color = const Color(0xFFFFDE88),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-26, -50, 52, 12), const Radius.circular(5)),
      pooledPaint()..color = const Color(0xFFE4AF4C),
    );
    canvas.restore();

    // Orbiting + rising luminous fireflies
    final flyCount = GiftDensityGovernor.instance.scale(48);
    for (var i = 0; i < flyCount; i++) {
      final ph = (t * (0.65 + 0.55 * hash(i + 11)) + hash(i * 23)) % 1.0;
      final ang = hash(i + 7) * math.pi * 2 + t * (2.6 + hash(i + 19) * 2.0);
      final rad = (12 + 88 * ph) * sc;
      final fx = c.dx + math.cos(ang) * rad;
      final fy = c.dy + math.sin(ang) * rad * 0.55 - ph * 68 * sc;
      final pulse = 0.55 + 0.45 * math.sin(t * 16 + i * 2.1);
      final a = smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.76, 1.0, ph)) * pulse;
      _batch.addColor(
        fx,
        fy,
        (5.5 + 5.5 * hash(i + 37)) * sc,
        i % 3 == 0 ? const Color(0xFFFFE67A) : const Color(0xFFB6FF6E),
        a,
        tile: VfxGlowSprites.tileOrb,
      );
    }
    _batch.flush(canvas);
  }
}

/// 5. Hộp Nhạc Ký Ức (`gift_music_box`, 4.0 s)
class MusicBoxScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(160);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.46);
    _batch.clear();

    softGlow(canvas, c, 124 * sc, 105 * sc, const Color(0xFFFFBD6B), 0.38);

    final openT = Curves.easeOutBack.transform((t / 0.25).clamp(0.0, 1.0));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(sc, sc);
    // Mahogany & brass box base
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-48, 4, 96, 42), const Radius.circular(8)),
      pooledPaint()
        ..shader = ui.Gradient.linear(const Offset(-48, 4), const Offset(48, 46), const [Color(0xFF9E5232), Color(0xFF5A2A1A)]),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-48, 4, 96, 42), const Radius.circular(8)),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = const Color(0xFFFFD67C),
    );
    // Open tilted lid
    canvas.save();
    canvas.translate(0, 4);
    canvas.scale(1.0, 0.35 + 0.65 * openT);
    final lid = Path()
      ..moveTo(-48, 0)
      ..lineTo(-36, -42)
      ..lineTo(48, -48)
      ..lineTo(48, 0)
      ..close();
    canvas.drawPath(lid, pooledPaint()..color = const Color(0xFF703622));
    canvas.drawPath(
      lid,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xFFFFD67C),
    );
    canvas.restore();

    // Rotating golden clockwork gear halo & ballerina silhouette inside
    final spinW = (math.cos(t * 10.0).abs() * 0.6 + 0.4);
    canvas.drawCircle(
      const Offset(0, -14),
      26,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0x99FFE082),
    );
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, -14), width: 22 * spinW, height: 34), pooledPaint()..color = const Color(0xFFFFEFA8));
    canvas.drawCircle(const Offset(0, -34), 6.5, pooledPaint()..color = const Color(0xFFFFF8DC));
    canvas.restore();

    // Floating musical notes + golden stardust
    final count = GiftDensityGovernor.instance.scale(30);
    for (var i = 0; i < count; i++) {
      final ph = (t * 0.85 + hash(i * 13)) % 1.0;
      final mx = c.dx + math.sin(ph * 5.0 + i * 1.4) * 58 * sc + (hash(i + 21) - 0.5) * 40 * sc;
      final my = c.dy - (20 + ph * 145) * sc;
      final a = smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.75, 1.0, ph));
      if (i % 4 == 0) {
        final np = pooledPaint()..color = withA(const Color(0xFFFFE79B), a * 0.92);
        canvas.drawCircle(Offset(mx, my), 4.2 * sc, np);
        canvas.drawLine(
          Offset(mx + 3.2 * sc, my),
          Offset(mx + 3.2 * sc, my - 13 * sc),
          np..strokeWidth = 1.8 * sc,
        );
      }
      _batch.addColor(mx, my, (5.5 + 4 * hash(i + 9)) * sc, const Color(0xFFFFD885), a * 0.8, tile: VfxGlowSprites.tileStar);
    }

    if (ctx != null) {
      final textAlpha = smoothstep(0.18, 0.32, t) * (1.0 - smoothstep(0.76, 0.96, t));
      if (textAlpha > 0.02) {
        final sName = ctx.shortSender(10);
        final rName = ctx.shortReceiver(10);
        final aStep = (textAlpha * 8).round().clamp(1, 8);
        final quantA = aStep / 8.0;
        final key = '$sName|$rName|${w.round()}|$aStep';
        if (_paraKey != key) {
          _paraKey = key;
          _para = buildVfxParagraph(
            '$sName ♪ $rName',
            maxWidth: w * 0.72,
            fontSize: 13.0 * sc,
            color: withA(const Color(0xFFFFF4DA), quantA),
            shadowColor: withA(const Color(0xCC241028), quantA),
            glowColor: withA(const Color(0xAAFFD078), quantA),
          );
        }
        if (_para != null) {
          final ty = c.dy + 64 * sc;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.68, height: _para!.height + 10 * sc),
              Radius.circular(14 * sc),
            ),
            pooledPaint()..color = withA(const Color(0xAA1C1226), textAlpha),
          );
          canvas.drawParagraph(_para!, Offset(w * 0.14, ty));
        }
      }
    }
    _batch.flush(canvas);
  }
}

/// 6. Bức Thư Tình Gấp Hạc (`gift_paper_crane`, 4.2 s)
class PaperCraneScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(160);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    _batch.clear();

    // Crane flies along luminous cubic Bezier across the stage
    final p0 = Offset(w * 0.16, h * 0.56);
    final p1 = Offset(w * 0.42, h * 0.26);
    final p2 = Offset(w * 0.66, h * 0.52);
    final p3 = Offset(w * 0.84, h * 0.28);
    final u = 1.0 - t;
    final pos = p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t);

    softGlow(canvas, pos, 95 * sc, 75 * sc, const Color(0xFFFF9FD0), 0.45);

    // Origami crane wings flapping smoothly
    final flap = math.sin(t * 22.0) * 14.0;
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(-0.22 + math.cos(t * 6.0) * 0.08);
    canvas.scale(sc, sc);
    final body = Path()
      ..moveTo(-26, 6)
      ..lineTo(0, -10)
      ..lineTo(28, 2)
      ..lineTo(0, 18)
      ..close();
    canvas.drawPath(body, pooledPaint()..color = const Color(0xFFFFD9EC));
    final wingTop = Path()
      ..moveTo(-8, -4)
      ..lineTo(-22, -32 + flap)
      ..lineTo(14, -4)
      ..close();
    canvas.drawPath(wingTop, pooledPaint()..color = const Color(0xFFFFA6D2));
    final wingBack = Path()
      ..moveTo(-4, 4)
      ..lineTo(-14, 28 - flap * 0.6)
      ..lineTo(14, 6)
      ..close();
    canvas.drawPath(wingBack, pooledPaint()..color = const Color(0xFFFFEDF6));
    // Crane neck & beak
    final head = Path()
      ..moveTo(18, 2)
      ..lineTo(36, -22)
      ..lineTo(44, -17)
      ..lineTo(24, 8)
      ..close();
    canvas.drawPath(head, pooledPaint()..color = const Color(0xFFFFE7A8));
    // Wax-sealed tiny love letter carried beneath the crane
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-12, 18, 24, 15), const Radius.circular(3)),
      pooledPaint()..color = const Color(0xFFFFF6EA),
    );
    canvas.drawCircle(const Offset(0, 25), 3.4, pooledPaint()..color = const Color(0xFFE03468));
    canvas.restore();

    // Glowing trailing sakura petals & starlight ribbon behind the crane
    final trailCount = GiftDensityGovernor.instance.scale(48);
    for (var i = 0; i < trailCount; i++) {
      final lag = (t - i * 0.008).clamp(0.0, 1.0);
      final lu = 1.0 - lag;
      final lp = p0 * (lu * lu * lu) + p1 * (3 * lu * lu * lag) + p2 * (3 * lu * lag * lag) + p3 * (lag * lag * lag);
      final jitterX = (hash(i + 7) - 0.5) * 34 * sc;
      final jitterY = (hash(i + 19) - 0.5) * 34 * sc + i * 0.6 * sc;
      final a = (1.0 - i / trailCount) * 0.85;
      _batch.addColor(
        lp.dx + jitterX,
        lp.dy + jitterY,
        (6 + 4 * hash(i + 3)) * sc,
        i.isEven ? const Color(0xFFFF9ECB) : const Color(0xFFFFE59A),
        a,
        tile: i % 3 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tilePetal,
        rotation: i * 0.5 + t * 3.0,
      );
    }

    if (ctx != null) {
      final textAlpha = smoothstep(0.22, 0.38, t) * (1.0 - smoothstep(0.78, 0.96, t));
      if (textAlpha > 0.02) {
        final sName = ctx.shortSender(10);
        final rName = ctx.shortReceiver(10);
        final aStep = (textAlpha * 8).round().clamp(1, 8);
        final quantA = aStep / 8.0;
        final key = '$sName|$rName|${w.round()}|$aStep';
        if (_paraKey != key) {
          _paraKey = key;
          _para = buildVfxParagraph(
            'Thư tình $sName → $rName 💌',
            maxWidth: w * 0.76,
            fontSize: 13.0 * sc,
            color: withA(const Color(0xFFFFF4EC), quantA),
            shadowColor: withA(const Color(0xCC241028), quantA),
            glowColor: withA(const Color(0xAAFF9ECD), quantA),
          );
        }
        if (_para != null) {
          final ty = h * 0.62;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.72, height: _para!.height + 10 * sc),
              Radius.circular(14 * sc),
            ),
            pooledPaint()..color = withA(const Color(0xAA241228), textAlpha),
          );
          canvas.drawParagraph(_para!, Offset(w * 0.12, ty));
        }
      }
    }
    _batch.flush(canvas);
  }
}
