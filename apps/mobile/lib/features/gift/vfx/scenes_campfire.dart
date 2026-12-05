import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'plates.dart';
import 'vfx_common.dart';
import 'vip_finale.dart';
import 'vip_timeline.dart';

/// Ultimate 12.0-second 4-Act Cinematic Vietnamese VIP Gift —
/// "Vũ Điệu Sao Băng (VIP)" (1,000 xu):
/// - Act I   (0.0–2.8 s): Nguyệt Quang & Long Vân Khởi Sóng (smooth camera
///   push-in 1.0 -> 1.045, deep indigo cosmos, 3-curtain Aurora Borealis,
///   glowing golden Full Moon with drifting clouds, layered misty Hạ Long /
///   Tây Bắc mountain silhouettes, shimmering lotus river reflection, and
///   twin sweeping Golden Silk Ribbons).
/// - Act II  (2.8–6.2 s): Vũ Điệu Lửa Trại & Mưa Sao Băng (multi-layer bonfire
///   with rising helical ember vortex, 8 fluidly animated 3D-perspective circle
///   dancers, and a 104-comet cascading multi-hued meteor shower ramping up
///   with the accelerating heartbeat).
/// - Act III (6.2–8.8 s): Ngàn Hoa Đăng Thăng Thiên (golden horizon bloom +
///   320/130 capsule sky lanterns lifting in staggered depth waves + twin
///   ascending golden phoenix-light ribbons via [VipFinale]).
/// - Act IV  (8.8–12.0 s): Hào Khí Việt Nam — Trống Đồng Đông Sơn mandala +
///   radiant S-shaped Việt Nam lantern map + Hà Nội star + Hoàng Sa/Trường Sa +
///   safe-zone caption via [VipFinale].
class CampfireMeteorScene extends VfxScene {
  static const _fire1 = Color(0xFFFF3D14);
  static const _fire2 = Color(0xFFFF9626);
  static const _fire3 = Color(0xFFFFE48F);
  static const _fireCore = Color(0xFFFFFBE6);
  static const _gold = Color(0xFFFFD478);
  static const _pearl = Color(0xFFFFF5E4);
  static const _violet = Color(0xFF8E62FF);
  static const _blue = Color(0xFF54B4FF);
  static const _cyan = Color(0xFF6CE8FF);
  static const _auroraMint = Color(0xFF56F2C4);
  static const _pink = Color(0xFFFF7EC8);
  static const _dark = Color(0xFF13091E);

  static const int _dancerCount = 8;
  static const int _meteors = 104;
  static const double _tau = math.pi * 2;

  CampfireMeteorScene({GiftDensityGovernor? governor})
      : _gov = governor ?? GiftDensityGovernor.instance,
        finale = VipFinale(governor: governor);

  final GiftDensityGovernor _gov;

  /// Act III–IV sky-lantern vortex & Việt Nam map finale (also inspected by tests).
  final VipFinale finale;
  final Paint _dimPaint = Paint();

  // Size-cached mountain silhouette paths (zero per-frame Path rebuild).
  Size _cachedSize = Size.zero;
  List<Path>? _mtnPaths;
  List<Path>? _mtnRims;

  @override
  double get vignetteRadius => 0.94;

  void _ensureMountains(Size s) {
    if (_cachedSize == s && _mtnPaths != null) return;
    _cachedSize = s;
    final w = s.width, h = s.height;
    final fills = <Path>[];
    final rims = <Path>[];
    const steps = 96;

    double ridgeY(double u, int layer) {
      if (layer == 0) {
        // Distant misty Tây Bắc mountain range
        return h * (0.485 -
            0.042 * math.sin(u * math.pi * 2.1 + 0.4) -
            0.022 * math.cos(u * math.pi * 5.2 + 1.1) -
            0.012 * math.sin(u * math.pi * 11.0));
      } else if (layer == 1) {
        // Mid-ground iconic Hạ Long limestone karst peaks (steep organic domes)
        final karst1 = math.exp(-math.pow((u - 0.18) / 0.055, 2)) * 0.068;
        final karst2 = math.exp(-math.pow((u - 0.31) / 0.045, 2)) * 0.052;
        final karst3 = math.exp(-math.pow((u - 0.67) / 0.058, 2)) * 0.072;
        final karst4 = math.exp(-math.pow((u - 0.83) / 0.048, 2)) * 0.056;
        final base = 0.545 - 0.014 * math.sin(u * math.pi * 3.5 + 0.8);
        return h * (base - karst1 - karst2 - karst3 - karst4);
      } else {
        // Foreground twilight foothills framing the lotus river & bonfire valley
        final leftSlope = math.exp(-math.pow((u - 0.08) / 0.16, 2)) * 0.055;
        final rightSlope = math.exp(-math.pow((u - 0.92) / 0.16, 2)) * 0.058;
        final wave = 0.009 * math.sin(u * math.pi * 7.0 + 0.4);
        return h * (0.598 - leftSlope - rightSlope - wave);
      }
    }

    for (var l = 0; l < 3; l++) {
      final fill = Path()..moveTo(-2, h * 0.72);
      final rim = Path();
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = u * w;
        final y = ridgeY(u, l);
        fill.lineTo(x, y);
        if (i == 0) {
          rim.moveTo(x, y);
        } else {
          rim.lineTo(x, y);
        }
      }
      fill
        ..lineTo(w + 2, h * 0.72)
        ..close();
      fills.add(fill);
      rims.add(rim);
    }
    _mtnPaths = fills;
    _mtnRims = rims;
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    final sec = t * kVipSeconds;
    final sc = size.width / 400.0;
    final mp = PlateCache.peek(PlateCache.meteor);
    if (mp == null) PlateCache.ensure(PlateCache.meteor);
    final buildPulse = vipBuildPulse(sec);

    // Smooth cinematic camera push-in (1.0 -> 1.045 across Act I, easing gently in Act III).
    final pushIn = Curves.easeInOutSine.transform((sec / kVipAct1EndSec).clamp(0.0, 1.0));
    final easeOut = smoothstep(kVipLaunchSec, kVipRevealSec, sec);
    final camScale = 1.0 + 0.045 * pushIn * (1.0 - 0.65 * easeOut);

