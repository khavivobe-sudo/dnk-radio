/// Romantic & Heritage Storyboard Scenes (v8.8):
/// - Scene 1: `gift_rain_umbrella`  (Dưới Tán Ô Mưa Phố Đêm, 4.5 s)
/// - Scene 2: `gift_hoian_lantern`  (Thuyền Hoa Đăng Đêm Hội An, 6.5 s)
/// - Scene 3: `gift_dalat_fireflies`(Vũ Điệu Đom Đóm Sương Đà Lạt, 7.0 s)
/// - Heritage: `gift_dongson_drum`  (Trống Đồng Đông Sơn, 7.5 s)
///
/// All static architectural / natural backdrops are pre-baked ONCE into
/// [VfxPlateLruCache] (max 3 active plates, <=360x640 mobile / <=260x460 Web,
/// pre-feathered edges, deferred on Web) and all particles are batched into
/// ONE GPU `drawRawAtlas` call.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

// =============================================================================
// STORYBOARD 1: Dưới Tán Ô Mưa Phố Đêm (4.5 s)
// =============================================================================
class RainUmbrellaScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(200);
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
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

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
      if (bg == null) VfxPlateLruCache.scheduleWebBake('rain_umbrella', size, _bakeBackdrop);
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

    // Center focus near receiver seat or stage upper-mid
    final focus = (ctx?.receiverOffset != null && ctx!.receiverOffset!.isFinite)
        ? Offset(ctx.receiverOffset!.dx.clamp(w * 0.28, w * 0.72), ctx.receiverOffset!.dy.clamp(h * 0.22, h * 0.44))
        : Offset(w * 0.50, h * 0.34);

    // Beat 1 (0.0 - 1.0s): Silver slanted rain + ripples
    final rainCount = GiftDensityGovernor.instance.scale(40);
    final umbrellaOpen = Curves.easeOutBack.transform(((sec - 0.9) / 0.75).clamp(0.0, 1.0));
    final umbrellaCenter = focus.translate(0, -34 * sc);

    for (var i = 0; i < rainCount; i++) {
      final ph = (sec * (1.2 + 0.4 * hash(i + 5)) + hash(i * 13)) % 1.0;
      final rx = w * (0.10 + 0.80 * hash(i * 19 + 3)) - ph * 22 * sc;
      final ry = h * (0.04 + ph * 0.60);
      // Deflect droplets falling onto open canopy into glowing bokeh
      final insideCanopy = umbrellaOpen > 0.3 &&
          (rx - umbrellaCenter.dx).abs() < 78 * sc * umbrellaOpen &&
          ry > umbrellaCenter.dy - 36 * sc &&
          ry < umbrellaCenter.dy + 14 * sc;
      if (insideCanopy) {
        _batch.addColor(rx, umbrellaCenter.dy - 6 * sc, 5.5 * sc, const Color(0xFFFFE59E), 0.78, tile: VfxGlowSprites.tileRing);
        continue;
      }
      final a = smoothstep(0.0, 0.15, ph) * (1.0 - smoothstep(0.80, 1.0, ph)) * 0.55;
      streak(canvas, Offset(rx + 6 * sc, ry - 18 * sc), Offset(rx, ry), 1.2 * sc, const Color(0xFFA8E2FF), a);
    }

    // Beat 2 (1.0 - 2.6s): Translucent gold-rimmed umbrella glides open from right
    if (umbrellaOpen > 0.02) {
      final slideX = lerp(w * 0.28, 0.0, smoothstep(0.9, 1.5, sec));
      final uc = umbrellaCenter.translate(slideX, 0);
      softGlow(canvas, uc.translate(0, 18 * sc), 108 * sc, 78 * sc, const Color(0xFFFFCB70), 0.34 * umbrellaOpen);

      canvas.save();
      canvas.translate(uc.dx, uc.dy);
      canvas.scale(umbrellaOpen * sc, umbrellaOpen * sc);
      // Golden cane handle
      canvas.drawLine(
        const Offset(0, -48),
        const Offset(0, 62),
        pooledPaint()
          ..strokeWidth = 3.2
          ..color = const Color(0xFFFFDE8A),
      );
      canvas.drawArc(
        const Rect.fromLTWH(0, 52, 16, 16),
        0,
        math.pi,
        false,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..color = const Color(0xFFFFDE8A),
      );
      // Translucent canopy dome
      final dome = Path()
        ..moveTo(-88, 6)
        ..cubicTo(-82, -52, 82, -52, 88, 6)
        ..quadraticBezierTo(44, -6, 0, 4)
        ..quadraticBezierTo(-44, -6, -88, 6)
        ..close();
      canvas.drawPath(
        dome,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -44),
            const Offset(0, 8),
            const [Color(0x997ED8FF), Color(0x55FFF0B8)],
          ),
      );
      canvas.drawPath(
        dome,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = const Color(0xEEFFE188),
      );
      // Ribbed warm fairy lights along umbrella rim
      for (var k = -3; k <= 3; k++) {
        _batch.addColor(uc.dx + k * 25 * sc * umbrellaOpen, uc.dy + (k.abs() * 2 - 4) * sc, 5.5 * sc, const Color(0xFFFFE594), 0.90, tile: VfxGlowSprites.tileOrb);
      }
      canvas.restore();
    }

    // Beat 2->3 (1.2 - 3.8s): Peach & honey ribbons draw avatar_sender & avatar_receiver close
    final mergeT = Curves.easeInOutCubic.transform(((sec - 1.3) / 1.4).clamp(0.0, 1.0));
    final avAlpha = smoothstep(1.0, 1.5, sec) * (1.0 - smoothstep(3.8, 4.5, sec));
    if (avAlpha > 0.02) {
      final sep = lerp(52.0, 21.0, mergeT) * sc;
      final sPos = focus.translate(-sep, 18 * sc);
      final rPos = focus.translate(sep, 18 * sc);
      // Peach & honey light ribbons connecting them
      final ribP = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * sc
        ..color = withA(const Color(0xFFFFB2C8), avAlpha * 0.72);
      canvas.drawPath(
        Path()
          ..moveTo(sPos.dx, sPos.dy)
          ..quadraticBezierTo(focus.dx, focus.dy + 42 * sc, rPos.dx, rPos.dy),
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
        _batch.addColor(focus.dx, focus.dy + 8 * sc, 11 * sc, const Color(0xFFFF9CC4), avAlpha * 0.9, tile: VfxGlowSprites.tileHeart);
      }
    }

    // Beat 3 (2.4 - 4.2s): Dynamic message ribbon "[name_sender] che mưa cho [name_receiver]"
    final textAlpha = smoothstep(2.3, 2.8, sec) * (1.0 - smoothstep(3.8, 4.4, sec));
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
          fontSize: 15.5 * sc,
          color: withA(const Color(0xFFFFF4D8), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xAAFFCB70), quantA),
        );
      }
      if (_para != null) {
        final ty = focus.dy + 64 * sc;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.84, height: _para!.height + 12 * sc),
            Radius.circular(18 * sc),
          ),
          pooledPaint()..color = withA(const Color(0xAA16142C), textAlpha),
        );
        canvas.drawParagraph(_para!, Offset(w * 0.10, ty));
      }
    }

    // Beat 4 (3.6 - 4.5s): Bokeh sparkles drifting upward
    if (sec >= 3.3) {
      final up = ((sec - 3.3) / 1.2).clamp(0.0, 1.0);
      for (var i = 0; i < 16; i++) {
        final bx = focus.dx + (hash(i + 3) - 0.5) * 140 * sc;
        final by = focus.dy - up * 90 * sc - hash(i + 9) * 35 * sc;
        _batch.addColor(bx, by, 6.5 * sc, const Color(0xFFFFE59E), (1.0 - up) * 0.85, tile: VfxGlowSprites.tileOrb);
      }
    }
    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 2: Thuyền Hoa Đăng Đêm Hội An (6.5 s)
