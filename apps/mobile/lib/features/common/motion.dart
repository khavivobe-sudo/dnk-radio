import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_services.dart' show Haptics;
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart' show formatCount;

// ============================================================================
// DNK Radio — motion kit
//
// Small, cheap, reusable motion primitives shared by the whole app. Every
// widget here:
//   • paints only through opacity / transform / custom-paint (60 fps safe),
//   • respects the OS “reduce motion” accessibility flag,
//   • disposes its controllers and keeps allocation per frame minimal.
// ============================================================================

/// Accessibility helper: `true` when the OS asks apps to avoid motion.
///
/// Read it once per `build` and fall back to a static presentation instead of
/// animating entrances.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// A staggered fade + rise entrance.
///
/// Wrap the item at position [index] of a list: the animation starts after
/// `index * 60ms` so a rail or grid “cascades” into place instead of popping.
/// The child is only built once — the animation rides on `FadeTransition` and
/// `SlideTransition`, so it never rebuilds its subtree.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = const Duration(milliseconds: 580),
    this.offset = 0.055,
    this.curve = const Cubic(0.20, 0.90, 0.15, 1.0),
    this.animate = true,
  });

  final Widget child;

  /// Position in the stagger sequence; delay = `index * 60ms` (capped).
  final int index;

  final Duration duration;

  /// Vertical travel as a fraction of the child height.
  final double offset;

  final Curve curve;

  /// Set `false` for children that are re-built on every scroll tick.
  final bool animate;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: widget.curve);
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: Offset(0, widget.offset),
    end: Offset.zero,
  ).animate(_t);
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    if (!widget.animate) {
      _c.value = 1;
      return;
    }
    final delay = widget.index.clamp(0, 18) * 60;
    if (delay == 0) {
      // Defer: `reduceMotion(context)` needs inherited widgets, which are only
      // safe from didChangeDependencies / after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start();
      });
      return;
    }
    _delay = Timer(Duration(milliseconds: delay), () {
      if (!mounted) return;
      _start();
    });
  }

  void _start() {
    if (!mounted) return;
    if (reduceMotion(context)) {
      _c.value = 1;
      return;
    }
    _c.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context) && !_c.isCompleted) {
      _delay?.cancel();
      _c.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant FadeSlideIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate && !_c.isCompleted) {
      _delay?.cancel();
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return widget.child;
    return FadeTransition(
      opacity: _t,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// Tactile press feedback: the child dips to [scale] while a finger is down,
/// then springs back. Optionally fires the tap callback plus a light haptic.
///
/// Use it around cards, avatars, tiles — anything that should feel physical.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    this.duration = const Duration(milliseconds: 130),
    this.haptic = true,
    this.onPressedChanged,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final Duration duration;
  final bool haptic;

  /// Fires when the finger goes down / lifts, for custom pressed styling.
  final ValueChanged<bool>? onPressedChanged;

  final HitTestBehavior behavior;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;

  void _push(bool down) {
    if (_down == down) return;
    setState(() => _down = down);
    widget.onPressedChanged?.call(down);
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      // When there is something to tap, claim the whole area (cards, tiles,
      // avatars); when inert, never steal taps from interactive children.
      behavior: interactive ? widget.behavior : HitTestBehavior.deferToChild,
      onTapDown: interactive ? (_) => _push(true) : null,
      onTapUp: interactive ? (_) => _push(false) : null,
      onTapCancel: interactive ? () => _push(false) : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) Haptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              if (widget.haptic) Haptics.impact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down && interactive ? widget.scale : 1,
        duration: _down
            ? widget.duration
            : Duration(milliseconds: (widget.duration.inMilliseconds * 2.1).round().clamp(220, 340)),
        curve: _down ? Curves.easeOutCubic : const Cubic(0.20, 0.90, 0.15, 1.0),
        child: widget.child,
      ),
    );
  }
}

