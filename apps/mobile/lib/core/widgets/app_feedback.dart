import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Unified, non-overlapping feedback surface for the whole app (v3.6 UX).
///
/// ## Why not `ScaffoldMessenger` directly
///
/// The app grew a mix of `SnackBar`, inline error rows and ad-hoc
/// `ScaffoldMessenger.showSnackBar` calls, each with its own colours and
/// durations. The problems were visible in QA:
///
///  * a burst of failures (three requests timing out together) stacked three
///    snackbars that shoved each other off the bottom;
///  * a success message inherited the default Material theme, which is a grey
///    slab over the plum/gold palette;
///  * the message appeared at the *bottom* where the shell navigation bar sits,
///    so on tab screens it was half-covered;
///  * `ScaffoldMessenger` needs a descendant scaffold, so calling it from a
///    controller or a service either threw or silently did nothing.
///
/// [AppFeedback] fixes all four: one overlay entry per message drawn from the
/// **root** navigator (works from anywhere, including controllers), queued so
/// they never overlap, slid in from the top where nothing else lives, and
/// styled with the house palette.
///
/// ## Usage
///
/// ```dart
/// AppFeedback.success('Đã lưu bài viết');
/// AppFeedback.error('Không gửi được quà');
/// AppFeedback.info('Đang kết nối lại…');
/// AppFeedback.warning('Mạng yếu, tin nhắn có thể chậm');
/// ```
///
/// Every method is fire-and-forget and never throws: a failed toast must never
/// become the reason an action fails.
enum FeedbackKind {
  success(icon: Icons.check_circle_rounded, accent: DnkColors.success),
  error(icon: Icons.error_rounded, accent: DnkColors.danger),
  warning(icon: Icons.warning_amber_rounded, accent: DnkColors.warning),
  info(icon: Icons.info_rounded, accent: DnkColors.gold);

  const FeedbackKind({required this.icon, required this.accent});

  final IconData icon;
  final Color accent;
}

abstract final class AppFeedback {
  /// One entry per mounted [AppFeedbackHost]. Normally exactly one.
  static final List<AppFeedbackHostState> _hosts = <AppFeedbackHostState>[];

  /// Fallback used when no host has been mounted yet: the message is dropped
  /// rather than thrown, because a toast is never worth crashing a screen.
  static bool get hasHost => _hosts.isNotEmpty;

  static void success(String message) => show(message, FeedbackKind.success);

  static void error(String message) => show(message, FeedbackKind.error);

  static void info(String message) => show(message, FeedbackKind.info);

  static void warning(String message) => show(message, FeedbackKind.warning);

  /// Shows [message] with [kind]; queues behind any visible message.
  static void show(
    String message, [
    FeedbackKind kind = FeedbackKind.info,
    Duration? duration,
  ]) {
    final text = message.trim();
    if (text.isEmpty) return;
    for (final host in List<AppFeedbackHostState>.of(_hosts)) {
      host.enqueue(text, kind, duration ?? Duration(seconds: 3));
      return; // one host is the normal case; do not double-show
    }
  }

  /// Removes every queued/visible message (used on sign-out, room exit).
  static void clear() {
    for (final host in List<AppFeedbackHostState>.of(_hosts)) {
      host.clear();
    }
  }

  static void _register(AppFeedbackHostState host) => _hosts.add(host);

  static void _unregister(AppFeedbackHostState host) => _hosts.remove(host);
}

/// Mount once, above the navigator (see `app.dart`).
///
/// It renders nothing itself; it only publishes a state object that
/// [AppFeedback] can push messages into, and draws them in an [Overlay].
class AppFeedbackHost extends StatefulWidget {
  const AppFeedbackHost({super.key, required this.child});

  final Widget child;

  @override
  State<AppFeedbackHost> createState() => AppFeedbackHostState();
}

