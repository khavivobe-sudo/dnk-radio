/// Epic & VIP 500-xu Cinematic Storyboard Scenes (v8.8):
/// - Scene 4: `gift_biolum_camp`     (Đêm Biển Phát Quang & Lửa Trại Đôi, 8.0 s)
/// - Scene 5: `gift_cloud_train`     (Chuyến Tàu Đêm Xuyên Mây, 9.0 s)
/// - Scene 6: `gift_aurora_symphony` (Bản Giao Hưởng Cực Quang 1314, 8.5 s — 500 xu VIP Spatial!)
/// - Scene 7: `gift_galaxy_wedding`  (Hôn Lễ Ngân Hà, 12.0 s — 500 xu VIP Global Server!)
///
/// Performance architecture:
/// - Bounded LRU pre-baked backdrop plates via [VfxPlateLruCache] (1-blit).
/// - Zero per-frame `MaskFilter.blur` or offscreen `saveLayer`.
/// - All sparks, bioluminescent droplets, petals, starlight & fireworks batched
///   in ONE GPU `SpriteBatch.flush()` (`drawRawAtlas`) call per frame.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

// =============================================================================
// STORYBOARD 4: Đêm Biển Phát Quang & Lửa Trại Đôi (8.0 s)
// =============================================================================
class BiolumCampScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(240);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.96;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    final seaY = h * 0.62;
    // Starry coastal twilight sky
    c.drawRect(
      Rect.fromLTWH(0, 0, w, seaY + 10 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, seaY),
          const [Color(0xDD070E26), Color(0xCC122854), Color(0xBB19446C)],
          const [0.0, 0.52, 1.0],
        ),
    );
    // Crisp starfield
    final starP = Paint()..color = const Color(0xD8E8F8FF);
    for (var i = 0; i < 42; i++) {
      c.drawCircle(Offset(w * hash(i + 3), h * 0.52 * hash(i + 17)), (0.8 + 1.4 * hash(i + 29)) * sc, starP);
    }
    // Dark velvet beach & bioluminescent ocean
    c.drawRect(
      Rect.fromLTWH(0, seaY, w, h - seaY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, seaY),
          Offset(w * 0.5, h),
          const [Color(0xCC0D466E), Color(0xAA16263A), Color(0x440C101E)],
          const [0.0, 0.52, 1.0],
        ),
    );
    // White canvas A-frame tent silhouette on sandy beach
    final tent = Path()
      ..moveTo(w * 0.50, h * 0.36)
      ..lineTo(w * 0.24, h * 0.64)
      ..lineTo(w * 0.76, h * 0.64)
      ..close();
    c.drawPath(
      tent,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, h * 0.36),
          Offset(w * 0.5, h * 0.64),
          const [Color(0xFFEAF2FF), Color(0xFF98AECB)],
        ),
    );
    // Fairy-light string along tent roofline
    final fairyP = Paint()..color = const Color(0xFFFFE588);
    for (var i = 0; i <= 6; i++) {
      final u = i / 6.0;
      c.drawCircle(Offset(lerp(w * 0.50, w * 0.24, u), lerp(h * 0.36, h * 0.64, u)), 2.5 * sc, fairyP);
      c.drawCircle(Offset(lerp(w * 0.50, w * 0.76, u), lerp(h * 0.36, h * 0.64, u)), 2.5 * sc, fairyP);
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
    final sec = t * 8.0;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('biolum_camp', size);
      if (bg == null) VfxPlateLruCache.scheduleWebBake('biolum_camp', size, _bakeBackdrop);
    } else {
      bg = VfxPlateLruCache.ensure('biolum_camp', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    // 1. Bioluminescent cyan-blue rolling ocean wave crest (0.0s - 8.0s)
    final waveSlide = math.sin(sec * 1.4) * 16 * sc;
    final waveY = h * 0.64 - waveSlide * 0.35;
    final wavePath = Path()..moveTo(0, waveY + 10 * sc);
    for (var x = 0; x <= 12; x++) {
      final wx = x / 12.0 * w;
      final wy = waveY + math.sin(x * 0.9 + sec * 2.4) * 8 * sc;
      wavePath.lineTo(wx, wy);
    }
    wavePath
      ..lineTo(w, h * 0.78)
      ..lineTo(0, h * 0.78)
      ..close();
    canvas.drawPath(
      wavePath,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(0, waveY - 6 * sc),
          Offset(0, h * 0.78),
          const [Color(0x6640E8FF), Color(0x221088CC), Color(0x001088CC)],
          const [0.0, 0.52, 1.0],
        ),
    );
    // Bioluminescent sparkles along wave foam
    final bioCount = GiftDensityGovernor.instance.scale(34);
    for (var i = 0; i < bioCount; i++) {
      final bx = w * (0.06 + 0.88 * hash(i + 5));
      final by = waveY + math.sin((bx / w) * 10 + sec * 2.4) * 8 * sc + hash(i + 13) * 18 * sc;
      _batch.addColor(bx, by, (4.5 + 4 * hash(i + 23)) * sc, const Color(0xFF66F4FF), 0.72 + 0.28 * math.sin(sec * 5 + i), tile: VfxGlowSprites.tileOrb);
    }

    // 2. Tent curtains part (1.8s - 4.2s) revealing avatar_sender & avatar_receiver inside warm tent!
    final openT = Curves.easeOutCubic.transform(((sec - 1.5) / 1.4).clamp(0.0, 1.0));
    final tentCenter = Offset(w * 0.50, h * 0.53);
    if (openT > 0.05) {
      softGlow(canvas, tentCenter, 82 * sc, 64 * sc, const Color(0xFFFFB24E), 0.44 * openT);
      final avAlpha = openT * (1.0 - smoothstep(6.9, 7.9, sec));
      paintAvatarMedallion(canvas, tentCenter.translate(-21 * sc, 0), 18 * sc, avatarUrl: ctx?.senderAvatarUrl, initials: ctx?.senderInitials ?? 'B', rimColor: const Color(0xFFFFD878), alpha: avAlpha);
      paintAvatarMedallion(canvas, tentCenter.translate(21 * sc, 0), 18 * sc, avatarUrl: ctx?.receiverAvatarUrl, initials: ctx?.receiverInitials ?? 'DJ', rimColor: const Color(0xFF6CEEFF), alpha: avAlpha);
    }

    // 3. Warm amber crystal campfire in front of tent + rising spiral heart sparks (4.2s - 6.5s)
    final firePos = Offset(w * 0.50, h * 0.62);
    final fireScale = smoothstep(1.6, 2.5, sec) * (1.0 - smoothstep(7.0, 8.0, sec));
    if (fireScale > 0.02) {
      softGlow(canvas, firePos, 68 * sc, 54 * sc, const Color(0xFFFF8C32), 0.52 * fireScale);
      final flicker = 1.0 + 0.12 * math.sin(sec * 18.0);
      canvas.drawOval(
        Rect.fromCenter(center: firePos.translate(0, -8 * sc), width: 22 * sc * fireScale, height: 32 * sc * fireScale * flicker),
        pooledPaint()..color = const Color(0xEEFFBA44),
      );
      final sparkCount = GiftDensityGovernor.instance.scale(56);
      final heartForm = smoothstep(3.8, 5.2, sec) * (1.0 - smoothstep(6.6, 7.6, sec));
      for (var i = 0; i < sparkCount; i++) {
        final ph = (sec * 0.55 + hash(i + 11)) % 1.0;
        final sx = firePos.dx + math.sin(ph * 6.0 + i) * 32 * sc;
        final sy = firePos.dy - ph * h * 0.34;
        final u = (i / sparkCount) * math.pi * 2;
        final hx = w * 0.50 + 16 * math.pow(math.sin(u), 3) * 5.0 * sc;
        final hy = h * 0.25 - (13 * math.cos(u) - 5 * math.cos(2 * u) - 2 * math.cos(3 * u) - math.cos(4 * u)) * 4.5 * sc;
        _batch.addColor(
          lerp(sx, hx, heartForm),
          lerp(sy, hy, heartForm),
          (5.5 + 4 * hash(i + 31)) * sc,
          i.isEven ? const Color(0xFFFFAD48) : const Color(0xFF72EEFF),
          fireScale * 0.88,
          tile: VfxGlowSprites.tileEmber,
        );
      }
    }

    // Calligraphy blessing
    final textAlpha = smoothstep(4.0, 4.6, sec) * (1.0 - smoothstep(7.0, 7.9, sec));
    if (textAlpha > 0.02) {
      final sName = ctx?.shortSender(10) ?? 'Bạn';
      final rName = ctx?.shortReceiver(10) ?? 'DJ';
      final aStep = (textAlpha * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|${w.round()}|$aStep';
      if (_paraKey != key) {
        _paraKey = key;
        _para = buildVfxParagraph(
          '$sName thắp lửa đêm biển cùng $rName 🔥',
          maxWidth: w * 0.84,
          fontSize: 14.5 * sc,
          color: withA(const Color(0xFFFFF4DC), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xAAFF9A3C), quantA),
        );
      }
      if (_para != null) {
        final ty = h * 0.14;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.82, height: _para!.height + 12 * sc),
            Radius.circular(18 * sc),
          ),
          pooledPaint()..color = withA(const Color(0xB80E182C), textAlpha),
        );
        canvas.drawParagraph(_para!, Offset(w * 0.09, ty));
      }
    }
    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 5: Chuyến Tàu Đêm Xuyên Mây (9.0 s)
