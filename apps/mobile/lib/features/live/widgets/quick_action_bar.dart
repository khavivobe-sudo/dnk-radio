import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// One action inside the quick bar.
@immutable
class QuickAction {
  const QuickAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.badge,
    this.gold = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// Optional small count bubble (unread gifts, queue length…).
  final int? badge;

  /// Gold accent for the primary action (hearts).
  final bool gold;
}

/// The collapsible "⋮" bar that groups the room's secondary actions.
///
/// ## Why it collapses
///
/// The bottom bar already carries the four things a viewer touches constantly
/// (composer, image, hearts, gift, mic). Adding share / music / theme / queue as
/// more circles would push the composer down to an unusable width on a small
/// phone. So those live behind one expanding button: the primary row stays
/// unchanged and the extras fan out upward, each with a label so nobody has to
/// guess what an icon means.
///
/// The expansion is a single [AnimationController] driving both the panel size
/// and the stagger, and it is skipped entirely under `disableAnimations`.
class QuickActionBar extends StatefulWidget {
  const QuickActionBar({
    super.key,
    required this.actions,
    this.alignment = Alignment.bottomRight,
  });

  final List<QuickAction> actions;
  final Alignment alignment;

  @override
  State<QuickActionBar> createState() => _QuickActionBarState();
}

class _QuickActionBarState extends State<QuickActionBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  bool get _open => _c.status == AnimationStatus.forward || _c.status == AnimationStatus.completed;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _c.reverse();
    } else {
      _c.forward();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return const SizedBox.shrink();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Align(
      alignment: widget.alignment,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // The expanded list. AnimatedSize gives the panel its "grow out of the
          // button" feel without a second controller.
          AnimatedSize(
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomRight,
            child: _open || reduceMotion
                ? _panel(context, reduceMotion: reduceMotion)
                : const SizedBox(width: 0, height: 0),
          ),
          if (_open || reduceMotion) const SizedBox(height: 6),
          _triggerButton(),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, {required bool reduceMotion}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: DnkColors.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < widget.actions.length; i++)
            _row(widget.actions[i], index: i, reduceMotion: reduceMotion),
        ],
      ),
    );
  }

  Widget _row(QuickAction action, {required int index, required bool reduceMotion}) {
    final row = InkWell(
      onTap: () {
        if (!reduceMotion) _c.reverse().then((_) => setState(() {}));
        setState(() {});
        action.onPressed();
      },
      borderRadius: BorderRadius.circular(DnkRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              action.label,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: DnkColors.textPrimary,
              ),
            ),
            if (action.badge != null && action.badge! > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: DnkColors.live,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  action.badge! > 99 ? '99+' : '${action.badge}',
                  style: const TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 7),
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: (action.gold ? DnkColors.gold : DnkColors.surface3)
                    .withValues(alpha: action.gold ? 0.22 : 0.9),
                border: Border.all(
                  color: action.gold ? DnkColors.gold.withValues(alpha: 0.5) : DnkColors.borderSoft,
                ),
              ),
              child: Icon(
                action.icon,
                size: 14,
                color: action.gold ? DnkColors.goldBright : DnkColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
    if (reduceMotion) return row;
    // Stagger: later rows arrive slightly after the panel begins opening.
    final start = (index * 0.10).clamp(0.0, 0.6);
    final curve = CurvedAnimation(
      parent: _c,
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.10, 0.20),
          end: Offset.zero,
        ).animate(curve),
        child: row,
      ),
    );
  }

  Widget _triggerButton() {
    return GestureDetector(
      onTap: _toggle,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _open
              ? DnkColors.gold.withValues(alpha: 0.18)
              : DnkColors.ink.withValues(alpha: 0.55),
          border: Border.all(
            color: _open ? DnkColors.gold : DnkColors.borderSoft,
          ),
        ),
        child: AnimatedRotation(
          turns: _open ? 0.125 : 0,
          duration: const Duration(milliseconds: 220),
          child: Transform.rotate(
            angle: _open ? 0 : math.pi / 2,
            child: Icon(
              Icons.chevron_left_rounded,
              size: 19,
              color: _open ? DnkColors.goldBright : DnkColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