/// An antique-gold hairline that sweeps around the border of [child] forever.
///
/// Used on hero cards and primary CTAs. Paints in its own layer, so the child
/// is never rebuilt and shimmer never repaints the screen behind it.
class AnimatedGradientBorder extends StatefulWidget {
  const AnimatedGradientBorder({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(DnkRadius.lg)),
    this.strokeWidth = 1.4,
    this.period = const Duration(milliseconds: 6200),
    this.animate = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double strokeWidth;
  final Duration period;
  final bool animate;

  @override
  State<AnimatedGradientBorder> createState() => _AnimatedGradientBorderState();
}

class _AnimatedGradientBorderState extends State<AnimatedGradientBorder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(reduceMotion(context));
  }

  @override
  void didUpdateWidget(covariant AnimatedGradientBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(reduceMotion(context));
  }

  void _sync(bool reduced) {
    if (!widget.animate || reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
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
      child: CustomPaint(
        foregroundPainter: _MovingBorderPainter(
          progress: _c,
          borderRadius: widget.borderRadius,
          strokeWidth: widget.strokeWidth,
          animate: widget.animate && !reduceMotion(context),
        ),
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}

class _MovingBorderPainter extends CustomPainter {
  _MovingBorderPainter({
    required this.progress,
    required this.borderRadius,
    required this.strokeWidth,
    required this.animate,
  }) : super(repaint: animate ? progress : null);

  final Animation<double> progress;
  final BorderRadius borderRadius;
  final double strokeWidth;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(strokeWidth / 2);

    // quiet copper base line
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = DnkColors.gold.withValues(alpha: 0.20),
    );
    if (!animate) return;

    final angle = progress.value * math.pi * 2;
    final sweep = SweepGradient(
      transform: GradientRotation(angle),
      colors: const [
        Color(0x00D4A24C),
        Color(0x55D4A24C),
        Color(0xFFF0CE8E),
        Color(0x55D4A24C),
        Color(0x00D4A24C),
      ],
      stops: const [0.0, 0.32, 0.5, 0.68, 1.0],
    );
    // Zero-blur layered soft halo (avoids per-frame MaskFilter.blur GPU stall
    // on mid-range Android devices while keeping the luminous golden rim).
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 3.0
        ..shader = sweep.createShader(rect)
        ..color = Colors.white.withValues(alpha: 0.28),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..shader = sweep.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _MovingBorderPainter old) =>
      old.strokeWidth != strokeWidth || old.borderRadius != borderRadius || old.animate != animate;
}

/// A slow band of light that drifts diagonally across [child].
///
/// Put it around the top-up hero card, legendary gift card or a gold CTA to
/// make it feel like polished metal under moving light.
class GoldShimmer extends StatefulWidget {
  const GoldShimmer({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.period = const Duration(milliseconds: 3400),
    this.opacity = 0.42,
    this.animate = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final Duration period;
  final double opacity;
  final bool animate;

  @override
  State<GoldShimmer> createState() => _GoldShimmerState();
}

class _GoldShimmerState extends State<GoldShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(reduceMotion(context));
  }

  void _sync(bool reduced) {
    if (!widget.animate || reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return widget.child;
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: widget.borderRadius,
                child: CustomPaint(
                  painter: _ShimmerPainter(
                    progress: _c,
                    color: DnkColors.goldGlow,
                    opacity: widget.opacity,
                    animate: !reduceMotion(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShimmerPainter extends CustomPainter {
  _ShimmerPainter({
    required this.progress,
    required this.color,
    required this.opacity,
    required this.animate,
  }) : super(repaint: animate ? progress : null);

  final Animation<double> progress;
  final Color color;
  final double opacity;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    if (!animate) return;
    final band = math.max(size.width * 0.42, 54.0);
    final travel = size.width + size.height + band;
    final dx = -band + progress.value * travel * 1.15;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.34);
    canvas.translate(-size.width / 2, -size.height / 2);
    final rect = Rect.fromLTWH(dx, -size.height, band, size.height * 3);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: opacity),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShimmerPainter old) => old.opacity != opacity || old.animate != animate;
}

/// Numbers that roll up when they change — likes, listeners, diamonds, coins.
///
/// Layout is a single `Text`; the tween interpolates the integer and re-formats
/// per frame. Respects reduce-motion and accepts a custom [formatter]
/// (e.g. `formatThousands` for the wallet).
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    this.style,
    this.formatter,
    this.duration = const Duration(milliseconds: 640),
    this.curve = Curves.easeOutCubic,
    this.textAlign,
    this.suffix = '',
    this.animate = true,
  });

  final int value;
  final TextStyle? style;
  final String Function(int value)? formatter;
  final Duration duration;
  final Curve curve;
  final TextAlign? textAlign;

  /// Appended after the animated number (e.g. `đ`, ` KC`).
  final String suffix;

  final bool animate;

  String _format(int v) => '${formatter?.call(v) ?? formatCount(v)}$suffix';

  @override
  Widget build(BuildContext context) {
    if (!animate || reduceMotion(context)) {
      return Text(_format(value), style: style, textAlign: textAlign);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: curve,
      builder: (_, v, _) => Text(_format(v.round()), style: style, textAlign: textAlign),
    );
  }
}

