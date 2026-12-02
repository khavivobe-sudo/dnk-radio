import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// Cầu vồng nguyện ước — 129 💎 rare, 8 s.
///
/// Composition: storm clouds part (they slide outwards and fade), a seven-band
/// rainbow arc draws itself on (sweep angle grows, with each band slightly
/// offset), then gold wish-sparks rise from both feet of the arc and a soft
/// halo blooms behind it.
///
/// The rainbow is drawn with several stroked arcs of decreasing radius rather
/// than a single Shader arc: stacking strokes is what keeps the colour bands
/// crisp (a linear gradient across a stroked arc produces muddy transitions
/// exactly at the band edges).
class RainbowWishScene extends PaintedGiftScene {
  const RainbowWishScene();

  @override
  String get code => 'cauvong';

  @override
  String get name => 'Cầu vồng nguyện ước';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 40;

  // ------------------------------------------------------------------ palette
  static const Color _skyTop = Color(0xFF4A5B7A);
  static const Color _skyMid = Color(0xFF7E93AC);
  static const Color _skyLow = Color(0xFFB9C7D2);
  static const Color _cloudDark = Color(0xFF3A4658);
  static const Color _cloudLight = Color(0xFFDDE6EE);
  static const Color _gold = Color(0xFFFFD86B);

  /// Red → violet. Deliberately not pure primaries: the violet end is lifted and
  /// the green is slightly olive so the arc looks painted, not like a test card.
  static const List<Color> _bands = <Color>[
    Color(0xFFFF6B5E),
    Color(0xFFFF9E4A),
    Color(0xFFFFD24D),
    Color(0xFF7FD98B),
    Color(0xFF5EC9E8),
    Color(0xFF7B8BE8),
    Color(0xFFB07BE8),
  ];

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Defensive: a 0x0 or NaN canvas makes every normalised division produce
    // NaN, and drawCircle(NaN) throws in debug — which would take the live
    // room down mid-gift. Nothing meaningful to paint at that size anyway.
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final rng = SceneRng(code);
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(
      Offset.zero & size,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );

    _paintSkyClearing(canvas, size, t);
    _paintRainbow(canvas, size, t, detail);
    _paintClouds(canvas, size, t, detail, rng);
    _paintWishSparks(canvas, size, t, detail, rng);
    _paintBloom(canvas, size, t);

