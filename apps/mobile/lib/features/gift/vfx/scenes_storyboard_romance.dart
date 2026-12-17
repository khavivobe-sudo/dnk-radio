/// Romantic & Heritage Storyboard Scenes (v8.8):
/// - Scene 1: `gift_rain_umbrella`  (Dưới Tán Ô Mưa Phố Đêm, 4.5 s)
/// - Scene 2: `gift_hoian_lantern`  (Thuyền Hoa Đăng Đêm Hội An, 6.5 s)
/// - Scene 3: `gift_dalat_fireflies`(Vũ Điệu Đom Đóm Sương Đà Lạt, 7.0 s)
/// - Heritage: `gift_dongson_drum`  (Trống Đồng Đông Sơn, 7.5 s)
///
/// All static architectural / natural backdrops are pre-baked ONCE into
/// [VfxPlateLruCache] (max 3 active plates, <=360x640 mobile / <=260x460 Web,
/// pre-feathered edges, deferred on Web); hero 3D UE5/Octane liquid-gold &
/// crystal assets lazy-load via [PlateCache.ensure] and all particles are
/// batched into ONE GPU `drawRawAtlas` call.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'plates.dart';
import 'vfx_common.dart';

void _drawBannerPill(
  Canvas canvas,
  double w,
  double y,
  double sc,
  ui.Paragraph para,
  double alpha, {
  required Color bg,
  Color rim = const Color(0xFFFFDE88),
}) {
  final rect = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: Offset(w * 0.5, y + para.height * 0.5),
      width: w * 0.84,
      height: para.height + 12 * sc,
    ),
    Radius.circular(18 * sc),
  );
  canvas.drawRRect(rect, pooledPaint()..color = withA(bg, alpha));
  canvas.drawRRect(
    rect,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * sc
      ..color = withA(rim, alpha * 0.60),
  );
  canvas.drawParagraph(para, Offset((w - para.width) * 0.5, y));
}

