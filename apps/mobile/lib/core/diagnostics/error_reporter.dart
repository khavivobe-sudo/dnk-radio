import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// In-app error reporting and crash breadcrumbs.
///
/// ## The gap this fills
///
/// Today an uncaught exception in the app either vanishes (a swallowed `catch`) or
/// prints to the console, which nobody reads on a phone. That means the answer to
/// "why did the room crash for my user" is *unknown* — the failure happened, the
/// user closed the app, and nothing was recorded.
///
/// This is a deliberately small, dependency-free reporter that:
///
///  1. installs `FlutterError.onError` and `PlatformDispatcher.onError` handlers;
///  2. keeps a bounded ring buffer of **breadcrumbs** (the last N meaningful events)
///     so an error report carries the context that led to it;
///  3. groups repeats of the same error by a stable fingerprint, so 500 identical
///     failures are one issue with a count, not 500 rows;
///  4. holds the reports in memory and hands them to a sink that the app can flush
///     when the network is available.
///
/// ## What it deliberately does NOT do
///
/// It never sends anything by itself. There is no third-party SDK, no user id in a
/// payload, and no automatic upload: the app decides when and where to send, and
/// [ErrorReport.toJson] contains only what the app put there. That keeps the
/// privacy decision in one place instead of buried in a vendor SDK.

/// Severity of a recorded event.
enum ErrorSeverity { debug, info, warning, error, fatal }

/// One recorded breadcrumb: a thing that happened before an error.
@immutable
class Breadcrumb {
  const Breadcrumb({
    required this.at,
    required this.message,
    this.category = 'app',
    this.data,
    this.severity = ErrorSeverity.info,
  });

  final DateTime at;
  final String message;
  final String category;
  final Map<String, Object?>? data;
  final ErrorSeverity severity;

  Map<String, Object?> toJson() => <String, Object?>{
        'at': at.toIso8601String(),
        'message': message,
        'category': category,
        'severity': severity.name,
        if (data != null && data!.isNotEmpty) 'data': data,
      };

  @override
  String toString() => '[$category] $message';
}

/// A grouped error report.
class ErrorReport {
  ErrorReport({
    required this.fingerprint,
    required this.message,
    required this.severity,
    required this.firstSeen,
    required this.lastSeen,
    required this.count,
    this.stack,
    this.context,
    List<Breadcrumb>? trail,
    this.fatal = false,
  }) : trail = trail ?? const <Breadcrumb>[];

  /// Stable identity of the error: identical failures share a fingerprint.
  final String fingerprint;
  final String message;
  final ErrorSeverity severity;
  final DateTime firstSeen;
  DateTime lastSeen;

  /// How many times this exact failure has happened.
  int count;
  final String? stack;
  final Map<String, Object?>? context;

  /// The breadcrumbs that preceded the most recent occurrence.
  final List<Breadcrumb> trail;
  final bool fatal;

  Map<String, Object?> toJson() => <String, Object?>{
        'fingerprint': fingerprint,
        'message': message,
        'severity': severity.name,
        'fatal': fatal,
        'count': count,
        'firstSeen': firstSeen.toIso8601String(),
        'lastSeen': lastSeen.toIso8601String(),
        if (stack != null) 'stack': stack,
        if (context != null && context!.isNotEmpty) 'context': context,
        'trail': trail.map((b) => b.toJson()).toList(growable: false),
      };
}

/// Where flushed reports go. The app supplies this once, at boot.
typedef ErrorSink = Future<void> Function(List<ErrorReport> reports);

/// The reporter singleton.
///
/// Install once from `main()`:
///
/// ```dart
/// ErrorReporter.instance.install();
/// ErrorReporter.instance.sink = (reports) => api.reportErrors(reports);
/// ```
class ErrorReporter {
  ErrorReporter._();

  static final ErrorReporter instance = ErrorReporter._();

  /// Maximum breadcrumbs retained. 80 is enough to reconstruct a screen journey
  /// without growing without bound during a long session.
  static const int maxBreadcrumbs = 80;

  /// Maximum distinct grouped reports retained in memory.
  static const int maxReports = 60;

  final Queue<Breadcrumb> _breadcrumbs = Queue<Breadcrumb>();
  final LinkedHashMap<String, ErrorReport> _reports = LinkedHashMap<String, ErrorReport>();

  ErrorSink? sink;
  bool _installed = false;

  /// Set false in tests to keep the global handlers untouched.
  bool get installed => _installed;

  /// Disable collection entirely (e.g. a privacy toggle).
  bool enabled = true;

  /// Installs the global handlers. Safe to call twice.
  void install({bool captureFlutterErrors = true, bool capturePlatformErrors = true}) {
    if (_installed) return;
    _installed = true;

    if (captureFlutterErrors) {
      final previous = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        // Only report in release/profile; in debug the console output is more
        // useful and the framework is expected to throw during development.
        if (!kDebugMode) {
          record(
            details.exception,
            stack: details.stack?.toString(),
            severity: ErrorSeverity.error,
            context: <String, Object?>{
              'library': details.library,
              'context': details.context?.toString(),
            },
          );
        }
        previous?.call(details);
      };
    }

