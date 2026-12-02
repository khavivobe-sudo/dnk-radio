import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

part 'chang_e_art.dart';
part 'chang_e_motion.dart';
part 'chang_e_puppet.dart';

// =============================================================================
// “HẰNG NGA — VŨ KHÚC ÁNH TRĂNG”
//
// The client supplied the painting itself and asked us to stop drawing the
// character by hand — and then asked for the painting to *dance*. This scene is
// therefore a 2.5D “living painting”: the supplied artwork is skin-deformed by
// a small 2D skeleton (see chang_e_puppet.dart) so the head, crown, arms, the
// moon in her hand, the skirt hem and the teal ribbons each move with their own
// choreographed timing; the stage behind it (night sky, pulsing moon bloom,
// rotating god-rays, drifting mist, dust motes) and the foreground (lotus
// petals, spores, climax burst) fill the whole frame at any aspect ratio.
//
// The supplied RGBA painting is pre-feathered at its borders, so it is simply
// drawn over the stage as a luminous vision with contain semantics — portrait
// phones see the whole figure; landscape fills the height.
//
// Layer stack (paint order):
//   backdrop   static deep-night grade + floor + vignette            (cached)
//   stage      moon bloom, god-rays, mist, dust, halo, floor light
//   figure     the skinned painting (puppet rig) + gold shimmer
//   petals     floating lotus petals, spores, ground petals, burst
//   overlay    climax bloom, colour grade, gold sweep, title scrim
//   title      gold ShaderMask typography (crisp widget text)
// =============================================================================

abstract final class ChangETimeline {
  static const double durationSeconds = 14.0;
  static const int durationMs = 14000;

  // Beat sheet (seconds) — everything is driven by this single timeline.
  //
  // The client's complaint (“chỉ thấy ánh trăng, không thấy ai”) came from an
  // intro that stayed empty for too long: the painted figure now materialises
  // from 0.18 s and is fully on screen by 1.12 s, so she is unmistakably there
  // by t = 2 s even when the effect is looped or only glanced at.
  static const double stageRevealEnd = 0.9;
  static const double artStart = 0.18;
  static const double artEnd = 1.12;
  static const double danceStart = 1.15;
  static const double climaxStart = 10.5;
  static const double climaxEnd = 12.45;
  static const double finaleStart = 12.35;

  // Title widget layer (normalized for Interval curves).
  static const double titleStart = 12.55;
  static const double titleEnd = 13.2;
  static const double subtitleStart = 12.9;
  static const double subtitleEnd = 13.55;
  static const double dedicationStart = 13.05;
  static const double dedicationEnd = 13.7;

  static double norm(double seconds) =>
      (seconds / durationSeconds).clamp(0.0, 1.0);

  /// Normalized scrub position for a scene second (goldens + preview).
  static double secondsToProgress(double seconds) => norm(seconds);
}

/// Colours pulled from the supplied painting: warm antique gold, pale silk,
/// teal-green ribbons and a deep plum night.
abstract final class _Pal {
  static const Color ink = Color(0xFF060409);
  static const Color stageDeep = Color(0xFF0A0712);
  static const Color indigo = Color(0xFF161A38);
  static const Color indigoDeep = Color(0xFF0B0A1C);
  static const Color plum = Color(0xFF2A1524);
  static const Color warmShadow = Color(0xFF241A18);
  static const Color moon = Color(0xFFF8F4E8);
  static const Color moonCool = Color(0xFFCFE2F4);
  static const Color moonDim = Color(0xFF9FB4CC);
  static const Color mist = Color(0xFF93A9C6);
  static const Color gold = Color(0xFFE3B876);
  static const Color goldDeep = Color(0xFF9A6A30);
  static const Color goldBright = Color(0xFFFFF3D2);
  static const Color jade = Color(0xFF63C7B0);
  static const Color petal = Color(0xFFF6B6C8);
  static const Color petalDeep = Color(0xFFD97C99);
  static const Color petalGlow = Color(0xFFFFC9D6);
  static const Color silk = Color(0xFFF6EAD8);
}

// ---------------------------------------------------------------- math utils
double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double _span(double t, double a, double b) =>
    b <= a ? (t >= b ? 1.0 : 0.0) : _clamp01((t - a) / (b - a));

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _easeOutCubic(double x) {
  final f = 1 - x;
  return 1 - f * f * f;
}

double _easeInOutCubic(double x) =>
    x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;

double _easeOutQuint(double x) => 1 - math.pow(1 - x, 5).toDouble();

double _smooth(double x) => x * x * (3 - 2 * x);

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, _clamp01(t))!;

Color _alpha(Color c, double a) => c.withValues(alpha: _clamp01(a));

double _sceneSeconds(double v) => v * ChangETimeline.durationSeconds;

/// 0→1 as the painted figure materialises out of the moon bloom.
double _figureReveal(double t) =>
    _easeInOutCubic(_span(t, ChangETimeline.artStart, ChangETimeline.artEnd));

/// Bright bloom flash around the climax.
double _climaxFlash(double t) {
  final u = _span(t, ChangETimeline.climaxStart, ChangETimeline.climaxEnd - 0.1);
  if (u <= 0 || u >= 1) return 0;
  final rise = _easeOutCubic(_clamp01(u / 0.18));
  final fall = 1 - _easeInOutCubic(_clamp01((u - 0.18) / 0.82));
  return rise * fall;
}

/// Sustained warm glow for the finale.
double _finaleGlow(double t) =>
    _easeInOutCubic(_span(t, ChangETimeline.finaleStart, 13.6));

/// Small handheld sway used by the camera (low-frequency, two sines).
double _handheld(double t, double s) =>
    math.sin(t * 0.47 + 1.1) * 2.0 * s + math.sin(t * 1.13 + 0.4) * 0.9 * s;

// ------------------------------------------------------------------- noise
/// Cheap tileable value noise (precomputed grid + bilinear smoothstep). Used for
/// the organic “cloth breathing” so the warp never visibly repeats.
abstract final class _Noise {
  static const int _size = 64;
  static final Float32List _grid = _build();

  static Float32List _build() {
    final rng = math.Random(0x51A7E9);
    final grid = Float32List(_size * _size);
    for (var i = 0; i < grid.length; i++) {
      grid[i] = rng.nextDouble();
    }
    return grid;
  }

  static double _at(int x, int y) =>
      _grid[(y & (_size - 1)) * _size + (x & (_size - 1))];

  static double value(double x, double y) {
    final xi = x.floor();
    final yi = y.floor();
    final fx = x - xi;
    final fy = y - yi;
    final sx = fx * fx * (3 - 2 * fx);
    final sy = fy * fy * (3 - 2 * fy);
    final a = _at(xi, yi);
    final b = _at(xi + 1, yi);
    final c = _at(xi, yi + 1);
    final d = _at(xi + 1, yi + 1);
    final top = a + (b - a) * sx;
    final bottom = c + (d - c) * sx;
    return top + (bottom - top) * sy;
  }
}

