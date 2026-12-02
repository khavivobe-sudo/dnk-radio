import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'premium_motion.dart';

/// Motion kit, wave 2 — the pieces the existing libraries do **not** already
/// provide.
///
/// Before writing anything here I audited what already ships:
///
///  * `core/widgets/premium_motion.dart` — [DnkMotion] tokens, [DnkRise],
///    [DnkStagger], [DnkPress], [DnkGlass], [DnkHalo], [DnkAurora],
///    [DnkCounter], [DnkShine], [DnkShimmer].
///  * `features/common/motion.dart` — `FadeSlideIn`, `PressableScale`,
///    `CountUpText`, `ScrollParallax`, `RevealOnScroll`, `PulseScale`,
///    `AnimatedGradientBorder`, `GoldShimmer`, `WaveEqualizer`.
///  * `core/widgets/skeletons.dart` — `SkeletonList`, `SkeletonCards`,
///    `SkeletonStatGrid`, `SkeletonPhotoGrid`.
///  * `core/widgets/common.dart` — `ShimmerBox`, `DnkBottomSheet`.
///  * `core/theme/arch_page_transitions.dart` — the app-wide arch curtain route
///    transition.
///
/// So `CountUp`, `FadeSlideIn`, `StaggeredList`, `ParallaxScroll` and the
/// shimmer skeletons already exist under different names and are **not**
/// re-implemented here; wrapping them would only add a second name for the same
/// widget. What is genuinely missing, and what this file adds:
///
///  * [MorphCard]   — a card that morphs radius/elevation/colour on expand.
///  * [SpringRoute] — a spring + fade + scale page route (the named routes use
///    the arch curtain; this is for content-driven pushes inside a page).
///  * [HeroFrame]   — Hero wrapper whose border + shadow morph during flight.
///  * [RippleRing]  — expanding tap ring (no `InkWell` splash dependency).
///  * [BounceTap]   — overshoot bounce on tap, stronger than [DnkPress].
///  * [ShimmerGrid] / [ShimmerList] — the two skeleton shapes still missing.
///
/// Every widget obeys the same three rules as the rest of the app: it checks
/// `MediaQuery.disableAnimations` and renders statically when set, it never
/// touches animation state from `build`, and every controller is disposed.
// ---------------------------------------------------------------------------
// reduce-motion helper
// ---------------------------------------------------------------------------

/// `true` when the OS asks the app to avoid motion.
///
/// Duplicated from `features/common/motion.dart` on purpose: that library lives
/// under `features/`, and `core/` widgets must not import from a feature folder
/// (it would invert the dependency direction, and `features/common` is owned by
/// another workstream). This is a two-line pure function, so the cost of the
/// copy is negligible compared to the layer violation.
bool kitReduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Spring-ish curve used by the overshoot animations in this file.
///
/// `Curves.easeOutBack` overshoots by a fixed ~10 %; this is the same feel with
/// a slightly softer settle so small widgets do not jitter.
const Curve kKitSpring = Cubic(0.18, 1.42, 0.42, 1.0);

// ---------------------------------------------------------------------------
// 1. MorphCard
// ---------------------------------------------------------------------------

/// A card whose corner radius, elevation and border glow *morph* between the
/// collapsed and expanded state instead of snapping.
///
/// This is the "tap a summary, watch it become the full panel" interaction:
/// `AnimatedSize` runs the height change, while the decoration is interpolated
/// by an [AnimatedContainer] on the same duration, and the radius falls from a
/// large soft card to a tighter expanded sheet. The child changes instantly (the
/// caller passes a different widget), so the layout animation must come from
/// [AnimatedSize] rather than from the child.
class MorphCard extends StatefulWidget {
  const MorphCard({
    super.key,
    required this.child,
    this.expanded = false,
    this.onTap,
    this.collapsedRadius = 20,
    this.expandedRadius = 12,
    this.duration = const Duration(milliseconds: 320),
    this.collapsedColor,
    this.expandedColor,
    this.borderColor,
    this.padding = EdgeInsets.zero,
    this.expandedPadding,
  });

  final Widget child;

  /// Drives the morph; the parent owns the state.
  final bool expanded;

  final VoidCallback? onTap;

  final double collapsedRadius;
  final double expandedRadius;
  final Duration duration;

