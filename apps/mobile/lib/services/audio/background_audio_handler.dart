import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;

/// DNK Radio — OS media integration for the live room.
///
/// The live room audio itself is carried by WebRTC (see `live_audio_engine.dart`);
/// this handler only projects that session onto the platform's media stack:
///
///  * Android: a foreground media service + media notification (audio_service)
///    so playback continues when the app is backgrounded and the mic keeps
///    working from a foreground service.
///  * iOS: Now Playing / lock-screen metadata and the remote control centre,
///    backed by `UIBackgroundModes: audio` in Info.plist.
///
/// Everything here is defensive: on web (`kIsWeb`) the plugin is not
/// initialised and the handler still works as an inert local metadata sink so
/// the rest of the app never has to special-case the platform.
class LiveAudioBackgroundHandler extends BaseAudioHandler {
  LiveAudioBackgroundHandler({this.onLeave}) {
    playbackState.add(
      PlaybackState(
        processingState: AudioProcessingState.idle,
        playing: false,
        controls: const [],
      ),
    );
  }

  /// Invoked when the user leaves from the notification / lock screen.
  Future<void> Function()? onLeave;
  final StreamController<void> _leaveCtrl = StreamController<void>.broadcast();

  String _roomId = '';
  String _title = '';
  String _djName = '';
  String? _coverUrl;
  bool _playing = false;
  bool _muted = false;
  bool _connected = true;
  Duration _elapsed = Duration.zero;

  /// Emits when the user presses “Rời phòng” on the lock-screen / notification.
  Stream<void> get leaveRequests => _leaveCtrl.stream;

  String get roomId => _roomId;
  bool get isPlaying => _playing;

  // ------------------------------------------------------------------ callbacks
  @override
  Future<void> play() async {
    _playing = true;
    _broadcast();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _broadcast();
  }

  @override
  Future<void> stop() async {
    // In a live room “stop” means leave: there is no paused position to resume.
    _playing = false;
    _broadcast();
    _leaveCtrl.add(null);
    await onLeave?.call();
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'leave') {
      _leaveCtrl.add(null);
      await onLeave?.call();
      return true;
    }
    return null;
  }

  // ------------------------------------------------------------------ state sync
  /// Publishes fresh room metadata to the notification / lock screen.
  ///
  /// Called on join, room updates, mute changes and reconnect transitions.
  void updateRoom({
    required String roomId,
    required String title,
    required String djName,
    String? coverUrl,
    Duration elapsed = Duration.zero,
    bool muted = false,
    bool connected = true,
    bool playing = true,
  }) {
    final itemChanged = roomId != _roomId ||
        title != _title ||
        djName != _djName ||
        coverUrl != _coverUrl;
    _roomId = roomId;
    _title = title;
    _djName = djName;
    _coverUrl = coverUrl;
    _elapsed = elapsed;
    _muted = muted;
    _connected = connected;
    _playing = playing;

    if (itemChanged) {
      final art = (coverUrl != null && coverUrl.isNotEmpty) ? Uri.tryParse(coverUrl) : null;
      final validArt = (art != null && (art.scheme == 'http' || art.scheme == 'https')) ? art : null;
      mediaItem.add(
        MediaItem(
          id: roomId.isEmpty ? 'dnk-live' : roomId,
          title: title.isEmpty ? 'DNK Radio Live' : title,
          artist: djName.isEmpty ? 'DNK Radio' : djName,
          album: 'DNK Radio · Live',
          artUri: validArt,
          isLive: true,
          displayTitle: title,
          displaySubtitle: djName,
          extras: {'roomId': roomId},
        ),
      );
    }
    _broadcast();
  }

  /// Lightweight elapsed-time refresh (no media item churn).
  void updateElapsed(Duration elapsed) {
    _elapsed = elapsed;
    _broadcast();
  }

  void setMuted(bool muted) {
    if (_muted == muted) return;
    _muted = muted;
    _broadcast();
  }

  void setConnected(bool connected) {
    if (_connected == connected) return;
    _connected = connected;
    _broadcast();
  }

  void clear() {
    _roomId = '';
    _title = '';
    _djName = '';
    _coverUrl = '';
    _playing = false;
    _muted = false;
    _connected = true;
    mediaItem.add(null);
    playbackState.add(
      PlaybackState(
        processingState: AudioProcessingState.idle,
        playing: false,
        controls: const [],
      ),
    );
  }

  void _broadcast() {
    playbackState.add(
      PlaybackState(
        processingState: _connected ? AudioProcessingState.ready : AudioProcessingState.buffering,
        playing: _playing && _connected,
        controls: const [MediaControl.stop],
        androidCompactActionIndices: const [0],
        systemActions: const {},
        updatePosition: _elapsed,
        speed: 1.0,
        // A live stream has no seekable duration; keep the OS from showing one.
        bufferedPosition: _elapsed,
      ),
    );
  }

  @override
  Future<void> onTaskRemoved() async {
    // Android killed the task; stop cleanly rather than leaking a foreground
    // service. The controller will re-join if the app is reopened.
    _playing = false;
    _broadcast();
    await super.onTaskRemoved();
  }

  @override
  Future<void> onNotificationDeleted() async {
    _leaveCtrl.add(null);
    await onLeave?.call();
    await super.onNotificationDeleted();
  }

  /// Stops the local metadata sink (called when the room is fully left).
  Future<void> close() async {
    await _leaveCtrl.close();
  }
}

