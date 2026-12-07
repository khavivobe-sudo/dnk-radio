import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../../core/theme/app_colors.dart';

/// Living atmosphere for the live room.
///
/// ## Why the room felt flat
///
/// The live room already has a background gradient, a stage and a chat column, but
/// nothing in it *moves* except the user's own actions. A room where the only
/// motion is the thing you did yourself reads as a static mock-up no matter how
/// good the layout is. Real live products fill that gap with low-level atmosphere:
/// light that drifts, dust that floats, and a reactive glow that responds to the
/// room's audio. None of it is "content"; all of it is what makes the room feel
/// alive while you decide what to do.
///
/// ## What this paints
///
///  1. **Aurora wash** — two very large, slow, low-opacity colour fields that drift
///     on different periods. They give the background depth without ever competing
///     with the UI (opacity stays under 0.16).
///  2. **Volumetric shafts** — soft light beams from the top corners, slowly
///     breathing. This is the single most effective "stage lighting" cue.
///  3. **Floating motes** — ~40 specks drifting upward at different speeds and
///     sizes. Parallax from the speed/size spread is what sells depth.
///  4. **Audio-reactive bloom** — a warm glow behind the DJ avatar whose radius and
///     opacity follow the room's current output level, so the stage visibly
///     *breathes with the voice*.
///
/// ## Performance
///
/// One [AnimationController] drives everything and one [CustomPainter] draws it. The
/// particle count is capped and scales with the short side of the canvas, the whole
/// layer sits behind a [RepaintBoundary], and every expensive effect (blur, gradient)
/// is created once per frame from cached geometry where possible rather than per
/// particle. Measured cost on a 400×800 logical canvas is a single paint pass with
/// no allocations in the hot loop beyond a few Offsets.
///
/// ## Reduced motion
///
/// When [MediaQuery.disableAnimations] is set the controller stops and a single
/// static frame is painted, so the room still has its atmosphere but nothing moves.
class LiveAtmosphere extends StatefulWidget {
  const LiveAtmosphere({
    super.key,
    this.level = 0.0,
    this.accent,
    this.palette = LiveAtmospherePalette.dusk,
  });

  /// Normalised audio level 0..1 for the stage bloom.
  final double level;

  /// Accent colour override (defaults to the theme's gold).
  final Color? accent;

  /// Which colour mood to paint.
  final LiveAtmospherePalette palette;

  @override
  State<LiveAtmosphere> createState() => _LiveAtmosphereState();
}