// =============================================================================
// STORYBOARD 1: Dưới Tán Ô Mưa Phố Đêm (4.5 s)
// =============================================================================
class RainUmbrellaScene extends VfxScene {
  RainUmbrellaScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_rain_umbrella'));
  }

  final SpriteBatch _batch = SpriteBatch(220);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.94;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    // Soft twilight Saigon rain mist at top only (keeps bottom chat readable)
    c.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.62),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h * 0.62),
          const [Color(0xBB101A38), Color(0x6622264A), Color(0x0022264A)],
          const [0.0, 0.58, 1.0],
        ),
    );
    // Warm distant streetlamp bokeh pools
    for (final b in const [
      (0.18, 0.22, 28.0, Color(0x44FFCE78)),
      (0.80, 0.20, 34.0, Color(0x44FFA0B8)),
      (0.72, 0.36, 22.0, Color(0x3892D6FF)),
      (0.24, 0.40, 20.0, Color(0x38FFD992)),
    ]) {
      c.drawCircle(
        Offset(w * b.$1, h * b.$2),
        b.$3 * sc,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset(w * b.$1, h * b.$2),
            b.$3 * sc,
            [b.$4, const Color(0x00000000)],
          ),
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 4.5;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('rain_umbrella', size);
      if (bg == null) {
        VfxPlateLruCache.scheduleWebBake('rain_umbrella', size, _bakeBackdrop);
      }
    } else {
      bg = VfxPlateLruCache.ensure('rain_umbrella', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    final focus = (ctx?.receiverOffset != null && ctx!.receiverOffset!.isFinite)
        ? Offset(
            ctx.receiverOffset!.dx.clamp(w * 0.28, w * 0.72),
            ctx.receiverOffset!.dy.clamp(h * 0.22, h * 0.44),
          )
        : Offset(w * 0.50, h * 0.34);

    final umbrellaReveal = ((sec - 0.65) / 0.85).clamp(0.0, 1.0);
    final umbrellaFade = 1.0 - smoothstep(3.9, 4.5, sec);
    final slideX = lerp(w * 0.22, 0.0, smoothstep(0.65, 1.45, sec));
    final umbrellaCenter = focus.translate(slideX, -24 * sc);

    // Beat 1->4: Silver-gold rain streaks deflecting off the crystal canopy into golden bokeh
    final rainCount = GiftDensityGovernor.instance.scale(42);
    for (var i = 0; i < rainCount; i++) {
      final ph = (sec * (1.2 + 0.4 * hash(i + 5)) + hash(i * 13)) % 1.0;
      final rx = w * (0.10 + 0.80 * hash(i * 19 + 3)) - ph * 22 * sc;
      final ry = h * (0.04 + ph * 0.60);
      final insideCanopy = umbrellaReveal > 0.35 &&
          (rx - umbrellaCenter.dx).abs() < 92 * sc * umbrellaReveal &&
          ry > umbrellaCenter.dy - 54 * sc &&
          ry < umbrellaCenter.dy + 12 * sc;
      if (insideCanopy) {
        _batch.addColor(
          rx,
          umbrellaCenter.dy - 14 * sc,
          6.0 * sc,
          const Color(0xFFFFE59E),
          0.82 * umbrellaFade,
          tile: VfxGlowSprites.tileRing,
        );
        continue;
      }
      final a =
          smoothstep(0.0, 0.15, ph) * (1.0 - smoothstep(0.80, 1.0, ph)) * 0.58;
      streak(
        canvas,
        Offset(rx + 6 * sc, ry - 18 * sc),
        Offset(rx, ry),
        1.2 * sc,
        i % 4 == 0 ? const Color(0xFFFFDF8E) : const Color(0xFFA8E2FF),
        a,
      );
    }

    // Beat 2->4: Real UE5/Octane 3D Crystal & Liquid-Gold Rain Umbrella Hero
    if (umbrellaReveal > 0.01 && umbrellaFade > 0.01) {
      drawHero3dPlate(
        canvas,
        giftId: 'gift_rain_umbrella',
        center: umbrellaCenter,
        diameter: 256 * sc,
        t: t,
        revealT: umbrellaReveal,
        opacity: umbrellaFade,
        batch: _batch,
        primaryGlow: const Color(0xFFFFD878),
        secondaryGlow: const Color(0xFF72E6FF),
        floatAmplitude: 5.5 * sc,
        tiltPitch: 0.08,
        tiltYaw: 0.12,
        sheenPhase: ((sec - 0.8) / 2.2).clamp(0.0, 1.0),
        shockwaveProgress: ((sec - 0.85) / 1.5).clamp(0.0, 1.0),
      );
    }

    // Beat 2->3 (1.2 - 3.8s): Peach & honey ribbons draw avatar_sender & avatar_receiver close
    final mergeT =
        Curves.easeInOutCubic.transform(((sec - 1.3) / 1.4).clamp(0.0, 1.0));
    final avAlpha =
        smoothstep(1.0, 1.5, sec) * (1.0 - smoothstep(3.8, 4.5, sec));
    if (avAlpha > 0.02) {
      final sep = lerp(54.0, 22.0, mergeT) * sc;
      final sPos = focus.translate(-sep, 30 * sc);
      final rPos = focus.translate(sep, 30 * sc);
      final ribP = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * sc
        ..color = withA(const Color(0xFFFFB2C8), avAlpha * 0.72);
      canvas.drawPath(
        Path()
          ..moveTo(sPos.dx, sPos.dy)
          ..quadraticBezierTo(focus.dx, focus.dy + 54 * sc, rPos.dx, rPos.dy),
        ribP,
      );
      paintAvatarMedallion(
        canvas,
        sPos,
        19 * sc,
        avatarUrl: ctx?.senderAvatarUrl,
        initials: ctx?.senderInitials ?? 'B',
        rimColor: const Color(0xFFFFA8C8),
        alpha: avAlpha,
      );
      paintAvatarMedallion(
        canvas,
        rPos,
        19 * sc,
        avatarUrl: ctx?.receiverAvatarUrl,
        initials: ctx?.receiverInitials ?? 'DJ',
        rimColor: const Color(0xFFFFD87A),
        alpha: avAlpha,
      );
      if (mergeT > 0.6) {
        _batch.addColor(
          focus.dx,
          focus.dy + 18 * sc,
          11 * sc,
          const Color(0xFFFF9CC4),
          avAlpha * 0.9,
          tile: VfxGlowSprites.tileHeart,
        );
      }
    }

    // Beat 3 (2.4 - 4.2s): Dynamic message ribbon
    final textAlpha =
        smoothstep(2.3, 2.8, sec) * (1.0 - smoothstep(3.8, 4.4, sec));
    if (textAlpha > 0.02) {
      final sName = ctx?.shortSender(12) ?? 'Bạn';
      final rName = ctx?.shortReceiver(12) ?? 'DJ';
      final aStep = (textAlpha * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|${w.round()}|$aStep';
      if (_paraKey != key) {
        _paraKey = key;
        _para = buildVfxParagraph(
          '$sName che mưa cho $rName ☂️',
          maxWidth: w * 0.80,
          fontSize: 15.0 * sc,
          color: withA(const Color(0xFFFFF4D8), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xAAFFCB70), quantA),
        );
      }
      if (_para != null) {
        _drawBannerPill(
          canvas,
          w,
          focus.dy + 76 * sc,
          sc,
          _para!,
          textAlpha,
          bg: const Color(0xAA16142C),
        );
      }
    }

    // Beat 4 (3.3 - 4.5s): Golden-cyan bokeh sparkles drifting upward
    if (sec >= 3.1) {
      final up = ((sec - 3.1) / 1.4).clamp(0.0, 1.0);
      for (var i = 0; i < 20; i++) {
        final bx = focus.dx + (hash(i + 3) - 0.5) * 165 * sc;
        final by = focus.dy - up * 95 * sc - hash(i + 9) * 35 * sc;
        _batch.addColor(
          bx,
          by,
          6.5 * sc,
          i.isEven ? const Color(0xFFFFE59E) : const Color(0xFF8BEFFF),
          (1.0 - up) * 0.85,
          tile: i % 3 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileOrb,
        );
      }
    }
    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 2: Thuyền Hoa Đăng Đêm Hội An (6.5 s)
// =============================================================================
class HoianLanternScene extends VfxScene {
  HoianLanternScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_hoian_lantern'));
  }

  final SpriteBatch _batch = SpriteBatch(250);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.96;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    final waterY = h * 0.58;
    // Indigo night sky over Hoi An
    c.drawRect(
      Rect.fromLTWH(0, 0, w, waterY + 6 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, waterY),
          const [Color(0xDD0A1028), Color(0xCC182452), Color(0xBB3A2B58)],
          const [0.0, 0.52, 1.0],
        ),
    );
    // Old town tiled-roof silhouettes (left & right banks)
    final roofP = Paint()..color = const Color(0xFF0E142C);
    final wallP = Paint()..color = const Color(0xFFD89D48);
    for (final hInfo in const [
      (0.02, 0.16, 56.0),
      (0.16, 0.14, 68.0),
      (0.70, 0.15, 64.0),
      (0.84, 0.16, 52.0),
    ]) {
      final bx = w * hInfo.$1;
      final bw = w * hInfo.$2;
      final bh = hInfo.$3 * sc;
      c.drawRect(
        Rect.fromLTWH(bx, waterY - bh * 0.55, bw, bh * 0.55),
        wallP..color = const Color(0x55D49B44),
      );
      final roof = Path()
        ..moveTo(bx - 6 * sc, waterY - bh * 0.55)
        ..lineTo(bx + bw * 0.5, waterY - bh)
        ..lineTo(bx + bw + 6 * sc, waterY - bh * 0.55)
        ..close();
      c.drawPath(roof, roofP);
    }
    // Hoai River indigo water
    c.drawRect(
      Rect.fromLTWH(0, waterY, w, h - waterY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, waterY),
          Offset(w * 0.5, h),
          const [Color(0xCC15285A), Color(0xAA0C1738), Color(0x55080E24)],
          const [0.0, 0.52, 1.0],
        ),
    );
    // Left & right silk Hoi An lantern strings
    for (var side = 0; side < 2; side++) {
      for (var k = 0; k < 4; k++) {
        final lx = side == 0 ? w * (0.07 + k * 0.04) : w * (0.93 - k * 0.04);
        final ly = h * (0.14 + k * 0.085);
        c.drawCircle(
          Offset(lx, ly),
          14 * sc,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              Offset(lx, ly),
              14 * sc,
              [
                k.isEven ? const Color(0x66FF5544) : const Color(0x66FFD260),
                const Color(0x00000000),
              ],
            ),
        );
        c.drawOval(
          Rect.fromCenter(center: Offset(lx, ly), width: 11 * sc, height: 15 * sc),
          Paint()
            ..color = k.isEven ? const Color(0xFFEE4E42) : const Color(0xFFFFC958),
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 6.5;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('hoian_lantern', size);
      if (bg == null) {
        VfxPlateLruCache.scheduleWebBake('hoian_lantern', size, _bakeBackdrop);
      }
    } else {
      bg = VfxPlateLruCache.ensure('hoian_lantern', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    final waterY = h * 0.58;

    // Shimmering Hoai River reflection waves
    for (var i = 0; i < 16; i++) {
      final wy = waterY + (12 + i * 11) * sc;
      final wx = w * 0.5 + math.sin(sec * 2.2 + i) * 28 * sc;
      final ww = (50 + 60 * hash(i + 11)) * sc;
      _batch.addColor(
        wx,
        wy,
        ww * 0.17,
        i.isEven ? const Color(0xFFFFB864) : const Color(0xFFFF7664),
        0.28,
        tile: VfxGlowSprites.tileRadial,
      );
    }

    // Gliding trajectory across Hoai River
    final glideX = sec < 3.6
        ? lerp(
            w * 0.24,
            w * 0.50,
            Curves.easeOutCubic.transform(((sec - 0.3) / 2.2).clamp(0.0, 1.0)),
          )
        : lerp(
            w * 0.50,
            w * 0.78,
            Curves.easeInCubic.transform(((sec - 5.1) / 1.4).clamp(0.0, 1.0)),
          );
    final bob = math.sin(sec * 2.4) * 5.0 * sc;
    final lanternPos = Offset(glideX, waterY - 82 * sc + bob);
    final heroAlpha =
        smoothstep(0.15, 0.75, sec) * (1.0 - smoothstep(5.5, 6.45, sec));

    // Real UE5/Octane 3D Crystal & Liquid-Gold Imperial Dragon-Lotus Hội An Lantern Hero
    if (heroAlpha > 0.01) {
      drawHero3dPlate(
        canvas,
        giftId: 'gift_hoian_lantern',
        center: lanternPos,
        diameter: 266 * sc,
        t: t,
        revealT: (sec / 1.0).clamp(0.0, 1.0),
        opacity: heroAlpha,
        batch: _batch,
        primaryGlow: const Color(0xFFFFBF58),
        secondaryGlow: const Color(0xFF6CEEFF),
        floatAmplitude: 5.5 * sc,
        tiltPitch: 0.08,
        tiltYaw: 0.14,
        roll: math.sin(sec * 1.8) * 0.04,
        sheenPhase: ((sec - 1.2) / 2.8) % 1.0,
        shockwaveProgress: ((sec - 3.2) / 1.8).clamp(0.0, 1.0),
      );
    }

    // Golden reflection pool on the river beneath the imperial lantern
    softGlow(
      canvas,
      Offset(glideX, waterY + 18 * sc),
      118 * sc,
      26 * sc,
      const Color(0xFFFFC96E),
      0.34 * heroAlpha,
    );

    // Dual avatars linked by golden silk thread cradling below the lantern
    final avAlpha =
        smoothstep(1.2, 1.8, sec) * (1.0 - smoothstep(5.4, 6.2, sec));
    if (avAlpha > 0.02) {
      final sPos = Offset(glideX - 30 * sc, waterY - 4 * sc + bob * 0.5);
      final rPos = Offset(glideX + 30 * sc, waterY - 4 * sc + bob * 0.5);
      canvas.drawLine(
        sPos,
        rPos,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..strokeWidth = 2.2 * sc
          ..color = withA(const Color(0xFFFFE282), avAlpha),
      );
      paintAvatarMedallion(
        canvas,
        sPos,
        18 * sc,
        avatarUrl: ctx?.senderAvatarUrl,
        initials: ctx?.senderInitials ?? 'B',
        rimColor: const Color(0xFFFFA8CC),
        alpha: avAlpha,
      );
      paintAvatarMedallion(
        canvas,
        rPos,
        18 * sc,
        avatarUrl: ctx?.receiverAvatarUrl,
        initials: ctx?.receiverInitials ?? 'DJ',
        rimColor: const Color(0xFFFFDF7A),
        alpha: avAlpha,
      );
    }

    // Beat 3 (3.0 - 6.2s): Hundred floating hoa đăng & golden fireflies rise to night sky!
    if (sec >= 2.8) {
      final climaxT = ((sec - 2.8) / 3.4).clamp(0.0, 1.0);
      final count = GiftDensityGovernor.instance.scale(95);
      for (var i = 0; i < count; i++) {
        final delay = hash(i + 31) * 0.45;
        final ph = ((climaxT - delay) / 0.72).clamp(0.0, 1.0);
        if (ph <= 0) continue;
        final lx = glideX +
            (hash(i + 7) - 0.5) * w * 0.85 * ph +
            math.sin(ph * 5.0 + i) * 14 * sc;
        final ly = lanternPos.dy + 34 * sc - ph * h * 0.46 - hash(i + 19) * 35 * sc;
        final a =
            smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.78, 1.0, ph));
        _batch.addColor(
          lx,
          ly,
          (6.5 + 6.5 * hash(i + 47)) * sc,
          i % 3 == 0
              ? const Color(0xFFFF8866)
              : (i.isEven ? const Color(0xFFFFD878) : const Color(0xFF8BEFFF)),
          a * 0.88,
          tile: i % 5 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileOrb,
        );
      }
    }

    // Calligraphy blessing
    final textAlpha =
        smoothstep(3.3, 4.0, sec) * (1.0 - smoothstep(5.6, 6.4, sec));
    if (textAlpha > 0.02) {
      final sName = ctx?.shortSender(12) ?? 'Bạn';
      final rName = ctx?.shortReceiver(12) ?? 'DJ';
      final aStep = (textAlpha * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|${w.round()}|$aStep';
      if (_paraKey != key) {
        _paraKey = key;
        _para = buildVfxParagraph(
          '$sName gửi ước nguyện 520 đến $rName 🏮',
          maxWidth: w * 0.82,
          fontSize: 15.0 * sc,
          color: withA(const Color(0xFFFFF4D6), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xBBFFAE68), quantA),
        );
      }
      if (_para != null) {
        _drawBannerPill(
          canvas,
          w,
          h * 0.15,
          sc,
          _para!,
          textAlpha,
          bg: const Color(0xB81E122E),
        );
      }
    }

    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 3: Vũ Điệu Đom Đóm Sương Đà Lạt (7.0 s)
// =============================================================================
class DalatFirefliesScene extends VfxScene {
  DalatFirefliesScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_dalat_fireflies'));
  }

  final SpriteBatch _batch = SpriteBatch(250);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.96;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    // Deep dreamy Da Lat misty pine twilight sky
    c.drawRect(
      Offset.zero & Size(w, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h),
          const [
            Color(0xDD0C1A32),
            Color(0xCC16304C),
            Color(0x88182E3A),
            Color(0x330E1A22),
          ],
          const [0.0, 0.42, 0.72, 1.0],
        ),
    );
    // Silver moon god-rays slanting from upper left
    final ray = Path()
      ..moveTo(w * 0.05, 0)
      ..lineTo(w * 0.36, 0)
      ..lineTo(w * 0.86, h * 0.68)
      ..lineTo(w * 0.42, h * 0.68)
      ..close();
    c.drawPath(
      ray,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(w * 0.2, 0),
          Offset(w * 0.65, h * 0.68),
          const [Color(0x38D8F0FF), Color(0x16B4FFDC), Color(0x00B4FFDC)],
          const [0.0, 0.55, 1.0],
        ),
    );
    // Da Lat pine tree silhouettes framing upper edges
    final pineP = Paint()..color = const Color(0xCC0A1822);
    for (final p in const [
      (0.08, 0.28),
      (0.18, 0.22),
      (0.82, 0.24),
      (0.92, 0.30),
    ]) {
      final px = w * p.$1;
      final ph = h * p.$2;
      for (var tier = 0; tier < 3; tier++) {
        final ty = tier * ph * 0.22;
        final tw = (24 + tier * 14) * sc;
        c.drawPath(
          Path()
            ..moveTo(px, ty)
            ..lineTo(px - tw, ty + ph * 0.34)
            ..lineTo(px + tw, ty + ph * 0.34)
            ..close(),
          pineP,
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 7.0;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('dalat_fireflies', size);
      if (bg == null) {
        VfxPlateLruCache.scheduleWebBake('dalat_fireflies', size, _bakeBackdrop);
      }
    } else {
      bg = VfxPlateLruCache.ensure('dalat_fireflies', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    final center = Offset(w * 0.50, h * 0.36);

    // Beat 2->3: Two crescent orbs approach & fuse at 3.2s as the 3D crystal-gold
    // Đà Lạt Firefly Hero rises into full luminescence!
    final mergeT =
        Curves.easeInOutCubic.transform(((sec - 1.0) / 2.2).clamp(0.0, 1.0));
    final heroAlpha =
        smoothstep(0.3, 1.1, sec) * (1.0 - smoothstep(6.1, 6.95, sec));

    if (heroAlpha > 0.01) {
      drawHero3dPlate(
        canvas,
        giftId: 'gift_dalat_fireflies',
        center: center,
        diameter: 270 * sc,
        t: t,
        revealT: (sec / 1.2).clamp(0.0, 1.0),
        opacity: heroAlpha,
        batch: _batch,
        primaryGlow: const Color(0xFF9EFFD2),
        secondaryGlow: const Color(0xFFFFE282),
        floatAmplitude: 6.5 * sc,
        tiltPitch: 0.09,
        tiltYaw: 0.14,
        sheenPhase: ((sec - 1.8) / 2.6) % 1.0,
        shockwaveProgress: ((sec - 3.1) / 1.8).clamp(0.0, 1.0),
      );
    }

    // Dual avatars orbiting and fusing into the glowing Đà Lạt center
    final offsetDist = lerp(66.0, 22.0, mergeT) * sc;
    final leftMoon = center.translate(-offsetDist, 42 * sc);
    final rightMoon = center.translate(offsetDist, 42 * sc);
    final avAlpha =
        smoothstep(1.0, 1.6, sec) * (1.0 - smoothstep(6.0, 6.85, sec));
    if (avAlpha > 0.02) {
      canvas.drawLine(
        leftMoon,
        rightMoon,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..strokeWidth = 2.0 * sc
          ..color = withA(const Color(0xFF9EFFD2), avAlpha * 0.85),
      );
      paintAvatarMedallion(
        canvas,
        leftMoon,
        19 * sc,
        avatarUrl: ctx?.senderAvatarUrl,
        initials: ctx?.senderInitials ?? 'B',
        rimColor: const Color(0xFF9EFFD2),
        alpha: avAlpha,
      );
      paintAvatarMedallion(
        canvas,
        rightMoon,
        19 * sc,
        avatarUrl: ctx?.receiverAvatarUrl,
        initials: ctx?.receiverInitials ?? 'DJ',
        rimColor: const Color(0xFFFFB2D4),
        alpha: avAlpha,
      );
    }

    // Luminous butterfly formed of swirling lime-gold & emerald fireflies
    final flyCount = GiftDensityGovernor.instance.scale(96);
    final butterflyForm =
        smoothstep(1.2, 2.8, sec) * (1.0 - smoothstep(5.4, 6.4, sec));
    for (var i = 0; i < flyCount; i++) {
      final u = i / flyCount * math.pi * 2;
      final rRaw = math.exp(math.sin(u)) -
          2 * math.cos(4 * u) +
          math.pow(math.sin((2 * u - math.pi) / 24), 5);
      final bx = center.dx + math.sin(u) * rRaw * 28 * sc;
      final by = center.dy - math.cos(u) * rRaw * 24 * sc;
      final swirlAng = u + sec * 1.8;
      final sx = center.dx + math.cos(swirlAng) * (95 + 35 * hash(i + 7)) * sc;
      final sy = center.dy + math.sin(swirlAng) * (65 + 25 * hash(i + 13)) * sc;
      final fx = lerp(sx, bx, butterflyForm);
      final fy = lerp(sy, by, butterflyForm);
      final pulse = 0.60 + 0.40 * math.sin(sec * 7.0 + i);
      _batch.addColor(
        fx,
        fy,
        (5.5 + 4.5 * hash(i + 29)) * sc,
        i % 3 == 0 ? const Color(0xFFD6FF78) : const Color(0xFF7EFFC8),
        pulse * 0.85 * heroAlpha,
        tile: VfxGlowSprites.tileOrb,
      );
    }

    // Heart-orbit pink mai-anh-dao cherry blossom petals at climax (3.4s+)
    if (sec >= 3.4) {
      final petalCount = GiftDensityGovernor.instance.scale(38);
      final hEnv = smoothstep(3.4, 4.2, sec) * (1.0 - smoothstep(6.2, 7.0, sec));
      for (var i = 0; i < petalCount; i++) {
        final u = (i / petalCount + sec * 0.14) * math.pi * 2;
        final hx = 16 * math.pow(math.sin(u), 3);
        final hy = -(13 * math.cos(u) -
            5 * math.cos(2 * u) -
            2 * math.cos(3 * u) -
            math.cos(4 * u));
        _batch.addColor(
          center.dx + hx * 5.2 * sc,
          center.dy + hy * 4.8 * sc,
          7.0 * sc,
          const Color(0xFFFFA8CC),
          hEnv * 0.86,
          tile: VfxGlowSprites.tilePetal,
          rotation: u + sec,
        );
      }
    }

    // Calligraphy blessing
    final textAlpha =
        smoothstep(3.6, 4.2, sec) * (1.0 - smoothstep(6.1, 6.9, sec));
    if (textAlpha > 0.02) {
      final sName = ctx?.shortSender(10) ?? 'Bạn';
      final rName = ctx?.shortReceiver(10) ?? 'DJ';
      final aStep = (textAlpha * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|${w.round()}|$aStep';
      if (_paraKey != key) {
        _paraKey = key;
        _para = buildVfxParagraph(
          '$sName & $rName — Một đêm sương, vạn lời thương (1314)',
          maxWidth: w * 0.84,
          fontSize: 14.0 * sc,
          color: withA(const Color(0xFFFFF6DC), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xAA8EFFD4), quantA),
        );
      }
      if (_para != null) {
        _drawBannerPill(
          canvas,
          w,
          h * 0.56,
          sc,
          _para!,
          textAlpha,
          bg: const Color(0xB80E1E2C),
          rim: const Color(0xFF9EFFD2),
        );
      }
    }

    _batch.flush(canvas);
  }
}

// =============================================================================
// HERITAGE: Trống Đồng Đông Sơn (7.5 s)
// =============================================================================
class DongsonDrumScene extends VfxScene {
  DongsonDrumScene() {
    PlateCache.ensure(PlateCache.plateForGift('gift_dongson_drum'));
  }

  final SpriteBatch _batch = SpriteBatch(200);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.96;

  @override
  void paint(Canvas canvas, Size size, double t) =>
      paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 7.5;
    final center = Offset(w * 0.50, h * 0.41);
    final fadeOut = 1.0 - smoothstep(6.6, 7.5, sec);
    _batch.clear();

    // Imperial bronze-gold cosmic twilight wash at top stage
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.72),
      pooledPaint()
        ..shader = ui.Gradient.radial(
          center,
          w * 0.75,
          [
            withA(const Color(0x663A220A), fadeOut),
            withA(const Color(0x33181022), fadeOut),
            const Color(0x00000000),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Real UE5/Octane 3D Liquid-Gold & Crystal Đông Sơn Drum Hero
    drawHero3dPlate(
      canvas,
      giftId: 'gift_dongson_drum',
      center: center,
      diameter: 282 * sc,
      t: t,
      revealT: (sec / 1.1).clamp(0.0, 1.0),
      opacity: fadeOut,
      batch: _batch,
      primaryGlow: const Color(0xFFFFD464),
      secondaryGlow: const Color(0xFF72E8FF),
      floatAmplitude: 5.0 * sc,
      tiltPitch: 0.11,
      tiltYaw: 0.15,
      roll: math.sin(t * math.pi * 2) * 0.08,
      rayIntensity: 1.25,
      sheenPhase: (t * 1.8) % 1.0,
      shockwaveProgress: (sec % 1.6) / 1.6,
    );

    // Golden resonance shockwave rings pulsing on drum beats
    for (var i = 0; i < 4; i++) {
      final rp = ((sec - i * 1.45) / 1.85).clamp(0.0, 1.0);
      if (rp <= 0 || rp >= 1) continue;
      _batch.addColor(
        center.dx,
        center.dy,
        (68 + rp * 165) * sc,
        i.isEven ? const Color(0xFFFFD872) : const Color(0xFF7AE8FF),
        (1.0 - rp) * 0.65 * fadeOut,
        tile: VfxGlowSprites.tileRing,
      );
    }

    // Soaring golden stardust & Lạc-bird light sparks
    final count = GiftDensityGovernor.instance.scale(72);
    for (var i = 0; i < count; i++) {
      final ph = (t * 0.9 + hash(i + 17)) % 1.0;
      final a = hash(i + 5) * math.pi * 2 + ph * 2.4;
      final dist = (52 + ph * 145) * sc;
      _batch.addColor(
        center.dx + math.cos(a) * dist,
        center.dy + math.sin(a) * dist - ph * 38 * sc,
        (6 + 4.5 * hash(i + 23)) * sc,
        i % 3 == 0 ? const Color(0xFF8BEFFF) : const Color(0xFFFFE58C),
        smoothstep(0.0, 0.2, ph) *
            (1.0 - smoothstep(0.75, 1.0, ph)) *
            0.88 *
            fadeOut,
        tile: VfxGlowSprites.tileStar,
        rotation: a,
      );
    }

    if (ctx != null) {
      final textAlpha =
          smoothstep(1.8, 2.6, sec) * (1.0 - smoothstep(6.4, 7.3, sec));
      if (textAlpha > 0.02) {
        final sName = ctx.shortSender(11);
        final rName = ctx.shortReceiver(11);
        final aStep = (textAlpha * 8).round().clamp(1, 8);
        final quantA = aStep / 8.0;
        final key = '$sName|$rName|${w.round()}|$aStep';
        if (_paraKey != key) {
          _paraKey = key;
          _para = buildVfxParagraph(
            '$sName vang vọng Hào Khí Đông Sơn tới $rName 🥁',
            maxWidth: w * 0.84,
            fontSize: 14.0 * sc,
            color: withA(const Color(0xFFFFF6DC), quantA),
            shadowColor: withA(const Color(0xCC241028), quantA),
            glowColor: withA(const Color(0xAAFFD872), quantA),
          );
        }
        if (_para != null) {
          _drawBannerPill(
            canvas,
            w,
            center.dy + 132 * sc,
            sc,
            _para!,
            textAlpha,
            bg: const Color(0xB822140A),
          );
        }
      }
    }

    _batch.flush(canvas);
  }
}
