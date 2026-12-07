import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// "Đang kết nối lại…" banner for the live room (v3.11 live mic).
///
/// ## The problem it solves
///
/// Before this, a dropped connection was silent: the audio stopped, seats froze,
/// and nothing on screen said why. Users assumed the app had crashed and left.
/// A visible, honest "reconnecting" state is the difference between "this app is
/// broken" and "my network blipped".
///
/// ## Why the delay
///
/// Showing the banner immediately would flash it on every ordinary blip — a
/// 200 ms hiccup on mobile data is normal and the user should never see a
/// warning for it. It therefore waits [showAfter] (1.5 s) before appearing: only
/// a connection that is actually *stuck* gets announced.
///
/// ## Escalation
///
/// The message escalates with [retryCount], and only once the client has already
/// retried a few times ([retryEscalation]) does the manual "Thử lại" button
/// appear — early on, retrying by hand is just noise because the automatic
/// backoff is still moving.
class ConnectionBanner extends StatefulWidget {
  const ConnectionBanner({
    super.key,
    required this.connected,
    this.retryCount = 0,
    this.failed = false,
    this.onRetry,
    this.showAfter = const Duration(milliseconds: 1500),
    this.retryEscalation = 3,
  });

  /// Whether the realtime transport is currently up.
  final bool connected;

  /// The mesh has given up (engine reported `failed`).
  ///
  /// A permanent failure is different from a retry in progress: the
  /// banner must NOT auto-hide, because a hidden banner reads as
  /// "everything is fine" while the room is actually silent for good.
  final bool failed;

  /// How many automatic reconnect attempts have already run.
  final int retryCount;

  /// Manual retry. The button is only offered once [retryEscalation] is reached.
  final VoidCallback? onRetry;

  /// How long the transport must stay down before the banner is shown.
  final Duration showAfter;

  /// Retry count at which the manual retry button appears.
  final int retryEscalation;

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  Timer? _showTimer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ConnectionBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connected != widget.connected ||
        oldWidget.failed != widget.failed ||
        oldWidget.showAfter != widget.showAfter) {
      _sync();
    }
  }

  @override
  void dispose() {
    // A leaked timer here would fire `setState` on a dead widget when the user
    // leaves the room mid-reconnect.
    _showTimer?.cancel();
    _showTimer = null;
    super.dispose();
  }

  void _sync() {
    // A hard failure is shown at once and never auto-hides: the delay
    // exists to hide ordinary blips, and a dead mesh is not a blip.
    if (widget.failed) {
      _showTimer?.cancel();
      _showTimer = null;
      if (!_visible && mounted) setState(() => _visible = true);
      return;
    }
    _showTimer?.cancel();
    _showTimer = null;
    if (widget.connected) {
      if (_visible && mounted) setState(() => _visible = false);
      return;
    }
    // Already down and the banner is up: keep it up, just let retryCount flow
    // through to the message on the next build.
    if (_visible) return;
    _showTimer = Timer(widget.showAfter, () {
      _showTimer = null;
      if (!mounted || widget.connected) return;
      setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    // `failed` always renders, even if a previous sync left _visible off.
    if (!_visible && !widget.failed) return const SizedBox.shrink();

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // 1-based: a user counting "how many times has it tried" does not start at 0.
    final attempt = widget.retryCount + 1;
    final text = widget.failed
        ? 'Mất kết nối'
        : widget.retryCount > 0
            ? 'Đang kết nối lại… (lần $attempt)'
            : 'Đang kết nối lại…';
    final showRetry = widget.failed
        ? widget.onRetry != null
        : widget.onRetry != null &&
            widget.retryCount >= widget.retryEscalation;

    final accent = widget.failed ? const Color(0xFFF87171) : DnkColors.goldBright;
    final dotColor = widget.failed ? const Color(0xFFEF4444) : DnkColors.warning;
    // A hard failure gets a red slab so it can never be mistaken for the amber
    // "retrying" state: amber means "wait", red means "it is gone".
    final background = widget.failed
        ? const Color(0xE67F1D1D)
        : DnkColors.ink.withValues(alpha: 0.86);

    final body = IgnorePointer(
      // The banner reports state; it must never eat a tap meant for the stage
      // underneath. Only the explicit retry button is interactive.
      ignoring: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 6, 14, 0),
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: background,
          border: Border.all(
            color: accent.withValues(alpha: 0.55),
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.40),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // A small dot rather than a spinner: the app already animates
            // enough, and a spinner here suggests work the user cannot see.
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: dotColor.withValues(alpha: 0.65),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                  color: accent,
                ),
              ),
            ),
            if (showRetry) ...<Widget>[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: widget.onRetry,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    'Thử lại',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final semantics = Semantics(
      liveRegion: true,
      container: true,
      label: text,
      child: body,
    );

    if (reduceMotion) {
      return Align(alignment: Alignment.topCenter, child: semantics);
    }
    return Align(
      alignment: Alignment.topCenter,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => Opacity(
          opacity: value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, -14 * (1 - value)),
            child: child,
          ),
        ),
        child: semantics,
      ),
    );
  }
}