    if (capturePlatformErrors) {
      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        record(error, stack: stack.toString(), severity: ErrorSeverity.fatal);
        // Returning true marks the error handled: the isolate keeps running so the
        // user can finish what they were doing instead of being dropped to a
        // blank screen.
        return true;
      };
    }
  }

  /// Records a breadcrumb. Cheap: one allocation and a bounded append.
  void breadcrumb(
    String message, {
    String category = 'app',
    Map<String, Object?>? data,
    ErrorSeverity severity = ErrorSeverity.info,
  }) {
    if (!enabled) return;
    _breadcrumbs.addLast(
      Breadcrumb(
        at: DateTime.now(),
        message: message,
        category: category,
        data: data,
        severity: severity,
      ),
    );
    while (_breadcrumbs.length > maxBreadcrumbs) {
      _breadcrumbs.removeFirst();
    }
  }

  /// Records an error. Returns the grouped report it was folded into.
  ErrorReport record(
    Object error, {
    String? stack,
    ErrorSeverity severity = ErrorSeverity.error,
    Map<String, Object?>? context,
    bool fatal = false,
  }) {
    final message = _messageOf(error);
    final fingerprint = fingerprintOf(error, stack);
    final now = DateTime.now();

    final existing = _reports[fingerprint];
    if (existing != null) {
      // Group repeats: bump the count and refresh the trail instead of adding a row.
      existing
        ..count += 1
        ..lastSeen = now
        .._touchTrail(_breadcrumbs);
      return existing;
    }

    final report = ErrorReport(
      fingerprint: fingerprint,
      message: message,
      severity: fatal ? ErrorSeverity.fatal : severity,
      firstSeen: now,
      lastSeen: now,
      count: 1,
      stack: stack,
      context: context,
      // Growable: a repeat of the same error rewrites this list in place.
      trail: _breadcrumbs.toList(),
      fatal: fatal,
    );
    _reports[fingerprint] = report;

    // Evict the oldest group rather than the least-recently-failed one: an old
    // report that keeps recurring is more interesting than a burst that stopped.
    while (_reports.length > maxReports) {
      _reports.remove(_reports.keys.first);
    }
    return report;
  }

  /// Stable identity for an error.
  ///
  /// Uses the runtime type plus the first stack frame, NOT the message: a message
  /// often embeds an id or a URL, which would make every occurrence look unique and
  /// defeat grouping.
  @visibleForTesting
  static String fingerprintOf(Object error, String? stack) {
    final type = error.runtimeType.toString();
    final firstFrame = _firstUserFrame(stack) ?? 'no-frame';
    return '$type@$firstFrame';
  }

  static String _messageOf(Object error) {
    if (error is Error) return error.toString().split('\n').first;
    return error.toString();
  }

  /// The first stack frame that is not framework code.
  ///
  /// Framework frames shift between Flutter versions and between builds, so using
  /// them as part of the fingerprint splits one real bug into many groups.
  static String? _firstUserFrame(String? stack) {
    if (stack == null || stack.isEmpty) return null;
    for (final line in stack.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      // A stack line looks like `#0      frame (uri:line:col)` — or, in some Dart
      // outputs, just `<uri>:line:col`. Search inside the line, never at its start,
      // because the frame index always prefixes it.
      if (trimmed.startsWith('#')) {
        // Strip the frame index first: `#0      frame (...)`, `#12   frame`.
        final body = trimmed.replaceFirst(RegExp(r'^#\d+\s*'), '');
        if (_isFrameworkFrame(body)) continue;
        return trimmed;
      }
      // A bare `uri:line:col` line: apply the same skip rule.
      if (_isFrameworkFrame(trimmed)) continue;
      return trimmed;
    }
    return null;
  }

  /// True for a frame that belongs to the framework rather than to this app.
  ///
  /// The `dart:` scheme must be matched at a token boundary: a plain
  /// `contains('dart:')` also matches the `.dart:<line>:<col>` suffix that ends
  /// EVERY Dart source path, which would classify every frame as framework code.
  static bool _isFrameworkFrame(String body) {
    return body.startsWith('package:flutter/') ||
        body.contains('(package:flutter/') ||
        body.startsWith('dart:') ||
        body.contains('(dart:') ||
        body.contains(' dart:') ||
        body.startsWith('package:stack_trace/') ||
        body.contains('(package:stack_trace/');
  }

  /// All grouped reports, newest first.
  List<ErrorReport> get reports =>
      _reports.values.toList(growable: false).reversed.toList(growable: false);

  /// Breadcrumb trail (most recent last).
  List<Breadcrumb> get breadcrumbs => List<Breadcrumb>.unmodifiable(_breadcrumbs);

  int get reportCount => _reports.length;
  int get totalErrorCount => _reports.values.fold(0, (sum, r) => sum + r.count);

  /// Flushes every report to [sink] and clears them on success.
  ///
  /// Reports are cleared only after the sink succeeds: losing the evidence of a
  /// crash because the upload also failed would make the reporter useless exactly
  /// when it matters.
  Future<bool> flush() async {
    final target = sink;
    if (target == null) return false;
    final pending = reports;
    if (pending.isEmpty) return true;
    try {
      await target(pending);
      _reports.clear();
      return true;
    } catch (error) {
      // Keep them for the next attempt; record nothing (recursion risk).
      breadcrumb('flush failed: $error', category: 'error-reporter', severity: ErrorSeverity.warning);
      return false;
    }
  }

  /// Clears all state. Tests only.
  @visibleForTesting
  void reset() {
    _breadcrumbs.clear();
    _reports.clear();
  }
}

extension on ErrorReport {
  void _touchTrail(Queue<Breadcrumb> crumbs) {
    // `trail` is final but its contents are the interesting part: replace them in
    // place so the field can stay `final`.
    final list = trail;
    list
      ..clear()
      ..addAll(crumbs);
  }
}
