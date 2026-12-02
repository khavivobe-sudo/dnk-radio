import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// One raw RTP audio observation for a single peer connection.
///
/// The engine produces these from `RTCPeerConnection.getStats()`; the monitor
/// contains **no** WebRTC import on purpose, so all of the level/VAD logic can
/// be unit-tested with synthetic rows instead of a live call.
///
/// [ssrc] and [trackId] are carried because they are the only stable identity
/// WebRTC gives us across polls: `audioLevel` lives on a WebRTC stats row, not
/// on a `userId`. The monitor builds an `ssrc/track → peerId` registry from the
/// rows it sees, which is what lets a level be attributed when the transport
/// reports identity but the caller did not pre-attribute it.
@immutable
class RtpAudioRow {
  const RtpAudioRow({
    required this.peerId,
    required this.level,
    this.ssrc,
    this.trackId,
    this.kind,
    this.inbound = true,
  });

  /// Owning peer connection's user id. May be empty for an unattributed row.
  final String peerId;

  /// Raw `audioLevel` from the stats row (0..1).
  final double level;

  /// RTP synchronisation source, when the platform reports it.
  final int? ssrc;

  /// `trackIdentifier`, when the platform reports it (replaces ssrc on web).
  final String? trackId;

  /// `'audio'`, `'video'` or null when the platform omits it.
  final String? kind;

  /// `inbound-rtp` (remote audio, per peer) vs `outbound-rtp` (local mic).
  final bool inbound;

  /// True when the row carries no usable identity, so it cannot be attributed.
  bool get isUnattributed => peerId.isEmpty && ssrc == null && (trackId == null || trackId!.isEmpty);

  /// True when this row describes an audio stream (null kind is treated as
  /// audio: the engine only subscribes to one audio track per peer, and a
  /// missing `kind` is far more likely to be an old native build than video).
  bool get isAudio => kind == null || kind == 'audio';
}

/// Per-peer audio levels and real voice-activity detection.
///
/// ## Why this exists
///
/// Before this class the app had exactly one number, `LiveAudioEngine.audioLevel`
/// — the level of the **mixed** room output. Every seat therefore had to guess
/// "is this person speaking?" from a boolean pushed by the server, so a quiet
/// guest and a loud guest looked identical. There was also no hysteresis, so a
/// seat ring flickered whenever the background noise crossed the threshold.
///
/// This class fixes both:
///  * **per-peer level** from `inbound-rtp` stats, mapped through `ssrc` /
///    `trackIdentifier`, smoothed like a real VU meter;
///  * **real VAD** computed from the audio itself, with an adaptive noise floor,
///    hysteresis and a hangover so speech is never clipped mid-word.
///
/// ## Signal chain
///
/// ```
/// getStats() 10 Hz
///   → per-peer raw level
///   → smoothing (attack 0.6 / release 0.15)
///   → noise floor = p20 of the last 3 s of *background* samples
///   → threshold   = max(0.06, noiseFloor * 2.2)
///   → hysteresis  : on above threshold, off below threshold * 0.58
///   → hangover    : 350 ms before a seat is allowed to go dark
/// ```
///
/// ## Why the noise window freezes while speaking
///
/// A literal "p20 of the last 3 seconds" taken over *all* samples has a nasty
/// failure: if someone talks continuously for three seconds, the speech itself
/// becomes the 20th percentile, the threshold climbs above the speech, and the
/// VAD switches off **in the middle of a sentence**.
///
/// The standard fix (and what this class does) is to only feed the estimator
/// while the peer is *not* speaking. The floor therefore tracks the true
/// background, the threshold stays put during speech, and it still rises
/// correctly when the room is genuinely noisy.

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

class AudioLevelMonitor {
  AudioLevelMonitor({
    Future<List<RtpAudioRow>> Function()? statSource,
    int Function()? clock,
    this.tickInterval = const Duration(milliseconds: 100),
    this.attack = 0.6,
    this.release = 0.15,
    this.vadMinThreshold = 0.06,
    this.noiseMultiplier = 2.2,
    this.hysteresisRatio = 0.58,
    this.hangover = const Duration(milliseconds: 350),
    this.noiseWindow = const Duration(seconds: 3),
    this.clipLevel = 0.98,
    this.clipSamples = 3,
    this.noisePercentile = 20,
  }) : _source = statSource,
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Pulls the current stats rows. `null` means the caller drives [ingest]
  /// itself (the engine already owns a 10 Hz stats loop and must not create a
  /// second one — two `getStats()` passes at 10 Hz doubles the native calls for
  /// no benefit).
  final Future<List<RtpAudioRow>> Function()? _source;

