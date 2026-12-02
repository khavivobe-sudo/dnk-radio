/// Microphone capture profiles and Opus/SDP tuning for the live room.
///
/// Two separate concerns live here on purpose:
///
///  1. [MicProfile] — the `getUserMedia` audio constraints. Which DSP to ask the
///     platform for depends on the user's latency/quality choice, and on some
///     devices an over-specified constraint set is *rejected outright*, so every
///     profile is paired with a fallback chain ([MicProfile.constraintChain]).
///
///  2. [OpusTuning] — pure string transformation of an SDP offer/answer. This is
///     where the actual latency budget is won: Opus packetisation (`ptime`),
///     in-band FEC, DTX, mono downmix and a sane bitrate cap. It is deliberately
///     a pure function of a String so it can be unit-tested without a WebRTC
///     stack (see `test/audio_latency_test.dart`).
library;

/// User-facing latency/stability trade-off (`AppSettings.latencyMode`).
enum LatencyMode {
  /// Lowest possible delay. Opus packs 10 ms frames, no DTX padding, smallest
  /// expected jitter buffer. Best on a good network / same country.
  ultra,

  /// Default. 20 ms frame packing, FEC on, ~90 ms jitter target. The best
  /// all-round trade-off for mobile data.
  balanced,

  /// Most resilient. 20 ms frames, FEC + DTX, larger jitter target, higher
  /// bitrate headroom. Use on bad 3G / congested Wi-Fi.
  stable;

  static LatencyMode parse(String? raw) {
    switch (raw) {
      case 'ultra':
        return LatencyMode.ultra;
      case 'stable':
        return LatencyMode.stable;
      default:
        return LatencyMode.balanced;
    }
  }

  String get id => name;

  /// Jitter-buffer target handed to the engine (ms).
  int get jitterTargetMs {
    switch (this) {
      case LatencyMode.ultra:
        return 40;
      case LatencyMode.balanced:
        return 90;
      case LatencyMode.stable:
        return 160;
    }
  }

  /// Opus `ptime` in milliseconds. 10 ms halves the encode delay of a 20 ms
  /// packet (5 ms average vs 10 ms) at the cost of ~2× the packet rate, which is
  /// why it is reserved for `ultra` rather than being the default.
  int get opusPtimeMs {
    switch (this) {
      case LatencyMode.ultra:
        return 10;
      case LatencyMode.balanced:
        return 20;
      case LatencyMode.stable:
        return 20;
    }
  }

  /// `maxaveragebitrate` for Opus. Voice is transparent around 24–32 kbps with
  /// in-band FEC; going higher just adds packet-loss exposure with no perceived
  /// gain on a phone speaker or earbuds.
  int get opusMaxBitrate {
    switch (this) {
      // Speech is transparent to most listeners around 48–64 kbps; below ~40 the
      // sibilants smear. Raised from phone-call rates so every seated guest and
      // DJ voice sounds rich, fullband (48 kHz), and warm.
      case LatencyMode.ultra:
        return 40000;
      case LatencyMode.balanced:
        return 64000;
      case LatencyMode.stable:
        return 80000;
    }
  }

  /// Whether discontinuous transmission is on.
  ///
  /// **Always false.** DTX was on for balanced/stable, and that was a real
  /// quality bug: it stops transmitting during quiet passages, so the receiver
  /// synthesises comfort noise and the DJ's pauses audibly pump. In a radio room
  /// the bandwidth saved (a few kbps) is not worth a single swallowed syllable.
  bool get useDtx => false;

  /// Whether the mic should spend extra CPU on Opus's music/speech hybrid.
  ///
  /// `stable` is used when the DJ is on a good connection and may be playing
  /// music into the mic; the higher bitrate there is what preserves it.
  bool get wantsHighQualityAudio => this != LatencyMode.ultra;

  /// Human label, used by the settings screen.
  String get label {
    switch (this) {
      case LatencyMode.ultra:
        return 'Trễ thấp nhất';
      case LatencyMode.balanced:
        return 'Cân bằng';
      case LatencyMode.stable:
        return 'Ổn định tối đa';
    }
  }

