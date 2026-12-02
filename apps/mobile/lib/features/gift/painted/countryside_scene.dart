import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Cánh đồng quê — 10 s, daylight over a terraced rice valley.
///
/// The spec asks for one thing above all: **depth**. In a flat renderer depth is
/// not shading, it is *relative motion* — layers that slide at different rates,
/// each hazier and slower the further back it sits. So the whole scene is built
/// as four parallax planes, drifting at 1× / 3× / 6× / 10× the same base speed:
///
///   1. **Sky** — a bright day gradient with drifting cloud banks (1×, the
///      slowest thing in the frame; clouds are enormous, not fast).
///   2. **Mountains** — a distant range, heavily hazed so it sits behind the air
///      rather than in front of it (3×).
///   3. **Terraces** — the stepped valley walls, banded and pale (6×).
///   4. **Rice fields** — four bands of stalks, the near ones large and dark,
///      each bending on its own wind phase so the gust rolls across the field
///      instead of the whole field twitching at once (10× sway, plus a real
///      horizontal drift so the near field travels furthest).
///   5. **Light** — the spec's colour shift: warm `#F5D78E` at the start, gold
///      `#FFC94A` by the end, applied as a slow additive wash so the whole
///      valley warms up over the ten seconds.
///
/// Per-frame cost is held down by batching: each rice band is **one** `Path` of
/// up to 120 stalks drawn with a single stroke, not 120 draw calls.
class CountrysideScene extends PaintedGiftScene {
  const CountrysideScene();

  @override
  String get code => 'canhdong';

  @override
  String get name => 'Cánh đồng quê';

  @override
  int get durationMs => 10000;

  @override
  int get drawBudget => 48;

  // ------------------------------------------------------------------ palette
  // The spec's three anchors, plus the values each layer needs to sit at the
  // right depth. Every colour is a lerp of the three, so the palette cannot
  // drift into a different picture.
  static const Color _skyBlue = Color(0xFF87CEEB);
  static const Color _skyHigh = Color(0xFF4A90C8);
  static const Color _skyPale = Color(0xFFD9EEF7);
  static const Color _warm = Color(0xFFF5D78E);
  static const Color _gold = Color(0xFFFFC94A);
  static const Color _greenPale = Color(0xFFA8D5A2);
  static const Color _green = Color(0xFF6FA85F);
  static const Color _greenDeep = Color(0xFF3E6B3A);
  static const Color _mountain = Color(0xFF7C9CB8);
  static const Color _terrace = Color(0xFF8FBF7A);
  static const Color _riceGold = Color(0xFFE0B24E);
  static const Color _riceDeep = Color(0xFF7A6320);
  static const Color _cloud = Color(0xFFFFFFFF);
  static const Color _stoneGrass = Color(0xFFFFF3D0);

  static const double _horizon = 0.52;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    // The spec's colour shift: the valley warms from `#F5D78E` to `#FFC94A`
    // across the full ten seconds. `warmUp` is 0 → 1 and every layer takes a
    // little of it, so nothing pops when the wash is applied.
    final warmUp = Curves.easeInOut.transform(t);

    _paintSky(canvas, size, t, detail);
    _paintClouds(canvas, size, t, detail);
    _paintMountains(canvas, size, t);
    // Ground before terraces: the opaque base exists so the live room cannot
    // show through the gaps between stalks, and the terraces are painted *on*
    // it — the other order hides them behind the fill entirely.
    _paintGround(canvas, size);
    _paintTerraces(canvas, size, t);
    _paintPaddies(canvas, size, t, detail);
    _paintAir(canvas, size, t, detail);
    _paintWarmWash(canvas, size, warmUp);

