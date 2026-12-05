import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Shared motion vocabulary for the whole app.
///
/// Every value here is tuned for a 60 fps phone: short durations, light
/// transforms (opacity + offset + scale only, so the layer can be rasterised
/// once), and no implicit animation that rebuilds a whole page.
abstract final class DnkMotion {
  static const Duration fast = Duration(milliseconds: 200);
  static const Duration base = Duration(milliseconds: 340);
  static const Duration slow = Duration(milliseconds: 540);
  static const Duration ambient = Duration(milliseconds: 9000);

  static const Curve enter = Cubic(0.20, 0.90, 0.15, 1.0);
  static const Curve exit = Cubic(0.32, 0.72, 0.0, 1.0);
  static const Curve spring = Cubic(0.22, 1.18, 0.36, 1.0);
}

/// Fades and lifts a child into place once, with an optional stagger delay.
///
/// Used to reveal page sections in sequence (header → stats → cards → grid)
/// instead of dropping a fully painted page on screen.
class DnkRise extends StatefulWidget {
  const DnkRise({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = DnkMotion.slow,
    this.offset = 18,
    this.scaleFrom = 0.985,
    this.curve = DnkMotion.enter,
    this.animate = true,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offset;
  final double scaleFrom;
  final Curve curve;

  /// Set false for reduced-motion users / screenshot tests.
  final bool animate;

  @override
  State<DnkRise> createState() => _DnkRiseState();
}

class _DnkRiseState extends State<DnkRise>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _curve =
      CurvedAnimation(parent: _c, curve: widget.curve);
  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (!widget.animate) {
      _c.value = 1;
      _started = true;
      return;
    }
    // Defer one frame so the first build is cheap and the stagger is visible.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.delay > Duration.zero) {
        await Future<void>.delayed(widget.delay);
        if (!mounted) return;
      }
      _started = true;
      _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_started && !widget.animate) return widget.child;
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final t = _curve.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - t)),
            child: Transform.scale(
              scale: widget.scaleFrom + (1 - widget.scaleFrom) * t,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Reveals a list of children one after another (60 ms apart by default).
class DnkStagger extends StatelessWidget {
  const DnkStagger({
    super.key,
    required this.children,
    this.step = const Duration(milliseconds: 60),
    this.initialDelay = Duration.zero,
    this.animate = true,
  });

  final List<Widget> children;
  final Duration step;
  final Duration initialDelay;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++)
          DnkRise(
            delay: initialDelay + step * i,
            animate: animate,
            child: children[i],
          ),
      ],
    );
  }
}

/// A tappable that dips to 96 % and springs back — the "physical" feel of a
/// native button without the ripple noise.
class DnkPress extends StatefulWidget {
  const DnkPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final HitTestBehavior behavior;

  @override
  State<DnkPress> createState() => _DnkPressState();
}

class _DnkPressState extends State<DnkPress> {
  bool _down = false;

  void _set(bool value) {
    if (_down == value) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: widget.behavior,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onTapDown: widget.onTap == null ? null : (_) => _set(true),
      onTapUp: widget.onTap == null ? null : (_) => _set(false),
      onTapCancel: widget.onTap == null ? null : () => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: _down ? DnkMotion.fast : DnkMotion.base,
        curve: _down ? Curves.easeOut : DnkMotion.spring,
        child: widget.child,
      ),
    );
  }
}

/// Frosted "glass" surface used by sheets, pills and hero cards.
class DnkGlass extends StatelessWidget {
  const DnkGlass({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding = const EdgeInsets.all(14),
    this.tint,
    this.blur = 14,
    this.borderOpacity = 0.10,
    this.glow,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final double blur;
  final double borderOpacity;

  /// Optional coloured halo drawn *behind* the panel (cheap: one shadow).
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          if (glow != null)
            BoxShadow(
              color: glow!.withValues(alpha: 0.22),
              blurRadius: 26,
              spreadRadius: -4,
              offset: const Offset(0, 10),
            ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  (tint ?? DnkColors.ink2).withValues(alpha: 0.72),
                  (tint ?? DnkColors.ink).withValues(alpha: 0.62),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: borderOpacity),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Animated gold ring that breathes behind an avatar or a live seat.
class DnkHalo extends StatefulWidget {
  const DnkHalo({
    super.key,
    required this.child,
    this.color,
    this.size,
    this.thickness = 2,
    this.period = const Duration(milliseconds: 2600),
    this.animate = true,
  });

  final Widget child;
  final Color? color;
  final double? size;
  final double thickness;
  final Duration period;
  final bool animate;

  @override
  State<DnkHalo> createState() => _DnkHaloState();
}

class _DnkHaloState extends State<DnkHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _c.repeat(reverse: true);
    } else {
      _c.value = 0.5;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? DnkColors.gold;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Container(
          width: widget.size,
          height: widget.size,
          padding: EdgeInsets.all(widget.thickness + 1),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              colors: [
                color.withValues(alpha: 0.15 + 0.35 * t),
                color.withValues(alpha: 0.85),
                color.withValues(alpha: 0.15 + 0.35 * t),
              ],
              stops: const [0.0, 0.5, 1.0],
              transform: GradientRotation(math.pi * 2 * _c.value),
            ),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.18 + 0.22 * t),
                blurRadius: 14 + 10 * t,
                spreadRadius: 1 + 3 * t,
              ),
            ],
          ),
          child: child,
        );
      },
    );
  }
}

