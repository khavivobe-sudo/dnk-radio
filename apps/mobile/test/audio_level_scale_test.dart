import 'package:dnk_radio/services/audio/audio_level_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests for the platform-scale detection.
///
/// ## Why this matters more than it looks
///
/// The WebRTC spec says `audioLevel` is a linear 0..1 amplitude, but real libwebrtc
/// builds have been observed reporting **dBov** (negative, 0 = full scale) and
/// **PCM-style integers** (0..32767). A naive `clamp(0, 1)` turns the first into a
/// constant 0 and the second into a constant 1 — the meter looks like it works and
/// never moves.
///
/// The real risk is not a crash; it is a silently dead feature. Since the real device
/// scale cannot be tested from here, the detector learns it from the data, and these
/// tests prove each of the three encodings is normalised correctly.
void main() {
  group('scale detection', () {
    test('linear 0..1 is left alone', () {
      final d = AudioLevelScaleDetector(minSamples: 5);
      final values = <double>[0.0, 0.2, 0.8, 0.35, 0.6];
      for (final v in values) {
        d.observe(v);
      }
      expect(d.scale, AudioLevelScale.linear);

      // After the decision, values pass through unchanged.
      expect(d.observe(0.42), closeTo(0.42, 1e-9));
      expect(d.observe(0.0), 0.0);
      expect(d.observe(1.0), 1.0);
    });

    test('dBov (all values <= 0) is converted to linear', () {
      final d = AudioLevelScaleDetector(minSamples: 5);
      // dBov: 0 dB is full scale; -20 dB is a normal speaking voice.
      for (final v in <double>[-60.0, -40.0, -20.0, -35.0, -50.0]) {
        d.observe(v);
      }
      expect(d.scale, AudioLevelScale.dbov);

      // -20 dB → 10^(-20/20) = 0.1 (quiet but not silent).
      expect(d.observe(-20.0), closeTo(0.1, 0.001));
      // 0 dB → full scale.
      expect(d.observe(0.0), 1.0);
      // Below the -60 dB noise floor clamps to silence, not a tiny non-zero value
      // that would still trip a threshold.
      expect(d.observe(-80.0), 0.0);
    });

    test('PCM-style 0..32767 is divided down', () {
      final d = AudioLevelScaleDetector(minSamples: 5);
      for (final v in <double>[0.0, 8000.0, 16000.0, 24000.0, 32000.0]) {
        d.observe(v);
      }
      expect(d.scale, AudioLevelScale.pcm16);

      // Half scale should read as roughly a half.
      expect(d.observe(16384.0), closeTo(0.5, 0.01));
      expect(d.observe(32767.0), closeTo(1.0, 0.001));
      expect(d.observe(327670.0), 1.0, reason: 'out-of-range must clamp, not overflow');
    });

    test('the decision is sticky once made', () {
      final d = AudioLevelScaleDetector(minSamples: 4);
      // Establish a linear scale.
      for (final v in <double>[0.1, 0.2, 0.3, 0.4]) {
        d.observe(v);
      }
      expect(d.scale, AudioLevelScale.linear);

      // A later out-of-range sample must NOT flip the interpretation, because
      // reinterpreting historical values mid-call makes the meter jump scales.
      final out = d.observe(5000.0);
      expect(d.scale, AudioLevelScale.linear);
      expect(out, 1.0, reason: 'the single outlier clamps but the scale stays');
    });

    test('stays unknown until enough samples arrive', () {
      final d = AudioLevelScaleDetector(minSamples: 10);
      for (var i = 0; i < 9; i++) {
        d.observe(0.3);
      }
      expect(d.scale, AudioLevelScale.unknown, reason: '9 of 10 samples is not enough');
      d.observe(0.3);
      expect(d.scale, AudioLevelScale.linear);
    });

    test('non-finite values are treated as silence', () {
      final d = AudioLevelScaleDetector(minSamples: 2);
      expect(d.observe(double.nan), 0.0);
      expect(d.observe(double.infinity), 0.0);
      // A NaN must not corrupt the running min/max used for detection.
      d.observe(0.2);
      d.observe(0.4);
      expect(d.scale, AudioLevelScale.linear);
    });

    test('debug label reports the range and scale', () {
      final d = AudioLevelScaleDetector(minSamples: 2);
      d.observe(0.1);
      d.observe(0.9);
      final label = d.debugLabel;
      expect(label, contains('linear'));
      expect(label, contains('n=2'));
    });
  });

  group('normalisation is correct at the boundaries that matter', () {
    test('a dBov voice never reads as full scale', () {
      final d = AudioLevelScaleDetector(minSamples: 3);
      for (final v in <double>[-50.0, -40.0, -30.0]) {
        d.observe(v);
      }
      // A normal speaking voice in dBov must land in a usable mid-range, not 1.0 —
      // otherwise every seat would look like it is shouting.
      final voice = d.observe(-18.0);
      expect(voice, greaterThan(0.05));
      expect(voice, lessThan(0.5));
    });

    test('PCM16 scales linearly across the useful range', () {
      final d = AudioLevelScaleDetector(minSamples: 3);
      for (final v in <double>[1000.0, 2000.0, 3000.0]) {
        d.observe(v);
      }
      final a = d.observe(8000.0);
      final b = d.observe(16000.0);
      expect(b, greaterThan(a), reason: 'louder must read higher');
      expect(b / a, closeTo(2.0, 0.05), reason: 'the mapping must stay linear');
    });
  });
}
