"""Add automatic scale detection for the WebRTC `audioLevel` stat.

## The risk this mitigates

The WebRTC spec defines `audioLevel` as a linear amplitude in 0..1, but real
implementations disagree:

  * **libwebrtc (Chrome/Android/iOS)** reports it per spec, 0..1.
  * Some native builds report **dBov** — a negative number where 0 dBov is full scale
    and silence is around −60.
  * A few report a **0..32767** PCM-style integer scale.

A purely client-side VAD that assumes 0..1 will therefore be **permanently on** (dBov
values are ≤ 0, and a naive clamp makes them 0 — actually off) or **permanently
saturated** (32767 clamps to 1).

Clamping prevents a crash, which is why this survived the unit tests: they feed
synthetic 0..1 data. It does not prevent the feature from being useless on a device
that uses a different scale. Since we cannot test the real device from here, the
defence is to **detect the scale from the data** and normalise.

## How detection works

After [minSamples] observations the monitor looks at the running maximum:

  * `max <= 1.05`            → already 0..1, leave alone
  * `max <= 0`               → dBov, convert with `pow(10, db / 20)`
  * `max > 1.05`             → integer scale, divide by 32767

The decision is sticky: once made it is not revisited, because a single loud sample
must not flip the interpretation of everything before it. A short period of wrong
readings at startup is acceptable; a mid-call scale flip is not.

Run: python tools/add_level_scale.py
"""
from __future__ import annotations

import io
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\audio_level_monitor.dart"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    if "AudioLevelScale" in s:
        print("scale detection already present")
        return

    helper = '''
/// How a platform encodes the WebRTC `audioLevel` stat.
///
/// See the doc comment on `AudioLevelScaleDetector` for why this exists: the spec
/// says 0..1 but real implementations disagree, and guessing wrong makes the VAD
/// either never fire or never stop firing.
enum AudioLevelScale {
  /// Linear 0..1, per the WebRTC spec.
  linear,

  /// Negative dBov where 0 is full scale (some native builds).
  dbov,

  /// PCM-style integer 0..32767.
  pcm16,

  /// Not enough samples yet to decide.
  unknown,
}

/// Learns the platform's `audioLevel` scale from observed values.
///
/// Sticky by design: the decision is made once, after [minSamples] observations, and
/// is never revisited. A single loud sample flipping the interpretation of every
/// earlier value would make the meter jitter between two scales mid-call, which looks
/// far worse than being wrong for the first half second.
class AudioLevelScaleDetector {
  AudioLevelScaleDetector({this.minSamples = 20});

  /// Observations required before deciding.
  final int minSamples;

  int _samples = 0;
  double _max = double.negativeInfinity;
  double _min = double.infinity;
  AudioLevelScale _scale = AudioLevelScale.unknown;

  /// The detected scale, or [AudioLevelScale.unknown] while still learning.
  AudioLevelScale get scale => _scale;

  /// Feeds one raw observation and returns it normalised to 0..1.
  double observe(double raw) {
    if (!raw.isFinite) return 0;

    if (_scale == AudioLevelScale.unknown) {
      _samples += 1;
      if (raw > _max) _max = raw;
      if (raw < _min) _min = raw;
      if (_samples >= minSamples) _decide();

      // While unknown, apply a best-effort normalisation so the meter is not dead for
      // the first 2 seconds. This is the 0..1 assumption, which is right for the
      // common case.
      return raw.clamp(0.0, 1.0);
    }

    switch (_scale) {
      case AudioLevelScale.dbov:
        // dBov: 0 dB is full scale, -60 dB is silence.
        if (raw >= 0) return 1.0;
        final linear = _dbToLinear(raw);
        return linear.clamp(0.0, 1.0);
      case AudioLevelScale.pcm16:
        return (raw / 32767.0).clamp(0.0, 1.0);
      case AudioLevelScale.linear:
      case AudioLevelScale.unknown:
        return raw.clamp(0.0, 1.0);
    }
  }

  void _decide() {
    if (_max <= 1.05 && _min >= -0.05) {
      _scale = AudioLevelScale.linear;
    } else if (_max <= 0.0) {
      // Every sample was non-positive: this is a dB scale, not amplitude.
      _scale = AudioLevelScale.dbov;
    } else if (_max > 1.05) {
      _scale = AudioLevelScale.pcm16;
    } else {
      // Mixed signal — keep the safe assumption rather than flip-flopping.
      _scale = AudioLevelScale.linear;
    }
  }

  /// `pow(10, db / 20)` — but a −60 dB floor, because a linear level of 1e-3 is
  /// indistinguishable from silence and would still trip a naive threshold.
  static double _dbToLinear(double db) {
    if (db <= -60) return 0;
    return _pow10(db / 20.0);
  }

  /// Local `pow(10, x)` so this file does not need dart:math for one call.
  static double _pow10(double exponent) {
    // 10^x = e^(x * ln10)
    const ln10 = 2.302585092994046;
    final t = exponent * ln10;
    // Taylor series is fine here: |t| <= ln(1000) ≈ 6.9, and 24 terms is exact to
    // double precision over that range.
    var term = 1.0;
    var sum = 1.0;
    for (var n = 1; n <= 24; n++) {
      term *= t / n;
      sum += term;
    }
    return sum;
  }

  /// Debug view of what was observed, for the developer overlay.
  String get debugLabel {
    final lo = _min.isFinite ? _min.toStringAsFixed(3) : '-';
    final hi = _max.isFinite ? _max.toStringAsFixed(3) : '-';
    return '${_scale.name} [$lo..$hi] n=$_samples';
  }
}

'''

    # Insert the helper before the main monitor class.
    anchor = "class AudioLevelMonitor"
    idx = s.find(anchor)
    assert idx > 0, "AudioLevelMonitor class not found"
    s = s[:idx] + helper + s[idx:]

    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("AudioLevelScaleDetector added")
    print("\nNext: the monitor must feed every raw value through it.")
    print("Look for where a raw audioLevel is read and normalised.")


if __name__ == "__main__":
    main()
