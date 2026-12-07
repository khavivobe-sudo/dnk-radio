import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';

/// Height of the MD3 navigation bar surface (without the system inset).
const double kAppNavBarHeight = 68;

/// Extra pixels above the bar that its top hairline and rim light need.
const double _kRim = 6;

/// The FAB diameter for the Go-Live orb.
const double kAppNavFabSize = 48;

/// One destination in the shell navigation.
class AppNavDestination {
  const AppNavDestination({
    required this.tab,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.badgeCount = 0,
    this.showDot = false,
  });

  final int tab;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int badgeCount;
  final bool showDot;
}

/// Symmetrical Material Design 3 navigation bar for the app shell.
///
/// Renders all destinations + the docked Go-Live orb as equal `Expanded` slots
/// inside a single `Row`, guaranteeing 0 px gap drift and zero label truncation
/// at every viewport width (320 px → desktop).
class AppNavBar extends StatelessWidget {
  const AppNavBar({
    super.key,
    required this.index,
    required this.onTap,
    required this.bottomInset,
    this.loading = false,
    this.destinations = defaultDestinations,
    this.badges = const <int, int>{},
  });

  final int index;
  final void Function(int) onTap;
  final double bottomInset;
  final bool loading;
  final List<AppNavDestination> destinations;
  final Map<int, int> badges;