// ------------------------------------------------------------------- layout
/// Contain-fit layout for the artwork, correct at every aspect ratio.
///
/// The supplied painting is a pre-feathered RGBA “vision”, so it is always
/// shown whole: never cropped. `scale = min(w * 0.98 / artW, h * 0.92 / artH)`,
/// horizontally centred, hem around 0.92 of the height (with a small top guard
/// so the crown never touches the frame edge in landscape).
///
/// * landscape (the client's 1722 × 961 desktop): height-limited, ~92 % of the
///   canvas tall — the figure reads large and detailed;
/// * portrait (390 × 844): width-limited, so the painting fits across the phone
///   with the hand-held moon and both sleeves intact, floating in the stage.
class ChangELayout {
  ChangELayout._({
    required this.size,
    required this.portrait,
    required this.artScale,
    required this.artRect,
    required this.hemY,
  });

  factory ChangELayout.of(Size size) {
    final portrait = size.height > size.width * 1.02;
    final scale = math.min(
      size.width * 0.98 / ChangEArt.sourceWidth,
      size.height * 0.92 / ChangEArt.visibleHeight,
    );
    final drawW = ChangEArt.sourceWidth * scale;
    final drawH = ChangEArt.visibleHeight * scale;
    final hemY = size.height * 0.92;
    final top = math.max(size.height * 0.02, hemY - drawH);
    return ChangELayout._(
      size: size,
      portrait: portrait,
      artScale: scale,
      artRect: Rect.fromLTWH((size.width - drawW) / 2, top, drawW, drawH),
      hemY: top + drawH,
    );
  }

  final Size size;
  final bool portrait;

  /// Source pixels → logical pixels.
  final double artScale;

  /// Destination rect of the whole painting.
  final Rect artRect;

  /// Where the painted hem meets the floor (bottom of [artRect]).
  final double hemY;

  double get w => size.width;
  double get h => size.height;
  double get cx => w * 0.5;
  double get shortest => math.min(w, h);

  /// Typographic / particle scale relative to the 390-wide design canvas.
  double get uiScale => (shortest / 390.0).clamp(0.72, 2.15);

  /// Portrait screens get a slightly brighter stage so the (now feathered)
  /// painting never sits on near-black.
  double get stageBoost => portrait ? 1.15 : 1.0;

  double get figureHeight => artRect.height;
  double get figureCenterY => artRect.top + artRect.height * 0.44;
  Offset get figureCenter => Offset(cx, figureCenterY);

  /// Centre of the moon bloom — behind the crown, pulled up in portrait so the
  /// upper third of the phone frame is lit and the moon clears the painting.
  Offset get moonCenter => Offset(
        cx - w * 0.012,
        math.min(artRect.top + artRect.height * 0.13, h * 0.27),
      );

  /// The chest/shoulder focus used by the camera push-in.
  Offset get chest => Offset(cx, artRect.top + artRect.height * 0.30);
}

// ------------------------------------------------------------------- camera
/// Slow push-in + two sine harmonics of handheld drift + a gentle climax roll
/// and shake, with a final 2 s settle. `depth` gives the layers parallax:
/// the stage drifts less than the figure, the foreground petals more.
class ChangECamera {
  const ChangECamera({
    required this.scale,
    required this.dx,
    required this.dy,
    required this.roll,
    required this.focus,
  });

  final double scale;
  final double dx;
  final double dy;
  final double roll;
  final Offset focus;

  static ChangECamera of(ChangELayout l, double t) {
    final push = _easeInOutCubic(_span(t, 0.0, 13.4));
    final flash = _climaxFlash(t);
    final settle = _easeInOutCubic(_span(t, 12.0, 13.75));
    final camScale = 1.0 + 0.118 * push + flash * 0.010 - 0.016 * settle;

    final s = l.uiScale;
    final dx = _handheld(t, 2.1 * s) + flash * 3.0 * s * math.sin(t * 57.0);
    final dy = math.sin(t * 0.39 + 2.0) * 1.9 * s +
        math.sin(t * 0.93 + 1.3) * 0.8 * s +
        flash * 2.4 * s * math.sin(t * 71.0 + 1.7);

    final roll = 0.0026 * math.sin(t * 0.37 + 0.7) +
        flash * 0.0055 * math.sin(t * 4.7);

    return ChangECamera(
      scale: camScale,
      dx: dx,
      dy: dy,
      roll: roll,
      focus: l.chest,
    );
  }

  void apply(Canvas canvas, {double depth = 1.0}) {
    final s = 1 + (scale - 1) * depth;
    final fx = focus.dx + dx * depth;
    final fy = focus.dy + dy * depth;
    canvas.translate(fx, fy);
    canvas.rotate(roll * depth);
    canvas.scale(s);
    canvas.translate(-focus.dx, -focus.dy);
  }
}

// ------------------------------------------------------------------- helpers
/// Additive soft radial glow — the workhorse of the bloom pass.
void _glow(
  Canvas canvas,
  Offset center,
  double radius,
  Color color,
  double strength, {
  double squash = 1.0,
}) {
  if (strength <= 0.003 || radius <= 0) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  if (squash != 1.0) canvas.scale(1, squash);
  final paint = Paint()
    ..blendMode = BlendMode.plus
    ..shader = ui.Gradient.radial(
      Offset.zero,
      radius,
      <Color>[
        _alpha(color, strength),
        _alpha(color, strength * 0.42),
        _alpha(color, 0),
      ],
      <double>[0.0, 0.42, 1.0],
    );
  canvas.drawCircle(Offset.zero, radius, paint);
  canvas.restore();
}

/// Soft elliptical floor light (perspective-squashed radial).
void _floorGlow(
  Canvas canvas,
  Offset center,
  double radius,
  double squash,
  Color color,
  double strength,
) {
  if (strength <= 0.003) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(1, squash);
  final paint = Paint()
    ..blendMode = BlendMode.plus
    ..shader = ui.Gradient.radial(
      Offset.zero,
      radius,
      <Color>[
        _alpha(color, strength),
        _alpha(color, strength * 0.4),
        _alpha(color, 0),
      ],
      <double>[0.0, 0.5, 1.0],
    );
  canvas.drawCircle(Offset.zero, radius, paint);
  canvas.restore();
}

// =============================================================================
// BACKDROP — static, therefore raster-cached by its RepaintBoundary.
// =============================================================================
class ChangEBackdropPainter extends CustomPainter {
  const ChangEBackdropPainter({this.goldenMoon = false});

  final bool goldenMoon;