  String get description {
    switch (this) {
      case LatencyMode.ultra:
        return 'Ưu tiên độ trễ thấp nhất. Hợp mạng tốt, cùng khu vực.';
      case LatencyMode.balanced:
        return 'Hài hoà giữa độ trễ và độ ổn định. Phù hợp đa số.';
      case LatencyMode.stable:
        return 'Chống rớt tiếng trên mạng yếu, đổi lại trễ cao hơn.';
    }
  }
}

/// One network-health sample, as read from WebRTC `getStats()`.
///
/// Every field is nullable on purpose: no platform reports the whole set, and a
/// missing metric must never be mistaken for a healthy one.
class NetworkHealth {
  const NetworkHealth({this.rttMs, this.lossPct, this.jitterMs});

  /// Round-trip time in ms (best peer).
  final double? rttMs;

  /// Packet loss as a percentage, 0–100 (best peer).
  final double? lossPct;

  /// Interarrival jitter in ms (best peer).
  final double? jitterMs;

  bool get hasSignal => rttMs != null || lossPct != null || jitterMs != null;
}

/// Decides the jitter-buffer target the far end should be asked for.
///
/// [LatencyMode] is the *floor* the user chose; this is the part that reacts to
/// the network on top of it. It never drops below that floor — that is the
/// promise the settings screen makes — and never climbs above the `stable`
/// target, because past that point the delay stops being "live" and becomes a
/// recording.
///
/// The asymmetry is the whole design:
///
///  * **Rising is fast** — one bad sample is enough, in [riseStepMs] steps.
///    Growing the buffer one sample too late is a dropout the listener hears.
///  * **Falling is slow** — [fallStepMs] per step, and only after
///    [cleanStreakToFall] clean samples in a row. Shrinking eagerly oscillates,
///    and a buffer that breathes up and down is worse than a steady slightly
///    larger one.
///
/// Pure and dependency-free so it can be unit-tested without a WebRTC stack.
class JitterGovernor {
  /// [startMs] lets the engine hand over a target it was constructed with (the
  /// `balanced` mode accepts one); it is clamped into the mode's own band so the
  /// floor is never breached.
  JitterGovernor({LatencyMode mode = LatencyMode.balanced, int? startMs})
      : _mode = mode,
        _current = (startMs ?? mode.jitterTargetMs).clamp(
          mode.jitterTargetMs,
          LatencyMode.stable.jitterTargetMs,
        );

  /// How much the target grows when the path looks bad.
  static const int riseStepMs = 40;

  /// How much it shrinks after a clean streak.
  static const int fallStepMs = 10;

  /// Clean samples needed before shrinking at all.
  static const int cleanStreakToFall = 2;

  /// Loss above this percentage is congestion, not a blip.
  static const double lossStressPct = 2.0;

  /// Interarrival jitter above this means the path is unstable.
  static const double jitterStressMs = 30.0;

  /// RTT above this means a long or loaded path.
  static const double rttStressMs = 250.0;

  LatencyMode _mode;
  int _current;
  int _clean = 0;

  LatencyMode get mode => _mode;

  /// The target to ask for right now, in ms.
  int get targetMs => _current;

  /// Lowest value this governor may ask for — the user's own choice.
  int get floorMs => _mode.jitterTargetMs;

  /// Highest value this governor may ask for.
  int get ceilingMs => LatencyMode.stable.jitterTargetMs;

  /// True when the last sample showed congestion.
  bool get stressed => _stressed;
  bool _stressed = false;

  /// Switches the user's floor. Clamps the current target into the new band
  /// rather than jumping to either end: a mode change should feel like a nudge,
  /// not a re-buffer.
  void setMode(LatencyMode mode) {
    _mode = mode;
    _current = _current.clamp(floorMs, ceilingMs);
    _clean = 0;
  }

  /// Feeds one sample and returns the new target in ms.
  int observe(NetworkHealth health) {
    if (!health.hasSignal) return _current;

    final loss = health.lossPct;
    final jitter = health.jitterMs;
    final rtt = health.rttMs;
    _stressed = (loss != null && loss >= lossStressPct) ||
        (jitter != null && jitter >= jitterStressMs) ||
        (rtt != null && rtt >= rttStressMs);

    if (_stressed) {
      _clean = 0;
      _current = (_current + riseStepMs).clamp(floorMs, ceilingMs);
      return _current;
    }

    _clean++;
    if (_clean < cleanStreakToFall) return _current;
    _clean = cleanStreakToFall;
    _current = (_current - fallStepMs).clamp(floorMs, ceilingMs);
    return _current;
  }

