/// Tier 1 & Tier 2 60 FPS UE5/Octane 3D Hero Gift Scenes:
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
/// - Real UE5/Octane 3D liquid-gold & crystal plates lazy-loaded via `PlateCache.ensure`
///   with additive/screen blending, 3D Matrix4 tilt, god-rays & specular sheen sweep.
/// - All particles batched via ONE `SpriteBatch.flush()` GPU `drawRawAtlas` call.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'plates.dart';
import 'vfx_common.dart';

/// Shared helper to draw a frosted gold-bordered personalization pill without
/// allocating per-frame blur shaders.
void _drawCalligraphyPill(
  Canvas canvas,
  double w,
  double y,
  double sc,
  ui.Paragraph para,
  double alpha, {
  Color bg = const Color(0xAA1C1226),
  Color rim = const Color(0xCCFFD882),
}) {
  final pillW = math.min(w * 0.84, para.maxIntrinsicWidth + 28 * sc);
  final rect = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: Offset(w * 0.5, y + para.height * 0.5),
      width: math.max(pillW, w * 0.44),
      height: para.height + 12 * sc,
    ),
    Radius.circular(16 * sc),
  );
  canvas.drawRRect(rect, pooledPaint()..color = withA(bg, alpha));
  canvas.drawRRect(
    rect,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * sc
      ..color = withA(rim, alpha * 0.65),
  );
  canvas.drawParagraph(para, Offset((w - para.width) * 0.5, y));
}

/// 1. Giọt Mưa Đêm (`gift_raindrop`, 2.4 s)
class RaindropNightScene extends VfxScene {
  RaindropNightScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_raindrop'));
  }

  final SpriteBatch _batch = SpriteBatch(160);

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 2.4;
    final target = (ctx?.receiverOffset != null && ctx!.receiverOffset!.isFinite)
        ? Offset(
            ctx.receiverOffset!.dx.clamp(w * 0.18, w * 0.82),
            ctx.receiverOffset!.dy.clamp(h * 0.18, h * 0.68),
          )
        : Offset(w * 0.50, h * 0.37);

    _batch.clear();

    // Soft silver moonbeam cone illuminating the crystal raindrop pedestal
    canvas.drawPath(
      Path()
        ..moveTo(target.dx - 28 * sc, 0)
        ..lineTo(target.dx + 28 * sc, 0)
        ..lineTo(target.dx + 104 * sc, target.dy + 34 * sc)
        ..lineTo(target.dx - 104 * sc, target.dy + 34 * sc)
        ..close(),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(target.dx, 0),
          Offset(target.dx, target.dy + 34 * sc),
          const [Color(0x1EE4F8FF), Color(0x287CE2FF), Color(0x007CE2FF)],
          const [0.0, 0.58, 1.0],
        ),
    );

    // Falling silver-gold moonlight rain streaks
    final rainCount = GiftDensityGovernor.instance.scale(28);
    for (var i = 0; i < rainCount; i++) {
      final ph = (t * (1.7 + 0.6 * hash(i + 3)) + hash(i * 19)) % 1.0;
      final rx = w * (0.12 + 0.76 * hash(i * 11 + 7)) - ph * 18 * sc;
      final ry = h * (0.05 + ph * 0.66);
      final alpha =
          smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.78, 1.0, ph)) * 0.65;
      if (alpha <= 0.02) continue;
      streak(
        canvas,
        Offset(rx + 6 * sc, ry - 22 * sc),
        Offset(rx, ry),
        1.4 * sc,
        i % 4 == 0 ? const Color(0xFFFFDF8E) : const Color(0xFF9CE8FF),
        alpha,
      );
    }

    // 3D Crystal Raindrop + Liquid-Gold Ripple Pedestal Hero Asset
    final dropEntry = Curves.easeOutCubic.transform((sec / 0.72).clamp(0.0, 1.0));
    final heroCenter = Offset(target.dx, lerp(target.dy - 68 * sc, target.dy, dropEntry));
    final fadeOut = 1.0 - smoothstep(0.82, 1.0, t);
    drawHero3dPlate(
      canvas,
      giftId: 'gift_raindrop',
      center: heroCenter,
      diameter: 224 * sc,
      t: t,
      revealT: (sec / 0.55).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFF66E2FF),
      secondaryGlow: const Color(0xFFFFD878),
      floatAmplitude: 5.5 * sc,
      tiltPitch: 0.08,
      tiltYaw: 0.12,
      sheenPhase: (t * 1.45) % 1.0,
      shockwaveProgress: ((sec - 0.50) / 1.35).clamp(0.0, 1.0),
    );

    // Crown splash droplets & luminous stardust rings radiating on impact
    final splashCount = GiftDensityGovernor.instance.scale(20);
    for (var i = 0; i < splashCount; i++) {
      final ph = ((t * 1.45 + hash(i + 41)) % 1.0);
      final ang = hash(i + 17) * math.pi * 2 + t * 1.4;
      final dist = (26.0 + 92.0 * ph) * sc;
      final bx = heroCenter.dx + math.cos(ang) * dist;
      final by = heroCenter.dy + math.sin(ang) * dist * 0.52 - ph * 18 * sc;
      final a = smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.68, 1.0, ph)) * fadeOut;
      _batch.addColor(
        bx,
        by,
        (4.5 + 4.5 * hash(i + 9)) * sc,
        i.isEven ? const Color(0xFFAAEFFF) : const Color(0xFFFFDF8E),
        a * 0.85,
        tile: i % 3 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileOrb,
      );
    }

    _batch.flush(canvas);
  }
}

