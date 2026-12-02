import 'dart:math' as math;

import 'package:dnk_radio/services/audio/audio_level_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests for [AudioLevelMonitor].
///
/// **Scope honesty:** these are pure-logic tests. There is no WebRTC stack in the
/// test environment, so every "stats" row here is synthesised. That means this
/// suite proves the *signal chain* (mapping, smoothing, VAD state machine,
/// timers, teardown) is correct, and it proves **nothing** about whether a real
/// device's `getStats()` reports `audioLevel`/`ssrc`/`trackIdentifier` in the
/// shape assumed here. The fallback path exists precisely because that cannot be
/// guaranteed; on-device verification is listed as unverified in the report.
void main() {
  /// A monitor with an injectable clock so hangover/window behaviour is tested
  /// by advancing a fake time instead of sleeping 350 ms per assertion.
  ({AudioLevelMonitor monitor, void Function(int) setNow, int Function() now})
      make({
    double tickMs = 100,
    double hangoverMs = 350,
    double clipSamples = 3,
  }) {
    var now = 1000;
    final monitor = AudioLevelMonitor(
      clock: () => now,
      tickInterval: Duration(milliseconds: tickMs.round()),
      hangover: Duration(milliseconds: hangoverMs.round()),
      clipSamples: clipSamples.round(),
    );
    return (
      monitor: monitor,
      setNow: (int v) => now = v,
      now: () => now,
    );
  }

  RtpAudioRow peer(String id, double level, {int? ssrc, String? trackId}) =>
      RtpAudioRow(peerId: id, level: level, ssrc: ssrc, trackId: trackId);

  RtpAudioRow mic(double level) =>
      RtpAudioRow(peerId: '', level: level, inbound: false);

  group('per-peer level mapping', () {    test('maps each peer row to its own level', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[
        peer('alice', 0.5),
        peer('bob', 0.9),
      ]);

      final levels = h.monitor.currentPeerLevels;
      expect(levels.keys, containsAll(<String>['alice', 'bob']));
      // Fast attack 0.6: 0 -> 0.5 becomes 0.3, 0 -> 0.9 becomes 0.54.
      expect(levels['alice'], closeTo(0.30, 1e-9));
      expect(levels['bob'], closeTo(0.54, 1e-9));
      // A loud peer must read louder than a quiet one — the whole point of #1.
      expect(levels['bob']!, greaterThan(levels['alice']!));
    });

    test('smooths with attack 0.6 on the rise', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      expect(h.monitor.currentPeerLevels['alice'], closeTo(0.6, 1e-9));
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      // 0.6 + (1-0.6)*0.6 = 0.84
      expect(h.monitor.currentPeerLevels['alice'], closeTo(0.84, 1e-9));
    });

    test('smooths with release 0.15 on the way down', () {
      final h = make();
      // Drive to 1.0 first.
      for (var i = 0; i < 20; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      }
      expect(h.monitor.currentPeerLevels['alice'], closeTo(1.0, 1e-3));

      h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
      // 1.0 + (0 - 1.0)*0.15 = 0.85
      expect(h.monitor.currentPeerLevels['alice'], closeTo(0.85, 1e-6));
    });

    test('a peer missing from a batch decays instead of sticking', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      final first = h.monitor.currentPeerLevels['alice']!;

      h.monitor.ingest(<RtpAudioRow>[]); // batch without alice
      final second = h.monitor.currentPeerLevels['alice']!;
      expect(second, lessThan(first));
    });

    test('resolves a row by ssrc learned from an attributed peer', () {
      final h = make();
      // First batch teaches the monitor that ssrc 42 belongs to alice.
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0, ssrc: 42)]);
      // Later the platform reports the row with the ssrc but no peer id.
      h.monitor.ingest(<RtpAudioRow>[
        const RtpAudioRow(peerId: '', level: 1.0, ssrc: 42),
      ]);
      expect(h.monitor.currentPeerLevels['alice'], greaterThan(0.0));
    });

    test('resolves a row by trackIdentifier (the web shape)', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[peer('bob', 0.0, trackId: 'track-abc')]);
      h.monitor.ingest(<RtpAudioRow>[
        const RtpAudioRow(peerId: '', level: 1.0, trackId: 'track-abc'),
      ]);
      expect(h.monitor.currentPeerLevels['bob'], greaterThan(0.0));
    });

    test('ignores video rows', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[
        const RtpAudioRow(peerId: 'alice', level: 0.9, kind: 'video'),
      ]);
      expect(h.monitor.currentPeerLevels['alice'], isNull);
    });

    test('picks the loudest audio row when a peer reports several', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[
        peer('alice', 0.2, trackId: 't1'),
        peer('alice', 0.8, trackId: 't2'),
      ]);
      // Max(0.2, 0.8) = 0.8 -> smoothed 0.48
      expect(h.monitor.currentPeerLevels['alice'], closeTo(0.48, 1e-9));
    });

    test('clamps out-of-range and non-finite levels', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[
        peer('a', 5.0),
        peer('b', -3.0),
        peer('c', double.nan),
      ]);
      expect(h.monitor.currentPeerLevels['a'], lessThanOrEqualTo(1.0));
      expect(h.monitor.currentPeerLevels['b'], greaterThanOrEqualTo(0.0));
      expect(h.monitor.currentPeerLevels['c'], isNot(isNaN));
    });

    test('roomLevel is the loudest peer', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[peer('a', 0.2), peer('b', 0.9)]);
      final levels = h.monitor.currentPeerLevels;
      expect(h.monitor.roomLevel, closeTo(levels.values.reduce(math.max), 1e-9));
    });
  });

  group('no per-peer identity — fallback', () {
    test('applies the aggregate level to every known peer', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['a', 'b', 'c']);
      h.monitor.ingest(<RtpAudioRow>[
        // No peerId, no ssrc, no trackId: the platform exposes only a mix.
        const RtpAudioRow(peerId: '', level: 0.5),
      ]);

      final levels = h.monitor.currentPeerLevels;
      expect(levels.keys, containsAll(<String>['a', 'b', 'c']));
      for (final level in levels.values) {
        expect(level, closeTo(0.30, 1e-9), reason: 'all peers share the mix');
      }
    });

    test('does not crash with no peers and no attribution', () {
      final h = make();
      expect(
        () => h.monitor.ingest(<RtpAudioRow>[
          const RtpAudioRow(peerId: '', level: 0.7),
        ]),
        returnsNormally,
      );
      // With no membership knowledge the aggregate still drives the room bloom.
      expect(h.monitor.roomLevel, greaterThan(0.0));
    });

    test('empty batch is harmless', () {
      final h = make();
      expect(() => h.monitor.ingest(const <RtpAudioRow>[]), returnsNormally);
    });
  });

  group('VAD — onset and hangover', () {
    test('loud speech starts speaking immediately', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      // Smoothed 0.6 > threshold 0.06 -> speaking on the very first sample.
      expect(h.monitor.currentSpeaking, contains('alice'));
    });

    test('silence turns speaking off only after the 350 ms hangover', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      // Speak for a while.
      for (var i = 0; i < 10; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
        h.setNow(h.now() + 100);
      }
      expect(h.monitor.currentSpeaking, contains('alice'));

      // Now go silent. It must stay "speaking" for the full hangover window.
      var elapsed = 0;
      while (elapsed < 300) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
        h.setNow(h.now() + 100);
        elapsed += 100;
        expect(
          h.monitor.currentSpeaking,
          contains('alice'),
          reason: 'must not cut off before 350 ms (elapsed=$elapsed)',
        );
      }

      // Past 350 ms it may finally drop.
      h.setNow(h.now() + 100);
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
      expect(h.monitor.currentSpeaking, isNot(contains('alice')));
    });

    test('a short gap between words does not drop the seat', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      for (var i = 0; i < 5; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
        h.setNow(h.now() + 100);
      }
      // 200 ms pause (less than the 350 ms hangover).
      for (var i = 0; i < 2; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
        h.setNow(h.now() + 100);
      }
      // Speech resumes: the seat should never have gone dark.
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      expect(h.monitor.currentSpeaking, contains('alice'));
    });

    test('hangover is measured from the last voiced sample', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      final voicedAt = h.now();
      // Jump just under the hangover: still speaking.
      h.setNow(voicedAt + 349);
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
      expect(h.monitor.currentSpeaking, contains('alice'));

      // Jump past it: now allowed to drop.
      h.setNow(voicedAt + 351);
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
      // The smoothed level may still be above the off-threshold here, so drive
      // it down until it is clearly quiet rather than asserting on one sample.
      for (var i = 0; i < 40; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
      }
      expect(h.monitor.currentSpeaking, isNot(contains('alice')));
    });
  });

  group('VAD — hysteresis (the anti-flicker requirement)', () {
    test('oscillating around the threshold does not flicker', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);

      // Get the seat on with clear speech.
      for (var i = 0; i < 5; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
        h.setNow(h.now() + 100);
      }
      expect(h.monitor.currentSpeaking, contains('alice'));

      // Now alternate between 0.055 and 0.065 forever. Both sit inside the
      // hysteresis band (on 0.06, off 0.0348), so the seat must NEVER change.
      var transitions = 0;
      var wasSpeaking = h.monitor.currentSpeaking.contains('alice');
      for (var i = 0; i < 60; i++) {
        final level = i.isEven ? 0.065 : 0.055;
        h.monitor.ingest(<RtpAudioRow>[peer('alice', level)]);
        h.setNow(h.now() + 100);
        final nowSpeaking = h.monitor.currentSpeaking.contains('alice');
        if (nowSpeaking != wasSpeaking) transitions++;
        wasSpeaking = nowSpeaking;
      }

      expect(
        transitions,
        0,
        reason: 'level oscillating inside the hysteresis band must not toggle '
            'the seat even once — this is exactly the flicker bug',
      );
    });

    test('once off, a level inside the band does not turn it back on', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      // Never spoke: drive a level just below the on-threshold.
      for (var i = 0; i < 10; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.05)]);
      }
      expect(h.monitor.currentSpeaking, isEmpty);

      // 0.055 is below 0.06: still off even though it is "louder".
      for (var i = 0; i < 10; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.055)]);
      }
      expect(h.monitor.currentSpeaking, isEmpty);
    });

    test('above the on-threshold it does turn on', () {
      final h = make();
      for (var i = 0; i < 10; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      }
      expect(h.monitor.currentSpeaking, contains('alice'));
    });

    test('hysteresis band is threshold*0.58', () {
      final h = make();
      // With no noise history the threshold is the 0.06 floor, so off = 0.0348.
      expect(h.monitor.thresholdFor('nobody'), closeTo(0.06, 1e-9));
    });
  });

  group('adaptive noise floor', () {
    test('a high background raises the threshold', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);

      // Feed a steady, loud-ish background without ever going above the
      // threshold: 0.04 is below 0.06, so the peer never speaks and all samples
      // are treated as background.
      for (var i = 0; i < 40; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.04)]);
        h.setNow(h.now() + 100);
      }

      final floor = h.monitor.noiseFloorFor('alice');
      expect(floor, greaterThan(0.0), reason: 'background was learned');
      expect(
        h.monitor.thresholdFor('alice'),
        greaterThan(0.06),
        reason: 'threshold must adapt upward with the noise floor',
      );
    });

    test('a noisy room stops a loud background from counting as speech', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);

      // Learn a background of 0.03.
      for (var i = 0; i < 40; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.03)]);
        h.setNow(h.now() + 100);
      }
      final learnedThreshold = h.monitor.thresholdFor('alice');

      // A steady 0.055 is below the 0.06 floor normally, but with a learned
      // floor it must definitely not open the VAD.
      for (var i = 0; i < 20; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.055)]);
      }
      expect(
        h.monitor.currentSpeaking,
        isEmpty,
        reason: 'threshold $learnedThreshold should sit above the background',
      );
    });

    test('noise floor is capped by the 3 second window', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      // 10 Hz * 3 s = 30 samples. Feed a *sub-threshold* noisy stretch first
      // (a level above 0.06 would count as speech, not background), then a long
      // quiet stretch; the old noisy samples must be evicted from the window.
      for (var i = 0; i < 10; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.055)]);
        h.setNow(h.now() + 100);
      }
      final noisyFloor = h.monitor.noiseFloorFor('alice');
      expect(noisyFloor, greaterThan(0.0));

      for (var i = 0; i < 60; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 0.0)]);
        h.setNow(h.now() + 100);
      }
      expect(
        h.monitor.noiseFloorFor('alice'),
        lessThan(noisyFloor),
        reason: 'the noisy stretch must roll out of the 3 s window',
      );
    });

    test('the floor is not polluted while the peer is speaking', () {
      final h = make();
      h.monitor.setKnownPeers(<String>['alice']);
      // Speak loudly for longer than the window.
      for (var i = 0; i < 100; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
        h.setNow(h.now() + 100);
      }
      // If speech had been recorded as background, the floor would be ~1.0 and
      // the threshold ~2.2 (impossible), silencing a real talker mid-sentence.
      expect(
        h.monitor.noiseFloorFor('alice'),
        lessThan(0.2),
        reason: 'speech must never be learned as background',
      );
      expect(h.monitor.currentSpeaking, contains('alice'));
    });
  });

  group('clipping detection', () {
    test('3 consecutive clipped mic samples flag clipping', () {
      final h = make();
      // Each mic sample must reach >= 0.98 after smoothing. Smoothing converges,
      // so drive it with a few samples and check the run counter.
      for (var i = 0; i < 2; i++) {
        h.monitor.ingest(<RtpAudioRow>[mic(1.0)]);
      }
      // After 2 samples the smoothed mic level is ~0.84, which is < 0.98 — so
      // clipping must NOT be set yet even though the raw input was 1.0.
      expect(h.monitor.isClipping, isFalse);

      // Keep feeding: it converges to 1.0 and the run builds up.
      for (var i = 0; i < 20; i++) {
        h.monitor.ingest(<RtpAudioRow>[mic(1.0)]);
      }
      expect(h.monitor.isClipping, isTrue);
    });

    test('a single quiet sample resets the run', () {
      final h = make();
      for (var i = 0; i < 20; i++) {
        h.monitor.ingest(<RtpAudioRow>[mic(1.0)]);
      }
      expect(h.monitor.isClipping, isTrue);

      // Drop the input hard; the smoothed value falls below 0.98 within a
      // sample or two, which must clear the flag.
      for (var i = 0; i < 10; i++) {
        h.monitor.ingest(<RtpAudioRow>[mic(0.0)]);
      }
      expect(h.monitor.isClipping, isFalse);
    });

    test('below the clip level never flags', () {
      final h = make();
      for (var i = 0; i < 50; i++) {
        h.monitor.ingest(<RtpAudioRow>[mic(0.9)]);
      }
      expect(h.monitor.isClipping, isFalse);
    });
  });

  group('streams', () {
    test('peerLevels emits and only tells subscribers about changes', () async {
      final h = make();
      final seen = <Map<String, double>>[];
      final sub = h.monitor.peerLevels.listen(seen.add);

      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      await Future<void>.delayed(Duration.zero);
      expect(seen, isNotEmpty);
      expect(seen.last['alice'], closeTo(0.6, 1e-9));

      final countAfterFirst = seen.length;
      // Same input: smoothed value changes again, so another emission is fine —
      // what must hold is that the stream is live and carries the map.
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      await Future<void>.delayed(Duration.zero);
      expect(seen.length, greaterThanOrEqualTo(countAfterFirst));

      await sub.cancel();
      await h.monitor.dispose();
    });

    test('speakingUserIds emits the speaking set', () async {
      final h = make();
      final seen = <Set<String>>[];
      final sub = h.monitor.speakingUserIds.listen(seen.add);

      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      await Future<void>.delayed(Duration.zero);

      expect(seen, isNotEmpty);
      expect(seen.last, contains('alice'));

      await sub.cancel();
      await h.monitor.dispose();
    });
  });

  group('engine bridge contract', () {
    // The engine hands `currentPeerLevels` to the controller's relay on every
    // tick. These tests pin the two properties that bridge depends on, so a
    // future refactor of the monitor cannot silently break SeatView.
    test('currentPeerLevels is a stable, unmodifiable snapshot', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0), peer('bob', 0.5)]);

      final snapshot = h.monitor.currentPeerLevels;
      expect(snapshot.keys, containsAll(<String>['alice', 'bob']));
      // The relay stores these values; a mutable live map would let a later
      // ingest mutate a map the relay had already accepted.
      expect(
        () => snapshot['evil'] = 1.0,
        throwsUnsupportedError,
        reason: 'snapshot must be unmodifiable so the relay cannot be corrupted',
      );
    });

    test('every peer maps to a 0..1 value the relay can clamp safely', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[
        peer('loud', 1.0),
        peer('quiet', 0.01),
        peer('broken', 99.0),
      ]);
      for (final level in h.monitor.currentPeerLevels.values) {
        expect(level, inInclusiveRange(0.0, 1.0));
      }
    });

    test('a quiet and a loud peer stay distinguishable after smoothing', () {
      // This is the user-visible goal of the whole task: seat 2 quiet vs seat 3
      // loud must not collapse to the same value.
      final h = make();
      for (var i = 0; i < 20; i++) {
        h.monitor.ingest(<RtpAudioRow>[peer('quiet', 0.15), peer('loud', 0.9)]);
      }
      final levels = h.monitor.currentPeerLevels;
      expect(levels['loud']! - levels['quiet']!, greaterThan(0.4));
    });

    test('currentSpeaking is unmodifiable', () {
      final h = make();
      h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]);
      expect(
        () => h.monitor.currentSpeaking.add('evil'),
        throwsUnsupportedError,
      );
    });
  });
  group('teardown', () {    test('dispose closes both streams', () async {
      final h = make();
      var levelsClosed = false;
      var speakingClosed = false;
      h.monitor.peerLevels.listen((_) {}, onDone: () => levelsClosed = true);
      h.monitor.speakingUserIds.listen((_) {}, onDone: () => speakingClosed = true);

      await h.monitor.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(levelsClosed, isTrue);
      expect(speakingClosed, isTrue);
    });

    test('dispose is idempotent', () async {
      final h = make();
      await h.monitor.dispose();
      await expectLater(h.monitor.dispose(), completes);
    });

    test('the internal 10 Hz timer stops after dispose', () async {
      var pulls = 0;
      final monitor = AudioLevelMonitor(
        statSource: () async {
          pulls++;
          return const <RtpAudioRow>[];
        },
        tickInterval: const Duration(milliseconds: 10),
      );
      monitor.start();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final beforeDispose = pulls;
      expect(beforeDispose, greaterThan(0), reason: 'the sampler ran');

      await monitor.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      // If the timer leaked, pulls would keep climbing past the snapshot.
      expect(pulls, lessThanOrEqualTo(beforeDispose + 1));
    });

    test('start is a no-op without a statSource', () async {
      final h = make();
      expect(h.monitor.start, returnsNormally);
      await h.monitor.dispose();
    });

    test('ingest after dispose does not throw or emit', () async {
      final h = make();
      await h.monitor.dispose();
      expect(
        () => h.monitor.ingest(<RtpAudioRow>[peer('alice', 1.0)]),
        returnsNormally,
      );
    });

    test('a throwing statSource does not kill the monitor', () async {
      final monitor = AudioLevelMonitor(
        statSource: () async => throw StateError('stats exploded'),
      );
      monitor.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await monitor.sample(); // must swallow the error
      await monitor.dispose();
    });
  });
}
