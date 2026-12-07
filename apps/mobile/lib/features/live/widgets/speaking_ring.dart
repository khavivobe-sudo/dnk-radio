import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'mic_level_bar.dart';

/// The animated antique-gold ring that wraps a speaker's avatar.
///
/// It breathes slowly while the person is connected and pulses harder while
/// they are speaking (mic live), which gives the room its “someone is talking”
/// energy without needing a real audio-level meter.
///
/// v3.10.0: an inner [SpeakingWaveform] arcs under the avatar while the person
/// speaks, so the state is readable at a glance instead of relying on a subtle
/// ring pulse alone.
class SpeakingRing extends StatefulWidget {
  const SpeakingRing({
    super.key,
    required this.child,
    this.speaking = false,
    this.connected = true,
    this.dimension = 96,
    this.strokeWidth = 2.4,
    this.glow = true,
    this.showWaveform = true,
    this.level = 0,
  });

  final Widget child;
  final bool speaking;
  final bool connected;
  final double dimension;
  final double strokeWidth;
  final bool glow;

  /// Draws the live waveform badge under the avatar while speaking.
  final bool showWaveform;

  /// Real smoothed audio level, 0..1 (from `AudioLevelMonitor.peerLevels`).
  ///
  /// When > 0 the ring intensity and the waveform height follow it, so a loud
  /// speaker looks louder than a quiet one. When it is 0 (no monitor wired up,
  /// or the platform cannot report per-peer levels) the widget falls back to the
  /// original binary [speaking] behaviour — that is why this parameter is
  /// additive and defaults to 0 rather than being required.
  final double level;

  /// Glow strength for a given level.
  ///
  /// Silent (below the VAD threshold used elsewhere in the live UI) means
  /// **no glow at all**, not a dim one — otherwise every occupied seat
  /// glows and the ring stops telling you who is speaking. Above the
  /// threshold it ramps linearly to 0.80 at full scale.
  static double glowOpacityFor(double level) {
    if (!level.isFinite) return 0;
    final clamped = level.clamp(0.0, 1.0);
    if (clamped < MicLevelBar.hideBelow) return 0;
    return clamped * 0.80;
  }

  @override
  State<SpeakingRing> createState() => _SpeakingRingState();
}