class AppFeedbackHostState extends State<AppFeedbackHost>
    with SingleTickerProviderStateMixin {
  /// Pending messages. A busy screen can enqueue faster than they display, so
  /// this is a bounded queue rather than an unbounded list: after [_maxQueue]
  /// the oldest pending message is dropped (the newest is the most relevant).
  static const int _maxQueue = 4;

  final List<_FeedbackMessage> _queue = <_FeedbackMessage>[];
  _FeedbackMessage? _visible;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Timer? _dismissTimer;
  Timer? _gapTimer;
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    AppFeedback._register(this);
  }

  @override
  void dispose() {
    AppFeedback._unregister(this);
    _dismissTimer?.cancel();
    // The inter-message gap must be cancelled too: a `Future.delayed` here left
    // a pending timer after the host was torn down, which trips the test
    // framework's "a Timer is still pending" invariant (and would leak in a
    // hot-restart).
    _gapTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void enqueue(String message, FeedbackKind kind, Duration duration) {
    if (!mounted) return;
    // De-duplicate the same message arriving twice in a row (double-tap or the
    // same failure from two parallel calls) instead of showing it twice.
    if (_visible != null &&
        _visible!.message == message &&
        _visible!.kind == kind) {
      _restartDismissTimer(duration);
      return;
    }
    _queue.add(_FeedbackMessage(message, kind, duration));
    while (_queue.length > _maxQueue) {
      _queue.removeAt(0);
    }
    if (!_showing) _showNext();
  }

  void clear() {
    _dismissTimer?.cancel();
    _gapTimer?.cancel();
    _queue.clear();
    _visible = null;
    _showing = false;
    _controller.value = 0;
    if (mounted) setState(() {});
  }

  void _restartDismissTimer(Duration duration) {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(duration, _dismiss);
  }

  Future<void> _showNext() async {
    if (_queue.isEmpty || !mounted) {
      _showing = false;
      _visible = null;
      if (mounted) setState(() {});
      return;
    }
    _showing = true;
    final message = _queue.removeAt(0);
    setState(() => _visible = message);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.value = 1;
    } else {
      try {
        await _controller.forward(from: 0);
      } catch (_) {
        // The host was disposed mid-animation.
        return;
      }
    }
    if (!mounted) return;
    _restartDismissTimer(message.duration);
  }

  Future<void> _dismiss() async {
    _dismissTimer?.cancel();
    if (!mounted) return;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion) {
      try {
        await _controller.reverse();
      } catch (_) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _visible = null);
    // Small gap between messages so two do not read as one long sentence.
    // A cancellable Timer rather than `Future.delayed`, so `dispose` can stop it.
    _gapTimer?.cancel();
    _gapTimer = Timer(const Duration(milliseconds: 120), () {
      _gapTimer = null;
      if (mounted) _showNext();
    });
  }

  @override
  Widget build(BuildContext context) {
    final message = _visible;
    return Stack(
      children: [
        widget.child,
        if (message != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final curved = Curves.easeOutCubic.transform(
                    _controller.value.clamp(0.0, 1.0),
                  );
                  return Opacity(
                    // Fade in over the first 60 % then stay solid, so the slide
                    // never looks like a ghost appearing.
                    opacity: (curved * 1.6).clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, -28 * (1 - curved)),
                      child: child,
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: _FeedbackCard(
                    message: message,
                    onTap: _dismiss,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FeedbackMessage {
  const _FeedbackMessage(this.message, this.kind, this.duration);

  final String message;
  final FeedbackKind kind;
  final Duration duration;
}

class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({required this.message, required this.onTap});

  final _FeedbackMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kind = message.kind;
    return Semantics(
      liveRegion: true,
      container: true,
      label: message.message,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 11, 14, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: DnkColors.surface2.withValues(alpha: 0.97),
            border: Border.all(color: kind.accent.withValues(alpha: 0.45)),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
              BoxShadow(
                color: kind.accent.withValues(alpha: 0.14),
                blurRadius: 22,
                spreadRadius: -2,
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(kind.icon, size: 18, color: kind.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message.message,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
