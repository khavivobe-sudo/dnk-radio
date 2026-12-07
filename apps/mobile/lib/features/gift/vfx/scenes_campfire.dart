import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'highland_dancers.dart';
import 'highland_village_backdrop.dart';
import 'vfx_common.dart';
import 'vip_finale.dart';
import 'vip_timeline.dart';

/// Ultimate 12.0-second 4-Act Cinematic Vietnamese VIP Gift —
/// "Vũ Điệu Sao Băng (VIP)" (1,000 xu):
/// - Act I   (0.0–2.8 s): Đêm Hội Bản Làng Vùng Cao — pre-baked 1-blit hyper-detailed
///   highland village (Nhà Sàn with khau cút, moonlit terraced rice fields, bamboo
///   groves, Cồng Chiêng rack, Chum Rượu Cần, Full Moon), silky zero-blur Aurora veil,
///   drifting valley mist, swinging red eave lanterns, and poetic shooting stars.
/// - Act II  (2.8–6.2 s): Múa Xòe / Xoang Bên Lửa Trại & Mưa Sao Băng — organic
///   5-layer slow-motion sinuous bonfire, 10 anatomically sculpted highland ethnic
///   dancers (women, men, Khèn Mông player, village elder, 2 children in ethnic dress)
///   gliding in velvety slow-motion Múa Xòe wave, rising embers & meteors.
/// - Act III (6.2–8.8 s): Ngàn Hoa Đăng Thăng Thiên — 320/130 sky lanterns lifting
///   from the highland village + twin smooth phoenix ribbons via [VipFinale].
/// - Act IV  (8.8–12.0 s): Hào Khí Việt Nam — pre-baked 1-blit Trống Đồng Đông Sơn +
///   Cồng Chiêng mandala rotating behind the sculpted iconic S-shaped Việt Nam map,
///   Đảo Phú Quốc, Hà Nội 5-point star, Đà Nẵng & TP.HCM beacons, Hoàng Sa & Trường Sa,
///   and safe-zone caption via [VipFinale].
///
/// 60 FPS Zero-Lag Architecture:
/// - ZERO `MaskFilter.blur` in per-frame `paint()`.
/// - ZERO extra fullscreen `saveLayer` in `CampfireMeteorScene`.
/// - 1-blit pre-baked `ui.Image` Highland Village Backdrop + 1-blit Trống Đồng.
/// - All stars, embers, smoke curls, valley mist, lantern halos, and sparks
///   submitted via preallocated `drawRawAtlas` sprite batches.
class CampfireMeteorScene extends VfxScene {
  static const _fireDeep = Color(0xFFD9260C);
  static const _fireMid = Color(0xFFFF6818);
  static const _fireAmber = Color(0xFFFFB230);
  static const _fireGold = Color(0xFFFFE78E);
  static const _fireCore = Color(0xFFFFFCE8);
  static const _gold = Color(0xFFFFD674);
  static const _pearl = Color(0xFFFFF6E4);
  static const _cyan = Color(0xFF7BE8FF);
  static const _auroraMint = Color(0xFF56F0C8);
  static const _auroraViolet = Color(0xFF9F74FF);
  static const _pink = Color(0xFFFF8AC4);
  static const _crimson = Color(0xFFE02B2B);

  CampfireMeteorScene({GiftDensityGovernor? governor})
      : _gov = governor ?? GiftDensityGovernor.instance,
        finale = VipFinale(governor: governor);

  final GiftDensityGovernor _gov;

  /// Act III–IV sky-lantern vortex & Việt Nam map finale (also inspected by tests).
  final VipFinale finale;

  // Preallocated GPU sprite batches (zero per-frame allocations)
  final SpriteBatch _mistBatch = SpriteBatch(64);
  final SpriteBatch _glowBatch = SpriteBatch(360);

  // Telemetry inspected by performance budget unit tests
  int lastFrameBlurCount = 0;
  int lastFrameAtlasParticles = 0;
  bool get backdropImageReady => HighlandVillageBackdropCache.isBaked;

  static final Path _blossomPetal = Path()
    ..moveTo(0, -1)
    ..cubicTo(0.85, -0.5, 0.70, 0.55, 0, 1)
    ..cubicTo(-0.70, 0.55, -0.85, -0.5, 0, -1)
    ..close();

  @override
  double get vignetteRadius => 0.98;

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final sec = t * kVipSeconds;
    lastFrameBlurCount = 0;
    lastFrameAtlasParticles = 0;

    // Smoothly dissolve village into pure midnight cosmos right before Act IV (8.65 s).
    // Skipping Act I–II completely during Act IV avoids ghosting & saves 100% of Act I-II GPU work!
    final sceneAlpha = 1.0 - smoothstep(6.75, kVipRevealSec - 0.15, sec);