/// 2. Tách Cà Phê Phin (`gift_phin_coffee`, 2.6 s)
class PhinCoffeeScene extends VfxScene {
  PhinCoffeeScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_phin_coffee'));
  }

  final SpriteBatch _batch = SpriteBatch(140);

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.43);
    final sec = t * 2.6;
    final fadeOut = 1.0 - smoothstep(0.84, 1.0, t);
    _batch.clear();

    // Real UE5/Octane 3D Crystal & Liquid-Gold Phin Coffee Hero
    drawHero3dPlate(
      canvas,
      giftId: 'gift_phin_coffee',
      center: c,
      diameter: 232 * sc,
      t: t,
      revealT: (sec / 0.55).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFFFFB454),
      secondaryGlow: const Color(0xFF7CE8FF),
      floatAmplitude: 5.0 * sc,
      tiltPitch: 0.08,
      tiltYaw: 0.11,
      sheenPhase: (t * 1.4) % 1.0,
      shockwaveProgress: ((sec - 0.35) / 1.4).clamp(0.0, 1.0),
    );

    // Rising aromatic golden steam curls + swirling espresso stardust
    final mistCount = GiftDensityGovernor.instance.scale(20);
    for (var i = 0; i < mistCount; i++) {
      final ph = (t * 0.95 + i / mistCount) % 1.0;
      final sx =
          c.dx + math.sin(ph * 6.2 + i) * 24 * sc + (hash(i + 5) - 0.5) * 20 * sc;
      final sy = c.dy - (38 + ph * 116) * sc;
      final a =
          smoothstep(0.0, 0.25, ph) * (1.0 - smoothstep(0.65, 1.0, ph)) * 0.42 * fadeOut;
      _batch.addColor(
        sx,
        sy,
        (14 + 16 * ph) * sc,
        i % 3 == 0 ? const Color(0xFF96ECFF) : const Color(0xFFFFE5C2),
        a,
        tile: VfxGlowSprites.tileMist,
      );
    }
    final sparkCount = GiftDensityGovernor.instance.scale(18);
    for (var i = 0; i < sparkCount; i++) {
      final ph = (t * 1.2 + hash(i + 13)) % 1.0;
      final ang = t * 2.6 + i * (math.pi * 2 / sparkCount);
      final r = (48 + 38 * ph) * sc;
      final a = smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.75, 1.0, ph)) * fadeOut;
      _batch.addColor(
        c.dx + math.cos(ang) * r,
        c.dy + math.sin(ang) * r * 0.46 - ph * 22 * sc,
        (5.5 + 3.5 * hash(i + 29)) * sc,
        i.isEven ? const Color(0xFFFFD88A) : const Color(0xFF8BEFFF),
        a * 0.85,
        tile: VfxGlowSprites.tileStar,
        rotation: ang,
      );
    }
    _batch.flush(canvas);
  }
}

