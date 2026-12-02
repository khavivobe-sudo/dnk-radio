import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'vip_models.dart';

/// Small gold-edged pill that advertises a member's VIP tier.
///
/// Renders nothing for ordinary members (tier 0) unless [showMember] is set, so
/// it can be dropped into dense rows (chat header, seats, comments) safely.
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
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 8, vertical: compact ? 1.5 : 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.32), color.withValues(alpha: 0.10)],
        ),
        border: Border.all(color: color.withValues(alpha: 0.65), width: 0.9),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 8),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            level >= 5 ? Icons.diamond_rounded : Icons.workspace_premium_rounded,
            size: compact ? 9.5 : 12,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            compact ? 'V${tier.level}' : 'VIP ${tier.name}',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 8.5 : 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: color,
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
      ),
      child: child,
    );
  }
}