    if (sceneAlpha > 0.005) {
      final L = HighlandLayout(size);
      final buildPulse = vipBuildPulse(sec);

      // Silky cinematic Ken Burns slow push-in (1.0 -> 1.036, zero harsh snapping)
      final pushIn = Curves.easeInOutSine.transform((sec / 6.2).clamp(0.0, 1.0));
      final easeOut = smoothstep(kVipLaunchSec, kVipRevealSec - 0.15, sec);
      final camScale = 1.0 + 0.036 * pushIn * (1.0 - 0.65 * easeOut);

      // Slow velvety flame breathing pulse (never harsh strobe!)
      final fireBreath = 0.90 +
          0.06 * math.sin(sec * 2.5) +
          0.04 * math.cos(sec * 4.1) +
          0.05 * buildPulse;
      final actRamp = 0.62 + 0.38 * smoothstep(0.4, 2.8, sec);
      final fireInten = actRamp * fireBreath;

      _mistBatch.clear();
      _glowBatch.clear();

      canvas.save();
      canvas.translate(L.w * 0.5, L.h * 0.50);
      canvas.scale(camScale, camScale);
      canvas.translate(-L.w * 0.5, -L.h * 0.50);

      // 1. ONE-BLIT Hyper-Detailed Pre-Baked Highland Village Backdrop.
      // On Flutter Web (`kIsWeb`), never block Frame 0 with synchronous 132-path
      // texture baking while the Gift Drawer dismisses — render a soft twilight
      // veil immediately and bake cleanly 140 ms later on a calm frame.
      final bg = kIsWeb
          ? HighlandVillageBackdropCache.peek(size)
          : HighlandVillageBackdropCache.ensure(size);
      if (bg != null) {
        canvas.drawImageRect(
          bg,
          Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
          Offset.zero & size,
          pooledPaint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(255, 255, 255, sceneAlpha),
        );
      } else if (kIsWeb) {
        HighlandVillageBackdropCache.scheduleWebBake(size);
        softGlow(
          canvas,
          Offset(L.w * 0.5, L.h * 0.48),
          L.w * 0.58,
          L.h * 0.42,
          const Color(0xFF1A1438),
          0.78 * sceneAlpha,
          mode: BlendMode.srcOver,
        );
      }

      // 2. Silky Zero-Blur Aurora Veil + Slow Twinkling Cosmos Stars
      _paintAuroraVeil(canvas, L, sec, sceneAlpha);
      _queueTwinklingStars(L, sec, sceneAlpha);

      // 3. Dramatic Opening & Act II Slow-Motion Meteor Shower (0.20–7.4 s)
      if (sec >= 0.20 && sec < 7.4) {
        _paintSlowMotionMeteors(canvas, L, sec, buildPulse, sceneAlpha);
      }

      // 4. Drifting Mountain Mist, Moonlit Clouds & Living Village Accents
      _queueMistAndMoonClouds(L, sec, sceneAlpha);
      _mistBatch.flush(canvas, blendMode: BlendMode.srcOver);
      _mistBatch.clear();

      _paintLivingVillageAccents(canvas, L, sec, fireInten, sceneAlpha);

      // 5. Warm Golden Horizon Bloom swelling into Act III lantern ascent (5.9–8.7 s)
      if (sec >= 5.8 && sec <= 8.75) {
        final bloom = smoothstep(5.8, 7.5, sec) * sceneAlpha;
        _glowBatch.addColor(L.w * 0.5, L.h * 0.60, L.w * 0.54, _fireMid, 0.28 * bloom);
        _glowBatch.addColor(L.w * 0.5, L.h * 0.61, L.w * 0.34, _gold, 0.26 * bloom);
      }

      // 6. Gentle ambient wishing sky lanterns drifting in Acts I–II
      if (sec < 7.1) {
        _queueAmbientLanterns(L, sec, sceneAlpha);
      }

      // 7. Flush background additive glow layer BEFORE dancers & bonfire so silhouettes stay crisp
      lastFrameAtlasParticles += _glowBatch.count;
      _glowBatch.flush(canvas, blendMode: BlendMode.plus);
      _glowBatch.clear();

      // 8. 10 Anatomically Proportioned Highland Dancers + Organic 5-Layer Bonfire (Z-ordered!)
      _paintBonfireAndHighlandCircle(canvas, L, sec, fireInten, fireBreath, buildPulse, sceneAlpha);

      // 9. Flush smoke curls (srcOver) + fire embers, sparks & foreground fireflies (plus)
      lastFrameAtlasParticles += _mistBatch.count + _glowBatch.count;
      _mistBatch.flush(canvas, blendMode: BlendMode.srcOver);
      _glowBatch.flush(canvas, blendMode: BlendMode.plus);

      // 10. Foreground swaying firelit meadow grass blades + drifting highland blossom petals
      _paintForegroundGrass(canvas, L, sec, sceneAlpha);
      _paintCampfireBlossomPetals(canvas, L, sec, sceneAlpha);

      canvas.restore();
    }

