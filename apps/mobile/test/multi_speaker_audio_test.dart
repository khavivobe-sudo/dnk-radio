import 'package:dnk_radio/services/audio/live_audio_engine.dart';
import 'package:dnk_radio/services/audio/media_engine_adapter.dart';
import 'package:dnk_radio/services/audio/mic_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PerfectNegotiationLogic — glare & mesh pruning', () {
    test('deterministic polite & initialOfferer roles never both claim polite', () {
      const pairs = <(String, String)>[
        ('user_a', 'user_b'),
        ('dj_01', 'guest_99'),
        ('uuid-1111', 'uuid-ffff'),
      ];
      for (final (a, b) in pairs) {
        final aPolite = PerfectNegotiationLogic.isPolite(selfUserId: a, peerUserId: b);
        final bPolite = PerfectNegotiationLogic.isPolite(selfUserId: b, peerUserId: a);
        expect(aPolite != bPolite, isTrue, reason: 'exactly one side must be polite');

        final aOfferer = PerfectNegotiationLogic.isInitialOfferer(selfUserId: a, peerUserId: b);
        final bOfferer = PerfectNegotiationLogic.isInitialOfferer(selfUserId: b, peerUserId: a);
        expect(aOfferer != bOfferer, isTrue, reason: 'exactly one initial offerer');
        expect(aOfferer, !aPolite, reason: 'initial offerer is impolite, responder is polite');
      }
    });

    test('impolite peer ignores colliding offer; polite peer rolls back and accepts', () {
      // Simultaneous offer collision (makingOffer == true)
      expect(
        PerfectNegotiationLogic.shouldIgnoreIncomingOffer(
          polite: false,
          makingOffer: true,
          signalingStable: true,
          settingRemoteAnswerPending: false,
        ),
        isTrue,
      );
      expect(
        PerfectNegotiationLogic.shouldIgnoreIncomingOffer(
          polite: true,
          makingOffer: true,
          signalingStable: true,
          settingRemoteAnswerPending: false,
        ),
        isFalse,
      );
      // Collision while setting remote answer
      expect(
        PerfectNegotiationLogic.shouldIgnoreIncomingOffer(
          polite: false,
          makingOffer: false,
          signalingStable: true,
          settingRemoteAnswerPending: true,
        ),
        isTrue,
      );
      // No collision when stable -> impolite accepts cleanly
      expect(
        PerfectNegotiationLogic.shouldIgnoreIncomingOffer(
          polite: false,
          makingOffer: false,
          signalingStable: true,
          settingRemoteAnswerPending: false,
        ),
        isFalse,
      );
    });

    test('passive listeners prune listener-to-listener PeerConnections', () {
      final wanted = PerfectNegotiationLogic.computeWantedMeshPeers(
        selfUserId: 'listener_1',
        selfIsSpeaker: false,
        selfMicOn: false,
        publishers: const <String>{'dj', 'guest_1'},
        serverPeers: const <String>{'dj', 'guest_1', 'listener_2', 'listener_3', 'listener_4'},
        speakerPeers: const <String>{'dj', 'guest_1'},
        hasRoleMetadata: true,
      );
      expect(wanted, equals(<String>{'dj', 'guest_1'}));
      expect(wanted.contains('listener_2'), isFalse);
      expect(wanted.contains('listener_3'), isFalse);
    });

    test('seated speaker connects to ALL other speakers AND all listeners', () {
      final wanted = PerfectNegotiationLogic.computeWantedMeshPeers(
        selfUserId: 'guest_1',
        selfIsSpeaker: true,
        selfMicOn: true,
        publishers: const <String>{'dj', 'guest_2'},
        serverPeers: const <String>{'dj', 'guest_2', 'listener_1', 'listener_2'},
        speakerPeers: const <String>{'dj', 'guest_2'},
        hasRoleMetadata: true,
      );
      expect(wanted, equals(<String>{'dj', 'guest_2', 'listener_1', 'listener_2'}));
    });
  });

  group('VoicePreset & Fullband Opus + RED/FEC SDP tuning', () {
    test('all 4 studio vocal presets have valid capture chains and bitrates', () {
      for (final preset in VoicePreset.values) {
        expect(preset.label, isNotEmpty);
        expect(preset.subtitle, isNotEmpty);
        expect(preset.targetBitrate, inInclusiveRange(48000, 128000));
        final chain = preset.buildChain(LatencyMode.balanced);
        expect(chain, isNotEmpty);
        expect(chain.last.echoCancellation, isFalse);
        expect(chain.last.noiseSuppression, isFalse);
        expect(chain.last.autoGainControl, isFalse);
      }
      expect(VoicePreset.liveSinging.isStereoMusic, isTrue);
      expect(VoicePreset.radioWarm.isStereoMusic, isFalse);
      expect(VoicePreset.parse('podcastCrisp'), VoicePreset.podcastCrisp);
      expect(VoicePreset.parse('invalid'), VoicePreset.radioWarm);
    });

    test('DualModeOpusSdpTransformer supports custom speech bitrate + usedtx=0 with RED 63', () {
      const sdp = 'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111 63 0\r\n'
          'a=rtpmap:111 opus/48000/2\r\n'
          'a=rtpmap:63 red/48000/2\r\n';
      final speech64 = DualModeOpusSdpTransformer.transform(
        sdp,
        AudioBroadcastMode.speechMono,
        maxBitrate: 64000,
        useDtx: false,
      );
      expect(speech64, contains('m=audio 9 UDP/TLS/RTP/SAVPF 63 111 0'));
      expect(speech64, contains('useinbandfec=1'));
      expect(speech64, contains('usedtx=0'));
      expect(speech64, contains('maxplaybackrate=48000'));
      expect(speech64, contains('sprop-maxcapturerate=48000'));
      expect(speech64, contains('maxaveragebitrate=64000'));
      expect(speech64, contains('a=fmtp:63 111/111'));
    });
  });
}
