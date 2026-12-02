import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../common/room_card.dart' show ArchFramePainter, ArchWindowClipper;

/// A gold, arched pull-to-refresh indicator.
///
/// Tracks the leading overscroll of [child] and shows a small arch-shaped
/// medallion that slides down with the pull; past ~56 dp it arms (haptic), and
/// releasing runs [onRefresh] with a gold ring spinning until the future
/// completes. Works with both bouncing and clamping scroll physics.
class ArchPullRefresh extends StatefulWidget {
  const ArchPullRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<ArchPullRefresh> createState() => _ArchPullRefreshState();
}

class _ArchPullRefreshState extends State<ArchPullRefresh>
    with SingleTickerProviderStateMixin {
  static const double _triggerDistance = 56;

  /// 0…1.3 — how far the list has been pulled relative to the trigger.
  final ValueNotifier<double> _pull = ValueNotifier<double>(0);
  final ValueNotifier<bool> _refreshing = ValueNotifier<bool>(false);
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  double _dragOverscroll = 0;
  double _settleFrom = 0;
  double _peak = 0;
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    _settle.addListener(_settleTick);
  }

  void _settleTick() {
    _pull.value = _settleFrom * (1 - _settle.value);
    _refreshArmed();
  }

  void _refreshArmed() {
    final armed = _pull.value >= 1 && !_refreshing.value;
    if (armed && !_armed) Haptics.tap();
    _armed = armed;
  }

  @override
  void dispose() {
    _settle
      ..removeListener(_settleTick)
      ..dispose();
    _pull.dispose();
    _refreshing.dispose();
    super.dispose();
  }

  void _setPull(double px) {
    if (_refreshing.value) return;
    if (px <= 0) {
      if (_settle.isAnimating) _settle.stop();
      _pull.value = 0;
      _refreshArmed();
      return;
    }
    if (_settle.isAnimating) _settle.stop();
    _pull.value = (px / _triggerDistance).clamp(0.0, 1.3);
    _refreshArmed();
  }

  void _settleBack() {
    if (_pull.value <= 0.01 || _refreshing.value) return;
    _settleFrom = _pull.value;
    _settle.forward(from: 0);
  }

  /// Fires as soon as the finger lifts so the refresh starts immediately
  /// instead of waiting for the bounce-back to finish.
  void _onPointerRelease() {
    if (_refreshing.value) return;
    if (_pull.value >= 1 || _peak >= 1) {
      _trigger();
    } else {
      _settleBack();
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || _refreshing.value) return false;
    if (notification is ScrollStartNotification) {
      _dragOverscroll = 0;
      _peak = 0;
    } else if (notification is ScrollUpdateNotification) {
      final leading =
          notification.metrics.minScrollExtent - notification.metrics.pixels;
      if (leading > 0) {
        _setPull(leading);
        _peak = math.max(_peak, _pull.value);
      } else if (!_settle.isAnimating) {
        _setPull(0);
      }
    } else if (notification is OverscrollNotification) {
      // Clamping physics reports overscroll instead of negative pixels.
      if (notification.overscroll < 0 && notification.dragDetails != null) {
        _dragOverscroll += -notification.overscroll;
        _setPull(_dragOverscroll);
        _peak = math.max(_peak, _pull.value);
      }
    } else if (notification is ScrollEndNotification) {
      if (_peak >= 1) {
        _trigger();
      } else {
        _settleBack();
      }
    }
    return false;
  }

  Future<void> _trigger() async {
    if (_refreshing.value) return;
    if (_settle.isAnimating) _settle.stop();
    Haptics.impact();
    _refreshing.value = true;
    _pull.value = 1;
    try {
      await widget.onRefresh();
    } catch (_) {
      // The page owns its error state; the indicator just retracts.
    }
    if (!mounted) return;
    _refreshing.value = false;
    _peak = 0;
    _settleFrom = _pull.value;
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerUp: (_) => _onPointerRelease(),
      onPointerCancel: (_) => _onPointerRelease(),
      child: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.child,
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 62,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge(<Listenable>[_pull, _refreshing]),
                builder: (context, _) {
                  final pull = _pull.value.clamp(0.0, 1.0);
                  final refreshing = _refreshing.value;
                  if (pull < 0.02 && !refreshing) {
                    return const SizedBox(height: 0);
                  }
                  return Center(
                    child: Transform.translate(
                      offset: Offset(0, -18 + 26 * pull),
                      child: Opacity(
                        opacity: (0.2 + 0.8 * pull).clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 0.82 + 0.18 * pull,
                          child: _ArchRefreshMedallion(
                            pull: pull,
                            refreshing: refreshing,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArchRefreshMedallion extends StatelessWidget {
  const _ArchRefreshMedallion({required this.pull, required this.refreshing});

  final double pull;
  final bool refreshing;

  static const double _width = 42;
  static const double _height = 48;
  static const double _head = 18;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _width,
      height: _height,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: const ArchWindowClipper(head: _head, bottom: 8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: DnkColors.ink2.withValues(alpha: 0.94),
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.6),
                    radius: 1.4,
                    colors: [
                      DnkColors.copper.withValues(alpha: 0.18),
                      DnkColors.ink2.withValues(alpha: 0.96),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: const ArchFramePainter(
                  head: _head,
                  bottom: 8,
                  frameOpacity: 0.52,
                  crownOpacity: 0.66,
                  shadow: false,
                  transom: false,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: _head + 6,
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: refreshing
                    ? CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: DnkColors.goldBright,
                        backgroundColor: DnkColors.gold.withValues(alpha: 0.16),
                      )
                    : _RingProgress(pull: pull),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RingProgress extends StatelessWidget {
  const _RingProgress({required this.pull});

  final double pull;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RingProgressPainter(progress: pull),
      child: const SizedBox.expand(),
    );
  }
}

class _RingProgressPainter extends CustomPainter {
  const _RingProgressPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = DnkColors.gold.withValues(alpha: 0.16),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.8
        ..color = DnkColors.goldBright.withValues(
          alpha: 0.55 + 0.45 * progress.clamp(0.0, 1.0),
        ),
    );
    if (progress >= 1) {
      final cx = size.width / 2;
      final cy = size.height / 2;
      canvas.drawPath(
        Path()
          ..moveTo(cx - 4, cy + 1.5)
          ..lineTo(cx, cy - 3)
          ..lineTo(cx + 4, cy + 1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = DnkColors.goldBright,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingProgressPainter old) =>
      old.progress != progress;
}
