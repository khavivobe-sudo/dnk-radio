import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show Helper;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../core/api/api_client.dart';
import '../../core/api/socket_client.dart';
import '../../core/platform/web_platform_bridge.dart';
import 'audio_level_monitor.dart';
import 'live_audio_engine.dart';
import 'media_engine_adapter.dart' show AudioBroadcastMode, AudioDeviceRouter;
import 'mic_profile.dart';

/// Audio-only LiveKit Cloud SFU engine implementing [LiveAudioEngine].
///
/// Cost & quality profile:
/// - **Zero AI / Zero Video / Zero DataChannel**: `adaptiveStream: false`,
///   `dynacast: false`, microphone audio only.
/// - **Studio Speech Mono** (`radioWarm` 64 kbps, `podcastCrisp` 80 kbps,
///   `noisyRoom` 48 kbps): Fullband 48 kHz Opus with `dtx: false` (zero swallowed
///   syllables / comfort-noise pumping) + `red: true` (packet-loss resilience).
/// - **DJ Music Stereo** (`djMusicStereo` / `liveSinging`): 128 kbps Stereo
///   Opus (`presetMusicHighQualityStereo`) with `dtx: false` + `red: true`.
class LiveKitAudioEngine implements LiveAudioEngine {
  LiveKitAudioEngine(
    this._socket, {
    required this._tokenFetcher,
    int jitterTargetMs = 90,
    this._latencyMode = LatencyMode.balanced,
    this._reconnectPolicy = const ReconnectPolicy(),
    this._deviceRouter,
    this._roomFactory,
  }) : _jitterTargetMs = jitterTargetMs.clamp(0, 2000);

  final SocketClient _socket;
  final Future<LiveKitTokenInfo?> Function(String roomId) _tokenFetcher;
  final ReconnectPolicy _reconnectPolicy;
  final AudioDeviceRouter? _deviceRouter;
  final lk.Room Function(lk.RoomOptions options)? _roomFactory;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _roomListener;
  Timer? _levelTimer;
  Timer? _volumeRampTimer;
  Timer? _tokenRefreshTimer;
  Timer? _reconnectTimer;
  LiveAudioEngine? _previewDelegate;

  Future<void> _opChain = Future<void>.value();

  String? _roomId;
  String? _selfUserId;
  LiveKitTokenInfo? _latestTokenInfo;
  bool _selfIsSpeaker = false;
  bool _micOn = false;
  bool _outputMuted = false;
  bool _speakerOn = true;
  double _outputVolume = 1.0;
  double _micGain = 1.0;
  int _jitterTargetMs;
  LatencyMode _latencyMode;
  AudioBroadcastMode _broadcastMode = AudioBroadcastMode.speechMono;
  VoicePreset _voicePreset = VoicePreset.radioWarm;
  VoicePreset? _publishedPreset;
  bool _pushToTalkEnabled = false;
  bool _pushToTalkPressed = false;
  bool _needsAudioPlaybackGesture = false;
  bool _intentionalDisconnect = false;
  bool _disposed = false;
  bool _disposing = false;
  int _retryCount = 0;

  final Map<String, double> _peerVolumes = <String, double>{};
  final Set<String> _publishers = <String>{};

  AudioEngineState _state = AudioEngineState.idle;
  final StreamController<AudioEngineState> _stateCtrl =
      StreamController<AudioEngineState>.broadcast();

  double _level = 0.0;
  double _micLevel = 0.0;
  double _lastEmittedRoomLevel = -1.0;
  void Function(double level)? _levelSink;
  void Function(double level)? _audioLevelSink;
  void Function(Map<String, double> levels)? _peerLevelSink;
  void Function(bool needed)? onAudioGestureNeededChanged;
  void Function(bool micOn)? onMicStateChanged;
  Map<String, double> _lastPeerLevels = const <String, double>{};
  AudioLevelMonitor? _levels;

  @override
  void Function()? onPermanentFailure;