/// Slow aurora of blurred colour blobs — the page-level ambience.
///
/// Three blobs, one controller, one repaint boundary: measurable cost is a
/// couple of milliseconds per frame even on a weak GPU.
class DnkAurora extends StatefulWidget {
  const DnkAurora({
    super.key,
    this.colors = const [
      DnkColors.gold,
      DnkColors.lotus,
      DnkColors.copper,
    ],
    this.opacity = 0.26,
    this.animate = true,
  });

  final List<Color> colors;
  final double opacity;
  final bool animate;

  @override
  State<DnkAurora> createState() => _DnkAuroraState();
}

class _DnkAuroraState extends State<DnkAurora>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: DnkMotion.ambient,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _c.repeat();
    } else {
      _c.value = 0.35;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value * math.pi * 2;
            final c = widget.colors;
            return Stack(
              fit: StackFit.expand,
              children: [
                _blob(
                  color: c[0],
                  alignment: Alignment(
                    -0.55 + 0.25 * math.sin(t),
                    -0.75 + 0.18 * math.cos(t * 1.3),
                  ),
                  size: 0.9,
                ),
                _blob(
                  color: c[1 % c.length],
                  alignment: Alignment(
                    0.75 + 0.2 * math.cos(t * 0.8),
                    0.1 + 0.22 * math.sin(t * 0.9),
                  ),
                  size: 0.75,
                ),
                _blob(
                  color: c[2 % c.length],
                  alignment: Alignment(
                    -0.2 + 0.3 * math.sin(t * 0.6 + 1.7),
                    0.85 + 0.12 * math.cos(t * 0.7),
                  ),
                  size: 0.85,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _blob({
    required Color color,
    required Alignment alignment,
    required double size,
  }) {
    return Align(
      alignment: alignment,
      child: FractionallySizedBox(
        widthFactor: size,
        heightFactor: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: widget.opacity),
                color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Counts a number up from `from` to `value` with an ease-out curve.
class DnkCounter extends StatelessWidget {
  const DnkCounter({
    super.key,
    required this.value,
    this.from = 0,
    this.duration = const Duration(milliseconds: 700),
    this.style,
    this.formatter,
  });

  final int value;
  final int from;
  final Duration duration;
  final TextStyle? style;
  final String Function(int)? formatter;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: from.toDouble(), end: value.toDouble()),
      duration: duration,
      curve: DnkMotion.enter,
      builder: (context, v, _) {
        final n = v.round();
        return Text(
          formatter?.call(n) ?? _compact(n),
          style: style,
        );
      },
    );
  }

  static String _compact(int n) {
    if (n >= 1000000) {
      final v = n / 1000000;
      return '${v.toStringAsFixed(v >= 10 ? 0 : 1)}M';
    }
    if (n >= 10000) {
      final v = n / 1000;
      return '${v.toStringAsFixed(v >= 10 ? 0 : 1)}K';
    }
    return '$n';
  }
}

/// A light sweep that crosses the child every few seconds (VIP badges, "LIVE"
/// pills, the gold CTA in the wallet).
class DnkShine extends StatefulWidget {
  const DnkShine({
    super.key,
    required this.child,
    this.period = const Duration(milliseconds: 3200),
    this.strength = 0.35,
    this.animate = true,
  });

  final Widget child;
  final Duration period;
  final double strength;
  final bool animate;

  @override
  State<DnkShine> createState() => _DnkShineState();
}

class _DnkShineState extends State<DnkShine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        // Sweep for the first 45 % of the cycle, then rest.
        final raw = (_c.value / 0.45).clamp(0.0, 1.0);
        final dx = -1.4 + 2.8 * Curves.easeInOut.transform(raw);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(dx - 0.5, -1),
            end: Alignment(dx + 0.5, 1),
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: widget.strength),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

/// Skeleton block with a travelling highlight (used while a profile loads).
class DnkShimmer extends StatefulWidget {
  const DnkShimmer({
    super.key,
    required this.height,
    this.width,
    this.radius = 12,
    this.baseColor,
  });

  final double height;
  final double? width;
  final double radius;
  final Color? baseColor;

  @override
  State<DnkShimmer> createState() => _DnkShimmerState();
}

class _DnkShimmerState extends State<DnkShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.baseColor ?? DnkColors.surface3;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1 + 2 * _c.value, 0),
              end: Alignment(1 + 2 * _c.value, 0),
              colors: [
                base.withValues(alpha: 0.55),
                base.withValues(alpha: 0.95),
                base.withValues(alpha: 0.55),
              ],
            ),
          ),
        );
      },
    );
  }
}