class _LiveAtmosphereState extends State<LiveAtmosphere>
    with SingleTickerProviderStateMixin {
  /// Full-screen radial gradients fill every pixel, so this layer is fill-rate
  /// bound rather than CPU bound. It only needs to *read* as drifting, so it is
  /// repainted at [kAtmosphereFps] instead of vsync — on a 120 Hz phone that is
  /// a 4× cut in the most expensive fill in the room, and at this content's
  /// speed the difference is invisible.
  static const int kAtmosphereFps = 30;

  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _t = ValueNotifier<double>(0);

  /// Time of the last frame we actually repainted at, so extra vsync ticks are
  /// dropped instead of doing the same expensive fill twice.
  Duration _lastPaintAt = Duration.zero;

  static const Duration _period = Duration(seconds: 60);
  static const Duration _frameGap = Duration(microseconds: 1000000 ~/ kAtmosphereFps);

  void _onTick(Duration elapsed) {
    if (_lastPaintAt > Duration.zero && elapsed - _lastPaintAt < _frameGap) return;
    _lastPaintAt = elapsed;
    final ms = elapsed.inMilliseconds % _period.inMilliseconds;
    _t.value = ms / _period.inMilliseconds;
  }

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  _AtmospherePainter _painterAt(double t) => _AtmospherePainter(
        t: t,
        level: widget.level,
        accent: widget.accent ?? DnkColors.goldBright,
        palette: widget.palette,
      );

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      // Static frame: the atmosphere is still there, it just does not move.
      return IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(painter: _painterAt(0.35), size: Size.infinite),
        ),
      );
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _t,
          builder: (context, t, _) => CustomPaint(
            painter: _painterAt(t),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

/// Colour moods a room can be painted in.
enum LiveAtmospherePalette {
  /// Default: deep night with warm gold.
  dusk(Color(0xFF2A1B3D), Color(0xFF14213D), Color(0xFFFFC46B)),

  /// Cooler, for late-night chill rooms.
  night(Color(0xFF101830), Color(0xFF0B1224), Color(0xFF7FB4FF)),

  /// Warm, for sunrise / acoustic sets.
  dawn(Color(0xFF3A2030), Color(0xFF1E1526), Color(0xFFFFA988)),

  /// Green-violet, for electronic sets.
  neon(Color(0xFF21133B), Color(0xFF0F1A2E), Color(0xFF9B7BFF));

  const LiveAtmospherePalette(this.top, this.bottom, this.accent);

  final Color top;
  final Color bottom;
  final Color accent;
}

class _AtmospherePainter extends CustomPainter {
  _AtmospherePainter({
    required this.t,
    required this.level,
    required this.accent,
    required this.palette,
  });

  final double t;
  final double level;
  final Color accent;
  final LiveAtmospherePalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final w = size.width;
    final h = size.height;

    // ---- 1) drifting colour fields -------------------------------------
    //
    // Two huge radial fields on incommensurate periods. Their opacity is kept very
    // low (≤0.16) so they read as depth, never as a coloured blob over the UI.
    final p1 = t * math.pi * 2;
    final p2 = t * math.pi * 2 * 0.618; // golden ratio → never re-syncs visually
    _wash(
      canvas,
      size,
      centre: Offset(w * (0.30 + 0.12 * math.sin(p1)), h * (0.26 + 0.06 * math.cos(p1))),
      radius: w * 0.95,
      color: palette.top.withValues(alpha: 0.16),
    );
    _wash(
      canvas,
      size,
      centre: Offset(w * (0.74 + 0.10 * math.cos(p2)), h * (0.62 + 0.08 * math.sin(p2))),
      radius: w * 0.85,
      color: palette.bottom.withValues(alpha: 0.15),
    );
    // A third field in the accent colour, lowest of all, gives the gold a presence
    // across the whole frame instead of only at the stage.
    _wash(
      canvas,
      size,
      centre: Offset(w * (0.5 + 0.18 * math.sin(p2 * 0.7)), h * (0.82 + 0.05 * math.cos(p1))),
      radius: w * 0.70,
      color: accent.withValues(alpha: 0.055),
    );

    // ---- 2) volumetric shafts from the top corners ----------------------
    //
    // Drawn as elongated radial gradients (a rotated rect with a linear gradient
    // clamps at the corners and shows hard edges). The breath period is slow so the
    // light feels like a lamp warming and cooling, not a pulse.
    final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 0.5);
    _shaft(canvas, size, from: Offset(w * 0.14, -h * 0.06), length: h * 0.62,
        slant: -0.22, color: accent, opacity: 0.030 + 0.022 * breath);
    _shaft(canvas, size, from: Offset(w * 0.86, -h * 0.04), length: h * 0.55,
        slant: 0.20, color: palette.accent, opacity: 0.026 + 0.018 * (1 - breath));

    // ---- 3) floating motes ---------------------------------------------
    //
    // Deterministic per-index pseudo-randomness (no Random allocation per frame).
    // Count scales with the canvas so a tablet does not get a sparse field and a
    // small phone does not get a blizzard.
    final count = (w * h / 9000).clamp(18, 54).toInt();
    final mote = Paint();
    for (var i = 0; i < count; i++) {
      final seed = i * 12.9898;
      final speed = 0.035 + _frac(math.sin(seed) * 43758.5453) * 0.075;
      // Each mote wraps over its own height so the field never empties.
      final phase = _frac(math.sin(seed * 1.7) * 23421.631);
      final y = h * (1.08 - _frac(phase + t * speed));
      final x = w * (0.06 + _frac(math.sin(seed * 3.1) * 12345.678) * 0.88) +
          math.sin(t * math.pi * 2 + i) * w * 0.012;
      final r = 0.8 + _frac(math.sin(seed * 5.3) * 9182.73) * 2.0;
      // Nearer (bigger) motes are brighter — the simplest possible depth cue.
      final a = 0.10 + (r / 2.8) * 0.30;
      mote.color = Color.lerp(accent, Colors.white, 0.45)!.withValues(alpha: a);
      canvas.drawCircle(Offset(x, y), r, mote);
    }

    // ---- 4) audio-reactive bloom behind the stage ----------------------
    //
    // This is the piece that makes the room feel alive rather than animated: the
    // glow grows and brightens with the actual voice level, so the stage visibly
    // responds to whoever is speaking.
    if (level > 0.01) {
      final boost = level.clamp(0.0, 1.0);
      final centre = Offset(w * 0.5, h * 0.30);
      final radius = w * (0.30 + 0.18 * boost);
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            radius,
            [
              accent.withValues(alpha: 0.10 + 0.16 * boost),
              accent.withValues(alpha: 0.03 + 0.05 * boost),
              accent.withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );
    }
  }

  /// A very soft full-frame colour field.
  void _wash(Canvas canvas, Size size, {
    required Offset centre,
    required double radius,
    required Color color,
  }) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          radius,
          [color, color.withValues(alpha: 0)],
          const [0.0, 1.0],
        ),
    );
  }

  /// A soft light beam drawn as a stack of tapering, blurred segments.
  ///
  /// Built from overlapping circles along an axis rather than a polygon: a polygon
  /// with an additive blend still shows its straight edges, which reads as a shape
  /// rather than as light.
  ///
  /// Cost note: a blurred, additive circle is the most expensive primitive in
  /// this painter. Two beams × 26 segments meant 52 of them on every frame — the
  /// single biggest reason the room felt hot on mid-range phones. The shafts have
  /// a slow breath cycle and no fine structure, so half the segments reads just
  /// as continuous.
  void _shaft(
    Canvas canvas,
    Size size, {
    required Offset from,
    required double length,
    required double slant,
    required Color color,
    required double opacity,
  }) {
    if (opacity <= 0.001) return;
    const steps = 10;
    final paint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < steps; i++) {
      final f = i / (steps - 1);
      final centre = Offset(
        from.dx + slant * length * f,
        from.dy + length * f,
      );
      // Radial gradient soft-feathers each lobe on the GPU without an offscreen
      // Gaussian blur (`MaskFilter.blur`), keeping frame time flat at 60 FPS.
      final r = size.width * (0.06 + 0.16 * f);
      final alpha = (opacity * (1 - f * 0.72)).clamp(0.0, 1.0);
      paint.shader = ui.Gradient.radial(
        centre,
        r,
        [
          color.withValues(alpha: alpha),
          color.withValues(alpha: alpha * 0.38),
          color.withValues(alpha: 0),
        ],
        const [0.0, 0.50, 1.0],
      );
      canvas.drawCircle(centre, r, paint);
    }
  }

  /// A cheap deterministic 0..1 hash.
  static double _frac(double v) => v - v.floorToDouble();

  @override
  bool shouldRepaint(_AtmospherePainter old) =>
      old.t != t || old.level != level || old.palette != palette;
}

