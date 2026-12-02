import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_services.dart' show Haptics;
import '../theme/app_colors.dart';
import 'brand.dart';

/// A short, tasteful gold spark burst used to celebrate a successful action
/// (login, follow, saved password…).
///
/// Inserted into the root [Overlay], so it keeps playing across an immediate
/// route change — e.g. right after login it sparkles on top of the lobby.
abstract final class SuccessBurst {
  static const Duration _life = Duration(milliseconds: 1050);

  /// Fire-and-forget: never throws, never blocks navigation.
  static void show(
    BuildContext context, {
    String? message,
    IconData icon = Icons.auto_awesome_rounded,
    Color? color,
  }) {
    try {
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      if (overlay == null) return;
      final entry = OverlayEntry(
        builder: (_) => _BurstOverlay(message: message, icon: icon, color: color),
      );
      overlay.insert(entry);
      Future<void>.delayed(_life, () {
        if (entry.mounted) entry.remove();
      });
    } catch (_) {
      // Celebration is never worth an exception.
    }
  }
}

class _BurstOverlay extends StatefulWidget {
  const _BurstOverlay({this.message, required this.icon, this.color});

  final String? message;
  final IconData icon;
  final Color? color;

  @override
  State<_BurstOverlay> createState() => _BurstOverlayState();
}

class _BurstOverlayState extends State<_BurstOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  late final Animation<double> _grow = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.0, 0.35, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.0, 0.18, curve: Curves.easeOut),
    reverseCurve: Curves.easeIn,
  );

  @override
  void initState() {
    super.initState();
    Haptics.impact();
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final color = widget.color ?? DnkColors.goldBright;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BurstPainter(
            progress: _c,
            color: color,
            reduced: reduced,
          ),
          child: widget.message == null ? null : _message(color),
        ),
      ),
    );
  }

  Widget _message(Color color) {
    return Center(
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.86, end: 1.0).animate(_grow),
        child: FadeTransition(
          opacity: _fade,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 20, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DnkRadius.pill),
              color: DnkColors.surface3.withValues(alpha: 0.92),
              border: Border.all(color: color.withValues(alpha: 0.45)),
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 24),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 17, color: color),
                const SizedBox(width: 8),
                Text(
                  widget.message!,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textPrimary,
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

class _BurstPainter extends CustomPainter {
  _BurstPainter({required this.progress, required this.color, required this.reduced})
      : super(repaint: reduced ? null : progress);

  final Animation<double> progress;
  final Color color;
  final bool reduced;

  static final List<_Spark> _sparks = () {
    final random = math.Random(7);
    return List<_Spark>.generate(22, (i) {
      final angle = (i / 22) * math.pi * 2 + random.nextDouble() * 0.25;
      return _Spark(
        angle: angle,
        distance: 34 + random.nextDouble() * 64,
        size: 1.2 + random.nextDouble() * 2.2,
        phase: random.nextDouble(),
        ring: i % 5 == 0,
      );
    }, growable: false);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final t = reduced ? 1.0 : progress.value;
    if (t <= 0.0 || t >= 1.0) return;

    final eased = Curves.easeOutCubic.transform(t);
    final fade = (1.0 - t).clamp(0.0, 1.0);

    // expanding hairline ring
    canvas.drawCircle(
      center,
      18 + eased * 74,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * fade
        ..color = color.withValues(alpha: 0.45 * fade),
    );

    final paint = Paint()..style = PaintingStyle.fill;
    for (final spark in _sparks) {
      final delay = spark.phase * 0.18;
      final p = ((t - delay) / (1.0 - delay)).clamp(0.0, 1.0);
      if (p <= 0) continue;
      final e = Curves.easeOutCubic.transform(p);
      final dist = spark.distance * e;
      final pos = center + Offset(math.cos(spark.angle) * dist, math.sin(spark.angle) * dist);
      final alpha = (1.0 - p) * fade;
      if (spark.ring) {
        canvas.drawCircle(
          pos,
          spark.size + 1.2,
          paint
            ..color = color.withValues(alpha: alpha * 0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8,
        );
        paint.style = PaintingStyle.fill;
      } else {
        canvas.drawCircle(pos, spark.size * (1.0 - 0.4 * p), paint..color = color.withValues(alpha: alpha));
      }
    }

    // central flash
    if (t < 0.28) {
      final f = 1.0 - t / 0.28;
      canvas.drawCircle(
        center,
        10 + 26 * f,
        Paint()
          ..color = color.withValues(alpha: 0.30 * f)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) => old.color != color || old.reduced != reduced;
}

class _Spark {
  const _Spark({
    required this.angle,
    required this.distance,
    required this.size,
    required this.phase,
    required this.ring,
  });

  final double angle;
  final double distance;
  final double size;
  final double phase;
  final bool ring;
}

/// A very gentle breathing scale for primary actions — “the app is alive”
/// rather than a flashing button. Frozen when reduce-motion is enabled.
class BreathingCta extends StatefulWidget {
  const BreathingCta({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 1.012,
    this.duration = const Duration(milliseconds: 2600),
  });

  final Widget child;
  final bool enabled;
  final double scale;
  final Duration duration;

  @override
  State<BreathingCta> createState() => _BreathingCtaState();
}

class _BreathingCtaState extends State<BreathingCta> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _scale = Tween<double>(begin: 1.0, end: widget.scale).animate(
    CurvedAnimation(parent: _c, curve: Curves.easeInOut),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!widget.enabled || reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant BreathingCta oldWidget) {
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
    if (!widget.enabled) return widget.child;
    return AnimatedBuilder(
      animation: _scale,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _scale.value, child: child),
    );
  }
}

/// A gold hairline that draws itself in on first appearance (headers, cards).
class GoldHairlineDrawIn extends StatelessWidget {
  const GoldHairlineDrawIn({
    super.key,
    this.width = 64,
    this.thickness = 1.2,
    this.duration = const Duration(milliseconds: 760),
    this.margin = EdgeInsets.zero,
  });

  final double width;
  final double thickness;
  final Duration duration;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) return _line(1.0);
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
        boxShadow: t > 0.6
            ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.20 * t), blurRadius: 7)]
            : null,
      ),
    );
  }
}

/// The living brand mark used on celebratory moments (login success, empty
/// state) — an arch that breathes a slow halo.
class BreathingArchMark extends StatefulWidget {
  const BreathingArchMark({super.key, this.size = 64, this.duration = const Duration(seconds: 5)});

  final double size;
  final Duration duration;

  @override
  State<BreathingArchMark> createState() => _BreathingArchMarkState();
}

class _BreathingArchMarkState extends State<BreathingArchMark> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) {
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
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Transform.scale(scale: 1.0 + 0.035 * _c.value, child: child),
      child: ArchLogo(size: widget.size, lightIntensity: 1.08),
    );
  }
}
