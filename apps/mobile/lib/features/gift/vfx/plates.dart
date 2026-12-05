import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../auto_alpha_icon.dart';
import 'package:flutter/services.dart';

/// Static cache of AI art plates (black background → used with additive blend).
class PlateCache {
  PlateCache._();
  static const couple = 'couple_plate';
  static const campfire = 'campfire_plate';
  static const meteor = 'meteor_plate';

  static final Map<String, ui.Image> _img = {};
  static final Map<String, Future<void>> _loading = {};

  static ui.Image? peek(String name) => _img[name];

  /// Kick off a load (idempotent). Missing asset → stays null (fallback art).
  static Future<void> ensure(String name) =>
      _loading[name] ??= _load(name);

  static Future<void> preloadAll() => Future.wait(
      [couple, campfire, meteor].map(ensure));

  static Future<void> _load(String name) async {
    try {
      final data = await rootBundle.load('assets/gifts/plates/$name.png');
      await putBytes(
          name, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      // tolerate missing assets
    }
  }

  /// Decodes at reduced size (width 540 max) and stores.
  static Future<void> putBytes(String name, Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 540);
    final f = await codec.getNextFrame();
    // black -> real transparency (once, in an isolate)
    _img[name] = await removeBlackFromImage(f.image,
        lo: name == couple ? 0.03 : 0.04,
        hi: name == couple ? 0.12 : 0.14);
  }
}

/// Draws [img] additively (black becomes transparent) into [dst].
void drawPlate(Canvas c, ui.Image img, Rect dst, double brightness,
    double opacity) {
  final b = brightness;
  final paint = Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = ColorFilter.matrix(<double>[
      b, 0, 0, 0, 0, //
      0, b, 0, 0, 0,
      0, 0, b, 0, 0,
      0, 0, 0, opacity, 0,
    ]);
  c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      dst,
      paint);
}