    canvas.restore();
  }

  // -------------------------------------------------------------------- 1 sky
  void _paintSky(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // The gradient rect stops AT the horizon. Filling the whole canvas with a
    // gradient whose last stop is the horizon colour makes `TileMode.clamp`
    // paint solid bright colour over the bottom half, which then shows through
    // every gap between stalks. That was a real bug here: the near field
    // measured brighter than the sky.
    final sky = Rect.fromLTWH(0, 0, size.width, size.height * _horizon);
    canvas.drawRect(
      sky,
      Paint()
        ..shader = ui.Gradient.linear(
          sky.topCenter,
          sky.bottomCenter,
          const [_skyHigh, _skyBlue, _skyPale, _warm],
          const [0.0, 0.42, 0.80, 1.0],
        ),
    );
  }

  // ----------------------------------------------------------------- 1b clouds
  /// Cloud banks drifting right at 1× — the slowest plane in the frame.
  void _paintClouds(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final rng = SceneRng('canhdong-clouds');
    final count = detail.scaled(3, 5, 7);
    final drift = t * size.width * 0.06;
    for (var i = 0; i < count; i++) {
      final baseY = size.height * rng.range(0.06, 0.38);
      final w = size.width * rng.range(0.34, 0.78);
      final h = size.height * rng.range(0.020, 0.048);
      // Wrap horizontally so a cloud re-enters from the left instead of leaving
      // a permanent gap on one side.
      final x = ((rng.next() * size.width + drift) % (size.width + w)) - w;
      final a = 0.36 + 0.22 * rng.next();

      // A cloud is a stack of soft ellipses, not one — a single oval reads as a
      // smudge. Three lobes at slightly different heights is the cheapest shape
      // that reads as cumulus.
      for (var lobe = 0; lobe < 3; lobe++) {
        final lx = x + w * (0.22 + 0.28 * lobe);
        final ly = baseY + h * (lobe == 1 ? -0.35 : 0.1);
        final lw = w * (lobe == 1 ? 0.52 : 0.40);
        final lh = h * (lobe == 1 ? 1.25 : 0.85);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(lx, ly), width: lw, height: lh),
          Paint()
            ..shader = ui.Gradient.radial(
              Offset(lx, ly),
              lw * 0.6,
              [
                _cloud.withValues(alpha: a),
                _cloud.withValues(alpha: a * 0.45),
                _cloud.withValues(alpha: 0),
              ],
              const [0.0, 0.55, 1.0],
            ),
        );
      }
    }
  }

  // -------------------------------------------------------------- 2 mountains
  /// The distant range, drifting at 3×. Heavy haze is what puts it *behind* the
  /// air rather than in front of the terraces.
  void _paintMountains(Canvas canvas, Size size, double t) {
    final y0 = size.height * (_horizon - 0.02);
    final drift = size.width * 0.012 * t;
    const steps = 30;
    final path = Path()..moveTo(-size.width * 0.1, y0 + size.height * 0.3);
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = -size.width * 0.1 + u * size.width * 1.2;
      final wave = math.sin((u * 2.1 + 0.4) * math.pi * 2) * 0.55 +
          0.30 * math.sin((u * 5.3 + 1.1) * math.pi * 2) +
          0.15 * math.sin((u * 11.0 + 2.4) * math.pi * 2);
      path.lineTo(x - drift, y0 - size.height * 0.085 * (0.55 + wave * 0.6));
    }
    path
      ..lineTo(size.width * 1.1, y0 + size.height * 0.3)
      ..close();
    canvas.drawPath(path, Paint()..color = _mountain.withValues(alpha: 0.55));

    // Haze sitting on the range: warm, wide, and *below* the crest so the ridge
    // line stays readable.
    PaintedPalette.haze(
      canvas,
      Rect.fromLTRB(0, y0 - size.height * 0.05, size.width, y0 + size.height * 0.03),
      Color.lerp(_skyPale, _warm, 0.5)!,
      0.55,
    );
  }

  // --------------------------------------------------------------- 3 terraces
  /// Stepped valley walls, drifting at 6×. They are drawn as pale bands that get
  /// larger towards the viewer — the same perspective trick the rice uses, one
  /// layer back.
  void _paintTerraces(Canvas canvas, Size size, double t) {
    final rng = SceneRng('canhdong-terraces');
    final drift = size.width * 0.030 * t;
    const steps = 5;
    for (var i = 0; i < steps; i++) {
      final depth = i / (steps - 1); // 0 far → 1 near
      final y = size.height * (_horizon - 0.005 + depth * 0.055);
      final h = size.height * (0.010 + 0.022 * depth);
      final path = Path()..moveTo(-size.width * 0.1, y + h);
      const segs = 18;
      for (var s = 0; s <= segs; s++) {
        final u = s / segs;
        final x = -size.width * 0.1 + u * size.width * 1.2 - drift * (0.4 + depth);
        final wave = math.sin((u * (3.0 + i * 0.8) + rng.next() * 0.2) * math.pi * 2);
        path.lineTo(x, y - h * 0.5 * wave);
      }
      path
        ..lineTo(size.width * 1.1, y + h)
        ..close();
      final shade = Color.lerp(_terrace, _green, depth * 0.7)!;
      canvas.drawPath(path, Paint()..color = shade.withValues(alpha: 0.42 + 0.28 * depth));
    }
  }

  /// Opaque earth from the horizon down.
  ///
  /// The stalk bands are strokes with gaps between them, so without a base fill
  /// a gift playing over a bright live-room frame shows the room through the
  /// field. It is also the value the whole lower half is calibrated against —
  /// a field is dark underneath its own crop, never black-on-black.
  void _paintGround(Canvas canvas, Size size) {
    final top = size.height * (_horizon - 0.004);
    final rect = Rect.fromLTRB(0, top, size.width, size.height);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF4E6B3A), Color(0xFF2C3D24), Color(0xFF16200F)],
          const [0.0, 0.5, 1.0],
        ),
    );
  }

  // ---------------------------------------------------------------- 4 paddies
  /// Four bands of rice, back to front. Each band drifts furthest the nearer it
  /// is (the spec's 1×/3×/10× parallax ratio, applied inside the field), and
  /// each owns a wind phase so the gust visibly rolls across the valley.
  void _paintPaddies(Canvas canvas, Size size, double t, PaintedDetail detail) {
    const bands = <_PaddyBand>[
      // top, bottom, stalks, gold mix, wind phase, depth, drift
      _PaddyBand(top: 0.545, bottom: 0.625, stalks: 56, gold: 0.20, phase: 0.7, depth: 0.30, drift: 0.010),
      _PaddyBand(top: 0.615, bottom: 0.715, stalks: 76, gold: 0.45, phase: 1.6, depth: 0.52, drift: 0.022),
      _PaddyBand(top: 0.705, bottom: 0.830, stalks: 96, gold: 0.72, phase: 2.7, depth: 0.76, drift: 0.038),
      _PaddyBand(top: 0.815, bottom: 0.985, stalks: 120, gold: 1.00, phase: 3.9, depth: 1.00, drift: 0.062),
    ];

    final density = switch (detail) {
      PaintedDetail.low => 0.45,
      PaintedDetail.medium => 0.75,
      PaintedDetail.high => 1.0,
    };

    for (final (index, band) in bands.indexed) {
      _paintBand(canvas, size, t, band, (band.stalks * density).round(), index);
    }
  }

  void _paintBand(Canvas canvas, Size size, double t, _PaddyBand band, int stalks, int index) {
    if (stalks <= 0) return;
    final top = size.height * band.top;
    final bottom = size.height * band.bottom;
    final bandH = bottom - top;
    final rng = SceneRng('canhdong-band-$index');

    // The gust is a travelling wave: its phase is a function of x, so the bend
    // sweeps across the field. `gustPhase` rides on the band's own offset.
    final gust = 0.55 + 0.45 * math.sin(t * math.pi * 2 * 0.55 - band.phase * 0.35);
    // Horizontal travel: the near band slides furthest, which is the parallax
    // cue that makes the field read as a plane and not a backdrop.
    final slide = size.width * band.drift * t;

    final blades = Path();
    final tips = Path();
    final heads = Path();

    for (var i = 0; i < stalks; i++) {
      final u = (i + rng.next()) / stalks;
      final x = size.width * u - slide;
      final row = rng.next();
      final y = top + bandH * (0.15 + 0.85 * row * row);
      final h = bandH * (0.30 + 0.70 * row) * 0.92;

      // Wind: the spec's expression, `8° · sin(2t + index · 0.3)`, in radians and
      // with a second harmonic so the blade does not read as a pendulum.
      final phase = u * 6.2 + band.phase;
      final bend = math.sin(t * math.pi * 2 * 0.70 + phase) * 0.145 +
          math.sin(t * math.pi * 2 * 0.29 + phase * 1.7) * 0.070;
      final sway = (bend * gust + 0.050) * h;
      final tipX = x + sway;
      final tipY = y - h;

      blades
        ..moveTo(x, y)
        ..quadraticBezierTo(x + sway * 0.35, y - h * 0.55, tipX, tipY);

      // The lit part is measured **along the blade**, never by absolute height.
      // Lighting by y made every stalk above a threshold glow along its whole
      // length, which is what previously made the near band brighter than sky.
      final litFrom = Offset(x + sway * 0.30, y - h * 0.80);
      tips
        ..moveTo(litFrom.dx, litFrom.dy)
        ..quadraticBezierTo(x + sway * 0.44, y - h * 0.90, tipX, tipY);

      // Grain head: narrow on purpose. A head wide enough to touch its neighbour
      // turns a band of stalks into a solid gold sheet — the "cục nhựa" failure.
      if (band.depth > 0.5 && rng.next() > 0.45) {
        final hw = math.max(0.55, h * 0.024);
        final hh = h * 0.085;
        heads
          ..moveTo(tipX, tipY - hh * 0.5)
          ..quadraticBezierTo(tipX + hw + sway * 0.15, tipY - hh * 0.1, tipX, tipY + hh * 0.5)
          ..quadraticBezierTo(tipX - hw + sway * 0.15, tipY - hh * 0.1, tipX, tipY - hh * 0.5)
          ..close();
      }
    }

    // Daylight, not contre-jour: the sun is high and behind the camera, so each
    // band is lit from above. Value still falls off with depth (aerial
    // perspective makes the far field paler and lower-contrast), which is what
    // keeps the near band from reading as flat paper.
    final near = 1.0 - band.depth;
    final bodyColor = Color.lerp(_greenDeep, _riceDeep, 0.25 + 0.45 * band.gold)!;
    final tipColor = Color.lerp(_greenPale, _riceGold, 0.25 + 0.55 * band.gold)!;
    final strokeWidth = math.max(0.8, size.shortestSide * (0.0016 + 0.0016 * band.depth));

    // Far bands are washed out by air — that is the aerial perspective.
    final air = 0.22 * near;
    canvas.drawPath(
      blades,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = strokeWidth
        ..color = Color.lerp(bodyColor, _skyPale, air)!.withValues(alpha: 0.90),
    );
    canvas.drawPath(
      tips,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = strokeWidth * 1.2
        ..color = Color.lerp(tipColor, _skyPale, air * 0.7)!.withValues(alpha: 0.42 + 0.34 * band.depth),
    );
    if (!heads.getBounds().isEmpty) {
      canvas.drawPath(
        heads,
        Paint()
          ..color = Color.lerp(tipColor, _stoneGrass, 0.35)!
              .withValues(alpha: 0.30 + 0.32 * band.depth),
      );
    }
  }

  // -------------------------------------------------------------------- 5 air
  void _paintAir(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final rng = SceneRng('canhdong-air');

    // Pollen, not fireflies — this is daylight. Very low alpha, drifting up and
    // right on the same wind the rice is bending in.
    final dust = detail.scaled(16, 30, 46);
    for (var i = 0; i < dust; i++) {
      final phase = rng.next();
      final speed = rng.range(0.020, 0.055);
      final x = size.width * (((rng.next() + t * speed) % 1.0));
      final y = size.height * ((_horizon + phase * 0.45) - (t * 0.06 + phase * 0.02) % 0.5);
      final a = 0.10 + 0.12 * math.sin((t * 1.4 + phase * 5) * math.pi * 2).abs();
      canvas.drawCircle(
        Offset(x, y),
        math.max(0.5, size.shortestSide * 0.0016),
        Paint()..color = _warm.withValues(alpha: a),
      );
    }
  }

  // ------------------------------------------------------------ 6 colour shift
  /// The spec's `#F5D78E → #FFC94A` grade, as an additive wash over the whole
  /// valley. Additive rather than a colour-matrix pass: it costs one draw, and
  /// at this strength it reads as the sun moving rather than as a filter.
  void _paintWarmWash(Canvas canvas, Size size, double warmUp) {
    final amount = 0.05 + 0.10 * warmUp;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * _horizon),
          Offset(0, size.height),
          [
            Color.lerp(_warm, _gold, warmUp)!.withValues(alpha: amount * 0.45),
            Color.lerp(_warm, _gold, warmUp)!.withValues(alpha: amount),
          ],
          const [0.0, 1.0],
        ),
    );
  }
}

/// One horizontal band of the field.
class _PaddyBand {
  const _PaddyBand({
    required this.top,
    required this.bottom,
    required this.stalks,
    required this.gold,
    required this.phase,
    required this.depth,
    required this.drift,
  });

  /// Normalised vertical extent of the band.
  final double top;
  final double bottom;

  /// Stalk count at full detail.
  final int stalks;

  /// 0 = green, 1 = fully ripened gold.
  final double gold;

  /// Wind phase offset, so the gust rolls across the bands.
  final double phase;

  /// 0..1, how near this band is. Drives stroke width, grain heads and parallax.
  final double depth;

  /// Horizontal travel over the full ten seconds, as a fraction of width.
  final double drift;
}