    // Background dims deeply during Act III -> Act IV so Trống Đồng & Việt Nam command a pure midnight sky.
    final dim = 1.0 - 0.90 * smoothstep(6.5, kVipRevealSec, sec);
    final dimmed = dim < 0.99;
    if (dimmed) {
      _dimPaint.color = withA(const Color(0xFFFFFFFF), dim);
      canvas.saveLayer(Offset.zero & size, _dimPaint);
    }

    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.46);
    canvas.scale(camScale, camScale);
    canvas.translate(-size.width * 0.5, -size.height * 0.46);

    // Act I–II Sky, Aurora, Full Moon with drifting clouds, Golden Silk Ribbons
    _skyAndAurora(canvas, size, sc, t, sec, mp != null);
    if (mp != null) _meteorPlate(canvas, size, mp, sec, sc);
    _fullMoonAndClouds(canvas, size, sc, sec);
    _goldenSilkRibbons(canvas, size, sc, sec);

    // Layered Misty Hạ Long / Tây Bắc Mountains + Shimmering Lotus River Reflection
    _mountainsAndLotusRiver(canvas, size, sc, sec);

    // Warm Golden Horizon Bloom swelling into Act III lantern ascent (5.9–8.8 s)
    if (sec >= 5.8 && sec <= 9.1) {
      final bloom = smoothstep(5.8, 7.6, sec) * (1.0 - smoothstep(8.4, 9.1, sec));
      softGlow(
        canvas,
        Offset(size.width * 0.5, size.height * 0.58),
        size.width * 0.58,
        size.height * 0.16,
        _fire2,
        0.36 * bloom,
      );
      softGlow(
        canvas,
        Offset(size.width * 0.5, size.height * 0.59),
        size.width * 0.36,
        size.height * 0.09,
        _gold,
        0.32 * bloom,
      );
    }

    // Soft ambient wishing lanterns in Acts I–II (organic circular glows, zero blocky rects)
    if (sec < 7.2) _ambientLanterns(canvas, size, sc, sec);

    // Act II Choreographed Cascading Meteor Shower (104 multi-hued comets)
    if (sec >= 0.8 && sec < 7.4) _meteorRain(canvas, size, sc, sec, buildPulse);

    // Act II Bonfire, 8 Circle Dancers & Helical Ember Vortex
    _bonfireDanceStage(canvas, size, sc, t, sec, buildPulse);

    canvas.restore();
    if (dimmed) canvas.restore();

    // Acts III & IV: 320/130 Capsule Sky Lanterns, Phoenix Ribbons, Trống Đồng & Việt Nam S-Map
    finale.paint(canvas, size, t);
  }

  // ─────────────── 1. COSMOS, AURORA, MOON & GOLDEN SILK RIBBONS ───────────────

  void _skyAndAurora(Canvas c, Size s, double sc, double t, double sec, bool hasPlate) {
    final w = s.width, h = s.height;
    // Deep indigo cosmos nebula washes
    softGlow(c, Offset(w * 0.46, h * 0.24), w * 0.62, h * 0.24, _violet, 0.18);
    softGlow(c, Offset(w * 0.28, h * 0.18), w * 0.38, h * 0.15, _blue, 0.13);
    softGlow(c, Offset(w * 0.68, h * 0.26), w * 0.36, h * 0.14, _pink, 0.11);

    // 3-curtain undulating Aurora Borealis
    final auroraCols = [_auroraMint, _blue, _pink];
    for (var cur = 0; cur < 3; cur++) {
      final baseY = h * (0.145 + cur * 0.044);
      final col = auroraCols[cur];
      final path = Path()..moveTo(w * 0.07, baseY + 10 * sc);
      for (var step = 0; step <= 24; step++) {
        final u = step / 24.0;
        final x = w * (0.07 + 0.86 * u);
        final y = baseY +
            math.sin(u * 5.2 + sec * 0.72 + cur * 1.35) * 14 * sc +
            math.cos(u * 8.6 - sec * 1.05 + cur) * 6 * sc;
        path.lineTo(x, y);
      }
      c.drawPath(
        path,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (22 - cur * 4) * sc
          ..blendMode = BlendMode.plus
          ..maskFilter = blurMask(9 * sc)
          ..color = withA(col, (0.105 - cur * 0.015) * (hasPlate ? 0.82 : 1.0)),
      );
    }

    // Twinkling starfield + 4-point diamond stars (governor-scaled)
    final starCount = _gov.scale(82);
    for (var i = 0; i < starCount; i++) {
      final o = Offset(
        w * (0.08 + 0.84 * hash(i + 300)),
        h * (0.06 + 0.39 * hash(i + 400)),
      );
      final tw = 0.28 + 0.72 * (0.5 + 0.5 * math.sin(sec * 3.1 + i * 2.3));
      if (i % 6 == 0) {
        star4(c, o, (2.6 + 3.2 * hash(i)) * sc, const Color(0xFFFFF3D4), tw * 0.9);
      } else {
        glowDot(
          c,
          o,
          (0.65 + 0.85 * hash(i + 7)) * sc,
          i % 4 == 0 ? _gold : (i % 5 == 0 ? _cyan : const Color(0xFFE5EEFF)),
          tw * 0.85,
        );
      }
    }
  }

  /// Glowing golden Full Moon with drifting translucent moonlit clouds.
  void _fullMoonAndClouds(Canvas c, Size s, double sc, double sec) {
    final w = s.width, h = s.height;
    final appear = smoothstep(0.0, 0.9, sec);
    final moonPos = Offset(w * 0.72, h * 0.195);
    final moonR = 24.5 * sc;

    // Multi-layered soft moonlight corona
    softGlow(c, moonPos, moonR * 4.4, moonR * 4.4, _gold, 0.24 * appear);
    softGlow(c, moonPos, moonR * 2.2, moonR * 2.2, _pearl, 0.36 * appear);

    // Crisp luminous golden Full Moon disc
    c.drawCircle(
      moonPos,
      moonR,
      pooledPaint()
        ..shader = ui.Gradient.radial(
          moonPos.translate(-moonR * 0.22, -moonR * 0.22),
          moonR * 1.25,
          [
            withA(const Color(0xFFFFFFF2), 0.96 * appear),
            withA(const Color(0xFFFFE8A6), 0.94 * appear),
            withA(const Color(0xFFFFC866), 0.88 * appear),
          ],
          const [0.0, 0.62, 1.0],
        ),
    );
    // Subtle lunar mare texture spots
    c.drawCircle(
      moonPos.translate(moonR * 0.22, moonR * 0.14),
      moonR * 0.34,
      pooledPaint()..color = withA(const Color(0xFFD8A04A), 0.14 * appear),
    );
    c.drawCircle(
      moonPos.translate(-moonR * 0.26, moonR * 0.28),
      moonR * 0.22,
      pooledPaint()..color = withA(const Color(0xFFD8A04A), 0.12 * appear),
    );

    // 3 Drifting translucent moonlit clouds gliding gracefully across the moon
    for (var i = 0; i < 3; i++) {
      final drift = ((sec * (0.018 + i * 0.006) + i * 0.31) % 1.0) - 0.5;
      final cx = moonPos.dx + (drift * 130 + (i - 1) * 28) * sc;
      final cy = moonPos.dy + (14 + i * 11 - 12) * sc;
      final cw = (54 + i * 16) * sc;
      final ch = (11 + i * 2.5) * sc;
      final cloudAlpha = (0.34 - i * 0.05) * appear * (1.0 - (drift.abs() * 1.6).clamp(0.0, 1.0));
      if (cloudAlpha <= 0.01) continue;

      final cloud = Path()
        ..moveTo(cx - cw * 0.5, cy + ch * 0.35)
        ..cubicTo(cx - cw * 0.35, cy - ch * 0.6, cx - cw * 0.05, cy - ch * 0.95, cx + cw * 0.12, cy - ch * 0.25)
        ..cubicTo(cx + cw * 0.26, cy - ch * 0.65, cx + cw * 0.45, cy - ch * 0.2, cx + cw * 0.5, cy + ch * 0.35)
        ..close();

      c.drawPath(
        cloud,
        pooledPaint()
          ..maskFilter = blurMask(3.5 * sc)
          ..color = withA(const Color(0xFF28204A), cloudAlpha * 1.15),
      );
      // Warm golden moon-rim shimmer along cloud underside
      c.drawLine(
        Offset(cx - cw * 0.38, cy + ch * 0.26),
        Offset(cx + cw * 0.38, cy + ch * 0.26),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6 * sc
          ..maskFilter = blurMask(2.0 * sc)
          ..color = withA(_gold, cloudAlpha * 0.95),
      );
    }
  }

  /// Twin sweeping Golden Silk Ribbons (Dải Lụa Hoàng Kim) weaving across the night sky.
  void _goldenSilkRibbons(Canvas c, Size s, double sc, double sec) {
    final env = smoothstep(0.15, 1.10, sec) * (1.0 - smoothstep(5.8, 7.0, sec));
    if (env <= 0.01) return;
    final w = s.width, h = s.height;
    final revealFrac = Curves.easeOutCubic.transform(((sec - 0.10) / 2.2).clamp(0.0, 1.0));

    for (var rib = 0; rib < 2; rib++) {
      final sign = rib == 0 ? 1.0 : -1.0;
      final path = Path();
      const segs = 28;
      final maxI = math.max(2, (segs * revealFrac).round());
      for (var i = 0; i <= maxI; i++) {
        final u = i / segs;
        final x = w * (0.06 + 0.88 * u);
        final wave1 = math.sin(u * 4.2 - sec * 1.2 + rib * 2.2) * h * 0.048;
        final wave2 = math.cos(u * 6.8 + sec * 0.8) * h * 0.016 * sign;
        // Arch gracefully across the mid-upper sky below the Full Moon
        final y = h * (0.345 - 0.065 * u + rib * 0.025) + wave1 + wave2;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      final colWide = rib == 0 ? const Color(0xFFFFB23C) : const Color(0xFFFF88B8);
      final colMid = rib == 0 ? _gold : const Color(0xFFFFD89A);
      // Wide luminous silk halo
      c.drawPath(
        path,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (rib == 0 ? 16.0 : 11.0) * sc
          ..maskFilter = blurMask(7.0 * sc)
          ..color = withA(colWide, 0.18 * env),
      );
      // Mid woven gold silk body
      c.drawPath(
        path,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (rib == 0 ? 3.2 : 2.3) * sc
          ..color = withA(colMid, 0.42 * env),
      );
      // Fine ethereal silk thread core
      c.drawPath(
        path,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.95 * sc
          ..color = withA(_pearl, 0.52 * env),
      );

      // Drifting golden stardust glints riding along the silk ribbon
      for (var d = 0; d < 6; d++) {
        final du = ((d / 6.0) + sec * 0.14 + rib * 0.25) % 1.0;
        if (du > revealFrac) continue;
        final gx = w * (0.06 + 0.88 * du);
        final gy = h * (0.345 - 0.065 * du + rib * 0.025) +
            math.sin(du * 4.2 - sec * 1.2 + rib * 2.2) * h * 0.048 +
            math.cos(du * 6.8 + sec * 0.8) * h * 0.016 * sign;
        glowDot(c, Offset(gx, gy), 1.45 * sc, _gold, 0.72 * env);
      }
    }
  }

  /// Layered misty Hạ Long / Tây Bắc mountain silhouettes + shimmering lotus river reflection.
  void _mountainsAndLotusRiver(Canvas c, Size s, double sc, double sec) {
    _ensureMountains(s);
    final w = s.width, h = s.height;
    final paths = _mtnPaths!;
    final rims = _mtnRims!;

    const layerTopColors = [
      Color(0xFF33265A),
      Color(0xFF231842),
      Color(0xFF170E2E),
    ];
    const layerBotColors = [
      Color(0xFF1A1234),
      Color(0xFF130B26),
      Color(0xFF0E081D),
    ];

    for (var l = 0; l < 3; l++) {
      final topY = h * (0.42 + l * 0.06);
      c.drawPath(
        paths[l],
        pooledPaint()
          ..shader = ui.Gradient.linear(
            Offset(0, topY),
            Offset(0, h * 0.66),
            [withA(layerTopColors[l], 0.88), withA(layerBotColors[l], 0.94)],
          ),
      );
      // Soft moonlight silver-gold rim tracing the mountain ridge
      c.drawPath(
        rims[l],
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.3 - l * 0.25) * sc
          ..color = withA(l == 0 ? _pearl : _gold, 0.26 - l * 0.05),
      );
      // Drifting misty valley haze between mountain ridges
      if (l < 2) {
        final mistShift = math.sin(sec * 0.45 + l * 1.9) * 18 * sc;
        softGlow(
          c,
          Offset(w * 0.5 + mistShift, h * (0.535 + l * 0.042)),
          w * 0.52,
          h * 0.032,
          l == 0 ? const Color(0xFFB5C4FF) : _gold,
          0.14 - l * 0.02,
        );
      }
    }

    // Shimmering Lotus River Reflection (y = 0.585..0.648)
    final riverTop = h * 0.585;
    final riverRect = Rect.fromLTWH(w * 0.05, riverTop, w * 0.90, h * 0.065);
    c.drawRect(
      riverRect,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(0, riverTop),
          Offset(0, riverTop + h * 0.065),
          [
            withA(const Color(0xFF1B1638), 0.75),
            withA(const Color(0xFF281C44), 0.55),
            withA(const Color(0xFF120A22), 0.0),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Moonlit shimmering water ripples directly beneath the moon (soft tapered specular glows)
    final moonX = w * 0.72;
    softGlow(c, Offset(moonX, riverTop + h * 0.025), 56 * sc, 11 * sc, _gold, 0.18);
    for (var i = 0; i < 8; i++) {
      final frac = i / 8.0;
      final ry = riverTop + (4.5 + frac * h * 0.044);
      final spread = (14 + (hash(i + 81) * 24) + math.sin(sec * 2.4 + i * 1.5) * 6) * sc;
      final rx = moonX + (hash(i + 92) - 0.5) * 42 * sc + math.sin(sec * 1.6 + i * 2.1) * 7 * sc;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * 3.4 + i * 1.7));
      softGlow(c, Offset(rx, ry), spread * 0.58, (1.8 - frac * 0.6) * sc, _gold, 0.28 * tw);
    }

    // 4 Floating glowing lotus flower lanterns (hoa đăng) bobbing gently on the river
    const lotusX = [0.22, 0.36, 0.66, 0.80];
    for (var i = 0; i < lotusX.length; i++) {
      final lx = w * lotusX[i] + math.sin(sec * 0.75 + i * 2.1) * 5 * sc;
      final ly = riverTop + h * (0.018 + (i % 2) * 0.018) + math.cos(sec * 1.4 + i) * 1.2 * sc;
      final tw = 0.65 + 0.35 * math.sin(sec * 3.2 + i * 1.5);
      // Soft pink-gold reflection beneath the lotus lantern
      softGlow(c, Offset(lx, ly + 3.0 * sc), 11 * sc, 3.2 * sc, _pink, 0.30 * tw);
      // Tiny glowing lotus petals + candle core
      c.drawOval(
        Rect.fromCenter(center: Offset(lx, ly), width: 7.2 * sc, height: 3.4 * sc),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(const Color(0xFFFFA8CC), 0.72 * tw),
      );
      glowDot(c, Offset(lx, ly - 0.8 * sc), 1.35 * sc, _fire3, 0.92 * tw);
    }
  }

  /// Gentle organic wishing sky-lanterns in Acts I–II (circular warm glow + flame core).
  void _ambientLanterns(Canvas c, Size s, double sc, double sec) {
    final fadeOut = 1.0 - smoothstep(6.0, 7.1, sec);
    if (fadeOut <= 0.01) return;
    final w = s.width, h = s.height;
    final count = _gov.scale(12);
    for (var i = 0; i < count; i++) {
      final ph = ((sec * 0.085 * (0.65 + 0.45 * hash(i + 61))) + hash(i + 17)) % 1.0;
      final x = w * (0.14 + 0.72 * hash(i + 83)) + math.sin(ph * 7.5 + i * 1.4) * 14 * sc;
      final y = h * (0.58 - 0.38 * ph);
      final fade = smoothstep(0.0, 0.16, ph) * (1 - smoothstep(0.80, 1.0, ph)) * fadeOut;
      if (fade <= 0.02) continue;
      final lsc = (0.58 + 0.46 * (1 - ph * 0.35)) * sc;
      final o = Offset(x, y);
      softGlow(c, o, 11 * lsc, 11 * lsc, _fire2, 0.36 * fade);
      c.drawOval(
        Rect.fromCenter(center: o, width: 4.6 * lsc, height: 6.2 * lsc),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(_fire3, 0.75 * fade),
      );
      glowDot(c, o.translate(0, 1.0 * lsc), 1.3 * lsc, _fireCore, 0.92 * fade);
    }
  }

  void _meteorPlate(Canvas c, Size s, ui.Image img, double sec, double sc) {
    final fade = smoothstep(2.2, 3.6, sec) * (1.0 - smoothstep(6.4, 7.8, sec));
    if (fade <= 0.01) return;
    final w = s.width, h = s.height;
    final u = (sec / kVipSeconds).clamp(0.0, 1.0);
    final rw = w * 1.24 * (1 + 0.03 * u);
    final rh = rw * img.height / img.width;
    final dst = Rect.fromCenter(
      center: Offset(w * 0.5 + (u - 0.5) * 24 * sc, h * 0.22 + math.sin(u * _tau) * 3 * sc),
      width: rw,
      height: rh,
    );
    drawPlate(c, img, dst, 0.90 + 0.08 * math.sin(sec * 2.4), fade * 0.76);
  }

  /// Choreographed cascading Meteor Shower (104 multi-hued gold/pearl/rose/cyan
  /// comets ramping up with the accelerating heartbeat + glowing sparks &
  /// impact star-rings).
  void _meteorRain(Canvas c, Size s, double sc, double sec, double buildPulse) {
    final w = s.width, h = s.height;
    final count = _gov.scale(_meteors);
    const palette = [_gold, _pearl, _pink, _cyan];
    final pulseBoost = 1.0 + 0.25 * buildPulse;

    for (var i = 0; i < count; i++) {
      // Sparse poetic shooting stars in Act I (1.0–2.8 s), surging into a grand
      // cascading meteor shower through Act II (2.8–6.4 s)!
      final startSec = i < 12
          ? 1.0 + (i / 12.0) * 1.85 + (hash(i + 2) - 0.5) * 0.14
          : 2.75 + 3.65 * math.pow((i - 12) / (_meteors - 12), 0.80) + (hash(i + 2) - 0.5) * 0.14;
      final durSec = 0.82 + 0.34 * hash(i + 19);
      final lt = (sec - startSec) / durSec;
      if (lt < 0 || lt > 1.42) continue;

      final head0 = Offset(w * (0.28 + 0.64 * hash(i + 11)), h * (0.05 + 0.24 * hash(i + 22)));
      final dir = Offset(-0.76, 0.62 + 0.12 * hash(i + 5));
      final len = w * (0.28 + 0.16 * hash(i + 33));
      final k = lt.clamp(0.0, 1.0);
      final head = head0 + dir * (len * k);
      final tailLen = len * (0.44 + 0.24 * hash(i + 44));
      final tail = head - dir * math.min(tailLen, len * k + tailLen * 0.18);

      final a = (lt < 1.0 ? 1.0 : 1.0 - (lt - 1.0) / 0.42) * smoothstep(0.0, 0.10, lt);
      final col = palette[i % 4];
      final isHero = i % 5 == 0;

      // Soft outer comet aura wake + luminous core streak
      streak(c, tail, head, (isHero ? 5.2 : 3.4 + 1.8 * hash(i + 66)) * sc, col, a * 0.40);
      streak(c, tail, head, (isHero ? 2.1 : 1.5) * sc, col, a);

      if (isHero) {
        star4(c, head, 4.8 * sc * pulseBoost, _fireCore, a * 0.96);
        // Delicate expanding impact star-ring when hero comet reaches peak apex
        if (lt > 0.72 && lt < 1.32) {
          final ringU = ((lt - 0.72) / 0.60).clamp(0.0, 1.0);
          final ringR = (4.0 + 18.0 * Curves.easeOut.transform(ringU)) * sc;
          c.drawCircle(
            head,
            ringR,
            pooledPaint()
              ..blendMode = BlendMode.plus
              ..style = PaintingStyle.stroke
              ..strokeWidth = (1.5 * (1 - ringU) + 0.35) * sc
              ..color = withA(col, (1 - ringU) * 0.62),
          );
        }
      } else {
        glowDot(c, head, 2.0 * sc, const Color(0xFFFFFFFF), a);
      }

      // Trailing glowing meteor sparks
      for (var j = 0; j < 3; j++) {
        final f = (j + 1) / 4;
        final o = Offset.lerp(head, tail, f)!.translate(
          (hash(i * 4 + j) - 0.5) * 7 * sc,
          (hash(i * 4 + j + 7) - 0.5) * 7 * sc,
        );
        glowDot(c, o, 0.88 * sc, j == 0 ? col : _gold, a * (1 - f) * 0.85);
      }
    }
  }

  // ─────────────── 2. ANIMATED CIRCLE DANCERS & ROARING BONFIRE ───────────────

  void _bonfireDanceStage(Canvas c, Size s, double sc, double t, double sec, double buildPulse) {
    final w = s.width, h = s.height;
    final ctr = Offset(w * 0.5, h * 0.685);
    // Warm hearth swells smoothly across Act I into roaring Act II climax, pulsing with heartbeat
    final actRamp = 0.52 + 0.48 * smoothstep(0.6, 3.0, sec);
    final inten = actRamp * (1.0 + 0.14 * buildPulse);
    final flicker = 1.0 + 0.08 * math.sin(sec * 15.0) + 0.05 * math.cos(sec * 24.5);

    // Enchanted starlit meadow mound + warm firelight ground pool
    final meadowRect = Rect.fromCenter(
      center: ctr.translate(0, 18 * sc),
      width: w * 0.78,
      height: h * 0.14,
    );
    c.drawOval(
      meadowRect,
      pooledPaint()
        ..shader = ui.Gradient.radial(
          ctr.translate(0, 12 * sc),
          w * 0.39,
          [
            withA(const Color(0xFF3E2238), 0.82),
            withA(const Color(0xFF1A102A), 0.70),
            withA(const Color(0xFF0E081A), 0.0),
          ],
          const [0.0, 0.65, 1.0],
        ),
    );
    softGlow(c, ctr.translate(0, 10 * sc), w * 0.37, h * 0.070, _fire2, 0.48 * inten * flicker);
    softGlow(c, ctr.translate(0, -24 * sc), w * 0.26, h * 0.135, _fire1, 0.30 * inten * flicker);

    // Sacred golden dance-circle rune ring on the meadow floor
    final rx = w * 0.285;
    final ry = h * 0.044;
    final floorCenter = ctr.translate(0, 10 * sc);
    c.drawOval(
      Rect.fromCenter(center: floorCenter, width: rx * 2.06, height: ry * 2.06),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * sc
        ..color = withA(_gold, 0.28 + 0.10 * buildPulse + 0.06 * math.sin(sec * 3.8)),
    );
    c.drawOval(
      Rect.fromCenter(center: floorCenter, width: rx * 1.72, height: ry * 1.72),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7 * sc
        ..color = withA(_pink, 0.18),
    );

    // Compute 8 dancers' 3D elliptical orbit positions & clasped hand anchors
    final rot = sec * 0.85; // graceful orbital dance tempo
    final angles = List<double>.generate(_dancerCount, (i) => rot + i * _tau / _dancerCount);
    final bases = List<Offset>.generate(
      _dancerCount,
      (i) => Offset(
        floorCenter.dx + math.cos(angles[i]) * rx,
        floorCenter.dy + math.sin(angles[i]) * ry,
      ),
    );

    final order = List<int>.generate(_dancerCount, (i) => i)
      ..sort((a, b) => math.sin(angles[a]).compareTo(math.sin(angles[b])));

    final leftHands = List<Offset>.filled(_dancerCount, Offset.zero);
    final rightHands = List<Offset>.filled(_dancerCount, Offset.zero);
    for (var i = 0; i < _dancerCount; i++) {
      final depth = math.sin(angles[i]);
      final k = (0.78 + 0.22 * ((depth + 1) * 0.5)) * sc * 1.52;
      final beat = sec * _tau * 1.35 + i * (math.pi * 0.5);
      final hop = (0.5 - 0.5 * math.cos(beat * 2)) * 4.2 * k;
      final shoulderY = bases[i].dy - hop - 21.5 * k;
      final wave = math.sin(sec * _tau * 0.72 + i * (_tau / _dancerCount) * 2) * 3.8 * k;
      final prev = bases[(i - 1 + _dancerCount) % _dancerCount];
      final next = bases[(i + 1) % _dancerCount];
      final toPrev = prev - bases[i];
      final toNext = next - bases[i];
      final dPrev = toPrev.distance == 0 ? 1.0 : toPrev.distance;
      final dNext = toNext.distance == 0 ? 1.0 : toNext.distance;
      leftHands[i] = Offset(bases[i].dx, shoulderY) +
          (toPrev / dPrev) * (12.5 * k) +
          Offset(0, 1.5 * k - wave);
      rightHands[i] = Offset(bases[i].dx, shoulderY) +
          (toNext / dNext) * (12.5 * k) +
          Offset(0, 1.5 * k + wave * 0.8);
    }

    var firePainted = false;
    for (final i in order) {
      final depth = math.sin(angles[i]);
      if (!firePainted && depth >= 0) {
        _paintBonfireAndVortex(c, ctr, sc, sec, inten, flicker);
        firePainted = true;
      }
      final nextIdx = (i + 1) % _dancerCount;
      final linkDepth = 0.5 * (depth + math.sin(angles[nextIdx]));
      if ((depth < 0 && linkDepth < 0) || (depth >= 0 && linkDepth >= 0)) {
        _paintHandLink(c, rightHands[i], leftHands[nextIdx], sc, sec, i, linkDepth);
      }
      _paintAnimatedDancer(
        c,
        base: bases[i],
        fire: ctr,
        leftHand: leftHands[i],
        rightHand: rightHands[i],
        angle: angles[i],
        depth: depth,
        sc: sc,
        sec: sec,
        index: i,
      );
    }
    if (!firePainted) {
      _paintBonfireAndVortex(c, ctr, sc, sec, inten, flicker);
    }

    // Foreground swaying firelit meadow grass & glowing blossoms
    final grassP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1 * sc;
    final grassCount = _gov.scale(34);
    for (var i = 0; i < grassCount; i++) {
      final gx = ctr.dx + (hash(i + 510) - 0.5) * w * 0.68;
      final gy = ctr.dy + (16 + 24 * hash(i + 520)) * sc;
      final gh = (8 + 11 * hash(i + 530)) * sc;
      final sw = math.sin(sec * 2.4 + i * 0.9) * 3.2 * sc;
      grassP.color = withA(i % 3 == 0 ? _gold : const Color(0xFF6B3E5E), 0.36);
      c.drawPath(
        Path()
          ..moveTo(gx, gy)
          ..quadraticBezierTo(gx + sw * 0.3, gy - gh * 0.5, gx + sw, gy - gh),
        grassP,
      );
      if (i % 4 == 0) {
        glowDot(c, Offset(gx + sw, gy - gh), 1.1 * sc, i.isEven ? _gold : _pink, 0.55);
      }
    }
  }

  void _paintHandLink(
    Canvas c,
    Offset h1,
    Offset h2,
    double sc,
    double sec,
    int i,
    double depth,
  ) {
    final clasp = Offset.lerp(h1, h2, 0.5)!.translate(
      0,
      -1.8 * sc + math.sin(sec * 8.5 + i) * 1.4 * sc,
    );
    final alpha = 0.32 + 0.22 * ((depth + 1) * 0.5);
    final ribbon = Path()
      ..moveTo(h1.dx, h1.dy)
      ..quadraticBezierTo(clasp.dx, clasp.dy, h2.dx, h2.dy);
    c.drawPath(
      ribbon,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6 * sc
        ..color = withA(_gold, alpha),
    );
    final tw = 0.5 + 0.5 * math.sin(sec * 6.0 + i * 1.7);
    glowDot(c, clasp, 1.8 * sc, i.isEven ? _gold : _pink, alpha * (0.6 + 0.4 * tw));
  }

  void _paintAnimatedDancer(
    Canvas c, {
    required Offset base,
    required Offset fire,
    required Offset leftHand,
    required Offset rightHand,
    required double angle,
    required double depth,
    required double sc,
    required double sec,
    required int index,
  }) {
    final isGirl = index.isEven;
    final depth01 = (depth + 1) * 0.5;
    final k = (0.76 + 0.26 * depth01) * sc * 1.52;

    final beat = sec * _tau * 1.35 + index * (math.pi * 0.5);
    final hop = (0.5 - 0.5 * math.cos(beat * 2)) * 4.2 * k;
    final sway = math.sin(beat) * 2.2 * k;
    final lag1 = math.sin(beat - 0.75);
    final lag2 = math.sin(beat - 1.45);

    final tangentX = -math.sin(angle);
    final dirToFire = (fire.dx - base.dx).clamp(-40.0, 40.0) / 40.0;

    c.drawOval(
      Rect.fromCenter(center: base.translate(0, 2.2 * k), width: 15 * k, height: 4.2 * k),
      pooledPaint()..color = withA(const Color(0xFF07030E), 0.42 * (0.5 + 0.5 * depth01)),
    );

    final hip = Offset(base.dx + sway * 0.45, base.dy - hop - 11.5 * k);
    final shoulder = Offset(base.dx + sway, base.dy - hop - 22.5 * k);
    final head = Offset(shoulder.dx + sway * 0.22, shoulder.dy - 5.6 * k);

    final bodyCol = Color.lerp(const Color(0xFF28173D), _dark, depth01)!;
    final dressA = index % 4 == 0
        ? const Color(0xFFFF7EB6)
        : (index % 4 == 2 ? const Color(0xFF9B7BFF) : const Color(0xFF5AD8FF));
    final rimAlpha = 0.55 + 0.38 * depth01;
    final rimShift = Offset(dirToFire * 1.35 * k, -0.4 * k);

    // 1. Flowing silk scarf trailing orbital motion
    final trailDir = -tangentX;
    final ribbonPath = Path()
      ..moveTo(shoulder.dx, shoulder.dy + 1.0 * k)
      ..cubicTo(
        shoulder.dx + trailDir * 8 * k + lag1 * 3 * k,
        shoulder.dy - 2 * k - lag1 * 2 * k,
        shoulder.dx + trailDir * 15 * k + lag2 * 5 * k,
        shoulder.dy + 3 * k + lag2 * 2.5 * k,
        shoulder.dx + trailDir * 21 * k + lag2 * 6.5 * k,
        shoulder.dy - 1 * k - lag1 * 3 * k,
      );
    c.drawPath(
      ribbonPath,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (isGirl ? 2.1 : 1.7) * k
        ..color = withA(isGirl ? dressA : _gold, 0.52),
    );

    // 2. Articulated 2-segment dancing legs
    final stepL = math.sin(beat);
    final stepR = -stepL;
    final liftL = math.max(0.0, math.cos(beat)) * 3.8 * k;
    final liftR = math.max(0.0, -math.cos(beat)) * 3.8 * k;

    final footL = Offset(base.dx - 3.0 * k + stepL * 4.4 * k, base.dy - liftL);
    final footR = Offset(base.dx + 3.0 * k + stepR * 4.4 * k, base.dy - liftR);
    final kneeL = Offset.lerp(hip, footL, 0.52)!.translate(tangentX * 1.8 * k, -liftL * 0.45);
    final kneeR = Offset.lerp(hip, footR, 0.52)!.translate(tangentX * 1.8 * k, -liftR * 0.45);

    final legPath = Path()
      ..moveTo(hip.dx - 1.8 * k, hip.dy)
      ..quadraticBezierTo(kneeL.dx, kneeL.dy, footL.dx, footL.dy)
      ..moveTo(hip.dx + 1.8 * k, hip.dy)
      ..quadraticBezierTo(kneeR.dx, kneeR.dy, footR.dx, footR.dy);

    Paint strokeP(double w, Color col, {bool plus = false}) => pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w
      ..blendMode = plus ? BlendMode.plus : BlendMode.srcOver
      ..color = col;

    c.drawPath(legPath.shift(rimShift), strokeP(2.7 * k, withA(_fire2, rimAlpha * 0.72), plus: true));
    c.drawPath(legPath, strokeP(2.2 * k, bodyCol));
    glowDot(c, footL, 1.1 * k, _gold, 0.45);
    glowDot(c, footR, 1.1 * k, _gold, 0.45);

    // 3. Torso + Twirling Multi-Layer Skirt or Tunic Coat
    if (isGirl) {
      final flare = (9.8 + 2.4 * (0.5 + 0.5 * math.sin(beat * 2))) * k;
      final skirtSway = (lag1 * 3.8 + trailDir * 3.2) * k;
      final hemY = hip.dy + 6.8 * k;
      final skirt = Path()
        ..moveTo(shoulder.dx - 2.6 * k, shoulder.dy + 1.5 * k)
        ..lineTo(hip.dx - 3.2 * k, hip.dy - 2.0 * k)
        ..cubicTo(
          hip.dx - flare * 0.85 + skirtSway * 0.5,
          hip.dy + 2.2 * k,
          hip.dx - flare + skirtSway,
          hemY - 1.0 * k,
          hip.dx - flare * 0.92 + skirtSway,
          hemY,
        )
        ..quadraticBezierTo(
          hip.dx + skirtSway * 1.1,
          hemY + 2.8 * k + math.sin(beat * 2) * 1.0 * k,
          hip.dx + flare * 0.92 + skirtSway,
          hemY - 0.6 * k,
        )
        ..cubicTo(
          hip.dx + flare + skirtSway * 0.6,
          hip.dy + 2.0 * k,
          hip.dx + 3.8 * k,
          hip.dy - 2.0 * k,
          shoulder.dx + 2.6 * k,
          shoulder.dy + 1.5 * k,
        )
        ..close();

      c.drawPath(
        skirt.shift(rimShift),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(_fire2, rimAlpha * 0.65),
      );
      c.drawPath(
        skirt,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            shoulder,
            Offset(hip.dx, hemY + 3 * k),
            [
              Color.lerp(bodyCol, dressA, 0.38)!,
              Color.lerp(bodyCol, dressA, 0.68)!,
              Color.lerp(_fire2, dressA, 0.45)!,
            ],
            const [0.0, 0.68, 1.0],
          ),
      );
      c.drawPath(
        Path()
          ..moveTo(hip.dx - flare * 0.92 + skirtSway, hemY)
          ..quadraticBezierTo(
            hip.dx + skirtSway * 1.1,
            hemY + 2.8 * k,
            hip.dx + flare * 0.92 + skirtSway,
            hemY - 0.6 * k,
          ),
        strokeP(1.1 * k, withA(_fire3, 0.85), plus: true),
      );
    } else {
      final coatSway = (lag1 * 2.4 + trailDir * 2.2) * k;
      final tunic = Path()
        ..moveTo(shoulder.dx - 3.4 * k, shoulder.dy + 1.0 * k)
        ..lineTo(hip.dx - 4.8 * k + coatSway, hip.dy + 2.8 * k)
        ..quadraticBezierTo(
          hip.dx + coatSway,
          hip.dy + 4.2 * k,
          hip.dx + 4.8 * k + coatSway,
          hip.dy + 2.8 * k,
        )
        ..lineTo(shoulder.dx + 3.4 * k, shoulder.dy + 1.0 * k)
        ..close();
      c.drawPath(
        tunic.shift(rimShift),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..color = withA(_fire2, rimAlpha * 0.68),
      );
      c.drawPath(
        tunic,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            shoulder,
            hip.translate(0, 4 * k),
            [bodyCol, Color.lerp(bodyCol, _blue, 0.35)!],
          ),
      );
    }

    // 4. Curved articulated arms clasping neighbors' hands
    final elbowL = Offset.lerp(shoulder.translate(-2.8 * k, 1.0 * k), leftHand, 0.5)!
        .translate(0, 2.6 * k);
    final elbowR = Offset.lerp(shoulder.translate(2.8 * k, 1.0 * k), rightHand, 0.5)!
        .translate(0, 2.6 * k);
    final arms = Path()
      ..moveTo(leftHand.dx, leftHand.dy)
      ..quadraticBezierTo(elbowL.dx, elbowL.dy, shoulder.dx - 2.6 * k, shoulder.dy + 1.2 * k)
      ..lineTo(shoulder.dx + 2.6 * k, shoulder.dy + 1.2 * k)
      ..quadraticBezierTo(elbowR.dx, elbowR.dy, rightHand.dx, rightHand.dy);
    c.drawPath(arms.shift(rimShift), strokeP(2.1 * k, withA(_fire2, rimAlpha * 0.8), plus: true));
    c.drawPath(arms, strokeP(1.7 * k, bodyCol));

    // 5. Head, firelit halo & flowing hair
    c.drawCircle(
      head + rimShift,
      3.9 * k,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..color = withA(_fire3, rimAlpha * 0.85),
    );
    c.drawCircle(head, 3.5 * k, pooledPaint()..color = bodyCol);

    if (isGirl) {
      final hair = Path()
        ..moveTo(head.dx - 2.2 * k, head.dy - 1.5 * k)
        ..cubicTo(
          head.dx + trailDir * 5 * k,
          head.dy + 1 * k,
          head.dx + trailDir * 9 * k + lag1 * 3.5 * k,
          head.dy + 6 * k,
          head.dx + trailDir * 12 * k + lag2 * 4.5 * k,
          head.dy + 10.5 * k,
        );
      c.drawPath(hair, strokeP(2.4 * k, bodyCol));
      glowDot(c, head.translate(-trailDir * 2.0 * k, -2.2 * k), 1.2 * k, _pink, 0.85);
    }
  }

  /// Crossed glowing logs, white-hot coal bed, 4-layer organic Bezier flames,
  /// and a governor-scaled 3D helical ember vortex.
  void _paintBonfireAndVortex(
    Canvas c,
    Offset ctr,
    double sc,
    double sec,
    double inten,
    double flicker,
  ) {
    softGlow(c, ctr.translate(0, 3 * sc), 38 * sc, 10 * sc, _fire1, 0.75 * inten * flicker);
    softGlow(c, ctr.translate(0, 2 * sc), 22 * sc, 6 * sc, _fire3, 0.85 * inten);

    final logP = pooledPaint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5 * sc
      ..color = const Color(0xFF2B1410);
    final crackP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4 * sc
      ..color = withA(_fire2, 0.85 * inten);
    for (final spec in const [
      [-24.0, 6.0, 22.0, -2.0],
      [-20.0, -2.0, 25.0, 7.0],
      [-12.0, 8.0, 14.0, 1.0],
    ]) {
      final a = ctr.translate(spec[0] * sc, spec[1] * sc);
      final b = ctr.translate(spec[2] * sc, spec[3] * sc);
      c.drawLine(a, b, logP);
      c.drawLine(Offset.lerp(a, b, 0.25)!, Offset.lerp(a, b, 0.75)!, crackP);
    }

    const layers = [
      [158.0, 42.0, _fire1, 0.62],
      [124.0, 31.0, _fire2, 0.80],
      [84.0, 20.0, _fire3, 0.92],
      [46.0, 11.0, _fireCore, 0.95],
    ];
    for (var l = 0; l < layers.length; l++) {
      final H = layers[l][0] as double;
      final W = layers[l][1] as double;
      final col = layers[l][2] as Color;
      final al = layers[l][3] as double;
      final n = 6 - l;
      final shape = Path();
      for (var k = 0; k < n; k++) {
        final f = n == 1 ? 0.0 : k / (n - 1) * 2 - 1;
        final seed = k + l * 10;
        final flick = 0.74 + 0.26 * math.sin(sec * 5.8 + seed * 2.1) * math.cos(sec * 3.4 + seed);
        final hh = H * (1 - f.abs() * 0.44) * flick * inten * sc;
        final bx = ctr.dx + f * W * 0.86 * sc;
        final sway = math.sin(sec * 4.2 + seed * 1.3) * 6.5 * sc;
        final tip = Offset(bx + sway + f * 3.5 * sc, ctr.dy - hh);
        final half = W * 0.38 * sc;
        shape
          ..moveTo(bx - half, ctr.dy)
          ..cubicTo(
            bx - half * 1.1,
            ctr.dy - hh * 0.45,
            tip.dx - half * 0.2 + sway * 0.3,
            tip.dy + hh * 0.35,
            tip.dx,
            tip.dy,
          )
          ..cubicTo(
            tip.dx + half * 0.3,
            tip.dy + hh * 0.4,
            bx + half * 1.1,
            ctr.dy - hh * 0.45,
            bx + half,
            ctr.dy,
          )
          ..close();
      }
      c.drawPath(
        shape,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..maskFilter = l < 3 ? blurMask((3.2 - l * 0.8) * sc) : null
          ..shader = ui.Gradient.linear(
            ctr,
            ctr.translate(0, -H * sc),
            [withA(col, al), withA(col, al * 0.58), withA(col, 0.04)],
            const [0.0, 0.58, 1.0],
          ),
      );
    }

    // 3D Helical Ember Vortex spiraling from the bonfire into the night sky
    final emberCount = _gov.scale(92);
    for (var i = 0; i < emberCount; i++) {
      final ph = ((sec * 0.14 * (1.15 + hash(i) * 0.95)) + hash(i + 20)) % 1.0;
      final spiralAng = ph * 10.5 + i * 0.75 + sec * 1.4;
      final spiralRad = (8 + 46 * ph + 14 * hash(i + 5)) * sc;
      final o = Offset(
        ctr.dx + math.cos(spiralAng) * spiralRad,
        ctr.dy - 8 * sc - ph * 265 * sc,
      );
      final col = ph < 0.45
          ? mix(_fireCore, _fire2, ph / 0.45)
          : mix(_fire2, i % 3 == 0 ? _pink : _gold, (ph - 0.45) / 0.55);
      final alpha = (1 - ph) * smoothstep(0, 0.06, ph) * inten;
      glowDot(c, o, (0.85 + 1.15 * hash(i + 8)) * sc, col, alpha);
    }
  }
}