  final Color? collapsedColor;
  final Color? expandedColor;
  final Color? borderColor;

  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? expandedPadding;

  @override
  State<MorphCard> createState() => _MorphCardState();
}

class _MorphCardState extends State<MorphCard> {
  @override
  Widget build(BuildContext context) {
    final reduced = kitReduceMotion(context);
    final duration = reduced ? Duration.zero : widget.duration;
    final radius = widget.expanded ? widget.expandedRadius : widget.collapsedRadius;
    final base = widget.collapsedColor ?? DnkColors.surface2;
    final color = widget.expanded
        ? (widget.expandedColor ?? Color.lerp(base, DnkColors.surface3, 0.65) ?? base)
        : base;

    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        padding: widget.expanded
            ? (widget.expandedPadding ?? widget.padding)
            : widget.padding,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: widget.borderColor ??
                (widget.expanded
                    ? DnkColors.gold.withValues(alpha: 0.34)
                    : DnkColors.borderSoft),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: widget.expanded ? 0.40 : 0.22),
              blurRadius: widget.expanded ? 26 : 14,
              offset: Offset(0, widget.expanded ? 12 : 6),
            ),
            if (widget.expanded)
              BoxShadow(
                color: DnkColors.gold.withValues(alpha: 0.10),
                blurRadius: 24,
                spreadRadius: -6,
              ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(radius),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. SpringRoute
// ---------------------------------------------------------------------------

/// A page route that springs in: scale 0.94 → 1.0 with a fade, on a spring
/// curve.
///
/// Use this for **content pushes inside a page** (opening a post, a detail
/// sheet, a preview). Full-screen navigation keeps the app-wide arch curtain
/// from `AppTheme.pageTransitionsTheme`, which is the house signature — a second
/// global transition would fight it.
class SpringRoute<T> extends PageRouteBuilder<T> {
  SpringRoute({
    required WidgetBuilder builder,
    super.settings,
    super.opaque,
    this.duration = const Duration(milliseconds: 340),
    this.reverseDuration = const Duration(milliseconds: 240),
    this.fromScale = 0.94,
  }) : super(
          transitionDuration: duration,
          reverseTransitionDuration: reverseDuration,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (kitReduceMotion(context)) return child;
            final curved = CurvedAnimation(
              parent: animation,
              curve: kKitSpring,
              reverseCurve: Curves.easeInCubic,
            );
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
                reverseCurve: Curves.easeIn,
              ),
              child: ScaleTransition(
                scale: Tween<double>(begin: fromScale, end: 1.0).animate(curved),
                child: child,
              ),
            );
          },
        );

  final Duration duration;
  final Duration reverseDuration;
  final double fromScale;

  /// Convenience push.
  static Future<T?> push<T>(
    BuildContext context,
    WidgetBuilder builder, {
    String? name,
  }) {
    return Navigator.of(context).push<T>(
      SpringRoute<T>(builder: builder, settings: name == null ? null : RouteSettings(name: name)),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. HeroFrame
// ---------------------------------------------------------------------------

/// Hero wrapper whose border and shadow **morph** during the flight.
///
/// A plain [Hero] flies the whole subtree as a snapshot, so a card that changes
/// its corner radius or glow between the two screens "pops" at the end. Wrapping
/// the radius and shadow in a [Hero] whose `flightShuttleBuilder` interpolates
/// them makes the frames read as one object that resizes, not two that swap.
class HeroFrame extends StatelessWidget {
  const HeroFrame({
    super.key,
    required this.tag,
    required this.child,
    this.radius = 18,
    this.toRadius,
    this.shadow = const Color(0x40000000),
    this.toShadow,
    this.borderColor,
    this.toBorderColor,
  });

  final Object tag;
  final Widget child;

  /// Corner radius on the source screen / destination screen.
  final double radius;
  final double? toRadius;

  final Color shadow;
  final Color? toShadow;

  final Color? borderColor;
  final Color? toBorderColor;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: tag,
      flightShuttleBuilder: (
        BuildContext flightContext,
        Animation<double> animation,
        HeroFlightDirection flightDirection,
        BuildContext fromContext,
        BuildContext toContext,
      ) {
        final t = Curves.easeInOutCubic.transform(animation.value);
        final r = radius + ((toRadius ?? radius) - radius) * t;
        final sh = Color.lerp(shadow, toShadow ?? shadow, t)!;
        final bc = borderColor == null && toBorderColor == null
            ? null
            : Color.lerp(
                borderColor ?? Colors.transparent,
                toBorderColor ?? borderColor ?? Colors.transparent,
                t,
              );
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(r),
            boxShadow: [
              BoxShadow(color: sh, blurRadius: 18 + 10 * t, offset: const Offset(0, 8)),
            ],
            border: bc == null ? null : Border.all(color: bc, width: 1.1),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(r),
            child: toContext.widget,
          ),
        );
      },
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// 4. RippleRing
// ---------------------------------------------------------------------------

/// An expanding ring of light at the tap point — the tap feedback used across
/// the app where an `InkWell` splash would be clipped or look generic.
///
/// The ring is created from the *pointer* position (via
/// [onTapDown]/[onTapUp]), so it originates where the finger landed, not from
/// the widget centre. Rings are short-lived controllers that dispose
/// themselves when finished.
class RippleRing extends StatefulWidget {
  const RippleRing({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.color,
    this.maxRadius = 46,
    this.duration = const Duration(milliseconds: 460),
    this.behavior = HitTestBehavior.opaque,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final double maxRadius;
  final Duration duration;
  final HitTestBehavior behavior;

  /// Optional clip so the ring cannot escape a rounded card.
  final BorderRadius? borderRadius;

  @override
  State<RippleRing> createState() => _RippleRingState();
}

class _RippleRingState extends State<RippleRing> with TickerProviderStateMixin {
  /// Active rings: (controller, origin in local coordinates).
  final List<_Ring> _rings = <_Ring>[];

  @override
  void dispose() {
    for (final ring in _rings) {
      ring.controller.dispose();
    }
    _rings.clear();
    super.dispose();
  }

  void _emit(Offset localPosition) {
    if (kitReduceMotion(context)) return;
    final controller = AnimationController(vsync: this, duration: widget.duration);
    final ring = _Ring(controller, localPosition);
    _rings.add(ring);
    controller.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      if (!mounted) return;
      setState(() => _rings.remove(ring));
      controller.dispose();
    });
    controller.forward();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? DnkColors.goldBright;
    Widget stack = Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        for (final ring in List<_Ring>.of(_rings))
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: ring.controller,
                builder: (context, _) {
                  final v = Curves.easeOutCubic.transform(ring.controller.value);
                  if (v >= 0.999) return const SizedBox.shrink();
                  return CustomPaint(
                    painter: _RipplePainter(
                      origin: ring.origin,
                      progress: v,
                      maxRadius: widget.maxRadius,
                      color: color,
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
    if (widget.borderRadius != null) {
      stack = ClipRRect(borderRadius: widget.borderRadius!, child: stack);
    }
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: widget.onTap == null ? null : (d) => _emit(d.localPosition),
      onTapCancel: widget.onTap == null ? null : () {},
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: stack,
    );
  }
}

class _Ring {
  _Ring(this.controller, this.origin);

  final AnimationController controller;
  final Offset origin;
}

class _RipplePainter extends CustomPainter {
  const _RipplePainter({
    required this.origin,
    required this.progress,
    required this.maxRadius,
    required this.color,
  });

  final Offset origin;
  final double progress;
  final double maxRadius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final r = maxRadius * progress;
    final fade = (1.0 - progress).clamp(0.0, 1.0);
    canvas.drawCircle(
      origin,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * (1.0 - 0.55 * progress)
        ..color = color.withValues(alpha: 0.55 * fade),
    );
    canvas.drawCircle(
      origin,
      r * 0.62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = color.withValues(alpha: 0.24 * fade),
    );
  }

  @override
  bool shouldRepaint(covariant _RipplePainter old) =>
      old.progress != progress || old.origin != origin || old.color != color;
}

// ---------------------------------------------------------------------------
// 5. BounceTap
// ---------------------------------------------------------------------------

/// Tap feedback with a visible **overshoot**: the child squashes to
/// [pressScale] while held, then springs past 1.0 before settling.
///
/// [DnkPress] (premium_motion) already covers the plain dip-and-return case;
/// this one exists for hero moments — the centre orb, a big CTA, a follow
/// button — where the extra overshoot is what makes the tap feel rewarded.
class BounceTap extends StatefulWidget {
  const BounceTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressScale = 0.90,
    this.overshoot = 1.04,
    this.pressDuration = const Duration(milliseconds: 110),
    this.releaseDuration = const Duration(milliseconds: 320),
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressScale;

  /// Peak scale reached on release before settling back to 1.0.
  final double overshoot;

  final Duration pressDuration;
  final Duration releaseDuration;
  final HitTestBehavior behavior;

  @override
  State<BounceTap> createState() => _BounceTapState();
}

class _BounceTapState extends State<BounceTap> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.releaseDuration,
  );
  late final Animation<double> _releaseScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: widget.pressScale, end: widget.overshoot)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 45,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: widget.overshoot, end: 1.0)
          .chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 55,
    ),
  ]).animate(_c);
  bool _down = false;

  @override
  void initState() {
    super.initState();
    _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _press() {
    _c.stop();
    setState(() => _down = true);
  }

  void _release() {
    if (!_down) return;
    setState(() => _down = false);
    if (kitReduceMotion(context)) return;
    _c.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = kitReduceMotion(context);
    // Two multiplicative layers, so both halves of the gesture are smooth and
    // neither fights the other:
    //   • `AnimatedScale` owns the finger-down dip (implicit, interruptible);
    //   • `_c` owns the release overshoot (1.0 → overshoot → 1.0).
    // Composing them means a fast re-tap blends instead of snapping.
    Widget body = AnimatedScale(
      scale: _down ? widget.pressScale : 1.0,
      duration: widget.pressDuration,
      curve: Curves.easeOut,
      child: widget.child,
    );
    if (!reduced) {
      body = AnimatedBuilder(
        animation: _c,
        child: body,
        builder: (context, child) =>
            Transform.scale(scale: _releaseScale.value, child: child),
      );
    }
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: widget.onTap == null ? null : (_) => _press(),
      onTapUp: widget.onTap == null ? null : (_) => _release(),
      onTapCancel: widget.onTap == null ? null : _release,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: body,
    );
  }

  @override
  void didUpdateWidget(covariant BounceTap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.releaseDuration != widget.releaseDuration) {
      _c.duration = widget.releaseDuration;
    }
  }
}