/// 3. Đóa Hồng Sương (`gift_dew_rose`, 2.8 s)
class DewRoseScene extends VfxScene {
  DewRoseScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_dew_rose'));
  }

  final SpriteBatch _batch = SpriteBatch(180);

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.42);
    final sec = t * 2.8;
    final fadeOut = 1.0 - smoothstep(0.84, 1.0, t);
    _batch.clear();

    // Real UE5/Octane 3D Crystal & Liquid-Gold Dew Rose Hero
    drawHero3dPlate(
      canvas,
      giftId: 'gift_dew_rose',
      center: c,
      diameter: 242 * sc,
      t: t,
      revealT: (sec / 0.58).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFFFF6CA8),
      secondaryGlow: const Color(0xFFFFDC88),
      floatAmplitude: 6.0 * sc,
      tiltPitch: 0.10,
      tiltYaw: 0.14,
      sheenPhase: (t * 1.4) % 1.0,
      shockwaveProgress: ((sec - 0.35) / 1.5).clamp(0.0, 1.0),
    );

    // Swirling rose petals & diamond dew sparkles via single drawRawAtlas
    final petalCount = GiftDensityGovernor.instance.scale(38);
    for (var i = 0; i < petalCount; i++) {
      final ph = (t * (0.7 + 0.5 * hash(i + 3)) + hash(i * 17)) % 1.0;
      final ang = hash(i + 13) * math.pi * 2 + ph * 3.8;
      final dist = (34 + ph * 124) * sc;
      final px = c.dx + math.cos(ang) * dist;
      final py = c.dy + math.sin(ang) * dist * 0.72 - ph * 26 * sc;
      final a =
          smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.75, 1.0, ph)) * 0.88 * fadeOut;
      _batch.addColor(
        px,
        py,
        (7 + 5 * hash(i + 29)) * sc,
        i.isEven ? const Color(0xFFFF88B8) : const Color(0xFFFFD88E),
        a,
        tile: VfxGlowSprites.tilePetal,
        rotation: ang + ph * 2.0,
      );
      if (i % 3 == 0) {
        _batch.addColor(
          px + 6 * sc,
          py - 4 * sc,
          6.0 * sc,
          const Color(0xFF9EEFFF),
          a * 0.90,
          tile: VfxGlowSprites.tileStar,
        );
      }
    }
    _batch.flush(canvas);
  }
}

