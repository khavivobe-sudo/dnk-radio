import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'api_exception.dart';

/// Retry classification for one failed attempt.
///
/// Kept separate from the policy itself so it is trivially unit-testable: the
/// decision "should this error be retried at all?" is the part with the real
/// risk (retrying a `POST` that already charged diamonds would be a bug), and
/// it must not need a clock or an RNG to verify.
enum RetryDecision {
  /// The error is transient and the request may be attempted again.
  retry,

  /// The error is final: retrying cannot help or is unsafe.
  noRetry,
}

/// Exponential-backoff-with-full-jitter retry policy.
///
/// The formula is the AWS "full jitter" one:
///
/// ```
/// delay = random(0, min(cap, base * 2^attempt))
/// ```
///
/// Full jitter (uniform over the whole window) rather than "equal jitter" is
/// deliberate: it spreads a thundering herd of reconnecting clients across the
/// entire window instead of clustering them at the half-way point, which is
/// exactly the failure mode after a server restart.
///
/// **Safety.** Only *idempotent* requests are retried by default. A retried
/// `POST /gifts/send` that had actually succeeded server-side would charge the
/// user twice, so the method itself gates the policy even before the status code
/// is considered.
class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 3,
    this.baseDelay = const Duration(milliseconds: 300),
    this.capDelay = const Duration(seconds: 8),
    this.jitter = true,
    this.retryOn503 = true,
    this.random,
  });

  /// Total attempts including the first one. `3` means "try, then up to 2
  /// retries".
  final int maxAttempts;

  final Duration baseDelay;
  final Duration capDelay;

  /// Disable only in tests that assert exact delays.
  final bool jitter;

  final bool retryOn503;

  /// Injectable RNG so tests are deterministic.
  final math.Random? random;



  /// No retries at all — used for non-idempotent calls and for the token-refresh
  /// path (which must never be retried from here; it has its own single-flight).
  static const RetryPolicy none = RetryPolicy(maxAttempts: 1);

  /// The house default: safe for GET/PUT/DELETE.
  static const RetryPolicy idempotent = RetryPolicy();

  /// Explicit custom policy.
  static RetryPolicy custom({
    int maxAttempts = 3,
    Duration baseDelay = const Duration(milliseconds: 300),
    Duration capDelay = const Duration(seconds: 8),
    bool jitter = true,
    bool retryOn503 = true,
  }) => RetryPolicy(
    maxAttempts: maxAttempts,
    baseDelay: baseDelay,
    capDelay: capDelay,
    jitter: jitter,
    retryOn503: retryOn503,
  );

  /// `true` when this method may be retried without risking a duplicate side
  /// effect. `POST` and `PATCH` are **not** idempotent by default.
  static bool isIdempotentMethod(String method) {
    switch (method.toUpperCase()) {
      case 'GET':
      case 'HEAD':
      case 'PUT':
      case 'DELETE':
      case 'OPTIONS':
        return true;
      default:
        return false;
    }
  }

  /// The policy that applies to [method] unless the caller opted in explicitly.
  RetryPolicy forMethod(String method) =>
      isIdempotentMethod(method) ? this : RetryPolicy.none;

  /// Classifies a thrown [ApiException].
  ///
  /// Network failures and a small set of transient statuses are retryable; every
  /// 4xx other than 408/429 is final. **401 is explicitly not retryable here**:
  /// token refresh already owns that path, and retrying from this layer would
  /// create the infinite loop `401 → refresh → 401 → refresh …`.
  RetryDecision classifyError(ApiException error) {
    if (error.isNetwork) return RetryDecision.retry;

    final status = error.statusCode;
    if (status == 0) return RetryDecision.noRetry; // non-HTTP failure
    // 429 is retryable ONLY when the server told us how long to wait. Without a
    // `Retry-After` we would be guessing, and blind retries against a rate limiter
    // are how "lướt nhanh bị chặn" used to turn into a self-inflicted lockout:
    // each rejected read immediately retried, spent another token, and pushed the
    // recovery further away. A 429 with no hint is a stop signal, not a hiccup.
    if (status == 429) {
      final hint = error.retryAfter;
      if (hint == null || hint <= Duration.zero) return RetryDecision.noRetry;
      return RetryDecision.retry;
    }
    if (status == 408) return RetryDecision.retry;
    if (status >= 500 && status <= 504) {
      if (status == 503 && !retryOn503) return RetryDecision.noRetry;
      return RetryDecision.retry;
    }
    return RetryDecision.noRetry;
  }

  /// Classifies a raw thrown object.
  ///
  /// The client normalises every transport failure into [ApiException.network],
  /// so `SocketException`/`TimeoutException` are handled defensively here for
  /// callers that wrap the transport themselves (and for tests).
  RetryDecision classify(Object error) {
    if (error is ApiException) return classifyError(error);
    if (error is SocketException || error is TimeoutException) {
      return RetryDecision.retry;
    }
    return RetryDecision.noRetry;
  }

  /// Delay before retry number [attempt] (0-based: the delay *after* the first
  /// failure is `attempt == 0`).
  ///
  /// A `Retry-After` hint, when the server sent one, **always wins** over the
  /// computed backoff — it is the server telling us exactly when it is ready.
  Duration delayFor(int attempt, {Duration? retryAfter}) {
    if (retryAfter != null && retryAfter > Duration.zero) {
      // Still clamp to the cap so a hostile/buggy `Retry-After: 3600` cannot
      // park a request for an hour.
      return retryAfter > capDelay ? capDelay : retryAfter;
    }
    final expMs = baseDelay.inMilliseconds * math.pow(2, math.max(0, attempt));
    final capped = math.min(capDelay.inMilliseconds.toDouble(), expMs.toDouble());
    if (!jitter) return Duration(milliseconds: capped.round());
    final rnd = random ?? math.Random();
    return Duration(milliseconds: rnd.nextInt(math.max(1, capped.round())));
  }

  /// Parses a `Retry-After` header value (delta-seconds form).
  ///
  /// The HTTP-date form is intentionally ignored: the backend only ever sends
  /// seconds, and parsing dates would introduce a clock-skew failure mode for
  /// no gain.
  static Duration? parseRetryAfter(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final seconds = int.tryParse(trimmed);
    if (seconds == null || seconds < 0) return null;
    return Duration(seconds: seconds);
  }

  /// True when another attempt is allowed after [attempt] failures.
  bool canRetryAfter(int attempt) => attempt + 1 < maxAttempts;
}
