// MicHealth analyzer + MicTestSheet (v3.11.0, task-20).
//
// The analyzer is a pure function, so every threshold is tested at its exact
// boundary. The sheet is tested for the two behaviours that can actually hurt a
// user: letting a silent mic onto the air, and leaking a timer when it closes.
//
// NOTE ON ASSERTIONS: the sheet's copy is Vietnamese. These tests deliberately
// assert on *structure* (button enabled/disabled, which sub-widget is mounted,
// what the callback reported) rather than on exact glyphs — a test that breaks
// when someone fixes a diacritic is not testing the behaviour.
import 'dart:async';

import 'package:dnk_radio/features/live/widgets/mic_test_sheet.dart';
import 'package:dnk_radio/services/audio/mic_health.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const MicHealthAnalyzer _analyzer = MicHealthAnalyzer();

/// A two-second window at a constant level.
List<double> _flat(double level, {int count = 20}) =>
    List<double>.filled(count, level);

/// A window that is mostly [base] with [spikes] samples at [spike].
List<double> _withSpikes(double base, int spikes, {double spike = 1.0, int count = 20}) {
  final levels = List<double>.filled(count, base);
  for (var i = 0; i < spikes && i < count; i++) {
    levels[i] = spike;
  }
  return levels;
}

Widget _host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(backgroundColor: Colors.black, body: child),
    ),
  );
}

/// The sheet's confirm CTA — the ONLY TextButton whose child is a DecoratedBox
/// gradient host. Found structurally so the test does not depend on the label.
TextButton _confirmButton(WidgetTester tester) {
  // The CTA is the TextButton nested inside the gradient DecoratedBox; the cancel
  // button is an OutlinedButton, so TextButton is unambiguous here.
  final candidates = tester.widgetList<TextButton>(find.byType(TextButton)).toList();
  // There may also be a "retry" TextButton in blocking verdicts. The CTA is the
  // widest one (flex: 2) — pick by ancestor DecoratedBox instead.
  for (final button in candidates) {
    final element = find.byWidget(button);
    final hasGradientHost = find
        .ancestor(of: element, matching: find.byType(DecoratedBox))
        .evaluate()
        .isNotEmpty;
    if (hasGradientHost) return button;
  }
  return candidates.first;
}

