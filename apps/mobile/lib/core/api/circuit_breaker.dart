import 'api_exception.dart';

/// Thrown when the client refuses to send a request because the circuit is open.
///
/// Extends nothing but [Exception] and is converted to an [ApiException] by the
/// caller so the existing `catch (ApiException)` handlers across the app keep
/// working unchanged. The message is Vietnamese and user-facing, matching the
/// rest of the error surface.
class CircuitOpenException implements Exception {
  CircuitOpenException({this.retryAfter});

  /// How long until the breaker will let a trial request through.
  final Duration? retryAfter;

  String get friendly =>
      'Máy chủ đang tạm thời gián đoạn. Vui lòng thử lại sau ít giây.';

  @override
  String toString() =>
      'CircuitOpenException(retryAfter: ${retryAfter?.inSeconds ?? 0}s)';
}

/// Circuit breaker states.
enum CircuitState {
  /// Normal operation: requests flow.
  closed,

  /// Failure threshold was hit: requests fail fast without touching the network.
  open,

  /// Cooldown elapsed: exactly one trial request is allowed through.
  halfOpen,
}

/// A standard three-state circuit breaker.
///
/// Why this exists in this app: when the backend dies, every screen keeps firing
/// its own requests on timers and pull-to-refresh. Without a breaker that turns
/// into a pile of simultaneous timeouts — each holding a socket for the full
/// timeout — which makes the app *slower* to recover than if it had simply
/// stopped calling. The breaker converts "N doomed requests" into "one trial
/// request per 30 s", which is both kinder to the server and much faster for the
/// user once it is back.
///
/// The state machine is:
/// ```
/// closed --(failureThreshold consecutive failures)--> open
/// open --(cooldown elapsed)--> halfOpen
/// halfOpen --(success)--> closed
/// halfOpen --(failure)--> open (cooldown restarts)
/// ```
///
/// A single success in `closed` resets the failure counter — one good request
/// means the server is healthy again, and keeping the counter would make the
/// breaker trip far too eagerly during normal flakiness.
class CircuitBreaker {
  CircuitBreaker({
    this.failureThreshold = 5,
    this.cooldown = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Consecutive failures that open the circuit.
  final int failureThreshold;

  /// How long the circuit stays open before allowing a trial request.
  final Duration cooldown;

  /// Injectable clock so the 30 s transition is testable without waiting.
  final DateTime Function() _clock;

  CircuitState _state = CircuitState.closed;
  int _consecutiveFailures = 0;
  DateTime? _openedAt;

  /// True while a half-open trial request is running, so a burst of callers
  /// produces exactly **one** trial instead of all of them trying at once.
  bool _trialInFlight = false;

  CircuitState get state {
    // Reading the state lazily promotes open → halfOpen once the cooldown has
    // elapsed, so callers never observe a stale `open` after the window passed.
    if (_state == CircuitState.open && _cooldownElapsed) {
      _state = CircuitState.halfOpen;
      _trialInFlight = false;
    }
    return _state;
  }

  int get consecutiveFailures => _consecutiveFailures;

  Duration? get retryAfter {
    if (_state != CircuitState.open || _openedAt == null) return null;
    final elapsed = _clock().difference(_openedAt!);
    final remaining = cooldown - elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  bool get _cooldownElapsed {
    final openedAt = _openedAt;
    if (openedAt == null) return true;
    return _clock().difference(openedAt) >= cooldown;
  }

  /// True when a request may be attempted right now.
  ///
  /// In `halfOpen` this returns true for the **first** caller only and marks the
  /// trial as taken; subsequent callers are refused until that trial reports
  /// success or failure. Allowing all of them would defeat the purpose of the
  /// half-open state (it would let the whole thundering herd back in on a
  /// still-broken server).
  bool get allowsRequest {
    switch (state) {
      case CircuitState.closed:
        return true;
      case CircuitState.open:
        return false;
      case CircuitState.halfOpen:
        if (_trialInFlight) return false;
        _trialInFlight = true;
        return true;
    }
  }

  /// Records a successful request.
  ///
  /// Any success closes the circuit: in `halfOpen` that is the trial succeeding,
  /// and in `closed` it confirms health and resets the counter.
  void recordSuccess() {
    _consecutiveFailures = 0;
    _trialInFlight = false;
    _openedAt = null;
    _state = CircuitState.closed;
  }

  /// Records a failed request.
  ///
  /// A failure in `halfOpen` immediately re-opens the circuit and restarts the
  /// cooldown — there is no point counting to `failureThreshold` again, since the
  /// trial already proved the server is still down.
  void recordFailure() {
    _trialInFlight = false;
    if (state == CircuitState.halfOpen) {
      _open();
      return;
    }
    _consecutiveFailures++;
    if (_consecutiveFailures >= failureThreshold) _open();
  }

  void _open() {
    _state = CircuitState.open;
    _openedAt = _clock();
    _trialInFlight = false;
  }

  /// Forces the breaker back to a clean closed state (used on explicit user
  /// "retry" actions and in tests).
  void reset() {
    _state = CircuitState.closed;
    _consecutiveFailures = 0;
    _openedAt = null;
    _trialInFlight = false;
  }

  /// Throws [CircuitOpenException] if the circuit refuses the request.
  void guard() {
    if (!allowsRequest) {
      throw CircuitOpenException(retryAfter: retryAfter);
    }
  }
}
