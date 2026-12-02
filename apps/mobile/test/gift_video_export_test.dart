import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/gift3d/gift3d_detail_scenes.dart';
import 'package:dnk_radio/features/gift/gift3d/gift3d_detail_scenes2.dart';
import 'package:dnk_radio/features/gift/painted/cinematic_scenes.dart';
import 'package:dnk_radio/features/gift/painted/countryside_couple_scene.dart';
import 'package:dnk_radio/features/gift/painted/fireworks_scene.dart';
import 'package:dnk_radio/features/gift/painted/moon_goddess_scene.dart';
import 'package:dnk_radio/features/gift/painted/new_scenes.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/painted/painted_registry.dart';
import 'package:dnk_radio/features/gift/post_process.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders every gift effect to a numbered PNG sequence, ready for ffmpeg.
///
/// ## Why a PNG sequence and not a video directly
///
/// Flutter's test binding has no video encoder, and writing one would mean
/// shipping an MP4 muxer. A numbered PNG sequence plus `ffmpeg -framerate N -i
/// frame_%04d.png` is the standard offline-render workflow in every animation
/// pipeline, it lets a single bad frame be inspected in isolation, and it keeps
/// this harness dependency-free.
///
/// ## What it produces
///
/// For each gift, `test/video/<code>/frame_0000.png … frame_NNNN.png` at
/// [fps] frames per second over the scene's own `durationMs`. The companion
/// script `tools/make_gift_videos.mjs` encodes those sequences to MP4 with the
/// gift's own soundtrack.
///
/// Run: flutter test --run-skipped test/gift_video_export_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Portrait phone aspect — the way the effect is actually seen.
  const size = Size(360, 720);
  const fps = 30;
  final outRoot = Directory('test/video');

  /// Every scene the catalogue can show, in a stable order.
  List<PaintedGiftScene> allScenes() => <PaintedGiftScene>[
        ...Gift3dDetailScenes.all,
        ...Gift3dDetailScenes2.all,
        ...ArtGiftScenes.all,
        ...NewGiftScenes.all,
        ...CinematicGiftScenes.all,
        // v5.1.0 — the three premium effects delivered instead of PAG assets.
        const MoonGoddessScene(),
        const FireworksScene(),
        const CountrysideCoupleScene(),
      ];

  test('every scene paints a full-resolution frame without throwing', () {
    for (final scene in allScenes()) {
      for (final t in <double>[0.0, 0.2, 0.5, 0.8, 1.0]) {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec, Rect.fromLTWH(0, 0, size.width, size.height));
        expect(
          () => scene.paint(canvas, size, t, PaintedDetail.high),
          returnsNormally,
          reason: '${scene.code} threw at t=$t',
        );
        rec.endRecording().dispose();
      }
    }
  });

  test('opt-in: export every gift as a PNG frame sequence', timeout: const Timeout(Duration(minutes: 45)), () async {
    if (!outRoot.existsSync()) outRoot.createSync(recursive: true);

    final sceneFilter = Platform.environment['GIFT_SCENE'];
    final scenes = allScenes()
        .where((s) => sceneFilter == null || sceneFilter.isEmpty || s.code == sceneFilter)
        .toList();

    // ignore: avoid_print
    print('exporting ${scenes.length} gift(s) at ${size.width.toInt()}x'
        '${size.height.toInt()} @ ${fps}fps');

    for (final scene in scenes) {
      final dir = Directory('${outRoot.path}/${scene.code}');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);

      final totalFrames = (scene.durationMs / 1000 * fps).round().clamp(1, 900);
      final grade = _gradeFor(scene.code);

      for (var f = 0; f < totalFrames; f++) {
        final t = f / (totalFrames - 1);

        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec, Rect.fromLTWH(0, 0, size.width, size.height));

        // Paint the scene through the same post-process wrapper the live host
        // uses, so the video shows exactly what a user will see.
        const post = GiftPostProcess();
        canvas.saveLayer(Offset.zero & size, Paint());
        post.entranceFlash(canvas, size, t, grade.gain);
        scene.paint(canvas, size, t, PaintedDetail.high);
        post.apply(canvas, size, grade, t: t);
        post.exitDissolve(canvas, size, t, grade.gain);
        canvas.restore();

        final picture = rec.endRecording();
        final image = await picture.toImage(size.width.round(), size.height.round());
        picture.dispose();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (bytes == null) continue;
        final name = 'frame_${f.toString().padLeft(4, '0')}.png';
        File('${dir.path}/$name').writeAsBytesSync(bytes.buffer.asUint8List());

        // Progress line: a silent 400-frame export looks like a hang.
        if (f % 30 == 0 || f == totalFrames - 1) {
          // ignore: avoid_print
          print('    ${scene.code} frame ${f + 1}/$totalFrames');
        }
      }

      // ignore: avoid_print
      print('  ${scene.code.padRight(12)} $totalFrames frames  grade=${_gradeName(scene.code)}');
    }
  }, skip: true);
}

/// Each gift gets the colour grade that matches its palette, so the whole
/// catalogue feels like it was shot on a small set of film stocks rather than
/// assembled from unrelated effects.
GiftGrade _gradeFor(String code) {
  switch (code) {
    case 'tinhthe':
    case 'kimcuong':
    case 'bienthung':
      return GiftGrade.moonlit;
    case 'hanhtinh':
    case 'hoden':
    case 'tinhtoi':
    case 'diaucau':
      return GiftGrade.cosmic;
    case 'khoidiem':
    case 'nutthat':
    case 'vuongmien':
    case 'phuongbay':
    case 'phuonghoang':
      return GiftGrade.fiery;
    case 'xoayoc':
    case 'thanhlau':
    case 'hangngamua':
      return GiftGrade.moonlit;
    case 'muavu':
    case 'hoasen':
    case 'anhdau':
    case 'hangnga':
    case 'canhdong':
      return GiftGrade.dawn;
    case 'phaohoa':
      return GiftGrade.fiery;
    default:
      return GiftGrade.warm;
  }
}

String _gradeName(String code) {
  final g = _gradeFor(code);
  if (identical(g, GiftGrade.moonlit)) return 'moonlit';
  if (identical(g, GiftGrade.cosmic)) return 'cosmic';
  if (identical(g, GiftGrade.fiery)) return 'fiery';
  if (identical(g, GiftGrade.dawn)) return 'dawn';
  return 'warm';
}