/// 4. Đèn Đom Đóm (`gift_firefly_lamp`, 3.0 s)
class FireflyLampScene extends VfxScene {
  FireflyLampScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_firefly_lamp'));
  }

  final SpriteBatch _batch = SpriteBatch(180);

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.42);
    final sec = t * 3.0;
    final fadeOut = 1.0 - smoothstep(0.84, 1.0, t);
    _batch.clear();

    // Real UE5/Octane 3D Crystal & Liquid-Gold Firefly Lantern Hero
    final sway = math.sin(t * math.pi * 2) * 0.045;
    drawHero3dPlate(
      canvas,
      giftId: 'gift_firefly_lamp',
      center: c,
      diameter: 242 * sc,
      t: t,
      revealT: (sec / 0.58).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFFD2FF72),
      secondaryGlow: const Color(0xFF72EEFF),
      floatAmplitude: 6.5 * sc,
      tiltPitch: 0.07,
      tiltYaw: 0.12,
      roll: sway,
      sheenPhase: (t * 1.35) % 1.0,
      shockwaveProgress: ((sec - 0.35) / 1.5).clamp(0.0, 1.0),
    );

    // Orbiting + rising luminous fireflies & crystal stardust
    final flyCount = GiftDensityGovernor.instance.scale(54);
    for (var i = 0; i < flyCount; i++) {
      final ph = (t * (0.65 + 0.55 * hash(i + 11)) + hash(i * 23)) % 1.0;
      final ang = hash(i + 7) * math.pi * 2 + t * (2.6 + hash(i + 19) * 2.0);
      final rad = (24 + 98 * ph) * sc;
      final fx = c.dx + math.cos(ang) * rad;
      final fy = c.dy + math.sin(ang) * rad * 0.55 - ph * 72 * sc;
      final pulse = 0.55 + 0.45 * math.sin(t * 16 + i * 2.1);
      final a =
          smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.76, 1.0, ph)) * pulse * fadeOut;
      _batch.addColor(
        fx,
        fy,
        (5.5 + 5.5 * hash(i + 37)) * sc,
        i % 3 == 0
            ? const Color(0xFFFFE67A)
            : (i.isEven ? const Color(0xFFB6FF6E) : const Color(0xFF7CEEFF)),
        a,
        tile: i % 4 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileOrb,
      );
    }
    _batch.flush(canvas);
  }
}

/// 5. Hộp Nhạc Ký Ức (`gift_music_box`, 4.0 s)
class MusicBoxScene extends VfxScene {
  MusicBoxScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_music_box'));
  }

  final SpriteBatch _batch = SpriteBatch(180);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final c = Offset(w * 0.50, h * 0.42);
    final sec = t * 4.0;
    final fadeOut = 1.0 - smoothstep(0.86, 1.0, t);
    _batch.clear();

    // Real UE5/Octane 3D Crystal & Liquid-Gold Music Box Hero
    drawHero3dPlate(
      canvas,
      giftId: 'gift_music_box',
      center: c,
      diameter: 256 * sc,
      t: t,
      revealT: (sec / 0.65).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFFFFC86B),
      secondaryGlow: const Color(0xFF72E8FF),
      floatAmplitude: 6.0 * sc,
      tiltPitch: 0.09,
      tiltYaw: 0.13,
      sheenPhase: (t * 1.6) % 1.0,
      shockwaveProgress: ((sec - 0.50) / 1.7).clamp(0.0, 1.0),
    );

    // Floating luminous musical notes + golden stardust spirals
    final count = GiftDensityGovernor.instance.scale(36);
    for (var i = 0; i < count; i++) {
      final ph = (t * 0.85 + hash(i * 13)) % 1.0;
      final mx =
          c.dx + math.sin(ph * 5.0 + i * 1.4) * 66 * sc + (hash(i + 21) - 0.5) * 44 * sc;
      final my = c.dy - (20 + ph * 150) * sc;
      final a =
          smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.75, 1.0, ph)) * fadeOut;
      if (i % 5 == 0) {
        final np = pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(const Color(0xFFFFE89C), a * 0.92);
        canvas.drawCircle(Offset(mx, my), 4.2 * sc, np);
        canvas.drawLine(
          Offset(mx + 3.2 * sc, my),
          Offset(mx + 3.2 * sc, my - 13 * sc),
          np..strokeWidth = 1.8 * sc,
        );
      }
      _batch.addColor(
        mx,
        my,
        (6.0 + 4.5 * hash(i + 9)) * sc,
        i.isEven ? const Color(0xFFFFD885) : const Color(0xFF8BEFFF),
        a * 0.85,
        tile: VfxGlowSprites.tileStar,
        rotation: ph * 4.0 + i,
      );
    }

    if (ctx != null) {
      final textAlpha =
          smoothstep(0.18, 0.32, t) * (1.0 - smoothstep(0.76, 0.96, t));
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
            fontSize: 13.5 * sc,
            color: withA(const Color(0xFFFFF4DA), quantA),
            shadowColor: withA(const Color(0xCC241028), quantA),
            glowColor: withA(const Color(0xAAFFD078), quantA),
          );
        }
        if (_para != null) {
          _drawCalligraphyPill(canvas, w, c.dy + 106 * sc, sc, _para!, textAlpha);
        }
      }
    }
    _batch.flush(canvas);
  }
}

