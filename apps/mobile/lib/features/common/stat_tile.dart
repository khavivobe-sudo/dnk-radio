import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart' show formatCount;
import 'motion.dart';

/// Compact metric used by profile stats and wallet summaries.
///
/// The number rolls up ([CountUpText]) whenever it changes, so a follower
/// going from 1.2K to 1.3K animates instead of snapping.
class DnkStatTile extends StatelessWidget {
  const DnkStatTile({
    super.key,
    required this.value,
    required this.label,
    this.formatter,
    this.onTap,
    this.highlight = false,
    this.compact = false,
  });

  final int value;
  final String Function(int value)? formatter;
  final String label;
  final VoidCallback? onTap;
  final bool highlight;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CountUpText(
          value: value,
          formatter: formatter ?? formatCount,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: compact ? 16 : 19,
            fontWeight: FontWeight.w700,
            height: 1.15,
            color: highlight ? DnkColors.goldBright : DnkColors.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: DnkColors.textTertiary,
          ),
        ),
      ],
    );
    if (onTap == null) return column;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DnkRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: column,
      ),
    );
  }
}

/// Vertical hairline separator between stats.
class StatDivider extends StatelessWidget {
  const StatDivider({super.key, this.height = 26});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: height, color: DnkColors.borderSoft);
  }
}
