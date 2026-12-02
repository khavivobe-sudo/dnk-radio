import 'package:dnk_radio/core/diagnostics/error_reporter.dart';
import 'package:flutter_test/flutter_test.dart';

/// The reporter exists so a crash leaves evidence. These tests prove the parts
/// that make it useful: grouping (so 500 failures are one issue), bounded memory,
/// and the breadcrumb trail that gives a report its context.
void main() {
  late ErrorReporter reporter;

  setUp(() {
    reporter = ErrorReporter.instance;
    reporter.reset();
    reporter.sink = null;
    reporter.enabled = true;
  });

  tearDown(() => reporter.reset());

  group('grouping', () {
    test('identical errors are grouped with an incrementing count', () {
      final stack = '#0      myFunc (package:dnk_radio/features/a.dart:10:5)\n'
          '#1      main (package:dnk_radio/main.dart:1:1)';

      reporter.record(StateError('boom'), stack: stack);
      reporter.record(StateError('boom'), stack: stack);
      final third = reporter.record(StateError('boom'), stack: stack);

      expect(reporter.reportCount, 1, reason: 'one issue, not three rows');
      expect(third.count, 3);
      expect(reporter.totalErrorCount, 3);
    });

    test('the same error type from different frames is two issues', () {
      reporter.record(
        StateError('boom'),
        stack: '#0 myFunc (package:dnk_radio/features/a.dart:10:5)',
      );
      reporter.record(
        StateError('boom'),
        stack: '#0 otherFunc (package:dnk_radio/features/b.dart:20:5)',
      );

      expect(reporter.reportCount, 2, reason: 'different call sites are different bugs');
    });

    test('a message containing an id still groups (fingerprint ignores message)', () {
      const stack = '#0 myFunc (package:dnk_radio/a.dart:1:1)';
      reporter.record(Exception('failed for user abc-123'), stack: stack);
      reporter.record(Exception('failed for user def-456'), stack: stack);

      expect(
        reporter.reportCount,
        1,
        reason: 'an id in the message must not defeat grouping',
      );
    });

    test('framework frames are skipped when fingerprinting', () {
      final stack = '#0      _dispatch (package:flutter/src/widgets/framework.dart:10:1)\n'
          '#1      build (package:dnk_radio/features/x.dart:42:7)';
      final fp = ErrorReporter.fingerprintOf(StateError('x'), stack);
      expect(fp, contains('features/x.dart'));
      expect(fp, isNot(contains('flutter/src/widgets')));
    });

    test('a missing stack still produces a stable fingerprint', () {
      final a = ErrorReporter.fingerprintOf(StateError('x'), null);
      final b = ErrorReporter.fingerprintOf(StateError('x'), '');
      expect(a, b);
      expect(a, contains('no-frame'));
    });
  });

  group('bounded memory', () {
    test('breadcrumbs are capped', () {
      for (var i = 0; i < ErrorReporter.maxBreadcrumbs + 40; i++) {
        reporter.breadcrumb('event $i');
      }
      expect(reporter.breadcrumbs.length, ErrorReporter.maxBreadcrumbs);
      // The newest must survive; the oldest must be gone.
      expect(reporter.breadcrumbs.last.message, contains('${ErrorReporter.maxBreadcrumbs + 39}'));
      expect(reporter.breadcrumbs.first.message, isNot(contains('event 0')));
    });

    test('report groups are capped', () {
      for (var i = 0; i < ErrorReporter.maxReports + 20; i++) {
        reporter.record(
          StateError('unique $i'),
          stack: '#0 frame (package:dnk_radio/a.dart:$i:1)',
        );
      }
      expect(reporter.reportCount, lessThanOrEqualTo(ErrorReporter.maxReports));
    });
  });

  group('breadcrumbs', () {
    test('a report carries the trail that preceded it', () {
      reporter.breadcrumb('opened room', category: 'nav');
      reporter.breadcrumb('tapped mic', category: 'ui');
      final report = reporter.record(StateError('mic failed'));

      expect(report.trail.length, 2);
      expect(report.trail[0].message, 'opened room');
      expect(report.trail[1].category, 'ui');
    });

    test('breadcrumb data is preserved', () {
      reporter.breadcrumb(
        'joined',
        data: <String, Object?>{'roomId': 'r1', 'seat': 2},
      );
      expect(reporter.breadcrumbs.single.data?['roomId'], 'r1');
      expect(reporter.breadcrumbs.single.toJson()['data'], isNotNull);
    });

    test('disabled reporter records nothing', () {
      reporter.enabled = false;
      reporter.breadcrumb('should not appear');
      expect(reporter.breadcrumbs, isEmpty);
      reporter.enabled = true;
    });
  });

  group('severity and fatality', () {
    test('a platform error is recorded fatal', () {
      final report = reporter.record(StateError('x'), fatal: true);
      expect(report.fatal, isTrue);
      expect(report.severity, ErrorSeverity.fatal);
    });

    test('a normal error keeps its severity', () {
      final report = reporter.record(StateError('x'), severity: ErrorSeverity.warning);
      expect(report.severity, ErrorSeverity.warning);
      expect(report.fatal, isFalse);
    });
  });

  group('flush', () {
    test('flush sends reports and clears them on success', () async {
      List<ErrorReport>? received;
      reporter.sink = (reports) async => received = reports;
      // Distinct frames: without them both errors share the 'no-frame'
      // fingerprint and correctly group into one report.
      reporter.record(StateError('a'), stack: '#0 a (package:dnk_radio/a.dart:1:1)');
      reporter.record(StateError('b'), stack: '#0 b (package:dnk_radio/b.dart:1:1)');

      final ok = await reporter.flush();

      expect(ok, isTrue);
      expect(received?.length, 2);
      expect(reporter.reportCount, 0, reason: 'sent reports are cleared');
    });

    test('a failed flush keeps the reports so they are not lost', () async {
      reporter.sink = (_) async => throw StateError('network down');
      reporter.record(StateError('a'));

      final ok = await reporter.flush();

      expect(ok, isFalse);
      expect(
        reporter.reportCount,
        1,
        reason: 'losing a crash report because the upload failed defeats the purpose',
      );
    });

    test('flush without a sink is a no-op that keeps reports', () async {
      reporter.record(StateError('a'));
      expect(await reporter.flush(), isFalse);
      expect(reporter.reportCount, 1);
    });

    test('flushing nothing succeeds without calling the sink', () async {
      var called = false;
      reporter.sink = (_) async => called = true;
      expect(await reporter.flush(), isTrue);
      expect(called, isFalse);
    });
  });

  group('serialisation', () {
    test('toJson carries everything a backend needs', () {
      reporter.breadcrumb('ctx', category: 'nav');
      final report = reporter.record(
        StateError('boom'),
        stack: '#0 f (package:dnk_radio/a.dart:1:1)',
        context: <String, Object?>{'screen': 'live'},
      );
      final json = report.toJson();

      expect(json['fingerprint'], isA<String>());
      expect(json['message'], contains('boom'));
      expect(json['severity'], 'error');
      expect(json['count'], 1);
      expect(json['context'], <String, Object?>{'screen': 'live'});
      expect((json['trail'] as List).length, 1);
      // Dates must be ISO strings, not DateTime objects: the payload crosses a
      // JSON boundary.
      expect(json['firstSeen'], isA<String>());
    });

    test('error messages are trimmed to the first line', () {
      final report = reporter.record(StateError('first line\nsecond line\nthird'));
      expect(report.message, isNot(contains('\n')));
      expect(report.message, contains('first line'));
    });
  });

  group('reports order', () {
    test('newest report comes first', () {
      reporter.record(StateError('old'), stack: '#0 a (package:dnk_radio/a.dart:1:1)');
      reporter.record(StateError('new'), stack: '#0 b (package:dnk_radio/b.dart:1:1)');
      final reports = reporter.reports;
      expect(reports.first.message, contains('new'));
      expect(reports.last.message, contains('old'));
    });
  });
}
