// Frame-cost measurement for the painted gift scenes.
//
// This answers a question the user asked directly — "test lại xem có bị tụt FPS
// không" — with numbers rather than an assertion. It records a real `Picture`
// and rasterises it for every frame of a scene's authored timeline, and reports
// the per-frame cost.
//
// ## What it does and does not prove
//
// The paint runs in the Flutter test engine (Skia, software surface), not on a
// phone GPU. A scene that costs 8 ms here may cost 3 ms on a device, or 12 ms —
// the *ratio* between scenes matters more than the absolute number. What this
// pins down:
//
//   * whether a change made a scene dramatically more expensive;
//   * whether any frame is an outlier (a blur that runs once, a layer that
//     pops);
//   * whether the per-frame cost stays under a 60 Hz budget by a margin.
//
// Skipped by default because recording hundreds of pictures takes minutes. Run:
//
//   flutter test test/painted_scene_cost_test.dart --run-skipped

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dnk_radio/features/gift/painted/countryside_couple_scene.dart';
import 'package:dnk_radio/features/gift/painted/fireworks_scene.dart';
import 'package:dnk_radio/features/gift/painted/moon_goddess_scene.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';

/// The three v5.1 gifts. Kept as a literal list rather than read from the
/// registry: the registry holds ~40 scenes from five generations, and measuring
/// all of them at three screen sizes would take long enough that nobody would
/// run this.
const _scenes = <PaintedGiftScene>[
  MoonGoddessScene(),
  FireworksScene(),
  CountrysideCoupleScene(),
];

const _sizes = <String, Size>{
  // A common mid-range Android phone in logical pixels.
  '360x720': Size(360, 720),
  // A tall flagship.
  '412x915': Size(412, 915),
  // A tablet / desktop window: the worst case for painted area.
  '820x1180': Size(820, 1180),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('painted scenes stay inside the frame budget', () async {
    // A 60 Hz frame is 16.67 ms of *total* frame work. The painted layer gets
    // half of it; the render thread still has to composite, run the video layer
    // and present.
    const budgetMs = 8.0;

    // Collect every number before asserting, so one slow scene does not stop
    // the others from being measured and printed.
    final failures = <String>[];

    for (final scene in _scenes) {
      for (final entry in _sizes.entries) {
        final samples = await _measureFrames(scene, entry.value, 30);
        if (samples.isEmpty) continue;

        final build = _stats(samples.map((s) => s.buildMs).toList());
        final raster = _stats(samples.map((s) => s.rasterMs).toList());

        // ignore: avoid_print
        print('${scene.code.padRight(12)} ${entry.key.padRight(9)} '
            'build median ${build.median.toStringAsFixed(2)} '
            'p95 ${build.p95.toStringAsFixed(2)}  |  '
            'raster median ${raster.median.toStringAsFixed(2)} '
            'p95 ${raster.p95.toStringAsFixed(2)}  |  '
            'total median ${(build.median + raster.median).toStringAsFixed(2)} ms');

        if (build.median >= budgetMs) {
          failures.add('${scene.code} at ${entry.key}: build median '
              '${build.median.toStringAsFixed(2)} ms >= ${budgetMs}ms');
        }
      }
    }

    expect(failures, isEmpty, reason: failures.join('\n'));
  }, skip: true);
}

class _Stats {
  const _Stats(this.median, this.p95, this.worst);
  final double median;
  final double p95;
  final double worst;
}

_Stats _stats(List<double> values) {
  final sorted = List<double>.of(values)..sort();
  return _Stats(
    sorted[sorted.length ~/ 2],
    sorted[(sorted.length * 0.95).floor().clamp(0, sorted.length - 1)],
    sorted.last,
  );
}

/// Measures every frame of [scene], timing the two halves separately.
///
/// **Build** (Dart path construction + `endRecording`) is the part a scene
/// author controls, and the part that scales the same way on a phone: it is CPU
/// work, not GPU work. **Raster** (`toImage`) is where the draw calls actually
/// execute — inside `flutter test` that runs on Skia's *software* backend, which
/// is one to two orders of magnitude slower than a phone GPU and therefore only
/// useful as a relative signal.
///
/// Reporting them separately is the whole point: summing them and comparing to a
/// 16 ms budget would condemn a scene for the test harness's CPU rasteriser.
Future<List<({double buildMs, double rasterMs})>> _measureFrames(
  PaintedGiftScene scene,
  Size size,
  int fps,
) async {
  final frames = (scene.durationMs * fps) ~/ 1000;
  final samples = <({double buildMs, double rasterMs})>[];
  final detail = PaintedDetail.forSize(size, reduceMotion: false);

  for (var i = 0; i < frames; i++) {
    final t = frames == 1 ? 0.0 : i / (frames - 1);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & size);

    final buildWatch = Stopwatch()..start();
    scene.paint(canvas, size, t, detail);
    final picture = recorder.endRecording();
    buildWatch.stop();

    final rasterWatch = Stopwatch()..start();
    final image = await picture.toImage(
      size.width.round(),
      size.height.round(),
    );
    rasterWatch.stop();

    image.dispose();
    picture.dispose();
    samples.add((
      buildMs: buildWatch.elapsedMicroseconds / 1000.0,
      rasterMs: rasterWatch.elapsedMicroseconds / 1000.0,
    ));
  }

  // Drop the first frame: it pays one-time shader and layer setup and would
  // skew a scene whose steady state is fine.
  if (samples.length > 3) samples.removeAt(0);
  return samples;
}
