import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/theme/app_colors.dart';

/// Rising heart particles for the live room (60 fps, hard-capped).
///
/// The layer listens to a cheap [ValueListenable] counter rather than the room
/// controller, and it paints through a [Ticker]-driven [CustomPainter] so no
/// widget subtree rebuilds per frame. When there is nothing to draw the ticker
/// stops — idle rooms cost zero.
class HeartsLayer extends StatefulWidget {
  const HeartsLayer({
    super.key,
    required this.pulses,
    this.maxParticles = 44,
    this.size = const Size(190, 420),
  });

  /// Incremented once per heart burst (local tap or remote fan).
  final ValueListenable<int> pulses;

  /// Hard cap — the performance guard for cheap devices.
  final int maxParticles;

  final Size size;

  @override
  State<HeartsLayer> createState() => _HeartsLayerState();
}

class _HeartsLayerState extends State<HeartsLayer> with SingleTickerProviderStateMixin {
  final List<_HeartParticle> _particles = <_HeartParticle>[];
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  final math.Random _random = math.Random();
  late final Ticker _ticker = createTicker(_onTick);
  Duration _last = Duration.zero;
  int _lastPulse = 0;

  @override
  void initState() {
    super.initState();
    _lastPulse = widget.pulses.value;
    widget.pulses.addListener(_onPulse);
  }

  @override
  void dispose() {
    widget.pulses.removeListener(_onPulse);
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onPulse() {
    final delta = widget.pulses.value - _lastPulse;
    _lastPulse = widget.pulses.value;
    if (delta <= 0) return;
    // A burst of many hearts still spawns at most a few particles.
    final spawn = delta.clamp(1, 4);
    for (var i = 0; i < spawn; i++) {
      _spawn();
    }
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _spawn() {
    if (_particles.length >= widget.maxParticles) {
      _particles.removeAt(0);
    }
    final colors = const [DnkColors.heart, DnkColors.lotus, DnkColors.goldBright, DnkColors.gold];
    _particles.add(
      _HeartParticle(
        x: widget.size.width * (0.35 + _random.nextDouble() * 0.55),
        y: widget.size.height + 10,
        size: 12 + _random.nextDouble() * 14,
        speed: 90 + _random.nextDouble() * 70,
        drift: (_random.nextDouble() - 0.5) * 46,
        wobble: _random.nextDouble() * math.pi * 2,
        rotation: (_random.nextDouble() - 0.5) * 0.5,
        spin: (_random.nextDouble() - 0.5) * 1.6,
        lifeMs: 1500 + _random.nextDouble() * 900,
        color: colors[_random.nextInt(colors.length)],
      ),
    );
  }

  void _onTick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 0.016
        : ((elapsed - _last).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _last = elapsed;
    for (final particle in _particles) {
      particle.ageMs += dt * 1000;
      particle.y -= particle.speed * dt;
      particle.x += math.sin(particle.wobble + particle.ageMs / 260) * particle.drift * dt;
      particle.rotation += particle.spin * dt;
    }
    _particles.removeWhere((p) => p.ageMs >= p.lifeMs);
    _repaint.value++;
    if (_particles.isEmpty) {
      _ticker.stop();
      _last = Duration.zero;
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.size.width,
          height: widget.size.height,
          child: CustomPaint(
            painter: _HeartsPainter(particles: _particles, repaint: _repaint),
          ),
        ),
      ),
    );
  }
}

class _HeartParticle {
  _HeartParticle({
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.drift,
    required this.wobble,
    required this.rotation,
    required this.spin,
    required this.lifeMs,
    required this.color,
  });

  double x;
  double y;
  double size;
  double speed;
  double drift;
  double wobble;
  double rotation;
  double spin;
  double lifeMs;
  double ageMs = 0;
  final Color color;

  double get progress => (ageMs / lifeMs).clamp(0.0, 1.0);
}

class _HeartsPainter extends CustomPainter {
  _HeartsPainter({required this.particles, required ValueNotifier<int> repaint}) : super(repaint: repaint);

  final List<_HeartParticle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    for (final particle in particles) {
      final progress = particle.progress;
      // Fade in quickly, fade out over the last third of the life.
      final opacity = progress < 0.12
          ? progress / 0.12
          : progress > 0.68
              ? (1 - progress) / 0.32
              : 1.0;
      final scale = 0.75 + 0.35 * math.sin(progress * math.pi);
      canvas.save();
      canvas.translate(particle.x, particle.y);
      canvas.rotate(particle.rotation);
      canvas.scale(scale);
      canvas.drawPath(
        _heartPath(particle.size),
        Paint()
          ..color = particle.color.withValues(alpha: opacity.clamp(0.0, 1.0) * 0.92)
          ..style = PaintingStyle.fill,
      );
      canvas.restore();
    }
  }

  Path _heartPath(double s) {
    final path = Path();
    final w = s;
    final h = s;
    path.moveTo(0, h * 0.32);
    path.cubicTo(-w * 0.55, -h * 0.28, -w * 0.98, h * 0.22, 0, h * 0.95);
    path.cubicTo(w * 0.98, h * 0.22, w * 0.55, -h * 0.28, 0, h * 0.32);
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _HeartsPainter oldDelegate) => false;
}
