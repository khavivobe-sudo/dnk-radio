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

  @override
  void didUpdateWidget(covariant GoldShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _sync(reduceMotion(context));
    }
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

  @override
  void didUpdateWidget(covariant PulsingLiveDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _sync();
    }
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
    final glow = s * 2.4;
    final staticMode = !widget.animate || reduceMotion(context);
    return RepaintBoundary(
      child: SizedBox(
        width: glow,
        height: glow,
        child: CustomPaint(
          painter: _LiveDotPainter(
            progress: staticMode ? null : _c,
            dotSize: s,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _LiveDotPainter extends CustomPainter {
  _LiveDotPainter({
    required this.progress,
    required this.dotSize,
    required this.color,
  }) : super(repaint: progress);

  final Animation<double>? progress;
  final double dotSize;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress?.value ?? 1.0;
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final haloR = size.shortestSide * 0.5;
    canvas.drawCircle(
      c,
      haloR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.24 + 0.30 * t),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: haloR)),
    );
    final coreR = dotSize * 0.5 * (0.92 + 0.08 * t);
    canvas.drawCircle(c, coreR, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _LiveDotPainter old) =>
      old.dotSize != dotSize || old.color != color || old.progress != progress;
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
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, (1 - _t.value) * widget.offset),
          child: child,
        ),
        child: widget.child,
      ),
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

  @override
  void didUpdateWidget(covariant PulseScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _sync();
    }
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
    return RepaintBoundary(
      child: ScaleTransition(
        scale: _scale,
        child: widget.child,
      ),
    );
  }
}

/// Zero-blur imperial celestial halo framing VIP 7..VIP 10 avatars across
/// profiles and headers. VIP 10 receives a rotating imperial champagne-gold &
/// rose-crimson dual halo with 4 orbiting 4-point starlets isolated inside its
/// own `RepaintBoundary` so the child avatar bitmap is NEVER repainted per frame.
class VipSupremeAura extends StatefulWidget {
  const VipSupremeAura({
    super.key,
    required this.vipTier,
    required this.size,
    required this.child,
    this.animate = true,
  });

  final int vipTier;
  final double size;
  final Widget child;
  final bool animate;

  @override
  State<VipSupremeAura> createState() => _VipSupremeAuraState();
}

class _VipSupremeAuraState extends State<VipSupremeAura>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  bool get _hasAura => widget.vipTier >= 7;

  @override
  void initState() {
    super.initState();
    if (_hasAura && widget.animate) _c.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant VipSupremeAura oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vipTier != widget.vipTier || oldWidget.animate != widget.animate) {
      _sync();
    }
  }

  void _sync() {
    final shouldRun = _hasAura && widget.animate && !reduceMotion(context);
    if (!shouldRun) {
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
    if (!_hasAura) return widget.child;
    final isSupreme = widget.vipTier >= 10;
    final haloPad = isSupreme ? 10.0 : 6.0;
    final total = widget.size + haloPad * 2;
    final activeClock = widget.animate && !reduceMotion(context) ? _c : null;
    return SizedBox(
      width: total,
      height: total,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _VipSupremeAuraPainter(
                    clock: activeClock,
                    isSupreme: isSupreme,
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _VipSupremeAuraPainter extends CustomPainter {
  _VipSupremeAuraPainter({
    required this.clock,
    required this.isSupreme,
  }) : super(repaint: clock);

  final Animation<double>? clock;
  final bool isSupreme;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock?.value ?? 0.22;
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final outerR = size.shortestSide * 0.5;
    final ringR = outerR - (isSupreme ? 4.2 : 2.6);
    final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2.0);

    // 1. Soft zero-blur radial ambient glow behind the ring
    canvas.drawCircle(
      c,
      outerR + 2.0,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: isSupreme
              ? [
                  const Color(0x00FFD868),
                  const Color(0xFFFFCA46).withValues(alpha: 0.22 + 0.14 * breath),
                  const Color(0xFFFF689C).withValues(alpha: 0.12 + 0.08 * breath),
                  Colors.transparent,
                ]
              : [
                  Colors.transparent,
                  DnkColors.goldBright.withValues(alpha: 0.18 + 0.08 * breath),
                  Colors.transparent,
                ],
          stops: isSupreme ? const [0.56, 0.78, 0.90, 1.0] : const [0.64, 0.85, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: outerR + 2.0)),
    );

    // 2. Rotating luminous multi-stop sweep halo ring
    canvas.drawCircle(
      c,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSupreme ? 2.4 : 1.7
        ..shader = SweepGradient(
          transform: GradientRotation(t * math.pi * 2.0),
          colors: isSupreme
              ? const [
                  Color(0xFFFFF8D6),
                  Color(0xFFFFC842),
                  Color(0xFFFF6698),
                  Color(0xFFFFF2B6),
                  Color(0xFFD68D24),
                  Color(0xFFFFF8D6),
                ]
              : const [
                  Color(0xFFFFF2C4),
                  Color(0xFFE5B552),
                  Color(0xFFB57F2A),
                  Color(0xFFFFF2C4),
                ],
        ).createShader(Rect.fromCircle(center: c, radius: ringR)),
    );

    if (!isSupreme) return;

    // 3. Delicate counter-rotating outer filigree hairline
    canvas.drawCircle(
      c,
      ringR + 3.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..shader = SweepGradient(
          transform: GradientRotation(-t * math.pi * 2.0),
          colors: const [
            Color(0x00FFE89C),
            Color(0xAAFFF5CE),
            Color(0x00FFE89C),
            Color(0x88FF8EB4),
            Color(0x00FFE89C),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: ringR + 3.0)),
    );

    // 4. Four orbiting celestial 4-point starlets gliding smoothly around the rim
    final starP = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 4; i++) {
      final a = t * math.pi * 2.0 + i * (math.pi * 0.5);
      final pt = Offset(c.dx + math.cos(a) * (ringR + 1.2), c.dy + math.sin(a) * (ringR + 1.2));
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * math.pi * 4.0 + i * 1.7));
      final sr = (2.6 + 1.4 * tw);
      starP.color = (i.isEven ? const Color(0xFFFFF6CE) : const Color(0xFFFFB2D0))
          .withValues(alpha: 0.92 * tw);
      final path = Path()
        ..moveTo(pt.dx, pt.dy - sr)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx + sr, pt.dy)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx, pt.dy + sr)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx - sr, pt.dy)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx, pt.dy - sr)
        ..close();
      canvas.drawPath(path, starP);
    }
  }

  @override
  bool shouldRepaint(covariant _VipSupremeAuraPainter old) =>
      old.isSupreme != isSupreme || old.clock != clock;
}