/// A breathing “LIVE” dot with a soft halo — drop it into live badges and
/// “đang phát” rows.
class PulsingLiveDot extends StatefulWidget {
  const PulsingLiveDot({
    super.key,
    this.size = 8,
    this.color = DnkColors.live,
    this.animate = true,
  });

  final double size;
  final Color color;
  final bool animate;

  @override
  State<PulsingLiveDot> createState() => _PulsingLiveDotState();
}

class _PulsingLiveDotState extends State<PulsingLiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final reduced = reduceMotion(context);
    if (!widget.animate || reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final static = !widget.animate || reduceMotion(context);
    if (static) return _dot(s, 1);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => _dot(s, _c.value),
    );
  }

  Widget _dot(double s, double t) {
    final glow = s * 2.4;
    return SizedBox(
      width: glow,
      height: glow,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: glow,
            height: glow,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  widget.color.withValues(alpha: 0.24 + 0.30 * t),
                  widget.color.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          Transform.scale(
            scale: 0.92 + 0.08 * t,
            child: Container(
              width: s,
              height: s,
              decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tiny animated equaliser bars for “đang phát / đang hát” indicators.
///
/// [playing] freezes the bars at rest; the whole widget is a single
/// `CustomPaint` in its own layer, so a list of cards stays cheap.
class WaveEqualizer extends StatefulWidget {
  const WaveEqualizer({
    super.key,
    this.playing = true,
    this.color = DnkColors.gold,
    this.height = 14,
    this.barCount = 5,
    this.barWidth = 2.6,
    this.gap = 2.6,
    this.animate = true,
  });

  final bool playing;
  final Color color;
  final double height;
  final int barCount;
  final double barWidth;
  final double gap;
  final bool animate;

  @override
  State<WaveEqualizer> createState() => _WaveEqualizerState();
}

class _WaveEqualizerState extends State<WaveEqualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  bool get _running => widget.playing && widget.animate;

  @override
  void initState() {
    super.initState();
    if (_running) _c.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant WaveEqualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (!_running || reduceMotion(context)) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paintProgress = _running && !reduceMotion(context) ? _c : null;
    final width = widget.barCount * widget.barWidth + (widget.barCount - 1) * widget.gap;
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: widget.height,
        child: CustomPaint(
          painter: _WavePainter(
            progress: paintProgress,
            color: widget.color,
            barCount: widget.barCount,
            barWidth: widget.barWidth,
            gap: widget.gap,
            playing: widget.playing,
          ),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.progress,
    required this.color,
    required this.barCount,
    required this.barWidth,
    required this.gap,
    required this.playing,
  }) : super(repaint: progress);

  final Animation<double>? progress;
  final Color color;
  final int barCount;
  final double barWidth;
  final double gap;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final t = progress?.value ?? 0;
    for (var i = 0; i < barCount; i++) {
      final phase = i * 1.9;
      final speed = 0.8 + (i % 3) * 0.22;
      final wave = progress == null
          ? (playing ? 0.55 : 0.22)
          : 0.16 + 0.84 * (0.5 + 0.5 * math.sin(t * math.pi * 2 * speed + phase));
      final h = math.max(2.0, size.height * (playing ? wave : 0.2 + 0.1 * i));
      final x = i * (barWidth + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, barWidth, h),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.color != color || old.playing != playing || old.barCount != barCount;
}

/// Fades a child up the first time it scrolls into the viewport.
///
/// No extra package: after the first layout it reads its own render box, and if
/// it is already visible it animates immediately; otherwise it listens to the
/// nearest [ScrollPosition] until it enters (removing the listener right after).
class RevealOnScroll extends StatefulWidget {
  const RevealOnScroll({
    super.key,
    required this.child,
    this.offset = 22,
    this.duration = const Duration(milliseconds: 600),
    this.curve = const Cubic(0.20, 0.90, 0.15, 1.0),
    this.delay = Duration.zero,
    this.animate = true,
  });

  final Widget child;

  /// Vertical rise in logical pixels.
  final double offset;

  final Duration duration;
  final Curve curve;
  final Duration delay;
  final bool animate;

  @override
  State<RevealOnScroll> createState() => _RevealOnScrollState();
}

class _RevealOnScrollState extends State<RevealOnScroll> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: widget.curve);
  ScrollPosition? _position;
  bool _started = false;
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    if (!widget.animate) _c.value = 1;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted || _started || !widget.animate) return;
    if (reduceMotion(context)) {
      _c.value = 1;
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      _revealLater();
      return;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final viewport = MediaQuery.maybeOf(context)?.size.height ?? double.infinity;
    if (top < viewport * 0.94 && top + box.size.height > 0) {
      _revealLater();
    } else {
      _position ??= Scrollable.maybeOf(context)?.position;
      _position?.addListener(_onScroll);
    }
  }

  void _onScroll() {
    if (_started || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final viewport = MediaQuery.maybeOf(context)?.size.height ?? double.infinity;
    if (top < viewport * 0.94 && top + box.size.height > 0) {
      _position?.removeListener(_onScroll);
      _revealLater();
    }
  }

  void _revealLater() {
    if (!mounted || _started) return;
    _started = true;
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _delay = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_onScroll);
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return widget.child;
    return AnimatedBuilder(
      animation: _t,
      builder: (_, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _t.value) * widget.offset),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// A gold hairline that draws itself in under a section title, with a soft
/// glow at the centre. One-shot, no controller attached to the tree afterwards.
class AnimatedGoldHairline extends StatelessWidget {
  const AnimatedGoldHairline({
    super.key,
    this.width = 72,
    this.thickness = 1.4,
    this.duration = const Duration(milliseconds: 820),
    this.margin = EdgeInsets.zero,
    this.animate = true,
  });

  final double width;
  final double thickness;
  final Duration duration;
  final EdgeInsetsGeometry margin;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    if (!animate || reduceMotion(context)) return _line(1);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, t, _) => _line(t),
    );
  }

  Widget _line(double t) {
    return Container(
      width: math.max(0.001, width * t),
      height: thickness,
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(thickness),
        gradient: LinearGradient(
          colors: [
            DnkColors.gold.withValues(alpha: 0),
            DnkColors.gold.withValues(alpha: 0.55 * t),
            DnkColors.goldBright.withValues(alpha: 0.95 * t),
            DnkColors.gold.withValues(alpha: 0.55 * t),
            DnkColors.gold.withValues(alpha: 0),
          ],
        ),
        boxShadow: t > 0.55
            ? [
                BoxShadow(
                  color: DnkColors.gold.withValues(alpha: 0.22 * t),
                  blurRadius: 7,
                  spreadRadius: 0.4,
                ),
              ]
            : null,
      ),
    );
  }
}

