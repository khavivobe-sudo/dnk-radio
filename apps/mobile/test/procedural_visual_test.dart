import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opt-in visual dump for the ten procedural gifts.
///
/// Skipped by default so `flutter test` stays fast. Run it explicitly:
///
/// ```
/// flutter test --run-skipped test/procedural_visual_test.dart
/// ```
///
/// Output: `test/goldens/procedural/<code>_<pct>.png` — three moments per gift
/// (early, mid, late) at phone size, rendered at the high detail tier. These are
/// the frames to look at when judging whether a gift reads as a rendered object
/// or as flat shapes; the structural suite cannot answer that.
void main() {
  const size = Size(390, 844);

  test('renders PNG frames for human review', () async {
    final outDir = Directory('test/goldens/procedural');
    if (!outDir.existsSync()) outDir.createSync(recursive: true);

    for (final spec in ProceduralGifts.all) {
      for (final t in <double>[0.30, 0.55, 0.80]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Offset.zero & size);
        spec.paint(canvas, size, t, PaintedDetail.high, 1);
        final picture = recorder.endRecording();
        final image = await picture.toImage(
          size.width.round(),
          size.height.round(),
        );
        picture.dispose();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data == null) continue;
        final name = '${spec.code}_${(t * 100).round()}';
        File('${outDir.path}/$name.png').writeAsBytesSync(data.buffer.asUint8List());
      }
    }
  }, skip: true);
}
