import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../live_pro_api.dart';

/// Selectable category/topic chips for live rooms.
///
/// Reusable by the create-room page (owned by another agent): the stable API is
/// `RoomCategoryChips(selected: topic, onSelected: (category) => ...)` and the
/// catalogue lives in [LiveCategories]. The same chips are used by the schedule
/// editor so a scheduled room carries a real `category` code to the backend.
class RoomCategoryChips extends StatelessWidget {
  const RoomCategoryChips({
    super.key,
    this.selected,
    required this.onSelected,
    this.categories = LiveCategories.all,
    this.allowDeselect = true,
    this.compact = false,
    this.padding = EdgeInsets.zero,
  });

  /// Currently selected category code (or a free-text topic).
  final String? selected;
  final ValueChanged<LiveCategory?> onSelected;
  final List<LiveCategory> categories;
  final bool allowDeselect;
  final bool compact;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final selectedCode = LiveCategories.byCode(selected)?.code;
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: compact ? 6 : 8,
        runSpacing: compact ? 6 : 8,
        children: [
          for (final category in categories)
            _CategoryChip(
              category: category,
              selected: category.code == selectedCode,
              compact: compact,
              onTap: () {
                final isSelected = category.code == selectedCode;
                onSelected(isSelected && allowDeselect ? null : category);
              },
            ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final LiveCategory category;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: category.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12, vertical: compact ? 5 : 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_radius),
            gradient: selected ? DnkColors.goldSheen : null,
            color: selected ? null : DnkColors.surface2,
            border: Border.all(
              color: selected ? Colors.transparent : DnkColors.gold.withValues(alpha: 0.28),
            ),
            boxShadow: selected
                ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 2))]
                : null,
          ),
          child: Text(
            category.label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 11.5 : 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? DnkColors.textOnGold : DnkColors.textSecondary,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }

  double get _radius => compact ? 10 : 12;
}

/// A single read-only category label (used in the live-room header).
class RoomCategoryLabel extends StatelessWidget {
  const RoomCategoryLabel({super.key, required this.code, this.compact = false});

  final String? code;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final raw = (code ?? '').trim();
    if (raw.isEmpty) return const SizedBox.shrink();
    final category = LiveCategories.byCode(raw);
    final label = category?.label ?? raw;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 9, vertical: compact ? 2.5 : 3.5),
      decoration: BoxDecoration(
        color: DnkColors.gold.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.local_offer_outlined, size: 10, color: DnkColors.gold),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 9.5 : 10.5,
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

/// Bottom sheet picker for a category (returns null when dismissed).
abstract final class CategoryPickerSheet {
  static Future<LiveCategory?> show(
    BuildContext context, {
    String? selected,
    String title = 'Chọn chủ đề phòng',
  }) {
    return showModalBottomSheet<LiveCategory>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (sheetContext) => Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Playfair',
                        fontSize: 13,
                        letterSpacing: 2.4,
                        color: DnkColors.gold,
                      ),
                    ),
                    const Spacer(),
                    if (selected != null)
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Bỏ chọn', style: TextStyle(fontSize: 12.5, color: DnkColors.textTertiary)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: RoomCategoryChips(
                  selected: selected,
                  allowDeselect: false,
                  onSelected: (category) => Navigator.of(sheetContext).pop(category),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
