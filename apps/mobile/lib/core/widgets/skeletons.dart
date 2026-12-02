import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'common.dart';

/// Shimmer skeleton for a single list row (avatar + two text lines).
///
/// Used by list screens (notifications, search, admin users, blocked users…)
/// so loading never shows a bare spinner: the layout is visible immediately and
/// shimmer keeps the gold/dark language consistent.
class SkeletonListTile extends StatelessWidget {
  const SkeletonListTile({
    super.key,
    this.padding = const EdgeInsets.symmetric(
      horizontal: DnkSpacing.lg,
      vertical: 10,
    ),
    this.leadingSize = 42,
    this.leadingRadius,
    this.lines = 2,
    this.trailingWidth,
  });

  final EdgeInsetsGeometry padding;
  final double leadingSize;
  final double? leadingRadius;
  final int lines;
  final double? trailingWidth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          ShimmerBox(
            width: leadingSize,
            height: leadingSize,
            radius: leadingRadius ?? leadingSize / 2,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ShimmerBox(width: 132, height: 12),
                for (var i = 1; i < lines; i++) ...[
                  const SizedBox(height: 7),
                  ShimmerBox(width: i.isEven ? 180 : 96, height: 9),
                ],
              ],
            ),
          ),
          if (trailingWidth != null) ...[
            const SizedBox(width: 10),
            ShimmerBox(width: trailingWidth, height: 12),
          ],
        ],
      ),
    );
  }
}

/// Scrollable stack of skeleton rows, sized for list screens.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.rows = 6,
    this.padding = const EdgeInsets.symmetric(vertical: 6),
    this.leadingSize = 42,
    this.leadingRadius,
    this.lines = 2,
  });

  final int rows;
  final EdgeInsetsGeometry padding;
  final double leadingSize;
  final double? leadingRadius;
  final int lines;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: padding,
      itemCount: rows,
      itemBuilder: (_, _) => SkeletonListTile(
        leadingSize: leadingSize,
        leadingRadius: leadingRadius,
        lines: lines,
      ),
    );
  }
}

/// Card-shaped skeleton for inbox screens (reports, feedback, transactions).
class SkeletonCards extends StatelessWidget {
  const SkeletonCards({
    super.key,
    this.count = 4,
    this.height = 156,
    this.padding = const EdgeInsets.fromLTRB(
      DnkSpacing.lg,
      6,
      DnkSpacing.lg,
      24,
    ),
  });

  final int count;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: padding,
      itemCount: count,
      itemBuilder: (_, _) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: ShimmerBox(height: height, radius: DnkRadius.md),
      ),
    );
  }
}

/// 2-column skeleton matching the admin statistic cards.
class SkeletonStatGrid extends StatelessWidget {
  const SkeletonStatGrid({
    super.key,
    this.count = 6,
    this.crossAxisCount = 2,
    this.aspectRatio = 1.72,
  });

  final int count;
  final int crossAxisCount;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: aspectRatio,
      ),
      itemCount: count,
      itemBuilder: (_, _) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.md),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Row(
          children: const [
            ShimmerBox(width: 34, height: 34, radius: 17),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBox(width: 52, height: 14),
                  SizedBox(height: 6),
                  ShimmerBox(width: 82, height: 9),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Square skeleton tiles matching a profile post grid.
class SkeletonPhotoGrid extends StatelessWidget {
  const SkeletonPhotoGrid({
    super.key,
    this.count = 9,
    this.crossAxisCount = 3,
    this.spacing = 3,
  });

  final int count;
  final int crossAxisCount;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        childAspectRatio: 1,
      ),
      itemCount: count,
      itemBuilder: (_, _) => LayoutBuilder(
        builder: (_, constraints) => ShimmerBox(
          height: constraints.maxHeight.isFinite ? constraints.maxHeight : 110,
          radius: DnkRadius.sm,
        ),
      ),
    );
  }
}
