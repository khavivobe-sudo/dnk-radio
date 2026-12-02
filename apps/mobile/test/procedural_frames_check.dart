import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rasterises each procedural gift and measures the frame, so "the scene drew
/// something" is a number rather than a hope.
///
/// For each gift and moment it reports:
///  * `lit`    — fraction of pixels above a dim threshold;
///  * `bright` — fraction above a mid threshold (the subject, not the sky);
///  * `distinct` — number of distinct quantised colours (a flat fill has ~1);
///  * `hash`   — a checksum, to detect two gifts that accidentally paint the
///               same frame or a scene that ignores `t`.
///
/// A scene that silently stops drawing (a NaN projection, a culled mesh, a mesh
/// whose normals all face away) still passes `returnsNormally`. This is the test
/// that catches it.
void main() {
  const size = Size(240, 520);

  test('every frame contains a subject, and frames differ over time', () async {
    final report = StringBuffer();
    final hashes = <String, List<int>>{};

    for (final spec in ProceduralGifts.all) {
      final frames = <int>[];
      for (final t in <double>[0.15, 0.40, 0.60, 0.85]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Offset.zero & size);
        spec.paint(canvas, size, t, PaintedDetail.high, 1);
        final picture = recorder.endRecording();
        final image = await picture.toImage(
          size.width.round(),
          size.height.round(),
        );
        picture.dispose();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        if (data == null) {
          fail('${spec.code} produced no pixel data at t=$t');
        }
        final stats = _stats(data, size);
        frames.add(stats.hash);

        report
          .writeln('${spec.code} t=${t.toStringAsFixed(2)} '
              'lit=${stats.lit.toStringAsFixed(3)} '
              'bright=${stats.bright.toStringAsFixed(3)} '
              'colours=${stats.distinct} hash=${stats.hash}');

        // A gift fills the screen by design; 2 % lit would be a tiny dot and
        // 0.4 % of bright pixels is one small highlight. Below this the scene
        // has effectively failed to draw its subject.
        expect(stats.lit, greaterThan(0.05),
            reason: '${spec.code} at t=$t is nearly empty (lit=${stats.lit})');
        expect(stats.bright, greaterThan(0.004),
            reason: '${spec.code} at t=$t has no bright subject');
        expect(stats.distinct, greaterThan(24),
            reason: '${spec.code} at t=$t is a flat fill '
                '(${stats.distinct} colours)');
      }
      // The four moments must not be identical: a scene that ignores `t` would
      // look frozen in the app.
      expect(frames.toSet().length, greaterThanOrEqualTo(2),
          reason: '${spec.code} paints the same frame at every moment');
      hashes[spec.code] = frames;
    }

    // No two gifts may be pixel-identical — that would mean a copy-paste scene.
    final seen = <int, String>{};
    for (final entry in hashes.entries) {
      for (final h in entry.value) {
        final other = seen[h];
        expect(other == null || other == entry.key, isTrue,
            reason: '${entry.key} is pixel-identical to $other');
      }
      for (final h in entry.value) {
        seen[h] = entry.key;
      }
    }

    File('test/goldens/procedural/report.txt')
        .writeAsStringSync(report.toString(), flush: true);
    // ignore: avoid_print
    print(report);
  });

  test('the low detail tier is cheaper but still draws a subject', () async {
    for (final spec in ProceduralGifts.all) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Offset.zero & size);
      spec.paint(canvas, size, 0.55, PaintedDetail.low, 1);
      final picture = recorder.endRecording();
      final image = await picture.toImage(
        size.width.round(),
        size.height.round(),
      );
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      final stats = _stats(data!, size);
      expect(stats.lit, greaterThan(0.03),
          reason: '${spec.code} low tier is nearly empty');
    }
  });
}

({double lit, double bright, int distinct, int hash}) _stats(
  ByteData data,
  Size size,
) {
  final bytes = data.buffer.asUint8List();
  var lit = 0;
  var bright = 0;
  final colours = <int>{};
  var hash = 17;
  final total = (size.width * size.height).round();
  for (var i = 0; i < total; i++) {
    final o = i * 4;
    final r = bytes[o], g = bytes[o + 1], b = bytes[o + 2], a = bytes[o + 3];
    final luma = (0.299 * r + 0.587 * g + 0.114 * b) * (a / 255.0);
    if (luma > 9) lit++;
    if (luma > 70) bright++;
    // Quantise to 5 bits per channel so anti-aliasing does not inflate the
    // distinct-colour count into meaninglessness.
    colours.add(((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3));
    if (i % 97 == 0) hash = (hash * 31 + (r + g * 3 + b * 7 + a * 11)) & 0x3fffffff;
  }
  return (
    lit: lit / total,
    bright: bright / total,
    distinct: colours.length,
    hash: hash,
  );
}