class _SpeakingRingState extends State<SpeakingRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.speaking ? 900 : 1900),
  );

  void _syncTicker() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldRun = widget.connected && !reduceMotion;
    if (!shouldRun) {
      if (_c.isAnimating) _c.stop();
      return;
    }
    if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant SpeakingRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.speaking != oldWidget.speaking) {
      _c.duration = Duration(milliseconds: widget.speaking ? 900 : 1900);
      if (_c.isAnimating) _c.repeat();
    }
    if (widget.connected != oldWidget.connected) {
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.dimension;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // Effective "is this person talking": an explicit level wins when the
    // monitor supplies one, otherwise the boolean the server sent is used.
    final level = widget.level.isFinite ? widget.level.clamp(0.0, 1.0) : 0.0;
    final active = level > 0.02 ? true : widget.speaking;
    // Glow is EXACTLY ZERO while silent and ramps to 0.80 at full scale.
    // Gating on the VAD threshold first (rather than a 0.25 idle floor) is
    // what keeps the ring meaning "this person is talking": with a floor,
    // every seated person glows and the signal is lost.
    // floor would make every seated person look like they are talking,
    // which destroys the only information this ring carries.
    final ringOpacity = SpeakingRing.glowOpacityFor(level);
    // A loud voice physically swells the ring a little (max 6 %), which reads as
    // energy without the avatar appearing to jump around.
    final ringScale = 1.0 + level * 0.06;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              final phase = math.sin(_c.value * math.pi * 2);
              final energy = active ? 1.0 : 0.42;
              final pulse = ((phase + 1) / 2) * energy;
              return Transform.scale(
                scale: ringScale,
                // Isolates the per-frame ring repaint from the rest of the room
                // (chat, controls, avatars) that shares this stack.
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _RingPainter(
                      progress: _c.value,
                      pulse: pulse,
                      speaking: active,
                      connected: widget.connected,
                      strokeWidth: widget.strokeWidth,
                      glow: widget.glow,
                      levelOpacity: ringOpacity,
                    ),
                    child: child,
                  ),
                ),
              );
            },
            child: SizedBox(
              width: size,
              height: size,
              child: Center(child: widget.child),
            ),
          ),
          // v3.11: the badge shows the REAL level when one is available.
          // Positioned outside the ring's tight circle so it never covers the
          // face; held back when the ring is too small to fit it legibly.
          if (widget.showWaveform && active && size >= 64)
            Positioned(
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: DnkColors.ink.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(
                    color: DnkColors.goldBright.withValues(alpha: 0.42),
                  ),
                ),
                child: _LevelWaveform(
                  level: level,
                  active: active,
                  connected: widget.connected,
                  reduceMotion: reduceMotion,
                  progress: _c.value,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Five-bar equaliser whose heights follow the real audio level.
///
/// Heights use a fixed asymmetric contour rather than a sine, so the bars look
/// like a level meter instead of a decorative animation. Two incommensurate
/// frequencies drive the wobble, so two people talking equally loudly do not
/// look identical.
class _LevelWaveform extends StatelessWidget {
  const _LevelWaveform({
    required this.level,
    required this.active,
    required this.connected,
    required this.reduceMotion,
    required this.progress,
  });

  final double level;
  final bool active;
  final bool connected;
  final bool reduceMotion;
  final double progress;

  /// Asymmetric bar shape: taller in the middle, like a real meter.
  static const List<double> _offsets = <double>[0.45, 0.85, 1.0, 0.75, 0.5];

  @override
  Widget build(BuildContext context) {
    const height = 11.0;
    final bars = <Widget>[];
    for (var i = 0; i < _offsets.length; i++) {
      final wobble = reduceMotion
          ? 1.0
          : 0.88 +
              0.12 * math.sin(progress * math.pi * 2 * (i.isEven ? 1.0 : 0.63) + i);
      final fraction = level > 0
          ? (level * _offsets[i] * wobble).clamp(0.10, 1.0)
          : (active ? _offsets[i] * wobble : 0.16);
      bars.add(
        Container(
          width: 2.2,
          height: height * fraction,
          margin: const EdgeInsets.symmetric(horizontal: 0.9),
          decoration: BoxDecoration(
            color: connected
                ? DnkColors.goldBright.withValues(alpha: 0.55 + level * 0.45)
                : DnkColors.border,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: bars,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.pulse,
    required this.speaking,
    required this.connected,
    required this.strokeWidth,
    required this.glow,
    this.levelOpacity = 0.25,
  });

  final double progress;
  final double pulse;
  final bool speaking;
  final bool connected;
  final double strokeWidth;
  final bool glow;

  /// 0.25 (idle) .. 0.80 (full scale): ring glow follows the real level, so
  /// a loud speaker visibly lights the seat up.
  final double levelOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - strokeWidth - 3;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final colors = speaking
        ? const [DnkColors.goldGlow, DnkColors.gold, DnkColors.copper]
        : connected
            ? const [DnkColors.goldBright, DnkColors.gold, DnkColors.goldDeep]
            : const [DnkColors.border, DnkColors.border, DnkColors.border];

    // Layered soft strokes deliver an equivalent halo glow without a per-frame
    // Gaussian blur pass (`MaskFilter.blur`), eliminating GPU frame drops when
    // multiple guests speak simultaneously on mid-range devices.
    final glowAlpha = levelOpacity * (0.30 + pulse * 0.55);
    if (glow && glowAlpha > 0.004) {
      final glowColor = speaking ? DnkColors.gold : DnkColors.goldDeep;
      canvas.drawCircle(
        center,
        radius + 3.0,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 3.6
          ..color = glowColor.withValues(alpha: (glowAlpha * 0.24).clamp(0.0, 1.0)),
      );
      canvas.drawCircle(
        center,
        radius + 2.0,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 2.1
          ..color = glowColor.withValues(alpha: (glowAlpha * 0.48).clamp(0.0, 1.0)),
      );
    }

    // Main ring (softly rotating gradient).
    final shader = SweepGradient(
      startAngle: progress * math.pi * 2,
      endAngle: progress * math.pi * 2 + math.pi * 2,
      colors: [...colors, colors.first],
    ).createShader(rect);
    canvas.drawCircle(
      center,
      radius + pulse * 1.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * (1 + pulse * 0.35)
        ..shader = shader,
    );

    // Inner hairline keeps the avatar crisp on busy covers.
    canvas.drawCircle(
      center,
      radius - 3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = DnkColors.goldBright.withValues(alpha: 0.18),
    );

    // Speaking sparkles around the ring.
    if (speaking) {
      for (var i = 0; i < 3; i++) {
        final angle = progress * math.pi * 2 + i * (math.pi * 2 / 3);
        final offset = Offset(
          center.dx + math.cos(angle) * (radius + 6),
          center.dy + math.sin(angle) * (radius + 6),
        );
        canvas.drawCircle(
          offset,
          1.5,
          Paint()..color = DnkColors.goldGlow.withValues(alpha: 0.35 + pulse * 0.45),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress ||
      old.pulse != pulse ||
      old.speaking != speaking ||
      old.levelOpacity != levelOpacity ||
      old.connected != connected;
}

/// A tiny three-bar “equaliser” that animates while audio is flowing.
class MiniEqualizer extends StatefulWidget {
  const MiniEqualizer({
    super.key,
    this.playing = true,
    this.color = DnkColors.gold,
    this.barWidth = 2.4,
    this.height = 14,
  });

  final bool playing;
  final Color color;
  final double barWidth;
  final double height;

  @override
  State<MiniEqualizer> createState() => _MiniEqualizerState();
}

class _MiniEqualizerState extends State<MiniEqualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void didUpdateWidget(covariant MiniEqualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.barWidth * 3 + 4,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.value;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List<Widget>.generate(3, (i) {
              final phase = t * math.pi * 2 + i * 1.3;
              final level = widget.playing ? (0.35 + 0.65 * ((math.sin(phase) + 1) / 2)) : 0.22;
              return Container(
                width: widget.barWidth,
                height: widget.height * level,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: widget.playing ? 0.9 : 0.4),
                  borderRadius: BorderRadius.circular(widget.barWidth),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