// =============================================================================
class HoianLanternScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(240);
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
      c.drawRect(Rect.fromLTWH(bx, waterY - bh * 0.55, bw, bh * 0.55), wallP..color = const Color(0x55D49B44));
      final roof = Path()
        ..moveTo(bx - 6 * sc, waterY - bh * 0.55)
        ..lineTo(bx + bw * 0.5, waterY - bh)
        ..lineTo(bx + bw + 6 * sc, waterY - bh * 0.55)
        ..close();
      c.drawPath(roof, roofP);
    }
    // Hoai River indigo water (subtle transparency in bottom chat region)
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
              [k.isEven ? const Color(0x66FF5544) : const Color(0x66FFD260), const Color(0x00000000)],
            ),
        );
        c.drawOval(
          Rect.fromCenter(center: Offset(lx, ly), width: 11 * sc, height: 15 * sc),
          Paint()..color = k.isEven ? const Color(0xFFEE4E42) : const Color(0xFFFFC958),
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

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
      if (bg == null) VfxPlateLruCache.scheduleWebBake('hoian_lantern', size, _bakeBackdrop);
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
    for (var i = 0; i < 14; i++) {
      final wy = waterY + (12 + i * 11) * sc;
      final wx = w * 0.5 + math.sin(sec * 2.2 + i) * 28 * sc;
      final ww = (50 + 60 * hash(i + 11)) * sc;
      _batch.addColor(wx, wy, ww * 0.16, i.isEven ? const Color(0xFFFFB864) : const Color(0xFFFF7664), 0.25, tile: VfxGlowSprites.tileRadial);
    }

    // Beat 2->4 (1.0 - 6.5s): Curved wooden sampan glides left -> center -> right
    final boatX = sec < 3.5
        ? lerp(-w * 0.18, w * 0.50, Curves.easeOutCubic.transform(((sec - 0.8) / 2.2).clamp(0.0, 1.0)))
        : lerp(w * 0.50, w * 1.18, Curves.easeInCubic.transform(((sec - 5.0) / 1.4).clamp(0.0, 1.0)));
    final bob = math.sin(sec * 2.8) * 3.5 * sc;
    final boatPos = Offset(boatX, waterY + 6 * sc + bob);

    // Wooden sampan hull + silk lantern on prow
    canvas.save();
    canvas.translate(boatPos.dx, boatPos.dy);
    canvas.scale(sc, sc);
    final hull = Path()
      ..moveTo(-66, -4)
      ..quadraticBezierTo(-56, 20, -28, 22)
      ..lineTo(34, 22)
      ..quadraticBezierTo(62, 18, 72, -10)
      ..quadraticBezierTo(36, 4, -66, -4)
      ..close();
    canvas.drawPath(
      hull,
      pooledPaint()
        ..shader = ui.Gradient.linear(const Offset(0, -10), const Offset(0, 22), const [Color(0xFF9C542C), Color(0xFF4C2212)]),
    );
    canvas.drawPath(
      hull,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFFFFCE78),
    );
    // Prow lantern
    canvas.drawLine(const Offset(62, -6), const Offset(62, -32), pooledPaint()..strokeWidth = 2..color = const Color(0xFFFFD882));
    canvas.drawOval(Rect.fromCenter(center: const Offset(62, -22), width: 12, height: 16), pooledPaint()..color = const Color(0xFFFF5E48));
    canvas.restore();

    // Crystal lotus lantern on boat cradling avatar_sender & avatar_receiver
    final lotusCenter = boatPos.translate(0, -28 * sc);
    softGlow(canvas, lotusCenter, 82 * sc, 56 * sc, const Color(0xFFFFB2CE), 0.44);
    final bloom = 0.65 + 0.35 * smoothstep(3.3, 4.2, sec);
    canvas.save();
    canvas.translate(lotusCenter.dx, lotusCenter.dy);
    canvas.scale(sc, sc);
    for (var k = -2; k <= 2; k++) {
      canvas.save();
      canvas.rotate(k * 0.28 * bloom);
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, -10), width: 24, height: 40),
        pooledPaint()..color = k.isEven ? const Color(0xBBFF96C0) : const Color(0xBBFFD698),
      );
      canvas.restore();
    }
    canvas.restore();

    // Dual avatars linked by golden silk thread inside the lotus
    final avAlpha = smoothstep(1.2, 1.8, sec) * (1.0 - smoothstep(5.4, 6.2, sec));
    if (avAlpha > 0.02) {
      final sPos = lotusCenter.translate(-22 * sc, -14 * sc);
      final rPos = lotusCenter.translate(22 * sc, -14 * sc);
      canvas.drawLine(
        sPos,
        rPos,
        pooledPaint()
          ..strokeWidth = 2.0 * sc
          ..color = withA(const Color(0xFFFFE282), avAlpha),
      );
      paintAvatarMedallion(canvas, sPos, 17 * sc, avatarUrl: ctx?.senderAvatarUrl, initials: ctx?.senderInitials ?? 'B', rimColor: const Color(0xFFFFA8CC), alpha: avAlpha);
      paintAvatarMedallion(canvas, rPos, 17 * sc, avatarUrl: ctx?.receiverAvatarUrl, initials: ctx?.receiverInitials ?? 'DJ', rimColor: const Color(0xFFFFDF7A), alpha: avAlpha);
    }

    // Beat 3 (3.5 - 6.2s): Hundred floating hoa đăng & golden fireflies rise to night sky!
    if (sec >= 3.2) {
      final climaxT = ((sec - 3.2) / 3.0).clamp(0.0, 1.0);
      final count = GiftDensityGovernor.instance.scale(95);
      for (var i = 0; i < count; i++) {
        final delay = hash(i + 31) * 0.45;
        final ph = ((climaxT - delay) / 0.72).clamp(0.0, 1.0);
        if (ph <= 0) continue;
        final lx = boatPos.dx + (hash(i + 7) - 0.5) * w * 0.85 * ph + math.sin(ph * 5.0 + i) * 14 * sc;
        final ly = lotusCenter.dy - ph * h * 0.46 - hash(i + 19) * 35 * sc;
        final a = smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.78, 1.0, ph));
        _batch.addColor(
          lx,
          ly,
          (6.5 + 6.5 * hash(i + 47)) * sc,
          i % 3 == 0 ? const Color(0xFFFF8866) : (i.isEven ? const Color(0xFFFFD878) : const Color(0xFFFFB2D0)),
          a * 0.88,
          tile: VfxGlowSprites.tileOrb,
        );
      }
    }

    // Calligraphy blessing
    final textAlpha = smoothstep(3.5, 4.1, sec) * (1.0 - smoothstep(5.6, 6.4, sec));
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
        final ty = h * 0.16;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.82, height: _para!.height + 12 * sc),
            Radius.circular(18 * sc),
          ),
          pooledPaint()..color = withA(const Color(0xB81E122E), textAlpha),
        );
        canvas.drawParagraph(_para!, Offset(w * 0.09, ty));
      }
    }

    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 3: Vũ Điệu Đom Đóm Sương Đà Lạt (7.0 s)
