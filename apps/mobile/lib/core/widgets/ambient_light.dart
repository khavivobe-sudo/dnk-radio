import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../theme/day_phase.dart';

/// A full-screen, non-interactive wash of the current time-of-day light.
///
/// Two huge soft gradients (warm haze from above, moon wash from below) drift
/// almost imperceptibly — 46 s per breath — so every screen feels lit rather
/// than filled. Placed above the navigator it unifies screens that still hard-
/// code their ink colour.
///
/// Cost: one `CustomPaint` in its own [RepaintBoundary]; the two shaders are
/// cached per size, so a frame is two `drawRect`s and a translate.
///
/// This layer sits above the whole navigator for the entire app lifetime, so its
/// cost is paid on every screen: two full-screen gradient fills, per frame, at
/// vsync. Nothing in it moves more than 26 px over 46 s, so it repaints at
/// [kFps] instead — a 4× cut on a 120 Hz panel for motion the eye cannot tell
/// apart.
class AmbientLight extends StatefulWidget {
  const AmbientLight({super.key, this.intensity = 1.0, this.animate = true});

  /// 0..1 — global dimmer for the whole wash.
  final double intensity;

  final bool animate;

  static const int kFps = 24;

  @override
  State<AmbientLight> createState() => _AmbientLightState();
}

class _AmbientLightState extends State<AmbientLight> with SingleTickerProviderStateMixin {
  static const Duration _period = Duration(seconds: 46);
  static const Duration _frameGap = Duration(microseconds: 1000000 ~/ AmbientLight.kFps);

  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);

  /// 0 → 1 → 0 over [_period] (a breath), recomputed from the ticker's clock so
  /// a dropped frame never changes the speed.
  Duration _lastPaintAt = Duration.zero;

  bool get _shouldAnimate =>
      widget.animate && !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    if (_lastPaintAt > Duration.zero && elapsed - _lastPaintAt < _frameGap) return;
    _lastPaintAt = elapsed;
    final cycle = elapsed.inMicroseconds % (_period.inMicroseconds * 2);
    final p = cycle / _period.inMicroseconds;
    _progress.value = p <= 1.0 ? p : 2.0 - p;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shouldAnimate) {
      if (!_ticker.isActive) _ticker.start();
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final animate = _shouldAnimate;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AmbientLightPainter(
            progress: _progress,
            palette: palette,
            intensity: widget.intensity,
            animate: animate,
          ),
        ),
      ),
    );
  }
}

class _AmbientLightPainter extends CustomPainter {
  _AmbientLightPainter({
    required this.progress,
    required this.palette,
    required this.intensity,
    required this.animate,
  }) : super(repaint: animate ? progress : null);

  final ValueListenable<double> progress;
  final DayPalette palette;
  final double intensity;
  final bool animate;

  Size _cachedSize = Size.zero;
  Shader? _warm;
  Shader? _cool;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (size != _cachedSize) {
      _cachedSize = size;
      final rect = Offset.zero & size;
      _warm = RadialGradient(
        center: const Alignment(-0.72, -0.92),
        radius: 1.25,
        colors: [
          palette.haze.withValues(alpha: 0.11 * intensity),
          palette.haze.withValues(alpha: 0.035 * intensity),
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
      _cool = RadialGradient(
        center: const Alignment(0.88, 0.92),
        radius: 0.95,
        colors: [
          palette.moon.withValues(alpha: 0.075 * intensity),
          Colors.transparent,
        ],
        stops: const [0.0, 1.0],
      ).createShader(rect);
    }
    final warm = _warm;
    final cool = _cool;
    if (warm == null || cool == null) return;

    final rect = Offset.zero & size;
    final p = animate ? progress.value : 0.0;
    final drift = math.sin(p * math.pi * 2.0);

    canvas.save();
    canvas.translate(drift * 26.0, drift * 14.0 - 6.0);
    canvas.drawRect(rect, Paint()..shader = warm);
    canvas.restore();

    canvas.save();
    canvas.translate(-drift * 20.0, -drift * 10.0);
    canvas.drawRect(rect, Paint()..shader = cool);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AmbientLightPainter old) =>
      old.palette != palette || old.intensity != intensity || old.animate != animate;
}