  static const List<AppNavDestination> defaultDestinations = <AppNavDestination>[
    AppNavDestination(
      tab: Routes.tabHome,
      label: 'Trang chủ',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    AppNavDestination(
      tab: Routes.tabFeed,
      label: 'Dòng trôi',
      icon: Icons.auto_awesome_outlined,
      selectedIcon: Icons.auto_awesome_rounded,
    ),
    AppNavDestination(
      tab: Routes.tabCommunity,
      label: 'Cộng đồng',
      icon: Icons.explore_outlined,
      selectedIcon: Icons.explore,
    ),
    AppNavDestination(
      tab: Routes.tabRanking,
      label: 'Xếp hạng',
      icon: Icons.emoji_events_outlined,
      selectedIcon: Icons.emoji_events_rounded,
    ),
    AppNavDestination(
      tab: Routes.tabProfile,
      label: 'Cá nhân',
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final height = kAppNavBarHeight + bottomInset;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // 5 destinations + 1 orb = 6 equal `Expanded(flex: 1)` slots in ONE `Row`:
    // [0: Trang chủ, 1: Dòng trôi, 2: Mở sóng, 3: Cộng đồng, 4: Xếp hạng, 5: Cá nhân]
    // All 6 slots share identical width (1/6 each), eliminating any empty gap.
    final orbInsertIndex = destinations.length ~/ 2;
    final left = destinations.take(orbInsertIndex).toList(growable: false);
    final right = destinations.skip(orbInsertIndex).toList(growable: false);

    return SizedBox(
      height: height + _kRim,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ---- bar surface
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height + _kRim,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Md3.surfaceContainer.withValues(alpha: 0.97),
                border: Border(
                  top: BorderSide(
                    color: Md3.outlineVariant.withValues(alpha: 0.55),
                    width: 1,
                  ),
                ),
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        palette.accent.withValues(alpha: 0.24),
                        palette.moon.withValues(alpha: 0.12),
                        palette.accent.withValues(alpha: 0.24),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.28, 0.5, 0.72, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ---- 6 equal-width columns in ONE Row (zero phantom gap!)
          Positioned(
            left: 4,
            right: 4,
            bottom: bottomInset,
            height: kAppNavBarHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final destination in left)
                  Expanded(child: _destination(context, destination, reduced)),
                Expanded(
                  child: _GoLiveNavSlot(
                    onTap: () => onTap(Routes.tabGoLive),
                    palette: palette,
                    reduced: reduced,
                  ),
                ),
                for (final destination in right)
                  Expanded(child: _destination(context, destination, reduced)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _destination(
    BuildContext context,
    AppNavDestination destination,
    bool reduced,
  ) {
    final selected = destination.tab == _normalise(index);
    final badge = badges[destination.tab] ?? destination.badgeCount;
    return _NavDestinationButton(
      key: ValueKey<int>(destination.tab),
      destination: destination,
      selected: selected,
      loading: selected && loading,
      badgeCount: badge,
      reduced: reduced,
      onTap: () => onTap(destination.tab),
    );
  }
}

int _normalise(int tab) {
  if (AppNavBar.defaultDestinations.any((d) => d.tab == tab)) return tab;
  return Routes.tabHome;
}

class _NavDestinationButton extends StatefulWidget {
  const _NavDestinationButton({
    super.key,
    required this.destination,
    required this.selected,
    required this.loading,
    required this.badgeCount,
    required this.reduced,
    required this.onTap,
  });

  final AppNavDestination destination;
  final bool selected;
  final bool loading;
  final int badgeCount;
  final bool reduced;
  final VoidCallback onTap;

  @override
  State<_NavDestinationButton> createState() => _NavDestinationButtonState();
}

class _NavDestinationButtonState extends State<_NavDestinationButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _indicator = AnimationController(
    vsync: this,
    duration: Md3.emphasized,
    value: widget.selected ? 1 : 0,
  );

  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    if (widget.reduced) _indicator.value = widget.selected ? 1 : 0;
  }

  @override
  void didUpdateWidget(covariant _NavDestinationButton old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    if (widget.reduced) {
      _indicator.value = widget.selected ? 1 : 0;
    } else if (widget.selected) {
      _indicator.forward(from: 0);
    } else {
      _indicator.reverse();
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final d = widget.destination;
    final selected = widget.selected;

    final stateOpacity = _pressed
        ? Md3.statePressed
        : _focused
            ? Md3.stateFocus
            : _hovered
                ? Md3.stateHover
                : 0.0;

    final iconColor = selected ? palette.moon : DnkColors.textTertiary;
    final labelColor = selected ? palette.moon : DnkColors.textTertiary;

    return Semantics(
      button: true,
      selected: selected,
      label: d.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: FocusableActionDetector(
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxPillW = math.min(52.0, math.max(32.0, constraints.maxWidth - 6));
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 32,
                        width: maxPillW,
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedBuilder(
                              animation: _indicator,
                              builder: (context, _) {
                                final t = Curves.easeOutCubic.transform(_indicator.value);
                                if (t <= 0.001) return const SizedBox.shrink();
                                return Container(
                                  width: 26 + (maxPillW - 26) * t,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: palette.accent.withValues(alpha: 0.16 * t),
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(
                                      color: palette.accent.withValues(alpha: 0.28 * t),
                                    ),
                                  ),
                                );
                              },
                            ),
                            if (stateOpacity > 0)
                              Container(
                                width: maxPillW,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: iconColor.withValues(alpha: stateOpacity),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                AnimatedScale(
                                  scale: selected ? 1.0 : 0.94,
                                  duration: Md3.standard,
                                  curve: Md3.standardCurve,
                                  child: Icon(
                                    selected ? d.selectedIcon : d.icon,
                                    size: 21,
                                    color: iconColor,
                                  ),
                                ),
                                if (widget.badgeCount > 0)
                                  Positioned(
                                    top: -6,
                                    right: -10,
                                    child: _NavBadge(count: widget.badgeCount),
                                  )
                                else if (d.showDot)
                                  Positioned(
                                    top: -3,
                                    right: -5,
                                    child: Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: palette.accent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Md3.surfaceContainer,
                                          width: 1.2,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 13,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedDefaultTextStyle(
                            duration: Md3.standard,
                            curve: Md3.standardCurve,
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 10,
                              height: 1.15,
                              letterSpacing: 0.05,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              color: labelColor,
                            ),
                            child: Text(d.label, maxLines: 1, textAlign: TextAlign.center),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBadge extends StatelessWidget {
  const _NavBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: DnkColors.heart,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Md3.surfaceContainer, width: 1.2),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 9,
          height: 1,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Docked Go-Live slot inside the equal-column nav Row: raised glowing gold orb
/// + aligned baseline label so all 6 columns share identical spacing.
class _GoLiveNavSlot extends StatefulWidget {
  const _GoLiveNavSlot({
    required this.onTap,
    required this.palette,
    required this.reduced,
  });

  final VoidCallback onTap;
  final DayPalette palette;
  final bool reduced;

  @override
  State<_GoLiveNavSlot> createState() => _GoLiveNavSlotState();
}

class _GoLiveNavSlotState extends State<_GoLiveNavSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
  bool _pressed = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    if (!widget.reduced) _breath.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBreath();
  }

  @override
  void didUpdateWidget(covariant _GoLiveNavSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reduced != widget.reduced) {
      _syncBreath();
    }
  }

  void _syncBreath() {
    final reduced =
        widget.reduced || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (reduced) {
      if (_breath.isAnimating) _breath.stop();
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep silent reference to splitAt suppression if needed; unused locals avoided.
    return Semantics(
      button: true,
      label: 'Bắt đầu phát sóng',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Raised gold orb floating smoothly above the top rim (isolated in
                // its own RepaintBoundary so the breathing halo never repaints the bar!)
                Positioned(
                  top: -13,
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _breath,
                      child: Container(
                        width: kAppNavFabSize,
                        height: kAppNavFabSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: DnkColors.goldSheen,
                          border: Border.all(
                            color: DnkColors.goldGlow.withValues(
                              alpha: _pressed ? 0.95 : 0.65,
                            ),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: DnkColors.gold.withValues(
                                alpha: _pressed ? 0.55 : 0.34,
                              ),
                              blurRadius: _pressed ? 20 : 12,
                              spreadRadius: _pressed ? 2.5 : 0.8,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.podcasts_rounded,
                          color: DnkColors.textOnGold,
                          size: 23,
                        ),
                      ),
                      builder: (context, orbChild) {
                        final breathe = widget.reduced ? 0.5 : _breath.value;
                        final glow = widget.palette.haze;
                        final lift = _pressed ? 0.95 : (_hovered ? 1.04 : 1.0);
                        return Transform.scale(
                          scale: lift,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: kAppNavFabSize + 14 + 4 * breathe,
                                height: kAppNavFabSize + 14 + 4 * breathe,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      glow.withValues(alpha: 0.22 + 0.10 * breathe),
                                      glow.withValues(alpha: 0.0),
                                    ],
                                  ),
                                ),
                              ),
                              orbChild!,
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                // Aligned baseline label matching the 5 tab labels
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 9,
                  child: SizedBox(
                    height: 13,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Mở sóng',
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.goldBright.withValues(alpha: 0.92),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
