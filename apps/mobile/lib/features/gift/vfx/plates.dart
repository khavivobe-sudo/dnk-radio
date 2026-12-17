import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../auto_alpha_icon.dart';
import 'vfx_common.dart';

/// Static LRU cache of 3D UE5/Octane & AI art plates (pure `#000000` outer
/// background -> keyed transparency + radial edge vignette fade + additive
/// `BlendMode.screen` / `BlendMode.plus` rendering).
class PlateCache {
  PlateCache._();

  static const couple = 'couple_plate';
  static const campfire = 'campfire_plate';
  static const meteor = 'meteor_plate';

  /// Only `couple` is preloaded eagerly on room boot (`CountrysideScene`);
  /// `campfire` and `meteor` are legacy constants retained for API/test parity,
  /// and all 14 luxury 3D gift plates lazy-load on demand via [ensure] with a
  /// bounded LRU cache so GPU texture memory stays lean.
  static const List<String> activePreloadPlates = <String>[couple];

  static const List<String> luxury3dPlates = <String>[
    'gift_raindrop_plate',
    'gift_phin_coffee_plate',
    'gift_dew_rose_plate',
    'gift_paper_crane_plate',
    'gift_firefly_lamp_plate',
    'gift_rain_umbrella_plate',
    'gift_hoian_lantern_plate',
    'gift_music_box_plate',
    'gift_dalat_fireflies_plate',
    'gift_cloud_train_plate',
    'gift_biolum_camp_plate',
    'gift_dongson_drum_plate',
    'gift_aurora_symphony_plate',
    'gift_galaxy_wedding_plate',
  ];

  static const int maxCachedPlates = 6;

  static final LinkedHashMap<String, ui.Image> _img =
      LinkedHashMap<String, ui.Image>();
  static final Map<String, Future<void>> _loading = <String, Future<void>>{};

  /// Maps a gift ID (e.g. `gift_raindrop`) to its 3D plate asset key.
  static String plateForGift(String giftId) => '${giftId}_plate';

  static ui.Image? peek(String name) {
    final hit = _img.remove(name);
    if (hit == null) return null;
    _img[name] = hit; // refresh LRU recency
    return hit;
  }

  /// Kicks off a lazy on-demand load (idempotent). Missing asset stays null.
  static Future<void> ensure(String name) {
    if (_img.containsKey(name)) {
      peek(name);
      return SynchronousFuture<void>(null);
    }
    return _loading[name] ??= _load(name).whenComplete(() {
      _loading.remove(name);
    });
  }

  static Future<void> preloadAll() =>
      Future.wait(activePreloadPlates.map(ensure));