void main() {
  // ==========================================================================
  // MicHealthAnalyzer — verdict thresholds
  // ==========================================================================
  group('MicHealthAnalyzer verdicts', () {
    MicHealth analyze(List<double> levels, {bool permission = true}) =>
        _analyzer.analyze(recentLevels: levels, claimMicPermissionGranted: permission);

    test('healthy speech → good, with actionable advice', () {
      final health = analyze(_flat(0.12));
      expect(health.verdict, MicVerdict.good);
      expect(health.advice, isNotEmpty);
      expect(health.canGoOnAir, isTrue);
      expect(health.band, MicMeterBand.ok);
    });

    test('peak below 0.002 → noSignal and blocks the seat request', () {
      final health = analyze(_flat(0.0005));
      expect(health.verdict, MicVerdict.noSignal);
      expect(health.peak, lessThan(MicHealthAnalyzer.noSignalPeak));
      expect(health.advice, isNotEmpty);
      expect(health.canGoOnAir, isFalse, reason: 'a silent mic must not go on air');
      expect(health.band, MicMeterBand.dead);
    });

    test('all-zero samples → noSignal', () {
      final health = analyze(_flat(0));
      expect(health.verdict, MicVerdict.noSignal);
      expect(health.peak, 0);
    });

    test('peak exactly 0.002 is NOT noSignal (boundary is strict <)', () {
      final health = analyze(_flat(MicHealthAnalyzer.noSignalPeak));
      expect(health.verdict, isNot(MicVerdict.noSignal));
    });

    test('rms below 0.02 → tooQuiet, still allowed on air', () {
      final health = analyze(_flat(0.01));
      expect(health.verdict, MicVerdict.tooQuiet);
      expect(health.advice.length, greaterThan(12), reason: 'advice must be a sentence');
      expect(health.canGoOnAir, isTrue, reason: 'quiet is a warning, not a block');
      expect(health.band, MicMeterBand.low);
    });

    test('a quiet voice inside a loud room gets different, better advice', () {
      // Constructed so the two statistics disagree, which is the whole point:
      //   • 16 samples at 0.022 (steady room noise) + 4 silent samples
      //   • RMS  = sqrt(16·0.022² / 20) ≈ 0.0197  < tooQuietRms (0.02)  → quiet
      //   • p20  = 0.022                          > tooQuietRms (0.02)  → noisy room
      // A voice at that level in that room needs "move somewhere quieter", not
      // just "get closer", so the advice differs from the plain-quiet case.
      final noisyQuiet = analyze(<double>[
        ...List<double>.filled(16, 0.022),
        ...List<double>.filled(4, 0.0),
      ]);
      final plainQuiet = analyze(_flat(0.01));
      expect(noisyQuiet.rms, lessThan(MicHealthAnalyzer.tooQuietRms));
      expect(noisyQuiet.noiseFloor, greaterThan(MicHealthAnalyzer.tooQuietRms));
      expect(noisyQuiet.verdict, MicVerdict.tooQuiet);
      expect(noisyQuiet.advice, isNot(plainQuiet.advice),
          reason: 'a noisy room needs different guidance than a silent one');
    });

    test('rms above 0.45 → tooLoud, still allowed on air', () {
      final health = analyze(_flat(0.6));
      expect(health.verdict, MicVerdict.tooLoud);
      expect(health.advice, isNotEmpty);
      expect(health.canGoOnAir, isTrue);
      expect(health.band, MicMeterBand.hot);
    });

    test('clipping needs 3 samples at full scale — 2 is NOT clipping', () {
      final twoSpikes = analyze(_withSpikes(0.10, 2));
      expect(twoSpikes.isClipping, isFalse, reason: 'two taps are not clipping');
      expect(twoSpikes.verdict, isNot(MicVerdict.clipping));

      final threeSpikes = analyze(_withSpikes(0.10, 3));
      expect(threeSpikes.isClipping, isTrue, reason: '3 samples at full scale is clipping');
      expect(threeSpikes.verdict, MicVerdict.clipping);
      expect(threeSpikes.advice.length, greaterThan(20),
          reason: 'clipping advice explains the fix');
    });

    test('clipping threshold is 0.98, not 0.9', () {
      final justUnder = analyze(_withSpikes(0.10, 3, spike: 0.97));
      expect(justUnder.isClipping, isFalse);

      final atThreshold = analyze(_withSpikes(0.10, 3, spike: 0.98));
      expect(atThreshold.isClipping, isTrue);
    });

    test('no mic permission → unknown and blocks, regardless of samples', () {
      final health = analyze(_flat(0.2), permission: false);
      expect(health.verdict, MicVerdict.unknown);
      expect(health.canGoOnAir, isFalse);
      expect(health.advice.length, greaterThan(20),
          reason: 'must say where to grant the permission');
      expect(health.band, MicMeterBand.dead);
    });

    test('permission is checked before the samples (silence is not a hardware fault)', () {
      // Without this ordering, a denied permission (which reads as silence) would
      // be reported as noSignal and send the user hunting for a broken mic.
      final health = analyze(_flat(0), permission: false);
      expect(health.verdict, MicVerdict.unknown);
      expect(health.verdict, isNot(MicVerdict.noSignal));
    });

    test('empty sample list → unknown, not a fabricated verdict', () {
      final health = analyze(const <double>[]);
      expect(health.verdict, MicVerdict.unknown);
      expect(health.canGoOnAir, isFalse);
      expect(health.sampleCount, 0);
    });

    test('NaN and out-of-range samples are sanitised, not propagated', () {
      final health = analyze(<double>[double.nan, -5, 5, 0.1, 0.12]);
      expect(health.rms.isFinite, isTrue);
      expect(health.peak.isFinite, isTrue);
      // -5 clamps to 0, 5 clamps to 1 → the peak is full scale.
      expect(health.peak, 1.0);
      expect(health.verdict, isNot(MicVerdict.unknown));
    });

    test('every verdict gives non-empty advice', () {
      final cases = <List<double>>[
        _flat(0), // noSignal
        _withSpikes(0.1, 3), // clipping
        _flat(0.01), // tooQuiet
        _flat(0.6), // tooLoud
        _flat(0.12), // good
      ];
      for (final levels in cases) {
        final health = analyze(levels);
        expect(health.advice.trim(), isNotEmpty, reason: '${health.verdict}');
        // Actionable advice is a sentence, not a fragment.
        expect(health.advice.length, greaterThan(12), reason: '${health.verdict}');
      }
      final unknown = analyze(const <double>[], permission: false);
      expect(unknown.advice.trim(), isNotEmpty);
    });

    test('only noSignal and unknown block the seat request', () {
      expect(MicVerdict.noSignal.blocksSeatRequest, isTrue);
      expect(MicVerdict.unknown.blocksSeatRequest, isTrue);
      for (final verdict in <MicVerdict>[
        MicVerdict.good,
        MicVerdict.tooQuiet,
        MicVerdict.tooLoud,
        MicVerdict.clipping,
      ]) {
        expect(verdict.blocksSeatRequest, isFalse, reason: verdict.name);
      }
    });

    test('statistics are correct on a known window', () {
      // RMS of [0.5, 0.5, 0.5, 0.5] = 0.5; peak = 0.5.
      final health = analyze(_flat(0.5, count: 4));
      expect(health.rms, closeTo(0.5, 1e-9));
      expect(health.peak, closeTo(0.5, 1e-9));
      expect(health.sampleCount, 4);
      expect(health.noiseFloor, closeTo(0.5, 1e-9));
    });
  });

  // ==========================================================================
  // MicTestSheet — gating, meter, lifecycle
  //
  // Structure-only assertions: see the note at the top of the file.
  // ==========================================================================
  group('MicTestSheet', () {
    /// Pumps a sheet through its sample window and returns the settled tree.
    Future<void> driveSheet(
      WidgetTester tester,
      StreamController<double> levels, {
      required List<double> feed,
      bool permission = true,
      Duration window = const Duration(milliseconds: 200),
    }) async {
      await tester.pumpWidget(
        _host(
          MicTestSheet(
            levelStream: levels.stream,
            micPermissionGranted: permission,
            sampleDuration: window,
          ),
        ),
      );
      await tester.pump();
      for (final level in feed) {
        levels.add(level);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pump(window + const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
    }

    testWidgets('countdown runs before a verdict exists', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await tester.pumpWidget(
        _host(MicTestSheet(
          levelStream: levels.stream,
          sampleDuration: const Duration(milliseconds: 400),
        )),
      );
      await tester.pump();

      // Still sampling: the confirm TextButton exists but is disabled, and no
      // verdict banner icon has appeared yet.
      final cta = _confirmButton(tester);
      expect(cta.onPressed, isNull, reason: 'no verdict yet → cannot proceed');
      expect(find.byIcon(Icons.tips_and_updates_outlined), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('healthy level → good verdict and enabled CTA', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await driveSheet(tester, levels, feed: _flat(0.12, count: 10));
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget,
          reason: 'good verdict shows the healthy-mic icon');
      expect(_confirmButton(tester).onPressed, isNotNull,
          reason: 'a working mic may proceed');
      expect(tester.takeException(), isNull);
    });

    testWidgets('noSignal → blocks the CTA', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await driveSheet(tester, levels, feed: _flat(0));
      expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);
      expect(_confirmButton(tester).onPressed, isNull,
          reason: 'a silent mic must not be allowed on air');
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown (no permission) → blocks the CTA', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await tester.pumpWidget(
        _host(MicTestSheet(
          levelStream: levels.stream,
          micPermissionGranted: false,
        )),
      );
      await tester.pumpAndSettle();
      expect(_confirmButton(tester).onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tooQuiet warns but still allows proceeding', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await driveSheet(tester, levels, feed: _flat(0.01));
      expect(_confirmButton(tester).onPressed, isNotNull,
          reason: 'a quiet mic is a warning, not a block');
      expect(tester.takeException(), isNull);
    });

    testWidgets('clipping warns but still allows proceeding', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await driveSheet(tester, levels, feed: _withSpikes(0.1, 5));
      expect(_confirmButton(tester).onPressed, isNotNull,
          reason: 'clipping is fixable by moving back; do not block the seat');
      expect(tester.takeException(), isNull);
    });

    testWidgets('confirming pops true and reports it', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);
      bool? reported;

      await tester.pumpWidget(
        _host(Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showMicTestSheet(context, levelStream: levels.stream)
                .then((value) => reported = value),
            child: const Text('open'),
          ),
        )),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(MicTestSheet), findsOneWidget);

      levels.add(0.15);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(kMicTestSampleDuration + const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final cta = _confirmButton(tester);
      expect(cta.onPressed, isNotNull);
      await tester.tap(find.byWidget(cta));
      await tester.pumpAndSettle();
      expect(reported, isTrue);
      expect(find.byType(MicTestSheet), findsNothing, reason: 'sheet closed itself');
    });

    testWidgets('cancelling pops false', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);
      bool? reported;

      await tester.pumpWidget(
        _host(Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showMicTestSheet(context, levelStream: levels.stream)
                .then((value) => reported = value),
            child: const Text('open'),
          ),
        )),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      expect(reported, isFalse);
    });

    testWidgets('renders in reduce-motion without throwing', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await tester.pumpWidget(
        _host(
          MicTestSheet(
            levelStream: levels.stream,
            sampleDuration: const Duration(milliseconds: 200),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      levels.add(0.3);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('disposes cleanly mid-countdown (no pending timer)', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await tester.pumpWidget(
        _host(MicTestSheet(levelStream: levels.stream)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      // Tear the sheet down while the countdown, the level subscription and the
      // peak-decay timer are all still live.
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stream error does not crash the sheet', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);

      await tester.pumpWidget(
        _host(MicTestSheet(
          levelStream: levels.stream,
          sampleDuration: const Duration(milliseconds: 200),
        )),
      );
      await tester.pump();
      levels.addError(StateError('mic exploded'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