    // Acts III & IV: 320/130 Sky Lanterns, Zero-Blur Phoenix Ribbons, Pre-Baked Trống Đồng & Việt Nam S-Map
    finale.paint(canvas, size, t);
  }

  // ─────────────── 1. ZERO-BLUR SILKY AURORA VEIL & STARS ───────────────

  void _paintAuroraVeil(Canvas c, HighlandLayout L, double sec, double alpha) {
    final w = L.w, h = L.h, sc = L.sc;
    const curtains = [
      (0.125, _auroraMint, 0.13, 34.0),
      (0.165, _auroraViolet, 0.11, 30.0),
    ];
    for (var cur = 0; cur < curtains.length; cur++) {
      final spec = curtains[cur];
      final baseY = h * spec.$1;
      final bandH = spec.$4 * sc;
      const steps = 20;
      final topPts = <Offset>[];
      final botPts = <Offset>[];
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = w * (0.06 + 0.88 * u);
        final env = math.sin(u * math.pi);
        final wave = math.sin(u * 4.5 + sec * 0.42 + cur * 1.6) * 12.0 * sc +
            math.cos(u * 7.2 - sec * 0.58 + cur) * 5.0 * sc;
        final y = baseY + wave;
        final half = bandH * (0.35 + 0.65 * env);
        topPts.add(Offset(x, y - half));
        botPts.add(Offset(x, y + half));
      }
      final ribbon = Path()..moveTo(topPts.first.dx, topPts.first.dy);
      for (var i = 1; i < topPts.length; i++) {
        ribbon.lineTo(topPts[i].dx, topPts[i].dy);
      }
      for (var i = botPts.length - 1; i >= 0; i--) {
        ribbon.lineTo(botPts[i].dx, botPts[i].dy);
      }
      ribbon.close();

      c.drawPath(
        ribbon,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(w * 0.5, baseY - bandH * 1.1),
            Offset(w * 0.5, baseY + bandH * 1.1),
            [
              withA(spec.$2, 0.0),
              withA(spec.$2, spec.$3 * alpha),
              withA(spec.$2, spec.$3 * 0.45 * alpha),
              withA(spec.$2, 0.0),
            ],
            const [0.0, 0.42, 0.72, 1.0],
          ),
      );
    }
  }

  void _queueTwinklingStars(HighlandLayout L, double sec, double alpha) {
    final starCount = _gov.scale(52);
    for (var i = 0; i < starCount; i++) {
      final x = L.w * (0.07 + 0.86 * hash(i + 300));
      final y = L.h * (0.06 + 0.30 * hash(i + 400));
      // Keep gentle clear aura directly on the Full Moon disc
      if ((Offset(x, y) - L.moonCenter).distance < L.moonRadius * 1.35) continue;
      final tw = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(sec * 1.85 + i * 2.3));
      final isDiamond = i % 5 == 0;
      final col = i % 4 == 0
          ? _gold
          : (i % 6 == 0 ? _cyan : const Color(0xFFF0F4FF));
      _glowBatch.addColor(
        x,
        y,
        (isDiamond ? (4.8 + 4.2 * hash(i)) : (2.2 + 2.4 * hash(i + 7))) * L.sc,
        col,
        tw * (isDiamond ? 0.88 : 0.72) * alpha,
        tile: isDiamond ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }
  }

  // ─────────────── 2. SILKY SLOW-MOTION METEOR SHOWER ───────────────

  void _paintSlowMotionMeteors(
    Canvas c,
    HighlandLayout L,
    double sec,
    double buildPulse,
    double sceneAlpha,
  ) {
    final w = L.w, h = L.h, sc = L.sc;
    final count = _gov.scale(44);
    const palette = [_gold, _pearl, _pink, _cyan];
    final pulseBoost = 1.0 + 0.22 * buildPulse;

    for (var i = 0; i < count; i++) {
      // Dramatic shooting-star cascade opening right from 0.25 s in Act I,
      // then surging organically across Act II festival peak!
      final startSec = i < 14
          ? 0.25 + (i / 14.0) * 2.45 + (hash(i + 2) - 0.5) * 0.14
          : 2.68 + 3.85 * math.pow((i - 14) / (44 - 14), 0.85) + (hash(i + 2) - 0.5) * 0.16;
      // Longer duration = dreamy slow-motion glide!
      final durSec = 1.28 + 0.48 * hash(i + 19);
      final lt = (sec - startSec) / durSec;
      if (lt <= 0 || lt > 1.35) continue;

      final head0 = Offset(w * (0.20 + 0.74 * hash(i + 11)), h * (0.048 + 0.22 * hash(i + 22)));
      // Gentle organic perspective spread
      final angleSpread = (hash(i + 5) - 0.5) * 0.12;
      final dir = Offset(-0.78 + angleSpread * 0.4, 0.58 + angleSpread);
      final len = w * (0.30 + 0.20 * hash(i + 33));
      // Smooth eased deceleration glide (never robotic linear speed!)
      final k = Curves.easeOutCubic.transform(lt.clamp(0.0, 1.0));
      final head = head0 + dir * (len * k);
      final tailLen = len * (0.46 + 0.22 * hash(i + 44)) * (1.0 - 0.24 * math.max(0.0, lt - 0.8));
      final tail = head - dir * math.min(tailLen, len * k + 14.0 * sc);

      final a = smoothstep(0.0, 0.12, lt) * (1.0 - smoothstep(0.86, 1.35, lt)) * sceneAlpha;
      if (a <= 0.01) continue;
      final col = palette[i % 4];
      final isHero = i % 3 == 0;

      // Soft translucent outer wake + crisp glowing comet filament (ZERO MaskFilter.blur!)
      streak(c, tail, head, (isHero ? 5.2 : 2.9) * sc, col, a * 0.40);
      streak(c, tail, head, (isHero ? 2.0 : 1.25) * sc, _pearl, a * 0.96);

      // Batched luminous head glow + sleek delicate 4-point diamond glint
      _glowBatch.addColor(
        head.dx,
        head.dy,
        (isHero ? 11.5 : 5.8) * sc * pulseBoost,
        col,
        a * 0.76,
        tile: VfxGlowSprites.tileRadial,
      );
      if (isHero) {
        _glowBatch.addColor(
          head.dx,
          head.dy,
          8.4 * sc * pulseBoost,
          _fireCore,
          a * 0.96,
          tile: VfxGlowSprites.tileStar,
        );
      }

      // Delicate drifting comet stardust sparks trailing softly behind head
      for (var j = 0; j < 3; j++) {
        final f = (j + 1) / 4.2;
        final drift = Offset(
          (hash(i * 5 + j) - 0.5) * 6.5 * sc,
          (hash(i * 5 + j + 9) - 0.5) * 6.5 * sc + f * 3.0 * sc,
        );
        final sp = Offset.lerp(head, tail, f)! + drift;
        _glowBatch.addColor(
          sp.dx,
          sp.dy,
          (1.6 + 0.9 * (1 - f)) * sc,
          j == 0 ? col : _gold,
          a * (1 - f) * 0.78,
        );
      }
    }
  }

  // ─────────────── 3. DRIFTING VALLEY MIST, CLOUDS & LIVING VILLAGE ───────────────

  void _queueMistAndMoonClouds(HighlandLayout L, double sec, double alpha) {
    final w = L.w, h = L.h, sc = L.sc;

    // 3 Silky slow-drifting translucent clouds gliding past the Full Moon
    for (var i = 0; i < 3; i++) {
      final drift = ((sec * (0.012 + i * 0.004) + i * 0.33) % 1.0) - 0.5;
      final cx = L.moonCenter.dx + (drift * 150.0 + (i - 1) * 26.0) * sc;
      final cy = L.moonCenter.dy + (10.0 + i * 9.0 - 12.0) * sc;
      final fade = (1.0 - (drift.abs() * 1.75).clamp(0.0, 1.0)) * alpha;
      if (fade <= 0.01) continue;
      _mistBatch.addColor(
        cx,
        cy,
        (34.0 + i * 9.0) * sc,
        const Color(0xFF28244D),
        0.34 * fade,
        tile: VfxGlowSprites.tileMist,
      );
      _glowBatch.addColor(
        cx,
        cy + 4.0 * sc,
        (26.0 + i * 6.0) * sc,
        _gold,
        0.13 * fade,
        tile: VfxGlowSprites.tileMist,
      );
    }

    // 7 Slow silver-mist valley ribbons drifting gently across the terraced hills
    final mistCount = _gov.scale(7);
    for (var i = 0; i < mistCount; i++) {
      final drift = ((sec * (0.010 + 0.005 * hash(i + 51)) + hash(i + 71)) % 1.0);
      final mx = w * (0.04 + 0.92 * drift);
      final my = h * (0.415 + 0.135 * hash(i + 81)) + math.sin(sec * 0.5 + i) * 3.0 * sc;
      final fade = math.sin(drift * math.pi) * alpha;
      _glowBatch.addColor(
        mx,
        my,
        (46.0 + 24.0 * hash(i + 91)) * sc,
        i.isEven ? const Color(0xFFB5C8FF) : const Color(0xFFFFD8A4),
        0.10 * fade,
        tile: VfxGlowSprites.tileMist,
      );
    }
  }

  void _paintLivingVillageAccents(
    Canvas c,
    HighlandLayout L,
    double sec,
    double fireInten,
    double alpha,
  ) {
    final sc = L.sc;

    // A. Warm dynamic firelight bounce kissing the Nhà Sàn veranda, stilts & Cồng Chiêng!
    _glowBatch.addColor(
      L.w * 0.36,
      L.h * 0.52,
      68 * sc,
      _fireMid,
      0.16 * fireInten * alpha,
    );
    _glowBatch.addColor(
      L.w * 0.80,
      L.h * 0.55,
      54 * sc,
      _fireAmber,
      0.15 * fireInten * alpha,
    );
    // Subtle shimmering bronze specular glint + sonic gong ripples pulsing on the 3 hung gongs
    for (var i = 0; i < L.gongCenters.length; i++) {
      final tw = 0.55 + 0.45 * math.sin(sec * 2.2 + i * 1.4);
      _glowBatch.addColor(
        L.gongCenters[i].dx - 2.0 * sc,
        L.gongCenters[i].dy - 1.5 * sc,
        (7.5 - i * 1.1) * sc,
        _fireGold,
        0.26 * tw * fireInten * alpha,
      );
      final gongPh = ((sec * 0.62) + i * 0.34) % 1.0;
      if (gongPh < 0.72) {
        final u = gongPh / 0.72;
        c.drawCircle(
          L.gongCenters[i],
          (6.0 + 18.0 * Curves.easeOut.transform(u)) * sc,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.15 * (1.0 - u) + 0.25) * sc
            ..color = withA(_fireGold, (1.0 - u) * 0.34 * alpha),
        );
      }
    }

    // B. Gentle cozy interior hearth flicker glowing from the Nhà Sàn windows
    for (var i = 0; i < L.windowCenters.length; i++) {
      final flick = 0.72 + 0.28 * math.sin(sec * 3.1 + i * 1.9);
      _glowBatch.addColor(
        L.windowCenters[i].dx,
        L.windowCenters[i].dy,
        24.0 * sc,
        _fireAmber,
        0.22 * flick * alpha,
      );
    }

    // C. 3 Swinging Red Silk Festival Lanterns (Đèn Lồng Đỏ) beneath the Nhà Sàn eaves!
    for (var i = 0; i < L.eaveLanternAnchors.length; i++) {
      final anc = L.eaveLanternAnchors[i];
      final swing = math.sin(sec * 1.35 + i * 1.25) * 0.14;
      final cordLen = 6.5 * sc;
      final tip = Offset(anc.dx + math.sin(swing) * cordLen, anc.dy + math.cos(swing) * cordLen);
      final bodyCtr = Offset(anc.dx + math.sin(swing) * (cordLen + 5.2 * sc), anc.dy + math.cos(swing) * (cordLen + 5.2 * sc));

      // Cord
      c.drawLine(
        anc,
        tip,
        pooledPaint()
          ..strokeWidth = 0.9 * sc
          ..color = withA(_gold, 0.75 * alpha),
      );
      // Crimson lantern silk body + golden end caps + swinging tassel
      c.save();
      c.translate(bodyCtr.dx, bodyCtr.dy);
      c.rotate(-swing);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 8.6 * sc, height: 10.6 * sc),
        pooledPaint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            5.8 * sc,
            [withA(const Color(0xFFFFE58A), alpha), withA(_crimson, alpha), withA(const Color(0xFF7D1014), alpha)],
            const [0.0, 0.55, 1.0],
          ),
      );
      c.drawRect(
        Rect.fromCenter(center: Offset(0, -5.0 * sc), width: 4.4 * sc, height: 1.5 * sc),
        pooledPaint()..color = withA(_gold, alpha),
      );
      c.drawRect(
        Rect.fromCenter(center: Offset(0, 5.0 * sc), width: 4.0 * sc, height: 1.4 * sc),
        pooledPaint()..color = withA(_gold, alpha),
      );
      c.drawLine(
        Offset(0, 5.8 * sc),
        Offset(math.sin(swing * 1.4) * 2.5 * sc, 10.5 * sc),
        pooledPaint()
          ..strokeWidth = 1.0 * sc
          ..color = withA(_crimson, 0.9 * alpha),
      );
      c.restore();

      // Batched soft golden-red glow halo around each hanging lantern
      final pulse = 0.82 + 0.18 * math.sin(sec * 2.7 + i * 1.7);
      _glowBatch.addColor(bodyCtr.dx, bodyCtr.dy, 22.0 * sc, const Color(0xFFFF6E2E), 0.34 * pulse * alpha);
      _glowBatch.addColor(bodyCtr.dx, bodyCtr.dy, 9.0 * sc, _fireGold, 0.42 * pulse * alpha);
    }

    // D. Swaying Festive Highland Brocade Bunting (Dây Cờ Hội) strung across village sky!
    final bL = L.buntingLeft;
    final bR = L.buntingRight;
    final sag = 24.0 * sc + math.sin(sec * 1.25) * 3.0 * sc;
    final bCtrl = Offset((bL.dx + bR.dx) * 0.5, (bL.dy + bR.dy) * 0.5 + sag);
    c.drawPath(
      Path()
        ..moveTo(bL.dx, bL.dy)
        ..quadraticBezierTo(bCtrl.dx, bCtrl.dy, bR.dx, bR.dy),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9 * sc
        ..color = withA(const Color(0xFFD6A864), 0.72 * alpha),
    );
    const flagCols = [Color(0xFFD92B34), Color(0xFFFFC947), Color(0xFF2DC2B8), Color(0xFFFF6D4A)];
    const flags = 9;
    for (var i = 1; i <= flags; i++) {
      final u = i / (flags + 1);
      final mu = 1.0 - u;
      final px = mu * mu * bL.dx + 2 * mu * u * bCtrl.dx + u * u * bR.dx;
      final py = mu * mu * bL.dy + 2 * mu * u * bCtrl.dy + u * u * bR.dy;
      final flutter = math.sin(sec * 2.8 + i * 0.9) * 2.4 * sc;
      final flag = Path()
        ..moveTo(px - 3.6 * sc, py)
        ..lineTo(px + 3.6 * sc, py + 0.6 * sc)
        ..lineTo(px + flutter, py + 8.4 * sc)
        ..close();
      c.drawPath(flag, pooledPaint()..color = withA(flagCols[i % flagCols.length], 0.88 * alpha));
    }

    // E. Shimmering Village Stream Water Ripples & 4 Floating Lotus Lanterns (Hoa Đăng)
    final sy = L.streamY;
    for (var i = 0; i < 6; i++) {
      final rx = L.w * (0.50 + i * 0.075) + math.sin(sec * 0.9 + i * 1.8) * 5.0 * sc;
      final ry = sy + (6.0 - i * 3.2) * sc;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * 2.1 + i * 1.4));
      _glowBatch.addColor(rx, ry, (10.0 + 4.0 * hash(i + 41)) * sc, _gold, 0.16 * tw * alpha);
    }
    const lotusCoords = [
      (0.50, 12.0),
      (0.62, 3.0),
      (0.74, -2.0),
      (0.84, -7.0),
    ];
    for (var i = 0; i < lotusCoords.length; i++) {
      final lx = L.w * lotusCoords[i].$1 + math.sin(sec * 0.65 + i * 2.0) * 3.5 * sc;
      final ly = sy + lotusCoords[i].$2 * sc + math.cos(sec * 1.2 + i) * 1.0 * sc;
      final tw = 0.70 + 0.30 * math.sin(sec * 2.5 + i * 1.3);
      c.drawOval(
        Rect.fromCenter(center: Offset(lx, ly), width: 6.4 * sc, height: 3.0 * sc),
        pooledPaint()..color = withA(const Color(0xFFFFA6CE), 0.78 * tw * alpha),
      );
      _glowBatch.addColor(lx, ly + 1.5 * sc, 11.0 * sc, _pink, 0.24 * tw * alpha);
      _glowBatch.addColor(lx, ly - 0.8 * sc, 4.5 * sc, _fireGold, 0.78 * tw * alpha);
    }
  }

  void _queueAmbientLanterns(HighlandLayout L, double sec, double sceneAlpha) {
    final fadeOut = (1.0 - smoothstep(6.0, 7.1, sec)) * sceneAlpha;
    if (fadeOut <= 0.01) return;
    // Grow from 10 gentle wishing lanterns in Act I -> 16 rising lantern wave late in Act II
    final waveRamp = smoothstep(3.6, 5.8, sec);
    final count = _gov.scale(10 + (6 * waveRamp).round());
    for (var i = 0; i < count; i++) {
      final ph = ((sec * (0.068 + 0.025 * waveRamp) * (0.65 + 0.45 * hash(i + 61))) + hash(i + 17)) % 1.0;
      final x = L.w * (0.12 + 0.76 * hash(i + 83)) + math.sin(ph * 6.0 + i * 1.4) * 14 * L.sc;
      final y = L.h * (0.54 - 0.40 * ph);
      final fade = smoothstep(0.0, 0.16, ph) * (1.0 - smoothstep(0.80, 1.0, ph)) * fadeOut;
      if (fade <= 0.02) continue;
      final lsc = (0.58 + 0.48 * (1.0 - ph * 0.35)) * L.sc;
      _glowBatch.addColor(x, y, 15.0 * lsc, _fireMid, 0.38 * fade);
      _glowBatch.addColor(x, y, 5.4 * lsc, _fireGold, 0.86 * fade);
      _glowBatch.addColor(x, y + 0.8 * lsc, 2.5 * lsc, _fireCore, 0.94 * fade);
    }
  }

  // ─────────────── 4. 10 HIGHLAND DANCERS & ORGANIC 5-LAYER BONFIRE ───────────────

  void _paintBonfireAndHighlandCircle(
    Canvas c,
    HighlandLayout L,
    double sec,
    double fireInten,
    double fireBreath,
    double buildPulse,
    double sceneAlpha,
  ) {
    final sc = L.sc;
    final ctr = L.fireCenter;

    // Warm golden-amber pulsing firelight pool spilling across the earthen dance floor
    softGlow(c, ctr.translate(0, 12 * sc), L.w * 0.44, L.h * 0.094, _fireMid, 0.48 * fireInten * sceneAlpha);
    softGlow(c, ctr.translate(0, 8 * sc), L.w * 0.25, L.h * 0.052, _fireAmber, 0.46 * fireInten * sceneAlpha);
    softGlow(c, ctr.translate(0, -34 * sc), L.w * 0.26, L.h * 0.15, _fireDeep, 0.32 * fireInten * sceneAlpha);

    // Soft luminous golden firelight ground-wave halos synced to the accelerating drumbeat
    for (var ring = 0; ring < 2; ring++) {
      final ph = ((sec * 0.78) + ring * 0.5) % 1.0;
      final ease = 1.0 - math.pow(1.0 - ph, 2.4).toDouble();
      final rx = L.danceRx * (0.45 + 0.78 * ease);
      final ry = L.danceRy * (0.50 + 0.86 * ease);
      final a = (1.0 - ph) * (0.14 + 0.14 * buildPulse) * sceneAlpha;
      if (a > 0.01) {
        final rect = Rect.fromCenter(center: L.danceCenter.translate(0, 6 * sc), width: rx * 2, height: ry * 2);
        c.drawOval(
          rect,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (4.5 * (1.0 - ph) + 1.2) * sc
            ..color = withA(_fireAmber, a * 0.42),
        );
        c.drawOval(
          rect,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.1 * (1.0 - ph) + 0.3) * sc
            ..color = withA(_fireGold, a * 0.75),
        );
      }
    }

    // Compute 10 highland ethnic dancers' velvety slow-motion Múa Xòe poses
    final poses = computeHighlandCirclePoses(
      danceCenter: L.danceCenter,
      rx: L.danceRx,
      ry: L.danceRy,
      sc: sc,
      sec: sec,
    );
    final order = List<int>.generate(poses.length, (i) => i)
      ..sort((a, b) => poses[a].depth.compareTo(poses[b].depth));

    // Paint back-half hand links (linkDepth < 0) first, then back-half dancers,
    // then the central bonfire, then front-half dancers, then front-half hand
    // links so EVERY single joined pair connects seamlessly with ZERO dropped
    // left/right boundary clasps!
    for (var i = 0; i < poses.length; i++) {
      final nextIdx = (i + 1) % poses.length;
      final linkDepth = 0.5 * (poses[i].depth + poses[nextIdx].depth);
      if (linkDepth < 0) {
        paintDancerHandLink(c, poses[i], poses[nextIdx], sc, sec, sceneAlpha);
      }
    }

    var firePainted = false;
    for (final idx in order) {
      final pose = poses[idx];
      if (!firePainted && pose.depth >= 0) {
        _paintOrganicBonfire(c, ctr, sc, sec, fireInten, sceneAlpha);
        firePainted = true;
      }
      paintHighlandDancer(
        c,
        pose: pose,
        fire: ctr,
        sc: sc,
        sec: sec,
        firePulse: fireBreath,
        sceneAlpha: sceneAlpha,
      );
    }
    if (!firePainted) {
      _paintOrganicBonfire(c, ctr, sc, sec, fireInten, sceneAlpha);
    }

    for (var i = 0; i < poses.length; i++) {
      final nextIdx = (i + 1) % poses.length;
      final linkDepth = 0.5 * (poses[i].depth + poses[nextIdx].depth);
      if (linkDepth >= 0) {
        paintDancerHandLink(c, poses[i], poses[nextIdx], sc, sec, sceneAlpha);
      }
    }
  }

  /// Sculpted firewood logs, incandescent coal bed, 5-layer silky curling slow-motion
  /// flames (ZERO triangles, ZERO MaskFilter.blur!), soft smoke wisps & rising embers.
  void _paintOrganicBonfire(
    Canvas c,
    Offset ctr,
    double sc,
    double sec,
    double inten,
    double sceneAlpha,
  ) {
    // 1. Incandescent glowing charcoal bed nestled inside the hearth ring
    softGlow(c, ctr.translate(0, 4 * sc), 38 * sc, 11 * sc, _fireDeep, 0.78 * inten * sceneAlpha);
    softGlow(c, ctr.translate(0, 2 * sc), 22 * sc, 6.5 * sc, _fireGold, 0.82 * inten * sceneAlpha);

    // Glowing coal nuggets under logs
    for (var i = 0; i < 10; i++) {
      final cx = ctr.dx + (hash(i + 701) - 0.5) * 34 * sc;
      final cy = ctr.dy + (1.0 + hash(i + 711) * 5.5) * sc;
      final pulse = 0.65 + 0.35 * math.sin(sec * 3.0 + i * 1.3);
      c.drawOval(
        Rect.fromCenter(center: Offset(cx, cy), width: 4.5 * sc, height: 2.6 * sc),
        pooledPaint()..color = withA(i.isEven ? const Color(0xFFFF5A14) : _fireAmber, 0.88 * pulse * sceneAlpha),
      );
    }

    // 2. Back firewood logs (behind the flames)
    void drawLog(double x1, double y1, double x2, double y2, double thick) {
      final a = ctr.translate(x1 * sc, y1 * sc);
      final b = ctr.translate(x2 * sc, y2 * sc);
      c.drawLine(
        a,
        b,
        pooledPaint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = thick * sc
          ..color = withA(const Color(0xFF26110D), sceneAlpha),
      );
      c.drawLine(
        a.translate(0, -1.2 * sc),
        b.translate(0, -1.2 * sc),
        pooledPaint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6 * sc
          ..color = withA(const Color(0xFF7D371B), 0.88 * sceneAlpha),
      );
      c.drawLine(
        Offset.lerp(a, b, 0.25)!,
        Offset.lerp(a, b, 0.75)!,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.8 * sc
          ..color = withA(_fireMid, 0.85 * inten * sceneAlpha),
      );
    }

    drawLog(-26.0, 2.0, 22.0, -6.0, 5.8);
    drawLog(-20.0, -5.5, 25.0, 2.5, 5.6);

    // 3. Soft translucent rising warm smoke curls behind/above flame tips (in _mistBatch!)
    final smokeCount = _gov.scale(14);
    for (var i = 0; i < smokeCount; i++) {
      final ph = ((sec * 0.085 * (0.85 + 0.35 * hash(i + 201))) + hash(i + 221)) % 1.0;
      final sx = ctr.dx + math.sin(ph * 5.2 + sec * 0.9 + i * 1.4) * (10.0 + 22.0 * ph) * sc;
      final sy = ctr.dy - (54.0 + ph * 145.0) * sc;
      final fade = smoothstep(0.0, 0.20, ph) * (1.0 - smoothstep(0.55, 1.0, ph)) * sceneAlpha;
      _mistBatch.addColor(
        sx,
        sy,
        (16.0 + 26.0 * ph) * sc,
        Color.lerp(const Color(0xFF8C4430), const Color(0xFF2B2242), ph)!,
        0.18 * fade,
        tile: VfxGlowSprites.tileMist,
      );
    }

    // 4. Soft radiant crimson-amber volumetric halo behind the sinuous flame tongues
    softGlow(c, ctr.translate(0, -34 * sc), 58 * sc * inten, 64 * sc * inten, _fireDeep, 0.34 * inten * sceneAlpha);
    softGlow(c, ctr.translate(0, -20 * sc), 38 * sc * inten, 44 * sc * inten, _fireMid, 0.38 * inten * sceneAlpha);

    // 5. FIVE-LAYER VOLUMETRIC SINUOUS SLOW-MOTION FLAMES (rolling cubic S-curves, ZERO blur!)
    // Outer & mid layers use `srcOver` for rich crimson -> scarlet -> amber color depth without
    // clipping to flat white, while inner honey-gold & white-gold heart glow additively!
    void drawFlameTongue({
      required double baseOffsetX,
      required double width,
      required double height,
      required double seed,
      required double curlDir,
      required List<Color> colors,
      required List<double> stops,
      double baseYOffset = 0,
      BlendMode blend = BlendMode.srcOver,
    }) {
      final wave1 = math.sin(sec * 2.2 + seed * 1.9);
      final wave2 = math.cos(sec * 3.5 - seed * 2.5);
      final swayMid = (wave1 * 9.0 + curlDir * 5.5 + wave2 * 2.8) * sc;
      final swayTip = (math.sin(sec * 2.2 - 1.25 + seed * 1.9) * 14.5 - curlDir * 7.5 - wave2 * 3.5) * sc;
      final hBreath = (0.87 + 0.13 * math.sin(sec * 2.5 + seed * 2.3)) * height * inten * sc;
      final wHalf = width * 0.5 * sc;
      final bx = ctr.dx + baseOffsetX * sc;
      final by = ctr.dy + baseYOffset * sc;

      final tip = Offset(bx + swayTip, by - hBreath);
      final path = Path()
        ..moveTo(bx - wHalf, by)
        ..cubicTo(
          bx - wHalf * 1.24 + swayMid * 0.28,
          by - hBreath * 0.24,
          bx - wHalf * 0.28 + swayMid * 1.05,
          by - hBreath * 0.66,
          tip.dx,
          tip.dy,
        )
        ..cubicTo(
          bx + wHalf * 0.36 + swayMid * 1.05,
          by - hBreath * 0.60,
          bx + wHalf * 1.24 + swayMid * 0.28,
          by - hBreath * 0.22,
          bx + wHalf,
          by,
        )
        ..quadraticBezierTo(bx, by + wHalf * 0.36, bx - wHalf, by)
        ..close();

      c.drawPath(
        path,
        pooledPaint()
          ..blendMode = blend
          ..shader = ui.Gradient.linear(
            Offset(bx, by + 4 * sc),
            Offset(tip.dx, tip.dy),
            colors,
            stops,
          ),
      );
    }

    // Layer 1 (srcOver): Deep velvety ruby-crimson billowing outer flames (5 curling tongues)
    for (var i = 0; i < 5; i++) {
      final f = (i / 4.0) * 2.0 - 1.0;
      final hScale = 1.0 - f.abs() * 0.32;
      drawFlameTongue(
        baseOffsetX: f * 15.5,
        width: 23.0 * (1.0 - f.abs() * 0.22),
        height: 120.0 * hScale,
        seed: i * 1.4 + 0.3,
        curlDir: f == 0 ? 0.65 : f * 1.15,
        colors: [
          withA(const Color(0xFFC41A08), 0.90 * sceneAlpha),
          withA(_fireDeep, 0.78 * sceneAlpha),
          withA(_fireMid, 0.48 * sceneAlpha),
          withA(_fireDeep, 0.0),
        ],
        stops: const [0.0, 0.38, 0.74, 1.0],
        baseYOffset: 1.5,
      );
    }

    // Layer 2 (srcOver): Rich vivid scarlet-tangerine mid flames weaving sinuously (4 tongues)
    for (var i = 0; i < 4; i++) {
      final f = (i / 3.0) * 2.0 - 1.0;
      final hScale = 1.0 - f.abs() * 0.26;
      drawFlameTongue(
        baseOffsetX: f * 12.0,
        width: 20.0 * (1.0 - f.abs() * 0.16),
        height: 88.0 * hScale,
        seed: i * 1.8 + 4.0,
        curlDir: -f,
        colors: [
          withA(_fireMid, 0.94 * sceneAlpha),
          withA(_fireAmber, 0.84 * sceneAlpha),
          withA(_fireGold, 0.42 * sceneAlpha),
          withA(_fireAmber, 0.0),
        ],
        stops: const [0.0, 0.44, 0.78, 1.0],
        baseYOffset: 0.5,
      );
    }

    // Layer 3 (plus): Radiant honey-gold inner dancing ribbons (3 supple curling flames)
    for (var i = 0; i < 3; i++) {
      final f = (i - 1).toDouble();
      drawFlameTongue(
        baseOffsetX: f * 6.8,
        width: 15.0 - f.abs() * 2.5,
        height: 62.0 - f.abs() * 14.0,
        seed: i * 2.1 + 8.5,
        curlDir: f == 0 ? -0.5 : f,
        blend: BlendMode.plus,
        colors: [
          withA(_fireAmber, 0.68 * sceneAlpha),
          withA(_fireGold, 0.54 * sceneAlpha),
          withA(_fireCore, 0.24 * sceneAlpha),
          withA(_fireGold, 0.0),
        ],
        stops: const [0.0, 0.44, 0.80, 1.0],
      );
    }

    // Layer 4 (plus): Incandescent luminous white-gold hearth heart
    drawFlameTongue(
      baseOffsetX: -2.2,
      width: 13.0,
      height: 36.0,
      seed: 12.3,
      curlDir: 0.4,
      blend: BlendMode.plus,
      colors: [
        withA(_fireCore, 0.85 * sceneAlpha),
        withA(_fireGold, 0.60 * sceneAlpha),
        withA(_fireAmber, 0.0),
      ],
      stops: const [0.0, 0.55, 1.0],
    );
    drawFlameTongue(
      baseOffsetX: 3.2,
      width: 11.0,
      height: 30.0,
      seed: 15.1,
      curlDir: -0.4,
      blend: BlendMode.plus,
      colors: [
        withA(_fireCore, 0.80 * sceneAlpha),
        withA(_fireGold, 0.55 * sceneAlpha),
        withA(_fireAmber, 0.0),
      ],
      stops: const [0.0, 0.55, 1.0],
    );

    // Front charred firewood logs framing the fiery base (true 3D depth!)
    drawLog(-26.0, 7.5, 15.0, 2.5, 6.2);
    drawLog(-14.0, 2.5, 27.0, 8.2, 6.0);
    drawLog(-12.0, 9.2, 14.0, 5.2, 5.2);

    // Layer 5: 4 Detached curling flame-lick wisps lifting smoothly off the peak
    for (var d = 0; d < 4; d++) {
      final ph = ((sec * 0.56 + d * 0.25) % 1.0);
      final fade = smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.55, 1.0, ph)) * sceneAlpha;
      if (fade <= 0.02) continue;
      final lx = ctr.dx + math.sin(sec * 2.2 + d * 2.1 + ph * 3.2) * (12.0 + ph * 9.0) * sc;
      final ly = ctr.dy - (72.0 + ph * 48.0) * inten * sc;
      final r = (5.0 * (1.0 - ph * 0.52)) * sc;
      final drop = Path()
        ..moveTo(lx, ly - r * 2.3)
        ..cubicTo(lx + r * 1.1, ly - r * 0.5, lx + r, ly + r, lx, ly + r * 1.1)
        ..cubicTo(lx - r, ly + r, lx - r * 1.1, ly - r * 0.5, lx, ly - r * 2.3)
        ..close();
      c.drawPath(
        drop,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            Offset(lx, ly + r),
            Offset(lx, ly - r * 2.3),
            [withA(_fireAmber, 0.85 * fade), withA(_fireMid, 0.58 * fade), withA(_fireDeep, 0.0)],
            const [0.0, 0.52, 1.0],
          ),
      );
    }

    // 6. Silky Slow-Motion Rising Helical Ember Sparks (batched in _glowBatch -> 1 drawRawAtlas!)
    final emberCount = _gov.scale(84);
    for (var i = 0; i < emberCount; i++) {
      final ph = ((sec * 0.088 * (0.95 + hash(i) * 0.85)) + hash(i + 20)) % 1.0;
      final spiralAng = ph * 7.6 + i * 0.85 + sec * 0.88;
      final spiralRad = (8.0 + 46.0 * math.pow(ph, 0.85) + 12.0 * hash(i + 5)) * sc;
      final ex = ctr.dx + math.cos(spiralAng) * spiralRad;
      final ey = ctr.dy - 14.0 * sc - ph * 245.0 * sc;
      final col = ph < 0.38
          ? mix(_fireCore, _fireAmber, ph / 0.38)
          : mix(_fireAmber, i % 4 == 0 ? _gold : _fireMid, (ph - 0.38) / 0.62);
      final alpha = (1.0 - ph) * smoothstep(0.0, 0.08, ph) * inten * sceneAlpha;
      final r = (2.6 + 2.6 * hash(i + 8)) * sc * (1.0 - ph * 0.35);
      final rot = math.sin(spiralAng) * 0.35;
      _glowBatch.addColor(
        ex,
        ey,
        r,
        col,
        alpha * 0.94,
        tile: i % 3 == 0 ? VfxGlowSprites.tileEmber : VfxGlowSprites.tileRadial,
        rotation: rot,
      );
    }
  }

  void _paintForegroundGrass(Canvas c, HighlandLayout L, double sec, double sceneAlpha) {
    final w = L.w, h = L.h, sc = L.sc;
    final grassP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4 * sc;
    final tufts = _gov.scale(14);
    for (var i = 0; i < tufts; i++) {
      final gx = w * (0.10 + 0.80 * hash(i + 510));
      final gy = h * (0.785 + 0.045 * hash(i + 520));
      final sw = math.sin(sec * 1.35 + gx * 0.02 + i) * 3.5 * sc;
      // 3 gracefully curved blades per tuft
      for (var b = -1; b <= 1; b++) {
        final gh = (8.0 + 7.0 * hash(i * 3 + b + 530)) * sc;
        final lean = b * 5.2 * sc + sw;
        grassP.color = withA(b == 0 ? const Color(0xFF4F2B3C) : const Color(0xFF28182E), 0.55 * sceneAlpha);
        c.drawPath(
          Path()
            ..moveTo(gx, gy)
            ..quadraticBezierTo(gx + lean * 0.4, gy - gh * 0.55, gx + lean, gy - gh),
          grassP,
        );
      }
    }
  }

  /// Gentle drifting highland Hoa Ban / Hoa Đào blossom petals dancing in the
  /// bonfire updraft around the Múa Xòe circle (zero per-frame blur!).
  void _paintCampfireBlossomPetals(Canvas c, HighlandLayout L, double sec, double sceneAlpha) {
    final w = L.w, h = L.h, sc = L.sc;
    final n = _gov.scale(16);
    final pPaint = pooledPaint();
    for (var i = 0; i < n; i++) {
      final ph = ((sec * (0.11 + 0.05 * hash(i + 601))) + hash(i + 623)) % 1.0;
      final fade = smoothstep(0.0, 0.14, ph) * (1.0 - smoothstep(0.76, 1.0, ph)) * sceneAlpha;
      if (fade <= 0.01) continue;
      final px = w * (0.08 + 0.84 * hash(i + 641)) + math.sin(ph * 6.0 + sec * 1.2 + i) * 18.0 * sc;
      final py = h * (0.34 + 0.48 * ph) - math.sin(ph * math.pi) * 14.0 * sc;
      final flip = 0.45 + 0.55 * math.sin(sec * 3.0 + i * 1.3).abs();
      final col = i % 3 == 0
          ? const Color(0xFFFFD8EA)
          : (i.isEven ? const Color(0xFFFFA8CC) : const Color(0xFFFFE4A0));
      pPaint.color = withA(col, 0.72 * fade);
      c.save();
      c.translate(px, py);
      c.rotate(sec * (1.1 + 0.7 * hash(i + 661)) + i);
      c.scale(3.6 * sc * flip, 5.2 * sc);
      c.drawPath(_blossomPetal, pPaint);
      c.restore();
    }
  }
}
