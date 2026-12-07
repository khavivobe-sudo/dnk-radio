import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../auto_alpha_icon.dart';
import 'vfx_common.dart';

/// Static cache of AI art plates (black background → used with additive blend).
class PlateCache {
  PlateCache._();
  static const couple = 'couple_plate';
  static const campfire = 'campfire_plate';
  static const meteor = 'meteor_plate';

  /// Only `couple` is rendered by active VFX scenes (`CountrysideScene`);
  /// `campfire` and `meteor` are legacy constants retained for API/test parity
  /// and are intentionally excluded from runtime preloading.
  static const List<String> activePreloadPlates = <String>[couple];

  static final Map<String, ui.Image> _img = {};
  static final Map<String, Future<void>> _loading = {};

  static ui.Image? peek(String name) => _img[name];

  /// Kick off a load (idempotent). Missing asset → stays null (fallback art).
  static Future<void> ensure(String name) =>
      _loading[name] ??= _load(name);

  static Future<void> preloadAll() =>
      Future.wait(activePreloadPlates.map(ensure));

  static Future<void> _load(String name) async {
    try {
      final data = await rootBundle.load('assets/gifts/plates/$name.png');
      await putBytes(
          name, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      // tolerate missing assets
    }
  }

  /// Decodes at reduced size (width 280 on Web / 420 on mobile) and stores.
  static Future<void> putBytes(String name, Uint8List bytes) async {
    final targetW = kIsWeb ? 280 : 420;
    ui.Codec? codec;
    ui.Image? raw;
    try {
      codec = await ui.instantiateImageCodec(bytes, targetWidth: targetW);
      final f = await codec.getNextFrame();
      raw = f.image;
      // black -> real transparency (isolate on native, micro-yielded LUT chunks on Web)
      final processed = await removeBlackFromImage(
        raw,
        lo: name == couple ? 0.03 : 0.04,
        hi: name == couple ? 0.12 : 0.14,
      );
      if (!identical(processed, raw)) {
        raw.dispose();
      }
      final prev = _img[name];
      _img[name] = processed;
      if (prev != null && !identical(prev, processed)) {
        prev.dispose();
      }
    } finally {
      codec?.dispose();
    }
  }
}

/// Draws [img] additively (black becomes transparent) into [dst].
void drawPlate(Canvas c, ui.Image img, Rect dst, double brightness,
    double opacity) {
  final a = opacity.clamp(0.0, 1.0);
  final b = brightness;
  final paint = pooledPaint()..filterQuality = FilterQuality.medium;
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
      paint);
}



