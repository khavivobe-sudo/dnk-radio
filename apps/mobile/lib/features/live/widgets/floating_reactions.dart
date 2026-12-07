import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/theme/app_colors.dart';

/// Emoji the live room offers for floating reactions.
///
/// Kept short and high-contrast: these are painted at 22-34 px over a busy,
/// dark, moving stage, so a pale or detailed glyph would disappear. Every one
/// also renders identically on Android, iOS and web (no skin-tone / ZWJ forms).
const List<String> kLiveReactionEmojis = <String>['❤️', '🔥', '😂', '😮', '👏', '🎉'];

/// One reaction tap as it arrives from the room (local tap or a peer).
@immutable
class LiveReactionTap {
  const LiveReactionTap({
    required this.emoji,
    this.count = 1,
    this.displayName,
    this.isMine = false,
  });

  final String emoji;

  /// How many copies to spawn (server clamps 1..5).
  final int count;

  /// Sender name, shown as a tiny caption on peer reactions. Null for mine.
  final String? displayName;

  /// Local taps render without a caption and slightly larger.
  final bool isMine;
}

/// Floating emoji that rise from the bottom-right of the live stage.
///
/// ## Why a ticker + CustomPainter instead of animated widgets
///
/// A busy room can receive dozens of reactions per second. One
/// `AnimationController` per emoji would mean dozens of tickers, each rebuilding
/// a widget subtree every frame — that is exactly the pattern that drops the
/// frame rate on a mid-range phone while audio is also streaming. Instead this
/// layer owns **one** [Ticker] and a plain list of particles, and paints all of
/// them in a single `CustomPaint`. When the list empties the ticker stops, so an
/// idle room costs zero frames.
///
/// The visual model is physics-ish rather than linear: each emoji gets a launch
/// velocity, gravity that only bites near the top of its arc, horizontal drift
/// that eases off, and a scale that pops in then settles.
class FloatingReactionLayer extends StatefulWidget {
  const FloatingReactionLayer({
    super.key,
    required this.taps,
    this.maxParticles = 40,
    this.showNames = true,
  });

  /// Incoming taps. Each increment spawns particles; the layer never reads the
  /// value, it only reacts to changes (so a burst collapses naturally).
  final ValueListenable<LiveReactionTap?> taps;

  /// Hard cap on simultaneous emoji — the performance guard.
  final int maxParticles;

  /// Draws the sender's name under peer reactions (off in tiny layouts).
  final bool showNames;

  @override
  State<FloatingReactionLayer> createState() => _FloatingReactionLayerState();
}

