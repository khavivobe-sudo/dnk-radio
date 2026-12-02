import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Local-only request telemetry.
///
/// **Privacy:** nothing here is ever sent to the network. There are no headers,
/// no bodies, no tokens and no user ids — only the HTTP method, the *route
/// template* and a latency. It exists so a QA engineer can ask "what is slow /
/// what is failing" without attaching a debugger, and so a bug report can paste
/// one map.
///
/// Latency is kept as a bounded ring buffer per endpoint: a chatty screen can
/// fire thousands of requests in a session, and an unbounded list would be a
/// slow memory leak that only shows up after hours of use.
class ApiMetrics {
  ApiMetrics({this.enabled = true, this.samplesPerEndpoint = 200});

  /// When false every record call is a cheap no-op (release builds).
  final bool enabled;

  /// Ring-buffer capacity per endpoint.
  final int samplesPerEndpoint;

  int _total = 0;
  int _success = 0;
  int _failure = 0;
  int _retries = 0;

  /// Per-endpoint counters plus the bounded latency ring.
  final Map<String, _EndpointMetrics> _endpoints = <String, _EndpointMetrics>{};

  int get total => _total;
  int get success => _success;
  int get failure => _failure;
  int get retries => _retries;

  /// Records one finished attempt.
  ///
  /// [endpoint] should be a **route template** (`GET /api/v1/rooms/:id`), not the
  /// concrete path: keying on `GET /api/v1/rooms/abc123` would create one bucket
  /// per room and the snapshot would be meaningless.
  void record({
    required String method,
    required String endpoint,
    required Duration latency,
    required bool ok,
    int retryCount = 0,
  }) {
    if (!enabled) return;
    _total++;
    if (ok) {
      _success++;
    } else {
      _failure++;
    }
    if (retryCount > 0) _retries += retryCount;

    final key = '${method.toUpperCase()} $endpoint';
    final bucket = _endpoints.putIfAbsent(key, _EndpointMetrics.new);
    bucket.count++;
    if (ok) {
      bucket.success++;
    } else {
      bucket.failure++;
    }
    bucket.latencies.addLast(latency.inMicroseconds);
    if (bucket.latencies.length > samplesPerEndpoint) {
      bucket.latencies.removeFirst();
    }
  }

  /// Records a retry that was scheduled (counted separately from the attempt).
  void recordRetry() {
    if (!enabled) return;
    _retries++;
  }

  /// Percentile latency for one endpoint, in milliseconds.
  ///
  /// Uses nearest-rank on a sorted copy, which is the standard definition and is
  /// cheap at 200 samples. Returns `null` when the endpoint has no samples (never
  /// a fabricated `0`).
  double? percentile(String method, String endpoint, int p) {
    final bucket = _endpoints['${method.toUpperCase()} $endpoint'];
    if (bucket == null || bucket.latencies.isEmpty) return null;
    final sorted = bucket.latencies.toList()..sort();
    final rank = ((p / 100) * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[rank - 1] / 1000.0;
  }

  /// A plain map for debug overlays / QA logs.
  Map<String, dynamic> snapshot() {
    final endpoints = <String, dynamic>{};
    for (final entry in _endpoints.entries) {
      final bucket = entry.value;
      endpoints[entry.key] = <String, dynamic>{
        'count': bucket.count,
        'success': bucket.success,
        'failure': bucket.failure,
        'p50Ms': _percentileOf(bucket, 50),
        'p95Ms': _percentileOf(bucket, 95),
        'samples': bucket.latencies.length,
      };
    }
    return <String, dynamic>{
      'total': _total,
      'success': _success,
      'failure': _failure,
      'retries': _retries,
      'endpoints': endpoints,
    };
  }

  static double? _percentileOf(_EndpointMetrics bucket, int p) {
    if (bucket.latencies.isEmpty) return null;
    final sorted = bucket.latencies.toList()..sort();
    final rank = ((p / 100) * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[rank - 1] / 1000.0;
  }

  /// Clears every counter and sample.
  void reset() {
    _total = 0;
    _success = 0;
    _failure = 0;
    _retries = 0;
    _endpoints.clear();
  }

  /// Prints the snapshot when metrics are enabled and running in debug.
  void debugPrintSnapshot() {
    if (!enabled || !kDebugMode) return;
    final snap = snapshot();
    debugPrint('API METRICS total=${snap['total']} ok=${snap['success']} '
        'fail=${snap['failure']} retries=${snap['retries']}');
    final endpoints = snap['endpoints'];
    if (endpoints is Map) {
      for (final entry in endpoints.entries) {
        debugPrint('  ${entry.key}: ${entry.value}');
      }
    }
  }
}

class _EndpointMetrics {
  int count = 0;
  int success = 0;
  int failure = 0;

  /// Ring buffer of latencies in microseconds.
  final ListQueue<int> latencies = ListQueue<int>();
}