/// 6. Bức Thư Tình Gấp Hạc (`gift_paper_crane`, 4.2 s)
class PaperCraneScene extends VfxScene {
  PaperCraneScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_paper_crane'));
  }

  final SpriteBatch _batch = SpriteBatch(180);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 4.2;
    final fadeOut = 1.0 - smoothstep(0.86, 1.0, t);
    _batch.clear();

    // Graceful cubic Bezier flight across the stage
    final p0 = Offset(w * 0.20, h * 0.54);
    final p1 = Offset(w * 0.42, h * 0.28);
    final p2 = Offset(w * 0.62, h * 0.48);
    final p3 = Offset(w * 0.78, h * 0.30);
    final flightT = Curves.easeInOutSine.transform(t.clamp(0.0, 1.0));
    final u = 1.0 - flightT;
    final pos = p0 * (u * u * u) +
        p1 * (3 * u * u * flightT) +
        p2 * (3 * u * flightT * flightT) +
        p3 * (flightT * flightT * flightT);

    // Real UE5/Octane 3D Crystal & Liquid-Gold Origami Paper Crane Hero
    drawHero3dPlate(
      canvas,
      giftId: 'gift_paper_crane',
      center: pos,
      diameter: 238 * sc,
      t: t,
      revealT: (sec / 0.55).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFFFFB2DC),
      secondaryGlow: const Color(0xFFFFE088),
      floatAmplitude: 7.0 * sc,
      tiltPitch: 0.11,
      tiltYaw: 0.16,
      roll: -0.10 + math.sin(t * math.pi * 3.0) * 0.06,
      sheenPhase: (t * 1.5) % 1.0,
      shockwaveProgress: ((sec - 0.45) / 1.6).clamp(0.0, 1.0),
    );

    // Glowing trailing sakura petals & gold-cyan starlight ribbon behind the crane
    final trailCount = GiftDensityGovernor.instance.scale(56);
    for (var i = 0; i < trailCount; i++) {
      final lag = (flightT - i * 0.0085).clamp(0.0, 1.0);
      final lu = 1.0 - lag;
      final lp = p0 * (lu * lu * lu) +
          p1 * (3 * lu * lu * lag) +
          p2 * (3 * lu * lag * lag) +
          p3 * (lag * lag * lag);
      final jitterX = (hash(i + 7) - 0.5) * 42 * sc;
      final jitterY = (hash(i + 19) - 0.5) * 38 * sc + i * 0.65 * sc;
      final a = (1.0 - i / trailCount) * 0.88 * fadeOut;
      _batch.addColor(
        lp.dx + jitterX,
        lp.dy + jitterY,
        (6.5 + 4.5 * hash(i + 3)) * sc,
        i % 3 == 0
            ? const Color(0xFF96ECFF)
            : (i.isEven ? const Color(0xFFFF9ECB) : const Color(0xFFFFE59A)),
        a,
        tile: i % 3 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tilePetal,
        rotation: i * 0.5 + t * 3.0,
      );
    }

    if (ctx != null) {
      final textAlpha =
          smoothstep(0.22, 0.38, t) * (1.0 - smoothstep(0.78, 0.96, t));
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
            fontSize: 13.5 * sc,
            color: withA(const Color(0xFFFFF4EC), quantA),
            shadowColor: withA(const Color(0xCC241028), quantA),
            glowColor: withA(const Color(0xAAFF9ECD), quantA),
          );
        }
        if (_para != null) {
          _drawCalligraphyPill(
            canvas,
            w,
            h * 0.62,
            sc,
            _para!,
            textAlpha,
            bg: const Color(0xAA241228),
            rim: const Color(0xCCFFA8D0),
          );
        }
      }
    }
    _batch.flush(canvas);
  }
}
