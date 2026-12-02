import 'dart:math' as math;

/// Verdict for a microphone health check.
///
/// Ordered from "cannot use it" to "fine", because callers gate the seat CTA on
/// the two that must block a user from going live.
enum MicVerdict {
  /// No measurable input at all — the mic is muted, the OS is withholding it, or
  /// another app holds the device.
  noSignal,

  /// Hitting full scale repeatedly: the signal is being squared off and will
  /// sound crunchy to everyone in the room.
  clipping,

  /// Signal present but far below conversational level.
  tooQuiet,

  /// Signal present but hot enough that a raised voice will clip.
  tooLoud,

  /// Healthy for conversation.
  good,

  /// Not enough information — most commonly because mic permission was denied,
  /// so there is nothing to analyse.
  unknown;

  /// True when the user must **not** be allowed on air with this verdict.
  ///
  /// `tooQuiet`/`tooLoud`/`clipping` are warnings — the person can still be
  /// heard, and blocking them would be more annoying than the problem. `noSignal`
  /// and `unknown` mean we genuinely do not know that anyone can hear them, which
  /// is the embarrassing case this whole feature exists to prevent.
  bool get blocksSeatRequest => this == MicVerdict.noSignal || this == MicVerdict.unknown;
}

/// A microphone assessment, deliberately free of any audio-stack dependency.
///
/// The analyzer takes level samples; it never opens a device or reads WebRTC
/// stats. That keeps it a pure function that can be unit-tested at every
/// threshold without a fake audio engine.
class MicHealth {
  const MicHealth({
    required this.rms,
    required this.peak,
    required this.noiseFloor,
    required this.isClipping,
    required this.verdict,
    required this.advice,
    this.sampleCount = 0,
  });

  /// Root-mean-square of the analysed window, 0..1. Perceived loudness.
  final double rms;

  /// Highest single sample in the window, 0..1. What drives clipping.
  final double peak;

  /// Estimated steady background level, 0..1 (20th percentile of the window).
  ///
  /// Reported separately from [rms] because a noisy room can push RMS up while
  /// the voice is actually fine — or hide a quiet voice inside fan noise.
  final double noiseFloor;

  /// True when the signal reached full scale on at least
  /// [MicHealthAnalyzer.clippingMinSamples] samples.
  final bool isClipping;

  final MicVerdict verdict;

  /// Vietnamese, and — this is the point of the field — **actionable**.
  ///
  /// Never "mic has a problem". Always what to do next, because the user is
  /// standing in a live room about to go on air and cannot read a manual.
  final String advice;

  /// How many samples the verdict was computed from.
  ///
  /// Reported so callers can tell "measured and quiet" from "almost no data";
  /// the analyzer does not invent a verdict from too few samples.
  final int sampleCount;

  /// Convenience for the sheet: the CTA is enabled only when the user can be
  /// heard with confidence.
  bool get canGoOnAir => !verdict.blocksSeatRequest;

  /// Stability class used for the meter colour (green / amber / red).
  ///
  /// Kept on the model rather than in the widget so the sheet, the seat badge and
  /// any future surface agree on the same thresholds.
  MicMeterBand get band {
    if (verdict == MicVerdict.noSignal || verdict == MicVerdict.unknown) {
      return MicMeterBand.dead;
    }
    if (verdict == MicVerdict.clipping || verdict == MicVerdict.tooLoud) {
      return MicMeterBand.hot;
    }
    if (verdict == MicVerdict.tooQuiet) return MicMeterBand.low;
    return MicMeterBand.ok;
  }

  @override
  String toString() =>
      'MicHealth(verdict: ${verdict.name}, rms: ${rms.toStringAsFixed(4)}, '
      'peak: ${peak.toStringAsFixed(4)}, clipping: $isClipping, n: $sampleCount)';
}

/// Traffic-light band for the level meter.
enum MicMeterBand { dead, low, ok, hot }

/// Turns a short window of mic level samples into a verdict and advice.
///
/// ## Thresholds
///
/// Every number below is fixed by the product spec and covered by a test, so
/// changing one is a deliberate product decision rather than a tweak:
///
/// | Verdict    | Condition                                  |
/// |------------|--------------------------------------------|
/// | `noSignal` | `peak < 0.002`                             |
/// | `clipping` | `peak >= 0.98` on ≥ 3 samples              |
/// | `tooQuiet` | `rms < 0.02`                               |
/// | `tooLoud`  | `rms > 0.45`                               |
/// | `good`     | otherwise                                  |
/// | `unknown`  | mic permission not granted (checked first) |
///
/// The clipping count matters: two isolated spikes are normal when someone taps
/// the phone, and flagging that would cry wolf. Three consecutive-ish samples at
/// full scale means the signal is genuinely squared off.
class MicHealthAnalyzer {
  const MicHealthAnalyzer();

  /// Samples at/above which a sample counts as clipped.
  static const double clippingLevel = 0.98;

  /// How many clipped samples are required before calling it clipping.
  static const int clippingMinSamples = 3;

  /// Below this peak the mic is producing nothing at all.
  static const double noSignalPeak = 0.002;

