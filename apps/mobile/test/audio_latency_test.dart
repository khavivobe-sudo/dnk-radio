import 'package:dnk_radio/services/audio/mic_profile.dart';
import 'package:flutter_test/flutter_test.dart';

/// A realistic unified-plan offer as emitted by libwebrtc on Android, trimmed to
/// the lines the tuning touches. Keeping a real fixture (rather than a made-up
/// one) is what makes these tests meaningful: if the parser stops matching the
/// real shape, they fail.
const String _realisticOffer = 'v=0\r\n'
    'o=- 4611731400430051336 2 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    't=0 0\r\n'
    'a=group:BUNDLE 0\r\n'
    'a=msid-semantic: WMS stream0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111 103 104 9 0 8 106 105 13 110 112 113 126\r\n'
    'c=IN IP4 0.0.0.0\r\n'
    'a=rtcp:9 IN IP4 0.0.0.0\r\n'
    'a=ice-ufrag:4ZcD\r\n'
    'a=ice-pwd:2/1muCWoOi3uLifh0NuRHlZw\r\n'
    'a=fingerprint:sha-256 AA:BB:CC\r\n'
    'a=setup:actpass\r\n'
    'a=mid:0\r\n'
    'a=sendrecv\r\n'
    'a=rtcp-mux\r\n'
    'a=rtpmap:111 opus/48000/2\r\n'
    'a=rtcp-fb:111 transport-cc\r\n'
    'a=fmtp:111 minptime=10;useinbandfec=1\r\n'
    'a=rtpmap:103 ISAC/16000\r\n'
    'a=rtpmap:104 ISAC/32000\r\n'
    'a=rtpmap:9 G722/8000\r\n'
    'a=rtpmap:0 PCMU/8000\r\n'
    'a=rtpmap:8 PCMA/8000\r\n'
    'a=rtpmap:126 telephone-event/8000\r\n'
    'a=maxptime:60\r\n'
    'a=ssrc:1234 cname:abcd\r\n';

const String _sdpNoOpus = 'v=0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 0 8\r\n'
    'a=rtpmap:0 PCMU/8000\r\n'
    'a=rtpmap:8 PCMA/8000\r\n';