  static Future<void> _load(String name) async {
    try {
      final data = await rootBundle.load('assets/gifts/plates/$name.png');
      await putBytes(
        name,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } catch (_) {
      // tolerate missing assets gracefully
    }
  }

  /// Decodes at reduced size (width 280 on Web / 420 on mobile), keys pure black
  /// to real transparency, applies a soft radial edge vignette fade so zero
  /// rectangular edges ever show, and stores in the bounded LRU cache.
  static Future<void> putBytes(String name, Uint8List bytes) async {
    final targetW = kIsWeb ? 280 : 420;
    ui.Codec? codec;
    ui.Image? raw;
    ui.Image? keyed;
    try {
      codec = await ui.instantiateImageCodec(bytes, targetWidth: targetW);
      final f = await codec.getNextFrame();
      raw = f.image;
      final isLegacy = name == couple || name == campfire || name == meteor;
      keyed = await removeBlackFromImage(
        raw,
        lo: name == couple ? 0.03 : (isLegacy ? 0.04 : 0.05),
        hi: name == couple ? 0.12 : (isLegacy ? 0.14 : 0.22),
      );
      if (!identical(keyed, raw)) {
        raw.dispose();
        raw = null;
      }
      final feathered = await _applyRadialEdgeFade(keyed);
      if (!identical(feathered, keyed)) {
        keyed.dispose();
        keyed = null;
      }
      final prev = _img.remove(name);
      _img[name] = feathered;
      if (prev != null && !identical(prev, feathered)) {
        prev.dispose();
      }
      _evictOverflow(protectedKey: name);
    } finally {
      codec?.dispose();
    }
  }

  static void _evictOverflow({String? protectedKey}) {
    while (_img.length > maxCachedPlates) {
      String? victim;
      for (final k in _img.keys) {
        if (k != protectedKey && k != couple) {
          victim = k;
          break;
        }
      }
      victim ??= _img.keys.first;
      if (victim == protectedKey) break;
      final evicted = _img.remove(victim);
      _loading.remove(victim);
      evicted?.dispose();
    }
  }

  /// Pre-bakes a smooth elliptical edge feather (`0.78 -> 0.98`) so rectangular
  /// boundaries are 100% invisible under both `screen` and `plus` blends.
  static Future<ui.Image> _applyRadialEdgeFade(ui.Image src) async {
    final w = src.width;
    final h = src.height;
    if (w <= 4 || h <= 4) return src;
    try {
      final rec = ui.PictureRecorder();
      final bounds = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      final c = Canvas(rec, bounds);
      c.saveLayer(bounds, Paint());
      c.drawImage(src, Offset.zero, Paint()..filterQuality = FilterQuality.low);
      c.save();
      c.translate(w * 0.5, h * 0.5);
      c.scale(w * 0.5, h * 0.5);
      c.drawRect(
        const Rect.fromLTRB(-1.1, -1.1, 1.1, 1.1),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            const [
              Color(0x00000000),
              Color(0x00000000),
              Color(0x55000000),
              Color(0xCC000000),
              Color(0xFF000000),
            ],
            const [0.0, 0.74, 0.86, 0.94, 0.99],
          ),
      );
      c.restore();
      c.restore();
      final pic = rec.endRecording();
      final out = await pic.toImage(w, h);
      pic.dispose();
      return out;
    } catch (_) {
      return src;
    }
  }

  @visibleForTesting
  static void clear() {
    for (final img in _img.values) {
      img.dispose();
    }
    _img.clear();
    _loading.clear();
  }
}

/// Draws [img] using additive / screen luminescence (black becomes transparent)
/// into [dst].
void drawPlate(
  Canvas c,
  ui.Image img,
  Rect dst,
  double brightness,
  double opacity, {
  BlendMode blendMode = BlendMode.screen,
}) {
  final a = opacity.clamp(0.0, 1.0);
  if (a <= 0.002) return;
  final b = brightness;
  final paint = pooledPaint()
    ..blendMode = blendMode
    ..filterQuality = FilterQuality.medium;
  // On Flutter Web CanvasKit, skip allocating/compiling a dedicated WebGL
  // ColorFilter.matrix shader when brightness is near 1.0.
  if (kIsWeb && (b - 1.0).abs() <= 0.12) {
    paint.color = Color.fromRGBO(255, 255, 255, a);
  } else {
    paint.colorFilter = ColorFilter.matrix(<double>[
      b, 0, 0, 0, 0, //
      0, b, 0, 0, 0,
      0, 0, b, 0, 0,
      0, 0, 0, a, 0,
    ]);
  }
  c.drawImageRect(
    img,
    Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
    dst,
    paint,
  );
}