/// Bootstraps the single global [LiveAudioBackgroundHandler] + audio session.
///
/// Deliberately lazy (first live-room join) so the Flutter shell boots without
/// waiting on a platform service — but idempotent, so callers can `await` it
/// from anywhere. Never throws: if the platform refuses to start the service
/// the live room keeps working exactly as before.
abstract final class BackgroundAudio {
  static LiveAudioBackgroundHandler? _handler;
  static bool _initStarted = false;
  static bool _sessionConfigured = false;

  static bool get isSupported => !kIsWeb;

  /// The handler when it could be initialised (null on web / platform failure).
  static LiveAudioBackgroundHandler? get handler => _handler;

  static Future<LiveAudioBackgroundHandler?> ensureInitialized({
    Future<void> Function()? onLeave,
  }) async {
    if (_handler != null) {
      if (onLeave != null) _handler!.onLeave = onLeave;
      return _handler;
    }
    if (kIsWeb) {
      // audio_service's web shim is intentionally not started: browsers own the
      // media session and the live room already renders through <audio>.
      _handler = LiveAudioBackgroundHandler(onLeave: onLeave);
      return _handler;
    }
    if (_initStarted) return _handler;
    _initStarted = true;
    try {
      final handler = await AudioService.init(
        builder: () => LiveAudioBackgroundHandler(onLeave: onLeave),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'app.dnkradio.channel.live',
          androidNotificationChannelName: 'DNK Radio — Đang phát trực tiếp',
          androidNotificationChannelDescription: 'Điều khiển phòng Live đang nghe',
          // MUST be a flat monochrome drawable. This used to be
          // 'mipmap/ic_launcher', which is an adaptive-icon XML: Android threw
          // "Invalid notification (no valid small icon)" inside the foreground
          // service and killed the process the moment a live room started —
          // the exact "vào phòng live là văng" report.
          androidNotificationIcon: 'drawable/ic_dnk_notification',
          androidShowNotificationBadge: false,
          androidNotificationOngoing: false,
          // Keep the foreground service alive across a network flap so the mic
          // (and the room) can recover without a trip through the UI.
          androidStopForegroundOnPause: false,
          notificationColor: Color(0xFFD4A24C),
          preloadArtwork: false,
        ),
      );
      _handler = handler;
      unawaited(configureAudioSession());
      return _handler;
    } catch (e) {
      debugPrint('BackgroundAudio: audio_service init failed ($e)');
      // Fall back to a local-only handler so callers still get an object.
      _handler = LiveAudioBackgroundHandler(onLeave: onLeave);
      return _handler;
    }
  }

  /// Applies the microphone-first audio session used by the live room:
  /// low-latency voice processing, ducking (not stopping) other apps.
  static Future<void> configureAudioSession() async {
    if (kIsWeb || _sessionConfigured) return;
    _sessionConfigured = true;
    try {
      final session = await AudioSession.instance;
      await session.configure(
        AudioSessionConfiguration(
          // Live audio needs both playback and recording (DJ / seated guests).
          avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
          // defaultToSpeaker keeps the room audible on the phone speaker (a
          // playAndRecord session otherwise routes to the earpiece);
          // duckOthers is the required behaviour, mixWithOthers is off.
          avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.defaultToSpeaker |
              AVAudioSessionCategoryOptions.allowBluetooth |
              AVAudioSessionCategoryOptions.duckOthers,
          avAudioSessionMode: AVAudioSessionMode.voiceChat,
          androidAudioAttributes: const AndroidAudioAttributes(
            contentType: AndroidAudioContentType.speech,
            usage: AndroidAudioUsage.voiceCommunication,
          ),
          androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
          // A network flap should never pause the room.
          androidWillPauseWhenDucked: false,
        ),
      );
      // Interruptions (phone call, another app taking focus): do not tear the
      // room down; the engine resumes on the next live edge.
      session.interruptionEventStream.listen((event) {
        if (event.begin) {
          _handler?._broadcast();
        }
      });
    } catch (e) {
      debugPrint('BackgroundAudio: audio session config failed ($e)');
    }
  }

  /// Detach metadata when the user fully leaves the room.
  static void clear() {
    _handler?.clear();
  }
}