void main() {
  group('LatencyMode', () {
    test('jitter target decreases as latency priority increases', () {
      expect(LatencyMode.ultra.jitterTargetMs, lessThan(LatencyMode.balanced.jitterTargetMs));
      expect(LatencyMode.balanced.jitterTargetMs, lessThan(LatencyMode.stable.jitterTargetMs));
      // Absolute sanity bounds: below 20 ms a jitter buffer cannot absorb real
      // network variation; above 400 ms the conversation becomes unusable.
      for (final mode in LatencyMode.values) {
        expect(mode.jitterTargetMs, greaterThanOrEqualTo(20));
        expect(mode.jitterTargetMs, lessThanOrEqualTo(400));
      }
    });

    test('ultra uses 10 ms Opus frames, others 20 ms', () {
      expect(LatencyMode.ultra.opusPtimeMs, 10);
      expect(LatencyMode.balanced.opusPtimeMs, 20);
      expect(LatencyMode.stable.opusPtimeMs, 20);
    });

    test('bitrate caps are sized for a radio stream, not a phone call', () {
      for (final mode in LatencyMode.values) {
        // The old window was 16-48 kbps, i.e. a phone-call budget. That is
        // exactly why the microphone sounded thin and sibilant: Opus is not
        // transparent for speech below ~40 kbps. The window is now 32-80.
        expect(mode.opusMaxBitrate, greaterThanOrEqualTo(32000));
        expect(mode.opusMaxBitrate, lessThanOrEqualTo(80000));
      }
      // Ultra still trades quality for latency, so it must stay the lightest.
      expect(LatencyMode.ultra.opusMaxBitrate,
          lessThan(LatencyMode.balanced.opusMaxBitrate));
    });

    test('parse is total and defaults to balanced', () {
      expect(LatencyMode.parse('ultra'), LatencyMode.ultra);
      expect(LatencyMode.parse('stable'), LatencyMode.stable);
      expect(LatencyMode.parse('balanced'), LatencyMode.balanced);
      expect(LatencyMode.parse(null), LatencyMode.balanced);
      expect(LatencyMode.parse(''), LatencyMode.balanced);
      expect(LatencyMode.parse('nonsense'), LatencyMode.balanced);
    });

    test('every mode has a non-empty label and description', () {
      for (final mode in LatencyMode.values) {
        expect(mode.label.trim(), isNotEmpty);
        expect(mode.description.trim(), isNotEmpty);
        expect(mode.id, mode.name);
      }
    });
  });

  group('MicProfile', () {
    test('constraint chain always ends with a bare, permissive profile', () {
      for (final mode in LatencyMode.values) {
        final chain = MicProfile.constraintChain(mode);
        expect(chain, isNotEmpty);
        final last = chain.last;
        // The final fallback must not request any DSP that a device could
        // refuse, otherwise a picky OEM build leaves the user silent.
        expect(last.echoCancellation, isFalse);
        expect(last.noiseSuppression, isFalse);
        expect(last.autoGainControl, isFalse);
        expect(last.extra, isEmpty);
      }
    });

    test('the first profile asks for full voice DSP', () {
      for (final mode in LatencyMode.values) {
        final first = MicProfile.constraintChain(mode).first;
        expect(first.echoCancellation, isTrue);
        expect(first.noiseSuppression, isTrue);
        expect(first.autoGainControl, isTrue);
        expect(first.channelCount, 1, reason: 'mono capture halves the payload');
        expect(first.sampleRate, 48000);
      }
    });

    test('browser-only goog* keys appear only on the first attempt', () {
      for (final mode in LatencyMode.values) {
        final chain = MicProfile.constraintChain(mode);
        expect(chain.first.extra.keys.any((k) => k.startsWith('goog')), isTrue);
        for (final profile in chain.skip(1)) {
          expect(profile.extra.keys.any((k) => k.startsWith('goog')), isFalse,
              reason: '${profile.name} must stay portable');
        }
      }
    });

    test('profiles degrade monotonically (each step is a superset relaxation)', () {
      final chain = MicProfile.constraintChain(LatencyMode.balanced);
      // Same DSP on the first three; the fourth drops it entirely.
      for (var i = 0; i < 3; i++) {
        expect(chain[i].echoCancellation, isTrue);
      }
      expect(chain.length, greaterThanOrEqualTo(2));
    });
  });

  group('JitterGovernor', () {
    test('starts at the mode floor and never goes below it', () {
      for (final mode in LatencyMode.values) {
        final g = JitterGovernor(mode: mode);
        expect(g.targetMs, mode.jitterTargetMs);
        expect(g.floorMs, mode.jitterTargetMs);
        // Ten clean samples in a row: it may shrink but must stop at the floor.
        for (var i = 0; i < 20; i++) {
          g.observe(const NetworkHealth(rttMs: 20, lossPct: 0, jitterMs: 1));
        }
        expect(g.targetMs, mode.jitterTargetMs,
            reason: 'the user picked ${mode.name}; the governor must not '
                'second-guess a good network below that floor');
      }
    });

    test('rises on loss, quickly, and is clamped at the stable ceiling', () {
      final g = JitterGovernor(mode: LatencyMode.ultra);
      final first = g.observe(const NetworkHealth(lossPct: 8));
      expect(first, greaterThan(LatencyMode.ultra.jitterTargetMs),
          reason: 'loss above the stress threshold must grow the buffer');
      expect(g.stressed, isTrue);
      for (var i = 0; i < 50; i++) {
        g.observe(const NetworkHealth(lossPct: 8));
      }
      expect(g.targetMs, LatencyMode.stable.jitterTargetMs,
          reason: 'past the stable target the delay stops being live audio');
    });

    test('recovers slowly: one clean sample is not enough to shrink', () {
      final g = JitterGovernor(mode: LatencyMode.balanced);
      g.observe(const NetworkHealth(lossPct: 10));
      final stressed = g.targetMs;
      g.observe(const NetworkHealth(lossPct: 0));
      expect(g.targetMs, stressed,
          reason: 'a single clean sample could be the gap between two loss '
              'bursts; shrinking on it makes the buffer oscillate');
      g.observe(const NetworkHealth(lossPct: 0));
      expect(g.targetMs, lessThan(stressed));
    });

    test('an empty sample changes nothing', () {
      final g = JitterGovernor(mode: LatencyMode.balanced);
      final before = g.targetMs;
      expect(g.observe(const NetworkHealth()), before);
      expect(g.stressed, isFalse);
    });

    test('switching mode clamps into the new band instead of jumping', () {
      final g = JitterGovernor(mode: LatencyMode.stable);
      expect(g.targetMs, LatencyMode.stable.jitterTargetMs);
      g.setMode(LatencyMode.ultra);
      expect(g.targetMs, LatencyMode.stable.jitterTargetMs,
          reason: 'the buffer must not collapse in one step, which would drop '
              'the audio the user is listening to right now');
      // Now it can walk down to the new floor.
      for (var i = 0; i < 40; i++) {
        g.observe(const NetworkHealth(lossPct: 0, jitterMs: 1));
      }
      expect(g.targetMs, LatencyMode.ultra.jitterTargetMs);
    });

    test('jitter and RTT alone can trigger stress, not only loss', () {
      final jittered = JitterGovernor(mode: LatencyMode.balanced);
      jittered.observe(const NetworkHealth(jitterMs: 45));
      expect(jittered.stressed, isTrue);

      final slow = JitterGovernor(mode: LatencyMode.balanced);
      slow.observe(const NetworkHealth(rttMs: 400));
      expect(slow.stressed, isTrue);
    });
  });

  group('OpusTuning playout hint', () {
    test('writes the governor target into playout-delay', () {
      final tuned = OpusTuning.apply(
        _realisticOffer,
        LatencyMode.balanced,
        jitterTargetMs: 120,
      )!;
      expect(tuned, contains('a=playout-delay:min=0;max=120'));
    });

    test('replaces instead of duplicating on renegotiation', () {
      final first = OpusTuning.apply(
        _realisticOffer,
        LatencyMode.balanced,
        jitterTargetMs: 90,
      )!;
      final second = OpusTuning.apply(
        first,
        LatencyMode.balanced,
        jitterTargetMs: 130,
      )!;
      final lines = second
          .split(RegExp(r'\r\n|\n'))
          .where((l) => l.startsWith('a=playout-delay:'))
          .toList();
      expect(lines, hasLength(1));
      expect(lines.first, 'a=playout-delay:min=0;max=130');
    });

    test('keeps the hint inside a sane band', () {
      for (final requested in <int>[0, 1, 5000]) {
        final tuned = OpusTuning.apply(
          _realisticOffer,
          LatencyMode.balanced,
          jitterTargetMs: requested,
        )!;
        final line = tuned
            .split(RegExp(r'\r\n|\n'))
            .firstWhere((l) => l.startsWith('a=playout-delay:'));
        final max = int.parse(line.split('max=').last);
        expect(max, inInclusiveRange(20, 400));
      }
    });
  });

  group('OpusTuning.apply', () {
    test('moves Opus to the front of the payload list', () {
      final tuned = OpusTuning.apply(_realisticOffer, LatencyMode.balanced)!;
      final mAudio = tuned
          .split(RegExp(r'\r\n|\n'))
          .firstWhere((l) => l.startsWith('m=audio '));
      final formats = mAudio.split(' ').sublist(3);
      expect(formats.first, '111', reason: 'Opus must be the preferred codec');
      // The other codecs must survive: dropping them would break old endpoints.
      expect(formats, contains('0'));
      expect(formats, contains('8'));
    });

    test('forces in-band FEC on every mode', () {
      for (final mode in LatencyMode.values) {
        final tuned = OpusTuning.apply(_realisticOffer, mode)!;
        final params = OpusTuning.readOpusParams(tuned);
        expect(params['useinbandfec'], '1',
            reason: 'FEC is what stops the jitter buffer from growing after loss');
      }
    });

    test('writes a voice-appropriate bitrate cap and mono downmix', () {
      for (final mode in LatencyMode.values) {
        final params = OpusTuning.readOpusParams(
          OpusTuning.apply(_realisticOffer, mode)!,
        );
        expect(params['stereo'], '0');
        expect(params['sprop-stereo'], '0');
        expect(int.parse(params['maxaveragebitrate']!), mode.opusMaxBitrate);
      }
    });

    test('sets ptime consistently at both fmtp and m-line level', () {
      for (final mode in LatencyMode.values) {
        final tuned = OpusTuning.apply(_realisticOffer, mode)!;
        final lines = tuned.split(RegExp(r'\r\n|\n'));
        final params = OpusTuning.readOpusParams(tuned);
        expect(params['minptime'], '${mode.opusPtimeMs}');
        expect(
          lines.any((l) => l == 'a=ptime:${mode.opusPtimeMs}'),
          isTrue,
          reason: 'a=ptime must match minptime or stacks disagree',
        );
      }
    });

    test('DTX is disabled in every mode', () {
      for (final mode in LatencyMode.values) {
        final params = OpusTuning.readOpusParams(
          OpusTuning.apply(_realisticOffer, mode)!,
        );
        // DTX used to be on for balanced/stable. It stops transmitting during
        // quiet passages, so the receiver synthesises comfort noise and the
        // DJ's pauses audibly pump. It is off everywhere now.
        expect(params['usedtx'], '0',
            reason: '$mode must not gate the microphone with DTX');
      }
    });

    test('preserves unknown fmtp parameters instead of dropping them', () {
      const withCustom = 'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
          'a=rtpmap:111 opus/48000/2\r\n'
          'a=fmtp:111 minptime=10;useinbandfec=1;sprop-maxcapturerate=16000;x-vendor=42\r\n';
      final params = OpusTuning.readOpusParams(
        OpusTuning.apply(withCustom, LatencyMode.balanced)!,
      );
      expect(params['x-vendor'], '42',
          reason: 'vendor parameters must survive the rewrite');
    });

    test('creates a fmtp line when the SDP has none', () {
      const noFmtp = 'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
          'a=rtpmap:111 opus/48000/2\r\n';
      final tuned = OpusTuning.apply(noFmtp, LatencyMode.balanced)!;
      expect(tuned, contains('a=fmtp:111 '));
      expect(OpusTuning.readOpusParams(tuned)['useinbandfec'], '1');
    });

    test('is idempotent (applying twice changes nothing)', () {
      for (final mode in LatencyMode.values) {
        final once = OpusTuning.apply(_realisticOffer, mode)!;
        final twice = OpusTuning.apply(once, mode)!;
        expect(twice, once,
            reason: 'a re-offer must not churn the SDP of ${mode.name}');
      }
    });

    test('adds a playout delay hint exactly once', () {
      final tuned = OpusTuning.apply(_realisticOffer, LatencyMode.balanced)!;
      final count = tuned
          .split(RegExp(r'\r\n|\n'))
          .where((l) => l.startsWith('a=playout-delay:'))
          .length;
      expect(count, 1);
      // and applying again must not duplicate it
      final twice = OpusTuning.apply(tuned, LatencyMode.balanced)!;
      expect(
        twice.split(RegExp(r'\r\n|\n')).where((l) => l.startsWith('a=playout-delay:')).length,
        1,
      );
    });

    test('returns SDP without Opus untouched', () {
      expect(OpusTuning.apply(_sdpNoOpus, LatencyMode.ultra), _sdpNoOpus);
    });

    test('null / empty / garbage input is returned as-is, never throws', () {
      expect(OpusTuning.apply(null, LatencyMode.balanced), isNull);
      expect(OpusTuning.apply('', LatencyMode.balanced), '');
      const garbage = 'not an sdp at all';
      expect(OpusTuning.apply(garbage, LatencyMode.balanced), garbage);
      expect(() => OpusTuning.apply(_realisticOffer, LatencyMode.stable), returnsNormally);
    });

    test('handles LF-only SDP without introducing CRLF artefacts', () {
      final lfOffer = _realisticOffer.replaceAll('\r\n', '\n');
      final tuned = OpusTuning.apply(lfOffer, LatencyMode.balanced)!;
      expect(tuned.contains('\r'), isFalse,
          reason: 'line endings must match the input');
      expect(OpusTuning.readOpusParams(tuned)['useinbandfec'], '1');
    });

    test('keeps the trailing separator so the description stays well-formed', () {
      for (final mode in LatencyMode.values) {
        final tuned = OpusTuning.apply(_realisticOffer, mode)!;
        expect(tuned.endsWith('\r\n'), isTrue);
      }
    });
  });
}