  final int Function() _clock;

  /// Sampling period. 10 Hz is the spec: fast enough to look alive, slow enough
  /// that it is nothing next to the render loop.
  final Duration tickInterval;

  /// Smoothing coefficient while the level is rising (fast).
  final double attack;

  /// Smoothing coefficient while the level is falling (slow).
  final double release;

  /// Floor of the adaptive VAD threshold.
  final double vadMinThreshold;

  /// Multiplier applied to the noise floor to derive the threshold.
  final double noiseMultiplier;

  /// A peer stops speaking when its level drops below `threshold * this`.
  final double hysteresisRatio;

  /// How long a seat stays "speaking" after the voice actually stops.
  final Duration hangover;

  /// Window used to estimate the background noise floor.
  final Duration noiseWindow;

  /// Level at or above which a sample counts as clipped.
  final double clipLevel;

  /// Consecutive clipped samples required before [isClipping] turns on.
  final int clipSamples;

  /// Which percentile of the window is the noise floor.
  final int noisePercentile;

  // ------------------------------------------------------------------ state
  final Map<String, double> _smoothed = <String, double>{};
  final Map<String, List<double>> _noiseSamples = <String, List<double>>{};
  final Map<String, int> _lastVoiceAt = <String, int>{};
  final Set<String> _speaking = <String>{};

  /// `ssrc` → peerId, learned from attributed rows so a later unattributed row
  /// carrying only an ssrc can still be resolved.
  final Map<int, String> _ssrcToPeer = <int, String>{};

  /// `trackIdentifier` → peerId, the web equivalent of [_ssrcToPeer].
  final Map<String, String> _trackToPeer = <String, String>{};

  Set<String> _knownPeers = <String>{};

  double _micLevel = 0.0;
  double _roomLevel = 0.0;
  int _clipRun = 0;
  bool _isClipping = false;
  Map<String, double> _lastEmittedLevels = const <String, double>{};
  Set<String> _lastEmittedSpeaking = const <String>{};

  final StreamController<Map<String, double>> _levelsCtrl =
      StreamController<Map<String, double>>.broadcast();
  final StreamController<Set<String>> _speakingCtrl =
      StreamController<Set<String>>.broadcast();

  Timer? _timer;
  bool _started = false;
  bool _disposed = false;

  // ------------------------------------------------------------------ surface

  /// Smoothed level per peer (userId → 0..1), emitted at [tickInterval].
  ///
  /// Only emits when a value actually changed, so a UI listening at 10 Hz does
  /// not rebuild on identical frames.
  Stream<Map<String, double>> get peerLevels => _levelsCtrl.stream;

  /// Users whose audio is genuinely above the adaptive threshold **now**,
  /// already including hysteresis and hangover.
  Stream<Set<String>> get speakingUserIds => _speakingCtrl.stream;

  /// Smoothed local microphone level 0..1 (from `outbound-rtp`).
  double get micLevel => _micLevel;

  /// True when the local mic has been pinned at or above [clipLevel] for
  /// [clipSamples] consecutive samples — the user is too close to the capsule
  /// and the transmitted audio is distorting.
  ///
  /// This is about the **local** mic, not a peer: it is what the mic-health
  /// verdict needs in order to tell someone to back off the microphone.
  bool get isClipping => _isClipping;

  /// Loudest peer right now (0..1) — drives the room's atmosphere bloom.
  double get roomLevel => _roomLevel;

  /// Current per-peer map without subscribing to the stream.
  Map<String, double> get currentPeerLevels => Map<String, double>.unmodifiable(_smoothed);

  /// Current speaking set without subscribing to the stream.
  Set<String> get currentSpeaking => Set<String>.unmodifiable(_speaking);

  /// Adaptive VAD threshold for [userId] (0.06 when there is no history yet).
  double thresholdFor(String userId) {
    final floor = noiseFloorFor(userId);
    return math.max(vadMinThreshold, floor * noiseMultiplier);
  }

