import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../../core/api/clock_sync.dart';

/// The handful of audio operations [LiveMusicController] needs.
///
/// Extracted from [AudioPlayer] for one reason: `AudioPlayer` talks to a platform
/// channel, and in a widget/unit test that channel does not answer — every
/// `await` on it hangs until the test times out. With this seam the sync and
/// lifecycle logic (the part that can actually be wrong) is unit-testable, while
/// production still uses the real `audioplayers` player via
/// [AudioplayersMusicPlayer].
abstract class RoomMusicPlayer {
  Future<void> setSourceUrl(String url);

  Future<void> seek(Duration position);

  Future<void> setVolume(double volume);

  Future<void> resume();

  Future<void> pause();

  Future<void> stop();

  Future<void> dispose();
}

/// Production implementation: a dedicated `audioplayers` player.
class AudioplayersMusicPlayer implements RoomMusicPlayer {
  AudioplayersMusicPlayer({
    this.isSpeakerphonePreferred,
    this.onAudioContextApplied,
  }) {
    _player = AudioPlayer(playerId: 'dnk-room-music');
    _prepare();
  }

  final bool Function()? isSpeakerphonePreferred;
  final VoidCallback? onAudioContextApplied;
  late final AudioPlayer _player;

  /// Audio-session configuration runs in the background: it must never gate the
  /// first `setSourceUrl`, and a platform that rejects the context (web) must
  /// not stop playback.
  Future<void> _prepare() async {
    try {
      // Align AndroidAudioMode with LiveKit VoIP (`inCommunication`) and mirror
      // the active speakerphone preference so starting background music never
      // yanks voice output back to earpiece or disables hardware AEC.
      await _player.setReleaseMode(ReleaseMode.stop);
      final preferSpeaker = isSpeakerphonePreferred?.call() ?? true;
      await _player.setAudioContext(
        AudioContext(
          android: AudioContextAndroid(
            isSpeakerphoneOn: preferSpeaker,
            audioMode: AndroidAudioMode.inCommunication,
            stayAwake: false,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: <AVAudioSessionOptions>{AVAudioSessionOptions.mixWithOthers},
          ),
        ),
      );
      onAudioContextApplied?.call();
    } catch (e) {
      debugPrint('LiveMusicController: audio context not applied (ignored): $e');
    }
  }

  @override
  Future<void> setSourceUrl(String url) => _player.setSourceUrl(url);

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> resume() => _player.resume();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// State of the room's background music, as published by the server.
///
/// The server owns the truth: it stores one row per room
/// (`backend/src/services/roomMusic.ts`) holding `startedAtMs` (the server clock
/// instant the current *run* began) plus `positionMs` (the offset that run began
/// from). Every client derives the current position with one subtraction:
///
/// ```
/// position = positionMs + (serverNow - startedAtMs)      // while playing
/// position = positionMs                                  // while paused
/// ```
///
/// That is the whole synchronisation mechanism, and it is why a listener who
/// walks in half-way through a song lands in exactly the right spot: the snapshot
/// carries the same two numbers the DJ's device is using. There is no per-client
/// drift-correction loop, because a shared anchor cannot drift as long as the
/// clocks agree — which [ClockSync] already takes care of for gift effects.
@immutable
class RoomMusicState {
  const RoomMusicState({
    required this.roomId,
    required this.url,
    required this.title,
    required this.durationMs,
    required this.startedAtMs,
    required this.positionMs,
    required this.playing,
    required this.volume,
    required this.djId,
    required this.djName,
    required this.updatedAtMs,
  });

  final String roomId;
  final String url;
  final String title;
  final int durationMs;

  /// Server wall-clock ms at which this run's `positionMs` was current.
  final int startedAtMs;

  /// Offset this run started from (0 for a fresh track, the frozen spot after a
  /// pause, the target after a seek).
  final int positionMs;
  final bool playing;

  /// DJ-chosen room volume (0..1). A listener may only lower this locally.
  final double volume;

  final String djId;
  final String djName;
  final int updatedAtMs;

  /// True when the server could not determine a duration (some pickers report
  /// none). The player bar then shows an indeterminate progress line instead of
  /// pretending the track is zero seconds long.
  bool get hasKnownDuration => durationMs > 0;

  /// Parses the `music` object from the server (`null`/malformed → `null`).
  static RoomMusicState? tryParse(Object? raw) {
    if (raw is! Map) return null;
    int intOf(Object? v) {
      if (v is num) return v.toInt();
      return int.tryParse('$v') ?? 0;
    }

    double doubleOf(Object? v) {
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? 0;
    }

    String strOf(Object? v) => v is String ? v : '';
    final url = strOf(raw['url']);
    if (url.isEmpty) return null;
    final title = strOf(raw['title']);
    return RoomMusicState(
      roomId: strOf(raw['roomId']),
      url: url,
      title: title.isEmpty ? 'Nhạc nền' : title,
      durationMs: intOf(raw['durationMs']),
      startedAtMs: intOf(raw['startedAtMs']),
      positionMs: intOf(raw['positionMs']),
      playing: raw['playing'] == true,
      volume: doubleOf(raw['volume']).clamp(0.0, 1.0).toDouble(),
      djId: strOf(raw['djId'] ?? raw['byUserId']),
      djName: strOf(raw['djName']),
      updatedAtMs: intOf(raw['updatedAtMs'] ?? raw['updatedAt']),
    );
  }