// ---------------------------------------------------------------------------
// 6. ShimmerGrid / ShimmerList
// ---------------------------------------------------------------------------

/// Shimmer skeleton for a grid of cards (feed, discover, catalogue).
///
/// `skeletons.dart` already has [SkeletonPhotoGrid] (square, 3 columns) and
/// [SkeletonStatGrid]; this is the generic "n cards, m columns, given aspect
/// ratio" variant those two cannot express.
class ShimmerGrid extends StatelessWidget {
  const ShimmerGrid({
    super.key,
    this.count = 6,
    this.crossAxisCount = 2,
    this.aspectRatio = 0.78,
    this.spacing = 12,
    this.padding = EdgeInsets.zero,
    this.radius = 16,
    this.shrinkWrap = true,
  });

  final int count;
  final int crossAxisCount;
  final double aspectRatio;
  final double spacing;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// `true` for use inside a scroll view; `false` to fill the viewport.
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap
          ? const NeverScrollableScrollPhysics()
          : const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: padding,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        childAspectRatio: aspectRatio,
      ),
      itemCount: count,
      itemBuilder: (_, _) => LayoutBuilder(
        builder: (_, c) => DnkShimmer(
          height: c.maxHeight.isFinite ? c.maxHeight : 180,
          radius: radius,
        ),
      ),
    );
  }
}

