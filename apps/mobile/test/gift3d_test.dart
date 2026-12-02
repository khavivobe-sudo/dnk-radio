import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/gift3d/gift3d_detail_scenes.dart';
import 'package:dnk_radio/features/gift/gift3d/gift3d_detail_scenes2.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the five v3.5.0 3D gift scenes to PNG so the artwork can be looked at
/// (and so a regression in the renderer shows up as a diff, not as a vibe).
///
/// This file is **opt-in**: run it with
/// `flutter test --run-skipped test/gift3d_test.dart`
/// because rasterising full-screen gradients on the CPU is slow in CI.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final outDir = Directory('test/goldens/gift3d');
  // v3.8.0: `Gift3dDetailScenes` replaces the first wave for the same five
  // codes, so it is rendered in its place. Wave 2 (diamond/crown/rocket/globe/
  // black hole) has no detail replacement yet and is rendered as-is.
  final scenes = <PaintedGiftScene>[
    ...Gift3dDetailScenes.all,
    ...Gift3dDetailScenes2.all,
    // Wave-1/2 originals are no longer rendered: the detail passes above
    // supersede them for the same gift codes.
  ];

  test('every 3D scene is registered with sane metadata', () {
    // 5 from the v3.5.0 wave + 5 from the v3.6.0 wave.
    expect(scenes.length, 10);
    for (final scene in scenes) {
      expect(scene.code, isNotEmpty);
      expect(scene.name, isNotEmpty);
      expect(scene.durationMs, greaterThanOrEqualTo(7000));
      expect(scene.durationMs, lessThanOrEqualTo(16000));
      expect(scene.drawBudget, lessThanOrEqualTo(60),
          reason: '${scene.code} exceeds the frame budget');
    }
    final codes = scenes.map((s) => s.code).toList()..sort();
    expect(codes, [
      'diaucau', 'hanhtinh', 'hoden', 'khoidiem', 'kimcuong',
      'nutthat', 'phithuyen', 'tinhthe', 'vuongmien', 'xoayoc',
    ]);
  });

  test('every 3D scene paints at every moment without throwing', () {
    const size = Size(240, 520);
    for (final scene in scenes) {
      for (final t in <double>[0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        expect(
          () => scene.paint(canvas, size, t, PaintedDetail.high),
          returnsNormally,
          reason: '${scene.code} threw at t=$t',
        );
        expect(
          () => scene.paint(canvas, size, t, PaintedDetail.low),
          returnsNormally,
          reason: '${scene.code} threw at low detail t=$t',
        );
        recorder.endRecording().dispose();
      }
    }
  });

  test('3D scenes survive degenerate canvas sizes', () {
    for (final scene in scenes) {
      for (final size in const <Size>[
        Size.zero,
        Size(1, 1),
        Size(20, 900),
        Size(900, 20),
      ]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        expect(
          () => scene.paint(canvas, size, 0.5, PaintedDetail.high),
          returnsNormally,
          reason: '${scene.code} threw at $size',
        );
        recorder.endRecording().dispose();
      }
    }
  });

  test('opt-in: render PNG frames for human review', () async {
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    const size = Size(240, 520);
    for (final scene in scenes) {
      for (final t in <double>[0.28, 0.5, 0.82]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size.width, size.height));
        scene.paint(canvas, size, t, PaintedDetail.high);
        final picture = recorder.endRecording();
        final image = await picture.toImage(size.width.round(), size.height.round());
        picture.dispose();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data != null) {
          final bytes = data.buffer.asUint8List();
          expect(bytes.length, greaterThan(2000),
              reason: '${scene.code} @$t looks blank');
          File('${outDir.path}/${scene.code}_${(t * 100).round()}.png')
              .writeAsBytesSync(bytes);
        }
      }
    }
  }, skip: true);
}
