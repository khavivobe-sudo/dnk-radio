/// Server ↔ client clock offset.
///
/// The gift-overlay synchronization contract depends on every client agreeing on
/// "now" with the server, so we keep a rolling offset updated by `/api/v1/time`,
/// socket `session:ready` and `pong:app` round-trips.
class ClockSync {
  int _offsetMs = 0;
  int _lastSyncLocalMs = 0;
  int _rttMs = 0;

  /// Server clock minus local clock, in milliseconds.
  int get offsetMs => _offsetMs;

  int get rttMs => _rttMs;

  /// Best-estimate server epoch milliseconds.
  int get nowMs => DateTime.now().millisecondsSinceEpoch + _offsetMs;

  DateTime get now => DateTime.fromMillisecondsSinceEpoch(nowMs);

  bool get isSynced => _lastSyncLocalMs > 0;

  /// Simple one-shot sync (no RTT compensation) — used on `/time` responses.
  void applyServerTime(int serverTimeMs) {
    final local = DateTime.now().millisecondsSinceEpoch;
    _offsetMs = serverTimeMs - local;
    _lastSyncLocalMs = local;
  }

  /// Round-trip aware sync: assumes the server stamped its reply mid-flight.
  void applyWithRtt(int serverTimeMs, int requestSentLocalMs) {
    final local = DateTime.now().millisecondsSinceEpoch;
    _rttMs = local - requestSentLocalMs;
    _offsetMs = serverTimeMs + (_rttMs ~/ 2) - local;
    _lastSyncLocalMs = local;
  }

  /// Milliseconds to wait before the synchronized start of [targetServerMs].
  int delayUntil(int targetServerMs) => targetServerMs - nowMs;

  void reset() {
    _offsetMs = 0;
    _lastSyncLocalMs = 0;
    _rttMs = 0;
  }
}
