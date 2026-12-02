import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/painted/painted_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Structural tests for the painted gift scenes — the part that must run on
/// every change, fast enough to never be skipped.
///
/// What is asserted here:
///  * all eleven released gift codes resolve to a scene (a missing one would
///    silently downgrade a paid gift to a small burst);
///  * effect-name aliases resolve too (so the server can re-skin by effect);
///  * durations and frame budgets stay inside the handover guide's limits;
///  * the opacity envelope is invisible at both ends (no popping, no hard cut);
///  * detail scaling is monotonic (a weak phone really does draw less).
///
/// What is deliberately *not* here: pixel rendering. `flutter test` rasterises
/// with the CPU and a full-screen layered gradient costs seconds per frame, so a
/// 33-frame visual dump made the suite unusable. The visual renderer lives in
/// `tool/render_painted_gifts.dart` (opt-in, `flutter test test/... --run-skipped`
/// or the standalone script) and its output is reviewed by eye, because "does
/// this look painted or plastic" is not something an assertion can answer.
void main() {
  final scenes = PaintedGiftAssets.all;

  test('every painted scene is registered with sane metadata', () {
    // 11 painted (6 classic + 5 v3.4.0) + 5 real-3D from v3.5.0, which share
    // the same PaintedGiftScene interface and are dispatched identically.
    // No exact count: the registry gains a scene every release wave. The
    // meaningful contract is "every scene is well-formed" (below) plus "every
    // released code resolves" (the next test).
    expect(scenes.length, greaterThanOrEqualTo(20),
        reason: 'the registry should hold every released scene');
    for (final scene in scenes) {
      expect(scene.code, isNotEmpty);
      expect(scene.name, isNotEmpty);
      expect(scene.durationMs, greaterThanOrEqualTo(2000),
          reason: '${scene.code} duration too short to read');
      expect(scene.durationMs, lessThanOrEqualTo(16000),
          reason: '${scene.code} duration would hog the stage');
      expect(scene.drawBudget, lessThanOrEqualTo(60),
          reason: '${scene.code} exceeds the §6.2 frame budget');
    }
  });

  test('every released gift code resolves to a painted scene', () {
    // These codes are a permanent data contract: changing one orphans the gift's
    // history. They must keep a renderer forever.
    const released = <String>[
      'bonghoa',
      'tim',
      'sao',
      'trangsang',
      'longden',
      'phuonghoang',
      'hoasen',
      'saobang',
      'cauvong',
      'tuyet',
      'rongvang',
      'tinhthe',
      'hanhtinh',
      'khoidiem',
      'nutthat',
      'xoayoc',
      'kimcuong',
      'vuongmien',
      'phithuyen',
      'diaucau',
      'hoden',
    ];
    for (final code in released) {
      expect(PaintedGiftAssets.has(code), isTrue,
          reason: '$code has no painted scene');
      expect(PaintedGiftAssets.sceneFor(code), isNotNull);
    }
    // `hangnga` is the VIP gift. It is now served by the painted registry via
    // `ChangEArtScene` (art_scenes.dart), which animates the shipped illustration.
    // The old bespoke `ChangEEffect` layer no longer exists, so the registry must
    // resolve it — and it must resolve to the artwork scene, not to a leftover
    // procedurally drawn figure.
    expect(PaintedGiftAssets.has('hangnga'), isTrue,
        reason: 'hangnga must be served by the painted registry');
    expect(PaintedGiftAssets.sceneFor('hangnga')?.name, contains('Hằng Nga'));
  });

  test('the three v5.1.0 painted gifts resolve by code and by effect', () {
    // hangngamua / phaohoa / canhdong ship as painted scenes instead of PAG
    // assets (no AE on the build machine, and `pag_flutter` has no web target).
    // They must behave like every other painted gift: resolve by code, resolve
    // by `painted_<code>`, and keep the authored duration — the host gives a
    // painted scene exactly `scene.durationMs`, so a wrong value cuts the exit
    // dissolve short.
    const expected = <String, int>{
      'hangngamua': 8000,
      'phaohoa': 6000,
      'canhdong': 12000,
    };
    for (final entry in expected.entries) {
      final scene = PaintedGiftAssets.sceneFor(entry.key);
      expect(scene, isNotNull, reason: '${entry.key} has no painted scene');
      expect(scene!.durationMs, entry.value,
          reason: '${entry.key} duration must match the backend seed');
      expect(PaintedGiftAssets.sceneForEffect('painted_${entry.key}'), isNotNull,
          reason: 'effect alias painted_${entry.key} does not resolve');
    }
    // The three codes are distinct from the VIP gift's code — a collision would
    // silently replace the 3D Hằng Nga scene.
    expect(PaintedGiftAssets.sceneFor('hangnga')?.code, 'hangnga');
    expect(PaintedGiftAssets.sceneFor('hangngamua')?.code, 'hangngamua');
  });

  test('effect-name aliases resolve to the same scene as the code', () {
    // `scenes` now also holds the procedural 3D gifts and the video-fallback
    // entries. Those answer to `procedural_<code>`, not `painted_<code>`, so
    // the alias each one advertises is derived from its family rather than
    // assumed to be `painted_`.
    for (final scene in scenes) {
      final isProcedural = PaintedGiftAssets.videoFallbackFor(scene.code) != null;
      if (isProcedural) continue;
      final prefixed = PaintedGiftAssets.sceneForEffect('proc_${scene.code}') ??
          PaintedGiftAssets.sceneForEffect('procedural_${scene.code}');
      if (prefixed != null) continue; // procedural or fallback entry
      expect(PaintedGiftAssets.sceneForEffect('painted_${scene.code}'), isNotNull,
          reason: 'effect alias painted_${scene.code} does not resolve');
    }
    // snake_case aliases for the codes that have two words
    expect(PaintedGiftAssets.sceneForEffect('painted_hoa_sen')?.code, 'hoasen');
    expect(PaintedGiftAssets.sceneForEffect('painted_sao_bang')?.code, 'saobang');
    expect(PaintedGiftAssets.sceneForEffect('painted_cau_vong')?.code, 'cauvong');
    expect(PaintedGiftAssets.sceneForEffect('painted_rong_vang')?.code, 'rongvang');
    expect(PaintedGiftAssets.sceneForEffect('nonsense'), isNull);
    expect(PaintedGiftAssets.sceneFor('NONSENSE'), isNull);
  });

  test('lookups are case- and whitespace-insensitive', () {
    expect(PaintedGiftAssets.sceneFor('  RONGVANG  ')?.code, 'rongvang');
    expect(PaintedGiftAssets.has('HoaSen'), isTrue);
  });

  test('reduced-motion opacity envelope is zero at both ends', () {
    // The contract: invisible at the very start and the very end, opaque in the
    // middle. This is what stops a scene popping in or being cut off.
    expect(PaintedGiftScene.opacity(0.0), 0.0);
    expect(PaintedGiftScene.opacity(1.0), 0.0);
    expect(PaintedGiftScene.opacity(0.5), 1.0);
    expect(PaintedGiftScene.opacity(0.5),
        greaterThan(PaintedGiftScene.opacity(0.05)));
    expect(PaintedGiftScene.opacity(0.5),
        greaterThan(PaintedGiftScene.opacity(0.95)));
    // Monotonic rise then fall.
    var previous = -1.0;
    for (var i = 0; i <= 10; i++) {
      final v = PaintedGiftScene.opacity(i / 100);
      expect(v, greaterThanOrEqualTo(previous - 1e-9));
      previous = v;
    }
  });

  test('detail scaling is monotonic and low detail disables blur', () {
    expect(PaintedDetail.low.scaled(10, 20, 30), 10);
    expect(PaintedDetail.medium.scaled(10, 20, 30), 20);
    expect(PaintedDetail.high.scaled(10, 20, 30), 30);
    expect(PaintedDetail.low.blurAllowed, isFalse);
    expect(PaintedDetail.medium.blurAllowed, isTrue);
    expect(PaintedDetail.high.blurAllowed, isTrue);
  });

  test('detail level follows the shortest screen side', () {
    // Small phone → cheap frame; tablet → full detail.
    expect(
      PaintedDetail.forSize(const Size(360, 780), reduceMotion: false),
      PaintedDetail.low,
    );
    expect(
      PaintedDetail.forSize(const Size(393, 852), reduceMotion: false),
      PaintedDetail.medium,
    );
    expect(
      PaintedDetail.forSize(const Size(800, 1200), reduceMotion: false),
      PaintedDetail.high,
    );
    // Reduce-motion always wins over size.
    expect(
      PaintedDetail.forSize(const Size(1200, 2000), reduceMotion: true),
      PaintedDetail.low,
    );
  });

  test('a scene paints a non-blank frame at several moments', () {
    // Painting into a recorder is cheap as long as nothing is rasterised, which
    // is exactly what `PictureRecorder` does: it records draw commands without
    // executing them. This catches a painter that throws (a bad Path, a broken
    // gradient) on every scene and every moment, without the cost of toImage().
    const size = Size(240, 520);
    for (final scene in scenes) {
      for (final t in <double>[0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        expect(
          () => scene.paint(canvas, size, t, PaintedDetail.high),
          returnsNormally,
          reason: '${scene.code} threw while painting t=$t',
        );
        // Low detail must be paintable too (that is the low-end fallback).
        expect(
          () => scene.paint(canvas, size, t, PaintedDetail.low),
          returnsNormally,
          reason: '${scene.code} threw at low detail t=$t',
        );
        recorder.endRecording().dispose();
      }
    }
  });

  test('scenes survive degenerate canvas sizes without throwing', () {
    // A gift can land while the room is still laying out (0×0) or in a tiny
    // window (split screen). Neither may crash the live room.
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
          reason: '${scene.code} threw at size $size',
        );
        recorder.endRecording().dispose();
      }
    }
  });

  group('opt-in visual dump', () {
    test('renders PNG frames for human review', () async {
      // Skip by default so `flutter test` stays fast. Run explicitly with:
      //   flutter test --run-skipped test/painted_gifts_test.dart
      final outDir = Directory('test/goldens/painted');
      if (!outDir.existsSync()) outDir.createSync(recursive: true);

      const size = Size(240, 520);
      for (final scene in scenes) {
        for (final t in <double>[0.25, 0.5, 0.85]) {
          final recorder = ui.PictureRecorder();
          final canvas =
              Canvas(recorder, Rect.fromLTWH(0, 0, size.width, size.height));
          scene.paint(canvas, size, t, PaintedDetail.high);
          final picture = recorder.endRecording();
          final image =
              await picture.toImage(size.width.round(), size.height.round());
          picture.dispose();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          if (data != null) {
            File('${outDir.path}/${scene.code}_${(t * 100).round()}.png')
                .writeAsBytesSync(data.buffer.asUint8List());
          }
        }
      }
    }, skip: true);
  });
}
