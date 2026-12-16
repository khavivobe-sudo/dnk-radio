import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/config/app_config.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/config/remote_config.dart';
import 'package:dnk_radio/services/audio/live_audio_engine.dart';
import 'package:dnk_radio/services/audio/livekit_audio_engine.dart';
import 'package:dnk_radio/services/audio/media_engine_adapter.dart'
    show AudioBroadcastMode, AudioDeviceRouter;
import 'package:dnk_radio/services/audio/mic_permission.dart';
import 'package:dnk_radio/services/audio/mic_profile.dart' show VoicePreset;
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

  test('LiveKitAudioEngine studio presets disable DTX, enable RED, and tune capture DSP', () async {
    final socket = SocketClient(clock: ClockSync());
    final router = AudioDeviceRouter();
    final engine = LiveKitAudioEngine(
      socket,
      tokenFetcher: (_) async => null,
      deviceRouter: router,
    );

    // radioWarm default: 64 kbps fullband Opus, dtx=false, red=true, instant mute
    final warmCap = engine.debugBuildCaptureOptions();
    final warmPub = engine.debugBuildPublishOptions();
    expect(warmCap.echoCancellation, true);
    expect(warmCap.noiseSuppression, true);
    expect(warmCap.autoGainControl, true);
    expect(warmCap.highPassFilter, true);
    expect(warmCap.stopAudioCaptureOnMute, false);
    expect(warmPub.dtx, false);
    expect(warmPub.red, true);
    expect(warmPub.encoding?.maxBitrate, 64000);

    // podcastCrisp: 80 kbps, disables AGC + HPF to preserve natural chest warmth
    await engine.setVoicePreset(VoicePreset.podcastCrisp);
    final podCap = engine.debugBuildCaptureOptions();
    final podPub = engine.debugBuildPublishOptions();
    expect(podCap.noiseSuppression, true);
    expect(podCap.autoGainControl, false);
    expect(podCap.highPassFilter, false);
    expect(podPub.dtx, false);
    expect(podPub.red, true);
    expect(podPub.encoding?.maxBitrate, 80000);

    // noisyRoom: 48 kbps fullband speech + full DSP
    await engine.setVoicePreset(VoicePreset.noisyRoom);
    final noisyCap = engine.debugBuildCaptureOptions();
    final noisyPub = engine.debugBuildPublishOptions();
    expect(noisyCap.noiseSuppression, true);
    expect(noisyCap.highPassFilter, true);
    expect(noisyPub.dtx, false);
    expect(noisyPub.red, true);
    expect(noisyPub.encoding?.maxBitrate, 48000);

    // liveSinging / djMusicStereo: 128 kbps stereo, zero NS/AGC/HPF gating
    await engine.setBroadcastMode(AudioBroadcastMode.djMusicStereo);
    final singCap = engine.debugBuildCaptureOptions();
    final singPub = engine.debugBuildPublishOptions();
    expect(singCap.echoCancellation, true);
    expect(singCap.noiseSuppression, false);
    expect(singCap.autoGainControl, false);
    expect(singCap.highPassFilter, false);
    expect(singPub.dtx, false);
    expect(singPub.red, true);
    expect(singPub.encoding?.maxBitrate, 128000);

    // Selected input device routing flows into capture options
    await engine.setAudioInputDevice('usb-headset-42');
    expect(engine.debugBuildCaptureOptions().deviceId, 'usb-headset-42');

    await engine.dispose();
  });

  test('MicPermission.checkStatus and warmUp resolve cleanly without throwing', () async {
    final status = await MicPermission.checkStatus();
    expect(MicPermissionResult.values, contains(status));
    final warm = await MicPermission.warmUp();
    expect(MicPermissionResult.values, contains(warm));
  });
}