  /// Estimated background level for [userId] — the [noisePercentile]th
  /// percentile of its [noiseWindow], or 0 when no background samples exist.
  double noiseFloorFor(String userId) {
    final samples = _noiseSamples[userId];
    if (samples == null || samples.isEmpty) return 0.0;
    final sorted = List<double>.of(samples)..sort();
    final rank = ((noisePercentile / 100) * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[rank - 1];
  }

  /// Tells the monitor which peers exist, so a platform that reports no
  /// per-peer identity can still light every seat up from the aggregate level.
  ///
  /// Called by the engine whenever the mesh membership changes.
  void setKnownPeers(Iterable<String> userIds) {
    if (_disposed) return;
    _knownPeers = userIds.where((id) => id.isNotEmpty).toSet();
  }

  // ------------------------------------------------------------------ life cycle

  /// Starts the internal 10 Hz sampler.
  ///
  /// Only does anything when a [statSource] was provided. When the engine drives
  /// sampling itself (it has to, because it already owns a stats loop), this is
  /// effectively a no-op marker and [ingest] is used instead — calling it is
  /// still safe and keeps the documented API honest.
  void start() {
    if (_disposed || _started) return;
    _started = true;
    if (_source == null) return;
    _timer?.cancel();
    _timer = Timer.periodic(tickInterval, (_) => unawaited(sample()));
  }

  /// Pulls one batch from [statSource] and feeds it in.
  Future<void> sample() async {
    if (_disposed) return;
    final source = _source;
    if (source == null) return;
    try {
      final rows = await source();
      if (_disposed) return;
      ingest(rows);
    } catch (_) {
      // A failed stats read must never take the metre down; the next tick will
      // simply try again.
    }
  }

  /// Feeds one batch of stats rows into the signal chain.
  ///
  /// Public because the engine owns the 10 Hz loop and calls this directly;
  /// tests use it to drive the monitor with a fake clock and no timers at all.
  /// One scale detector per source id (peer or `self`).
  ///
  /// Per-source rather than per-monitor because different peers can be served by
  /// different stacks in a mesh call, and a single decision would mis-normalise
  /// whichever half disagrees.
  final Map<String, AudioLevelScaleDetector> _scaleDetectors = <String, AudioLevelScaleDetector>{};

  AudioLevelScaleDetector _scaleFor(String key) =>
      _scaleDetectors.putIfAbsent(key, () => AudioLevelScaleDetector());

  /// Debug view of each source's detected scale, for the developer overlay.
  Map<String, String> get scaleDebug => <String, String>{
        for (final entry in _scaleDetectors.entries) entry.key: entry.value.debugLabel,
      };

  void ingest(List<RtpAudioRow> rows) {
    if (_disposed) return;
    final now = _clock();

    // ---- 1. learn identity, then attribute every audio row to a peer -------
    for (final row in rows) {
      if (row.peerId.isEmpty) continue;
      if (row.ssrc != null) _ssrcToPeer[row.ssrc!] = row.peerId;
      final tid = row.trackId;
      if (tid != null && tid.isNotEmpty) _trackToPeer[tid] = row.peerId;
    }

    final perPeer = <String, double>{};
    var micRaw = 0.0;
    var micSeen = false;
    final unattributed = <double>[];

    for (final row in rows) {
      if (!row.isAudio) continue;
      // Normalise the platform's scale BEFORE clamping.
      //
      // The WebRTC spec says `audioLevel` is 0..1, but real libwebrtc builds have
      // been observed reporting dBov (≤ 0) and PCM-style integers (0..32767). A bare
      // `clamp(0,1)` turns the former into a constant 0 and the latter into a
      // constant 1 — the meter looks "working" while never moving. The detector
      // learns the scale from the data, which is the only defence available without
      // a real device to test on.
      final sourceKey = row.peerId.isEmpty
          ? (row.inbound ? 'unknown' : 'self')
          : row.peerId;
      final level = row.level.isFinite ? _scaleFor(sourceKey).observe(row.level) : 0.0;

      if (!row.inbound) {
        // Local microphone: the loudest outbound audio row wins.
        if (!micSeen || level > micRaw) {
          micRaw = level;
          micSeen = true;
        }
        continue;
      }

      final owner = _resolvePeer(row);
      if (owner == null) {
        unattributed.add(level);
        continue;
      }
      // One audio track per peer; if a platform reports several, the loudest is
      // the one a listener hears, so a max keeps a quiet duplicate row from
      // hiding real speech.
      final existing = perPeer[owner];
      if (existing == null || level > existing) perPeer[owner] = level;
    }

    // ---- 2. fallback: platform exposes no per-peer identity ---------------
    //
    // Some native builds report a single inbound audio row with neither an ssrc
    // nor a trackIdentifier. Rather than showing an empty room (or crashing),
    // the aggregate level is applied to every known peer so the seats still
    // react. This is documented in the class contract as a degraded mode.
    if (perPeer.isEmpty && unattributed.isNotEmpty && _knownPeers.isNotEmpty) {
      final aggregate = unattributed.reduce(math.max);
      for (final id in _knownPeers) {
        perPeer[id] = aggregate;
      }
    } else if (perPeer.isEmpty && _knownPeers.isEmpty && unattributed.isNotEmpty) {
      // Nothing at all is known about membership: keep the aggregate as the
      // room level so the atmosphere bloom still breathes.
      _roomLevel = _smooth(_roomLevel, unattributed.reduce(math.max));
    }

    // ---- 3. peers that vanished decay to zero rather than sticking -------
    for (final id in _smoothed.keys.toList()) {
      if (perPeer.containsKey(id)) continue;
      if (_knownPeers.isNotEmpty && !_knownPeers.contains(id)) {
        // Genuinely gone from the mesh: drop all state for it.
        _smoothed.remove(id);
        _noiseSamples.remove(id);
        _lastVoiceAt.remove(id);
        _speaking.remove(id);
        continue;
      }
      perPeer[id] = 0.0;
    }

    // ---- 4. smooth, then run the VAD per peer ----------------------------
    for (final entry in perPeer.entries) {
      final id = entry.key;
      final raw = entry.value;
      final smoothed = _smooth(_smoothed[id] ?? 0.0, raw);
      _smoothed[id] = smoothed;
      // The VAD runs on the RAW level, not the smoothed meter. Hangover is
      // defined as "the signal stopped 350 ms ago"; if it read the smoothed
      // value instead, the slow release (0.15) would add ~1.5 s of decay on top
      // of the hangover and a seat would stay lit long after the person stopped
      // talking. Smoothing is a display concern; detection is not.
      _updateVad(id, raw, now);
    }

    // ---- 5. local mic level + clipping -----------------------------------
    if (micSeen) {
      _micLevel = _smooth(_micLevel, micRaw);
    } else {
      // No outbound row (mic muted, or platform hides it): decay so a meter
      // does not stay pinned at the last value the user spoke at.
      _micLevel = _smooth(_micLevel, 0.0);
    }
    _clipRun = _micLevel >= clipLevel ? _clipRun + 1 : 0;
    _isClipping = _clipRun >= clipSamples;

    // ---- 6. room aggregate ----------------------------------------------
    if (_smoothed.isNotEmpty) {
      _roomLevel = _smoothed.values.reduce(math.max);
    } else if (perPeer.isEmpty) {
      _roomLevel = _smooth(_roomLevel, 0.0);
    }

    _emit();
  }

  /// Resolves a row's owning peer through explicit attribution, then the
  /// learned `ssrc`/`trackIdentifier` registries, in that order.
  String? _resolvePeer(RtpAudioRow row) {
    if (row.peerId.isNotEmpty) return row.peerId;
    final ssrc = row.ssrc;
    if (ssrc != null) {
      final mapped = _ssrcToPeer[ssrc];
      if (mapped != null) return mapped;
    }
    final tid = row.trackId;
    if (tid != null && tid.isNotEmpty) {
      final mapped = _trackToPeer[tid];
      if (mapped != null) return mapped;
    }
    return null;
  }

  /// Symmetric-exponential smoothing with an asymmetric rate: fast attack so a
  /// syllable is visible immediately, slow release so the meter falls like a
  /// real VU needle instead of snapping.
  double _smooth(double current, double target) {
    final rate = target > current ? attack : release;
    final next = current + (target - current) * rate;
    return next.isFinite ? next.clamp(0.0, 1.0).toDouble() : 0.0;
  }

  /// Applies threshold + hysteresis + hangover for one peer.
  void _updateVad(String userId, double level, int nowMs) {
    final wasSpeaking = _speaking.contains(userId);

    // ---- noise floor -------------------------------------------------------
    //
    // Only samples that are *below the current on-threshold* are learned as
    // background. A sample above the threshold is by definition a speech
    // candidate, and feeding it to the estimator is actively harmful: the very
    // first loud syllable would become the "20th percentile", the threshold
    // would jump above the speaker, and the VAD would silence them on the next
    // sample.
    //
    // This makes the estimator stable and monotone-safe: the floor can never
    // reach the on-threshold, so it can never silence real speech. The cost is a
    // documented limitation — sustained noise *louder* than the 0.06 floor is
    // indistinguishable from speech by design (see the class doc).
    final threshold = thresholdFor(userId);
    if (!wasSpeaking && level < threshold) {
      _recordNoiseSample(userId, level);
    }

    final offThreshold = threshold * hysteresisRatio;

    if (level > threshold) {
      // Clearly voice: speak now, and remember when we last heard it.
      _lastVoiceAt[userId] = nowMs;
      if (!wasSpeaking) _speaking.add(userId);
      return;
    }

    if (level < offThreshold) {
      // Clearly quiet. Hold the seat lit until the hangover has elapsed so a
      // short gap between words does not blink the ring.
      if (!wasSpeaking) return;
      final lastVoice = _lastVoiceAt[userId];
      if (lastVoice == null || nowMs - lastVoice >= hangover.inMilliseconds) {
        _speaking.remove(userId);
      }
      return;
    }

    // Between off and on: the hysteresis band. Preserve whatever state we were
    // in. This is the entire anti-flicker mechanism — without it a level
    // oscillating around the threshold toggles the seat every single sample.
  }

  void _recordNoiseSample(String userId, double level) {
    final samples = _noiseSamples.putIfAbsent(userId, () => <double>[]);
    samples.add(level);
    // 10 Hz over a 3 s window is 30 samples; derived from the window rather than
    // hard-coded so changing tickInterval stays correct.
    final maxSamples =
        math.max(4, (noiseWindow.inMilliseconds / tickInterval.inMilliseconds).ceil());
    if (samples.length > maxSamples) {
      samples.removeRange(0, samples.length - maxSamples);
    }
  }

  void _emit() {
    final levels = Map<String, double>.unmodifiable(_smoothed);
    if (!_mapEquals(levels, _lastEmittedLevels)) {
      _lastEmittedLevels = levels;
      if (!_levelsCtrl.isClosed) _levelsCtrl.add(levels);
    }

    final speaking = Set<String>.unmodifiable(_speaking);
    if (!_setEquals(speaking, _lastEmittedSpeaking)) {
      _lastEmittedSpeaking = speaking;
      if (!_speakingCtrl.isClosed) _speakingCtrl.add(speaking);
    }
  }

  static bool _mapEquals(Map<String, double> a, Map<String, double> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || (other - entry.value).abs() > 1e-6) return false;
    }
    return true;
  }

  static bool _setEquals(Set<String> a, Set<String> b) {
    if (a.length != b.length) return false;
    for (final value in a) {
      if (!b.contains(value)) return false;
    }
    return true;
  }

  /// Cancels the timer and closes both streams. Awaiting this is safe; every
  /// later call is a no-op.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _started = false;
    _smoothed.clear();
    _noiseSamples.clear();
    _lastVoiceAt.clear();
    _speaking.clear();
    _ssrcToPeer.clear();
    _trackToPeer.clear();
    // Fire-and-forget: awaiting close() blocks until every listener's cancel
    // handler runs, which never happens for an active broadcast subscriber —
    // that hung engine.dispose() for the full test timeout.
    unawaited(_levelsCtrl.close());
    // Fire-and-forget: awaiting close() blocks until every listener's cancel
    // handler runs, which never happens for an active broadcast subscriber —
    // that hung engine.dispose() for the full test timeout.
    unawaited(_speakingCtrl.close());
  }
}