  @override
  String toString() =>
      'JitterGovernor(${_mode.name} floor=$floorMs target=$_current)';
}

/// Studio vocal & acoustic presets selectable in-room by DJs and seated guests.
enum VoicePreset {
  /// Warm fullband broadcast voice (64 kbps Mono Opus + RED/FEC + balanced AEC/NS).
  radioWarm,

  /// High-clarity podcast/talk-show voice (80 kbps Mono Opus + gentle DSP, no metallic gate).
  podcastCrisp,

  /// Street/cafe noisy environment (48 kbps Mono Opus + aggressive AEC/NS/high-pass).
  noisyRoom,

  /// Raw acoustic singing & DJ live music (128 kbps Stereo Opus + RED/FEC, zero voice-gating).
  liveSinging;

  static VoicePreset parse(String? raw) {
    for (final p in VoicePreset.values) {
      if (p.name == raw) return p;
    }
    return VoicePreset.radioWarm;
  }

  String get label {
    switch (this) {
      case VoicePreset.radioWarm:
        return 'Radio Ấm';
      case VoicePreset.podcastCrisp:
        return 'Podcast Trong';
      case VoicePreset.noisyRoom:
        return 'Khử ồn Mạnh';
      case VoicePreset.liveSinging:
        return 'Hát Live Stereo';
    }
  }

  String get subtitle {
    switch (this) {
      case VoicePreset.radioWarm:
        return '64 kbps · Giọng ấm tự nhiên, chống vọng chuẩn';
      case VoicePreset.podcastCrisp:
        return '80 kbps · Giọng rõ từng hơi thở, ít nén nhất';
      case VoicePreset.noisyRoom:
        return '48 kbps · Lọc tiếng gió, quạt, quán đông mạnh';
      case VoicePreset.liveSinging:
        return '128 kbps Stereo · Giữ nguyên nhạc cụ & giọng hát';
    }
  }

  int get targetBitrate {
    switch (this) {
      case VoicePreset.radioWarm:
        return 64000;
      case VoicePreset.podcastCrisp:
        return 80000;
      case VoicePreset.noisyRoom:
        return 48000;
      case VoicePreset.liveSinging:
        return 128000;
    }
  }

  bool get isStereoMusic => this == VoicePreset.liveSinging;

  List<MicProfile> buildChain(LatencyMode mode) {
    switch (this) {
      case VoicePreset.radioWarm:
        return MicProfile.constraintChain(mode);
      case VoicePreset.podcastCrisp:
        return const <MicProfile>[
          MicProfile(
            name: 'podcast-crisp',
            echoCancellation: true,
            noiseSuppression: false,
            autoGainControl: false,
            channelCount: 1,
            sampleRate: 48000,
            extra: <String, Object>{
              'googEchoCancellation': true,
              'googEchoCancellation2': true,
              'googDAEchoCancellation': true,
              'googNoiseSuppression': false,
              'googAutoGainControl': false,
              'googHighpassFilter': true,
            },
          ),
          MicProfile(
            name: 'podcast-portable',
            echoCancellation: true,
            noiseSuppression: false,
            autoGainControl: false,
            channelCount: 1,
            sampleRate: 48000,
          ),
          MicProfile(
            name: 'bare',
            echoCancellation: false,
            noiseSuppression: false,
            autoGainControl: false,
          ),
        ];
      case VoicePreset.noisyRoom:
        return const <MicProfile>[
          MicProfile(
            name: 'noisy-max-ns',
            echoCancellation: true,
            noiseSuppression: true,
            autoGainControl: true,
            channelCount: 1,
            sampleRate: 48000,
            extra: <String, Object>{
              'googEchoCancellation': true,
              'googEchoCancellation2': true,
              'googDAEchoCancellation': true,
              'googNoiseSuppression': true,
              'googNoiseSuppression2': true,
              'googAutoGainControl': true,
              'googHighpassFilter': true,
              'googTypingNoiseDetection': true,
            },
          ),
          MicProfile(
            name: 'noisy-portable',
            echoCancellation: true,
            noiseSuppression: true,
            autoGainControl: true,
            channelCount: 1,
            sampleRate: 48000,
          ),
          MicProfile(
            name: 'bare',
            echoCancellation: false,
            noiseSuppression: false,
            autoGainControl: false,
          ),
        ];
      case VoicePreset.liveSinging:
        return MicProfile.djMusicStereoChain();
    }
  }
}