  @override
  void paint(Canvas canvas, Size size) {
    final l = ChangELayout.of(size);
    final w = l.w;
    final h = l.h;

    canvas.drawRect(Offset.zero & size, Paint()..color = _Pal.ink);

    // Deep night gradient: indigo zenith falling into a plum stage.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, 0),
          Offset(0, h),
          <Color>[
            _Pal.indigoDeep,
            _mix(_Pal.indigoDeep, _Pal.indigo, 0.55),
            _Pal.plum,
            _Pal.stageDeep,
          ],
          <double>[0.0, 0.34, 0.74, 1.0],
        ),
    );

    // Cool ambient spill from the moon side.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.30, h * 0.10),
          h * 0.78,
          <Color>[
            _alpha(
              goldenMoon ? _Pal.goldDeep : _Pal.indigo,
              goldenMoon ? 0.36 : 0.62,
            ),
            _alpha(_Pal.indigoDeep, 0.26),
            _alpha(_Pal.ink, 0.0),
          ],
          <double>[0.0, 0.46, 1.0],
        ),
    );

    // Warm halo directly behind the painting so the artwork's own warm
    // background blends into the stage instead of reading as a pasted card.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(l.cx, l.artRect.top + l.artRect.height * 0.34),
          math.max(w * 0.34, l.artRect.height * 0.62),
          <Color>[
            _alpha(_Pal.warmShadow, 0.72),
            _alpha(_mix(_Pal.warmShadow, _Pal.plum, 0.55), 0.34),
            _alpha(_Pal.ink, 0.0),
          ],
          <double>[0.0, 0.55, 1.0],
        ),
    );

    // Plum fill from the right, so the black is never flat.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.92, h * 0.04),
          h * 0.58,
          <Color>[
            _alpha(_Pal.plum, 0.5),
            _alpha(_Pal.plum, 0.0),
          ],
          <double>[0.0, 1.0],
        ),
    );

    // The reflective stage floor.
    final floorY = l.hemY - h * 0.03;
    canvas.drawRect(
      Rect.fromLTWH(0, floorY, w, h - floorY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, floorY),
          Offset(0, h),
          <Color>[
            _alpha(_Pal.indigoDeep, 0.92),
            _alpha(_Pal.stageDeep, 0.97),
            _Pal.ink,
          ],
          <double>[0.0, 0.45, 1.0],
        ),
    );

    // Horizon haze — the moonlit dust band the figure stands in.
    canvas.drawRect(
      Rect.fromLTWH(0, floorY - h * 0.10, w, h * 0.20),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, floorY - h * 0.10),
          Offset(0, floorY + h * 0.10),
          <Color>[
            _alpha(_Pal.moonDim, 0.0),
            _alpha(_Pal.moonDim, 0.06),
            _alpha(_Pal.moonDim, 0.0),
          ],
          <double>[0.0, 0.52, 1.0],
        ),
    );

    // Cinematic vignette.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(l.cx, h * 0.46),
          h * 0.80,
          <Color>[
            const Color(0x00000000),
            const Color(0x00000000),
            _alpha(Colors.black, 0.5),
            _alpha(Colors.black, 0.92),
          ],
          <double>[0.0, 0.5, 0.83, 1.0],
        ),
    );

    // Top scrim (status bar legibility) and a soft bottom scrim.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.20),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h * 0.20),
          <Color>[_alpha(Colors.black, 0.58), _alpha(Colors.black, 0.0)],
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.90, w, h * 0.10),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.90),
          Offset(0, h),
          <Color>[_alpha(Colors.black, 0.0), _alpha(Colors.black, 0.42)],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant ChangEBackdropPainter oldDelegate) =>
      oldDelegate.goldenMoon != goldenMoon;
}

// =============================================================================
// STAGE — moon bloom, volumetric god-rays, mist, dust motes and floor light.
// =============================================================================
class _Mote {
  const _Mote({
    required this.x,
    required this.y,
    required this.rise,
    required this.phase,
    required this.drift,
    required this.driftSpeed,
    required this.size,
    required this.twinkle,
  });

  final double x; // 0..1 of width
  final double y; // 0..1 of height (loop start)
  final double rise; // loops per second upward
  final double phase;
  final double drift;
  final double driftSpeed;
  final double size;
  final double twinkle;
}

class _Bokeh {
  const _Bokeh({
    required this.x,
    required this.y,
    required this.radius,
    required this.phase,
    required this.drift,
    required this.color,
    required this.alpha,
  });

  final double x;
  final double y;
  final double radius;
  final double phase;
  final double drift;
  final Color color;
  final double alpha;
}

class ChangEStagePainter extends CustomPainter {
  ChangEStagePainter(this.animation, {this.goldenMoon = false})
      : super(repaint: animation);

  final Animation<double> animation;
  final bool goldenMoon;

  static final List<_Mote> _motes = _buildMotes();
  static final List<_Bokeh> _bokeh = _buildBokeh();
  static const int _rayCount = 20;

  static List<_Mote> _buildMotes() {
    final rng = math.Random(0x51A7E);
    return List<_Mote>.generate(72, (i) {
      final inBeam = i < 52;
      return _Mote(
        x: inBeam ? 0.28 + rng.nextDouble() * 0.44 : rng.nextDouble(),
        y: 0.98 - rng.nextDouble() * 0.86,
        rise: 0.012 + rng.nextDouble() * 0.032,
        phase: rng.nextDouble(),
        drift: 0.010 + rng.nextDouble() * 0.034,
        driftSpeed: 0.15 + rng.nextDouble() * 0.5,
        size: (0.7 + rng.nextDouble() * 2.0),
        twinkle: 0.6 + rng.nextDouble() * 2.6,
      );
    });
  }

