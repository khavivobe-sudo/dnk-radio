import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../common/motion.dart';
import 'community_models.dart';

/// A pill for one trending hashtag: `#NhạcTrữTình · 24 bài · ▲3`.
///
/// The delta arrow is the whole point of the chip — it answers "is this really
/// rising?" at a glance, so it is colour-coded (jade = rising, lotus = fading,
/// muted = flat) and animated with a short upward slide when it goes up.
class TrendingHashtagChip extends StatelessWidget {
  const TrendingHashtagChip({
    super.key,
    required this.hashtag,
    this.onTap,
    this.selected = false,
    this.compact = false,
    this.rank,
  });

  final TrendingHashtag hashtag;
  final VoidCallback? onTap;
  final bool selected;

  /// Smaller paddings, for dense rails.
  final bool compact;

  /// 1-based position, rendered as a quiet `#1` prefix when present.
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final deltaColor = hashtag.isRising
        ? DnkColors.jade
        : hashtag.isFalling
        ? DnkColors.lotus
        : DnkColors.textTertiary;

    final content = AnimatedContainer(
      duration: reduced ? Duration.zero : DnkDurations.fast,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 13,
        vertical: compact ? 6 : 8,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        gradient: selected ? DnkColors.goldSheen : null,
        color: selected ? null : DnkColors.surface2,
        border: Border.all(
          color: selected
              ? DnkColors.goldBright
              : hashtag.isRising
              ? DnkColors.jade.withValues(alpha: 0.38)
              : DnkColors.borderSoft,
        ),
        boxShadow: hashtag.isRising && !selected
            ? [
                BoxShadow(
                  color: DnkColors.jade.withValues(alpha: 0.10),
                  blurRadius: 12,
                  spreadRadius: 0.5,
                ),
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rank != null) ...[
            Text(
              '$rank',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 9 : 10,
                fontWeight: FontWeight.w800,
                color: selected
                    ? DnkColors.textOnGold.withValues(alpha: 0.7)
                    : DnkColors.textTertiary,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            hashtag.display,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 11.5 : 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? DnkColors.textOnGold : DnkColors.textPrimary,
            ),
          ),
          const SizedBox(width: 7),
          Container(
            width: 1,
            height: 11,
            color: selected
                ? DnkColors.textOnGold.withValues(alpha: 0.3)
                : DnkColors.border,
          ),
          const SizedBox(width: 7),
          Text(
            '${formatCount(hashtag.postCount)} bài',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 9.5 : 10.5,
              fontWeight: FontWeight.w500,
              color: selected
                  ? DnkColors.textOnGold.withValues(alpha: 0.8)
                  : DnkColors.textTertiary,
            ),
          ),
          if (hashtag.delta != 0) ...[
            const SizedBox(width: 6),
            _Delta(
              hashtag: hashtag,
              color: selected
                  ? DnkColors.textOnGold.withValues(alpha: 0.85)
                  : deltaColor,
              compact: compact,
              reduced: reduced,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return PressableScale(
      onTap: onTap,
      scale: 0.96,
      haptic: false,
      child: content,
    );
  }
}

class _Delta extends StatelessWidget {
  const _Delta({
    required this.hashtag,
    required this.color,
    required this.compact,
    required this.reduced,
  });

  final TrendingHashtag hashtag;
  final Color color;
  final bool compact;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final rising = hashtag.isRising;
    final label = rising ? '+${hashtag.delta}' : '${hashtag.delta}';
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (rising || hashtag.isFalling)
          Icon(
            rising
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded,
            size: compact ? 9 : 10,
            color: color,
          ),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: compact ? 9 : 9.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
    if (!rising || reduced) return row;
    // Rising chips get one quiet float-up so the eye catches them.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 6, end: 0),
      duration: DnkDurations.slow,
      curve: Curves.easeOutCubic,
      builder: (context, offset, child) => Transform.translate(
        offset: Offset(0, offset),
        child: Opacity(
          opacity: (1 - offset / 6).clamp(0.0, 1.0),
          child: child,
        ),
      ),
      child: row,
    );
  }
}

/// Skeleton twin of [TrendingHashtagChip] for the discovery loading state.
class TrendingHashtagChipSkeleton extends StatelessWidget {
  const TrendingHashtagChipSkeleton({super.key, this.width = 132, this.compact = false});

  final double width;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: compact ? 28 : 34,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        color: DnkColors.surface2,
        border: Border.all(color: DnkColors.borderSoft),
      ),
    );
  }
}
