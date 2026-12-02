import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/painted/art_scenes.dart';
import 'package:dnk_radio/features/gift/painted/painted_registry.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the artwork-based gift scenes to PNG.
///
/// These scenes paint a decoded `ui.Image`, so the harness must decode the asset
/// first — exactly what [ArtGiftAssets.preload] does at runtime. Without that the
/// scene draws its (intentional) placeholder ring and the render would look
/// empty, which would be a false negative.
///
/// Run: flutter test --run-skipped test/art_gifts_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Decode the real artwork from the bundle before any painting happens.
    await ArtGiftAssets.preload();
  });

  final scenes = ArtGiftScenes.all;
  final outDir = Directory('test/goldens/art');

  test('the artwork assets decode', () {
    for (final asset in ArtGiftAssets.cinematicArtAssets) {
      expect(ArtGiftAssets.ready(asset), isTrue,
          reason: '$asset failed to decode — the gift would show a placeholder');
    }
  });

  test('art-based scenes are registered', () {
    expect(scenes.length, 2);
    final codes = scenes.map((s) => s.code).toList()..sort();
    expect(codes, ['hangnga', 'phuonghoang']);
  });

  test('art scenes paint at every moment without throwing', () {
    const size = Size(320, 640);
    for (final s in scenes) {
      for (final t in <double>[0.0, 0.1, 0.3, 0.5, 0.7, 0.9, 1.0]) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        expect(() => s.paint(c, size, t, PaintedDetail.high), returnsNormally,
            reason: '${s.code} threw at t=$t');
        expect(() => s.paint(c, size, t, PaintedDetail.low), returnsNormally,
            reason: '${s.code} threw at low detail t=$t');
        rec.endRecording().dispose();
      }
    }
  });

  test('art scenes survive degenerate sizes', () {
    for (final s in scenes) {
      for (final size in const <Size>[Size.zero, Size(1, 1), Size(20, 800), Size(800, 20)]) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        expect(() => s.paint(c, size, 0.5, PaintedDetail.high), returnsNormally,
            reason: '${s.code} threw at $size');
        rec.endRecording().dispose();
      }
    }
  });

  test('opt-in: render PNG frames for human review', () async {
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    const size = Size(320, 640);
    for (final s in scenes) {
      for (final t in <double>[0.30, 0.50, 0.72]) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec, Rect.fromLTWH(0, 0, size.width, size.height));
        s.paint(c, size, t, PaintedDetail.high);
        final pic = rec.endRecording();
        final img = await pic.toImage(size.width.round(), size.height.round());
        pic.dispose();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        if (bytes != null) {
          final data = bytes.buffer.asUint8List();
          // A scene that failed to draw the artwork would produce a very small
          // PNG (a flat gradient compresses tiny), so guard on payload size.
          expect(data.length, greaterThan(20000),
              reason: '${s.code} @$t looks empty — is the artwork decoded?');
          File('${outDir.path}/${s.code}_${(t * 100).round()}.png').writeAsBytesSync(data);
        }
      }
    }
  }, skip: true);
}