  static List<_Bokeh> _buildBokeh() {
    final rng = math.Random(0x7B0CEE);
    final colors = <Color>[
      _Pal.petalGlow,
      _Pal.goldBright,
      _Pal.petal,
      _Pal.gold,
      _Pal.jade,
    ];
    return List<_Bokeh>.generate(22, (i) {
      return _Bokeh(
        x: rng.nextDouble(),
        y: 0.12 + rng.nextDouble() * 0.78,
        radius: 0.016 + rng.nextDouble() * 0.042,
        phase: rng.nextDouble(),
        drift: 0.02 + rng.nextDouble() * 0.06,
        color: colors[rng.nextInt(colors.length)],
        alpha: 0.035 + rng.nextDouble() * 0.075,
      );
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final l = ChangELayout.of(size);
    final t = _sceneSeconds(animation.value);
    final reveal = _easeOutCubic(_span(t, 0.0, 1.3));
    if (reveal <= 0) return;
    final flash = _climaxFlash(t);
    final finale = _finaleGlow(t);
    final artReveal = _figureReveal(t);
    final cam = ChangECamera.of(l, t);

    canvas.save();
    cam.apply(canvas, depth: 0.4);
    _paintSpotlight(canvas, l, t, flash, finale);
    _paintMoonBloom(canvas, l, t, flash, finale, artReveal);
    _paintGodRays(canvas, l, t, flash, finale);
    _paintHalo(canvas, l, t, flash, finale, artReveal);
    _paintMist(canvas, l, t);
    _paintBokeh(canvas, l, t);
    _paintFloorLight(canvas, l, t, flash, finale);
    _paintMotes(canvas, l, t, flash, finale);
    canvas.restore();
  }

  void _paintMoonBloom(
    Canvas canvas,
    ChangELayout l,
    double t,
    double flash,
    double finale,
    double artReveal,
  ) {
    final cool = goldenMoon ? _Pal.gold : _Pal.moon;
    final warm = goldenMoon ? _Pal.goldBright : _Pal.moonCool;
    final pulse = 0.86 + 0.14 * math.sin(t * 0.82 + 0.4);
    final boost = l.stageBoost;
    // The great moon hanging above and behind the painting.
    final center = l.moonCenter;
    final radius = math.max(l.w * 0.34, l.artRect.height * 0.42);
    _glow(canvas, center, radius, cool, 0.24 * pulse * boost);
    _glow(canvas, center, radius * 0.56, warm, 0.20 * pulse * boost);
    _glow(canvas, center, radius * 0.24, _Pal.silk, 0.20 * pulse * boost);
    _glow(
      canvas,
      center,
      radius * 1.7,
      _mix(cool, _Pal.petalGlow, 0.3),
      0.075 * pulse * boost,
    );
    // The moon itself — a soft luminous disc, so “01 moonrise” actually shows a
    // moon and the god-rays have a visible source.
    final discR = l.shortest * (0.086 + 0.010 * pulse);
    canvas.drawCircle(
      center,
      discR,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          discR,
          <Color>[
            _alpha(_Pal.goldBright, 0.44 * boost),
            _alpha(_Pal.silk, 0.40 * boost),
            _alpha(_Pal.gold, 0.32 * boost),
            _alpha(_Pal.goldDeep, 0.14 * boost),
            _alpha(_Pal.goldDeep, 0.0),
          ],
          <double>[0.0, 0.46, 0.82, 0.96, 1.0],
        ),
    );
    _glow(canvas, center, discR * 2.4, _Pal.silk, 0.10 * boost);
    // Climax flare jumps the moon bloom.
    if (flash > 0.01) {
      _glow(canvas, center, radius * 1.3, _Pal.goldBright, 0.26 * flash);
    }
    // Finale: warm gold aura behind the title reveal.
    if (finale > 0.01) {
      _glow(canvas, center, radius * 1.4, _Pal.gold, 0.14 * finale);
    }
    // A second cooler moon low on the left (the painted moon's twin).
    _glow(
      canvas,
      Offset(l.cx - l.w * 0.30, l.artRect.top + l.artRect.height * 0.46),
      math.max(l.w * 0.18, l.artRect.height * 0.18),
      _mix(_Pal.moonCool, _Pal.gold, finale * 0.6),
      0.10 + 0.04 * artReveal,
    );
    // Wide cool wash so the far corners are never dead black.
    _glow(
      canvas,
      Offset(l.w * 0.20, l.h * 0.30),
      math.max(l.w, l.h) * 0.55,
      _Pal.indigo,
      0.10 + 0.04 * pulse,
    );
  }

  void _paintGodRays(
    Canvas canvas,
    ChangELayout l,
    double t,
    double flash,
    double finale,
  ) {
    final origin = l.moonCenter;
    final length = math.max(l.w, l.h) * 1.15;
    final halfWidth = length * 0.030;
    final rotation = t * 0.045;
    final boost = l.stageBoost;
    final paint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < _rayCount; i++) {
      final angle = (i / _rayCount) * math.pi * 2 +
          rotation +
          0.11 * math.sin(t * 0.31 + i * 1.7);
      final shimmer =
          0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 0.62 + i * 2.1));
      final cool = goldenMoon ? _Pal.goldBright : _Pal.moonCool;
      final color = _mix(cool, _Pal.goldBright, finale * 0.75);
      final a = (0.042 + 0.038 * shimmer + 0.050 * flash) *
          (0.7 + finale * 0.5) *
          boost;
      if (a <= 0.004) continue;
      final rayLength = length * (0.82 + 0.18 * shimmer);
      final dx = math.cos(angle);
      final dy = math.sin(angle);
      final nx = -dy * halfWidth;
      final ny = dx * halfWidth;
      final path = Path()
        ..moveTo(origin.dx + nx * 0.08, origin.dy + ny * 0.08)
        ..lineTo(origin.dx + dx * rayLength + nx, origin.dy + dy * rayLength + ny)
        ..lineTo(origin.dx + dx * rayLength - nx, origin.dy + dy * rayLength - ny)
        ..close();
      paint.shader = ui.Gradient.linear(
        origin,
        Offset(origin.dx + dx * rayLength, origin.dy + dy * rayLength),
        <Color>[
          _alpha(color, 0),
          _alpha(color, a * 0.55),
          _alpha(color, a),
          _alpha(color, 0),
        ],
        <double>[0.0, 0.12, 0.5, 1.0],
      );
      canvas.drawPath(path, paint);
    }
    paint.shader = null;
  }

  void _paintSpotlight(
    Canvas canvas,
    ChangELayout l,
    double t,
    double flash,
    double finale,
  ) {
    // A soft off-axis key light falling from above onto the painting.
    final top = Offset(l.cx - 0.13 * l.w, -0.10 * l.h);
    final bottom = Offset(l.cx + 0.01 * l.w, l.hemY + 0.02 * l.h);
    final cool = goldenMoon ? _Pal.goldBright : _Pal.moon;
    final warm = goldenMoon ? _Pal.gold : _Pal.moonDim;
    final pulse = 0.94 + 0.06 * math.sin(t * 2.3 + 0.8);
    final paint = Paint();
    for (var i = 0; i < 8; i++) {
      final f = i / 7.0;
      final curve = math.pow(f, 1.35).toDouble();
      final halfTop = _lerp(0.010, 0.115, curve) * l.w;
      final halfBottom = _lerp(0.085, 0.560, curve) * l.w;
      final a = (0.115 * (1.0 - f * 0.62)) * pulse * (1 + 0.6 * flash);
      final col = _mix(cool, warm, f * 0.55);
      paint.shader = ui.Gradient.linear(
        top,
        bottom,
        <Color>[_alpha(col, a), _alpha(col, a * 0.5), _alpha(col, 0.0)],
        <double>[0.0, 0.5, 1.0],
      );
      final path = Path()
        ..moveTo(top.dx - halfTop, top.dy)
        ..lineTo(top.dx + halfTop, top.dy)
        ..lineTo(bottom.dx + halfBottom, bottom.dy)
        ..lineTo(bottom.dx - halfBottom, bottom.dy)
        ..close();
      canvas.drawPath(path, paint);
    }
    canvas.drawRect(
      Offset.zero & l.size,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = _alpha(
          _mix(_Pal.indigo, _Pal.gold, finale * 0.5),
          0.02 + 0.02 * finale,
        ),
    );
  }

  void _paintHalo(
    Canvas canvas,
    ChangELayout l,
    double t,
    double flash,
    double finale,
    double artReveal,
  ) {
    final cool = goldenMoon ? _Pal.goldBright : _Pal.moon;
    final center = l.figureCenter;
    _glow(
      canvas,
      center,
      l.artRect.height * 0.44,
      _mix(cool, _Pal.goldBright, finale * 0.8),
      (0.055 + 0.05 * artReveal + 0.16 * flash) * (0.8 + 0.2 * math.sin(t)),
    );
    _glow(
      canvas,
      Offset(l.cx, l.artRect.top + l.artRect.height * 0.28),
      l.artRect.height * 0.20,
      _mix(_Pal.silk, _Pal.goldBright, finale),
      (0.07 + 0.04 * artReveal + 0.20 * flash),
    );
  }

  void _paintMist(Canvas canvas, ChangELayout l, double t) {
    final bands = <List<double>>[
      <double>[0.40, 0.30, 0.075, 0.16],
      <double>[0.54, 0.36, 0.060, 0.24],
      <double>[0.66, 0.42, 0.070, 0.38],
      <double>[0.78, 0.46, 0.080, 0.52],
      <double>[0.88, 0.34, 0.075, 0.66],
      <double>[0.96, 0.26, 0.065, 0.78],
    ];
    for (var i = 0; i < bands.length; i++) {
      final b = bands[i];
      final drift = math.sin(t * b[1] * 0.24 + b[3] * 6.1) * l.w * b[2];
      _floorGlow(
        canvas,
        Offset(l.cx + drift, l.h * b[0]),
        l.w * (0.52 + b[2] * 3.2),
        0.10,
        _mix(_Pal.moonCool, _Pal.petalGlow, 0.55),
        0.055 + 0.022 * math.sin(t * 0.5 + i),
      );
    }
    // Low horizon haze that spans the full width, so the stage floor has depth.
    _floorGlow(
      canvas,
      Offset(l.cx, l.h * 0.905),
      l.w * 0.62,
      0.075,
      _mix(_Pal.mist, _Pal.gold, 0.35),
      0.05 + 0.02 * math.sin(t * 0.4),
    );
  }

  void _paintBokeh(Canvas canvas, ChangELayout l, double t) {
    // Bokeh discs sitting right behind the painting would be cut by the
    // artwork's feathered border, so they are kept clear of it.
    final artGuard = l.artRect.inflate(l.artRect.height * 0.05);
    for (final b in _bokeh) {
      final x = (b.x + math.sin(t * 0.07 + b.phase * 6.3) * b.drift) * l.w;
      final y =
          b.y * l.h + math.sin(t * 0.11 + b.phase * 4.9) * l.h * 0.014;
      final r = b.radius * l.shortest;
      if (artGuard.contains(Offset(x, y))) continue;
      final twinkle = 0.70 + 0.30 * math.sin(t * 0.4 + b.phase * 8.1);
      final a = b.alpha * twinkle;
      // Out-of-focus light: bright rim, soft centre — never a grey disc.
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset(x, y),
            r,
            <Color>[
              _alpha(b.color, a * 0.55),
              _alpha(b.color, a * 0.85),
              _alpha(b.color, a * 1.15),
              _alpha(b.color, 0),
            ],
            <double>[0.0, 0.62, 0.88, 1.0],
          ),
      );
    }
  }

  void _paintFloorLight(
    Canvas canvas,
    ChangELayout l,
    double t,
    double flash,
    double finale,
  ) {
    final pulse = 0.5 + 0.5 * math.sin(t * 1.15 + 0.6);
    final cool = goldenMoon ? _Pal.gold : _Pal.moon;
    _floorGlow(
      canvas,
      Offset(l.cx, l.hemY + 0.015 * l.h),
      l.w * 0.40,
      0.20,
      cool,
      (0.15 + 0.07 * pulse + 0.24 * flash) * (0.85 + 0.15 * _figureReveal(t)),
    );
    _floorGlow(
      canvas,
      Offset(l.cx, l.hemY + 0.05 * l.h),
      l.w * 0.58,
      0.16,
      _mix(_Pal.petalGlow, _Pal.gold, 0.4),
      (0.10 + 0.05 * pulse + 0.14 * flash),
    );
    if (finale > 0) {
      _floorGlow(
        canvas,
        Offset(l.cx, l.hemY + 0.10 * l.h),
        l.w * 0.64,
        0.14,
        _Pal.gold,
        finale * 0.14,
      );
    }
  }

  void _paintMotes(
    Canvas canvas,
    ChangELayout l,
    double t,
    double flash,
    double finale,
  ) {
    final paint = Paint()..blendMode = BlendMode.plus;
    final cool = goldenMoon ? _Pal.goldBright : _Pal.moon;
    final baseColor = _mix(cool, _Pal.goldBright, finale);
    final warm = _mix(_Pal.petalGlow, _Pal.goldBright, finale * 0.7);
    final appear = _easeOutCubic(_span(t, 0.2, 1.6));
    for (final m in _motes) {
      final cycle = (t * m.rise + m.phase) % 1.0;
      final y = (m.y - cycle * 0.82) * l.h;
      final x =
          (m.x + math.sin(t * m.driftSpeed + m.phase * 7.3) * m.drift) * l.w;
      if (y < -l.h * 0.04 || y > l.h) continue;
      final twinkle = 0.35 +
          0.65 *
              math
                  .pow(0.5 + 0.5 * math.sin(t * m.twinkle + m.phase * 9.1), 2)
                  .toDouble();
      final isWarm = m.phase > 0.55;
      final a = (0.16 + 0.30 * twinkle + 0.24 * flash) * appear;
      paint.color = _alpha(isWarm ? warm : baseColor, a);
      final r = m.size * l.uiScale * (isWarm ? 1.0 : 0.85);
      canvas.drawCircle(Offset(x, y), r, paint);
      if (m.size > 1.9) {
        paint.color = _alpha(isWarm ? warm : baseColor, a * 0.20);
        canvas.drawCircle(Offset(x, y), r * 3.2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant ChangEStagePainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.goldenMoon != goldenMoon;
}

// =============================================================================
// PETAL SHAPES — one reusable set of hand-built lotus petal paths.
// =============================================================================
abstract final class _PetalShapes {
  static final List<Path> variants = <Path>[
    _unit(0.56, 0.00, 0.02),
    _unit(0.62, 0.05, -0.03),
    _unit(0.48, -0.04, 0.03),
    _unit(0.58, 0.02, 0.05),
  ];

  static Path _unit(double width, double tipShift, double waist) {
    return Path()
      ..moveTo(tipShift, -0.52)
      ..cubicTo(
        width * 0.72 + tipShift,
        -0.26,
        width * 0.66,
        0.06 + waist,
        0.0,
        0.52,
      )
      ..cubicTo(
        -width * 0.66,
        0.06 + waist,
        -width * 0.72 + tipShift,
        -0.26,
        tipShift,
        -0.52,
      )
      ..close();
  }
}

// =============================================================================
// FOREGROUND — floating lotus petals, glowing spores, ground petals, climax
// burst toward the camera. Everything is seeded once at class load.
// =============================================================================
class _AirPetal {
  const _AirPetal({
    required this.angle,
    required this.radius,
    required this.baseY,
    required this.phase,
    required this.speed,
    required this.size,
    required this.spin,
    required this.variant,
    required this.color,
    required this.alpha,
    required this.helix,
    required this.blur,
    required this.near,
  });

  final double angle;
  final double radius;
  final double baseY;
  final double phase;
  final double speed;
  final double size;
  final double spin;
  final int variant;
  final Color color;
  final double alpha;
  final bool helix;
  final double blur;
  final bool near;
}

class _GroundPetal {
  const _GroundPetal({
    required this.x,
    required this.y,
    required this.rot,
    required this.size,
    required this.squash,
    required this.variant,
    required this.color,
    required this.alpha,
    required this.delay,
    required this.blur,
    required this.highlight,
  });

  final double x;
  final double y;
  final double rot;
  final double size;
  final double squash;
  final int variant;
  final Color color;
  final double alpha;
  final double delay;
  final double blur;
  final bool highlight;
}

class _Spore {
  const _Spore({
    required this.x,
    required this.y,
    required this.rise,
    required this.phase,
    required this.size,
    required this.color,
    required this.twinkle,
    required this.sway,
  });

  final double x;
  final double y;
  final double rise;
  final double phase;
  final double size;
  final Color color;
  final double twinkle;
  final double sway;
}

class _BurstPetal {
  const _BurstPetal({
    required this.angle,
    required this.speed,
    required this.size,
    required this.spin,
    required this.delay,
    required this.color,
    required this.variant,
    required this.upward,
  });

  final double angle;
  final double speed;
  final double size;
  final double spin;
  final double delay;
  final Color color;
  final int variant;
  final double upward;
}

abstract final class _PetalField {
  static List<_AirPetal> buildAir() {
    final rng = math.Random(0x7E4A11);
    final colors = <Color>[
      _Pal.petal,
      _Pal.petalGlow,
      _Pal.petalDeep,
      _Pal.petal,
      _Pal.goldBright,
    ];
    final list = <_AirPetal>[];
    // Helix petals rising and falling around the figure.
    for (var i = 0; i < 44; i++) {
      list.add(
        _AirPetal(
          angle: rng.nextDouble() * math.pi * 2,
          radius: 0.10 + rng.nextDouble() * 0.34,
          baseY: 0.56 + rng.nextDouble() * 0.30,
          phase: rng.nextDouble(),
          speed: 0.8 + rng.nextDouble() * 0.55,
          size: 0.0070 + rng.nextDouble() * 0.0130,
          spin: (rng.nextDouble() - 0.5) * 3.2,
          variant: rng.nextInt(4),
          color: colors[rng.nextInt(colors.length)],
          alpha: 0.60 + rng.nextDouble() * 0.40,
          helix: true,
          blur: rng.nextDouble() < 0.4 ? 0.8 + rng.nextDouble() * 1.2 : 0,
          near: false,
        ),
      );
    }
    // Ambient drifters across the whole frame, split by depth.
    for (var i = 0; i < 38; i++) {
      final near = i < 12;
      list.add(
        _AirPetal(
          angle: rng.nextDouble() * math.pi * 2,
          radius: near
              ? 0.30 + rng.nextDouble() * 0.34
              : 0.10 + rng.nextDouble() * 0.40,
          baseY: 0.14 + rng.nextDouble() * 0.64,
          phase: rng.nextDouble(),
          speed: 0.25 + rng.nextDouble() * 0.7,
          size: near
              ? 0.022 + rng.nextDouble() * 0.030
              : 0.0040 + rng.nextDouble() * 0.0080,
          spin: (rng.nextDouble() - 0.5) * 2.4,
          variant: rng.nextInt(4),
          color: colors[rng.nextInt(colors.length)],
          alpha: near
              ? 0.35 + rng.nextDouble() * 0.30
              : 0.52 + rng.nextDouble() * 0.40,
          helix: false,
          blur: near
              ? 3.5 + rng.nextDouble() * 5.5
              : (rng.nextDouble() < 0.4 ? 1.2 : 0),
          near: near,
        ),
      );
    }
    return list;
  }

  static List<_GroundPetal> buildGround() {
    final rng = math.Random(0xBADA55);
    final palette = <Color>[
      _Pal.petal,
      _Pal.petalGlow,
      _Pal.petalDeep,
      _Pal.goldBright,
      _Pal.petal,
      _Pal.gold,
    ];
    final list = <_GroundPetal>[];
    for (var i = 0; i < 96; i++) {
      final a = rng.nextDouble() * math.pi * 2;
      final r = math.pow(rng.nextDouble(), 0.6).toDouble();
      final ex = math.cos(a) * r;
      final ey = math.sin(a) * r;
      list.add(
        _GroundPetal(
          x: 0.5 + ex * 0.50,
          y: 0.940 + ey * 0.075 + (rng.nextDouble() - 0.5) * 0.012,
          rot: rng.nextDouble() * math.pi * 2,
          size: (0.014 + rng.nextDouble() * 0.022) * (1.15 - r * 0.25),
          squash: 0.42 + rng.nextDouble() * 0.30,
          variant: rng.nextInt(4),
          color: palette[rng.nextInt(palette.length)],
          alpha: 0.65 + rng.nextDouble() * 0.35,
          delay: 0.05 + r * 0.42 + rng.nextDouble() * 0.16,
          blur: 0.12 + r * 0.70,
          highlight: rng.nextDouble() < 0.35,
        ),
      );
    }
    list.sort((a, b) => a.y.compareTo(b.y));
    return list;
  }

  static List<_Spore> buildSpores() {
    final rng = math.Random(0x5EEDF00);
    final colors = <Color>[
      _Pal.goldBright,
      _Pal.petalGlow,
      _Pal.jade,
      _Pal.gold,
      _Pal.moon,
    ];
    return List<_Spore>.generate(46, (i) {
      return _Spore(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        rise: 0.020 + rng.nextDouble() * 0.055,
        phase: rng.nextDouble(),
        size: 0.9 + rng.nextDouble() * 2.2,
        color: colors[rng.nextInt(colors.length)],
        twinkle: 0.8 + rng.nextDouble() * 2.4,
        sway: 0.010 + rng.nextDouble() * 0.030,
      );
    });
  }

  static List<_BurstPetal> buildBurst() {
    final rng = math.Random(0xC0FFEE);
    final colors = <Color>[
      _Pal.petal,
      _Pal.petalGlow,
      _Pal.petalDeep,
      _Pal.goldBright,
      _Pal.gold,
    ];
    return List<_BurstPetal>.generate(92, (i) {
      final a = rng.nextDouble() * math.pi * 2;
      return _BurstPetal(
        angle: a,
        speed: 0.32 + rng.nextDouble() * 0.55,
        size: 0.010 + rng.nextDouble() * 0.020,
        spin: (rng.nextDouble() - 0.5) * 4.0,
        delay: rng.nextDouble() * 0.35,
        color: colors[rng.nextInt(colors.length)],
        variant: rng.nextInt(4),
        upward: -0.55 - rng.nextDouble() * 0.45,
      );
    });
  }
}

class ChangEPetalsPainter extends CustomPainter {
  ChangEPetalsPainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  static final List<_AirPetal> _air = _PetalField.buildAir();
  static final List<_GroundPetal> _ground = _PetalField.buildGround();
  static final List<_Spore> _spores = _PetalField.buildSpores();
  static final List<_BurstPetal> _burst = _PetalField.buildBurst();

  static final Map<int, MaskFilter> _blurCache = <int, MaskFilter>{};

  MaskFilter _blur(int key, double sigma) =>
      _blurCache.putIfAbsent(
        (key * 100000 + (sigma * 100).round()),
        () => MaskFilter.blur(BlurStyle.normal, sigma),
      );

  @override
  void paint(Canvas canvas, Size size) {
    final l = ChangELayout.of(size);
    final t = _sceneSeconds(animation.value);
    final appear = _easeOutCubic(_span(t, 0.45, 1.9));
    if (appear <= 0) return;
    final cam = ChangECamera.of(l, t);
    canvas.save();
    cam.apply(canvas, depth: 1.22);
    _paintGround(canvas, l, t, appear);
    _paintAir(canvas, l, t, appear);
    _paintSpores(canvas, l, t, appear);
    _paintBurst(canvas, l, t);
    canvas.restore();
  }

  void _paintGround(Canvas canvas, ChangELayout l, double t, double appear) {
    final w = l.w;
    final h = l.h;
    final paint = Paint();
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.06
      ..blendMode = BlendMode.plus;
    for (final p in _ground) {
      final local = _span(appear, p.delay, math.min(1.0, p.delay + 0.5));
      if (local <= 0) continue;
      final pop = _easeOutCubic(local) * (1 + 0.14 * math.sin(local * math.pi));
      final a = p.alpha * _smooth(local) * 0.9;
      if (a <= 0.01) continue;
      final scale = p.size * l.shortest * pop;
      final pos = Offset(p.x * w, p.y * h);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.rot + local * 0.35);
      canvas.scale(scale, scale * p.squash);
      paint.color = _alpha(p.color, a);
      if (p.blur > 0.02) {
        paint.maskFilter = _blur(1, p.blur * l.uiScale);
      } else {
        paint.maskFilter = null;
      }
      canvas.drawPath(_PetalShapes.variants[p.variant], paint);
      if (p.highlight) {
        rimPaint
          ..maskFilter = paint.maskFilter
          ..color = _alpha(_Pal.petalGlow, a * 0.30);
        canvas.drawPath(_PetalShapes.variants[p.variant], rimPaint);
      }
      canvas.restore();
    }
    paint.maskFilter = null;
    rimPaint.maskFilter = null;
  }

  void _paintAir(Canvas canvas, ChangELayout l, double t, double appear) {
    final paint = Paint();
    final w = l.w;
    final h = l.h;
    final figureCenter = l.figureCenter;
    for (final p in _air) {
      final Offset pos;
      if (p.helix) {
        final u = ((t - 2.0) / 7.8 + p.phase) % 1.0;
        final rise = math.pow(math.sin(math.pi * u), 1.2).toDouble();
        final ang = p.angle + u * math.pi * 2 * p.speed;
        final rad = p.radius * l.shortest * (1 - 0.24 * rise);
        pos = Offset(
          l.cx + math.cos(ang) * rad,
          l.hemY -
              h * 0.012 -
              rise * h * 0.52 +
              math.sin(t * 1.2 + p.phase * 7.1) * 4 * l.uiScale,
        );
      } else {
        final ang = p.angle + t * 0.16 * p.speed;
        final rad = p.radius * w;
        pos = Offset(
          l.cx +
              math.cos(ang) * rad +
              math.sin(t * 0.7 + p.phase * 5.3) * 9 * l.uiScale,
          p.baseY * h -
              ((t * 0.004 * p.speed + p.phase) % 0.06) * h +
              math.sin(t * 0.55 + p.phase * 5.1) * 7 * l.uiScale,
        );
      }
      // Keep the near-camera petals from stacking on the painted face.
      if (p.near && pos.dy < l.artRect.top + l.artRect.height * 0.35 &&
          (pos.dx - l.cx).abs() < l.artRect.width * 0.28) {
        continue;
      }
      final scale = p.size * l.shortest;
      if (scale <= 0.15) continue;
      final twinkle = 0.72 + 0.28 * math.sin(t * 1.4 + p.phase * 8.7).abs();
      final alpha = p.alpha * appear * twinkle;
      if (alpha <= 0.02) continue;
      paint.color = _alpha(p.color, alpha);
      if (p.blur > 0.01) {
        paint.maskFilter = _blur(p.near ? 4 : 2, p.blur * l.uiScale);
      } else {
        paint.maskFilter = null;
      }
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.spin * t + p.phase * 6.28);
      canvas.scale(
        scale,
        scale * (0.62 + 0.38 * math.sin(t * 2 + p.phase * 9).abs()),
      );
      canvas.drawPath(_PetalShapes.variants[p.variant], paint);
      canvas.restore();
      if (p.near && p.blur > 1.6) {
        paint.maskFilter = null;
        paint.blendMode = BlendMode.plus;
        paint.color = _alpha(p.color, alpha * 0.16);
        canvas.drawCircle(pos, scale * 1.5, paint);
        paint.blendMode = BlendMode.srcOver;
      }
    }
    paint.maskFilter = null;
    // Soft bloom behind the figure's chest to help her read against the stage.
    _glow(
      canvas,
      figureCenter,
      l.artRect.height * 0.30,
      _Pal.petalGlow,
      0.02 * appear,
    );
  }

  void _paintSpores(Canvas canvas, ChangELayout l, double t, double appear) {
    final paint = Paint()..blendMode = BlendMode.plus;
    for (final s in _spores) {
      final cycle = (t * s.rise + s.phase) % 1.0;
      final y = (s.y - cycle * 0.90) * l.h;
      final x =
          (s.x + math.sin(t * 0.4 + s.phase * 6.3) * s.sway) * l.w;
      if (y < -l.h * 0.02 || y > l.h * 1.02) continue;
      final twinkle = math
          .pow(0.5 + 0.5 * math.sin(t * s.twinkle + s.phase * 11.0), 3)
          .toDouble();
      final a = appear * (0.10 + 0.55 * twinkle);
      if (a <= 0.02) continue;
      paint.color = _alpha(s.color, a);
      final r = s.size * l.uiScale;
      canvas.drawCircle(Offset(x, y), r, paint);
      if (s.size > 2.0) {
        canvas.drawCircle(
          Offset(x, y),
          r * 2.6,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              Offset(x, y),
              r * 2.6,
              <Color>[_alpha(s.color, a * 0.25), _alpha(s.color, 0)],
            ),
        );
      }
    }
  }

  void _paintBurst(Canvas canvas, ChangELayout l, double t) {
    final u = _span(
      t,
      ChangETimeline.climaxStart - 0.05,
      ChangETimeline.climaxEnd + 0.35,
    );
    if (u <= 0 || u >= 1) return;
    final origin = Offset(l.cx, l.figureCenterY - l.artRect.height * 0.06);
    final paint = Paint()..style = PaintingStyle.fill;
    for (final b in _burst) {
      final local = _span(u, b.delay, 1.0);
      if (local <= 0) continue;
      final e = _easeOutQuint(local);
      final dir = Offset(math.cos(b.angle), math.sin(b.angle) * 0.9);
      final travel = (0.14 + b.speed * 0.86) * l.w * e;
      final pos = origin +
          dir * travel +
          Offset(0, b.upward * l.h * 0.28 * e + e * e * l.h * 0.05);
      final scale = b.size * l.shortest * (0.55 + 1.5 * e);
      final alpha = math.pow(1 - local, 0.7).toDouble() * 0.95;
      if (alpha <= 0.02) continue;
      paint.color = _alpha(b.color, alpha);
      paint.maskFilter = local > 0.15
          ? _blur(5, (1.5 + 5.5 * e) * l.uiScale)
          : null;
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(b.angle + b.spin * local * 2.0);
      canvas.scale(scale * (1 + 1.1 * e), scale * (0.85 + 0.3 * e));
      canvas.drawPath(_PetalShapes.variants[b.variant], paint);
      canvas.restore();
    }
    paint.maskFilter = null;
  }

  @override
  bool shouldRepaint(covariant ChangEPetalsPainter oldDelegate) =>
      oldDelegate.animation != animation;
}

