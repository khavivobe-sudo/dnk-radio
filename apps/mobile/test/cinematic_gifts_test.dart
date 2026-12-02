import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/painted/cinematic_scenes.dart';
import 'package:dnk_radio/features/gift/painted/new_scenes.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the v3.7.0 cinematic gift scenes to PNG for human review.
///
/// The previous painted gifts were rejected by the client as "cartoon blobs", so
/// this harness exists to make that judgement possible *before* shipping: it
/// writes 4 frames per scene at 25 / 45 / 70 / 88 % of the timeline.
///
/// Run: flutter test --run-skipped test/cinematic_gifts_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // v3.8.0: the new gift scenes join the cinematic sweep.
  final scenes = <PaintedGiftScene>[...CinematicGiftScenes.all, ...NewGiftScenes.all];
  final outDir = Directory('test/goldens/cinematic');

  test('every cinematic scene is registered with sane metadata', () {
    expect(scenes.length, 10);
    for (final s in scenes) {
      expect(s.code, isNotEmpty);
      expect(s.name, isNotEmpty);
      expect(s.durationMs, greaterThanOrEqualTo(10000));
      expect(s.drawBudget, lessThanOrEqualTo(60));
    }
    final codes = scenes.map((s) => s.code).toList()..sort();
    expect(codes, [
      'anhdau', 'bienthung', 'buomvuon', 'dentroi', 'hangnga',
      'muavu', 'phuongbay', 'phuonghoang', 'thanhlau', 'tinhtoi',
    ]);
  });

  test('every cinematic scene paints at every moment without throwing', () {
    const size = Size(300, 600);
    for (final s in scenes) {
      for (final t in <double>[0.0, 0.08, 0.2, 0.35, 0.5, 0.65, 0.8, 0.92, 1.0]) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        expect(() => s.paint(c, size, t, PaintedDetail.high), returnsNormally,
            reason: '${s.code} threw at t=$t (high)');
        expect(() => s.paint(c, size, t, PaintedDetail.low), returnsNormally,
            reason: '${s.code} threw at t=$t (low)');
        rec.endRecording().dispose();
      }
    }
  });

  test('cinematic scenes survive degenerate canvas sizes', () {
    for (final s in scenes) {
      for (final size in const <Size>[Size.zero, Size(1, 1), Size(24, 900), Size(900, 24)]) {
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
    const size = Size(300, 600);
    for (final s in scenes) {
      for (final t in <double>[0.25, 0.45, 0.70, 0.88]) {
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
          // A near-flat frame means the scene failed to draw anything meaningful;
          // assert a real payload so a silent regression is caught here.
          expect(data.length, greaterThan(4000), reason: '${s.code} @$t almost blank');
          File('${outDir.path}/${s.code}_${(t * 100).round()}.png').writeAsBytesSync(data);
        }
      }
    }
  }, skip: true);
}