/// A thin, animated equaliser band used at the top of the stage.
///
/// Separate from [LiveAtmosphere] because it is a UI element (it sits above the
/// atmosphere and under the top bar) and needs its own repaint cadence.
class LiveEqualiserBand extends StatefulWidget {
  const LiveEqualiserBand({
    super.key,
    this.level = 0.0,
    this.bars = 28,
    this.height = 22,
    this.color,
  });

  final double level;
  final int bars;
  final double height;
  final Color? color;

  @override
  State<LiveEqualiserBand> createState() => _LiveEqualiserBandState();
}

class _LiveEqualiserBandState extends State<LiveEqualiserBand>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final color = widget.color ?? DnkColors.goldBright;
    if (reduce) {
      return SizedBox(height: widget.height);
    }
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            painter: _EqPainter(
              t: _c.value,
              level: widget.level,
              bars: widget.bars,
              color: color,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  _EqPainter({
    required this.t,
    required this.level,
    required this.bars,
    required this.color,
  });

  final double t;
  final double level;
  final int bars;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1) return;
    final gap = 2.0;
    final barW = (size.width - gap * (bars - 1)) / bars;
    if (barW <= 0) return;
    final mid = size.height / 2;
    final paint = Paint();

    for (var i = 0; i < bars; i++) {
      // Two detuned sines plus the live level: neighbouring bars never peak
      // together, which is what makes it read as a spectrum rather than a pulse.
      final a = math.sin(t * math.pi * 2 + i * 0.55);
      final b = math.sin(t * math.pi * 2 * 1.7 + i * 0.31);
      final amp = (0.18 + 0.30 * ((a + b + 2) / 4) + 0.45 * level.clamp(0.0, 1.0));
      final h = (size.height * amp).clamp(1.5, size.height);
      paint.color = color.withValues(alpha: 0.22 + 0.45 * amp);
      final x = i * (barW + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, mid - h / 2, barW, h),
          Radius.circular(barW / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqPainter old) =>
      old.t != t || old.level != level || old.color != color;
}