  /// Below this RMS the voice is too quiet to carry over music/room noise.
  static const double tooQuietRms = 0.02;

  /// Above this RMS the signal is hot enough that shouting will clip.
  static const double tooLoudRms = 0.45;

  /// Number of low-percentile samples used to estimate the noise floor.
  static const double _noiseFloorPercentile = 0.20;

  /// Analyses [recentLevels] and returns a verdict with actionable advice.
  ///
  /// [recentLevels] is expected to be ~2 seconds at 10 Hz (20 samples). Samples
  /// outside `0..1` are treated as full-scale, because a level above 1 is
  /// already an overload rather than data worth preserving.
  MicHealth analyze({
    required List<double> recentLevels,
    required bool claimMicPermissionGranted,
  }) {
    // Permission is checked first: without it the samples are meaningless (the
    // OS returns silence, which would otherwise read as `noSignal` and send the
    // user hunting for a hardware problem that does not exist).
    if (!claimMicPermissionGranted) {
      return const MicHealth(
        rms: 0,
        peak: 0,
        noiseFloor: 0,
        isClipping: false,
        verdict: MicVerdict.unknown,
        advice: 'Chưa có quyền micro. Bật quyền trong Cài đặt để kiểm tra.',
      );
    }

    if (recentLevels.isEmpty) {
      return const MicHealth(
        rms: 0,
        peak: 0,
        noiseFloor: 0,
        isClipping: false,
        verdict: MicVerdict.unknown,
        advice: 'Chưa thu được mẫu nào. Bấm thử lại và nói thử khi đang kiểm tra.',
      );
    }

    // Sanitise: NaN/-inf cannot come from a real meter but a broken platform
    // channel can produce it, and one NaN would poison every stat below.
    final samples = <double>[];
    for (final raw in recentLevels) {
      if (raw.isNaN) continue;
      samples.add(raw.clamp(0.0, 1.0));
    }
    if (samples.isEmpty) {
      return const MicHealth(
        rms: 0,
        peak: 0,
        noiseFloor: 0,
        isClipping: false,
        verdict: MicVerdict.unknown,
        advice: 'Dữ liệu mic không đọc được. Thử lại hoặc khởi động lại ứng dụng.',
      );
    }

    var peak = 0.0;
    var sumSquares = 0.0;
    var clipped = 0;
    for (final level in samples) {
      if (level > peak) peak = level;
      sumSquares += level * level;
      if (level >= clippingLevel) clipped += 1;
    }
    final rms = math.sqrt(sumSquares / samples.length);
    final noiseFloor = _percentile(samples, _noiseFloorPercentile);
    final isClipping = clipped >= clippingMinSamples;

    // Order matters, and each step is a different failure the user can act on:
    //   1. nothing at all      → hardware / permission / device busy
    //   2. squared off         → back off the mic
    //   3. inaudible           → get closer or raise gain
    //   4. hot                 → watch out, but usable
    final (verdict, advice) = _decide(
      peak: peak,
      rms: rms,
      isClipping: isClipping,
      noiseFloor: noiseFloor,
    );

    return MicHealth(
      rms: rms,
      peak: peak,
      noiseFloor: noiseFloor,
      isClipping: isClipping,
      verdict: verdict,
      advice: advice,
      sampleCount: samples.length,
    );
  }

  (MicVerdict, String) _decide({
    required double peak,
    required double rms,
    required bool isClipping,
    required double noiseFloor,
  }) {
    if (peak < noSignalPeak) {
      return (
        MicVerdict.noSignal,
        'Mic không nhận tín hiệu. Kiểm tra quyền micro trong Cài đặt.',
      );
    }
    if (isClipping) {
      return (
        MicVerdict.clipping,
        'Mic quá to, bị vỡ tiếng. Nói xa mic hơn một chút.',
      );
    }
    if (rms < tooQuietRms) {
      // A quiet voice in a loud room needs a different action than a quiet voice
      // in a silent one, and the noise floor is what tells them apart.
      if (noiseFloor > tooQuietRms) {
        return (
          MicVerdict.tooQuiet,
          'Mic quá nhỏ so với tiếng ồn xung quanh. Nói gần mic hơn hoặc chuyển tới chỗ yên tĩnh.',
        );
      }
      return (
        MicVerdict.tooQuiet,
        'Mic quá nhỏ. Nói gần mic hơn hoặc bật tăng âm lượng.',
      );
    }
    if (rms > tooLoudRms) {
      return (
        MicVerdict.tooLoud,
        'Mic hơi to, dễ vỡ tiếng khi nói lớn. Giữ khoảng cách ổn định với mic.',
      );
    }
    return (MicVerdict.good, 'Mic hoạt động tốt. Bạn đã sẵn sàng lên sóng.');
  }

  /// Nearest-rank percentile of [values] (already sanitised, non-empty).
  double _percentile(List<double> values, double fraction) {
    final sorted = List<double>.of(values)..sort();
    final index = ((sorted.length - 1) * fraction).round().clamp(0, sorted.length - 1);
    return sorted[index];
  }
}