// =============================================================================
// OVERLAY — climax bloom, colour grade, gold sweep, title scrim and sparkles.
// =============================================================================
class ChangEOverlayPainter extends CustomPainter {
  ChangEOverlayPainter(this.animation, {this.showTitle = true})
      : super(repaint: animation);

  final Animation<double> animation;
  final bool showTitle;

  static final List<List<double>> _titleSparkles = _buildSparkles();

  static List<List<double>> _buildSparkles() {
    final rng = math.Random(0xF1A17E);
    return List<List<double>>.generate(40, (i) {
      return <double>[
        rng.nextDouble(),
        0.72 + rng.nextDouble() * 0.24,
        rng.nextDouble(),
      ];
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final l = ChangELayout.of(size);
    final t = _sceneSeconds(animation.value);
    final flash = _climaxFlash(t);
    final finale = _finaleGlow(t);
    final artReveal = _figureReveal(t);

    // ---- reveal bloom while the painting materialises
    final revealPulse = _span(t, ChangETimeline.artStart - 0.1, ChangETimeline.artEnd + 0.3);
    if (revealPulse > 0 && revealPulse < 1) {
      final strength =
          math.sin(math.pi * revealPulse).clamp(0.0, 1.0) * 0.5;
      _glow(
        canvas,
        Offset(l.cx, l.artRect.top + l.artRect.height * 0.34),
        l.artRect.height * 0.52,
        _Pal.goldBright,
        strength * 0.26,
      );
    }

    // ---- climax bloom flare
    if (flash > 0.002) {
      final cy = l.artRect.top + l.artRect.height * 0.30;
      _glow(canvas, Offset(l.cx, cy), l.w * 0.44, _Pal.silk, 0.22 * flash);
      _glow(canvas, Offset(l.cx, cy), l.w * 0.20, _Pal.goldBright, 0.28 * flash);
      _glow(
        canvas,
        Offset(l.cx, cy + l.artRect.height * 0.28),
        l.w * 0.30,
        _Pal.petalGlow,
        0.14 * flash,
      );
      // short anamorphic streak
      canvas.save();
      canvas.translate(l.cx, cy);
      canvas.scale(1, 0.030);
      _glow(canvas, Offset.zero, l.w * 0.52, _Pal.moon, 0.13 * flash);
      canvas.restore();
      // gentle exposure lift, warmed rather than washed white
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = _alpha(_Pal.silk, 0.026 * flash),
      );
    }

    // ---- colour grade: cool top, warm gold/silk lower third.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.softLight
        ..shader = ui.Gradient.linear(
          Offset(0, 0),
          Offset(0, l.h),
          <Color>[
            _alpha(_Pal.indigo, 0.6),
            const Color(0x00000000),
            _alpha(_mix(_Pal.gold, _Pal.petalGlow, 0.35), 0.38),
          ],
          <double>[0.0, 0.56, 1.0],
        ),
    );

    // ---- finale gold light sweep across the frame
    final sweep = _span(t, 12.42, 13.45);
    if (sweep > 0 && sweep < 1) {
      final bandWidth = l.w * 0.62;
      final travel = (sweep * 1.9 - 0.55) * l.w;
      canvas.save();
      canvas.translate(l.cx, l.h * 0.52);
      canvas.rotate(-0.42);
      final rect =
          Rect.fromLTWH(-l.w * 1.4 + travel, -l.h, bandWidth, l.h * 2.4);
      canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(rect.left, 0),
            Offset(rect.right, 0),
            <Color>[
              _alpha(_Pal.gold, 0.0),
              _alpha(_Pal.goldBright, 0.22 * math.sin(math.pi * sweep)),
              _alpha(_Pal.gold, 0.0),
            ],
            <double>[0.0, 0.5, 1.0],
          ),
      );
      canvas.restore();
    }

    // ---- warm gold glow behind the title block
    if (showTitle && finale > 0) {
      _floorGlow(
        canvas,
        Offset(l.cx, l.h * 0.90),
        l.w * 0.64,
        0.5,
        _Pal.gold,
        0.10 * finale,
      );
    }

    // ---- title scrim: the bottom ~22 % goes dark so the type reads cleanly
    if (showTitle) {
      final scrimTop = l.h * 0.76;
      canvas.drawRect(
        Rect.fromLTWH(0, scrimTop, l.w, l.h - scrimTop),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, scrimTop),
            Offset(0, l.h),
            <Color>[
              _alpha(Colors.black, 0.0),
              _alpha(Colors.black, 0.50),
              _alpha(Colors.black, 0.86),
              _alpha(Colors.black, 0.95),
            ],
            <double>[0.0, 0.28, 0.72, 1.0],
          ),
      );
      // A warm pool of candle-light behind the title block.
      _floorGlow(
        canvas,
        Offset(l.cx, l.h * 0.99),
        l.w * 0.52,
        0.28,
        _Pal.gold,
        0.05 + 0.07 * finale,
      );
    }

    // ---- finale gold sparkles around the title
    if (showTitle && finale > 0.02) {
      _paintSparkles(canvas, l, t, finale);
    }

    // ---- warm rim light: top-left cool, bottom warm (unifies art + stage)
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(0, 0),
          Offset(l.w * 0.7, l.h * 0.55),
          <Color>[
            _alpha(_Pal.moonCool, 0.030 * (0.4 + artReveal)),
            _alpha(_Pal.moonCool, 0.0),
          ],
        ),
    );
  }

  void _paintSparkles(Canvas canvas, ChangELayout l, double t, double finale) {
    final paint = Paint()..blendMode = BlendMode.plus;
    for (final s in _titleSparkles) {
      final phase = s[2];
      final twinkle = math
          .pow(0.5 + 0.5 * math.sin(t * (1.4 + phase * 2.4) + phase * 11.0), 3)
          .toDouble();
      final a = finale * twinkle * (0.25 + phase * 0.55);
      if (a <= 0.02) continue;
      final size = (0.7 + phase * 2.0) * l.uiScale;
      paint.color = _alpha(_Pal.goldBright, a);
      canvas.drawCircle(Offset(s[0] * l.w, s[1] * l.h), size, paint);
    }
  }

  @override
  bool shouldRepaint(covariant ChangEOverlayPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.showTitle != showTitle;
}
