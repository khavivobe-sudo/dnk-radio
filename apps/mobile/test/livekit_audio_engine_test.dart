import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/config/app_config.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/config/remote_config.dart';
import 'package:dnk_radio/services/audio/live_audio_engine.dart';
import 'package:dnk_radio/services/audio/livekit_audio_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LiveKitAudioEngine throws AudioEngineException when tokenFetcher returns null', () async {
    final socket = SocketClient(clock: ClockSync());
    final engine = LiveKitAudioEngine(
      socket,
      tokenFetcher: (_) async => null,
    );

    await expectLater(
      engine.connect(
        roomId: 'room-1',
        selfUserId: 'user-1',
        publisherIds: const ['dj-1'],
      ),
      throwsA(isA<AudioEngineException>()),
    );
    expect(engine.state, AudioEngineState.failed);

    await engine.dispose();
    // Dispose must be idempotent.
    await engine.dispose();
  });

  test('LiveKitAudioEngine clamps peer volume and applies remote config feature flags', () async {
    final socket = SocketClient(clock: ClockSync());
    final engine = LiveKitAudioEngine(
      socket,
      tokenFetcher: (_) async => const LiveKitTokenInfo(
        url: 'wss://example.livekit.cloud',
        token: 'tok',
        canPublish: false,
      ),
    );

    await engine.setPeerVolume('peer-1', 2.4);
    expect(engine.peerVolume('peer-1'), 1.0);
    await engine.setPeerVolume('peer-1', -0.5);
    expect(engine.peerVolume('peer-1'), 0.0);

    final flags = FeatureFlags();
    applyRemoteConfig(<String, Object?>{
      'features': <String, Object?>{'livekit': true, 'decree147': false},
    }, flags);
    expect(AppConfig.useLiveKit, true);
    expect(AppConfig.useDecree147, false);

    await engine.dispose();
  });
}
