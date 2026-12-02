import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dnk_radio/core/api/api_config.dart';
import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/api/api_metrics.dart';
import 'package:dnk_radio/core/api/circuit_breaker.dart';
import 'package:dnk_radio/core/api/request_deduper.dart';
import 'package:dnk_radio/core/api/retry_policy.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests for the API resilience layer.
///
/// Everything here is pure Dart (no HTTP server, no plugin channels), so the
/// suite is fast and deterministic. The retry *timing* is tested through the
/// pure `delayFor` function rather than by sleeping, and the breaker's 30-second
/// cooldown is tested through an injected clock rather than by waiting 30
/// seconds — a test that actually sleeps 30 s would be deleted by the next
/// person who has to run it.
void main() {
  group('RetryPolicy — classification', () {
    test('retries network errors', () {
      final policy = RetryPolicy.idempotent;
      expect(
        policy.classifyError(ApiException.network()),
        RetryDecision.retry,
      );
      expect(
        policy.classify(const SocketException('no route')),
        RetryDecision.retry,
      );
      expect(
        policy.classify(TimeoutException('slow')),
        RetryDecision.retry,
      );
    });

    test('retries the transient statuses', () {
      final policy = RetryPolicy.idempotent;
      // 429 is deliberately NOT in this list. A rate-limit rejection is only
      // retryable when the server told us how long to wait; blind retries against
      // a limiter are what turned "lướt nhanh bị chặn" into a self-inflicted
      // lockout (each rejected read immediately retried and spent another token).
      // See the dedicated 429 tests below.
      for (final status in <int>[408, 500, 501, 502, 503, 504]) {
        expect(
          policy.classifyError(ApiException.fromHttp(status, '')),
          RetryDecision.retry,
          reason: '$status should be retryable',
        );
      }
    });

    test('429 without a Retry-After hint is final, not retried', () {
      // No hint means the server is not telling us when its bucket refills.
      // Guessing would deepen the hole.
      final policy = RetryPolicy.idempotent;
      expect(
        policy.classifyError(ApiException.fromHttp(429, '')),
        RetryDecision.noRetry,
        reason: 'a bare 429 is a stop signal',
      );
    });

    test('429 with a Retry-After hint IS retried, and honours the hint', () {
      final policy = RetryPolicy.idempotent;
      final error = ApiException.fromHttp(429, '')
        ..retryAfter = const Duration(seconds: 7);
      expect(policy.classifyError(error), RetryDecision.retry);
      // The server's hint wins over the exponential estimate.
      expect(
        policy.delayFor(0, retryAfter: error.retryAfter),
        const Duration(seconds: 7),
        reason: 'the server knows when its bucket refills; we are guessing',
      );
    });

    test('429 does not count as a server-health failure', () {
      // "The server is up and pacing you" is the opposite of unhealthy. Counting
      // it tripped the circuit breaker and took the app offline for the device.
      expect(
        ApiClient.isServerHealthFailureForTest(ApiException.fromHttp(429, '')),
        isFalse,
      );
    });

    test('does NOT retry the final client statuses', () {
      final policy = RetryPolicy.idempotent;
      for (final status in <int>[400, 401, 403, 404, 409, 422]) {
        expect(
          policy.classifyError(ApiException.fromHttp(status, '')),
          RetryDecision.noRetry,
          reason: '$status must never be retried',
        );
      }
    });

    test('401 is never retried here (token refresh owns that path)', () {
      // Retrying a 401 in this layer would loop forever against the refresh
      // endpoint, which is exactly the bug this constraint exists to prevent.
      final policy = RetryPolicy.idempotent;
      expect(
        policy.classifyError(ApiException.fromHttp(401, '')),
        RetryDecision.noRetry,
      );
      expect(
        policy.classifyError(
          ApiException(code: 'TOKEN_EXPIRED', message: 'x', statusCode: 401),
        ),
        RetryDecision.noRetry,
      );
    });

    test('503 can be switched off', () {
      const policy = RetryPolicy(retryOn503: false);
      expect(
        policy.classifyError(ApiException.fromHttp(503, '')),
        RetryDecision.noRetry,
      );
    });

    test('unknown raw objects are not retried', () {
      expect(
        RetryPolicy.idempotent.classify(StateError('bug')),
        RetryDecision.noRetry,
      );
    });
  });

  group('RetryPolicy — idempotency', () {
    test('GET/HEAD/PUT/DELETE/OPTIONS are idempotent', () {
      for (final m in <String>['GET', 'HEAD', 'PUT', 'DELETE', 'OPTIONS']) {
        expect(RetryPolicy.isIdempotentMethod(m), isTrue, reason: m);
      }
    });

    test('POST and PATCH are not', () {
      // Retrying a POST that already charged diamonds would double-charge.
      expect(RetryPolicy.isIdempotentMethod('POST'), isFalse);
      expect(RetryPolicy.isIdempotentMethod('PATCH'), isFalse);
    });

    test('forMethod downgrades POST to the no-retry policy', () {
      final policy = RetryPolicy.idempotent.forMethod('POST');
      expect(policy.maxAttempts, 1);
      expect(policy.canRetryAfter(0), isFalse);
      expect(RetryPolicy.idempotent.forMethod('GET').maxAttempts, 3);
    });
  });

  group('RetryPolicy — attempts and backoff', () {
    test('max 3 attempts means 2 retries', () {
      final policy = RetryPolicy.custom(maxAttempts: 3);
      expect(policy.canRetryAfter(0), isTrue); // after 1st failure
      expect(policy.canRetryAfter(1), isTrue); // after 2nd failure
      expect(policy.canRetryAfter(2), isFalse); // 3 attempts used up
    });

    test('RetryPolicy.none never allows a retry', () {
      expect(RetryPolicy.none.maxAttempts, 1);
      expect(RetryPolicy.none.canRetryAfter(0), isFalse);
    });

    test('full-jitter delay stays within the exponential window', () {
      final policy = RetryPolicy.custom(
        jitter: true,
        baseDelay: const Duration(milliseconds: 300),
      );
      for (var attempt = 0; attempt < 6; attempt++) {
        final cap = math.min(8000, 300 * math.pow(2, attempt)).toDouble();
        for (var i = 0; i < 40; i++) {
          final d = policy.delayFor(attempt);
          expect(d.inMilliseconds, greaterThanOrEqualTo(0));
          expect(
            d.inMilliseconds.toDouble(),
            lessThanOrEqualTo(cap),
            reason: 'attempt $attempt exceeded the window',
          );
        }
        // Reset is unnecessary: `random` is injected into the policy, and a
        // fresh policy per attempt keeps the window check independent.
      }
    });

    test('no jitter is exactly exponential and capped at 8s', () {
      final policy = RetryPolicy.custom(
        jitter: false,
        baseDelay: const Duration(milliseconds: 300),
        capDelay: const Duration(seconds: 8),
      );
      expect(policy.delayFor(0).inMilliseconds, 300);
      expect(policy.delayFor(1).inMilliseconds, 600);
      expect(policy.delayFor(2).inMilliseconds, 1200);
      expect(policy.delayFor(3).inMilliseconds, 2400);
      // 300 * 2^10 = 307200 ms, capped.
      expect(policy.delayFor(10).inMilliseconds, 8000);
    });

    test('Retry-After overrides the computed backoff', () {
      final policy = RetryPolicy.custom(jitter: false);
      expect(
        policy.delayFor(5, retryAfter: const Duration(seconds: 2)).inMilliseconds,
        2000,
      );
    });

    test('Retry-After is clamped to the cap', () {
      final policy = RetryPolicy.custom(capDelay: const Duration(seconds: 8));
      expect(
        policy.delayFor(0, retryAfter: const Duration(hours: 1)).inMilliseconds,
        8000,
      );
    });

    test('parses the Retry-After header', () {
      expect(RetryPolicy.parseRetryAfter('5'), const Duration(seconds: 5));
      expect(RetryPolicy.parseRetryAfter(' 12 '), const Duration(seconds: 12));
      expect(RetryPolicy.parseRetryAfter('0'), Duration.zero);
      expect(RetryPolicy.parseRetryAfter(null), isNull);
      expect(RetryPolicy.parseRetryAfter(''), isNull);
      expect(RetryPolicy.parseRetryAfter('soon'), isNull);
      expect(RetryPolicy.parseRetryAfter('-3'), isNull);
    });
  });

  group('RequestDeduper', () {
    test('two calls with the same key produce one request', () async {
      final deduper = RequestDeduper();
      var calls = 0;
      var release = Completer<void>();

      Future<int> work() async {
        calls++;
        await release.future;
        return 42;
      }

      final a = deduper.run<int>('GET /x', work);
      final b = deduper.run<int>('GET /x', work);
      expect(calls, 1, reason: 'the second call must share the first');

      release.complete();
      expect(await a, 42);
      expect(await b, 42);
      expect(calls, 1);
      release = Completer<void>(); // keep the analyzer quiet about reuse
    });

    test('different keys produce two requests', () async {
      final deduper = RequestDeduper();
      var calls = 0;
      Future<int> work() async {
        calls++;
        return calls;
      }

      final results = await Future.wait<int>([
        deduper.run<int>('GET /a', work),
        deduper.run<int>('GET /b', work),
      ]);
      expect(calls, 2);
      expect(results, <int>[1, 2]);
    });

    test('the entry is cleared after success', () async {
      final deduper = RequestDeduper();
      await deduper.run<int>('k', () async => 1);
      expect(deduper.isInFlight('k'), isFalse);
      expect(deduper.inFlightCount, 0);

      // A later call must start a fresh request, not replay a cached value.
      final second = await deduper.run<int>('k', () async => 2);
      expect(second, 2);
    });

    test('a failed future is removed so later calls still work', () async {
      final deduper = RequestDeduper();
      await expectLater(
        deduper.run<int>('k', () async => throw ApiException.network()),
        throwsA(isA<ApiException>()),
      );
      expect(deduper.isInFlight('k'), isFalse,
          reason: 'a stale rejection would break the key forever');

      // The key must be usable again.
      expect(await deduper.run<int>('k', () async => 7), 7);
    });

    test('concurrent callers all receive the shared failure', () async {
      final deduper = RequestDeduper();
      var calls = 0;
      final release = Completer<void>();
      Future<int> fail() async {
        calls++;
        await release.future;
        throw ApiException.network();
      }

      final a = deduper.run<int>('k', fail);
      final b = deduper.run<int>('k', fail);
      release.complete();
      await expectLater(a, throwsA(isA<ApiException>()));
      await expectLater(b, throwsA(isA<ApiException>()));
      expect(calls, 1);
      expect(deduper.inFlightCount, 0);
    });

    test('keyFor sorts query parameters', () {
      final k1 = RequestDeduper.keyFor('GET', '/rooms', {'b': 2, 'a': 1});
      final k2 = RequestDeduper.keyFor('GET', '/rooms', {'a': 1, 'b': 2});
      expect(k1, k2);
    });

    test('keyFor distinguishes method and path', () {
      expect(
        RequestDeduper.keyFor('GET', '/a'),
        isNot(RequestDeduper.keyFor('DELETE', '/a')),
      );
      expect(
        RequestDeduper.keyFor('GET', '/a'),
        isNot(RequestDeduper.keyFor('GET', '/b')),
      );
    });

    test('keyFor ignores null query values', () {
      expect(
        RequestDeduper.keyFor('GET', '/a', {'x': null}),
        RequestDeduper.keyFor('GET', '/a'),
      );
    });

    test('clear drops in-flight entries', () async {
      final deduper = RequestDeduper();
      final release = Completer<int>();
      final pending = deduper.run<int>('k', () => release.future);
      expect(deduper.inFlightCount, 1);
      deduper.clear();
      expect(deduper.inFlightCount, 0);
      release.complete(1);
      await pending;
    });
  });

  group('CircuitBreaker', () {
    test('starts closed and allows requests', () {
      final breaker = CircuitBreaker();
      expect(breaker.state, CircuitState.closed);
      expect(breaker.allowsRequest, isTrue);
      expect(breaker.consecutiveFailures, 0);
    });

    test('5 consecutive failures open the circuit', () {
      final breaker = CircuitBreaker(failureThreshold: 5);
      for (var i = 0; i < 4; i++) {
        breaker.recordFailure();
        expect(breaker.state, CircuitState.closed, reason: 'after ${i + 1}');
      }
      breaker.recordFailure(); // 5th
      expect(breaker.state, CircuitState.open);
      expect(breaker.allowsRequest, isFalse);
    });

    test('a success resets the failure counter', () {
      final breaker = CircuitBreaker(failureThreshold: 5);
      for (var i = 0; i < 4; i++) {
        breaker.recordFailure();
      }
      breaker.recordSuccess();
      expect(breaker.consecutiveFailures, 0);
      // It now takes another full 5 failures to open.
      for (var i = 0; i < 4; i++) {
        breaker.recordFailure();
      }
      expect(breaker.state, CircuitState.closed);
    });

    test('an open circuit throws CircuitOpenException with a VI message', () {
      final breaker = CircuitBreaker(failureThreshold: 1);
      breaker.recordFailure();
      expect(breaker.state, CircuitState.open);

      expect(() => breaker.guard(), throwsA(isA<CircuitOpenException>()));
      try {
        breaker.guard();
        fail('guard should have thrown');
      } on CircuitOpenException catch (e) {
        expect(e.friendly, contains('Máy chủ'));
      }
    });

    test('after the cooldown it becomes halfOpen', () {
      var now = DateTime(2026, 1, 1, 12);
      final breaker = CircuitBreaker(
        failureThreshold: 1,
        cooldown: const Duration(seconds: 30),
        clock: () => now,
      );
      breaker.recordFailure();
      expect(breaker.state, CircuitState.open);

      now = now.add(const Duration(seconds: 29));
      expect(breaker.state, CircuitState.open, reason: 'still cooling down');

      now = now.add(const Duration(seconds: 2)); // 31 s total
      expect(breaker.state, CircuitState.halfOpen);
    });

    test('halfOpen allows exactly one trial request', () {
      var now = DateTime(2026, 1, 1, 12);
      final breaker = CircuitBreaker(
        failureThreshold: 1,
        cooldown: const Duration(seconds: 30),
        clock: () => now,
      );
      breaker.recordFailure();
      now = now.add(const Duration(seconds: 31));

      expect(breaker.state, CircuitState.halfOpen);
      expect(breaker.allowsRequest, isTrue, reason: 'the trial');
      expect(breaker.allowsRequest, isFalse,
          reason: 'a second caller must wait for the trial result');
    });

    test('a successful trial closes the circuit', () {
      var now = DateTime(2026, 1, 1, 12);
      final breaker = CircuitBreaker(
        failureThreshold: 1,
        cooldown: const Duration(seconds: 30),
        clock: () => now,
      );
      breaker.recordFailure();
      now = now.add(const Duration(seconds: 31));
      expect(breaker.allowsRequest, isTrue); // take the trial
      breaker.recordSuccess();

      expect(breaker.state, CircuitState.closed);
      expect(breaker.allowsRequest, isTrue);
      expect(breaker.consecutiveFailures, 0);
    });

    test('a failed trial re-opens and restarts the cooldown', () {
      var now = DateTime(2026, 1, 1, 12);
      final breaker = CircuitBreaker(
        failureThreshold: 5,
        cooldown: const Duration(seconds: 30),
        clock: () => now,
      );
      // Open it.
      for (var i = 0; i < 5; i++) {
        breaker.recordFailure();
      }
      expect(breaker.state, CircuitState.open);

      now = now.add(const Duration(seconds: 31));
      expect(breaker.state, CircuitState.halfOpen);
      expect(breaker.allowsRequest, isTrue); // the trial
      breaker.recordFailure(); // trial fails

      expect(breaker.state, CircuitState.open,
          reason: 'a failed trial must re-open immediately, not count to 5');
      expect(breaker.allowsRequest, isFalse);

      // The cooldown restarted from the failure.
      now = now.add(const Duration(seconds: 29));
      expect(breaker.state, CircuitState.open);
      now = now.add(const Duration(seconds: 2));
      expect(breaker.state, CircuitState.halfOpen);
    });

    test('retryAfter reports the remaining cooldown', () {
      var now = DateTime(2026, 1, 1, 12);
      final breaker = CircuitBreaker(
        failureThreshold: 1,
        cooldown: const Duration(seconds: 30),
        clock: () => now,
      );
      breaker.recordFailure();
      expect(breaker.retryAfter?.inSeconds, 30);

      now = now.add(const Duration(seconds: 10));
      expect(breaker.retryAfter?.inSeconds, 20);
    });

    test('reset returns to a clean closed state', () {
      final breaker = CircuitBreaker(failureThreshold: 1);
      breaker.recordFailure();
      expect(breaker.state, CircuitState.open);
      breaker.reset();
      expect(breaker.state, CircuitState.closed);
      expect(breaker.consecutiveFailures, 0);
      expect(breaker.allowsRequest, isTrue);
    });
  });

  group('ApiMetrics', () {
    test('counts totals, successes and failures', () {
      final metrics = ApiMetrics();
      metrics.record(
        method: 'GET',
        endpoint: '/a',
        latency: const Duration(milliseconds: 10),
        ok: true,
      );
      metrics.record(
        method: 'GET',
        endpoint: '/a',
        latency: const Duration(milliseconds: 20),
        ok: false,
      );

      expect(metrics.total, 2);
      expect(metrics.success, 1);
      expect(metrics.failure, 1);
    });

    test('does nothing when disabled', () {
      final metrics = ApiMetrics(enabled: false);
      metrics.record(
        method: 'GET',
        endpoint: '/a',
        latency: const Duration(milliseconds: 5),
        ok: true,
      );
      metrics.recordRetry();
      expect(metrics.total, 0);
      expect(metrics.retries, 0);
      expect(metrics.snapshot()['endpoints'], isEmpty);
    });

    test('counts retries, both recorded directly and per attempt', () {
      final metrics = ApiMetrics();
      metrics.recordRetry();
      metrics.record(
        method: 'GET',
        endpoint: '/a',
        latency: const Duration(milliseconds: 5),
        ok: true,
        retryCount: 2,
      );
      expect(metrics.retries, 3);
    });

    test('groups by method + endpoint', () {
      final metrics = ApiMetrics();
      metrics.record(
        method: 'GET',
        endpoint: '/api/v1/rooms/:id',
        latency: const Duration(milliseconds: 1),
        ok: true,
      );
      metrics.record(
        method: 'POST',
        endpoint: '/api/v1/rooms/:id',
        latency: const Duration(milliseconds: 1),
        ok: true,
      );

      final snap = metrics.snapshot();
      final endpoints = snap['endpoints'] as Map;
      expect(endpoints.length, 2);
      expect(endpoints.containsKey('GET /api/v1/rooms/:id'), isTrue);
      expect(endpoints.containsKey('POST /api/v1/rooms/:id'), isTrue);
    });

    test('ring buffer never grows past the cap', () {
      final metrics = ApiMetrics(samplesPerEndpoint: 200);
      for (var i = 0; i < 1000; i++) {
        metrics.record(
          method: 'GET',
          endpoint: '/a',
          latency: Duration(milliseconds: i),
          ok: true,
        );
      }
      final snap = metrics.snapshot();
      final endpoints = snap['endpoints'] as Map;
      final bucket = endpoints['GET /a'] as Map;
      expect(bucket['count'], 1000, reason: 'the counter still sees every call');
      expect(bucket['samples'], 200, reason: 'but the ring stays bounded');
    });

    test('p50 and p95 are computed from the retained samples', () {
      final metrics = ApiMetrics(samplesPerEndpoint: 200);
      for (var i = 1; i <= 100; i++) {
        metrics.record(
          method: 'GET',
          endpoint: '/a',
          latency: Duration(milliseconds: i),
          ok: true,
        );
      }
      final p50 = metrics.percentile('GET', '/a', 50);
      final p95 = metrics.percentile('GET', '/a', 95);
      expect(p50, isNotNull);
      expect(p95, isNotNull);
      expect(p50!, inInclusiveRange(49, 51));
      expect(p95!, inInclusiveRange(94, 96));
      expect(p95, greaterThan(p50));
    });

    test('percentile of an unknown endpoint is null, not zero', () {
      final metrics = ApiMetrics();
      expect(metrics.percentile('GET', '/never', 50), isNull);
    });

    test('snapshot has the documented shape', () {
      final metrics = ApiMetrics();
      metrics.record(
        method: 'GET',
        endpoint: '/a',
        latency: const Duration(milliseconds: 3),
        ok: true,
      );
      final snap = metrics.snapshot();
      expect(snap['total'], 1);
      expect(snap['success'], 1);
      expect(snap['failure'], 0);
      expect(snap['retries'], 0);
      expect(snap['endpoints'], isA<Map>());
    });

    test('reset clears everything', () {
      final metrics = ApiMetrics();
      metrics.record(
        method: 'GET',
        endpoint: '/a',
        latency: const Duration(milliseconds: 3),
        ok: false,
      );
      metrics.reset();
      expect(metrics.total, 0);
      expect(metrics.success, 0);
      expect(metrics.failure, 0);
      expect(metrics.retries, 0);
      expect(metrics.snapshot()['endpoints'], isEmpty);
    });
  });

  group('ConnectivityState', () {
    test('starts optimistically online', () {
      final state = ConnectivityState(probe: () async => true);
      expect(state.online, isTrue);
      expect(state.lastOnlineAt.value, isNull);
      state.dispose();
    });

    test('markOffline then markOnline flips the notifiers', () {
      final state = ConnectivityState(probe: () async => true);
      final observed = <bool>[];
      state.isOnline.addListener(() => observed.add(state.isOnline.value));

      state.markOffline();
      expect(state.online, isFalse);

      state.markOnline();
      expect(state.online, isTrue);
      expect(state.lastOnlineAt.value, isNotNull);
      expect(observed, <bool>[false, true]);
      state.dispose();
    });

    test('markOnline is idempotent for the boolean', () {
      final state = ConnectivityState(probe: () async => true);
      var notifications = 0;
      state.isOnline.addListener(() => notifications++);
      state.markOnline();
      state.markOnline();
      // Already true: no redundant notifications (ValueNotifier only fires on a
      // real change, and the guard preserves that).
      expect(notifications, 0);
      state.dispose();
    });

    test('probeNow flips back online when the probe succeeds', () async {
      var reachable = false;
      final state = ConnectivityState(
        probe: () async => reachable,
        probeInterval: const Duration(hours: 1), // no polling during the test
      );
      state.markOffline();
      expect(state.online, isFalse);

      await state.probeNow(); // still unreachable
      expect(state.online, isFalse);

      reachable = true;
      await state.probeNow();
      expect(state.online, isTrue);
      state.dispose();
    });

    test('a throwing probe keeps the offline state and does not crash',
        () async {
      final state = ConnectivityState(
        probe: () async => throw const SocketException('down'),
        probeInterval: const Duration(hours: 1),
      );
      state.markOffline();
      await state.probeNow();
      expect(state.online, isFalse);
      state.dispose();
    });

    test('probe: null disables polling entirely', () async {
      final state = ConnectivityState(probe: null);
      state.markOffline();
      expect(state.online, isFalse);
      // Must not throw or hang with no probe configured.
      await state.probeNow();
      expect(state.online, isFalse);
      state.dispose();
    });

    test('reset returns to the optimistic state', () {
      final state = ConnectivityState(probe: () async => true);
      state.markOffline();
      state.reset();
      expect(state.online, isTrue);
      expect(state.lastOnlineAt.value, isNull);
      state.dispose();
    });

    test('disposing after offline cancels the probe timer', () {
      final state = ConnectivityState(
        probe: () async => false,
        probeInterval: const Duration(milliseconds: 10),
      );
      state.markOffline();
      // If dispose left the timer running, the test framework would flag the
      // pending timer at the end of the test.
      state.dispose();
    });
  });

  group('ApiConfig', () {
    test('defaults are the documented ones', () {
      ApiConfig.resetToDefaults();
      expect(ApiConfig.resilienceEnabled, isTrue);
      expect(ApiConfig.maxAttempts, 3);
      expect(ApiConfig.breakerThreshold, 5);
      expect(ApiConfig.breakerCooldown, const Duration(seconds: 30));
      expect(ApiConfig.offlineProbeInterval, const Duration(seconds: 20));
      expect(ApiConfig.requestTimeout, const Duration(seconds: 15));
    });

    test('resetToDefaults restores a mutated config', () {
      ApiConfig.resilienceEnabled = false;
      ApiConfig.maxAttempts = 99;
      ApiConfig.resetToDefaults();
      expect(ApiConfig.resilienceEnabled, isTrue);
      expect(ApiConfig.maxAttempts, 3);
    });
  });
}
