import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/state/optimistic.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/widgets/app_feedback.dart';
import 'package:dnk_radio/core/widgets/error_view.dart';
import 'package:dnk_radio/core/widgets/offline_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v3.6 UX layer: unified feedback, optimistic actions, friendly error states.
///
/// These are behavioural tests. The two properties worth guarding are:
///  * **nothing throws into the UI** — a failed toast or a rolled-back optimistic
///    action must never propagate out of a gesture handler;
///  * **the right words** — a network failure must not be described as a server
///    error, because the fix the user needs is different.

Widget host(Widget child) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(body: child),
  );
}

/// A tiny controller that uses [OptimisticAction] exactly like a real screen.
class _LikeController {
  bool liked = false;
  int serverLikes = 10;
  int applyCount = 0;
  int rollbackCount = 0;
  Object? lastError;
  bool succeed = true;

  late final OptimisticAction<bool> action = OptimisticAction<bool>(
    apply: (value) {
      applyCount++;
      liked = value;
    },
    rollback: () {
      rollbackCount++;
      liked = !liked;
    },
    request: () async {
      if (!succeed) throw ApiException(code: 'INTERNAL', message: 'boom', statusCode: 500);
      return liked;
    },
    onSuccess: (value) => serverLikes = value ? 11 : 10,
    onError: (error) => lastError = error,
    showErrorToast: false, // no host mounted in unit tests
  );
}