/// Cheap scroll parallax: translates [child] against the nearest scroll view.
///
/// The child is painted through a cached `Transform`, so a cover photo drifts
/// while scrolling without rebuilding anything. Callers should overscan the
/// child slightly (e.g. `Transform.scale(1.12)`) so no edge gap appears.
class ScrollParallax extends StatefulWidget {
  const ScrollParallax({
    super.key,
    required this.child,
    this.factor = 0.28,
    this.maxOffset = 26,
    this.animate = true,
  });

  final Widget child;

  /// Pixels of translation per pixel of scroll.
  final double factor;

  /// Upper bound of the translation, in logical pixels.
  final double maxOffset;

  final bool animate;

  @override
  State<ScrollParallax> createState() => _ScrollParallaxState();
}

class _ScrollParallaxState extends State<ScrollParallax> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = Scrollable.maybeOf(context)?.position;
    if (!identical(next, _position)) _position = next;
  }

  @override
  Widget build(BuildContext context) {
    final position = _position;
    if (!widget.animate || position == null || reduceMotion(context)) {
      return widget.child;
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: position,
        child: widget.child,
        builder: (_, child) {
          final pixels = position.pixels;
          final shift = (pixels * widget.factor).clamp(-4.0, widget.maxOffset);
          return Transform.translate(offset: Offset(0, shift), child: child);
        },
      ),
    );
  }
}

/// A continuous, gentle pulse — for the `∞` balance, a live halo or a featured
/// badge. Transform-only, so it stays cheap; frozen when reduce-motion is on.
class PulseScale extends StatefulWidget {
  const PulseScale({
    super.key,
    required this.child,
    this.minScale = 0.955,
    this.maxScale = 1.045,
    this.duration = const Duration(milliseconds: 1500),
    this.animate = true,
  });

  final Widget child;
  final double minScale;
  final double maxScale;
  final Duration duration;
  final bool animate;

  @override
  State<PulseScale> createState() => _PulseScaleState();
}

class _PulseScaleState extends State<PulseScale> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: widget.minScale,
    end: widget.maxScale,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (!widget.animate || reduceMotion(context)) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return widget.child;
    return AnimatedBuilder(
      animation: _scale,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _scale.value, child: child),
    );
  }
}



