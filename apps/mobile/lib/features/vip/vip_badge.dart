import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/theme/app_colors.dart';
import 'vip_models.dart';

/// Single shared shimmer clock for ALL [VipChatBadge] instances across the app.
///
/// Replaces per-row `AnimationController`s (which previously spawned 20–50
/// independent 60 FPS tickers in busy VIP live chats!) with ONE shared ticker
/// that auto-starts on first listener and auto-stops when zero badges are visible.
class _SharedVipShimmerClock extends ChangeNotifier {
  _SharedVipShimmerClock._();

  static final _SharedVipShimmerClock instance = _SharedVipShimmerClock._();

  Ticker? _ticker;
  double _value = 0.0;

  double get value => _value;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _ensureRunning();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _ticker?.stop();
      _ticker?.dispose();
      _ticker = null;
    }
  }

  void _ensureRunning() {
    if (_ticker != null) return;
    _ticker = Ticker((elapsed) {
      _value = (elapsed.inMilliseconds % 2600) / 2600.0;
      notifyListeners();
    })
      ..start();
  }
}

/// Iridescent VIP pill badge with distinct signature colors across VIP 1..10.
/// VIP 10 receives a regal imperial golden-crimson crown crest.
class VipBadge extends StatelessWidget {
  const VipBadge({
    super.key,
    required this.level,
    this.compact = false,
    this.showMember = false,
  });

  final int level;
  final bool compact;
  final bool showMember;

  @override
  Widget build(BuildContext context) {
    if (level <= 0 && !showMember) return const SizedBox.shrink();
    final tier = VipStyles.of(level);
    final color = tier.color;
    final accent = tier.accentColor;
    final isSupreme = level >= 10;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6.5 : 10,
        vertical: compact ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isSupreme
              ? [
                  const Color(0xFFFFD868).withValues(alpha: 0.54),
                  const Color(0xFFFF5A8A).withValues(alpha: 0.36),
                  const Color(0xFFFFB22E).withValues(alpha: 0.44),
                ]
              : [
                  color.withValues(alpha: 0.36),
                  accent.withValues(alpha: 0.22),
                  color.withValues(alpha: 0.14),
                ],
        ),
        border: Border.all(
          color: isSupreme
              ? const Color(0xFFFFF0B8)
              : accent.withValues(alpha: 0.78),
          width: isSupreme ? 1.15 : 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: (isSupreme ? const Color(0xFFFFC846) : color)
                .withValues(alpha: isSupreme ? 0.46 : 0.28),
            blurRadius: isSupreme ? 12 : 8,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isSupreme
                ? Icons.workspace_premium_rounded
                : (level >= 8
                    ? Icons.auto_awesome_rounded
                    : (level > 0
                        ? Icons.local_florist_rounded
                        : Icons.workspace_premium_rounded)),
            size: compact ? 10.5 : 13,
            color: isSupreme ? const Color(0xFFFFF3C4) : accent,
          ),
          const SizedBox(width: 3),
          Text(
            level <= 0 ? tier.name : 'VIP $level',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 8.8 : 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
              color: level <= 0 ? color : Colors.white,
              shadows: level > 0
                  ? [Shadow(color: color.withValues(alpha: 0.9), blurRadius: 6)]
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shimmering bouquet-emblem VIP badge designed specifically for Live Radio chat lines.
///
/// Driven by [_SharedVipShimmerClock] so even 100 visible VIP chat lines share
/// ONE lightweight animation clock (zero per-row `AnimationController` jank!).
class VipChatBadge extends StatelessWidget {
  const VipChatBadge({
    super.key,
    required this.level,
  });

  final int level;

  @override
  Widget build(BuildContext context) {
    if (level <= 0) return const SizedBox.shrink();
    final tier = VipStyles.of(level);
    final base = tier.color;
    final light = tier.accentColor;
    final isSupreme = level >= 10;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final labelRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isSupreme
              ? Icons.workspace_premium_rounded
              : (level >= 8 ? Icons.auto_awesome_rounded : Icons.local_florist_rounded),
          size: isSupreme ? 11.2 : 10.5,
          color: const Color(0xFF1A1208),
        ),
        const SizedBox(width: 2.5),
        Text(
          'VIP $level',
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 9.2,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.35,
            color: Color(0xFF1A1208),
            height: 1.1,
          ),
        ),
      ],
    );

    Widget buildPill(double slide) => Container(
      padding: EdgeInsets.symmetric(
        horizontal: isSupreme ? 7.5 : 6.5,
        vertical: 1.8,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment(slide - 0.6, -0.8),
          end: Alignment(slide + 0.6, 0.8),
          colors: isSupreme
              ? const [
                  Color(0xFFFFCA3A),
                  Color(0xFFFFF7D0),
                  Color(0xFFFF7A9E),
                  Color(0xFFFFCA3A),
                ]
              : [
                  base.withValues(alpha: 0.88),
                  light.withValues(alpha: 0.96),
                  base.withValues(alpha: 0.85),
                ],
        ),
        border: Border.all(
          color: Colors.white.withValues(
            alpha: isSupreme ? 0.92 : (level >= 7 ? 0.72 : 0.48),
          ),
          width: isSupreme ? 1.0 : 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: (isSupreme ? const Color(0xFFFFCA3A) : base)
                .withValues(alpha: isSupreme ? 0.62 : 0.45),
            blurRadius: isSupreme ? 11 : (level >= 7 ? 9 : 6),
            spreadRadius: isSupreme ? 0.5 : 0.2,
          ),
        ],
      ),
      child: labelRow,
    );

    if (disableAnim) return buildPill(0.0);

    return AnimatedBuilder(
      animation: _SharedVipShimmerClock.instance,
      builder: (context, _) {
        final t = _SharedVipShimmerClock.instance.value;
        return buildPill(-1.2 + t * 2.4);
      },
    );
  }
}

/// Tier-coloured avatar ring used on profiles, seats, and VIP leaderboards.
/// VIP 10 receives a gleaming multi-stop imperial gold-rose halo ring!
class VipAvatarRing extends StatelessWidget {
  const VipAvatarRing({super.key, required this.level, required this.child});

  final int level;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = level > 0 ? VipStyles.colorOf(level) : DnkColors.border;
    final isSupreme = level >= 10;
    return Container(
      padding: EdgeInsets.all(isSupreme ? 2.5 : 2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isSupreme
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFFFF0A8),
                  Color(0xFFFFB830),
                  Color(0xFFFF689C),
                  Color(0xFFFFE47A),
                ],
              )
            : null,
        border: isSupreme
            ? null
            : Border.all(
                color: color.withValues(alpha: level > 0 ? 0.9 : 0.4),
                width: level >= 7 ? 1.8 : 1.4,
              ),
        boxShadow: level > 0
            ? [
                BoxShadow(
                  color: (isSupreme ? const Color(0xFFFFC846) : color)
                      .withValues(alpha: isSupreme ? 0.55 : 0.32),
                  blurRadius: isSupreme ? 14 : 8,
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}
