import 'package:flutter/foundation.dart';

/// Runtime switches for the API resilience layers.
///
/// These are **not** compile-time `dart-define`s on purpose: QA needs to flip the
/// breaker/metrics on a running build to reproduce a bug, and a compile-time flag
/// would require a full rebuild. They can still be set once at boot from
/// `main.dart` if a build should ship with resilience disabled.
///
/// Defaults:
///  * [resilienceEnabled] — on. Retry/dedupe/breaker are pure wins on a bad
///    network and the whole point of this layer.
///  * [metricsEnabled] — on in debug only. Release builds pay nothing.
class ApiConfig {
  ApiConfig._();

  /// Master switch for retry + dedupe + circuit breaker.
  ///
  /// Set to `false` to reproduce the pre-resilience behaviour exactly (useful
  /// when bisecting an issue that only appears under retry).
  static bool resilienceEnabled = true;

  /// Record per-endpoint latency/counters. Defaults to debug builds only.
  static bool metricsEnabled = kDebugMode;

  /// Retry count for idempotent requests (see `RetryPolicy.idempotent`).
  static int maxAttempts = 3;

  /// Circuit breaker failure threshold before opening.
  static int breakerThreshold = 5;

  /// How long the breaker stays open.
  static Duration breakerCooldown = const Duration(seconds: 30);

  /// How often to probe `/health` while offline.
  static Duration offlineProbeInterval = const Duration(seconds: 20);

  /// Per-attempt socket timeout.
  ///
  /// There was no timeout before this upgrade: a half-open TCP connection (a
  /// phone switching from Wi-Fi to cellular) could hang a request until the OS
  /// gave up minutes later, which is the worst possible UX and also made the
  /// retry layer pointless (nothing to retry while the first attempt never
  /// returns).
  static Duration requestTimeout = const Duration(seconds: 15);

  /// Restores every switch to its default.
  static void resetToDefaults() {
    resilienceEnabled = true;
    metricsEnabled = kDebugMode;
    maxAttempts = 3;
    breakerThreshold = 5;
    breakerCooldown = const Duration(seconds: 30);
    offlineProbeInterval = const Duration(seconds: 20);
  }
}