// =============================================================================
class DalatFirefliesScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(240);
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
          const [Color(0xDD0C1A32), Color(0xCC16304C), Color(0x88182E3A), Color(0x330E1A22)],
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
    for (final p in const [(0.08, 0.28), (0.18, 0.22), (0.82, 0.24), (0.92, 0.30)]) {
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
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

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
      if (bg == null) VfxPlateLruCache.scheduleWebBake('dalat_fireflies', size, _bakeBackdrop);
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

    // Beat 2->3: Two crescent moons approach & fuse into full glowing moon at 3.6s!
    final mergeT = Curves.easeInOutCubic.transform(((sec - 1.2) / 2.4).clamp(0.0, 1.0));
    final moonGlow = 0.4 + 0.6 * mergeT;
    softGlow(canvas, center, 130 * sc, 130 * sc, const Color(0xFF9EFFE0), 0.32 * moonGlow);

    final offsetDist = lerp(64.0, 17.0, mergeT) * sc;
    final leftMoon = center.translate(-offsetDist, 0);
    final rightMoon = center.translate(offsetDist, 0);

    // Cherry-blossom branch & delicate swaying swing silhouette behind the couple
    final swingAlpha = smoothstep(0.9, 1.8, sec) * (1.0 - smoothstep(6.0, 6.9, sec));
    if (swingAlpha > 0.02) {
      final sway = math.sin(sec * 1.9) * 0.045;
      final branchP = pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6 * sc
        ..color = withA(const Color(0xAA4D3448), swingAlpha);
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.12, center.dy - 92 * sc)
          ..quadraticBezierTo(w * 0.42, center.dy - 108 * sc, w * 0.82, center.dy - 88 * sc),
        branchP,
      );
      canvas.save();
      canvas.translate(center.dx, center.dy - 94 * sc);
      canvas.rotate(sway);
      final ropeP = pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 * sc
        ..color = withA(const Color(0xBBFFE6AE), swingAlpha * 0.75);
      canvas.drawLine(Offset(-32 * sc, 0), Offset(-32 * sc, 126 * sc), ropeP);
      canvas.drawLine(Offset(32 * sc, 0), Offset(32 * sc, 126 * sc), ropeP);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(-38 * sc, 124 * sc, 76 * sc, 6 * sc), Radius.circular(3 * sc)),
        pooledPaint()..color = withA(const Color(0xCCFFE5A8), swingAlpha * 0.85),
      );
      canvas.restore();
    }

    // Twin glowing crescent moon halves fusing into the full moon at 3.6s
    final moonBodyA = smoothstep(0.8, 1.5, sec) * (1.0 - smoothstep(6.0, 6.9, sec));
    if (mergeT <= 0.92 && moonBodyA > 0.02) {
      final crescentStroke = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2 * sc
        ..color = withA(const Color(0xFFFFEE9E), moonBodyA * (1.0 - mergeT * 0.35));
      canvas.drawArc(
        Rect.fromCircle(center: leftMoon, radius: 26 * sc),
        math.pi * 0.52,
        math.pi * 0.96,
        false,
        crescentStroke,
      );
      canvas.drawArc(
        Rect.fromCircle(center: rightMoon, radius: 26 * sc),
        -math.pi * 0.48,
        math.pi * 0.96,
        false,
        crescentStroke,
      );
    }
    if (mergeT > 0.85) {
      final fullA = smoothstep(0.85, 1.0, mergeT);
      softGlow(canvas, center, 92 * sc, 92 * sc, const Color(0xFFFFF4C8), 0.45 * fullA);
      canvas.drawCircle(
        center,
        46 * sc,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * sc
          ..color = withA(const Color(0xFFFFEFA8), fullA * 0.88),
      );
    }

    // Dual avatars in crescent/full moon embrace
    final avAlpha = smoothstep(1.0, 1.6, sec) * (1.0 - smoothstep(6.1, 6.9, sec));
    if (avAlpha > 0.02) {
      paintAvatarMedallion(canvas, leftMoon, 19 * sc, avatarUrl: ctx?.senderAvatarUrl, initials: ctx?.senderInitials ?? 'B', rimColor: const Color(0xFF9EFFD2), alpha: avAlpha);
      paintAvatarMedallion(canvas, rightMoon, 19 * sc, avatarUrl: ctx?.receiverAvatarUrl, initials: ctx?.receiverInitials ?? 'DJ', rimColor: const Color(0xFFFFB2D4), alpha: avAlpha);
    }

    // Luminous butterfly formed of swirling lime-gold & emerald fireflies
    final flyCount = GiftDensityGovernor.instance.scale(96);
    final butterflyForm = smoothstep(1.2, 2.8, sec) * (1.0 - smoothstep(5.4, 6.4, sec));
    for (var i = 0; i < flyCount; i++) {
      final u = i / flyCount * math.pi * 2;
      // Butterfly polar curve!
      final rRaw = math.exp(math.sin(u)) - 2 * math.cos(4 * u) + math.pow(math.sin((2 * u - math.pi) / 24), 5);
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
        pulse * 0.85,
        tile: VfxGlowSprites.tileOrb,
      );
    }

    // Heart-orbit pink mai-anh-dao cherry blossom petals at climax (3.6s+)
    if (sec >= 3.4) {
      final petalCount = GiftDensityGovernor.instance.scale(38);
      final hEnv = smoothstep(3.4, 4.2, sec) * (1.0 - smoothstep(6.2, 7.0, sec));
      for (var i = 0; i < petalCount; i++) {
        final u = (i / petalCount + sec * 0.14) * math.pi * 2;
        final hx = 16 * math.pow(math.sin(u), 3);
        final hy = -(13 * math.cos(u) - 5 * math.cos(2 * u) - 2 * math.cos(3 * u) - math.cos(4 * u));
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
    final textAlpha = smoothstep(3.6, 4.2, sec) * (1.0 - smoothstep(6.1, 6.9, sec));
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
        final ty = h * 0.56;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.84, height: _para!.height + 12 * sc),
            Radius.circular(18 * sc),
          ),
          pooledPaint()..color = withA(const Color(0xB80E1E2C), textAlpha),
        );
        canvas.drawParagraph(_para!, Offset(w * 0.08, ty));
      }
    }

    _batch.flush(canvas);
  }
}