void main() {
  // =========================================================================
  // ErrorKind classification
  // =========================================================================
  group('ErrorKind.of', () {
    test('maps network errors', () {
      expect(ErrorKind.of(ApiException.network()), ErrorKind.network);
    });

    test('maps 5xx and INTERNAL to server', () {
      expect(
        ErrorKind.of(ApiException(code: 'INTERNAL', message: 'x', statusCode: 500)),
        ErrorKind.server,
      );
      expect(
        ErrorKind.of(ApiException(code: 'UNAVAILABLE', message: 'x', statusCode: 503)),
        ErrorKind.server,
      );
      // Unknown code but a 5xx status must still read as "server".
      expect(
        ErrorKind.of(ApiException(code: 'UNKNOWN', message: 'x', statusCode: 502)),
        ErrorKind.server,
      );
    });

    test('maps 404/410/room-gone to notFound', () {
      expect(
        ErrorKind.of(ApiException(code: 'NOT_FOUND', message: 'x', statusCode: 404)),
        ErrorKind.notFound,
      );
      expect(
        ErrorKind.of(ApiException(code: 'ROOM_ENDED', message: 'x', statusCode: 410)),
        ErrorKind.notFound,
      );
    });

    test('maps 401 and 429 to their own kinds', () {
      expect(
        ErrorKind.of(ApiException(code: 'UNAUTHORIZED', message: 'x', statusCode: 401)),
        ErrorKind.unauthorized,
      );
      expect(
        ErrorKind.of(ApiException(code: 'RATE_LIMITED', message: 'x', statusCode: 429)),
        ErrorKind.rateLimited,
      );
    });

    test('treats a plain timeout as a network failure', () {
      expect(ErrorKind.of(Exception('Connection timeout')), ErrorKind.network);
      expect(ErrorKind.of(Exception('SocketException: failed host lookup')), ErrorKind.network);
    });

    test('anything unclassifiable stays unknown and never throws', () {
      expect(ErrorKind.of(null), ErrorKind.unknown);
      expect(ErrorKind.of(Object()), ErrorKind.unknown);
      expect(
        ErrorKind.of(ApiException(code: 'VALIDATION_ERROR', message: 'x', statusCode: 400)),
        ErrorKind.unknown,
      );
    });
  });

  // =========================================================================
  // ErrorStateView
  // =========================================================================
  group('ErrorStateView', () {
    testWidgets('a network failure delegates to the shared offline visual', (tester) async {
      await tester.pumpWidget(
        host(ErrorStateView(error: ApiException.network(), onRetry: () {})),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // One offline visual for the whole app: the OfflineEmptyState is reused
      // rather than a second "you are offline" screen being drawn here.
      expect(find.byType(OfflineEmptyState), findsOneWidget);
      expect(find.text('Không có kết nối mạng'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
    });

    testWidgets('a server error says maintenance, not the raw error text', (tester) async {
      await tester.pumpWidget(
        host(
          ErrorStateView(
            error: ApiException(code: 'INTERNAL', message: 'SQLITE_BUSY at line 91', statusCode: 503),
            onRetry: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Máy chủ đang bảo trì'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      // The raw implementation detail must never reach the user.
      expect(find.textContaining('SQLITE_BUSY'), findsNothing);
    });

    testWidgets('a not-found error offers "Về trang chủ" instead of retry', (tester) async {
      var homeTapped = 0;
      await tester.pumpWidget(
        host(
          ErrorStateView(
            error: ApiException(code: 'NOT_FOUND', message: 'gone', statusCode: 404),
            onRetry: () {},
            onHome: () => homeTapped++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Không tìm thấy'), findsOneWidget);
      expect(find.text('Về trang chủ'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);

      await tester.tap(find.text('Về trang chủ'));
      expect(homeTapped, 1);
    });

    testWidgets('a rate-limited error offers no retry action at all', (tester) async {
      await tester.pumpWidget(
        host(
          ErrorStateView(
            error: ApiException(code: 'RATE_LIMITED', message: 'slow down', statusCode: 429),
            onRetry: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Bạn thao tác hơi nhanh'), findsOneWidget);
      // Retrying a 429 immediately would fail again — offering the button would
      // be lying to the user about what will happen.
      expect(find.text('Thử lại'), findsNothing);
    });

    testWidgets('an unknown error surfaces the server message verbatim', (tester) async {
      await tester.pumpWidget(
        host(
          ErrorStateView(
            error: ApiException(
              code: 'VALIDATION_ERROR',
              message: 'Tên bộ sưu tập không được để trống',
              statusCode: 400,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Có gì đó không ổn'), findsOneWidget);
      expect(find.text('Tên bộ sưu tập không được để trống'), findsOneWidget);
    });
  });

  // =========================================================================
  // OptimisticAction
  // =========================================================================
  group('OptimisticAction', () {
    test('applies immediately and keeps the value on success', () async {
      final controller = _LikeController();
      await controller.action.run(next: true);

      expect(controller.applyCount, 1, reason: 'apply must run on the same frame');
      expect(controller.liked, isTrue);
      expect(controller.rollbackCount, 0, reason: 'no rollback on success');
      expect(controller.serverLikes, 11, reason: 'onSuccess reconciles the server value');
    });

    test('rolls back and does NOT throw when the request fails', () async {
      final controller = _LikeController()..succeed = false;

      // The whole point: a failed optimistic tap must not crash the gesture
      // handler that called it.
      await controller.action.run(next: true);

      expect(controller.liked, isFalse, reason: 'the optimistic value must be undone');
      expect(controller.rollbackCount, 1);
      expect(controller.lastError, isA<ApiException>());
      expect(controller.serverLikes, 10, reason: 'the server value is untouched on failure');
    });

    test('a second run while in flight is ignored, not queued', () async {
      final controller = _LikeController();
      final first = controller.action.run(next: true);
      final second = controller.action.run(next: false);

      expect(controller.action.isRunning, isTrue);
      await first;
      final secondResult = await second;

      expect(secondResult, isNull, reason: 'a concurrent tap is a no-op');
      expect(controller.applyCount, 1, reason: 'apply ran exactly once');
      expect(controller.liked, isTrue);
    });

    test('a rejected action can rethrow when the caller asks for it', () async {
      final controller = _LikeController()..succeed = false;
      final throwing = OptimisticAction<bool>(
        apply: (_) {},
        rollback: () {},
        request: () async => throw ApiException(code: 'INTERNAL', message: 'x', statusCode: 500),
        showErrorToast: false,
        rethrowOnError: true,
      );
      await expectLater(throwing.run(next: true), throwsA(isA<ApiException>()));
      expect(controller.liked, isFalse);
    });
  });

  group('OptimisticValueAction', () {
    test('sets the notifier, then restores it on failure', () async {
      final notifier = ValueNotifier<bool>(false);
      var shouldFail = false;
      final action = OptimisticValueAction<bool>(
        notifier: notifier,
        request: () async {
          if (shouldFail) throw ApiException(code: 'INTERNAL', message: 'x', statusCode: 500);
          return notifier.value;
        },
        showErrorToast: false,
      );

      await action.run(true);
      expect(notifier.value, isTrue);

      shouldFail = true;
      await action.run(false);
      // Rolled back to the value before the failed attempt.
      expect(notifier.value, isTrue);
      notifier.dispose();
    });
  });

  // =========================================================================
  // AppFeedback
  // =========================================================================
  group('AppFeedback', () {
    testWidgets('shows a queued message and dismisses it', (tester) async {
      await tester.pumpWidget(
        host(const AppFeedbackHost(child: SizedBox.expand())),
      );
      await tester.pump();

      AppFeedback.success('Đã lưu bài viết');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(find.text('Đã lưu bài viết'), findsOneWidget);

      // Auto-dismiss (3 s) then the reverse animation.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Đã lưu bài viết'), findsNothing);
    });

    testWidgets('a burst of messages queues instead of stacking', (tester) async {
      await tester.pumpWidget(
        host(const AppFeedbackHost(child: SizedBox.expand())),
      );
      await tester.pump();

      AppFeedback.error('Lỗi một');
      AppFeedback.error('Lỗi hai');
      AppFeedback.info('Thông tin ba');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // Only one is on screen at a time — that is the whole point.
      expect(find.text('Lỗi một'), findsOneWidget);
      expect(find.text('Lỗi hai'), findsNothing);

      // After the first dismisses, the queued one appears.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Lỗi hai'), findsOneWidget);
      expect(find.text('Lỗi một'), findsNothing);
    });

    testWidgets('the same message twice in a row is de-duplicated', (tester) async {
      await tester.pumpWidget(
        host(const AppFeedbackHost(child: SizedBox.expand())),
      );
      await tester.pump();

      AppFeedback.error('Không gửi được');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      AppFeedback.error('Không gửi được');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // Two identical errors must read as one message, not as a stutter.
      expect(find.text('Không gửi được'), findsOneWidget);
    });

    testWidgets('clear() removes the visible message immediately', (tester) async {
      await tester.pumpWidget(
        host(const AppFeedbackHost(child: SizedBox.expand())),
      );
      await tester.pump();

      AppFeedback.warning('Mạng yếu');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('Mạng yếu'), findsOneWidget);

      AppFeedback.clear();
      await tester.pump();
      expect(find.text('Mạng yếu'), findsNothing);
    });

    testWidgets('calling without a host is inert, never throws', (tester) async {
      // No AppFeedbackHost mounted anywhere.
      expect(AppFeedback.hasHost, isFalse);
      expect(() => AppFeedback.success('x'), returnsNormally);
      expect(() => AppFeedback.error(''), returnsNormally);
    });
  });
}