/// One step in a `getUserMedia` fallback chain.
class MicProfile {
  const MicProfile({
    required this.echoCancellation,
    required this.noiseSuppression,
    required this.autoGainControl,
    this.channelCount = 1,
    this.sampleRate = 48000,
    this.extra = const <String, Object>{},
    this.name = 'custom',
  });

  final bool echoCancellation;
  final bool noiseSuppression;
  final bool autoGainControl;
  final int channelCount;
  final int sampleRate;

  /// Platform-specific keys (Chrome's `goog*` family). Only ever sent on the
  /// first attempt: a native WebRTC implementation may reject unknown keys, and
  /// a rejected constraint kills the whole `getUserMedia` call.
  final Map<String, Object> extra;

  final String name;

  /// The profiles to try, in order, for a given mode. The last entry is always
  /// the minimal one that every implementation accepts.
  ///
  /// Why a chain: `channelCount: 1` + `sampleRate: 48000` are valid per spec but
  /// some Android OEM builds throw `OverconstrainedError` for them, and the
  /// Chrome `goog*` keys are unknown to libwebrtc on mobile. Trying the richest
  /// profile first and degrading keeps the microphone working everywhere.
  static List<MicProfile> constraintChain(LatencyMode mode) {
    // Browser-only keys. Harmless on web (that is where they come from) and
    // skipped on mobile by only including them in the first profile, which is
    // retried without them if it fails.
    final browserExtras = <String, Object>{
      'googEchoCancellation': true,
      'googAutoGainControl': true,
      // Moderate suppression. Full-strength `googNoiseSuppression` plus the
      // platform's own NS double-processes the signal and leaves a metallic
      // residue on a decent microphone.
      'googNoiseSuppression': false,
      'googHighpassFilter': true,
      'googTypingNoiseDetection': true,
      // Experimental AEC3 is substantially better than the legacy canceller on
      // speakers, which is exactly the "two tabs on one laptop" case.
      'googEchoCancellation2': true,
      'googDAEchoCancellation': true,
      if (mode == LatencyMode.ultra) 'googAudioMirroring': false,
    };

    return <MicProfile>[
      MicProfile(
        name: 'enhanced',
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
        channelCount: 1,
        sampleRate: 48000,
        extra: browserExtras,
      ),
      const MicProfile(
        name: 'standard',
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
        channelCount: 1,
        sampleRate: 48000,
      ),
      const MicProfile(
        name: 'minimal-dsp',
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
      ),
      const MicProfile(
        name: 'bare',
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
        // Last resort: guarantees the mic opens. The room's mixer still has the
        // Opus DTX/FEC layer, and a slightly noisy mic beats a silent one.
      ),
    ];
  }

  /// Studio DJ Music / Acoustic Singing capture chain (`AudioBroadcastMode.djMusicStereo`):
  /// Explicitly disables aggressive speech `echoCancellation`, `noiseSuppression`,
  /// `autoGainControl`, and high-pass voice isolation so guitar harmonics, singing
  /// vibrato, and Soundboard Lofi mixes are never gated or clipped.
  static List<MicProfile> djMusicStereoChain() {
    const studioBrowserExtras = <String, Object>{
      'googEchoCancellation': false,
      'googAutoGainControl': false,
      'googNoiseSuppression': false,
      'googHighpassFilter': false,
      'googTypingNoiseDetection': false,
    };
    return const <MicProfile>[
      MicProfile(
        name: 'dj-stereo-studio',
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
        channelCount: 2,
        sampleRate: 48000,
        extra: studioBrowserExtras,
      ),
      MicProfile(
        name: 'dj-stereo-portable',
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
        channelCount: 2,
        sampleRate: 48000,
      ),
      MicProfile(
        name: 'dj-clean-raw',
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
      ),
    ];
  }
}