// =============================================================================
class CloudTrainScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(240);
  ui.Paragraph? _ticketPara;
  String _ticketKey = '';

  @override
  double get vignetteRadius => 0.96;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    // Violet-gold sunset twilight sea of clouds
    c.drawRect(
      Offset.zero & Size(w, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h),
          const [Color(0xDD111032), Color(0xCC3B2060), Color(0xBB964C7E), Color(0x55E29C84)],
          const [0.0, 0.42, 0.74, 1.0],
        ),
    );
    // Giant glowing crescent/full moon at top right
    final moonPos = Offset(w * 0.80, h * 0.18);
    c.drawCircle(
      moonPos,
      78 * sc,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(moonPos, 78 * sc, const [Color(0x88FFF0C2), Color(0x28FFB298), Color(0x00000000)], const [0.0, 0.52, 1.0]),
    );
    c.drawCircle(moonPos, 32 * sc, Paint()..color = const Color(0xFFFFF6D6));
    // Sculpted violet cloud billows along bottom/mid horizon
    for (final cl in const [
      (0.14, 0.58, 72.0, Color(0xAA784A8C)),
      (0.44, 0.62, 86.0, Color(0xAA9E609C)),
      (0.76, 0.56, 78.0, Color(0xAA784A8C)),
      (0.92, 0.64, 62.0, Color(0xAA5A3674)),
    ]) {
      c.drawCircle(
        Offset(w * cl.$1, h * cl.$2),
        cl.$3 * sc,
        Paint()
          ..shader = ui.Gradient.radial(Offset(w * cl.$1, h * cl.$2), cl.$3 * sc, [cl.$4, const Color(0x00000000)]),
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
    final sec = t * 9.0;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('cloud_train', size);
      if (bg == null) VfxPlateLruCache.scheduleWebBake('cloud_train', size, _bakeBackdrop);
    } else {
      bg = VfxPlateLruCache.ensure('cloud_train', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    final sName = ctx?.shortSender(10) ?? 'Bạn';
    final rName = ctx?.shortReceiver(10) ?? 'DJ';

    // Beat 1 (0.0 - 2.2s): Vintage ink-blue & brass ticket punched by golden beam!
    if (sec < 2.5) {
      final tkAlpha = smoothstep(0.0, 0.4, sec) * (1.0 - smoothstep(1.9, 2.5, sec));
      final spin = lerp(-0.18, 0.0, Curves.easeOutBack.transform((sec / 0.8).clamp(0.0, 1.0)));
      final center = Offset(w * 0.50, h * 0.36);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(spin);
      final tkRect = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 220 * sc, height: 86 * sc), Radius.circular(12 * sc));
      canvas.drawRRect(tkRect, pooledPaint()..color = withA(const Color(0xEE18264E), tkAlpha));
      canvas.drawRRect(
        tkRect,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * sc
          ..color = withA(const Color(0xFFFFD878), tkAlpha),
      );
      final aStep = (tkAlpha * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|${w.round()}|$aStep';
      if (_ticketKey != key) {
        _ticketKey = key;
        _ticketPara = buildVfxParagraph(
          '$sName → $rName  •  VÉ #5200',
          maxWidth: 196 * sc,
          fontSize: 13.0 * sc,
          color: withA(const Color(0xFFFFF4D2), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0x99FFD878), quantA),
        );
      }
      if (_ticketPara != null) {
        canvas.drawParagraph(_ticketPara!, Offset(-98 * sc, -_ticketPara!.height * 0.5));
      }
      // Golden punch beam sweeping horizontally across ticket at 1.2s
      if (sec >= 1.0 && sec <= 1.8) {
        final bx = lerp(-120.0, 120.0, (sec - 1.0) / 0.8) * sc;
        streak(canvas, Offset(bx, -50 * sc), Offset(bx, 50 * sc), 4.0 * sc, const Color(0xFFFFEE9C), 0.95);
      }
      canvas.restore();
    }

    // Starlight viaduct rail curving from bottom-left to top-right moon
    final p0 = Offset(-w * 0.12, h * 0.64);
    final p1 = Offset(w * 0.32, h * 0.42);
    final p2 = Offset(w * 0.62, h * 0.38);
    final p3 = Offset(w * 0.84, h * 0.18);
    final railAlpha = smoothstep(1.5, 2.5, sec) * (1.0 - smoothstep(7.8, 8.9, sec));
    if (railAlpha > 0.02) {
      final rail = Path()
        ..moveTo(p0.dx, p0.dy)
        ..cubicTo(p1.dx, p1.dy, p2.dx, p2.dy, p3.dx, p3.dy);
      canvas.drawPath(
        rail,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2 * sc
          ..color = withA(const Color(0xFFFFDE92), railAlpha * 0.72),
      );
    }

    // Beat 2->4 (2.0 - 8.6s): Glass & brass steam train glides along the viaduct!
    if (sec >= 1.8) {
      final trainT = ((sec - 1.8) / 6.8).clamp(0.0, 1.0);
      final u = 1.0 - trainT;
      final tPos = p0 * (u * u * u) + p1 * (3 * u * u * trainT) + p2 * (3 * u * trainT * trainT) + p3 * (trainT * trainT * trainT);
      final trainFade = 1.0 - smoothstep(0.84, 1.0, trainT);

      softGlow(canvas, tPos, 110 * sc, 72 * sc, const Color(0xFFFFC978), 0.45 * trainFade);

      canvas.save();
      canvas.translate(tPos.dx, tPos.dy);
      canvas.rotate(-0.34);
      canvas.scale(sc, sc);
      // Locomotive + VIP dome carriage
      final body = RRect.fromRectAndRadius(const Rect.fromLTWH(-72, -26, 138, 36), const Radius.circular(10));
      canvas.drawRRect(
        body,
        pooledPaint()
          ..shader = ui.Gradient.linear(const Offset(0, -26), const Offset(0, 10), [withA(const Color(0xFF72D8FF), trainFade), withA(const Color(0xFF283A6E), trainFade)]),
      );
      canvas.drawRRect(
        body,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = withA(const Color(0xFFFFDF86), trainFade),
      );
      // Chimney & glowing brass wheels
      canvas.drawRect(const Rect.fromLTWH(38, -42, 12, 18), pooledPaint()..color = withA(const Color(0xFFFFC862), trainFade));
      for (final wx in const [-52.0, -22.0, 14.0, 44.0]) {
        canvas.drawCircle(Offset(wx, 12), 8, pooledPaint()..color = withA(const Color(0xFFFFE598), trainFade));
      }
      canvas.restore();

      // Dual avatars visible inside glowing VIP dome carriage (mid-climax 4.5s - 7.6s)
      final domeAlpha = smoothstep(3.2, 4.0, sec) * (1.0 - smoothstep(7.4, 8.4, sec));
      if (domeAlpha > 0.02) {
        paintAvatarMedallion(canvas, tPos.translate(-22 * sc, -14 * sc), 17 * sc, avatarUrl: ctx?.senderAvatarUrl, initials: ctx?.senderInitials ?? 'B', rimColor: const Color(0xFFFFE088), alpha: domeAlpha);
        paintAvatarMedallion(canvas, tPos.translate(16 * sc, -24 * sc), 17 * sc, avatarUrl: ctx?.receiverAvatarUrl, initials: ctx?.receiverInitials ?? 'DJ', rimColor: const Color(0xFFFFA8CC), alpha: domeAlpha);
      }

      // Rose-gold stardust exhaust plume trailing along viaduct
      final smokeCount = GiftDensityGovernor.instance.scale(72);
      for (var i = 0; i < smokeCount; i++) {
        final lag = (trainT - i * 0.006).clamp(0.0, 1.0);
        final lu = 1.0 - lag;
        final lp = p0 * (lu * lu * lu) + p1 * (3 * lu * lu * lag) + p2 * (3 * lu * lag * lag) + p3 * (lag * lag * lag);
        final jx = (hash(i + 5) - 0.5) * 44 * sc;
        final jy = -i * 0.8 * sc + (hash(i + 19) - 0.5) * 32 * sc;
        final a = (1.0 - i / smokeCount) * trainFade * 0.85;
        _batch.addColor(
          lp.dx + jx,
          lp.dy + jy,
          (6 + 6 * hash(i + 37)) * sc,
          i.isEven ? const Color(0xFFFFB2CE) : const Color(0xFFFFE596),
          a,
          tile: i % 3 == 0 ? VfxGlowSprites.tileMist : VfxGlowSprites.tileStar,
        );
      }
    }
    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 6 (500 XU VIP): Bản Giao Hưởng Cực Quang — Dây Tơ Ánh Sáng 1314 (8.5 s)
// =============================================================================
class AuroraSymphonyScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(260);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.96;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    // Starry arctic twilight sky (subtle transparency in bottom chat area)
    c.drawRect(
      Offset.zero & Size(w, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h),
          const [Color(0xDD060D24), Color(0xCC121B42), Color(0x77161838), Color(0x220B0D1C)],
          const [0.0, 0.45, 0.72, 1.0],
        ),
    );
    final starP = Paint()..color = const Color(0xE8F0FAFF);
    for (var i = 0; i < 54; i++) {
      c.drawCircle(Offset(w * hash(i + 9), h * 0.56 * hash(i + 23)), (0.7 + 1.5 * hash(i + 41)) * sc, starP);
    }
    // Distant silhouetted snow mountain ridge at horizon
    final mtn = Path()
      ..moveTo(0, h * 0.62)
      ..lineTo(w * 0.18, h * 0.52)
      ..lineTo(w * 0.36, h * 0.58)
      ..lineTo(w * 0.55, h * 0.50)
      ..lineTo(w * 0.78, h * 0.57)
      ..lineTo(w, h * 0.53)
      ..lineTo(w, h * 0.65)
      ..lineTo(0, h * 0.65)
      ..close();
    c.drawPath(mtn, Paint()..color = const Color(0xAA0A1228));
  }

  @override
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 8.5;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('aurora_symphony', size);
      if (bg == null) VfxPlateLruCache.scheduleWebBake('aurora_symphony', size, _bakeBackdrop);
    } else {
      bg = VfxPlateLruCache.ensure('aurora_symphony', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    // 1. Audio-reactive Emerald, Lavender & Rose Aurora Borealis Ribbons across upper sky
    final audioAmp = (ctx?.audioLevel ?? 0.0).clamp(0.0, 1.0);
    final pulse = 0.85 + 0.15 * math.sin(sec * 5.2) + audioAmp * 0.42;
    for (var band = 0; band < 3; band++) {
      final path = Path();
      final baseY = h * (0.14 + band * 0.065);
      path.moveTo(0, baseY);
      for (var k = 1; k <= 12; k++) {
        final x = w * k / 12.0;
        final y = baseY + math.sin(k * 0.65 + sec * (1.4 + band * 0.35) + band) * (24 + audioAmp * 14) * sc;
        path.lineTo(x, y);
      }
      final col = band == 0
          ? const Color(0xFF52FFB8)
          : (band == 1 ? const Color(0xFFB488FF) : const Color(0xFFFF90CC));
      canvas.drawPath(
        path,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = (28 - band * 5) * sc * pulse
          ..color = withA(col, (0.24 + audioAmp * 0.18).clamp(0.0, 0.5)),
      );
      canvas.drawPath(
        path,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = (6 - band + audioAmp * 2.5) * sc
          ..color = withA(col, (0.65 + audioAmp * 0.25).clamp(0.0, 0.95)),
      );
    }
    // Vertical aurora light pillars shimmer across the northern horizon
    for (var p = 0; p < 8; p++) {
      final px = w * (0.08 + p * 0.12) + math.sin(sec * 1.1 + p) * 14 * sc;
      final ph = (68 + 26 * math.sin(sec * 2.4 + p * 1.7) + audioAmp * 34) * sc;
      streak(
        canvas,
        Offset(px, h * 0.08),
        Offset(px, h * 0.08 + ph),
        (10.0 + audioAmp * 4.0) * sc,
        p.isEven ? const Color(0xFF52FFB8) : const Color(0xFFC096FF),
        (0.16 + audioAmp * 0.18).clamp(0.0, 0.42),
      );
    }

    // 2. SPATIAL ROOM GIFT: Read exact (x, y) coordinates of sender & receiver seats!
    final center = Offset(w * 0.50, h * 0.35);
    final rawS = (ctx?.senderOffset != null && ctx!.senderOffset!.isFinite)
        ? ctx.senderOffset!
        : Offset(w * 0.20, h * 0.44);
    final rawR = (ctx?.receiverOffset != null && ctx!.receiverOffset!.isFinite)
        ? ctx.receiverOffset!
        : Offset(w * 0.80, h * 0.30);
    final sSeat = Offset(rawS.dx.clamp(w * 0.08, w * 0.92), rawS.dy.clamp(h * 0.12, h * 0.68));
    final rSeat = Offset(rawR.dx.clamp(w * 0.08, w * 0.92), rawR.dy.clamp(h * 0.12, h * 0.68));

    // Beat 2 (1.6 - 4.0s): Gold & Ruby Bezier light ribbons shoot from the two seats & converge!
    if (sec >= 1.4) {
      final beamT = Curves.easeInOutCubic.transform(((sec - 1.4) / 2.2).clamp(0.0, 1.0));
      final beamFade = 1.0 - smoothstep(6.8, 8.4, sec);
      final ctrlS = Offset((sSeat.dx + center.dx) * 0.5, math.min(sSeat.dy, center.dy) - 65 * sc);
      final ctrlR = Offset((rSeat.dx + center.dx) * 0.5, math.min(rSeat.dy, center.dy) - 65 * sc);

      Offset evalQuad(Offset a, Offset b, Offset c, double u) {
        final v = 1.0 - u;
        return a * (v * v) + b * (2 * v * u) + c * (u * u);
      }

      // Draw progressive glowing Bezier particles
      const steps = 26;
      for (var i = 0; i < steps; i++) {
        final u = (i / (steps - 1)) * beamT;
        final ps = evalQuad(sSeat, ctrlS, center, u);
        final pr = evalQuad(rSeat, ctrlR, center, u);
        final sz = (5.0 + 4.0 * (i / steps)) * sc;
        _batch.addColor(ps.dx, ps.dy, sz, const Color(0xFFFFDE72), beamFade * 0.9, tile: VfxGlowSprites.tileOrb);
        _batch.addColor(pr.dx, pr.dy, sz, const Color(0xFFFF7AA8), beamFade * 0.9, tile: VfxGlowSprites.tileOrb);
      }
      final headS = evalQuad(sSeat, ctrlS, center, beamT);
      final headR = evalQuad(rSeat, ctrlR, center, beamT);
      softGlow(canvas, headS, 32 * sc, 32 * sc, const Color(0xFFFFE588), 0.75 * beamFade);
      softGlow(canvas, headR, 32 * sc, 32 * sc, const Color(0xFFFF88B8), 0.75 * beamFade);
    }

    // Beat 3 (3.6 - 7.5s): Crystal Lotus Burst + Twin Rings framing both avatars!
    if (sec >= 3.5) {
      final burstT = Curves.easeOutBack.transform(((sec - 3.5) / 0.8).clamp(0.0, 1.0));
      final climaxAlpha = burstT * (1.0 - smoothstep(7.2, 8.5, sec));
      softGlow(canvas, center, 138 * sc, 138 * sc, const Color(0xFF72FFDA), 0.42 * climaxAlpha);

      // Rotating crystal lotus petals
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(sec * 0.45);
      canvas.scale(burstT * sc, burstT * sc);
      for (var k = 0; k < 8; k++) {
        canvas.rotate(math.pi / 4);
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(0, -34), width: 18, height: 48),
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..color = withA(k.isEven ? const Color(0xFF8CFFE0) : const Color(0xFFD8B0FF), climaxAlpha * 0.48),
        );
      }
      canvas.restore();

      // Interlocking Golden & Sapphire Symphony Rings + impact harmonic shockwave
      if (sec >= 3.5 && sec < 4.9) {
        final waveT = ((sec - 3.5) / 1.4).clamp(0.0, 1.0);
        _batch.addColor(center.dx, center.dy, (44 + waveT * 145) * sc, const Color(0xFF7EFFCE), (1.0 - waveT) * 0.72, tile: VfxGlowSprites.tileRing);
      }
      canvas.drawCircle(
        center.translate(-14 * sc, 0),
        38 * sc * burstT,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 * sc
          ..color = withA(const Color(0xFFFFE27A), climaxAlpha),
      );
      canvas.drawCircle(
        center.translate(14 * sc, 0),
        38 * sc * burstT,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 * sc
          ..color = withA(const Color(0xFFFF98CC), climaxAlpha),
      );

      paintAvatarMedallion(canvas, center.translate(-22 * sc, 0), 21 * sc, avatarUrl: ctx?.senderAvatarUrl, initials: ctx?.senderInitials ?? 'B', rimColor: const Color(0xFFFFE27A), alpha: climaxAlpha);
      paintAvatarMedallion(canvas, center.translate(22 * sc, 0), 21 * sc, avatarUrl: ctx?.receiverAvatarUrl, initials: ctx?.receiverInitials ?? 'DJ', rimColor: const Color(0xFFFF98CC), alpha: climaxAlpha);

      // Sparkling aurora crystal dust
      final dustCount = GiftDensityGovernor.instance.scale(56);
      for (var i = 0; i < dustCount; i++) {
        final a = hash(i + 5) * math.pi * 2 + sec * 0.8;
        final r = (48 + 95 * hash(i + 17)) * sc;
        _batch.addColor(
          center.dx + math.cos(a) * r,
          center.dy + math.sin(a) * r * 0.68,
          (5 + 4 * hash(i + 31)) * sc,
          i % 3 == 0 ? const Color(0xFF7EFFCE) : (i.isEven ? const Color(0xFFD4A8FF) : const Color(0xFFFFE288)),
          climaxAlpha * 0.85,
          tile: VfxGlowSprites.tileStar,
        );
      }

      // Calligraphy title
      final sName = ctx?.shortSender(11) ?? 'Bạn';
      final rName = ctx?.shortReceiver(11) ?? 'DJ';
      final aStep = (climaxAlpha * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|${w.round()}|$aStep';
      if (_paraKey != key) {
        _paraKey = key;
        _para = buildVfxParagraph(
          'Bản giao hưởng 1314: $sName ♥ $rName',
          maxWidth: w * 0.86,
          fontSize: 15.0 * sc,
          color: withA(const Color(0xFFFFF8E8), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xBB72FFDA), quantA),
        );
      }
      if (_para != null) {
        final ty = center.dy + 68 * sc;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.84, height: _para!.height + 12 * sc),
            Radius.circular(18 * sc),
          ),
          pooledPaint()..color = withA(const Color(0xC20E1432), climaxAlpha),
        );
        canvas.drawParagraph(_para!, Offset(w * 0.08, ty));
      }
    }

    _batch.flush(canvas);
  }
}