    canvas.restore();
  }

  // ------------------------------------------------------------- 1. sky clears
  void _paintSkyClearing(Canvas canvas, Size size, double t) {
    final rect = Offset.zero & size;
    // Over the effect the sky warms up: the shadow tone lifts towards the end.
    final warm = Curves.easeOutCubic.transform((t / 0.55).clamp(0.0, 1.0));
    final top = Color.lerp(_skyTop, const Color(0xFF6E86A8), warm)!;
    final low = Color.lerp(_skyLow, const Color(0xFFE8EDF0), warm)!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [top, Color.lerp(_skyMid, const Color(0xFFA8BCCB), warm)!, low],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Last raindrops: thin streaks that thin out as the arc appears.
    final fade = (1.0 - (t / 0.42).clamp(0.0, 1.0));
    if (fade <= 0.01) return;
    final drops = 46;
    for (var i = 0; i < drops; i++) {
      // Deterministic pseudo-random positions (no RNG needed here).
      final x = ((i * 73) % 100) / 100 * size.width;
      final phase = ((i * 37) % 100) / 100;
      final y = ((phase + t * 1.6) % 1.0) * size.height;
      canvas.drawLine(
        Offset(x, y),
        Offset(x - 3, y + 14),
        Paint()
          ..strokeWidth = 1.1
          ..color = Colors.white.withValues(alpha: 0.22 * fade),
      );
    }
  }

  // -------------------------------------------------------------- 2. rainbow
  void _paintRainbow(Canvas canvas, Size size, double t, PaintedDetail detail) {
    // Draw-on progress, then a slow settle.
    final draw = Curves.easeOutCubic.transform((t / 0.55).clamp(0.0, 1.0));
    if (draw <= 0.001) return;

    final center = Offset(size.width * 0.5, size.height * 0.92);
    final outerR = size.width * 0.46;
    final bandW = math.max(2.5, size.width * 0.0165);
    final totalW = bandW * _bands.length;

    // The arc sweeps from the left foot to the right foot.
    final sweep = math.pi * draw;
    final start = math.pi + (math.pi - sweep) * 0.5;

    // Warm halo behind the whole arc.
    if (detail.blurAllowed) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerR - totalW * 0.5),
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = totalW * 2.6
          ..color = _gold.withValues(alpha: 0.10 * draw)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, totalW * 0.9),
      );
    }

    for (var i = _bands.length - 1; i >= 0; i--) {
      // Outer band first (red is the largest radius).
      final r = outerR - i * bandW;
      // Each inner band lags slightly → the arc "unfurls" in colour order.
      final bandDraw = ((draw * (1.0 + i * 0.045)) - i * 0.045).clamp(0.0, 1.0);
      if (bandDraw <= 0.001) continue;
      final s = math.pi + (math.pi - math.pi * bandDraw) * 0.5;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        s,
        math.pi * bandDraw,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = bandW * 0.96
          ..strokeCap = StrokeCap.round
          ..color = _bands[i].withValues(alpha: 0.78),
      );
    }

    // Bright inner rim: a thin white line just under the violet band makes the
    // whole arc glow like light rather than paint.
    final rimDraw = ((draw - 0.5) / 0.5).clamp(0.0, 1.0);
    if (rimDraw > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerR - totalW - bandW * 0.4),
        math.pi,
        math.pi * rimDraw,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = bandW * 0.5
          ..color = Colors.white.withValues(alpha: 0.30 * rimDraw)
          ..maskFilter = detail.blurAllowed
              ? const MaskFilter.blur(BlurStyle.normal, 4)
              : null,
      );
    }
  }

  // --------------------------------------------------------------- 3. clouds
  void _paintClouds(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    // Two banks, each sliding away from the centre as the rainbow appears.
    final part = Curves.easeInOutCubic.transform((t / 0.62).clamp(0.0, 1.0));
    final banks = detail.scaled(2, 3, 4);

    for (var b = 0; b < banks; b++) {
      final left = b.isEven;
      final depth = b / math.max(1, banks - 1);
      // Slide outwards and up, fading as they go.
      final slide = part * size.width * (0.28 + depth * 0.30);
      final lift = part * size.height * (0.05 + depth * 0.06);
      final fade = (1.0 - part * 0.78).clamp(0.15, 1.0);
      final baseY = size.height * (0.62 + depth * 0.16) - lift;
      final baseX = (left ? -0.10 : 0.60) * size.width + (left ? -slide : slide);

      final puffs = detail.scaled(4, 7, 9);
      for (var i = 0; i < puffs; i++) {
        final px = baseX + (i / puffs) * size.width * 0.55 + rng.range(-8, 8);
        final py = baseY + math.sin(i * 1.9 + depth * 3) * size.height * 0.035;
        final r = size.width * (0.09 + depth * 0.05) * (0.7 + (i % 3) * 0.22);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(px, py),
            width: r * 2.2,
            height: r * 0.95,
          ),
          Paint()
            ..shader = ui.Gradient.radial(
              Offset(px, py - r * 0.2),
              r * 1.3,
              [
                Color.lerp(_cloudLight, _cloudDark, depth * 0.75)!
                    .withValues(alpha: 0.62 * fade),
                _cloudDark.withValues(alpha: 0.30 * fade),
                Colors.transparent,
              ],
              const [0.0, 0.55, 1.0],
            ),
        );
      }
    }
  }

  // ---------------------------------------------------------- 4. wish sparks
  void _paintWishSparks(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    SceneRng rng,
  ) {
    // Sparks rise from the two feet of the rainbow, like wishes being released.
    final startT = 0.30;
    if (t < startT) return;
    final local = ((t - startT) / (1 - startT)).clamp(0.0, 1.0);
    final count = detail.scaled(14, 26, 40);

    for (var i = 0; i < count; i++) {
      final fromLeftFoot = i.isEven;
      final footX = fromLeftFoot ? size.width * 0.06 : size.width * 0.94;
      final startY = size.height * 0.92;
      // Each spark has its own delay and speed.
      final delay = rng.next() * 0.55;
      final p = ((local - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;

      final rise = Curves.easeOutCubic.transform(p) * size.height * (0.30 + 0.42 * rng.next());
      final x = footX +
          (rng.range(-1.0, 1.0) * size.width * 0.10) * p +
          math.sin(p * math.pi * 3 + i) * size.width * 0.02;
      final y = startY - rise;
      final fade = math.sin(p * math.pi);
      final r = size.width * rng.range(0.0032, 0.0082) * (0.7 + 0.6 * fade);

      drawSpark(
        canvas,
        Offset(x, y),
        r,
        Color.lerp(_gold, Colors.white, rng.next() * 0.4)!,
        fade * 0.9 * PaintedGiftScene.opacity(t),
        blur: detail.blurAllowed,
      );
    }

    // A gold shimmer at each foot where the arc meets the ground.
    for (final footX in [size.width * 0.06, size.width * 0.94]) {
      final pulse = 0.6 + 0.4 * math.sin(t * math.pi * 5);
      canvas.drawCircle(
        Offset(footX, size.height * 0.93),
        size.width * 0.075 * pulse,
        PaintedPalette.radialGlow(
          [_gold.withValues(alpha: 0.26 * pulse), Colors.transparent],
          Offset(footX, size.height * 0.93),
          size.width * 0.075 * pulse,
        ),
      );
    }
  }

  // ---------------------------------------------------------------- 5. bloom
  void _paintBloom(Canvas canvas, Size size, double t) {
    // Final warm bloom + vignette, breathing with a slow sine.
    final glow = (math.sin(t * math.pi * 1.4) * 0.5 + 0.5).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.72),
          size.longestSide * 0.62,
          [
            _gold.withValues(alpha: 0.10 * glow),
            Colors.transparent,
            _cloudDark.withValues(alpha: 0.28),
          ],
          const [0.0, 0.52, 1.0],
        ),
    );
  }
}