/// Pure SDP tuning for low-latency Opus voice.
///
/// Everything here is a string edit of the SDP the platform produced, and every
/// step is defensive: an unexpected SDP shape returns the input untouched rather
/// than a broken description (a broken SDP is a silent room).
abstract final class OpusTuning {
  /// Applies the full low-latency voice profile to [sdp].
  ///
  /// Returns the input unchanged when the SDP has no Opus payload.
  ///
  /// [jitterTargetMs] overrides the playout-delay hint written into the SDP.
  /// The caller passes the [JitterGovernor]'s current target so a renegotiation
  /// asks the far end for the buffer the network can actually sustain, instead
  /// of a compile-time constant. Null keeps the mode's own default.
  static String? apply(String? sdp, LatencyMode mode, {int? jitterTargetMs}) {
    if (sdp == null || sdp.isEmpty) return sdp;
    try {
      final newline = sdp.contains('\r\n') ? '\r\n' : '\n';
      final lines = sdp.split(RegExp(r'\r\n|\n'));

      // 1) Find the Opus payload type.
      final opusPayload = _opusPayloadType(lines);
      if (opusPayload == null) return sdp;

      // 2) Put Opus first in the audio m-line so the answerer cannot pick a
      //    higher-delay codec (e.g. PCMU at 20 ms with no FEC).
      _preferOpusFirst(lines, opusPayload);

      // 3) Rewrite the fmtp line with the latency profile.
      _rewriteFmtp(lines, opusPayload, mode);

      // 4) Pin ptime at the m-line level as well: `a=ptime` is the packetisation
      //    hint that older stacks honour even when they ignore fmtp.
      _ensurePtime(lines, mode.opusPtimeMs);

      // 5) Ask the receiver to shrink its jitter buffer where the extension
      //    exists. Unknown attribute lines are ignored by conforming endpoints,
      //    so this is safe to add unconditionally.
      _addPlayoutDelayHint(lines, jitterTargetMs);

      return lines.join(newline);
    } catch (_) {
      // Any unexpected shape: never hand a half-edited SDP to the stack.
      return sdp;
    }
  }

  /// Finds the payload type whose rtpmap is `opus/48000/2`.
  static String? _opusPayloadType(List<String> lines) {
    for (final line in lines) {
      final match = RegExp(r'^a=rtpmap:(\d+) opus/48000/2', caseSensitive: false)
          .firstMatch(line);
      if (match != null) return match.group(1);
    }
    return null;
  }

