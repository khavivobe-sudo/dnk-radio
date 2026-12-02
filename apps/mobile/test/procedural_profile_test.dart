import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/gift3d/renderer3d.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_kit.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_registry.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_types.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Isolates where a gift's frame time actually goes.
///
/// `procedural_benchmark_test.dart` says *how expensive* a gift is; this says
/// *why*, by timing the same scene three ways:
///
///  1. **full**      — the real `paint`;
///  2. **no-pool**   — the same scene with `Kit.drawPool` made a no-op, so the
///                     difference is particle cost;
///  3. **no-mesh**   — the same scene with `Renderer3D.render` made a no-op, so
///                     the difference is geometry cost.
///
/// The two hooks are ordinary static fields that only this file sets; the
/// production path never touches them (both default to null = "always draw"),
/// which is why this measurement can exist without putting a branch in the
/// hot loop.
void main() {
  const size = Size(390, 844);

  test('split frame cost into mesh and particle time', () {
    final out = StringBuffer();
    out.writeln('gift,tier,full_ms,mesh_ms,particles_ms,other_ms');

    for (final spec in ProceduralGifts.all) {
      for (final detail in <PaintedDetail>[
        PaintedDetail.low,
        PaintedDetail.high,
      ]) {
        final full = _time(() => _paint(spec, size, detail));
        final noPool = _time(() {
          Kit.debugSkipParticles = true;
          try {
            _paint(spec, size, detail);
          } finally {
            Kit.debugSkipParticles = false;
          }
        });
        final noMesh = _time(() {
          Renderer3D.debugSkipRender = true;
          try {
            _paint(spec, size, detail);
          } finally {
            Renderer3D.debugSkipRender = false;
          }
        });
        final mesh = full - noMesh; // time spent in Renderer3D.render
        final particles = full - noPool;
        final other = full - mesh - particles;

        out.writeln('${spec.code},${detail.name},'
            '${full.toStringAsFixed(2)},${mesh.toStringAsFixed(2)},'
            '${particles.toStringAsFixed(2)},${other.toStringAsFixed(2)}');
      }
    }
    // ignore: avoid_print
    print(out);
  }, skip: true);
}

void _paint(ProceduralSpec spec, Size size, PaintedDetail detail) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  spec.paint(canvas, size, 0.55, detail, 1);
  recorder.endRecording().dispose();
}

double _time(void Function() body) {
  for (var i = 0; i < 3; i++) {
    body();
  }
  const samples = 16;
  final times = <double>[];
  for (var i = 0; i < samples; i++) {
    final sw = Stopwatch()..start();
    body();
    sw.stop();
    times.add(sw.elapsedMicroseconds / 1000.0);
  }
  times.sort();
  return times[times.length ~/ 2]; // median: less sensitive to a GC pause
}