// =============================================================================
// HERITAGE: Trống Đồng Đông Sơn (7.5 s)
// =============================================================================
class DongsonDrumScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(180);

  @override
  double get vignetteRadius => 0.96;

  static void _bakeDrumPlate(Canvas c, double w, double h) {
    final sc = w / 390.0;
    final center = Offset(w * 0.50, h * 0.42);
    final rad = 112.0 * sc;
    // Imperial bronze aura
    c.drawCircle(
      center,
      rad * 1.45,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          rad * 1.45,
          const [Color(0x55FFD260), Color(0x22C47E22), Color(0x00000000)],
          const [0.0, 0.55, 1.0],
        ),
    );
    // Concentric bronze relief disk
    c.drawCircle(
      center,
      rad,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          rad,
          const [Color(0xEE8B5E22), Color(0xEE5E3C14), Color(0xEE38220A)],
          const [0.0, 0.55, 1.0],
        ),
    );
    final goldStroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xEEFFD872);
    for (final f in const [0.32, 0.50, 0.72, 0.88, 0.98]) {
      c.drawCircle(center, rad * f, goldStroke..strokeWidth = (f > 0.9 ? 2.6 : 1.5) * sc);
    }
    // 12-point Đông Sơn Sun Star
    final star = Path();
    for (var i = 0; i < 24; i++) {
      final a = i * math.pi / 12.0;
      final r = (i.isEven ? 0.30 : 0.13) * rad;
      final p = Offset(center.dx + math.cos(a) * r, center.dy + math.sin(a) * r);
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();
    c.drawPath(star, Paint()..color = const Color(0xFFFFE590));
    // Ring of stylized Lạc birds
    final birdP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * sc
      ..color = const Color(0xDDFFD46E);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6.0;
      final bp = Offset(center.dx + math.cos(a) * rad * 0.61, center.dy + math.sin(a) * rad * 0.61);
      c.save();
      c.translate(bp.dx, bp.dy);
      c.rotate(a + math.pi / 2);
      c.drawPath(
        Path()
          ..moveTo(-10 * sc, 2 * sc)
          ..quadraticBezierTo(0, -6 * sc, 10 * sc, 2 * sc),
        birdP,
      );
      c.restore();
    }
    // Engraved sawtooth geometric rim band
    final toothP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * sc
      ..color = const Color(0xCCFFE484);
    for (var i = 0; i < 24; i++) {
      final a0 = i * math.pi / 12.0;
      final a1 = (i + 0.5) * math.pi / 12.0;
      final a2 = (i + 1.0) * math.pi / 12.0;
      c.drawPath(
        Path()
          ..moveTo(center.dx + math.cos(a0) * rad * 0.89, center.dy + math.sin(a0) * rad * 0.89)
          ..lineTo(center.dx + math.cos(a1) * rad * 0.96, center.dy + math.sin(a1) * rad * 0.96)
          ..lineTo(center.dx + math.cos(a2) * rad * 0.89, center.dy + math.sin(a2) * rad * 0.89),
        toothP,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 7.5;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('dongson_drum', size);
      if (bg == null) VfxPlateLruCache.scheduleWebBake('dongson_drum', size, _bakeDrumPlate);
    } else {
      bg = VfxPlateLruCache.ensure('dongson_drum', size, _bakeDrumPlate);
    }
    final center = Offset(w * 0.50, h * 0.42);
    if (bg != null) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(t * 0.42);
      canvas.translate(-center.dx, -center.dy);
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
      canvas.restore();
    }

    // Golden resonance shockwave rings pulsing on beats
    for (var i = 0; i < 4; i++) {
      final rp = ((sec - i * 1.4) / 1.8).clamp(0.0, 1.0);
      if (rp <= 0 || rp >= 1) continue;
      _batch.addColor(center.dx, center.dy, (60 + rp * 155) * sc, const Color(0xFFFFD872), (1.0 - rp) * 0.62, tile: VfxGlowSprites.tileRing);
    }

    // Soaring golden stardust sparks
    final count = GiftDensityGovernor.instance.scale(64);
    for (var i = 0; i < count; i++) {
      final ph = (t * 0.9 + hash(i + 17)) % 1.0;
      final a = hash(i + 5) * math.pi * 2 + ph * 2.4;
      final dist = (45 + ph * 140) * sc;
      _batch.addColor(
        center.dx + math.cos(a) * dist,
        center.dy + math.sin(a) * dist - ph * 35 * sc,
        (6 + 4 * hash(i + 23)) * sc,
        const Color(0xFFFFE58C),
        smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.75, 1.0, ph)) * 0.85,
        tile: VfxGlowSprites.tileStar,
      );
    }
    _batch.flush(canvas);
  }
}