  static void _preferOpusFirst(List<String> lines, String opusPayload) {
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].startsWith('m=audio ')) continue;
      final parts = lines[i].split(' ');
      if (parts.length < 4) return;
      final formats = parts.sublist(3);
      if (!formats.contains(opusPayload)) return;
      formats
        ..remove(opusPayload)
        ..insert(0, opusPayload);
      lines[i] = <String>[...parts.sublist(0, 3), ...formats].join(' ');
      return;
    }
  }

  static void _rewriteFmtp(List<String> lines, String opusPayload, LatencyMode mode) {
    final index = lines.indexWhere((l) => l.startsWith('a=fmtp:$opusPayload '));
    if (index < 0) {
      // No fmtp line at all: insert one right after the rtpmap.
      final rtpmapIndex =
          lines.indexWhere((l) => l.startsWith('a=rtpmap:$opusPayload '));
      if (rtpmapIndex >= 0) {
        lines.insert(rtpmapIndex + 1, 'a=fmtp:$opusPayload ${_fmtpBody(mode)}');
      }
      return;
    }

    // Parse the existing parameters, then overwrite only the keys we own. Keys
    // we do not know (e.g. `sprop-stereo`) are preserved: the answerer may have
    // put something meaningful there.
    final prefix = 'a=fmtp:$opusPayload ';
    final existing = lines[index].substring(prefix.length);
    final params = <String, String>{};
    for (final part in existing.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) {
        params[trimmed] = '';
      } else {
        params[trimmed.substring(0, eq)] = trimmed.substring(eq + 1);
      }
    }
    params.addAll(_fmtpParams(mode));
    // Deterministic order: keep the original key order, append new keys at the
    // end. Deterministic SDP means deterministic tests and no spurious re-offers.
    final ordered = <String>[];
    for (final part in existing.split(';')) {
      final key = part.trim().split('=').first.trim();
      if (key.isEmpty || ordered.contains(key)) continue;
      ordered.add(key);
    }
    for (final key in params.keys) {
      if (!ordered.contains(key)) ordered.add(key);
    }
    final rebuilt = ordered
        .map((k) => params[k]!.isEmpty ? k : '$k=${params[k]}')
        .join(';');
    lines[index] = '$prefix$rebuilt';
  }

  static String _fmtpBody(LatencyMode mode) => _fmtpParams(mode).entries
      .map((e) => e.value.isEmpty ? e.key : '${e.key}=${e.value}')
      .join(';');

  /// The Opus parameters that actually control latency and packet-loss repair.
  static Map<String, String> _fmtpParams(LatencyMode mode) {
    return <String, String>{
      // In-band FEC: a lost packet is repaired from the next one instead of
      // forcing the jitter buffer to grow and wait. This is the single biggest
      // quality win on mobile networks.
      'useinbandfec': '1',
      // Discontinuous transmission: silence is not encoded, so a quiet room does
      // not burn bandwidth (and does not build a standing queue).
      'usedtx': mode.useDtx ? '1' : '0',
      // Mono downmix: halving the payload halves the time-on-air per packet.
      'stereo': '0',
      'sprop-stereo': '0',
      // Voice bitrate cap. Higher is not better for intelligibility; it only
      // extends the time to recover from congestion.
      'maxaveragebitrate': '${mode.opusMaxBitrate}',
      // Minimum packetisation time. 10 ms is below libwebrtc's default of 20,
      // which is exactly why `ultra` can shave a frame's worth of delay.
      'minptime': '${mode.opusPtimeMs}',
      // Signal to the far end that this is speech, so it can tune its own
      // decoder/PLC behaviour.
      'cbr': '0',
      'maxplaybackrate': '48000',
      'sprop-maxcapturerate': '48000',
    };
  }

  static void _ensurePtime(List<String> lines, int ptimeMs) {
    // `a=ptime` belongs to the whole m-section, not to the payload. Replace an
    // existing one in place; otherwise insert after the audio m-line.
    final existing = lines.indexWhere((l) => l.startsWith('a=ptime:'));
    if (existing >= 0) {
      lines[existing] = 'a=ptime:$ptimeMs';
      return;
    }
    final mAudio = lines.indexWhere((l) => l.startsWith('m=audio '));
    if (mAudio >= 0) lines.insert(mAudio + 1, 'a=ptime:$ptimeMs');
  }

  static void _addPlayoutDelayHint(List<String> lines, int? jitterTargetMs) {
    // `a=playout-delay` (RFC 8888 extension) asks the receiver for a smaller
    // playout buffer. It is advisory: endpoints that do not implement it ignore
    // the line, so adding it is safe.
    //
    // `max` is the governor's current target rather than a constant, so a room
    // on a clean path asks for a tighter buffer and a room under loss asks for
    // a larger one. `min=0` stays: we never want the far end to hold audio
    // longer than it must.
    final max = (jitterTargetMs ?? 180).clamp(20, 400);
    final hint = 'a=playout-delay:min=0;max=$max';
    final index = lines.indexWhere((l) => l.startsWith('a=playout-delay:'));
    if (index >= 0) {
      // Replace in place so a renegotiation never duplicates the attribute and
      // never leaves two contradictory hints in the same m-section.
      lines[index] = hint;
      return;
    }
    final mAudio = lines.indexWhere((l) => l.startsWith('m=audio '));
    if (mAudio >= 0) lines.insert(mAudio + 1, hint);
  }

  /// The fmtp body written into `a=fmtp:<opus>` — also used by the engine when it
  /// pins Opus through `setCodecPreferences`, so both paths agree.
  static String fmtpLineFor(LatencyMode mode) => _fmtpBody(mode);

  /// Reads back the values [apply] wrote. Used by diagnostics and tests.
  static Map<String, String> readOpusParams(String sdp) {
    final lines = sdp.split(RegExp(r'\r\n|\n'));
    final payload = _opusPayloadType(lines);
    if (payload == null) return const <String, String>{};
    final line = lines.firstWhere(
      (l) => l.startsWith('a=fmtp:$payload '),
      orElse: () => '',
    );
    if (line.isEmpty) return const <String, String>{};
    final body = line.substring(line.indexOf(' ') + 1);
    final out = <String, String>{};
    for (final part in body.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) {
        out[trimmed] = '';
      } else {
        out[trimmed.substring(0, eq)] = trimmed.substring(eq + 1);
      }
    }
    return out;
  }
}
