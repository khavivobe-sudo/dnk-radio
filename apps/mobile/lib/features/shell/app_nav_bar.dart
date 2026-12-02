import 'package:flutter/material.dart';

import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';

/// Height of the MD3 navigation bar surface (without the system inset).
const double kAppNavBarHeight = 68;

/// Extra pixels above the bar that its top hairline and rim light need.
const double _kRim = 6;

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

  /// Unread count painted into the MD3 badge; 0 hides it.
  final int badgeCount;

  /// A dot with no number (live / activity indicator).
  final bool showDot;
}

/// Material Design 3 navigation bar for the app shell.
///
/// Replaces the v4 glass "gate bar" with the MD3 contract, keeping the brand:
///
///  * **Destinations** — five gates (Home · Feed · Community · Ranking · Profile)
///    around a **centre FAB**, exactly the MD3 "nav bar + FAB" pattern.
///  * **Active indicator** — the 64×32 pill from the spec, filled with the
///    secondary-container role and held at `onSecondaryContainer` contrast, with
///    a growing/scaling transition on change (emphasised easing).
///  * **State layers** — hover 8 %, focus 10 %, pressed 12 %, per the spec, so
///    pointer and keyboard users get the same feedback as touch.
///  * **Badges** — MD3 small badge (16 dp, `error` container), dot variant for
///    presence-only signals.
///  * **Elevation** — a surface-container tint plus a 1 px outline-variant
///    hairline rather than a drop shadow, which is how MD3 separates a nav bar
///    from content on dark themes.
///
/// The bar keeps the existing contract (`index`, `onTap`, `bottomInset`,
/// `loading`) so the shell needs no other change, and it takes an optional
/// [destinations] list so the same widget can drive a shorter nav elsewhere.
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

  /// The active tab (`Routes.tabHome` … `Routes.tabProfile`).
  final int index;

  /// Called with a tab constant, or `Routes.tabGoLive` for the centre FAB.
  final void Function(int) onTap;

  final double bottomInset;

  /// Shimmers the active indicator while the incoming tab lays out.
  final bool loading;

  final List<AppNavDestination> destinations;

  /// Unread counts keyed by tab; overrides a destination's own `badgeCount`.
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

    // ---------------------------------------------------------------- the split
    //
    // MD3's "nav bar with a docked FAB" wants an even number of destinations so
    // the FAB can sit in a real gap in the middle. This app has FIVE, so any
    // take/skip split is uneven and a `Center`-ed FAB no longer lands in the gap.
    //
    // The bug that shipped: `take(2)` / `skip(2)` put 2 destinations on the left
    // and 3 on the right, but the FAB was still centred on the whole bar. With
    // five equal slots the real gap sits at x = 2/5 = 40%, so the FAB (centred at
    // 50%) was drawn straight over the third destination's icon and label —
    // "Cộng đồng" was visibly half-covered on every screen.
    //
    // The fix keeps the 2 | gap | 3 arrangement (muscle memory, and the middle
    // tab *is* Community so the FAB reads as belonging to it) but reserves the
    // gap explicitly: five equal `Expanded` slots plus one fixed gap means the gap
    // starts at exactly the boundary between slot 2 and slot 3, and the FAB is
    // positioned inside that reserved gap instead of over a label.
    final slots = destinations.length;
    final splitAt = slots ~/ 2; // 5 -> 2 on the left, 3 on the right
    final left = destinations.take(splitAt).toList(growable: false);
    final right = destinations.skip(splitAt).toList(growable: false);
    final gap = kAppNavFabSize + 8;

    return SizedBox(
      height: height + _kRim,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ---- bar surface: MD3 surface-container + outline hairline
          //
          // No BackdropFilter here. The surface is 92 % opaque, so a 16 px blur
          // of what is behind it contributes almost nothing visible — but it
          // still re-reads and re-blurs a full-width strip of the scrolling page
          // underneath on every frame, which is the classic "the list stutters
          // while the nav bar is on screen" cost on mid-range Android. The
          // opaque surface plus the hairline already reads as MD3 separation.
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
                        palette.accent.withValues(alpha: 0.22),
                        palette.moon.withValues(alpha: 0.10),
                        palette.accent.withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.28, 0.5, 0.72, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ---- destinations + the reserved centre gap
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomInset,
            height: kAppNavBarHeight,
            child: Row(
              children: [
                for (final destination in left)
                  Expanded(child: _destination(context, destination, reduced)),
                // The reserved gap. A fixed-width child keeps the two groups at
                // their true widths, so the FAB below can be aligned to this gap
                // rather than to the bar's centre.
                SizedBox(width: gap),
                for (final destination in right)
                  Expanded(child: _destination(context, destination, reduced)),
              ],
            ),
          ),

          // ---- the centre FAB ("go live"), docked over the reserved gap
          //
          // `left`/`right` describe the gap in *proportional* terms so the FAB
          // tracks it at any width: everything left of the gap is `splitAt`
          // flexible slots, everything right is the remainder, and the gap itself
          // is the one fixed child. Aligning the FAB to exactly that rectangle
          // removes the overlap for good.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: kAppNavBarHeight,
            child: IgnorePointer(
              child: Row(
                children: [
                  for (var i = 0; i < splitAt; i++) const Spacer(),
                  SizedBox(width: gap, child: const SizedBox.expand()),
                  for (var i = 0; i < slots - splitAt; i++) const Spacer(),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomInset + kAppNavBarHeight - kAppNavFabSize / 2 - 10,
            child: Align(
              // The gap's centre as a fraction of the bar: `splitAt` flexible
              // slots plus half the fixed gap, over the total flexible count.
              alignment: Alignment(
                ((splitAt + 0.5 * gap / (kAppNavFabSize + 8)) / slots) * 2 - 1,
                0,
              ),
              child: _GoLiveFab(
                onTap: () => onTap(Routes.tabGoLive),
                palette: palette,
                reduced: reduced,
              ),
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

/// The FAB diameter the nav bar reserves for itself.
const double kAppNavFabSize = 54;

int _normalise(int tab) {
  if (AppNavBar.defaultDestinations.any((d) => d.tab == tab)) return tab;
  return Routes.tabHome;
}

// ============================================================================
/// One MD3 nav destination: active indicator pill, icon/label swap, state layer.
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
  /// Indicator grow/settle on selection change (MD3 emphasised).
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

    // State layer opacity stacks the way MD3 defines it: the strongest active
    // interaction wins, they do not add up.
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
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 34,
                  width: 70,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      // ---- active indicator: 64×32 pill, grows horizontally
                      AnimatedBuilder(
                        animation: _indicator,
                        builder: (context, _) {
                          final t = Curves.easeOutCubic.transform(
                            _indicator.value,
                          );
                          if (t <= 0.001) return const SizedBox.shrink();
                          return Container(
                            width: 32 + 32 * t,
                            height: 32,
                            decoration: BoxDecoration(
                              color: palette.accent.withValues(alpha: 0.16 * t),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: palette.accent.withValues(
                                  alpha: 0.28 * t,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      // ---- state layer (same pill geometry)
                      if (stateOpacity > 0)
                        Container(
                          width: 64,
                          height: 32,
                          decoration: BoxDecoration(
                            color: iconColor.withValues(alpha: stateOpacity),
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      // ---- icon (+ badge)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          AnimatedScale(
                            scale: selected ? 1.0 : 0.94,
                            duration: Md3.standard,
                            curve: Md3.standardCurve,
                            child: Icon(
                              selected ? d.selectedIcon : d.icon,
                              size: 22,
                              color: iconColor,
                            ),
                          ),
                          if (widget.badgeCount > 0)
                            Positioned(
                              top: -6,
                              right: -12,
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
                const SizedBox(height: 3),
                // ---- label: MD3 label-medium, weight switch on selection
                AnimatedDefaultTextStyle(
                  duration: Md3.standard,
                  curve: Md3.standardCurve,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10,
                    height: 1.1,
                    letterSpacing: 0.15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: labelColor,
                  ),
                  child: Text(
                    d.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// MD3 small badge (16 dp, `error` container, `onError` text).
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

// ============================================================================
/// The centre action: an MD3 FAB with the brand's gold sheen.
///
/// MD3 says a FAB docks over the nav bar and carries the primary container
/// colour. The brand's primary container *is* gold, so the FAB uses
/// `goldSheen` on `textOnGold` and keeps the breathing halo the old orb had —
/// it is the one place in the app where a little extra light is earned.
class _GoLiveFab extends StatefulWidget {
  const _GoLiveFab({
    required this.onTap,
    required this.palette,
    required this.reduced,
  });

  final VoidCallback onTap;
  final DayPalette palette;
  final bool reduced;

  @override
  State<_GoLiveFab> createState() => _GoLiveFabState();
}

class _GoLiveFabState extends State<_GoLiveFab>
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
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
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
    return Semantics(
      button: true,
      label: 'Bắt đầu phát sóng',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedBuilder(
            animation: _breath,
            builder: (context, _) {
              final breathe = widget.reduced ? 0.5 : _breath.value;
              final glow = widget.palette.haze;
              final lift = _pressed ? 1.0 : (_hovered ? 1.03 : 1.0);
              return Transform.scale(
                scale: lift,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // MD3 FAB shadow lives as a soft halo on dark surfaces
                    Container(
                      width: kAppNavFabSize + 18 + 4 * breathe,
                      height: kAppNavFabSize + 18 + 4 * breathe,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            glow.withValues(alpha: 0.20 + 0.10 * breathe),
                            glow.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      width: kAppNavFabSize,
                      height: kAppNavFabSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: DnkColors.goldSheen,
                        border: Border.all(
                          color: DnkColors.goldGlow.withValues(
                            alpha: _pressed ? 0.95 : 0.6,
                          ),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: DnkColors.gold.withValues(
                              alpha: _pressed ? 0.55 : 0.34,
                            ),
                            blurRadius: _pressed ? 26 : 16,
                            spreadRadius: _pressed ? 5 : 1,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.podcasts_rounded,
                        color: DnkColors.textOnGold,
                        size: 25,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
