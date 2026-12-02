import 'dart:async';

import 'package:flutter/foundation.dart';

/// Offline/online detection without adding a package.
///
/// The app cannot use `connectivity_plus` (the task forbids new dependencies),
/// and platform connectivity only tells you a radio is up — not that the server
/// is reachable. So this tracks what actually matters: **did the last real
/// request succeed, and can a cheap probe reach `/health`?**
///
/// Behaviour:
///  * any successful API call → [markOnline];
///  * any network-class failure → [markOffline];
///  * while offline, a timer probes `/api/v1/health` every [probeInterval]
///    (20 s by default) and flips back online on the first success.
///
/// The probe is deliberately slow and single-flight: this must never become a
/// second traffic source while the server is down.
class ConnectivityState {
  ConnectivityState({
    this.probe,
    this.probeInterval = const Duration(seconds: 20),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The health probe. `null` disables polling entirely (tests / web).
  final Future<bool> Function()? probe;

  /// How often to probe while offline.
  final Duration probeInterval;

  final DateTime Function() _clock;

  final ValueNotifier<bool> _online = ValueNotifier<bool>(true);
  final ValueNotifier<DateTime?> _lastOnlineAt = ValueNotifier<DateTime?>(null);

  Timer? _probeTimer;
  bool _probeInFlight = false;
  bool _disposed = false;

  /// True when the last known state is online. Starts optimistic: the app boots
  /// assuming a network, and the first failure corrects it. Starting offline
  /// would flash an "offline" banner on every cold start.
  ValueNotifier<bool> get isOnline => _online;

  /// Timestamp of the last confirmed-online moment.
  ValueNotifier<DateTime?> get lastOnlineAt => _lastOnlineAt;

  bool get online => _online.value;

  /// Called after a request succeeded.
  void markOnline() {
    if (_disposed) return;
    _cancelProbe();
    if (!_online.value) _online.value = true;
    _lastOnlineAt.value = _clock();
  }

  /// Called after a network-class failure.
  void markOffline() {
    if (_disposed) return;
    if (_online.value) _online.value = false;
    _startProbe();
  }

  void _startProbe() {
    if (_disposed || probe == null || _probeTimer != null) return;
    _probeTimer = Timer.periodic(probeInterval, (_) => _runProbe());
  }

  void _cancelProbe() {
    _probeTimer?.cancel();
    _probeTimer = null;
  }

  /// Runs the health probe once. Safe to call from a "thử lại" button.
  Future<void> _runProbe() async {
    final fn = probe;
    if (_disposed || fn == null || _probeInFlight) return;
    _probeInFlight = true;
    try {
      final ok = await fn();
      if (_disposed) return;
      if (ok) {
        markOnline();
      }
    } catch (_) {
      // Still offline; the timer will try again.
    } finally {
      _probeInFlight = false;
    }
  }

  /// Forces an immediate probe (user pressed retry while offline).
  Future<void> probeNow() async {
    if (_disposed) return;
    await _runProbe();
  }

  /// Resets to the optimistic initial state.
  void reset() {
    _cancelProbe();
    _online.value = true;
    _lastOnlineAt.value = null;
  }

  void dispose() {
    _disposed = true;
    _cancelProbe();
    _online.dispose();
    _lastOnlineAt.dispose();
  }
}
