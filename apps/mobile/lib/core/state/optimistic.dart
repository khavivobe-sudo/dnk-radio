import 'package:flutter/foundation.dart';

import '../widgets/app_feedback.dart';

/// The optimistic-update pattern used by every "tap and it happens instantly"
/// action in the app: like, save, follow, vote, join.
///
/// ## The problem it solves
///
/// Without optimism, tapping like on a post has a visible gap: the tap does
/// nothing until the round-trip finishes (100–400 ms on mobile, seconds on a bad
/// network), so the user taps again, which fires a second request, and the
/// counter ends up wrong. With optimism the UI changes on the same frame and the
/// request happens behind it — the user never waits, and a failure rolls the UI
/// back so it can never be *wrong*, only briefly optimistic.
///
/// ## The contract
///
/// 1. [apply] runs synchronously — the caller mutates its own state.
/// 2. [request] runs. If it completes, [onSuccess] runs (optional reconcile).
/// 3. If it throws, [rollback] runs and an error toast is shown.
///
/// **Nothing is rethrown.** A failed like must not crash a widget's `onTap`;
/// the failure is communicated through the toast and the rolled-back state. If a
/// caller genuinely needs the exception (e.g. to close a dialog), it can pass
/// [rethrowOnError] and handle it, but that is the exception to the rule.
///
/// ## Concurrency
///
/// A second tap while the first is in flight is **ignored** ([isRunning]), not
/// queued: for a boolean toggle the correct outcome of "tap twice quickly" is
/// one net change, and serialising gives that. For actions where each tap is a
/// distinct event (sending three gifts) use a plain `await` instead — this class
/// is deliberately for toggles.
///
/// ## Usage
///
/// ```dart
/// final likeAction = OptimisticAction<bool>(
///   apply: (next) => setState(() => _liked = next),
///   rollback: () => setState(() => _liked = !_liked),
///   request: () => api.like(postId),
///   errorMessage: (e) => 'Không thích được bài viết',
/// );
///
/// likeAction.run(next: !_liked);
/// ```
class OptimisticAction<T> {
  OptimisticAction({
    required this.apply,
    required this.rollback,
    required this.request,
    this.onSuccess,
    this.onError,
    this.errorMessage,
    this.showErrorToast = true,
    this.rethrowOnError = false,
  });

  /// Mutates the UI to the optimistic value. Runs on the same frame as the tap.
  final void Function(T value) apply;

  /// Restores the pre-action UI. Called only when [request] throws.
  final VoidCallback rollback;

  /// Performs the network call. Return value is passed to [onSuccess].
  final Future<T> Function() request;

  /// Called with the server's result after a successful request — the place to
  /// reconcile optimistically-guessed numbers (e.g. the authoritative like
  /// count) without a second fetch.
  final void Function(T serverValue)? onSuccess;

  /// Called with the error after [rollback]. Runs before the toast.
  final void Function(Object error)? onError;

  /// Turns an error into user-facing copy. When null and [showErrorToast] is
  /// true, a generic message is shown.
  final String Function(Object error)? errorMessage;

  /// Show an [AppFeedback] error toast on failure (default true).
  final bool showErrorToast;

  /// Rethrow to the caller instead of swallowing. Default false: a failed
  /// optimistic tap must never propagate into a widget's gesture handler.
  final bool rethrowOnError;

  bool _running = false;

  /// True while a request is in flight (a second [run] is ignored).
  bool get isRunning => _running;

  /// Applies [next] immediately, then runs [request].
  ///
  /// Returns the server value on success, or `null` when it failed or was
  /// skipped because a previous call is still running.
  Future<T?> run({required T next, String? successMessage}) async {
    if (_running) return null;
    _running = true;
    apply(next);
    try {
      final serverValue = await request();
      onSuccess?.call(serverValue);
      if (successMessage != null && successMessage.isNotEmpty) {
        AppFeedback.success(successMessage);
      }
      return serverValue;
    } catch (error) {
      rollback();
      onError?.call(error);
      if (showErrorToast) {
        final message = errorMessage?.call(error) ?? 'Không thực hiện được, thử lại nhé';
        AppFeedback.error(message);
      }
      if (rethrowOnError) rethrow;
      return null;
    } finally {
      _running = false;
    }
  }
}

/// Applies an optimistic edit to a value and lets the caller roll back by
/// recomputing from the previous snapshot.
///
/// This is the `ValueNotifier` flavour of [OptimisticAction], for state that
/// lives in a notifier rather than a `setState`. It is a thin wrapper on
/// purpose: the logic (apply → request → rollback on failure) exists once.
///
/// ```dart
/// final liked = ValueNotifier<bool>(false);
/// final action = OptimisticValueAction<bool>(
///   notifier: liked,
///   request: () => api.like(postId),
/// );
/// action.run(!liked.value);
/// ```
class OptimisticValueAction<T> {
  OptimisticValueAction({
    required this.notifier,
    required this.request,
    this.onSuccess,
    this.errorMessage,
    this.showErrorToast = true,
  });

  final ValueNotifier<T> notifier;
  final Future<T> Function() request;
  final void Function(T serverValue)? onSuccess;
  final String Function(Object error)? errorMessage;
  final bool showErrorToast;

  bool _running = false;
  bool get isRunning => _running;

  Future<T?> run(T optimisticValue) async {
    if (_running) return null;
    _running = true;
    final previous = notifier.value;
    notifier.value = optimisticValue;
    try {
      final serverValue = await request();
      onSuccess?.call(serverValue);
      return serverValue;
    } catch (error) {
      notifier.value = previous;
      if (showErrorToast) {
        AppFeedback.error(
          errorMessage?.call(error) ?? 'Không thực hiện được, thử lại nhé',
        );
      }
      return null;
    } finally {
      _running = false;
    }
  }
}