class _FloatingReactionLayerState extends State<FloatingReactionLayer>
    with SingleTickerProviderStateMixin {
  final List<_ReactionParticle> _particles = <_ReactionParticle>[];
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  final Map<String, TextPainter> _emojiCache = <String, TextPainter>{};
  final math.Random _random = math.Random();
  late final Ticker _ticker = createTicker(_onTick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    widget.taps.addListener(_onTap);
  }

  @override
  void didUpdateWidget(covariant FloatingReactionLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taps != widget.taps) {
      oldWidget.taps.removeListener(_onTap);
      widget.taps.addListener(_onTap);
    }
  }

  @override
  void dispose() {
    widget.taps.removeListener(_onTap);
    _ticker.dispose();
    _repaint.dispose();
    for (final tp in _emojiCache.values) {
      tp.dispose();
    }
    _emojiCache.clear();
    super.dispose();
  }

  void _onTap() {
    final tap = widget.taps.value;
    if (tap == null) return;
    final spawn = tap.count.clamp(1, 5);
    for (var i = 0; i < spawn; i++) {
      _spawn(tap);
    }
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _spawn(LiveReactionTap tap) {
    // Drop the oldest instead of refusing the newest: a reaction the user just
    // tapped must always appear, even when the cap is saturated.
    while (_particles.length >= widget.maxParticles) {
      _particles.removeAt(0);
    }
    // Spawn column is biased to the right side where the button sits, but
    // fanned out so a burst of 5 does not stack into one column.
    final originX = 0.62 + _random.nextDouble() * 0.30;
    _particles.add(
      _ReactionParticle(
        emoji: tap.emoji,
        displayName: widget.showNames ? tap.displayName : null,
        x: originX,
        y: 0,
        vx: (_random.nextDouble() - 0.5) * 0.055,
        vy: -(0.36 + _random.nextDouble() * 0.16),
        size: (tap.isMine ? 30.0 : 26.0) + _random.nextDouble() * 8,
        wobblePhase: _random.nextDouble() * math.pi * 2,
        wobbleFreq: 1.1 + _random.nextDouble() * 1.4,
        spin: (_random.nextDouble() - 0.5) * 1.5,
        lifeMs: 1500 + _random.nextDouble() * 800,
        isMine: tap.isMine,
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
      particle.x += particle.vx * dt;
      particle.y += particle.vy * dt;
      // Gravity grows with age: the emoji shoots up fast then decelerates and
      // starts to fall back, which reads as a real pop rather than a scroll.
      particle.vy += 0.30 * dt * (particle.ageMs / particle.lifeMs).clamp(0.0, 1.0);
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
    // The particles repaint on a ticker; without a RepaintBoundary every frame
    // dirties the whole room stack (chat, controls, avatars) that sits above it.
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ReactionPainter(
            particles: _particles,
            emojiCache: _emojiCache,
            repaint: _repaint,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ReactionParticle {
  _ReactionParticle({
    required this.emoji,
    required this.displayName,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.wobblePhase,
    required this.wobbleFreq,
    required this.spin,
    required this.lifeMs,
    required this.isMine,
  });

  final String emoji;
  final String? displayName;

  /// Normalised positions (0..1 of the layer), so the widget is size-agnostic.
  double x;
  double y;
  double vx;
  double vy;
  final double size;
  final double wobblePhase;
  final double wobbleFreq;
  final double spin;
  final double lifeMs;
  final bool isMine;
  double ageMs = 0;
  double rotation = 0;

  double get progress => (ageMs / lifeMs).clamp(0.0, 1.0);
}

class _ReactionPainter extends CustomPainter {
  _ReactionPainter({
    required this.particles,
    required this.emojiCache,
    required ValueNotifier<int> repaint,
  }) : super(repaint: repaint);

  final List<_ReactionParticle> particles;
  final Map<String, TextPainter> emojiCache;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (final particle in particles) {
      final progress = particle.progress;
      // Pop in over the first 12 %, hold, then fade over the last 40 %.
      final opacity = progress < 0.12
          ? progress / 0.12
          : progress > 0.60
          ? (1 - progress) / 0.40
          : 1.0;
      if (opacity <= 0.01) continue;

      // Scale: overshoot on entry (1.18) then settle to 1.
      final scale = progress < 0.18
          ? 0.55 + 0.63 * (progress / 0.18)
          : 1.0 - 0.10 * ((progress - 0.18) / 0.82);

      final wobble = math.sin(particle.wobblePhase + progress * particle.wobbleFreq * math.pi * 2);
      final cx = (particle.x + wobble * 0.022) * size.width;
      final cy = (particle.y + 1.0) * size.height;

      // Skip work for emoji that already left the canvas.
      if (cy < -size.height * 0.2) continue;

      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(particle.rotation);
      canvas.scale(scale);

      _paintEmojiGlyph(
        canvas,
        particle.emoji,
        particle.size,
        opacity.clamp(0.0, 1.0),
        mine: particle.isMine,
      );

      final name = particle.displayName;
      if (name != null && name.isNotEmpty) {
        _paintName(canvas, name, particle.size, opacity.clamp(0.0, 1.0));
      }
      canvas.restore();
    }
  }

  /// Draws the emoji as text using a bounded layout cache so rapid emoji bursts
  /// do not allocate and dispose dozens of `TextPainter`s every 16 ms frame.
  void _paintEmojiGlyph(Canvas canvas, String emoji, double fontSize, double opacity, {required bool mine}) {
    if (mine) {
      // A soft halo makes the user's own reaction readable over any backdrop.
      canvas.drawCircle(
        Offset(0, -fontSize * 0.05),
        fontSize * 0.62,
        Paint()
          ..shader = RadialGradient(
            colors: [
              DnkColors.goldBright.withValues(alpha: 0.30 * opacity),
              DnkColors.gold.withValues(alpha: 0.10 * opacity),
              DnkColors.gold.withValues(alpha: 0),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(Rect.fromCircle(center: Offset(0, -fontSize * 0.05), radius: fontSize * 0.62)),
      );
    }
    final bucketSize = (fontSize / 2).round() * 2;
    final key = '$emoji|$bucketSize|$mine';
    var painter = emojiCache[key];
    if (painter == null) {
      if (emojiCache.length >= 48) {
        final oldest = emojiCache.keys.first;
        emojiCache.remove(oldest)?.dispose();
      }
      painter = TextPainter(
        text: TextSpan(
          text: emoji,
          style: TextStyle(
            fontSize: bucketSize.toDouble(),
            shadows: mine
                ? const [Shadow(color: Color(0x88000000), blurRadius: 6)]
                : const [Shadow(color: Color(0x99000000), blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      emojiCache[key] = painter;
    }
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
  }

  void _paintName(Canvas canvas, String name, double fontSize, double opacity) {
    final short = name.length > 12 ? '${name.substring(0, 12)}…' : name;
    final painter = TextPainter(
      text: TextSpan(
        text: short,
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: math.max(8.0, fontSize * 0.30),
          fontWeight: FontWeight.w600,
          color: DnkColors.goldBright.withValues(alpha: opacity * 0.85),
          shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(-painter.width / 2, fontSize * 0.62));
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _ReactionPainter oldDelegate) =>
      oldDelegate.particles != particles;
}