  /// Current playback position at [nowMs], in ms.
  ///
  /// Kept as a pure function so the arithmetic can be unit-tested without a
  /// player. It is the single place where `startedAtMs` / `positionMs` are
  /// combined; getting this wrong is what makes a track jump when the DJ pauses
  /// and every other phone keeps advancing.
  int positionAt(int nowMs, {int clockOffsetMs = 0}) {
    if (!playing) return _clip(positionMs);
    final elapsed = nowMs + clockOffsetMs - startedAtMs;
    // A clock that runs slightly behind the server (normal on a cold start)
    // must not produce a negative position.
    return _clip(positionMs + (elapsed < 0 ? 0 : elapsed));
  }

  int _clip(int v) {
    if (v < 0) return 0;
    final upper = durationMs > 0 ? durationMs : v;
    return v > upper ? upper : v;
  }

  RoomMusicState copyWith({
    bool? playing,
    int? positionMs,
    double? volume,
    int? startedAtMs,
    int? updatedAtMs,
  }) {
    return RoomMusicState(
      roomId: roomId,
      url: url,
      title: title,
      durationMs: durationMs,
      startedAtMs: startedAtMs ?? this.startedAtMs,
      positionMs: positionMs ?? this.positionMs,
      playing: playing ?? this.playing,
      volume: volume ?? this.volume,
      djId: djId,
      djName: djName,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }
}

/// Plays the room's background music in sync with everyone else.
///
/// Deliberately a separate [AudioPlayer] from the gift stinger
/// (`gift_sound_service.dart`) and from the WebRTC voice engine: the three are
/// mixed independently, and the gift layer ducks the *voice* room, not the music.
/// Sharing a player would mean a gift cutting the DJ's track, which is audibly
/// wrong.
///
/// Local-only controls ([setEnabled], [setLocalVolume]) never reach the server:
/// whether *this phone* plays the music is nobody else's business.
class LiveMusicController extends ChangeNotifier {
  LiveMusicController({
    this.clock,
    RoomMusicPlayer? player,
    this.isSpeakerphonePreferred,
    this.onAudioContextApplied,
  }) : _injectedPlayer = player;

  /// Server clock used to convert `startedAtMs` into a local position.
  ///
  /// Injected rather than constructed here so the room's single synced instance
  /// is shared with the gift overlay — two independent offsets would put the
  /// music and the gift animations on different timelines.
  final ClockSync? clock;

  /// Test seam: when null, a real [AudioplayersMusicPlayer] is created lazily on
  /// the first track. Injected players are never replaced.
  final RoomMusicPlayer? _injectedPlayer;
  final bool Function()? isSpeakerphonePreferred;
  final VoidCallback? onAudioContextApplied;

  RoomMusicPlayer? _player;

  RoomMusicState? _state;

  /// Local toggle — "tắt nhạc nền trên máy tôi".
  bool _enabled = true;

  /// Local multiplier applied on top of the DJ's volume (0..1).
  double _localVolume = 1.0;

  bool _disposed = false;

  /// Set while a gift effect is on screen so the music can duck under it.
  bool _ducked = false;

  /// Guards against two async applies racing (rapid pause/play taps).
  int _generation = 0;

  Timer? _progressTimer;

  RoomMusicState? get state => _state;
  bool get hasTrack => _state != null;
  bool get isPlaying => _state?.playing ?? false;
  bool get isEnabled => _enabled;
  double get localVolume => _localVolume;
  bool get isDucked => _ducked;
  bool get isDisposed => _disposed;

  /// Server-clock "now", falling back to the device clock when unsynced.
  int get _nowMs => clock?.nowMs ?? DateTime.now().millisecondsSinceEpoch;

  /// Effective position in ms, corrected for the server clock offset.
  ///
  /// The anchor (`startedAtMs`) is stamped by the *server*, so deriving the
  /// position from a local clock would be off by the client↔server delta —
  /// exactly the drift that makes two phones play the same song half a second
  /// apart.
  int get positionMs => _state?.positionAt(_nowMs) ?? 0;

  /// Duration in ms, or 0 when unknown.
  int get durationMs => _state?.durationMs ?? 0;

  /// Playback position as a 0..1 fraction, or `null` when the duration is
  /// unknown (the UI shows an indeterminate bar in that case).
  double? get progress {
    final total = durationMs;
    if (total <= 0) return null;
    return (positionMs / total).clamp(0.0, 1.0).toDouble();
  }

  double get _effectiveVolume {
    final s = _state;
    if (s == null) return 0;
    if (!_enabled || _disposed) return 0;
    final base = s.volume * _localVolume;
    return (base * (_ducked ? 0.35 : 1.0)).clamp(0.0, 1.0).toDouble();
  }