/// Renders a UE5/Octane 3D liquid-gold & crystal hero asset at 60fps with:
/// - Automatic on-demand `PlateCache.ensure`
/// - Volumetric cyan-gold light rays
/// - Gentle 3D perspective float / pitch / yaw tilt (`Matrix4`)
/// - Scale-ease reveal + subtle breathing pulse
/// - Additive `BlendMode.screen` + `BlendMode.plus` luminescence bloom
/// - Diagonal specular sheen sweep across the hero silhouette
/// - Expanding crystal shockwave rings & stardust highlights in [batch]
void drawHero3dPlate(
  Canvas canvas, {
  required String giftId,
  required Offset center,
  required double diameter,
  required double t,
  required double revealT,
  required double opacity,
  SpriteBatch? batch,
  Color primaryGlow = const Color(0xFFFFD878),
  Color secondaryGlow = const Color(0xFF66EAFF),
  double floatAmplitude = 6.0,
  double tiltPitch = 0.09,
  double tiltYaw = 0.13,
  double roll = 0.0,
  double rayIntensity = 1.0,
  double sheenPhase = 0.5,
  bool showShockwave = true,
  double shockwaveProgress = 0.0,
}) {
  if (opacity <= 0.004 ||
      diameter <= 2.0 ||
      !center.isFinite ||
      !diameter.isFinite ||
      !t.isFinite) {
    return;
  }

  final plateKey = PlateCache.plateForGift(giftId);
  final plate = PlateCache.peek(plateKey);
  if (plate == null) {
    PlateCache.ensure(plateKey);
  }

  final clampedReveal = revealT.clamp(0.0, 1.0);
  final scaleCurve =
      Curves.easeOutBack.transform(clampedReveal).clamp(0.05, 1.25);
  final breathe = 1.0 + 0.024 * math.sin(t * math.pi * 4.0);
  final effectiveDia = diameter * scaleCurve * breathe;
  final floatY = math.sin(t * math.pi * 2.5) * floatAmplitude;
  final heroCenter = center.translate(0, floatY);
  final alpha = opacity.clamp(0.0, 1.0);

  // 1. Dual-tone volumetric ambient aura behind the 3D hero
  softGlow(
    canvas,
    heroCenter,
    effectiveDia * 0.62,
    effectiveDia * 0.52,
    primaryGlow,
    0.34 * alpha,
  );
  softGlow(
    canvas,
    heroCenter.translate(0, -effectiveDia * 0.06),
    effectiveDia * 0.46,
    effectiveDia * 0.42,
    secondaryGlow,
    0.26 * alpha,
  );

  // 2. Volumetric cyan-gold god rays rotating gently behind the hero
  if (rayIntensity > 0.01) {
    const rayCount = 8;
    for (var i = 0; i < rayCount; i++) {
      final baseAngle = i * (math.pi * 2 / rayCount) + t * 0.45;
      final rayLen = effectiveDia * (0.58 + 0.14 * math.sin(t * 5.0 + i));
      final tip = heroCenter.translate(
        math.cos(baseAngle) * rayLen,
        math.sin(baseAngle) * rayLen,
      );
      final perp = Offset(-math.sin(baseAngle), math.cos(baseAngle));
      final innerW = effectiveDia * 0.03;
      final outerW = effectiveDia * 0.16;
      final rayPath = Path()
        ..moveTo(heroCenter.dx - perp.dx * innerW, heroCenter.dy - perp.dy * innerW)
        ..lineTo(heroCenter.dx + perp.dx * innerW, heroCenter.dy + perp.dy * innerW)
        ..lineTo(tip.dx + perp.dx * outerW, tip.dy + perp.dy * outerW)
        ..lineTo(tip.dx - perp.dx * outerW, tip.dy - perp.dy * outerW)
        ..close();
      final col = i.isEven ? primaryGlow : secondaryGlow;
      final peakA = (0.11 + 0.04 * math.sin(t * 7.0 + i * 1.3)) *
          alpha *
          rayIntensity;
      canvas.drawPath(
        rayPath,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            heroCenter,
            tip,
            [withA(col, 0.0), withA(col, peakA), withA(col, 0.0)],
            const [0.0, 0.34, 1.0],
          ),
      );
    }
  }

  // 3. Expanding crystal shockwave ring (into batched drawRawAtlas if provided)
  if (showShockwave && batch != null && shockwaveProgress > 0.0 && shockwaveProgress < 1.0) {
    final swEase = Curves.easeOutCubic.transform(shockwaveProgress.clamp(0.0, 1.0));
    final ringR = effectiveDia * (0.28 + swEase * 0.62);
    final ringA = (1.0 - swEase) * alpha * 0.72;
    batch.addColor(
      heroCenter.dx,
      heroCenter.dy,
      ringR,
      secondaryGlow,
      ringA,
      tile: VfxGlowSprites.tileRing,
    );
    batch.addColor(
      heroCenter.dx,
      heroCenter.dy,
      ringR * 0.78,
      primaryGlow,
      ringA * 0.65,
      tile: VfxGlowSprites.tileRing,
    );
  }

  // 4. 3D perspective float + pitch/yaw tilt transform around hero pivot
  final rx = math.sin(t * math.pi * 2.2) * tiltPitch;
  final ry = math.cos(t * math.pi * 1.8) * tiltYaw;
  final m = Matrix4.identity()
    ..setEntry(3, 2, 0.0014)
    ..rotateX(rx)
    ..rotateY(ry)
    ..rotateZ(roll);

  canvas.save();
  canvas.translate(heroCenter.dx, heroCenter.dy);
  canvas.transform(m.storage);

  final dst = Rect.fromCenter(
    center: Offset.zero,
    width: effectiveDia,
    height: effectiveDia,
  );

  if (plate != null) {
    // Rich crystal & liquid-gold body via screen blend (0% black leakage)
    drawPlate(
      canvas,
      plate,
      dst,
      1.04 + 0.06 * math.sin(t * math.pi * 4.0),
      alpha,
      blendMode: BlendMode.screen,
    );
    // Additive luminescence bloom pass for Octane highlights
    drawPlate(
      canvas,
      plate,
      dst,
      1.0,
      alpha * 0.28,
      blendMode: BlendMode.plus,
    );
  } else {
    // Zero-plastic luminous crystal-gold halo while async plate decode finishes
    softGlow(
      canvas,
      Offset.zero,
      effectiveDia * 0.34,
      effectiveDia * 0.34,
      primaryGlow,
      0.55 * alpha,
    );
    softGlow(
      canvas,
      Offset.zero,
      effectiveDia * 0.20,
      effectiveDia * 0.20,
      const Color(0xFFFFFFFF),
      0.42 * alpha,
    );
  }

  // 5. Specular sheen sweep across the 3D hero silhouette
  final sheenT = (sheenPhase % 1.0);
  if (sheenT > 0.02 && sheenT < 0.98) {
    final sweepPos = lerp(-effectiveDia * 0.42, effectiveDia * 0.42, sheenT);
    final sheenAlpha =
        math.sin(sheenT * math.pi).clamp(0.0, 1.0) * 0.46 * alpha;
    if (sheenAlpha > 0.01) {
      final sheenStart = Offset(sweepPos - effectiveDia * 0.14, -effectiveDia * 0.28);
      final sheenEnd = Offset(sweepPos + effectiveDia * 0.14, effectiveDia * 0.28);
      canvas.save();
      canvas.clipPath(
        Path()
          ..addOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: effectiveDia * 0.78,
              height: effectiveDia * 0.78,
            ),
          ),
      );
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: effectiveDia * 0.82,
          height: effectiveDia * 0.82,
        ),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            sheenStart,
            sheenEnd,
            [
              const Color(0x00FFFFFF),
              withA(const Color(0xFFFFF6DC), sheenAlpha),
              withA(secondaryGlow, sheenAlpha * 0.75),
              const Color(0x00FFFFFF),
            ],
            const [0.0, 0.45, 0.58, 1.0],
          ),
      );
      canvas.restore();
      // Traveling diamond star glint along the sweep crest
      if (batch != null) {
        batch.addColor(
          heroCenter.dx + sweepPos * 0.65,
          heroCenter.dy - sweepPos * 0.28,
          effectiveDia * 0.09,
          const Color(0xFFFFFAEA),
          sheenAlpha * 1.4,
          tile: VfxGlowSprites.tileStar,
          rotation: t * 2.5,
        );
      }
    }
  }

  canvas.restore();
}
