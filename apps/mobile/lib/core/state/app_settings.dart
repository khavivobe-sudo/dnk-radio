import 'package:flutter/foundation.dart';

import '../storage/local_store.dart';
import '../../services/audio/mic_profile.dart';

/// User preferences that affect playback, haptics and notifications.
class AppSettings extends ChangeNotifier {
  AppSettings(this._store);

  final LocalStore _store;

  bool _sound = true;
  bool _giftSfx = true;
  bool _haptics = true;
  String _quality = 'high';
  bool _notifications = true;
  bool _ghostPreferred = true;
  LatencyMode _latencyMode = LatencyMode.balanced;

  bool get soundEnabled => _sound;
  bool get giftSfxEnabled => _giftSfx;
  bool get hapticsEnabled => _haptics;

  /// `low` | `balanced` | `high`.
  String get audioQuality => _quality;

  /// `ultra` | `balanced` | `stable` — the live-mic latency/stability trade-off.
  LatencyMode get latencyMode => _latencyMode;
  bool get notificationsEnabled => _notifications;
  bool get ghostModePreferred => _ghostPreferred;

  /// Jitter-buffer target in ms for the live audio engine.
  ///
  /// Driven by [latencyMode], which the user picks directly. The older
  /// [audioQuality] setting still exists (it also affects ambient audio and is
  /// exposed in the UI) but no longer silently overrides the latency choice:
  /// having two knobs that both claim to control delay is how a user ends up
  /// with neither doing what they expect.
  int get jitterTargetMs => _latencyMode.jitterTargetMs;

  /// The microphone constraint chain to try for the current mode.
  List<MicProfile> get micProfiles => MicProfile.constraintChain(_latencyMode);

  Future<void> load() async {
    _sound = _store.soundEnabled;
    _giftSfx = _store.giftSfxEnabled;
    _haptics = _store.hapticsEnabled;
    _quality = _store.audioQuality;
    _notifications = _store.notificationsEnabled;
    _ghostPreferred = _store.ghostModePreferred;
    _latencyMode = LatencyMode.parse(_store.latencyMode);
    notifyListeners();
  }

  Future<void> setSound(bool v) async {
    _sound = v;
    await _store.setSoundEnabled(v);
    notifyListeners();
  }

  Future<void> setGiftSfx(bool v) async {
    _giftSfx = v;
    await _store.setGiftSfxEnabled(v);
    notifyListeners();
  }

  Future<void> setHaptics(bool v) async {
    _haptics = v;
    await _store.setHapticsEnabled(v);
    notifyListeners();
  }

  Future<void> setAudioQuality(String v) async {
    _quality = v;
    await _store.setAudioQuality(v);
    notifyListeners();
  }

  Future<void> setLatencyMode(LatencyMode mode) async {
    if (_latencyMode == mode) return;
    _latencyMode = mode;
    await _store.setLatencyMode(mode.id);
    notifyListeners();
  }

  Future<void> setNotifications(bool v) async {
    _notifications = v;
    await _store.setNotificationsEnabled(v);
    notifyListeners();
  }

  Future<void> setGhostPreferred(bool v) async {
    _ghostPreferred = v;
    await _store.setGhostModePreferred(v);
    notifyListeners();
  }
}