// =============================================================================
// STORYBOARD 7 (500 XU VIP GLOBAL): Hôn Lễ Ngân Hà — Lâu Đài Ánh Sáng (12.0 s)
// =============================================================================
class GalaxyWeddingScene extends VfxScene {
  final SpriteBatch _batch = SpriteBatch(260);
  ui.Paragraph? _para;
  String _paraKey = '';

  @override
  double get vignetteRadius => 0.96;

  static void _bakeBackdrop(Canvas c, double w, double h) {
    final sc = w / 390.0;
    // Cinema royal rose-violet galaxy backdrop
    c.drawRect(
      Offset.zero & Size(w, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h),
          const [Color(0xEE0B0820), Color(0xDD2A144C), Color(0xAA4D1C5C), Color(0x33160A28)],
          const [0.0, 0.38, 0.68, 1.0],
        ),
    );
    // Rose-violet nebula clouds
    for (final nb in const [
      (0.24, 0.24, 96.0, Color(0x44FF88CC)),
      (0.76, 0.26, 96.0, Color(0x448E78FF)),
      (0.50, 0.44, 120.0, Color(0x38FFD892)),
    ]) {
      c.drawCircle(
        Offset(w * nb.$1, h * nb.$2),
        nb.$3 * sc,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(Offset(w * nb.$1, h * nb.$2), nb.$3 * sc, [nb.$4, const Color(0x00000000)]),
      );
    }
    // Floating Crystal Palace silhouette in center-top
    final px = w * 0.50;
    final py = h * 0.42;
    final castleP = Paint()
      ..shader = ui.Gradient.linear(
        Offset(px, py - 115 * sc),
        Offset(px, py + 15 * sc),
        const [Color(0xEEFFF8FF), Color(0xCCCFB8FF), Color(0xAA785AA8)],
        const [0.0, 0.52, 1.0],
      );
    final rimP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * sc
      ..color = const Color(0xEEFFE49A);
    // Central grand spire + side towers + palace arch
    for (final t in const [(-44.0, 74.0, 20.0), (44.0, 74.0, 20.0), (0.0, 112.0, 32.0)]) {
      final tx = px + t.$1 * sc;
      final th = t.$2 * sc;
      final tw = t.$3 * sc;
      final body = Rect.fromLTWH(tx - tw * 0.5, py - th * 0.6, tw, th * 0.65);
      c.drawRect(body, castleP);
      c.drawRect(body, rimP);
      final spire = Path()
        ..moveTo(tx, py - th)
        ..lineTo(tx - tw * 0.58, py - th * 0.6)
        ..lineTo(tx + tw * 0.58, py - th * 0.6)
        ..close();
      c.drawPath(spire, castleP);
      c.drawPath(spire, rimP);
    }
    // Main palace courtyard wall & golden arch
    final hall = RRect.fromRectAndRadius(Rect.fromLTWH(px - 62 * sc, py - 34 * sc, 124 * sc, 42 * sc), Radius.circular(6 * sc));
    c.drawRRect(hall, castleP);
    c.drawRRect(hall, rimP);
    // Warm golden glowing palace windows
    final winP = Paint()..color = const Color(0xFFFFEE9C);
    for (final wx in const [-44.0, -26.0, 26.0, 44.0]) {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(px + wx * sc, py - 14 * sc), width: 7 * sc, height: 12 * sc), Radius.circular(3 * sc)),
        winP,
      );
    }
    c.drawArc(Rect.fromCenter(center: Offset(px, py + 8 * sc), width: 28 * sc, height: 34 * sc), math.pi, math.pi, true, Paint()..color = const Color(0xFFFFE598));
  }

  @override
  void paint(Canvas canvas, Size size, double t) => paintWithContext(canvas, size, t, null);

  @override
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t * 12.0;
    _batch.clear();

    ui.Image? bg;
    if (kIsWeb) {
      bg = VfxPlateLruCache.peek('galaxy_wedding', size);
      if (bg == null) VfxPlateLruCache.scheduleWebBake('galaxy_wedding', size, _bakeBackdrop);
    } else {
      bg = VfxPlateLruCache.ensure('galaxy_wedding', size, _bakeBackdrop);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.low,
      );
    }

    final gateCenter = Offset(w * 0.50, h * 0.42);

    // Beat 1 (0.0 - 2.4s): Rotating golden Zodiac Wheel + unrolling starlight aisle carpet
    final zodiacAlpha = smoothstep(0.0, 0.7, sec) * (1.0 - smoothstep(10.5, 11.9, sec));
    if (zodiacAlpha > 0.02) {
      canvas.save();
      canvas.translate(gateCenter.dx, gateCenter.dy - 14 * sc);
      canvas.rotate(sec * 0.25);
      final zP = pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * sc
        ..color = withA(const Color(0xFFFFDF84), zodiacAlpha * 0.78);
      canvas.drawCircle(Offset.zero, 118 * sc, zP);
      canvas.drawCircle(Offset.zero, 98 * sc, zP..strokeWidth = 1.1 * sc);
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi / 6.0;
        canvas.drawLine(Offset(math.cos(a) * 98 * sc, math.sin(a) * 98 * sc), Offset(math.cos(a) * 118 * sc, math.sin(a) * 118 * sc), zP);
      }
      canvas.restore();

      // Starlight aisle carpet unrolling bottom -> gate
      final carpetT = smoothstep(0.4, 2.2, sec);
      final carpetPath = Path()
        ..moveTo(w * 0.50 - 24 * sc, lerp(h * 0.72, gateCenter.dy + 12 * sc, carpetT))
        ..lineTo(w * 0.50 + 24 * sc, lerp(h * 0.72, gateCenter.dy + 12 * sc, carpetT))
        ..lineTo(w * 0.50 + 68 * sc, h * 0.72)
        ..lineTo(w * 0.50 - 68 * sc, h * 0.72)
        ..close();
      canvas.drawPath(
        carpetPath,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(w * 0.5, gateCenter.dy),
            Offset(w * 0.5, h * 0.72),
            [withA(const Color(0x88FFE698), zodiacAlpha), withA(const Color(0x33FF96D0), zodiacAlpha), const Color(0x00000000)],
            const [0.0, 0.52, 1.0],
          ),
      );
    }

    // Beat 2 (2.2 - 5.8s): Twin luminous swans pulling a crystal carriage sweeping into the palace gate
    if (sec >= 2.0 && sec < 9.8) {
      final rideT = Curves.easeOutCubic.transform(((sec - 2.0) / 3.6).clamp(0.0, 1.0));
      final carPos = Offset(
        lerp(w * 0.14, gateCenter.dx, rideT),
        lerp(h * 0.58, gateCenter.dy + 26 * sc, rideT) - math.sin(rideT * math.pi) * 26 * sc,
      );
      final carFade = 1.0 - smoothstep(8.8, 9.8, sec);
      softGlow(canvas, carPos, 86 * sc, 54 * sc, const Color(0xFFFFC6EB), 0.45 * carFade);

      // Crystal carriage + twin swans
      canvas.save();
      canvas.translate(carPos.dx, carPos.dy);
      canvas.scale(sc * (0.65 + 0.35 * rideT), sc * (0.65 + 0.35 * rideT));
      canvas.drawOval(Rect.fromCenter(center: const Offset(-14, -4), width: 52, height: 34), pooledPaint()..color = withA(const Color(0xCCE8F4FF), carFade));
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(-14, -4), width: 52, height: 34),
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = withA(const Color(0xFFFFE088), carFade),
      );
      canvas.drawCircle(const Offset(-28, 16), 9, pooledPaint()..style = PaintingStyle.stroke..strokeWidth = 2.2..color = withA(const Color(0xFFFFE088), carFade));
      canvas.drawCircle(const Offset(2, 16), 9, pooledPaint()..style = PaintingStyle.stroke..strokeWidth = 2.2..color = withA(const Color(0xFFFFE088), carFade));
      // Twin luminous swans in front
      for (final sy in const [-8.0, 4.0]) {
        canvas.drawPath(
          Path()
            ..moveTo(24, sy + 8)
            ..quadraticBezierTo(38, sy - 6, 46, sy - 14)
            ..quadraticBezierTo(52, sy - 10, 44, sy - 4),
          pooledPaint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 3.2
            ..color = withA(const Color(0xFFFFFFFF), carFade),
        );
      }
      canvas.restore();
    }

    // Beat 3 (5.5 - 10.2s): Royal coronation! Twin golden crowns + dual avatars + 3-wave fireworks + pearl ribbon!
    if (sec >= 5.2) {
      final crownEnv = smoothstep(5.2, 6.0, sec) * (1.0 - smoothstep(9.8, 11.4, sec));
      final sPos = gateCenter.translate(-28 * sc, 24 * sc);
      final rPos = gateCenter.translate(28 * sc, 24 * sc);

      paintAvatarMedallion(canvas, sPos, 22 * sc, avatarUrl: ctx?.senderAvatarUrl, initials: ctx?.senderInitials ?? 'B', rimColor: const Color(0xFFFFE07A), alpha: crownEnv);
      paintAvatarMedallion(canvas, rPos, 22 * sc, avatarUrl: ctx?.receiverAvatarUrl, initials: ctx?.receiverInitials ?? 'DJ', rimColor: const Color(0xFFFFA8DC), alpha: crownEnv);

      // Rotating twin diamond wedding rings uniting both avatars
      final ringP = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * sc
        ..color = withA(const Color(0xFFFFEE96), crownEnv * 0.85);
      canvas.drawCircle(sPos, 28 * sc, ringP);
      canvas.drawCircle(rPos, 28 * sc, ringP..color = withA(const Color(0xFFFFB2E0), crownEnv * 0.85));
      for (var k = 0; k < 10; k++) {
        final a = k * math.pi / 5.0 + sec * 0.6;
        _batch.addColor(gateCenter.dx + math.cos(a) * 62 * sc, gateCenter.dy + 24 * sc + math.sin(a) * 28 * sc, 5.0 * sc, const Color(0xFFFFF6DE), crownEnv * 0.88, tile: VfxGlowSprites.tileOrb);
      }

      // Descending golden crowns above both avatars
      final dropY = lerp(-24.0, -29.0, Curves.easeOutBack.transform(((sec - 5.5) / 0.9).clamp(0.0, 1.0))) * sc;
      for (final pos in [sPos, rPos]) {
        canvas.save();
        canvas.translate(pos.dx, pos.dy + dropY);
        canvas.scale(sc, sc);
        final crown = Path()
          ..moveTo(-11, 5)
          ..lineTo(-13, -7)
          ..lineTo(-5, 0)
          ..lineTo(0, -10)
          ..lineTo(5, 0)
          ..lineTo(13, -7)
          ..lineTo(11, 5)
          ..close();
        canvas.drawPath(crown, pooledPaint()..color = withA(const Color(0xFFFFDF72), crownEnv));
        canvas.restore();
      }

      // 3 synchronized champagne & peach fireworks waves above the castle spires (6.5s, 7.5s, 8.5s)
      const waves = [
        (6.3, 0.24, 0.20, Color(0xFFFFE092)),
        (7.3, 0.76, 0.20, Color(0xFFFF98CC)),
        (8.3, 0.50, 0.14, Color(0xFFFFF4D6)),
      ];
      for (final wv in waves) {
        final wt = ((sec - wv.$1) / 1.6).clamp(0.0, 1.0);
        if (wt <= 0 || wt >= 1) continue;
        final fc = Offset(w * wv.$2, h * wv.$3);
        final rayCount = GiftDensityGovernor.instance.scale(22);
        for (var k = 0; k < rayCount; k++) {
          final a = k * (math.pi * 2 / rayCount);
          final dist = Curves.easeOutCubic.transform(wt) * 68 * sc;
          final px = fc.dx + math.cos(a) * dist;
          final py = fc.dy + math.sin(a) * dist + wt * wt * 14 * sc;
          _batch.addColor(px, py, 6.5 * sc, wv.$4, (1.0 - wt) * 0.92, tile: VfxGlowSprites.tileStar);
        }
      }

      // Pearl-bordered golden ribbon with sender, receiver & room name
      final sName = ctx?.shortSender(10) ?? 'Bạn';
      final rName = ctx?.shortReceiver(10) ?? 'DJ';
      final rmName = ctx?.shortRoom(14) ?? 'Phòng Live';
      final aStep = (crownEnv * 8).round().clamp(1, 8);
      final quantA = aStep / 8.0;
      final key = '$sName|$rName|$rmName|${w.round()}|$aStep';
      if (_paraKey != key) {
        _paraKey = key;
        _para = buildVfxParagraph(
          '$sName trao Hôn Lễ Ngân Hà cho $rName tại $rmName 👑',
          maxWidth: w * 0.84,
          fontSize: 13.8 * sc,
          color: withA(const Color(0xFFFFF8EC), quantA),
          shadowColor: withA(const Color(0xCC241028), quantA),
          glowColor: withA(const Color(0xBBFFB0DA), quantA),
        );
      }
      if (_para != null) {
        final ty = gateCenter.dy + 68 * sc;
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(w * 0.5, ty + _para!.height * 0.5), width: w * 0.86, height: _para!.height + 14 * sc),
          Radius.circular(20 * sc),
        );
        canvas.drawRRect(rect, pooledPaint()..color = withA(const Color(0xCC22103A), crownEnv));
        canvas.drawRRect(
          rect,
          pooledPaint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * sc
            ..color = withA(const Color(0xFFFFE494), crownEnv),
        );
        canvas.drawParagraph(_para!, Offset(w * 0.07, ty));
      }
    }

    // Continuous crystal rose petals & diamond dust across the sky + finale slow star rain (9.5-12s)
    final dustCount = GiftDensityGovernor.instance.scale(72);
    final rainBoost = smoothstep(9.3, 10.5, sec);
    for (var i = 0; i < dustCount; i++) {
      final ph = (sec * (0.28 + 0.16 * hash(i + 5)) + hash(i * 19)) % 1.0;
      final dx = w * (0.08 + 0.84 * hash(i + 13)) + math.sin(ph * 5.0 + i) * 14 * sc;
      final dy = h * (0.06 + ph * 0.64);
      final a = smoothstep(0.0, 0.15, ph) * (1.0 - smoothstep(0.80, 1.0, ph)) * (0.55 + 0.40 * rainBoost);
      _batch.addColor(
        dx,
        dy,
        (6.0 + 4.5 * hash(i + 37)) * sc,
        i % 3 == 0 ? const Color(0xFFFFA8DC) : const Color(0xFFFFE796),
        a,
        tile: i.isEven ? VfxGlowSprites.tilePetal : VfxGlowSprites.tileStar,
        rotation: ph * 3.0 + i,
      );
    }
    _batch.flush(canvas);
  }
}