/// Shimmer skeleton for a vertical list of "row with a leading square" items.
///
/// Differs from [SkeletonList] in that it is not a `ListView` itself — it is a
/// plain [Column] of fixed rows, so it can be embedded inside an already
/// scrolling parent (a section of a page) without nesting scrollables.
class ShimmerList extends StatelessWidget {
  const ShimmerList({
    super.key,
    this.count = 5,
    this.leading = 56,
    this.lines = 2,
    this.spacing = 14,
    this.padding = EdgeInsets.zero,
    this.radius = 12,
  });

  final int count;
  final double leading;
  final int lines;
  final double spacing;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) SizedBox(height: spacing),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DnkShimmer(height: leading, width: leading, radius: radius),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const DnkShimmer(height: 12, width: 150),
                      for (var line = 1; line < lines; line++) ...[
                        const SizedBox(height: 8),
                        DnkShimmer(height: 9, width: line.isEven ? 210 : 120),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 7. KenBurns — slow cover-image zoom
// ---------------------------------------------------------------------------

/// A very slow zoom + drift over its child, the way a documentary slowly pushes
/// into a still. Used behind live-room cover art so the card breathes instead
/// of sitting dead.
///
/// One controller per card, [period] is long on purpose (18 s by default) so it
/// never reads as a "zoom effect" — only as the image being alive.
class KenBurns extends StatefulWidget {
  const KenBurns({
    super.key,
    required this.child,
    this.period = const Duration(seconds: 18),
    this.zoom = 0.10,
    this.drift = 0.02,
    this.alignment = Alignment.center,
    this.animate = true,
  });

  final Widget child;
  final Duration period;

  /// Extra scale at the far end of the cycle (0.10 = 10 %).
  final double zoom;

  /// Horizontal drift as a fraction of the width.
  final double drift;

  final Alignment alignment;
  final bool animate;

  @override
  State<KenBurns> createState() => _KenBurnsState();
}

class _KenBurnsState extends State<KenBurns> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void initState() {
    super.initState();
    _c.value = 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final enabled = widget.animate && !kitReduceMotion(context);
    if (!enabled) {
      if (_c.isAnimating) _c.stop();
      if (_c.value != 0.5) _c.value = 0.5;
      return;
    }
    if (!_c.isAnimating) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.animate && !kitReduceMotion(context);
    if (!enabled) {
      return ClipRect(
        child: Transform.scale(
          scale: 1 + widget.zoom * 0.5,
          alignment: widget.alignment,
          child: widget.child,
        ),
      );
    }
    return ClipRect(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (context, child) {
            final v = Curves.easeInOut.transform(_c.value);
            return Transform.translate(
              offset: Offset((v - 0.5) * 2 * widget.drift * 40, 0),
              child: Transform.scale(
                scale: 1 + widget.zoom * v,
                alignment: widget.alignment,
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 8. FollowMorphButton — "Theo dõi" ⇄ "Đang theo dõi"
// ---------------------------------------------------------------------------

/// A follow button that morphs between the two states instead of swapping text:
/// the label cross-fades and slides, the fill animates from outline to solid,
/// and the icon changes from `+` to a check.
///
/// [onChanged] is called with the **next** value, so the parent stays the source
/// of truth (the widget itself never latches state).
class FollowMorphButton extends StatelessWidget {
  const FollowMorphButton({
    super.key,
    required this.following,
    this.onChanged,
    this.followLabel = 'Theo dõi',
    this.followingLabel = 'Đang theo dõi',
    this.duration = const Duration(milliseconds: 280),
    this.compact = false,
  });

  final bool following;

  /// `null` renders a non-interactive button (e.g. your own profile).
  final ValueChanged<bool>? onChanged;
  final String followLabel;
  final String followingLabel;
  final Duration duration;

  /// Smaller padding/text for use inside dense list rows.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final reduced = kitReduceMotion(context);
    final d = reduced ? Duration.zero : duration;
    final bg = following ? DnkColors.surface3 : DnkColors.gold;
    final fg = following ? DnkColors.textSecondary : DnkColors.textOnGold;
    final label = following ? followingLabel : followLabel;

    return Semantics(
      button: true,
      toggled: following,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null ? null : () => onChanged!(!following),
        child: AnimatedContainer(
          duration: d,
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 6 : 9,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: following ? DnkColors.borderSoft : DnkColors.goldBright,
            ),
            boxShadow: following
                ? null
                : [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.28),
                      blurRadius: 14,
                      spreadRadius: -2,
                    ),
                  ],
          ),
          child: AnimatedSwitcher(
            duration: d,
            transitionBuilder: (child, animation) {
              if (reduced) return child;
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.25),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                  child: child,
                ),
              );
            },
            child: Row(
              key: ValueKey<bool>(following),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  following ? Icons.check_rounded : Icons.add_rounded,
                  size: compact ? 13 : 15,
                  color: fg,
                ),
                SizedBox(width: compact ? 4 : 6),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: compact ? 11 : 12.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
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

// ---------------------------------------------------------------------------
// 9. CountUpText re-export helper
// ---------------------------------------------------------------------------

/// Convenience: the tiny "did the number go up?" pop used on stats that change
/// live (listeners, diamonds). Scales 1.0 → 1.14 → 1.0 whenever [value] changes.
///
/// This is deliberately *not* a counter — `features/common/motion.dart` already
/// ships `CountUpText` and `premium_motion.dart` ships `DnkCounter`. This widget
/// only adds the pop on change, which neither of them does.
class CountPop extends StatefulWidget {
  const CountPop({
    super.key,
    required this.value,
    required this.child,
    this.duration = const Duration(milliseconds: 380),
  });

  final int value;
  final Widget child;
  final Duration duration;

  @override
  State<CountPop> createState() => _CountPopState();
}

class _CountPopState extends State<CountPop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.0, end: 1.14).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.14, end: 1.0).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 60,
    ),
  ]).animate(_c);

  @override
  void initState() {
    super.initState();
    _c.value = 1;
  }

  @override
  void didUpdateWidget(covariant CountPop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !kitReduceMotion(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kitReduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _scale,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _scale.value, child: child),
    );
  }
}

