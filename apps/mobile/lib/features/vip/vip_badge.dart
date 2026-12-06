import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'vip_models.dart';

/// Iridescent VIP pill badge with distinct signature colors across VIP 1..10.
///
/// Renders nothing for ordinary members (tier 0) unless [showMember] is set.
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
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 9,
        vertical: compact ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.36),
            accent.withValues(alpha: 0.22),
            color.withValues(alpha: 0.14),
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.78), width: 0.9),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.28), blurRadius: 8),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            level > 0 ? Icons.local_florist_rounded : Icons.workspace_premium_rounded,
            size: compact ? 10 : 12.5,
            color: accent,
          ),
          const SizedBox(width: 3),
          Text(
            level <= 0
                ? tier.name
                : (compact ? 'VIP $level' : 'VIP $level'),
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
/// Displays a glowing bouquet icon + `VIP X` with a gentle animated iridescent sheen,
/// each VIP level (1..10) shining in its own distinct signature color.
class VipChatBadge extends StatefulWidget {
  const VipChatBadge({
    super.key,
    required this.level,
  });

  final int level;

  @override
  State<VipChatBadge> createState() => _VipChatBadgeState();
}

class _VipChatBadgeState extends State<VipChatBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.level <= 0) return const SizedBox.shrink();
    final tier = VipStyles.of(widget.level);
    final base = tier.color;
    final light = tier.accentColor;

    return AnimatedBuilder(
      animation: _shimmer,
      builder: (context, child) {
        final t = _shimmer.value;
        final slide = -1.2 + t * 2.4;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(
              begin: Alignment(slide - 0.6, -0.8),
              end: Alignment(slide + 0.6, 0.8),
              colors: [
                base.withValues(alpha: 0.88),
                light.withValues(alpha: 0.96),
                base.withValues(alpha: 0.85),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: widget.level >= 7 ? 0.72 : 0.48),
              width: 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: base.withValues(alpha: 0.45),
                blurRadius: widget.level >= 7 ? 9 : 6,
                spreadRadius: 0.2,
              ),
            ],
          ),
          child: child,
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.level >= 8 ? Icons.auto_awesome_rounded : Icons.local_florist_rounded,
            size: 10.5,
            color: const Color(0xFF1A1208),
          ),
          const SizedBox(width: 2.5),
          Text(
            'VIP ${widget.level}',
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
      ),
    );
  }
}

/// Tier-coloured avatar ring used on the VIP leaderboard.
class VipAvatarRing extends StatelessWidget {
  const VipAvatarRing({super.key, required this.level, required this.child});

  final int level;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = level > 0 ? VipStyles.colorOf(level) : DnkColors.border;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: level > 0 ? 0.9 : 0.4), width: 1.4),
        boxShadow: level > 0
            ? [BoxShadow(color: color.withValues(alpha: 0.32), blurRadius: 8)]
            : null,
      ),
      child: child,
    );
  }
}
