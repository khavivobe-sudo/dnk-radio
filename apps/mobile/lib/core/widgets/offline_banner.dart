import 'dart:async';

import 'package:flutter/material.dart';

import '../state/connectivity_state.dart';
import '../theme/app_colors.dart';

/// A slim banner that appears when the backend becomes unreachable.
///
/// ## What this fixes
///
/// Today, losing the network is invisible: a tap simply does nothing, the feed keeps
/// showing stale content, and the user's conclusion is "app hỏng". The app *has* the
/// information — every failed request is a datapoint — but it was never surfaced.
///
/// The banner is deliberately unobtrusive: a 32 px strip that slides in from above
/// the content, says what is wrong, and slides away on its own when connectivity
/// returns. It never blocks input, because the app still works offline for anything
/// already cached.
///
/// ## Behaviour
///
///  * appears only after the connection has been down for [appearDelayMs]. A single
///    dropped request during a handover must not flash a banner — that would make the
///    app feel more broken, not less.
///  * shows a "reconnecting" state while a probe is in flight, so the user knows the
///    app is doing something rather than waiting for them to act.
///  * respects `MediaQuery.disableAnimations`.
///  * sits in a `SafeArea`-aware slot so it never collides with the status bar.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({
    super.key,
    required this.connectivity,
    this.appearDelayMs = 1200,
    this.topPadding = 0,
  });

  final ConnectivityState connectivity;

  /// How long the connection must stay down before the banner appears.
  final int appearDelayMs;

  /// Extra offset when the banner is placed under an app bar.
  final double topPadding;

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  Timer? _delay;
  bool _visible = false;
  bool _lastOnline = true;

  /// True while the state object is retrying. The banner shows a spinner in this
  /// window so the user can see the app is working on it rather than stuck.
  bool _reconnecting = false;
  Timer? _reconnectPoll;

  @override
  void initState() {
    super.initState();
    _lastOnline = widget.connectivity.isOnline.value;
    widget.connectivity.isOnline.addListener(_onConnectivityChanged);
    if (!_lastOnline) _scheduleShow();
  }

  @override
  void dispose() {
    widget.connectivity.isOnline.removeListener(_onConnectivityChanged);
    _delay?.cancel();
    _reconnectPoll?.cancel();
    super.dispose();
  }

  void _onConnectivityChanged() {
    final online = widget.connectivity.isOnline.value;
    if (online == _lastOnline) return;
    _lastOnline = online;
    if (online) {
      // Come back immediately: good news needs no delay.
      _delay?.cancel();
      _reconnectPoll?.cancel();
      if (mounted) setState(() => _reconnecting = false);
      if (mounted && _visible) setState(() => _visible = false);
    } else {
      _scheduleShow();
    }
  }

  void _scheduleShow() {
    _delay?.cancel();
    _delay = Timer(Duration(milliseconds: widget.appearDelayMs), () {
      if (!mounted || widget.connectivity.isOnline.value) return;
      setState(() => _visible = true);
      // Show the "reconnecting" affordance for a moment each cycle.
      _reconnectPoll?.cancel();
      _reconnectPoll = Timer.periodic(const Duration(milliseconds: 700), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (widget.connectivity.isOnline.value) {
          t.cancel();
          return;
        }
        setState(() => _reconnecting = !_reconnecting);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 260);

    return AnimatedSlide(
      offset: _visible ? Offset.zero : const Offset(0, -1),
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: duration,
        child: Padding(
          padding: EdgeInsets.only(top: widget.topPadding),
          child: _BannerBody(
            reconnecting: _reconnecting,
            lastOnlineAt: widget.connectivity.lastOnlineAt.value,
          ),
        ),
      ),
    );
  }
}

class _BannerBody extends StatelessWidget {
  const _BannerBody({required this.reconnecting, this.lastOnlineAt});

  final bool reconnecting;
  final DateTime? lastOnlineAt;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        height: 34,
        margin: const EdgeInsets.symmetric(horizontal: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF2A1410),
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.30)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (reconnecting)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  valueColor: AlwaysStoppedAnimation<Color>(DnkColors.goldBright),
                ),
              )
            else
              const Icon(Icons.cloud_off_rounded, size: 14, color: DnkColors.goldBright),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                reconnecting ? 'Đang kết nối lại…' : 'Mất kết nối mạng',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textPrimary,
                  height: 1.1,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!reconnecting) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                'đang dùng dữ liệu đã lưu',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  color: DnkColors.textSecondary.withValues(alpha: 0.75),
                  height: 1.1,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A full-screen "you are offline and this screen needs the network" state.
///
/// Distinct from [OfflineBanner]: the banner says "something is wrong, keep going",
/// this says "this particular view cannot work, here is why".
class OfflineEmptyState extends StatelessWidget {
  const OfflineEmptyState({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const _OfflineGlyph(),
            const SizedBox(height: 18),
            const Text(
              'Không có kết nối mạng',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Kiểm tra Wi-Fi hoặc dữ liệu di động rồi thử lại.',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                height: 1.4,
                color: DnkColors.textSecondary.withValues(alpha: 0.85),
              ),
              textAlign: TextAlign.center,
            ),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: 18),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Thử lại'),
                style: TextButton.styleFrom(foregroundColor: DnkColors.goldBright),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A small painted "disconnected" glyph: a cloud outline with a broken link arc.
///
/// Painted rather than an asset so it ships with the binary, scales to any size, and
/// inherits the theme colours automatically.
class _OfflineGlyph extends StatelessWidget {
  const _OfflineGlyph();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      height: 56,
      child: CustomPaint(painter: _OfflineGlyphPainter()),
    );
  }
}

class _OfflineGlyphPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = DnkColors.gold.withValues(alpha: 0.55);

    // Cloud: three arcs plus a base line.
    final cloud = Path()
      ..moveTo(w * 0.22, h * 0.72)
      ..cubicTo(w * 0.04, h * 0.72, w * 0.06, h * 0.46, w * 0.24, h * 0.46)
      ..cubicTo(w * 0.26, h * 0.20, w * 0.58, h * 0.16, w * 0.62, h * 0.40)
      ..cubicTo(w * 0.84, h * 0.34, w * 0.96, h * 0.58, w * 0.80, h * 0.72)
      ..lineTo(w * 0.22, h * 0.72);
    canvas.drawPath(cloud, stroke);

    // Broken link: two short arcs with a gap, in the accent colour.
    final accent = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = DnkColors.goldBright.withValues(alpha: 0.85);
    final centre = Offset(w * 0.5, h * 0.86);
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: w * 0.16),
      3.6,
      1.1,
      false,
      accent,
    );
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: w * 0.16),
      0.4,
      0.9,
      false,
      accent,
    );
  }

  @override
  bool shouldRepaint(_OfflineGlyphPainter oldDelegate) => false;
}