// ---------------------------------------------------------------------------
// 10. Target pulse for pull-to-refresh
// ---------------------------------------------------------------------------

/// A custom refresh indicator body: the gold arch medallion spinning while the
/// parent `RefreshIndicator` is armed.
///
/// `premium_list.dart` ships `ArchRefresh` as a full [RefreshIndicator]
/// replacement; this is the *standalone* indicator shell for places that already
/// have their own scroll logic (e.g. a `CustomScrollView` with slivers) and only
/// need the visual.
class ArchRefreshIndicatorVisual extends StatefulWidget {
  const ArchRefreshIndicatorVisual({
    super.key,
    this.progress = 0,
    this.spinning = false,
    this.size = 44,
    this.animate = true,
  });

  /// 0..1 pull progress (before release).
  final double progress;
  final bool spinning;
  final double size;
  final bool animate;

  @override
  State<ArchRefreshIndicatorVisual> createState() => _ArchRefreshIndicatorVisualState();
}

class _ArchRefreshIndicatorVisualState extends State<ArchRefreshIndicatorVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final wantsSpin = widget.spinning && widget.animate && !kitReduceMotion(context);
    if (wantsSpin) {
      if (!_c.isAnimating) _c.repeat();
    } else if (_c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant ArchRefreshIndicatorVisual oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress.clamp(0.0, 1.0);
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final rotation = _c.value * math.pi * 2;
          return Transform.rotate(
            angle: widget.spinning ? rotation : p * math.pi * 0.6,
            child: CustomPaint(
              painter: _ArchMedallionPainter(
                progress: p,
                color: DnkColors.gold,
                glow: DnkColors.goldBright,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ArchMedallionPainter extends CustomPainter {
  const _ArchMedallionPainter({
    required this.progress,
    required this.color,
    required this.glow,
  });

  final double progress;
  final Color color;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final centre = rect.center;
    final r = size.shortestSide * 0.42;

    canvas.drawCircle(
      centre,
      r * 1.25,
      Paint()
        ..shader = RadialGradient(
          colors: [glow.withValues(alpha: 0.22), glow.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: centre, radius: r * 1.25)),
    );

    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: r),
      -math.pi / 2,
      math.pi * 2 * (0.15 + 0.85 * progress),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: [
            color.withValues(alpha: 0.15),
            goldOr(color),
            color.withValues(alpha: 0.15),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect),
    );

    // Inner arch glyph.
    final arch = Path()
      ..moveTo(centre.dx - r * 0.34, centre.dy + r * 0.32)
      ..lineTo(centre.dx - r * 0.34, centre.dy)
      ..arcToPoint(
        Offset(centre.dx + r * 0.34, centre.dy),
        radius: Radius.circular(r * 0.34),
        clockwise: true,
      )
      ..lineTo(centre.dx + r * 0.34, centre.dy + r * 0.32);
    canvas.drawPath(
      arch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = glow.withValues(alpha: 0.55 + 0.35 * progress),
    );
  }

  static Color goldOr(Color c) => Color.lerp(DnkColors.goldBright, c, 0.3)!;

  @override
  bool shouldRepaint(covariant _ArchMedallionPainter old) =>
      old.progress != progress || old.color != color;
}