  Future<T> _enqueueOp<T>(Future<T> Function() fn) {
    final completer = Completer<T>();
    _opChain = _opChain.then((_) async {
      try {
        final value = await fn();
        if (!completer.isCompleted) completer.complete(value);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  @override
  AudioEngineState get state => _state;

  @override
  Stream<AudioEngineState> get stateStream => _stateCtrl.stream;

  @override
  bool get micOn => _micOn;

  @override
  bool get connected =>
      _socket.isConnected &&
      _state == AudioEngineState.live &&
      _room?.connectionState == lk.ConnectionState.connected;

  @override
  double? get rttMs => null;

  @override
  double? get latencyEstimateMs => null;

  @override
  int get peers => _room?.remoteParticipants.length ?? 0;

  @override
  int get connectedPeers => _room?.remoteParticipants.length ?? 0;

  @override
  int get retryCount => _retryCount;

  @override
  bool get isRetryScheduled =>
      _reconnectTimer != null || _state == AudioEngineState.reconnecting;

  @override
  ReconnectPolicy get reconnectPolicy => _reconnectPolicy;

  @override
  int get maxReconnectAttempts => _reconnectPolicy.maxAttempts;

  @override
  List<Duration> get reconnectBackoff => _reconnectPolicy.backoff;

  @override
  bool get outputMuted => _outputMuted;

  @override
  bool get speakerOn => _speakerOn;

  @override
  bool get speakerSwitchSupported => !kIsWeb;

  @override
  double get outputVolume => _outputVolume;

  @override
  String? get selfUserId => _selfUserId;

  @override
  String? get roomId => _roomId;

  @override
  int get jitterTargetMs => _jitterTargetMs;

  @override
  LatencyMode get latencyMode => _latencyMode;

  @override
  int get adaptiveJitterTargetMs => _jitterTargetMs;

  @override
  bool get networkStressed => false;

  @override
  AudioBroadcastMode get broadcastMode => _broadcastMode;

  @override
  VoicePreset get voicePreset => _voicePreset;

  @override
  double get micGain => _micGain;

  @override
  bool get pushToTalkEnabled => _pushToTalkEnabled;

  @override
  bool get pushToTalkPressed => _pushToTalkPressed;

  /// True on Web when browser autoplay policy paused remote audio until tapped.
  bool get needsUserGestureForAudio => kIsWeb && _needsAudioPlaybackGesture;

  /// Unlocks Web audio playback after a user tap/click.
  Future<void> resumeAudio() async {
    final room = _room;
    if (room == null) return;
    if (kIsWeb) {
      final unlocked = await WebPlatformBridge.unlockLiveKitAudio();
      try {
        await room.startAudio();
      } catch (_) {}
      _setAudioGestureNeeded(!unlocked);
      await _applyOutputVolume();
      return;
    }
    try {
      await room.startAudio();
      _setAudioGestureNeeded(!room.canPlaybackAudio);
    } catch (_) {}
  }

  void _setAudioGestureNeeded(bool needed) {
    final v = kIsWeb && needed;
    if (_needsAudioPlaybackGesture == v) return;
    _needsAudioPlaybackGesture = v;
    onAudioGestureNeededChanged?.call(v);
  }

  @override
  double get audioLevel => _level;

  @override
  double get micLevel => _micLevel;

  @override
  AudioLevelMonitor get levels => _levels ??= AudioLevelMonitor(
        tickInterval: const Duration(milliseconds: 250),
      );

  @override
  set levelSink(void Function(double level)? sink) {
    _levelSink = sink;
    _previewDelegate?.levelSink = sink;
    if (sink != null) sink(_micLevel);
  }

  @override
  set audioLevelSink(void Function(double level)? sink) {
    _audioLevelSink = sink;
    if (sink != null) {
      _lastEmittedRoomLevel = _level;
      sink(_level);
    }
  }

  @override
  set peerLevelSink(void Function(Map<String, double> levels)? sink) {
    _peerLevelSink = sink;
    if (sink != null) {
      _levels ??= AudioLevelMonitor(
        tickInterval: const Duration(milliseconds: 250),
      );
      sink(_lastPeerLevels);
    }
  }

  @override
  List<PeerAudioDiagnostic> get peerDiagnostics {
    final room = _room;
    if (room == null) return const <PeerAudioDiagnostic>[];
    return room.remoteParticipants.values
        .map(
          (p) => PeerAudioDiagnostic(
            userId: p.identity,
            connected: true,
            micOn: p.isMicrophoneEnabled(),
            isSpeaker: p.permissions.canPublish || _publishers.contains(p.identity),
            localVolume: peerVolume(p.identity),
          ),
        )
        .toList(growable: false);
  }

  void _setState(AudioEngineState next) {
    if (_disposed || _state == next) return;
    _state = next;
    if (!_stateCtrl.isClosed) _stateCtrl.add(next);
  }

  String? _selectedInputDeviceId;

  /// Explicitly updates the preferred capture device ID and restarts mic if live.
  Future<void> setAudioInputDevice(String? deviceId) => _enqueueOp(() async {
        final normalized = (deviceId ?? '').trim();
        _selectedInputDeviceId = normalized.isEmpty ? null : normalized;
        await _restartMicInternal();
      });

  @visibleForTesting
  lk.AudioCaptureOptions debugBuildCaptureOptions() => _buildCaptureOptions();

  @visibleForTesting
  lk.AudioPublishOptions debugBuildPublishOptions() => _buildPublishOptions();

  String? _effectiveCaptureDeviceId() {
    if (_selectedInputDeviceId != null) return _selectedInputDeviceId;
    // On Android, `AudioDeviceRouter.selectedInputDeviceId` is an AudioManager
    // communication device ID routed via `setCommunicationDevice()`, NOT a
    // WebRTC `sourceId`. Passing it into `getUserMedia` breaks Android capture.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return null;
    }
    return _deviceRouter?.selectedInputDeviceId;
  }

  lk.AudioCaptureOptions _buildCaptureOptions() {
    final musicStereo = _broadcastMode == AudioBroadcastMode.djMusicStereo ||
        _voicePreset == VoicePreset.liveSinging;
    final preferredDevice = _effectiveCaptureDeviceId();
    if (musicStereo) {
      return lk.AudioCaptureOptions(
        deviceId: preferredDevice,
        echoCancellation: true,
        noiseSuppression: false,
        autoGainControl: false,
        highPassFilter: false,
        voiceIsolation: false,
        typingNoiseDetection: false,
        stopAudioCaptureOnMute: false,
      );
    }
    if (_voicePreset == VoicePreset.podcastCrisp) {
      return lk.AudioCaptureOptions(
        deviceId: preferredDevice,
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: false,
        highPassFilter: false,
        voiceIsolation: true,
        typingNoiseDetection: true,
        stopAudioCaptureOnMute: false,
      );
    }
    if (_voicePreset == VoicePreset.noisyRoom) {
      return lk.AudioCaptureOptions(
        deviceId: preferredDevice,
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
        highPassFilter: true,
        voiceIsolation: true,
        typingNoiseDetection: true,
        stopAudioCaptureOnMute: false,
      );
    }
    // radioWarm: balanced warm broadcast voice
    return lk.AudioCaptureOptions(
      deviceId: preferredDevice,
      echoCancellation: true,
      noiseSuppression: true,
      autoGainControl: true,
      highPassFilter: true,
      voiceIsolation: true,
      typingNoiseDetection: true,
      stopAudioCaptureOnMute: false,
    );
  }

  lk.AudioPublishOptions _buildPublishOptions() {
    final musicStereo = _broadcastMode == AudioBroadcastMode.djMusicStereo ||
        _voicePreset == VoicePreset.liveSinging;
    if (musicStereo) {
      return lk.AudioPublishOptions(
        dtx: false,
        red: true,
        encoding: lk.AudioEncoding.presetMusicHighQualityStereo.copyWith(
          bitratePriority: lk.Priority.high,
          networkPriority: lk.Priority.high,
        ),
      );
    }
    if (_voicePreset == VoicePreset.podcastCrisp) {
      return const lk.AudioPublishOptions(
        dtx: false,
        red: true,
        encoding: lk.AudioEncoding(
          maxBitrate: 80000,
          bitratePriority: lk.Priority.high,
          networkPriority: lk.Priority.high,
        ),
      );
    }
    if (_voicePreset == VoicePreset.noisyRoom) {
      return lk.AudioPublishOptions(
        dtx: false,
        red: true,
        encoding: lk.AudioEncoding.presetMusic.copyWith(
          bitratePriority: lk.Priority.high,
        ),
      );
    }
    // radioWarm (default): rich 64 kbps fullband Opus without comfort-noise pumping
    return const lk.AudioPublishOptions(
      dtx: false,
      red: true,
      encoding: lk.AudioEncoding(
        maxBitrate: 64000,
        bitratePriority: lk.Priority.high,
      ),
    );
  }

  lk.RoomOptions _buildRoomOptions() => lk.RoomOptions(
        adaptiveStream: false,
        dynacast: false,
        stopLocalTrackOnUnpublish: true,
        defaultAudioCaptureOptions: _buildCaptureOptions(),
        defaultAudioPublishOptions: _buildPublishOptions(),
        defaultAudioOutputOptions: lk.AudioOutputOptions(speakerOn: _speakerOn),
      );

  Future<LiveKitTokenInfo?> _refreshToken({bool scheduleNext = true}) async {
    final roomId = _roomId;
    if (_disposed || roomId == null) return null;
    final info = await _tokenFetcher(roomId);
    if (info != null && info.token.isNotEmpty && info.url.isNotEmpty) {
      _latestTokenInfo = info;
      if (scheduleNext) _scheduleTokenRefresh(info.expiresInSec);
    }
    return info;
  }

  void _scheduleTokenRefresh(int expiresInSec) {
    _tokenRefreshTimer?.cancel();
    if (_disposed || _disposing) return;
    final delaySec = (expiresInSec - 120).clamp(60, 3600);
    _tokenRefreshTimer = Timer(Duration(seconds: delaySec), () {
      unawaited(_refreshToken(scheduleNext: true));
    });
  }

  @override
  Future<void> connect({
    required String roomId,
    required String selfUserId,
    required List<String> publisherIds,
    bool isSelfSpeaker = false,
    bool preferInitiator = false,
  }) =>
      _enqueueOp(() async {
        if (_disposed) return;
        _roomId = roomId;
        _selfUserId = selfUserId;
        _selfIsSpeaker = isSelfSpeaker;
        _publishers
          ..clear()
          ..addAll(publisherIds);
        _setState(AudioEngineState.connecting);

        final tokenInfo = await _refreshToken(scheduleNext: true);
        if (_disposed) return;
        if (tokenInfo == null || tokenInfo.token.isEmpty || tokenInfo.url.isEmpty) {
          _setState(AudioEngineState.failed);
          throw AudioEngineException('RTC_FAILED', 'Không lấy được LiveKit token');
        }

        await _connectRoomWithToken(tokenInfo, restoreMic: false);
      });

  Future<void> _teardownRoomOnly() async {
    _intentionalDisconnect = true;
    final listener = _roomListener;
    _roomListener = null;
    if (listener != null) {
      try {
        await listener.dispose();
      } catch (_) {}
    }
    final oldRoom = _room;
    _room = null;
    _publishedPreset = null;
    if (oldRoom != null) {
      try {
        await oldRoom.disconnect().timeout(const Duration(seconds: 2));
      } catch (_) {}
      try {
        await oldRoom.dispose().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    _intentionalDisconnect = false;
  }

  Future<void> _connectRoomWithToken(
    LiveKitTokenInfo tokenInfo, {
    required bool restoreMic,
  }) async {
    await _teardownRoomOnly();
    if (_disposed) return;

    final options = _buildRoomOptions();
    final room = _roomFactory?.call(options) ?? lk.Room(roomOptions: options);
    _room = room;
    _attachRoomListener(room);

    await room.connect(
      tokenInfo.url,
      tokenInfo.token,
      connectOptions: const lk.ConnectOptions(autoSubscribe: true),
    );
    if (_disposed) {
      await _teardownRoomOnly();
      return;
    }

    if (!kIsWeb) {
      try {
        await lk.AudioManager.instance
            .setSpeakerOutputPreferred(_speakerOn, force: _speakerOn);
      } catch (_) {}
    } else {
      // Do NOT call `room.startAudio()` blindly on connect: livekit_client's
      // `_audioContext` is suspended before a gesture, which falsely flips
      // `room.canPlaybackAudio` to `false`. Instead rely on live `AudioPlaybackFailed`
      // events or direct `<audio>` playback checks.
      _setAudioGestureNeeded(!room.canPlaybackAudio);
    }

    _retryCount = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _setState(AudioEngineState.live);
    _startLevelLoop();
    await _applyOutputVolume();

    if (restoreMic &&
        !_disposed &&
        (_selfIsSpeaker || tokenInfo.canPublish)) {
      try {
        await _startMicDirect();
      } catch (_) {
        if (_micOn) {
          _micOn = false;
          onMicStateChanged?.call(false);
        }
      }
    }
  }

  void _attachRoomListener(lk.Room room) {
    _roomListener?.dispose();
    final listener = room.createListener();
    _roomListener = listener;

    listener
      ..on<lk.RoomReconnectingEvent>((_) {
        _retryCount++;
        _setState(AudioEngineState.reconnecting);
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        _retryCount = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _setState(AudioEngineState.live);
        unawaited(_applyOutputVolume());
        if (!kIsWeb) {
          unawaited(
            lk.AudioManager.instance
                .setSpeakerOutputPreferred(_speakerOn, force: _speakerOn)
                .catchError((Object _) {}),
          );
        }
        if (_micOn &&
            _selfIsSpeaker &&
            room.localParticipant?.getTrackPublicationBySource(lk.TrackSource.microphone) ==
                null) {
          unawaited(startMic().catchError((Object _) {}));
        }
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (_disposed || _disposing || _intentionalDisconnect) return;
        _scheduleBackoffReconnect();
      })
      ..on<lk.AudioPlaybackStatusChanged>((event) {
        _setAudioGestureNeeded(!event.isPlaying);
      })
      ..on<lk.TrackSubscribedEvent>((event) {
        if (event.track is lk.RemoteAudioTrack) {
          unawaited(_applyOutputVolume());
          if (kIsWeb && !_needsAudioPlaybackGesture) {
            unawaited(
              WebPlatformBridge.unlockLiveKitAudio().then((unlocked) {
                if (!_disposed && !unlocked) {
                  _setAudioGestureNeeded(true);
                }
              }),
            );
          }
        }
      })
      ..on<lk.TrackMutedEvent>((event) {
        if (event.participant is lk.LocalParticipant &&
            event.publication.source == lk.TrackSource.microphone) {
          if (_micOn) {
            _micOn = false;
            onMicStateChanged?.call(false);
          }
        }
      })
      ..on<lk.TrackUnmutedEvent>((event) {
        if (event.participant is lk.LocalParticipant &&
            event.publication.source == lk.TrackSource.microphone) {
          if (!_micOn && _selfIsSpeaker) {
            _micOn = true;
            onMicStateChanged?.call(true);
          }
        }
      })
      ..on<lk.LocalTrackUnpublishedEvent>((event) {
        if (event.publication.source == lk.TrackSource.microphone) {
          _publishedPreset = null;
          if (_micOn) {
            _micOn = false;
            onMicStateChanged?.call(false);
          }
        }
      });
  }

  void _scheduleBackoffReconnect() {
    if (_disposed || _disposing || _intentionalDisconnect) return;
    if (_reconnectTimer != null) return;
    if (_reconnectPolicy.isExhausted(_retryCount)) {
      _setState(AudioEngineState.failed);
      onPermanentFailure?.call();
      return;
    }
    _retryCount++;
    _setState(AudioEngineState.reconnecting);
    final delay = _reconnectPolicy.delayForAttempt(_retryCount);
    _reconnectTimer = Timer(delay, () async {
      _reconnectTimer = null;
      if (_disposed || _disposing) return;
      try {
        await reconnectToLiveEdge();
      } catch (_) {
        _scheduleBackoffReconnect();
      }
    });
  }

  @override
  Future<void> setPublishers(List<String> publisherIds) async {
    _publishers
      ..clear()
      ..addAll(publisherIds);
  }

  /// Marks engine failed if an outer retry controller exhausts connection attempts.
  void markFailed() => _setState(AudioEngineState.failed);

  /// Waits up to 2s for `ParticipantPermissionsUpdatedEvent` granting `canPublish`,
  /// falling back to a clean reconnect so the server mints a publisher token.
  Future<bool> _ensureCanPublish() async {
    final room = _room;
    if (_disposed || room == null) return false;
    if (room.localParticipant?.permissions.canPublish == true) return true;

    final completer = Completer<bool>();
    final listener = room.createListener();
    listener.on<lk.ParticipantPermissionsUpdatedEvent>((event) {
      if (event.participant.identity == room.localParticipant?.identity &&
          event.permissions.canPublish &&
          !completer.isCompleted) {
        completer.complete(true);
      }
    });
    var granted = false;
    try {
      granted = await completer.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => room.localParticipant?.permissions.canPublish == true,
      );
    } finally {
      await listener.dispose();
    }
    if (granted || _disposed) return granted;

    try {
      await _reconnectInternal();
    } catch (_) {}
    return _room?.localParticipant?.permissions.canPublish == true;
  }

  @override
  Future<void> setSelfSpeaker(bool isSpeaker) => _enqueueOp(() async {
        if (_disposed) return;
        if (_selfIsSpeaker == isSpeaker) {
          if (!isSpeaker) {
            await _unpublishMicTrack();
            return;
          }
          if (_room?.localParticipant?.permissions.canPublish == true) {
            return;
          }
        }
        _selfIsSpeaker = isSpeaker;
        await _refreshToken(scheduleNext: true);
        if (_disposed) return;
        if (isSpeaker) {
          await _ensureCanPublish();
        } else {
          await _unpublishMicTrack();
        }
      });

  Future<void> _unpublishMicTrack() async {
    _micOn = false;
    final lp = _room?.localParticipant;
    if (lp == null) return;
    final pubs = lp.audioTrackPublications.toList(growable: false);
    for (final pub in pubs) {
      try {
        await lp.removePublishedTrack(pub.sid);
      } catch (_) {}
    }
    _publishedPreset = null;
  }

  @override
  Future<void> startMic() => _enqueueOp(() => _startMicDirect());

  Future<void> _startMicDirect() async {
    if (_disposed) return;
    final room = _room;
    if (room == null) {
      throw AudioEngineException('RTC_FAILED', 'Phòng LiveKit chưa sẵn sàng');
    }
    if (room.localParticipant?.permissions.canPublish != true) {
      await _refreshToken(scheduleNext: true);
    }
    final canPub = await _ensureCanPublish();
    if (_disposed) return;
    if (!canPub) {
      throw AudioEngineException('RTC_FAILED', 'Chưa nhận được quyền phát micro trên LiveKit');
    }
    final activeRoom = _room;
    if (activeRoom == null) {
      throw AudioEngineException('RTC_FAILED', 'Phòng LiveKit chưa sẵn sàng');
    }
    final lp = activeRoom.localParticipant;
    if (lp == null) {
      throw AudioEngineException('RTC_FAILED', 'Chưa có kết nối phiên LiveKit');
    }
    try {
      final existingPub = lp.getTrackPublicationBySource(lk.TrackSource.microphone);
      final existingTrack = existingPub?.track;
      if (existingPub != null &&
          _publishedPreset == _voicePreset &&
          existingTrack != null &&
          existingTrack.isActive) {
        if (existingPub.muted) {
          await existingPub.unmute(stopOnMute: false);
        }
        existingTrack.mediaStreamTrack.enabled =
            !_pushToTalkEnabled || _pushToTalkPressed;
      } else {
        if (existingPub != null) {
          await lp.removePublishedTrack(existingPub.sid);
          _publishedPreset = null;
        }
        final track = await lk.LocalAudioTrack.create(_buildCaptureOptions());
        await lp.publishAudioTrack(
          track,
          publishOptions: _buildPublishOptions(),
        );
        _publishedPreset = _voicePreset;
      }
      _micOn = true;
      if (_pushToTalkEnabled) {
        _setLocalTracksEnabled(_pushToTalkPressed);
      }
    } catch (e) {
      final msg = '$e'.toLowerCase();
      if (msg.contains('permission') || msg.contains('denied') || msg.contains('notallowed')) {
        throw AudioEngineException('MIC_PERMISSION_DENIED', 'Quyền micro bị từ chối');
      }
      throw AudioEngineException('MIC_UNAVAILABLE', 'Không mở được micro: $e');
    }
  }

  @override
  Future<void> stopMic() => _enqueueOp(() async {
        _micOn = false;
        final lp = _room?.localParticipant;
        if (lp == null) return;
        try {
          await lp.setMicrophoneEnabled(
            false,
            audioCaptureOptions: _buildCaptureOptions(),
          );
        } catch (_) {}
        _setLocalTracksEnabled(false);
      });

  @override
  void setPushToTalkMode(bool enabled) {
    _pushToTalkEnabled = enabled;
    _pushToTalkPressed = false;
    _setLocalTracksEnabled(enabled ? false : _micOn);
  }

  @override
  void setPushToTalkPressed(bool pressed) {
    if (!_pushToTalkEnabled || !_micOn) return;
    _pushToTalkPressed = pressed;
    _setLocalTracksEnabled(pressed);
  }

  void _setLocalTracksEnabled(bool enabled) {
    final pubs = _room?.localParticipant?.audioTrackPublications ?? const [];
    for (final pub in pubs) {
      final track = pub.track;
      if (track != null) {
        track.mediaStreamTrack.enabled = enabled;
      }
    }
  }

  @override
  double peerVolume(String userId) => _peerVolumes[userId] ?? 1.0;

  @override
  Future<void> setPeerVolume(String userId, double volume) async {
    final clamped = volume.clamp(0.0, 1.0).toDouble();
    if ((clamped - 1.0).abs() < 0.01) {
      _peerVolumes.remove(userId);
    } else {
      _peerVolumes[userId] = clamped;
    }
    await _applyOutputVolume();
  }

  @override
  void setOutputMuted(bool muted) {
    _outputMuted = muted;
    unawaited(_applyOutputVolume());
  }

  @override
  Future<void> setOutputVolume(double volume, {Duration fade = Duration.zero}) async {
    final target = volume.clamp(0.0, 1.0).toDouble();
    _volumeRampTimer?.cancel();
    _volumeRampTimer = null;
    if (fade <= Duration.zero) {
      _outputVolume = target;
      await _applyOutputVolume();
      return;
    }
    final start = _outputVolume;
    const stepMs = 20;
    final steps = (fade.inMilliseconds / stepMs).ceil().clamp(1, 200);
    var step = 0;
    final completer = Completer<void>();
    _volumeRampTimer = Timer.periodic(const Duration(milliseconds: stepMs), (timer) {
      if (_disposed) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete();
        return;
      }
      step++;
      final t = (step / steps).clamp(0.0, 1.0);
      final eased = t * t * (3.0 - 2.0 * t);
      _outputVolume = start + (target - start) * eased;
      unawaited(_applyOutputVolume());
      if (step >= steps) {
        timer.cancel();
        _volumeRampTimer = null;
        _outputVolume = target;
        unawaited(_applyOutputVolume());
        if (!completer.isCompleted) completer.complete();
      }
    });
    return completer.future;
  }

  Future<void> _applyOutputVolume() async {
    final room = _room;
    if (room == null) return;
    for (final p in room.remoteParticipants.values) {
      final gain = _outputMuted
          ? 0.0
          : (_outputVolume * (_peerVolumes[p.identity] ?? 1.0)).clamp(0.0, 1.0);
      for (final pub in p.audioTrackPublications) {
        final track = pub.track;
        if (track == null) continue;
        try {
          track.mediaStreamTrack.enabled = gain >= 0.05;
          if (kIsWeb) {
            WebPlatformBridge.setLiveKitAudioOutput(
              track.getCid(),
              volume: gain,
              muted: gain < 0.05,
            );
          } else {
            unawaited(
              Helper.setVolume(gain, track.mediaStreamTrack).catchError((Object _) => false),
            );
          }
        } catch (_) {}
      }
    }
  }

  @override
  Future<void> setSpeakerOn(bool enabled) async {
    if (_disposed) return;
    _speakerOn = enabled;
    if (kIsWeb) return;
    try {
      await lk.AudioManager.instance.setSpeakerOutputPreferred(enabled, force: enabled);
      await (_deviceRouter ?? AudioDeviceRouter()).setSpeakerRoute(enabled);
    } catch (_) {}
  }

  @override
  Future<void> setMicGain(double gain) async {
    _micGain = gain.clamp(0.2, 2.0);
  }

  @override
  Future<void> setVoicePreset(VoicePreset preset) => _enqueueOp(() async {
        if (_disposed || _voicePreset == preset) return;
        _voicePreset = preset;
        _broadcastMode = preset.isStereoMusic
            ? AudioBroadcastMode.djMusicStereo
            : AudioBroadcastMode.speechMono;
        await _restartMicInternal(republishIfPublishOptionsChanged: true);
      });

  @override
  Future<void> setBroadcastMode(AudioBroadcastMode mode) => _enqueueOp(() async {
        if (_disposed || _broadcastMode == mode) return;
        _broadcastMode = mode;
        _voicePreset = mode == AudioBroadcastMode.djMusicStereo
            ? VoicePreset.liveSinging
            : VoicePreset.radioWarm;
        await _restartMicInternal(republishIfPublishOptionsChanged: true);
      });

  Future<void> _restartMicInternal({bool republishIfPublishOptionsChanged = false}) async {
    if (!_micOn || _room == null) return;
    try {
      final lp = _room!.localParticipant;
      if (lp == null) return;
      if (republishIfPublishOptionsChanged && _publishedPreset != _voicePreset) {
        final existingPub = lp.getTrackPublicationBySource(lk.TrackSource.microphone);
        if (existingPub != null) {
          await lp.removePublishedTrack(existingPub.sid);
          _publishedPreset = null;
        }
        final track = await lk.LocalAudioTrack.create(_buildCaptureOptions());
        await lp.publishAudioTrack(
          track,
          publishOptions: _buildPublishOptions(),
        );
        _publishedPreset = _voicePreset;
        if (_pushToTalkEnabled) {
          _setLocalTracksEnabled(_pushToTalkPressed);
        }
        return;
      }
      final pubs = lp.audioTrackPublications;
      for (final pub in pubs) {
        final track = pub.track;
        if (track is lk.LocalAudioTrack) {
          await track.restartTrack(_buildCaptureOptions());
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> refreshAudioInput() => _enqueueOp(() => _restartMicInternal());

  @override
  Future<void> applyLatencyMode(LatencyMode mode) => _enqueueOp(() async {
        _latencyMode = mode;
        _jitterTargetMs = mode.jitterTargetMs;
        await _restartMicInternal();
      });

  @override
  void updateJitterTarget(int ms) {
    _jitterTargetMs = ms.clamp(0, 2000);
  }

  @override
  Future<void> repairAudioMesh() => reconnectToLiveEdge();

  @override
  Future<void> reconnectToLiveEdge() => _enqueueOp(() => _reconnectInternal());

  Future<void> _reconnectInternal() async {
    final roomId = _roomId;
    final selfId = _selfUserId;
    if (_disposed || roomId == null || selfId == null) return;
    final shouldRestoreMic = _micOn;
    _setState(AudioEngineState.reconnecting);
    await _teardownRoomOnly();
    final info = await _refreshToken(scheduleNext: true) ?? _latestTokenInfo;
    if (_disposed) return;
    if (info == null || info.token.isEmpty || info.url.isEmpty) {
      throw AudioEngineException('RTC_FAILED', 'Không lấy được LiveKit token');
    }
    await _connectRoomWithToken(info, restoreMic: shouldRestoreMic);
  }

  void _startLevelLoop() {
    _levelTimer?.cancel();
    _levelTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_disposed) return;
      final room = _room;
      if (room == null) return;

      final localAudio = _micOn ? (room.localParticipant?.audioLevel ?? 0.0) : 0.0;
      _micLevel = (_micLevel * 0.65 + localAudio * 0.35).clamp(0.0, 1.0);
      _levelSink?.call(_micLevel);

      final peerMap = <String, double>{};
      var maxRemote = 0.0;
      for (final p in room.remoteParticipants.values) {
        final lvl = p.audioLevel.clamp(0.0, 1.0).toDouble();
        if (p.isSpeaking || lvl > 0.01) {
          peerMap[p.identity] = lvl;
          if (lvl > maxRemote) maxRemote = lvl;
        } else {
          peerMap[p.identity] = 0.0;
        }
      }
      _level = (_level * 0.65 + maxRemote * 0.35).clamp(0.0, 1.0);
      if ((_level - _lastEmittedRoomLevel).abs() > 0.005) {
        _lastEmittedRoomLevel = _level;
        _audioLevelSink?.call(_level);
      }
      _lastPeerLevels = peerMap;
      _peerLevelSink?.call(peerMap);
    });
  }

  @override
  Future<bool> startMicPreview() async {
    if (_disposed) return false;
    _previewDelegate ??= LiveAudioEngine(_socket, previewOnly: true);
    _previewDelegate!.levelSink = _levelSink;
    return _previewDelegate!.startMicPreview();
  }

  @override
  Future<void> stopMicPreview() async {
    await _previewDelegate?.stopMicPreview();
  }

  @override
  bool debugBeginRetrySchedule() => false;

  @override
  void debugMarkLiveForTest() => _setState(AudioEngineState.live);

  @override
  void debugSetRetryCountForTest(int value) {
    _retryCount = value.clamp(0, maxReconnectAttempts);
  }

  @override
  Future<void> dispose() async {
    if (_disposed || _disposing) return;
    _disposing = true;
    _levelTimer?.cancel();
    _levelTimer = null;
    _volumeRampTimer?.cancel();
    _volumeRampTimer = null;
    _tokenRefreshTimer?.cancel();
    _tokenRefreshTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _audioLevelSink = null;
    _levelSink = null;
    _peerLevelSink = null;
    onPermanentFailure = null;
    onAudioGestureNeededChanged = null;
    onMicStateChanged = null;
    final preview = _previewDelegate;
    _previewDelegate = null;
    if (preview != null) {
      unawaited(preview.dispose());
    }
    await _teardownRoomOnly();
    final monitor = _levels;
    _levels = null;
    if (monitor != null) {
      unawaited(monitor.dispose().catchError((Object _) {}));
    }
    _setState(AudioEngineState.idle);
    if (!_stateCtrl.isClosed) unawaited(_stateCtrl.close());
    _disposed = true;
    _disposing = false;
  }
}
