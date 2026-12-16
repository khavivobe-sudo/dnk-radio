import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/socket_client.dart';

/// Publishes the local microphone level and merges peer levels from the server.
///
/// ## Why both a local reading and a relay
///
/// WebRTC exposes `audioLevel` in its stats, but only for peers whose
/// `inbound-rtp` report is available locally. On several platforms — and always when
/// media goes through the SFU bridge — that report is missing, so a client-side-only
/// meter shows every speaker at the same level. The server relay closes that gap:
/// each publisher knows its own level exactly and sends it.
///
/// The two sources are merged rather than picked:
///
///  * a **local** reading, when present, is fresher (10 Hz from stats) and wins for
///    that peer;
///  * a **relayed** value fills in for every peer we cannot measure ourselves;
///  * an **expiry** drops a relayed value that has gone stale, so a peer that
///    disconnects stops glowing instead of freezing at its last level.
///
/// ## Rate and cost
///
/// Publishing runs at 10 Hz and only while unmuted. Each frame is four fields, so the
/// bandwidth is negligible next to the audio itself. Publishing stops entirely when
/// the app is backgrounded, which is when the microphone is not being used anyway.
class AudioLevelRelay {
  AudioLevelRelay({
    required SocketClient socket,
    this.selfUserId,
    this.publishIntervalMs = 100,
    this.staleAfterMs = 900,
    this.enabled = true,
  }) : _socket = socket; // ignore: prefer_initializing_formals — documented field

  final SocketClient _socket;
  final String? selfUserId;

  /// How often the local level is published.
  final int publishIntervalMs;

  /// A relayed peer level older than this is dropped.
  final int staleAfterMs;

  /// Set false in tests and for reduced-bandwidth sessions.
  final bool enabled;

  Timer? _publishTimer;
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _started = false;
  bool _disposed = false;
  String? _roomId;
  bool _muted = true;

  /// Last relayed level per user, with the time it arrived.
  final Map<String, _RelayedLevel> _relayed = <String, _RelayedLevel>{};

  /// Locally measured level per user (userId → level), supplied by the engine.
  final Map<String, double> _local = <String, double>{};

  final StreamController<Map<String, double>> _levelsCtrl =
      StreamController<Map<String, double>>.broadcast();

  /// Merged per-user levels, 0..1, emitted at the publish rate.
  Stream<Map<String, double>> get levels => _levelsCtrl.stream;

  /// The current merged snapshot (for a synchronous read in `build`).
  Map<String, double> get snapshot => Map<String, double>.unmodifiable(_merged());

  /// Starts listening for peer levels. Idempotent.
  void start(String roomId) {
    if (_disposed) return;
    _roomId = roomId;
    if (_started) return;
    _started = true;

    _sub = _socket.onMap('audio:level').listen((frame) {
      final userId = frame['userId'];
      final level = frame['level'];
      if (userId is! String || userId.isEmpty) return;
      if (level is! num) return;
      final value = level.toDouble().clamp(0.0, 1.0);
      _relayed[userId] = _RelayedLevel(value, DateTime.now());
      _emit();
    });

    if (!enabled) return;
    _publishTimer = Timer.periodic(
      Duration(milliseconds: publishIntervalMs),
      (_) => _publish(),
    );
  }

  /// Reports whether the local microphone is currently muted.
  ///
  /// A muted publisher must not send level frames: the relay drops them anyway, but
  /// not sending them saves the bandwidth and makes the intent clear at the source.
  void setMuted(bool muted) {
    final wasMuted = _muted;
    _muted = muted;
    if (muted) {
      final hadVoice = !wasMuted && _ownLevel >= 0.02;
      _ownLevel = 0.0;
      // Clear ONLY our own level, never other remote speakers' locally measured levels.
      final selfId = selfUserId;
      if (selfId != null && selfId.isNotEmpty) {
        _local.remove(selfId);
        _relayed.remove(selfId);
      }
      if (hadVoice && enabled && !_disposed && _roomId != null && _roomId!.isNotEmpty) {
        _socket.emit('audio:level', <String, Object?>{
          'roomId': _roomId,
          'level': 0.0,
          'speaking': false,
        });
      }
      _emit();
    }
  }

  /// Records a locally measured level for [userId].
  ///
  /// Called by the audio engine when its own stats are available. A local reading
  /// always beats a relayed one for the same peer.
  void setLocalLevel(String userId, double level) {
    if (_disposed) return;
    final clamped = level.clamp(0.0, 1.0);
    if (clamped <= 0.01) {
      _local.remove(userId);
    } else {
      _local[userId] = clamped;
    }
  }

  /// Replaces the locally measured peer map (excluding [selfUserId] if any)
  /// so silent or disconnected peers never remain stuck glowing.
  void replaceLocalLevels(Map<String, double> levels) {
    if (_disposed) return;
    _local.clear();
    for (final entry in levels.entries) {
      final clamped = entry.value.clamp(0.0, 1.0);
      if (clamped > 0.01) {
        _local[entry.key] = clamped;
      }
    }
  }

  /// Records the local microphone level, which is what gets published.
  void setOwnLevel(double level) {
    _ownLevel = level.clamp(0.0, 1.0);
  }

  double _ownLevel = 0.0;

  void _publish() {
    if (_disposed || _muted) return;
    final roomId = _roomId;
    if (roomId == null || roomId.isEmpty) return;
    // Below the VAD threshold there is nothing to say; skipping the frame keeps the
    // wire quiet in a room where nobody is talking.
    if (_ownLevel < 0.02) return;
    _socket.emit('audio:level', <String, Object?>{
      'roomId': roomId,
      'level': double.parse(_ownLevel.toStringAsFixed(3)),
      'speaking': _ownLevel > 0.06,
    });
  }

  /// Merges local + relayed values, dropping stale relayed entries.
  Map<String, double> _merged() {
    final now = DateTime.now();
    final out = <String, double>{};
    for (final entry in _relayed.entries) {
      if (now.difference(entry.value.at).inMilliseconds > staleAfterMs) continue;
      out[entry.key] = entry.value.level;
    }
    // Local readings win: they are fresher and measured at 10 Hz.
    out.addAll(_local);
    return out;
  }

  void _emit() {
    if (_disposed || _levelsCtrl.isClosed) return;
    _levelsCtrl.add(_merged());
  }

  /// Periodic housekeeping: drops stale peers and republishes the merged snapshot so
  /// a seat that went quiet actually goes dark even if no new frame arrives.
  void tick() {
    if (_disposed) return;
    _relayed.removeWhere(
      (_, value) => DateTime.now().difference(value.at).inMilliseconds > staleAfterMs,
    );
    _emit();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _publishTimer?.cancel();
    _publishTimer = null;
    await _sub?.cancel();
    _sub = null;
    await _levelsCtrl.close();
    _relayed.clear();
    _local.clear();
  }

  @visibleForTesting
  int get relayedCount => _relayed.length;
}

class _RelayedLevel {
  const _RelayedLevel(this.level, this.at);
  final double level;
  final DateTime at;
}
