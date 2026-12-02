import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand.dart';

/// The pulsing red “LIVE” pill shown in the room header and the mini-player.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key, this.label = 'LIVE', this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: compact ? 2.5 : 3.5),
      decoration: BoxDecoration(
        gradient: DnkColors.liveGradient,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        boxShadow: [
          BoxShadow(
            color: DnkColors.live.withValues(alpha: 0.35),
            blurRadius: 10,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiveDot(size: compact ? 5 : 6, color: Colors.white),
          SizedBox(width: compact ? 4 : 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 8.5 : 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: Colors.white,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle “đang kết nối lại…” pill — the room never shows an error dialog for a
/// network flap, only this quiet indicator.
class ReconnectingPill extends StatelessWidget {
  const ReconnectingPill({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        color: DnkColors.surface2.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: compact ? 9 : 11,
            height: compact ? 9 : 11,
            child: const CircularProgressIndicator(
              strokeWidth: 1.6,
              valueColor: AlwaysStoppedAnimation<Color>(DnkColors.gold),
            ),
          ),
          SizedBox(width: compact ? 5 : 7),
          Text(
            'Đang kết nối lại',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 9.5 : 11,
              fontWeight: FontWeight.w600,
              color: DnkColors.goldBright,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Listener-count pill; tapping it opens the viewers sheet.
class ViewerCountPill extends StatelessWidget {
  const ViewerCountPill({
    super.key,
    required this.count,
    this.onTap,
  });

  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: DnkColors.ink.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.visibility_rounded, size: 13, color: DnkColors.moonDim),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: DnkColors.textPrimary,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: child);
  }
}
