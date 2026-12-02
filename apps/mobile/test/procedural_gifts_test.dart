import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/painted/painted_registry.dart';
import 'package:dnk_radio/features/gift/procedural/particle_pool.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_registry.dart';
import 'package:dnk_radio/features/gift/procedural/procedural_types.dart';
import 'package:dnk_radio/features/gift/procedural/scenes_a.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Structural tests for the ten procedural 3D gifts.
///
/// These run on every change and are deliberately fast: they record draw
/// commands into a `PictureRecorder` (no rasterisation) and assert the
/// contracts that, when broken, actually hurt a user:
///
///  * every gift resolves from the registry under its own code and effect alias;
///  * every gift paints at every moment of its timeline, at every detail tier,
///    without throwing — including on a degenerate canvas;
///  * the particle pool never exceeds its cap and its cache is reused;
///  * combo escalation is bounded and monotonic.
///
/// What is *not* here: pixels. "Does this look expensive" is a human question;
/// `painted_gifts_test.dart` documents why the CPU rasteriser cannot answer it
/// in CI.
void main() {
  const size = Size(390, 844);

  group('registry', () {
    test('exactly ten procedural gifts, all well-formed', () {
      expect(ProceduralGifts.all.length, 10);
      final codes = <String>{};
      for (final spec in ProceduralGifts.all) {
        expect(spec.code, isNotEmpty);
        expect(codes.add(spec.code), isTrue, reason: 'duplicate code ${spec.code}');
        expect(spec.name, isNotEmpty);
        expect(spec.durationMs, greaterThanOrEqualTo(2000));
        expect(spec.durationMs, lessThanOrEqualTo(16000));
        expect(spec.drawBudget, lessThanOrEqualTo(60));
      }
    });

    test('every procedural code resolves through the shared registry', () {
      for (final spec in ProceduralGifts.all) {
        expect(PaintedGiftAssets.has(spec.code), isTrue,
            reason: '${spec.code} missing from PaintedGiftAssets');
        expect(PaintedGiftAssets.sceneFor(spec.code), isNotNull);
        expect(PaintedGiftAssets.sceneForEffect('procedural_${spec.code}')?.code,
            spec.code);
      }
    });

    test('snake_case effect aliases resolve to the right gift', () {
      final expected = <String, String>{
        'procedural_rong_vang': 'rongvang_proc',
        'procedural_kim_cuong': 'kimcuong_proc',
        'procedural_vuong_mien': 'vuongmien_proc',
        'procedural_bong_hong': 'bonghong_proc',
        'procedural_phi_thuyen': 'phithuyen_proc',
        'procedural_gau_bong': 'gau_proc',
        'procedural_phao_hoa': 'phoahoa_proc',
        'procedural_sung_laser': 'sunglaser_proc',
        'procedural_long_chim': 'longchim_proc',
        'procedural_bao_tuyet': 'baotuyet_proc',
      };
      expected.forEach((alias, code) {
        expect(PaintedGiftAssets.sceneForEffect(alias)?.code, code,
            reason: '$alias should resolve to $code');
      });
    });

    test('every pre-rendered catalogue gift has a procedural fallback', () {
      const videoGifts = <String>[
        'aurora',
        'crystal',
        'ember',
        'halo',
        'solar',
        'void',
      ];
      for (final code in videoGifts) {
        final fallback = PaintedGiftAssets.videoFallbackFor(code);
        expect(fallback, isNotNull, reason: '$code has no video fallback');
        expect(fallback!.code, isNotEmpty);
      }
      expect(PaintedGiftAssets.videoFallbackFor('nonsense'), isNull);
    });

    test('a video gift still resolves to its own code, not to the fallback', () {
      // The fallback is reached only when the clip is unavailable; the code
      // itself must not be hijacked by a procedural scene.
      expect(PaintedGiftAssets.sceneFor('aurora'), isNull);
      expect(PaintedGiftAssets.has('aurora'), isFalse);
    });

    test('procedural codes do not collide with any released gift code', () {
      const released = <String>{
        'bonghoa', 'tim', 'sao', 'trangsang', 'longden', 'phuonghoang',
        'hoasen', 'saobang', 'cauvong', 'tuyet', 'rongvang', 'tinhthe',
        'hanhtinh', 'khoidiem', 'nutthat', 'xoayoc', 'kimcuong', 'vuongmien',
        'phithuyen', 'diaucau', 'hoden', 'hangnga', 'anhdau', 'buomvuon',
        'dentroi', 'muavu', 'bienthung', 'thanhlau', 'phuongbay', 'tinhtoi',
      };
      for (final spec in ProceduralGifts.all) {
        expect(released.contains(spec.code), isFalse,
            reason: '${spec.code} would override a released gift');
      }
    });
  });

  group('combo escalation', () {
    test('withCombo grows monotonically and is capped', () {
      final base = const ProceduralGiftScene(GoldenDragonSpec());
      final scene = ProceduralGiftScene(ProceduralGifts.all.first);
      expect(identical(base.withCombo(1), base), isTrue,
          reason: 'a no-op escalation must not allocate');
      final two = scene.withCombo(2);
      final ten = scene.withCombo(10);
      expect(two.comboCount, 2);
      expect(ten.comboCount, 10);
      expect(identical(ten.withCombo(5), ten), isTrue,
          reason: 'a lower count must not downgrade a running combo');
      expect(Combo.energy(1), 1.0);
      expect(Combo.energy(10), greaterThan(Combo.energy(2)));
      expect(Combo.energy(1000), lessThanOrEqualTo(3.2));
      expect(Combo.particles(1000), lessThanOrEqualTo(1.8));
      expect(Combo.excess(1), 0.0);
      expect(Combo.excess(100), 1.0);
    });
  });

  group('particle pool', () {
    test('respects the hard cap', () {
      final pool = ParticlePool.of(
        code: 'cap-test',
        motion: ParticleMotion.rise,
        count: ParticlePool.maxParticles * 4,
      );
      expect(pool.length, ParticlePool.maxParticles);
    });

    test('is cached: the same request returns the same arrays', () {
      final a = ParticlePool.of(
        code: 'cache-test', motion: ParticleMotion.fall, count: 40);
      final b = ParticlePool.of(
        code: 'cache-test', motion: ParticleMotion.fall, count: 40);
      expect(identical(a, b), isTrue);
      // A different motion is a different field.
      final c = ParticlePool.of(
        code: 'cache-test', motion: ParticleMotion.orbit, count: 40);
      expect(identical(a, c), isFalse);
    });

    test('positions stay near the frame across the whole timeline', () {
      for (final motion in ParticleMotion.values) {
        final pool = ParticlePool.of(
            code: 'bounds-${motion.name}', motion: motion, count: 200);
        for (var i = 0; i < pool.length; i++) {
          for (var k = 0; k <= 20; k++) {
            final t = k / 20;
            final x = pool.xAt(i, t);
            final y = pool.yAt(i, t);
            expect(x.isFinite && y.isFinite, isTrue,
                reason: '${motion.name} produced a non-finite point');
            expect(x, inInclusiveRange(-0.25, 1.25));
            expect(y, inInclusiveRange(-0.25, 1.25));
            expect(pool.alphaAt(i, t), inInclusiveRange(0.0, 1.0));
            expect(pool.hueAt(i), inInclusiveRange(0.0, 1.0));
          }
        }
      }
    });

    test('positions are deterministic for a given (code, t)', () {
      final pool = ParticlePool.of(
          code: 'determinism', motion: ParticleMotion.rise, count: 50);
      final first = <double>[for (var i = 0; i < 50; i++) pool.xAt(i, 0.37)];
      final again = ParticlePool.of(
          code: 'determinism', motion: ParticleMotion.rise, count: 50);
      for (var i = 0; i < 50; i++) {
        expect(again.xAt(i, 0.37), first[i]);
      }
    });
  });

  group('every gift paints', () {
    test('at every beat, every detail tier, several combos', () {
      for (final spec in ProceduralGifts.all) {
        for (final t in <double>[0.0, 0.03, 0.12, 0.3, 0.5, 0.75, 0.9, 1.0]) {
          for (final detail in PaintedDetail.values) {
            for (final combo in <int>[1, 3, 12]) {
              final recorder = ui.PictureRecorder();
              final canvas = Canvas(recorder);
              expect(
                () => spec.paint(canvas, size, t, detail, combo),
                returnsNormally,
                reason: '${spec.code} threw at t=$t, $detail, combo=$combo',
              );
              recorder.endRecording().dispose();
            }
          }
        }
      }
    });

    test('survives degenerate and extreme canvas sizes', () {
      for (final spec in ProceduralGifts.all) {
        for (final s in const <Size>[
          Size.zero,
          Size(1, 1),
          Size(20, 900),
          Size(900, 20),
          Size(2400, 1080),
        ]) {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          expect(
            () => spec.paint(canvas, s, 0.5, PaintedDetail.high, 1),
            returnsNormally,
            reason: '${spec.code} threw at $s',
          );
          recorder.endRecording().dispose();
        }
      }
    });

    test('is invisible at both ends of the timeline', () {
      for (final spec in ProceduralGifts.all) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        // Nothing to observe without rasterising, but the call must be a no-op
        // rather than throwing on the zero opacity branch.
        expect(() => spec.paint(canvas, size, 0.0, PaintedDetail.high, 1),
            returnsNormally);
        expect(() => spec.paint(canvas, size, 1.0, PaintedDetail.high, 1),
            returnsNormally);
        recorder.endRecording().dispose();
      }
    });
  });

  test('beat envelope is continuous and bounded', () {
    for (var i = 0; i <= 100; i++) {
      final t = i / 100;
      // `enter` uses `easeOutBack`, whose whole point is a small overshoot: the
      // subject arrives, passes its resting size and settles back. Capping it at
      // exactly 1.0 would forbid the motion that makes the entrance read as a
      // landing. Bound it at the curve's own maximum plus a safety margin.
      expect(Beat.enter(t), inInclusiveRange(0.0, 1.1));
      expect(Beat.perform(t), inInclusiveRange(0.0, 1.0));
      expect(Beat.leave(t), inInclusiveRange(0.0, 1.0));
      expect(Beat.alpha(t), inInclusiveRange(0.0, 1.0));
    }
    expect(Beat.alpha(0), 0.0);
    expect(Beat.alpha(1), 0.0);
    expect(Beat.alpha(0.5), 1.0);
  });
}
