/// GiftFlyingTrajectory + SeatAuraRipple.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'auto_alpha_icon.dart';
import 'gift_config.dart';
import 'vfx/flower_petal_flight.dart';

const int kGiftFlightMs = 900;
const int kSeatAuraMs = 1500;

/// Point on a quadratic Bezier.
Offset quadraticBezier(Offset p0, Offset p1, Offset p2, double t) {
  final u = 1 - t;
  return p0 * (u * u) + p1 * (2 * u * t) + p2 * (t * t);
}

/// Control point: midpoint raised by an arc proportional to the distance.
Offset flightControlPoint(Offset from, Offset to) {
  final mid = (from + to) / 2;
  final lift = math.min(180.0, (to - from).distance * 0.45 + 40);
  return Offset(mid.dx, mid.dy - lift);
}

/// Expanding aura rings at a seat. [progress] 0..1.
class SeatAuraRipple extends StatelessWidget {
  const SeatAuraRipple({super.key, required this.center, required this.progress, this.color = const Color(0xFFFFD27A)});

  final Offset center;
  final Animation<double> progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RipplePainter(center, progress, color),
        ),
      ),
    );
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter(this.center, this.t, this.color) : super(repaint: t);
  final Offset center;
  final Animation<double> t;
  final Color color;
  final Paint _ringPaint = Paint()..style = PaintingStyle.stroke;
  final Paint _glowPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !size.isFinite || !center.isFinite || !t.value.isFinite) {
      return;
    }
    final v = t.value.clamp(0.0, 1.0);
    for (var i = 0; i < 3; i++) {
      final p = ((v - i * 0.18) / 0.64).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final r = 14 + 58 * Curves.easeOut.transform(p);
      _ringPaint
        ..strokeWidth = 3.2 * (1 - p) + 0.6
        ..color = color.withValues(alpha: 0.75 * (1 - p));
      canvas.drawCircle(center, r, _ringPaint);
    }
    // Zero-allocation soft aura glow (avoids per-frame RadialGradient shader
    // compilation/allocation during rapid Web/mobile gift combos).
    final glowAlpha = (1 - v).clamp(0.0, 1.0);
    if (glowAlpha > 0.01) {
      _glowPaint.color = color.withValues(alpha: 0.14 * glowAlpha);
      canvas.drawCircle(center, 52, _glowPaint);
      _glowPaint.color = color.withValues(alpha: 0.22 * glowAlpha);
      canvas.drawCircle(center, 28, _glowPaint);
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) =>
      old.center != center || old.color != color;
}

/// Mini gift icon (or petals for the flower) flying `from` → `to` on a
/// quadratic Bezier, then a 1.5 s [SeatAuraRipple]. [onDone] fires at the end.
class GiftFlyingTrajectory extends StatefulWidget {
  const GiftFlyingTrajectory({
    super.key,
    required this.giftId,
    required this.from,
    required this.to,
    this.onDone,
  });

  final String giftId;
  final Offset from;
  final Offset to;
  final VoidCallback? onDone;

  @override
  State<GiftFlyingTrajectory> createState() => _GiftFlyingTrajectoryState();
}

class _GiftFlyingTrajectoryState extends State<GiftFlyingTrajectory>
    with SingleTickerProviderStateMixin {
  static const int _total = kGiftFlightMs + kSeatAuraMs;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _total),
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone?.call();
    });
  late final CurvedAnimation _flight = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, kGiftFlightMs / _total, curve: Curves.easeInOutCubic),
  );
  late final CurvedAnimation _flightLinear = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, kGiftFlightMs / _total),
  );
  late final CurvedAnimation _ripple = CurvedAnimation(
    parent: _c,
    curve: const Interval(kGiftFlightMs / _total, 1),
  );

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void dispose() {
    _flight.dispose();
    _flightLinear.dispose();
    _ripple.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.from.isFinite || !widget.to.isFinite) {
      return const SizedBox.shrink();
    }
    final ctrl = flightControlPoint(widget.from, widget.to);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.giftId == kGiftFlower)
            buildFlowerPetalFlight(from: widget.from, to: widget.to, progress: _flightLinear)
          else
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _flight,
                  child: AutoAlphaIcon(giftId: widget.giftId, size: 46),
                  builder: (_, iconChild) {
                    if (_c.value >= kGiftFlightMs / _total) return const SizedBox.shrink();
                    final t = _flight.value;
                    final p = quadraticBezier(widget.from, ctrl, widget.to, t);
                    final scale = 1.0 - 0.4 * t;
                    final alpha = (1 - math.max(0, t - 0.85) / 0.15).clamp(0.0, 1.0);
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Transform.translate(
                        offset: Offset(p.dx - 23, p.dy - 23),
                        child: Transform.scale(
                          scale: scale,
                          child: alpha >= 0.99
                              ? iconChild!
                              : Opacity(opacity: alpha, child: iconChild),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          AnimatedBuilder(
            animation: _ripple,
            child: SeatAuraRipple(center: widget.to, progress: _ripple),
            builder: (_, rippleChild) =>
                _c.value < kGiftFlightMs / _total ? const SizedBox.shrink() : rippleChild!,
          ),
        ],
      ),
    );
  }
}