  /// Applies a full state coming from REST / snapshot / `room:music`.
  ///
  /// The only expensive branch is a *new track* (`setSourceUrl` + `seek`); a
  /// volume-only change or a pause must not re-open the network stream, because
  /// on a phone that is an audible gap in the song.
  Future<void> applyState(RoomMusicState? next) async {
    if (_disposed) return;
    final generation = ++_generation;

    if (next == null) {
      final had = _state != null;
      _state = null;
      _stopTimer();
      if (had) await _releasePlayer();
      if (!_disposed) notifyListeners();
      return;
    }

    final previous = _state;
    final isNewTrack = previous == null || previous.url != next.url;
    final transportChanged = previous == null ||
        previous.playing != next.playing ||
        previous.startedAtMs != next.startedAtMs ||
        previous.positionMs != next.positionMs;

    _state = next;
    if (!_disposed) notifyListeners();

    try {
      final player = await _ensurePlayer();
      if (_disposed || generation != _generation) return;

      if (isNewTrack) {
        await player.setSourceUrl(next.url);
        if (_disposed || generation != _generation) return;
      }

      if (!transportChanged) {
        // Volume-only update: leave the stream alone, just re-level it.
        await player.setVolume(_effectiveVolume);
        if (next.playing) _startTimer();
        return;
      }

      // `seek` before `resume` so the first audible sample is the right one —
      // this is what makes a late joiner start mid-song exactly in sync.
      final target = Duration(milliseconds: next.positionAt(_nowMs));
      await player.seek(target);
      if (_disposed || generation != _generation) return;
      await player.setVolume(_effectiveVolume);
      if (next.playing) {
        await player.resume();
        _startTimer();
      } else {
        await player.pause();
        _stopTimer();
      }
    } catch (e) {
      // A dead URL / unsupported codec must never take the room down: the DJ's
      // UI still shows the track, only local playback fails.
      debugPrint('LiveMusicController: playback failed (ignored): $e');
    }
  }

  /// Applies a transport command (`room:music_control`).
  ///
  /// The payload always carries the authoritative full state, so this is the
  /// same as [applyState] — the server has already rewritten the anchor.
  Future<void> applyControl(RoomMusicState next) => applyState(next);

  /// Local-only: turn the music off for this device.
  Future<void> setEnabled(bool value) async {
    if (_disposed || _enabled == value) return;
    _enabled = value;
    notifyListeners();
    await _pushVolume();
  }

  /// Local-only: 0..1 multiplier on top of the DJ's volume.
  Future<void> setLocalVolume(double value) async {
    if (_disposed) return;
    final next = value.clamp(0.0, 1.0).toDouble();
    if (next == _localVolume) return;
    _localVolume = next;
    notifyListeners();
    await _pushVolume();
  }

  /// Called by the gift layer while a gift effect plays (ducking).
  Future<void> setDucked(bool value) async {
    if (_disposed || _ducked == value) return;
    _ducked = value;
    notifyListeners();
    await _pushVolume();
  }

  /// One-shot local pause/play of the music — used by the listener toggle.
  /// This does *not* reach the server: other people keep hearing the track.
  Future<void> setEnabledAndApply(bool value) async {
    await setEnabled(value);
    if (_disposed) return;
    final player = _player;
    if (player == null) return;
    try {
      if (!value) {
        await player.pause();
        _stopTimer();
      } else if (_state?.playing ?? false) {
        await player.resume();
        _startTimer();
      }
    } catch (_) {
      // best-effort: a local toggle must never throw at the UI
    }
  }

  Future<void> _pushVolume() async {
    final player = _player;
    if (player == null) return;
    try {
      await player.setVolume(_effectiveVolume);
    } catch (_) {
      // best-effort
    }
  }

  Future<RoomMusicPlayer> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;
    final player = _injectedPlayer ??
        AudioplayersMusicPlayer(
          isSpeakerphonePreferred: isSpeakerphonePreferred,
          onAudioContextApplied: onAudioContextApplied,
        );
    _player = player;
    return player;
  }

  /// Ticks once a second so the progress bar advances without each widget
  /// running its own timer (which would fight with this one).
  void _startTimer() {
    if (_progressTimer != null) return;
    _progressTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !(_state?.playing ?? false)) {
        _stopTimer();
        return;
      }
      notifyListeners();
    });
  }

  void _stopTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  Future<void> _releasePlayer() async {
    _stopTimer();
    final player = _player;
    _player = null;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {
      // ignore — the player may already be gone
    }
    try {
      await player.dispose();
    } catch (_) {
      // ignore
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _stopTimer();
    final player = _player;
    _player = null;
    if (player != null) {
      // Fire-and-forget: `dispose()` is synchronous, and a platform teardown
      // failure must not surface as an unhandled exception.
      unawaited(player.stop().catchError((Object _) {}));
      unawaited(player.dispose().catchError((Object _) {}));
    }
    super.dispose();
  }
}

/// Formats ms as `m:ss` for the player bar.
String formatTrackTime(int ms) {
  if (ms <= 0) return '0:00';
  final total = (ms / 1000).floor();
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
