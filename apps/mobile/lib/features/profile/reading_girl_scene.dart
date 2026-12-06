import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../social/stream_scene.dart' show streamReduceMotion;

/// Default living profile backdrop for another user's profile when no custom
/// cover photo is set: a poetic golden-hour / twilight-gold wildflower meadow
/// where a serene young Vietnamese woman sits beneath an ancient tree reading
/// an open book, her long silky hair and dress sash lifting gently in periodic
/// slow-motion wind gusts while golden butterflies glide across the flowers.
class ReadingGirlScene extends StatefulWidget {
  const ReadingGirlScene({
    super.key,
    this.height = 280,
    this.fullScreen = false,
    this.fixedSeconds,
  });

  /// Height used when [fullScreen] is `false`.
  final double height;

  /// When `true`, expands to fill the parent viewport.
  final bool fullScreen;

  /// Freezes animation at this timestamp in seconds (tests & golden renders).
  final double? fixedSeconds;

  @override
  State<ReadingGirlScene> createState() => _ReadingGirlSceneState();
}

class _ReadingGirlSceneState extends State<ReadingGirlScene>
    with SingleTickerProviderStateMixin {
  // 32 s seamless master loop = 4 exact 8.0 s wind-gust cycles. Every orbital
  // and sway frequency is an integer multiple of this period for zero seams.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 32),
  );
  final _SceneCache _cache = _SceneCache();

  @override
  void initState() {
    super.initState();
    if (widget.fixedSeconds == null) {
      _clock.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant ReadingGirlScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixedSeconds != widget.fixedSeconds) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    final shouldRun =
        widget.fixedSeconds == null && !streamReduceMotion(context);
    if (!shouldRun) {
      if (_clock.isAnimating) _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painted = RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        willChange: widget.fixedSeconds == null && !streamReduceMotion(context),
        painter: _ReadingGirlPainter(
          clock: _clock,
          cache: _cache,
          animate: !streamReduceMotion(context),
          fullScreen: widget.fullScreen,
          fixed: widget.fixedSeconds,
        ),
      ),
    );
    if (widget.fullScreen) {
      return SizedBox.expand(child: painted);
    }
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: painted,
    );
  }
}

// =============================================================================
// Constants, Reusable Cache & Responsive Layout Frame
// =============================================================================

const double _loop = 32.0;
const double _tau = math.pi * 2.0;

class _SceneCache {
  Size? size;
  bool? fullScreen;
  ui.Picture? skyPicture;
  ui.Picture? landAndTreePicture;

  // Pre-allocated paints & paths reused per frame to minimize GC spikes.
  // Always reset Paint.color to opaque white before binding a shader so stale
  // low-alpha fills never bleed through into shaded layers.
  final Paint fillPaint = Paint()..isAntiAlias = true;
  final Paint strokePaint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Path workPath = Path();
  final Path workPath2 = Path();

  void setFillColor(Color color) {
    fillPaint
      ..shader = null
      ..color = color;
  }

  void setFillShader(Shader shader, {double opacity = 1.0}) {
    fillPaint
      ..color = opacity >= 1.0
          ? const Color(0xFFFFFFFF)
          : Color.fromRGBO(255, 255, 255, opacity)
      ..shader = shader;
  }

  void dispose() {
    skyPicture?.dispose();
    skyPicture = null;
    landAndTreePicture?.dispose();
    landAndTreePicture = null;
  }
}

/// Responsive framing metrics keeping the reading woman's face, open book,
/// ancient tree trunk, wildflowers, and golden butterflies cleanly framed in
/// wide headers (780x440), squares (780x780), and portraits (780x1200) while
/// leaving the bottom-left avatar + name strip completely clear of her face.
class _Layout {
  _Layout(Size size, {required bool fullScreen})
      : w = size.width,
        h = size.height {
    final aspect = w / math.max(1.0, h);
    isWide = aspect > 1.32;
    isTall = aspect < 0.82 || (fullScreen && aspect < 0.95);

    horizonY = h * (isWide ? 0.56 : (isTall ? 0.45 : 0.51));
    seatX = w * (isWide ? 0.66 : (isTall ? 0.64 : 0.65));
    seatY = h * (isWide ? 0.79 : (isTall ? 0.665 : 0.735));

    // Figure spans ~102 local units (crown -88 to seated hem +14).
    figScale = (math.min(w * 0.40, h * 0.54) / 102.0).clamp(0.72, 1.80);

    // Couple tree trunk directly to the reading girl's back so she always
    // leans comfortably against solid gnarled bark at every aspect ratio.
    trunkAnchorX = seatX + 34.0 * figScale;
    trunkBaseY = seatY + 18.0 * figScale;
    canopyCenter = Offset(
      math.min(w * 0.85, trunkAnchorX + 2.0 * figScale),
      math.max(h * 0.08, seatY - 122.0 * figScale),
    );
    canopyRx = math.max(w * 0.35, 116.0 * figScale);
    canopyRy = math.max(h * 0.148, 45.0 * figScale);
  }

  final double w;
  final double h;
  late final bool isWide;
  late final bool isTall;
  late final double horizonY;
  late final double seatX;
  late final double seatY;
  late final double figScale;
  late final double trunkAnchorX;
  late final double trunkBaseY;
  late final Offset canopyCenter;
  late final double canopyRx;
  late final double canopyRy;

  /// Smooth grassy meadow elevation at normalized x in [0, 1].
  double meadowTopY(double nx) {
    final base = seatY + 5.0 * figScale;
    final rightMound =
        math.exp(-math.pow((nx - 0.75) / 0.33, 2)) * (16.0 * figScale);
    final leftRoll = math.sin(nx * math.pi * 1.4 + 0.25) * (6.5 * figScale);
    return base - rightMound + leftRoll * (1.0 - nx * 0.55);
  }
}

/// Velvety periodic breeze gust envelope in [0.0, 1.0].
///
/// Swells organically every 8.0 s (peaking smoothly at s = 6.5, 14.5, 22.5, 30.5)
/// and settles serenely around s = 2.0, 10.0, 18.0, 26.0.
double _windGust(double s, {double lag = 0.0}) {
  final phase = ((s - lag - 6.5) / 8.0) * _tau;
  final raised = 0.5 + 0.5 * math.cos(phase);
  final gust = math.pow(raised, 2.35).toDouble();
  final breath = 0.045 + 0.030 * math.sin((s - lag) / _loop * _tau * 6.0);
  return (breath + 0.92 * gust).clamp(0.0, 1.0);
}

// =============================================================================
// Deterministic Pre-Computed Scene Element Tables
// =============================================================================

class _CloudSpec {
  const _CloudSpec(
    this.nx,
    this.ny,
    this.wFrac,
    this.hFrac,
    this.speed,
    this.alpha,
  );
  final double nx, ny, wFrac, hFrac, speed, alpha;
}

const List<_CloudSpec> _clouds = [
  _CloudSpec(0.16, 0.16, 0.30, 0.055, 1.0, 0.34),
  _CloudSpec(0.46, 0.12, 0.34, 0.058, 1.0, 0.22),
  _CloudSpec(0.28, 0.32, 0.28, 0.048, 2.0, 0.36),
  _CloudSpec(0.06, 0.41, 0.24, 0.042, 1.0, 0.30),
];

class _LeafCluster {
  const _LeafCluster(
    this.ox,
    this.oy,
    this.rx,
    this.ry,
    this.angle,
    this.layer,
    this.phase,
    this.sunlit,
  );
  final double ox, oy, rx, ry, angle, phase;
  final int layer;
  final bool sunlit;
}

/// Multi-scale organic foliage tufts (deep shadow base -> mid leafy clusters ->
/// smaller feathery golden-backlit crown sprigs) avoiding balloon-like ovals.
final List<_LeafCluster> _leafClusters = () {
  final rng = math.Random(43);
  final list = <_LeafCluster>[];
  for (var layer = 0; layer < 4; layer++) {
    final count = switch (layer) {
      0 => 24, // deep shadow volume
      1 => 34, // mid lush canopy body
      2 => 36, // sunlit upper-left leaf tufts
      _ => 42, // feathery fine outer leaf sprigs
    };
    for (var i = 0; i < count; i++) {
      final a = rng.nextDouble() * _tau;
      final d = layer == 3
          ? (0.68 + rng.nextDouble() * 0.36)
          : math.sqrt(rng.nextDouble()) * (1.02 - layer * 0.06);
      var ox = math.cos(a) * d;
      var oy = math.sin(a) * d * (a > math.pi ? 0.72 : 0.85);
      // Carve a graceful sheltered arch pocket over the reading girl's head
      if (ox < -0.16 && oy > 0.26) {
        oy -= 0.40;
      }
      final baseSize = switch (layer) {
        0 => 0.15 + rng.nextDouble() * 0.10,
        1 => 0.11 + rng.nextDouble() * 0.085,
        2 => 0.075 + rng.nextDouble() * 0.065,
        _ => 0.042 + rng.nextDouble() * 0.038,
      };
      final rx = baseSize;
      final ry = baseSize * (0.58 + rng.nextDouble() * 0.30);
      final sunlit = (layer >= 2 && ox < 0.40) || (layer == 1 && ox < -0.15);
      list.add(
        _LeafCluster(
          ox,
          oy,
          rx,
          ry,
          (rng.nextDouble() - 0.5) * 0.9,
          layer,
          rng.nextDouble() * _tau,
          sunlit,
        ),
      );
    }
  }
  return list;
}();

class _CanopyBlossom {
  const _CanopyBlossom(this.ox, this.oy, this.size, this.tint, this.phase);
  final double ox, oy, size, tint, phase;
}

final List<_CanopyBlossom> _canopyBlossoms = () {
  final rng = math.Random(77);
  final list = <_CanopyBlossom>[];
  for (var i = 0; i < 46; i++) {
    final a = rng.nextDouble() * _tau;
    final d = math.pow(rng.nextDouble(), 0.65).toDouble() * 0.92;
    var ox = math.cos(a) * d;
    var oy = math.sin(a) * d * 0.80;
    if (ox < -0.16 && oy > 0.24) oy -= 0.36;
    list.add(
      _CanopyBlossom(
        ox,
        oy,
        1.3 + rng.nextDouble() * 1.8,
        rng.nextDouble(),
        rng.nextDouble() * _tau,
      ),
    );
  }
  return list;
}();

class _GrassBlade {
  const _GrassBlade(
    this.nx,
    this.depth,
    this.height,
    this.lean,
    this.shade,
    this.phase,
  );
  final double nx, depth, height, lean, phase;
  final int shade;
}

final List<_GrassBlade> _grassBlades = () {
  final rng = math.Random(108);
  final list = <_GrassBlade>[];
  for (var i = 0; i < 120; i++) {
    final nx = (i + rng.nextDouble() * 0.88) / 120.0;
    final depth = rng.nextDouble();
    list.add(
      _GrassBlade(
        nx.clamp(0.01, 0.99),
        depth,
        7.5 + depth * 15.0 + rng.nextDouble() * 7.0,
        (rng.nextDouble() - 0.58) * 8.5,
        rng.nextInt(3),
        rng.nextDouble() * _tau,
      ),
    );
  }
  list.sort((a, b) => a.depth.compareTo(b.depth));
  return list;
}();

enum _FlowerKind { cosmosGold, blushPoppy, ivoryDaisy, lavenderSpike }

class _FlowerSpec {
  const _FlowerSpec(
    this.nx,
    this.depth,
    this.stemH,
    this.scale,
    this.kind,
    this.phase,
    this.tilt,
  );
  final double nx, depth, stemH, scale, phase, tilt;
  final _FlowerKind kind;
}

final List<_FlowerSpec> _wildflowers = () {
  final rng = math.Random(314);
  final list = <_FlowerSpec>[];
  const kinds = _FlowerKind.values;
  for (var i = 0; i < 66; i++) {
    double nx;
    double depth;
    if (i < 38) {
      nx = 0.03 + rng.nextDouble() * 0.54;
      depth = 0.12 + rng.nextDouble() * 0.85;
    } else if (i < 53) {
      nx = 0.04 + rng.nextDouble() * 0.92;
      depth = 0.66 + rng.nextDouble() * 0.32;
    } else {
      nx = 0.77 + rng.nextDouble() * 0.21;
      depth = 0.24 + rng.nextDouble() * 0.66;
    }
    final kind = kinds[(i * 3 + rng.nextInt(2)) % kinds.length];
    final sc = (0.55 + depth * 0.58) * (0.86 + rng.nextDouble() * 0.28);
    list.add(
      _FlowerSpec(
        nx,
        depth,
        12.0 + depth * 18.0 + rng.nextDouble() * 9.0,
        sc,
        kind,
        rng.nextDouble() * _tau,
        (rng.nextDouble() - 0.5) * 0.40,
      ),
    );
  }
  list.sort((a, b) => a.depth.compareTo(b.depth));
  return list;
}();

class _PetalSpec {
  const _PetalSpec(
    this.seedX,
    this.seedY,
    this.cycles,
    this.size,
    this.phase,
    this.golden,
  );
  final double seedX, seedY, size, phase;
  final int cycles;
  final bool golden;
}

final List<_PetalSpec> _driftingPetals = () {
  final rng = math.Random(512);
  final list = <_PetalSpec>[];
  for (var i = 0; i < 20; i++) {
    list.add(
      _PetalSpec(
        0.58 + rng.nextDouble() * 0.42,
        0.06 + rng.nextDouble() * 0.34,
        1 + (i % 2),
        2.0 + rng.nextDouble() * 1.9,
        rng.nextDouble() * _tau,
        i % 3 == 0,
      ),
    );
  }
  return list;
}();

class _DustMote {
  const _DustMote(this.nx, this.ny, this.ax, this.ay, this.r, this.phase);
  final double nx, ny, ax, ay, r, phase;
}

final List<_DustMote> _sunDust = () {
  final rng = math.Random(909);
  final list = <_DustMote>[];
  for (var i = 0; i < 18; i++) {
    list.add(
      _DustMote(
        0.08 + rng.nextDouble() * 0.68,
        0.16 + rng.nextDouble() * 0.64,
        0.015 + rng.nextDouble() * 0.020,
        0.013 + rng.nextDouble() * 0.018,
        0.8 + rng.nextDouble() * 1.3,
        rng.nextDouble() * _tau,
      ),
    );
  }
  return list;
}();

class _ButterflySpec {
  const _ButterflySpec({
    required this.cx,
    required this.cy,
    required this.rx,
    required this.ry,
    required this.kx,
    required this.ky,
    required this.phase,
    required this.scale,
    required this.flapCycles,
    required this.hueShift,
  });

  final double cx, cy, rx, ry, phase, scale, hueShift;
  final int kx, ky, flapCycles;

  Offset position(double w, double h, double u) {
    final px = _tau * kx * u + phase;
    final py = _tau * ky * u + phase * 1.35 + 0.55;
    final x = (cx + rx * math.sin(px) + rx * 0.20 * math.sin(px * 2.0)) * w;
    final y = (cy + ry * math.sin(py) + ry * 0.16 * math.cos(px)) * h;
    return Offset(x, y);
  }
}

/// 8 golden butterflies gliding smoothly on seamless Lissajous / figure-8
/// curves across the sunlit wildflower meadow and hovering gently near the
/// reading girl's open book (kept clear of her face & dark trunk).
const List<_ButterflySpec> _butterflies = [
  _ButterflySpec(
    cx: 0.44,
    cy: 0.49,
    rx: 0.048,
    ry: 0.044,
    kx: 1,
    ky: 2,
    phase: 0.45,
    scale: 1.06,
    flapCycles: 28,
    hueShift: 0.0,
  ),
  _ButterflySpec(
    cx: 0.34,
    cy: 0.34,
    rx: 0.068,
    ry: 0.042,
    kx: 2,
    ky: 1,
    phase: 2.0,
    scale: 0.92,
    flapCycles: 32,
    hueShift: 0.32,
  ),
  _ButterflySpec(
    cx: 0.23,
    cy: 0.63,
    rx: 0.080,
    ry: 0.050,
    kx: 1,
    ky: 2,
    phase: 1.1,
    scale: 1.16,
    flapCycles: 24,
    hueShift: 0.14,
  ),
  _ButterflySpec(
    cx: 0.13,
    cy: 0.51,
    rx: 0.060,
    ry: 0.044,
    kx: 2,
    ky: 3,
    phase: 3.3,
    scale: 0.86,
    flapCycles: 30,
    hueShift: 0.55,
  ),
  _ButterflySpec(
    cx: 0.43,
    cy: 0.75,
    rx: 0.070,
    ry: 0.040,
    kx: 1,
    ky: 2,
    phase: 4.4,
    scale: 0.96,
    flapCycles: 26,
    hueShift: 0.24,
  ),
  _ButterflySpec(
    cx: 0.28,
    cy: 0.45,
    rx: 0.062,
    ry: 0.038,
    kx: 2,
    ky: 1,
    phase: 5.0,
    scale: 0.78,
    flapCycles: 34,
    hueShift: 0.72,
  ),
  _ButterflySpec(
    cx: 0.87,
    cy: 0.66,
    rx: 0.046,
    ry: 0.040,
    kx: 1,
    ky: 2,
    phase: 2.6,
    scale: 0.86,
    flapCycles: 28,
    hueShift: 0.42,
  ),
  _ButterflySpec(
    cx: 0.44,
    cy: 0.25,
    rx: 0.056,
    ry: 0.036,
    kx: 2,
    ky: 1,
    phase: 0.9,
    scale: 0.82,
    flapCycles: 32,
    hueShift: 0.10,
  ),
];

// =============================================================================
// Main CustomPainter
// =============================================================================

class _ReadingGirlPainter extends CustomPainter {
  _ReadingGirlPainter({
    required this.clock,
    required this.cache,
    required this.animate,
    required this.fullScreen,
    this.fixed,
  }) : super(repaint: clock);

  final Animation<double> clock;
  final _SceneCache cache;
  final bool animate;
  final bool fullScreen;
  final double? fixed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final layout = _Layout(size, fullScreen: fullScreen);

    if (cache.size != size || cache.fullScreen != fullScreen) {
      cache.dispose();
      cache.size = size;
      cache.fullScreen = fullScreen;
      cache.skyPicture = _recordSky(layout);
      cache.landAndTreePicture = _recordLandAndTree(layout);
    }

    final s = fixed ?? (animate ? clock.value * _loop : 2.0);
    final u = (s / _loop) % 1.0;

    // 1. Cached twilight-gold sky + golden sun glow + distant ridges
    canvas.drawPicture(cache.skyPicture!);

    // 2. Soft unified golden-rose drifting clouds
    _paintClouds(canvas, layout, u);

    // 3. Breathing diagonal golden sunbeams (background atmospheric veil)
    _paintSunbeams(canvas, layout, s, backLayer: true);

    // 4. Cached rolling hills, distant floral meadow & gnarled ancient tree trunk
    canvas.drawPicture(cache.landAndTreePicture!);

    // 5. Midground meadow grass & wildflowers behind the seated girl
    _paintMeadowBack(canvas, layout, s);

    // 6. Swaying painterly multi-scale tree canopy foliage & blossoms
    _paintCanopy(canvas, layout, s);

    // 7. Hero Mỹ Nhân sitting under the ancient tree reading her open book,
    //    long silky dark hair & dress sash lifting in periodic wind gusts
    _paintReadingGirl(canvas, layout, s);

    // 8. Foreground swaying wildflower field
    _paintMeadowFront(canvas, layout, s);

    // 9. Soft foreground sunbeam wash & floating golden dust motes
    _paintSunbeams(canvas, layout, s, backLayer: false);
    _paintSunDust(canvas, layout, u);

    // 10. Drifting golden-pink blossoms carried across the air on the breeze
    _paintDriftingPetals(canvas, layout, s, u);

    // 11. 8 sculpted golden butterflies gliding across flowers & near her book
    _paintButterflies(canvas, layout, u);
  }

  @override
  bool shouldRepaint(covariant _ReadingGirlPainter old) =>
      old.animate != animate ||
      old.fixed != fixed ||
      old.fullScreen != fullScreen;

  // ===========================================================================
  // Static Cached Layer 1: Golden-Hour Twilight Sky & Distant Mountains
  // ===========================================================================

  ui.Picture _recordSky(_Layout l) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = l.w, h = l.h;
    final rect = Offset.zero & Size(w, h);

    // Poetic late-afternoon golden-hour / dreamy twilight-gold sky gradient
    c.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color(0xFF1A1E46), // deep twilight indigo-violet zenith
            Color(0xFF392D62), // poetic dusk plum
            Color(0xFF835076), // dusty rose-lavender
            Color(0xFFDC8D6C), // warm peach-gold
            Color(0xFFFDE0A9), // champagne-gold horizon glow
          ],
          stops: [0.0, 0.24, 0.48, 0.74, 1.0],
        ).createShader(rect),
    );

    // Luminous champagne horizon warmth band
    final horizRect = Rect.fromLTWH(0, l.horizonY - h * 0.26, w, h * 0.38);
    c.drawRect(
      horizRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFFFFCE8E).withValues(alpha: 0.36),
            const Color(0xFFFFEBC0).withValues(alpha: 0.54),
            const Color(0xFFFFD89C).withValues(alpha: 0.20),
          ],
          stops: const [0.0, 0.42, 0.78, 1.0],
        ).createShader(horizRect),
    );

    // Soft golden sun glow in upper-left sky
    final sunCenter = Offset(w * 0.18, l.horizonY * 0.45);
    final sunRadius = math.max(w * 0.35, h * 0.38);
    c.drawCircle(
      sunCenter,
      sunRadius,
      Paint()
        ..shader = ui.Gradient.radial(
          sunCenter,
          sunRadius,
          [
            const Color(0xFFFFFBE2).withValues(alpha: 0.74),
            const Color(0xFFFFE09C).withValues(alpha: 0.42),
            const Color(0xFFF7AE82).withValues(alpha: 0.16),
            Colors.transparent,
          ],
          const [0.0, 0.22, 0.56, 1.0],
        ),
    );
    c.drawCircle(
      sunCenter,
      math.min(w, h) * 0.060,
      Paint()
        ..shader = ui.Gradient.radial(
          sunCenter,
          math.min(w, h) * 0.060,
          [
            const Color(0xFFFFFEF4).withValues(alpha: 0.90),
            const Color(0xFFFFECBA).withValues(alpha: 0.38),
            Colors.transparent,
          ],
          const [0.0, 0.54, 1.0],
        ),
    );

    // Warm golden backlight pocket behind the reading woman's head & shoulders
    final backGlowCenter = Offset(
      l.seatX - 6 * l.figScale,
      l.seatY - 62 * l.figScale,
    );
    c.drawCircle(
      backGlowCenter,
      62 * l.figScale,
      Paint()
        ..shader = ui.Gradient.radial(
          backGlowCenter,
          62 * l.figScale,
          [
            const Color(0xFFFFEBB8).withValues(alpha: 0.40),
            const Color(0xFFF6BC8E).withValues(alpha: 0.18),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    // Subtle twilight stars in the deep upper-right indigo zenith
    final starRng = math.Random(19);
    final starP = Paint();
    for (var i = 0; i < 24; i++) {
      final sx = w * (0.36 + 0.62 * starRng.nextDouble());
      final sy = h * (0.03 + 0.22 * starRng.nextDouble());
      final alpha = (0.14 + 0.32 * starRng.nextDouble()) *
          ((sx / w - 0.32).clamp(0.0, 1.0));
      starP.color = const Color(0xFFFFF6DE).withValues(alpha: alpha);
      c.drawCircle(Offset(sx, sy), 0.55 + starRng.nextDouble() * 0.8, starP);
    }

    // Distant hazy twilight-mauve mountain range
    final farRidge = Path()
      ..moveTo(0, l.horizonY + 8)
      ..cubicTo(
        w * 0.12,
        l.horizonY - h * 0.085,
        w * 0.25,
        l.horizonY - h * 0.048,
        w * 0.39,
        l.horizonY - h * 0.008,
      )
      ..cubicTo(
        w * 0.52,
        l.horizonY + h * 0.02,
        w * 0.66,
        l.horizonY - h * 0.065,
        w * 0.84,
        l.horizonY - h * 0.028,
      )
      ..lineTo(w, l.horizonY + 6)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      farRidge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF886082).withValues(alpha: 0.52),
            const Color(0xFF594469).withValues(alpha: 0.66),
          ],
        ).createShader(Rect.fromLTWH(0, l.horizonY - h * 0.10, w, h * 0.28)),
    );

    return rec.endRecording();
  }

  // ===========================================================================
  // Static Cached Layer 2: Rolling Wildflower Hills & Ancient Tree Trunk
  // ===========================================================================

  ui.Picture _recordLandAndTree(_Layout l) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = l.w, h = l.h;

    // 1. Mid-distant golden-hour meadow hill
    final midHill = Path()
      ..moveTo(0, l.horizonY + h * 0.04)
      ..cubicTo(
        w * 0.18,
        l.horizonY - h * 0.032,
        w * 0.38,
        l.horizonY + h * 0.012,
        w * 0.56,
        l.horizonY + h * 0.052,
      )
      ..cubicTo(
        w * 0.74,
        l.horizonY + h * 0.08,
        w * 0.88,
        l.horizonY + h * 0.012,
        w,
        l.horizonY + h * 0.032,
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      midHill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF938D5A),
            Color(0xFF616F4D),
            Color(0xFF394D3F),
          ],
          stops: [0.0, 0.52, 1.0],
        ).createShader(Rect.fromLTWH(0, l.horizonY - h * 0.04, w, h * 0.45)),
    );
    c.drawPath(
      Path()
        ..moveTo(0, l.horizonY + h * 0.04)
        ..cubicTo(
          w * 0.18,
          l.horizonY - h * 0.032,
          w * 0.38,
          l.horizonY + h * 0.012,
          w * 0.56,
          l.horizonY + h * 0.052,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFFFFE2A8).withValues(alpha: 0.48),
    );

    // Subtle distant sunlit flower speckles carpeting the rolling far meadow
    final farRng = math.Random(202);
    final farDot = Paint();
    const farColors = [
      Color(0xFFFFDE8C),
      Color(0xFFFFC5BE),
      Color(0xFFFFF8E6),
      Color(0xFFCBB2EE),
    ];
    for (var i = 0; i < 65; i++) {
      final nx = 0.02 + farRng.nextDouble() * 0.56;
      final hillTop = l.horizonY +
          h * (0.01 + 0.035 * math.sin(nx * math.pi * 1.4));
      final maxY = l.meadowTopY(nx) - 2.0;
      if (maxY <= hillTop + 4.0) continue;
      final fy = hillTop + farRng.nextDouble() * (maxY - hillTop);
      farDot.color = farColors[i % farColors.length].withValues(
        alpha: 0.34 + farRng.nextDouble() * 0.28,
      );
      c.drawCircle(
        Offset(w * nx, fy),
        (1.05 + farRng.nextDouble() * 1.1) * l.figScale.clamp(0.85, 1.25),
        farDot,
      );
    }

    // 2. Main rolling meadow & grassy knoll supporting the ancient tree & girl
    final meadow = Path()..moveTo(0, l.meadowTopY(0));
    const segs = 28;
    for (var i = 1; i <= segs; i++) {
      final nx = i / segs;
      meadow.lineTo(w * nx, l.meadowTopY(nx));
    }
    meadow
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    c.drawPath(
      meadow,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF6F844B),
            Color(0xFF455F3E),
            Color(0xFF253B31),
            Color(0xFF152423),
          ],
          stops: [0.0, 0.34, 0.72, 1.0],
        ).createShader(Rect.fromLTWH(0, l.horizonY, w, h - l.horizonY)),
    );

    // Warm golden sunlight pooling softly across the left-center meadow
    final sunPoolCenter =
        Offset(w * 0.34, l.meadowTopY(0.34) + 18 * l.figScale);
    c.drawOval(
      Rect.fromCenter(
        center: sunPoolCenter,
        width: w * 0.72,
        height: 60 * l.figScale,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          sunPoolCenter,
          w * 0.36,
          [
            const Color(0xFFF0D784).withValues(alpha: 0.30),
            const Color(0xFFBBC366).withValues(alpha: 0.12),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    // Soft dappled shadow beneath the ancient tree & reading girl
    final shadowCenter = Offset(
      l.seatX + 18 * l.figScale,
      l.seatY + 13 * l.figScale,
    );
    c.drawOval(
      Rect.fromCenter(
        center: shadowCenter,
        width: 124 * l.figScale,
        height: 27 * l.figScale,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          shadowCenter,
          62 * l.figScale,
          [
            const Color(0xFF131E1E).withValues(alpha: 0.50),
            const Color(0xFF192824).withValues(alpha: 0.22),
            Colors.transparent,
          ],
          const [0.0, 0.58, 1.0],
        ),
    );

    // 3. Sculpted Gnarled Ancient Tree Trunk & Roots (Gốc cây cổ thụ)
    _drawAncientTreeStructure(c, l);

    return rec.endRecording();
  }

  void _drawAncientTreeStructure(Canvas c, _Layout l) {
    final s = l.figScale;
    final tx = l.trunkAnchorX;
    final by = l.trunkBaseY;
    final topY = l.canopyCenter.dy + l.canopyRy * 0.36;

    final barkRect = Rect.fromLTWH(
      tx - 54 * s,
      topY - 24 * s,
      118 * s,
      by - topY + 42 * s,
    );
    final barkPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFFA87252), // sunlit golden-chestnut rim
          Color(0xFF664038), // rich warm bark
          Color(0xFF40282D), // shadowed bark groove
          Color(0xFF251721), // twilight far edge
        ],
        stops: [0.0, 0.24, 0.66, 1.0],
      ).createShader(barkRect);

    // Sculpted gnarled ancient trunk with graceful S-curve & spreading roots
    final trunk = Path()
      ..moveTo(tx - 48 * s, by + 3 * s)
      ..cubicTo(
        tx - 34 * s,
        by - 4 * s,
        tx - 25 * s,
        by - 14 * s,
        tx - 22 * s,
        by - 32 * s,
      )
      ..cubicTo(
        tx - 20 * s,
        by - 58 * s,
        tx - 11 * s,
        (by + topY) * 0.52,
        tx - 16 * s,
        topY,
      )
      ..lineTo(tx + 22 * s, topY - 4 * s)
      ..cubicTo(
        tx + 18 * s,
        (by + topY) * 0.54,
        tx + 24 * s,
        by - 42 * s,
        tx + 35 * s,
        by - 15 * s,
      )
      ..cubicTo(
        tx + 46 * s,
        by - 3 * s,
        tx + 58 * s,
        by + 3 * s,
        tx + 68 * s,
        by + 6 * s,
      )
      ..cubicTo(
        tx + 44 * s,
        by + 9 * s,
        tx + 24 * s,
        by + 4 * s,
        tx + 10 * s,
        by + 9 * s,
      )
      ..cubicTo(
        tx - 6 * s,
        by + 12 * s,
        tx - 26 * s,
        by + 7 * s,
        tx - 48 * s,
        by + 3 * s,
      )
      ..close();
    c.drawPath(trunk, barkPaint);

    // Foreground gnarled root ridge curving gracefully down-left
    final rootL = Path()
      ..moveTo(tx - 20 * s, by - 22 * s)
      ..cubicTo(
        tx - 28 * s,
        by - 10 * s,
        tx - 40 * s,
        by - 2 * s,
        tx - 54 * s,
        by + 5 * s,
      )
      ..cubicTo(
        tx - 35 * s,
        by + 4 * s,
        tx - 20 * s,
        by - 1 * s,
        tx - 8 * s,
        by + 4 * s,
      )
      ..close();
    c.drawPath(rootL, barkPaint);

    // Sweeping organic left & right boughs tucked naturally into the canopy
    final boughMain = Path()
      ..moveTo(tx - 14 * s, topY + 22 * s)
      ..cubicTo(
        tx - 38 * s,
        topY + 4 * s,
        tx - 64 * s,
        topY - 12 * s,
        tx - 82 * s,
        topY - 10 * s,
      )
      ..lineTo(tx - 80 * s, topY - 4 * s)
      ..cubicTo(
        tx - 58 * s,
        topY - 4 * s,
        tx - 34 * s,
        topY + 14 * s,
        tx - 12 * s,
        topY + 38 * s,
      )
      ..close();
    c.drawPath(boughMain, barkPaint);

    final boughRight = Path()
      ..moveTo(tx + 16 * s, topY + 16 * s)
      ..cubicTo(
        tx + 36 * s,
        topY + 2 * s,
        tx + 58 * s,
        topY - 8 * s,
        tx + 78 * s,
        topY - 12 * s,
      )
      ..lineTo(tx + 80 * s, topY - 5 * s)
      ..cubicTo(
        tx + 58 * s,
        topY + 2 * s,
        tx + 36 * s,
        topY + 14 * s,
        tx + 18 * s,
        topY + 30 * s,
      )
      ..close();
    c.drawPath(boughRight, barkPaint);

    // Organic curved bark grooves & subtle bark knot
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.05 * s
      ..color = const Color(0xFF1F121A).withValues(alpha: 0.46);
    for (final off in const [-7.5, 0.0, 7.0, 14.0]) {
      c.drawPath(
        Path()
          ..moveTo(tx + off * s, topY + 10 * s)
          ..cubicTo(
            tx + (off + 2.6) * s,
            (by + topY) * 0.52,
            tx + (off - 2.4) * s,
            by - 32 * s,
            tx + (off * 1.48) * s,
            by + 2 * s,
          ),
        groove,
      );
    }
    // Subtle sunlit bark ridges catching warm golden light
    final barkHi = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.85 * s
      ..color = const Color(0xFFCA946A).withValues(alpha: 0.34);
    c.drawPath(
      Path()
        ..moveTo(tx - 10 * s, topY + 18 * s)
        ..cubicTo(
          tx - 7 * s,
          (by + topY) * 0.52,
          tx - 12 * s,
          by - 30 * s,
          tx - 16 * s,
          by - 6 * s,
        ),
      barkHi,
    );

    // Warm golden-hour rim light along left bark silhouette
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.75 * s
      ..color = const Color(0xFFF9C884).withValues(alpha: 0.72);
    c.drawPath(
      Path()
        ..moveTo(tx - 45 * s, by + 2 * s)
        ..cubicTo(
          tx - 32 * s,
          by - 5 * s,
          tx - 24 * s,
          by - 14 * s,
          tx - 21.5 * s,
          by - 32 * s,
        )
        ..cubicTo(
          tx - 19.5 * s,
          by - 58 * s,
          tx - 10.5 * s,
          (by + topY) * 0.52,
          tx - 15.0 * s,
          topY + 16 * s,
        ),
      rim,
    );

    // Velvety sunlit moss cushions tucked around the roots
    final mossP = Paint()..color = const Color(0xFF4C6F42).withValues(alpha: 0.78);
    final mossHi = Paint()..color = const Color(0xFFA7BD62).withValues(alpha: 0.54);
    for (final m in const [
      [-30.0, 3.0, 19.0, 5.2],
      [-6.0, 7.5, 22.0, 6.0],
      [19.0, 6.5, 24.0, 6.0],
      [40.0, 5.5, 19.0, 5.0],
    ]) {
      final rc = Rect.fromCenter(
        center: Offset(tx + m[0] * s, by + m[1] * s),
        width: m[2] * s,
        height: m[3] * s,
      );
      c.drawOval(rc, mossP);
      c.drawOval(
        Rect.fromCenter(
          center: rc.center.translate(-2 * s, -1.0 * s),
          width: rc.width * 0.55,
          height: rc.height * 0.45,
        ),
        mossHi,
      );
    }
  }

  // ===========================================================================
  // Dynamic Layer: Unified Painterly Golden-Rose Drifting Clouds
  // ===========================================================================

  void _paintClouds(Canvas canvas, _Layout l, double u) {
    final path = cache.workPath;
    for (var i = 0; i < _clouds.length; i++) {
      final cl = _clouds[i];
      final drift = math.sin(_tau * cl.speed * u + i * 1.45) * l.w * 0.042;
      final cx = l.w * cl.nx + drift;
      final cy = l.horizonY * (cl.ny * 1.65);
      final cw = l.w * cl.wFrac;
      final ch = math.max(l.h * cl.hFrac, 14.0);

      path
        ..reset()
        ..moveTo(cx - cw * 0.52, cy + ch * 0.34)
        ..cubicTo(
          cx - cw * 0.46,
          cy - ch * 0.12,
          cx - cw * 0.28,
          cy - ch * 0.42,
          cx - cw * 0.14,
          cy - ch * 0.24,
        )
        ..cubicTo(
          cx - cw * 0.04,
          cy - ch * 0.62,
          cx + cw * 0.16,
          cy - ch * 0.56,
          cx + cw * 0.22,
          cy - ch * 0.18,
        )
        ..cubicTo(
          cx + cw * 0.36,
          cy - ch * 0.32,
          cx + cw * 0.50,
          cy - ch * 0.04,
          cx + cw * 0.52,
          cy + ch * 0.34,
        )
        ..quadraticBezierTo(cx, cy + ch * 0.48, cx - cw * 0.52, cy + ch * 0.34)
        ..close();

      cache.setFillShader(
        ui.Gradient.linear(
          Offset(cx, cy - ch * 0.60),
          Offset(cx, cy + ch * 0.48),
          [
            const Color(0xFFFFF4DC).withValues(alpha: cl.alpha),
            const Color(0xFFFFCBA4).withValues(alpha: cl.alpha * 0.62),
            const Color(0xFFE0928C).withValues(alpha: 0.0),
          ],
          const [0.0, 0.56, 1.0],
        ),
      );
      canvas.drawPath(path, cache.fillPaint);
    }
  }

  // ===========================================================================
  // Dynamic Layer: Breathing Diagonal Golden Sunbeams
  // ===========================================================================

  void _paintSunbeams(
    Canvas canvas,
    _Layout l,
    double s, {
    required bool backLayer,
  }) {
    final w = l.w, h = l.h;
    final path = cache.workPath;
    const specs = [
      [0.05, 0.12, 0.33, 0.22, 0.0, 1.0],
      [0.17, 0.14, 0.52, 0.24, 1.4, 1.0],
      [0.33, 0.11, 0.70, 0.20, 2.7, 1.0],
      [0.13, 0.09, 0.46, 0.17, 0.8, 0.0],
      [0.27, 0.10, 0.64, 0.18, 3.6, 0.0],
    ];
    for (final sp in specs) {
      if ((sp[5] > 0.5) != backLayer) continue;
      final breath = 0.66 + 0.34 * math.sin(s / _loop * _tau * 4.0 + sp[4]);
      final topX = w * sp[0];
      final topW = w * sp[1];
      final botX = w * sp[2];
      final botW = w * sp[3];
      final alpha = (backLayer ? 0.105 : 0.068) * breath;

      path
        ..reset()
        ..moveTo(topX, 0)
        ..lineTo(topX + topW, 0)
        ..lineTo(botX + botW, h)
        ..lineTo(botX, h)
        ..close();

      cache.setFillShader(
        ui.Gradient.linear(
          Offset(topX + topW * 0.5, 0),
          Offset(botX + botW * 0.5, h),
          [
            const Color(0xFFFFECB4).withValues(alpha: alpha * 1.15),
            const Color(0xFFFFD68A).withValues(alpha: alpha * 0.82),
            const Color(0xFFFFC87A).withValues(alpha: alpha * 0.22),
            Colors.transparent,
          ],
          const [0.0, 0.38, 0.76, 1.0],
        ),
      );
      canvas.drawPath(path, cache.fillPaint);
    }
  }

  // ===========================================================================
  // Dynamic Layer: Painterly Multi-Scale Swaying Canopy & Blossoms
  // ===========================================================================

  void _paintCanopy(Canvas canvas, _Layout l, double s) {
    final cx = l.canopyCenter.dx;
    final cy = l.canopyCenter.dy;
    final rx = l.canopyRx;
    final ry = l.canopyRy;
    final gust = _windGust(s, lag: 0.08);
    final path = cache.workPath;

    const baseColors = [
      Color(0xFF1B2E33),
      Color(0xFF2D493A),
      Color(0xFF47683E),
      Color(0xFF6B8A46),
    ];
    const litColors = [
      Color(0xFF29413D),
      Color(0xFF4C6C42),
      Color(0xFF8AA24E),
      Color(0xFFD6C468),
    ];

    for (final pf in _leafClusters) {
      final swayBase = math.sin(s / _loop * _tau * 6.0 + pf.phase);
      final windPush = -gust * (3.0 + pf.layer * 1.9) * l.figScale;
      final dx = windPush + swayBase * (1.1 + gust * 1.6);
      final dy =
          math.cos(s / _loop * _tau * 4.0 + pf.phase) * (0.7 + gust * 0.9);

      final pcx = cx + pf.ox * rx + dx;
      final pcy = cy + pf.oy * ry + dy + pf.layer * 1.6 * l.figScale;
      final prx = pf.rx * rx;
      final pry = pf.ry * rx;

      canvas.save();
      canvas.translate(pcx, pcy);
      canvas.rotate(pf.angle - gust * 0.10);

      // Feathery scalloped leaf cluster silhouette (organic botanical contour!)
      if (pf.layer == 3) {
        // Fine individual sunlit leaf sprig along the outer canopy crown
        path
          ..reset()
          ..moveTo(-prx, 0)
          ..quadraticBezierTo(0, -pry * 1.35, prx, 0)
          ..quadraticBezierTo(0, pry * 1.25, -prx, 0)
          ..close();
        cache.setFillColor(
          (pf.sunlit ? litColors[3] : baseColors[3]).withValues(alpha: 0.88),
        );
        canvas.drawPath(path, cache.fillPaint);
      } else {
        final rc = Rect.fromCenter(
          center: Offset.zero,
          width: prx * 2.0,
          height: pry * 2.0,
        );
        if (pf.sunlit) {
          cache.setFillShader(
            ui.Gradient.linear(
              Offset(-prx, -pry),
              Offset(prx, pry),
              [
                const Color(0xFFE0C86B),
                litColors[pf.layer],
                baseColors[pf.layer],
              ],
              const [0.0, 0.38, 1.0],
            ),
          );
        } else {
          cache.setFillShader(
            ui.Gradient.linear(
              Offset(-prx, -pry),
              Offset(prx, pry),
              [litColors[pf.layer], baseColors[pf.layer]],
            ),
          );
        }
        canvas.drawOval(rc, cache.fillPaint);
      }

      canvas.restore();
    }

    // Dainty trailing leafy twigs swaying softly in the wind wave
    cache.strokePaint
      ..strokeWidth = 0.82 * l.figScale
      ..color = const Color(0xFF476A42).withValues(alpha: 0.70);
    for (var i = 0; i < 6; i++) {
      final f = i / 5.0;
      final vx = cx - rx * 0.78 + rx * 1.32 * f;
      if ((vx - l.seatX).abs() < 28 * l.figScale) continue;
      final vy = cy + ry * (0.38 + 0.20 * math.sin(i * 1.9).abs());
      final vLen = (14.0 + (i % 3) * 6.5) * l.figScale;
      final vWind =
          -(gust * 11.5 + math.sin(s / _loop * _tau * 8.0 + i) * 2.0) *
              l.figScale;
      path
        ..reset()
        ..moveTo(vx, vy)
        ..quadraticBezierTo(
          vx + vWind * 0.38,
          vy + vLen * 0.55,
          vx + vWind,
          vy + vLen,
        );
      canvas.drawPath(path, cache.strokePaint);

      for (var k = 1; k <= 3; k++) {
        final t = k / 3.2;
        final lx = vx + vWind * t * t;
        final ly = vy + vLen * t;
        cache.setFillColor(
          (k == 3 ? const Color(0xFFFFD6BE) : const Color(0xFF9AB45C))
              .withValues(alpha: 0.82),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(lx, ly),
            width: 3.3 * l.figScale,
            height: 1.9 * l.figScale,
          ),
          cache.fillPaint,
        );
      }
    }

    // Warm golden-pink canopy blossoms nestled among the sunlit leaves
    for (final bl in _canopyBlossoms) {
      final sway = -(gust * 4.5) * l.figScale +
          math.sin(s / _loop * _tau * 6.0 + bl.phase) * 1.4;
      final pos = Offset(
        cx + bl.ox * rx * 0.92 + sway,
        cy + bl.oy * ry * 0.88,
      );
      final tw = 0.74 + 0.26 * math.sin(s / _loop * _tau * 8.0 + bl.phase);
      final col = Color.lerp(
        const Color(0xFFFFC5B8),
        const Color(0xFFFFECB8),
        bl.tint,
      )!;
      cache.setFillColor(const Color(0xFFFFCA98).withValues(alpha: 0.14 * tw));
      canvas.drawCircle(pos, bl.size * 1.75 * l.figScale, cache.fillPaint);
      cache.setFillColor(col.withValues(alpha: 0.86 * tw));
      canvas.drawCircle(pos, bl.size * 0.82 * l.figScale, cache.fillPaint);
    }
  }

  // ===========================================================================
  // HERO SUBJECT: Graceful Vietnamese Mỹ Nhân Sitting & Reading Under the Tree
  // ===========================================================================

  void _paintReadingGirl(Canvas canvas, _Layout l, double s) {
    final gust = _windGust(s, lag: 0.24);
    final gustLag = _windGust(s, lag: 0.42);
    final ripple1 = math.sin(s / _loop * _tau * 12.0);
    final ripple2 = math.sin(s / _loop * _tau * 16.0 + 1.15);
    final ripple3 = math.cos(s / _loop * _tau * 10.0 + 0.5);

    final breath = math.sin(s / _loop * _tau * 6.0) * 0.40;
    // Soft organic wind-wave scalars: calm resting drape at s=2.0, lush S-wave
    // hair billowing leftward into sunlit air at s=6.5!
    final waveMid = gust * 22.0 + ripple1 * (1.2 + gust * 2.8);
    final waveTip = gustLag * 34.0 + ripple2 * (1.8 + gustLag * 4.2);
    final waveLift = gust * 8.5 + ripple3 * (0.7 + gust * 1.8);

    canvas.save();
    canvas.translate(l.seatX, l.seatY);
    canvas.scale(l.figScale);

    // Warm golden-hour porcelain & glossy dark espresso-ink silk palette
    const skinLight = Color(0xFFFFF8F1);
    const skinMid = Color(0xFFFEE2D0);
    const skinShade = Color(0xFFECBFA9);
    const hairDeep = Color(0xFF171124);
    const hairMid = Color(0xFF2F1F3A);
    const hairSheen = Color(0xFF6B435A);
    const hairGoldRim = Color(0xFFF9C884);

    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;

    // -------------------------------------------------------------------------
    // 1. Warm backlit golden halo softly outlining her silhouette
    // -------------------------------------------------------------------------
    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-6, -42),
        62,
        [
          const Color(0xFFFFEBB8).withValues(alpha: 0.24),
          const Color(0xFFFFCD9A).withValues(alpha: 0.09),
          Colors.transparent,
        ],
        const [0.0, 0.55, 1.0],
      ),
    );
    canvas.drawCircle(const Offset(-6, -42), 62, fill);

    // -------------------------------------------------------------------------
    // 2. Long Silky Back Hair Layers — Cohesive Gossamer S-Wave Wind Physics!
    //    Calm (s=2.0): thick glossy curtain cascading behind her back & hips.
    //    Gust (s=6.5): unified multi-strand silky waves + feathery sunlit wisps
    //    sweeping gracefully down-and-left in organic sinuous S-curves (never
    //    disconnected paddles, never stiff spikes!).
    // -------------------------------------------------------------------------
    final billow = gust; // ~0.07 calm -> ~0.97 peak wind gust
    final backHairShader = const LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [hairMid, hairDeep, Color(0xFF140D22), Color(0xFF281A36)],
      stops: [0.0, 0.35, 0.72, 1.0],
    ).createShader(const Rect.fromLTWH(-56, -76, 74, 88));

    // Cohesive main back mane + sweeping wind-lifted silhouette flowing cleanly
    // from behind her crown & shoulders down her back, billowing gracefully
    // outward-left in undulating waves when the gust swells!
    final swayA = billow * 22.0 + ripple1 * (0.9 + billow * 2.2);
    final swayB = gustLag * 32.0 + ripple2 * (1.2 + gustLag * 3.2);
    final liftA = billow * 8.0 + ripple3 * (0.5 + billow * 1.5);

    // 2A. Sleek core back hair curtain flowing smoothly behind her back & hips
    //     (calm: graceful cascading drape; gust: aerodynamic silk S-curve
    //      tapering cleanly to a soft ribbon tip — zero bulky loop belly!)
    final mainMane = Path()
      ..moveTo(6.2, -70.0 + breath)
      ..cubicTo(
        13.2,
        -60.5 + breath,
        14.6 - swayA * 0.08,
        -44.0,
        12.8 - swayA * 0.22,
        -26.0,
      )
      ..cubicTo(
        10.8 - swayA * 0.42,
        -12.5,
        5.5 - swayB * 0.62,
        -3.5 - liftA * 0.12,
        -5.5 - swayB * 0.96,
        -3.0 - liftA * 0.20 + ripple1 * (0.6 + billow * 1.4),
      )
      // Tapered silky lower ribbon edge returning smoothly behind her waist
      ..cubicTo(
        -2.0 - swayB * 0.62,
        -10.5 - liftA * 0.22,
        1.5 - swayA * 0.36,
        -23.5 - liftA * 0.14,
        -1.5 - swayA * 0.16,
        -40.0 + breath * 0.5,
      )
      ..cubicTo(-3.2, -50.0 + breath, -2.5, -60.0 + breath, 6.2, -70.0 + breath)
      ..close();
    cache.setFillShader(backHairShader);
    canvas.drawPath(mainMane, fill);

    // 2B. Two graceful tapered wind-lifted silk locks + gossamer sunlit wisps
    //     flowing organically from behind her back hair cascade (never from chin/neck).
    if (billow > 0.10) {
      final wAlpha = ((billow - 0.10) / 0.90).clamp(0.0, 1.0);
      final wLift = wAlpha * 8.5;
      final wReach = wAlpha * 28.0;

      // Upper billowing silky S-wave lock sweeping smoothly from behind her shoulder
      final silkLockTop = Path()
        ..moveTo(8.0, -45.0 + breath)
        ..cubicTo(
          1.5 - wReach * 0.28,
          -39.0 - wLift * 0.16,
          -7.5 - wReach * 0.64,
          -34.5 - wLift * 0.34 + ripple2 * 1.6,
          -15.0 - wReach * 0.96,
          -28.5 - wLift * 0.24 + ripple1 * 1.9,
        )
        ..cubicTo(
          -9.5 - wReach * 0.68,
          -30.2 - wLift * 0.18 + ripple2 * 1.2,
          -1.0 - wReach * 0.30,
          -33.2 - wLift * 0.08,
          9.2,
          -37.0 + breath,
        )
        ..close();
      cache.setFillColor(hairDeep.withValues(alpha: 0.90 * wAlpha));
      canvas.drawPath(silkLockTop, fill);

      // Mid sleek tapered ribbon sweeping softly behind her waist & lower back
      final silkLockMid = Path()
        ..moveTo(8.5, -34.0)
        ..cubicTo(
          1.0 - wReach * 0.32,
          -26.5 - wLift * 0.12,
          -8.0 - wReach * 0.68,
          -20.5 - wLift * 0.26 + ripple1 * 1.5,
          -16.5 - wReach * 0.98,
          -14.5 - wLift * 0.18 + ripple2 * 1.8,
        )
        ..cubicTo(
          -9.5 - wReach * 0.68,
          -16.2 - wLift * 0.12 + ripple1 * 1.1,
          -1.5 - wReach * 0.32,
          -19.5 - wLift * 0.05,
          9.5,
          -25.5,
        )
        ..close();
      cache.setFillColor(hairMid.withValues(alpha: 0.86 * wAlpha));
      canvas.drawPath(silkLockMid, fill);

      // Gossamer sunlit individual wind-blown silk strands emerging from the mane
      final wisps = [
        (7.5, -44.0, -3.5, 1.10, -28.0, 1.05, true),
        (8.2, -39.5, -1.5, 1.16, -22.5, 0.85, false),
        (8.8, -33.5, 1.0, 1.12, -16.5, 0.90, true),
        (9.0, -26.5, 3.0, 1.04, -9.5, 0.80, false),
        (8.5, -19.5, 4.8, 0.94, -3.0, 0.95, true),
      ];
      for (var wi = 0; wi < wisps.length; wi++) {
        final sp = wisps[wi];
        final sx = sp.$1;
        final sy = sp.$2 + breath * 0.5;
        final reach = wReach * sp.$4;
        final rip =
            math.sin(s / _loop * _tau * 14.0 + wi * 1.1) * (2.0 * wAlpha);
        stroke
          ..strokeWidth = sp.$6
          ..color = (sp.$7 ? hairGoldRim : hairSheen)
              .withValues(alpha: (sp.$7 ? 0.56 : 0.70) * wAlpha);
        canvas.drawPath(
          Path()
            ..moveTo(sx, sy)
            ..cubicTo(
              sx - reach * 0.36,
              sy + sp.$3 - wLift * 0.28 + rip * 0.5,
              sx - reach * 0.74,
              sp.$5 - wLift * 0.46 - rip * 0.6,
              sx - reach - 8.5,
              sp.$5 - wLift * 0.25 + rip,
            ),
          stroke,
        );
      }
    }

    // -------------------------------------------------------------------------
    // 3. Flowing Cream-Ivory & Pastel-Peach Silk Dress Draped Over Tucked Knees
    // -------------------------------------------------------------------------
    cache.setFillColor(const Color(0xFF172620).withValues(alpha: 0.42));
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-10, 12.8), width: 72, height: 10.5),
      fill,
    );

    // Warm blush-peach silk underskirt pooling softly onto the grassy mound
    final underSkirt = Path()
      ..moveTo(11.0, -21.0)
      ..cubicTo(17.5, -9.5, 22.0, 2.5, 21.2, 11.5)
      ..cubicTo(7.5, 16.5, -14.5, 17.5, -36.5 - gust * 3.4, 13.0)
      ..cubicTo(-43.2 - gust * 4.2, 11.4, -44.8 - gust * 3.5, 6.2, -37.2, 2.2)
      ..cubicTo(-27.8, -4.0, -15.5, -14.0, -6.0, -22.0)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFE5D4),
          Color(0xFFF4BFA9),
          Color(0xFFD69389),
        ],
      ).createShader(const Rect.fromLTWH(-46, -24, 70, 42)),
    );
    canvas.drawPath(underSkirt, fill);

    // Luminous opaque cream-ivory silk dress draping smoothly over bent knees
    final mainSkirt = Path()
      ..moveTo(-4.0, -24.5)
      ..cubicTo(-13.5, -19.5, -24.5, -13.8, -29.5, -6.2)
      ..cubicTo(-33.0, -0.2, -35.0 - gust * 2.4, 6.2, -38.5 - gust * 4.0, 11.6)
      ..cubicTo(
        -24.0 - gust * 2.0,
        15.2 + ripple1 * 0.55,
        -6.0,
        15.0 - ripple2 * 0.45,
        13.8,
        11.2,
      )
      ..cubicTo(17.2, 2.8, 15.2, -10.5, 9.6, -23.5)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFFCF6),
          Color(0xFFFFEFE1),
          Color(0xFFF6D3C1),
          Color(0xFFE0AE9F),
        ],
        stops: [0.0, 0.38, 0.74, 1.0],
      ).createShader(const Rect.fromLTWH(-42, -26, 62, 42)),
    );
    canvas.drawPath(mainSkirt, fill);

    // Sheer pastel-peach front silk drape over her knees
    final frontFlap = Path()
      ..moveTo(-2.5, -23.5)
      ..cubicTo(-10.5, -14.2, -19.0, -5.8, -24.2 - gust * 2.8, 6.8)
      ..cubicTo(
        -15.5 - gust * 2.2,
        11.2 + ripple2 * 0.65,
        -5.0 - gust * 1.2,
        11.0,
        3.6 - gust * 0.5,
        7.6,
      )
      ..cubicTo(5.2, -4.0, 5.6, -14.0, 5.6, -23.0)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFFFFDF9).withValues(alpha: 0.90),
          const Color(0xFFFFE6D6).withValues(alpha: 0.72),
          const Color(0xFFF6C3B0).withValues(alpha: 0.54),
        ],
      ).createShader(const Rect.fromLTWH(-28, -24, 38, 36)),
    );
    canvas.drawPath(frontFlap, fill);

    // Sculpted soft silk folds across her lap & skirt
    stroke
      ..strokeWidth = 0.85
      ..color = const Color(0xFFD69A8D).withValues(alpha: 0.46);
    for (final fold in const [
      [-1.0, -20.0, -14.0, -9.0, -26.5, 7.8],
      [2.5, -19.5, -5.5, -6.5, -13.5, 11.2],
      [6.5, -19.0, 4.5, -5.5, 0.5, 11.6],
      [9.5, -18.0, 12.5, -5.0, 12.0, 9.6],
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(fold[0], fold[1])
          ..quadraticBezierTo(fold[2], fold[3], fold[4] - gust * 1.5, fold[5]),
        stroke,
      );
    }
    stroke
      ..strokeWidth = 1.05
      ..color = const Color(0xFFFFF8E2).withValues(alpha: 0.85);
    canvas.drawPath(
      Path()
        ..moveTo(-4.0, -24.5)
        ..cubicTo(-13.5, -19.5, -24.5, -13.8, -29.5, -6.2),
      stroke,
    );

    // -------------------------------------------------------------------------
    // 4. Far Arm (Her Left Arm) Clearly Reaching Forward to Hold the Book Left
    // -------------------------------------------------------------------------
    final farArmPath = Path()
      ..moveTo(-4.4, -44.8 + breath)
      ..cubicTo(-10.2, -40.2 + breath, -14.0, -34.2, -16.2, -29.0)
      ..cubicTo(-20.2, -27.4, -24.0, -26.4, -27.4, -25.2)
      ..lineTo(-26.0, -21.8)
      ..cubicTo(-21.2, -22.8, -15.4, -24.0, -11.4, -26.4)
      ..cubicTo(-8.8, -31.8, -6.0, -36.8, -1.2, -41.0 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [skinLight, skinMid, skinShade],
      ).createShader(const Rect.fromLTWH(-28, -46, 28, 26)),
    );
    canvas.drawPath(farArmPath, fill);

    // Soft blush-cream upper left sleeve with dainty gold cuff rim
    final farSleeve = Path()
      ..moveTo(-4.8, -45.6 + breath)
      ..cubicTo(-11.2, -41.6 + breath, -15.2, -36.0, -17.4, -30.5)
      ..cubicTo(-14.0, -28.0, -10.8, -28.0, -8.8, -29.6)
      ..cubicTo(-6.0, -34.4, -3.2, -38.8, -0.4, -42.4 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        colors: [Color(0xFFFFF2E6), Color(0xFFF3C6B4)],
      ).createShader(const Rect.fromLTWH(-18, -46, 19, 19)),
    );
    canvas.drawPath(farSleeve, fill);
    stroke
      ..strokeWidth = 0.7
      ..color = const Color(0xFFE7B88A).withValues(alpha: 0.78);
    canvas.drawLine(
      const Offset(-17.0, -30.4),
      const Offset(-9.0, -29.6),
      stroke,
    );

    // -------------------------------------------------------------------------
    // 5. Graceful Torso, Modernized Áo Dài Bodice & Wind-Swept Waist Sash
    // -------------------------------------------------------------------------
    final bodice = Path()
      ..moveTo(-4.8, -46.2 + breath)
      ..cubicTo(-1.0, -48.8 + breath, 5.2, -48.8 + breath, 8.8, -45.2 + breath)
      ..cubicTo(11.8, -38.2 + breath, 12.2, -30.2, 9.6, -23.0)
      ..lineTo(-3.8, -23.8)
      ..cubicTo(-5.6, -31.5, -6.2, -39.2 + breath, -4.8, -46.2 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFFDF8),
          Color(0xFFFFECDD),
          Color(0xFFF2C6B5),
        ],
      ).createShader(const Rect.fromLTWH(-7, -50, 21, 28)),
    );
    canvas.drawPath(bodice, fill);

    // Delicate standing silk collar with golden trim
    final collarPath = Path()
      ..moveTo(-3.0, -47.6 + breath)
      ..quadraticBezierTo(1.2, -45.5 + breath, 5.4, -47.2 + breath)
      ..lineTo(5.0, -49.4 + breath)
      ..quadraticBezierTo(1.2, -47.8 + breath, -2.6, -49.6 + breath)
      ..close();
    cache.setFillColor(const Color(0xFFFFF8F0));
    canvas.drawPath(collarPath, fill);
    stroke
      ..strokeWidth = 0.72
      ..color = const Color(0xFFE7B88B).withValues(alpha: 0.82);
    canvas.drawPath(
      Path()
        ..moveTo(-2.6, -47.8 + breath)
        ..quadraticBezierTo(1.2, -45.8 + breath, 5.0, -47.4 + breath),
      stroke,
    );

    // Delicate dusty-rose waist sash + fluttering ribbon tails
    final sashPath = Path()
      ..moveTo(-4.2, -25.2)
      ..quadraticBezierTo(2.8, -23.6, 10.2, -24.4)
      ..lineTo(9.8, -21.2)
      ..quadraticBezierTo(2.8, -20.5, -4.0, -22.2)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        colors: [Color(0xFFF2A08E), Color(0xFFD7736E)],
      ).createShader(const Rect.fromLTWH(-5, -26, 16, 6)),
    );
    canvas.drawPath(sashPath, fill);

    cache.setFillColor(const Color(0xFFE9887B));
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-2.0, -22.6), width: 3.8, height: 2.8),
      fill,
    );
    for (final (ox, len, mult) in const [(-2.6, 18.5, 1.0), (-1.2, 14.5, 0.78)]) {
      final rw = (gust * 16.5 + ripple2 * (1.2 + gust * 2.4)) * mult;
      final rl = gust * 5.2 * mult;
      stroke
        ..strokeWidth = 1.65
        ..color = Color.lerp(
          const Color(0xFFF5A997),
          const Color(0xFFD87871),
          mult == 1.0 ? 0.0 : 0.45,
        )!;
      canvas.drawPath(
        Path()
          ..moveTo(ox, -21.8)
          ..cubicTo(
            ox - 3.4 - rw * 0.35,
            -21.8 + len * 0.38 - rl * 0.25,
            ox - 6.8 - rw * 0.75,
            -21.8 + len * 0.72 - rl * 0.65,
            ox - 10.2 - rw,
            -21.8 + len - rl,
          ),
        stroke,
      );
    }

    // -------------------------------------------------------------------------
    // 6. Open Hardcover Book + Reflected Page Light + Gentle Breeze Page Ripple
    // -------------------------------------------------------------------------
    _paintOpenBook(canvas, gust, ripple1);

    // Delicate left hand & curled fingers wrapping around the left cover edge!
    cache.setFillColor(skinLight);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(-27.8, -26.0), width: 4.5, height: 3.6),
        const Radius.circular(1.7),
      ),
      fill,
    );
    stroke
      ..strokeWidth = 0.55
      ..color = skinShade;
    canvas.drawLine(
      const Offset(-29.1, -26.6),
      const Offset(-26.4, -26.3),
      stroke,
    );
    canvas.drawLine(
      const Offset(-29.0, -25.3),
      const Offset(-26.4, -25.1),
      stroke,
    );

    // -------------------------------------------------------------------------
    // 7. Near Arm (Her Right Arm), Distinct Sculpted Pastel-Blush Bell Sleeve
    //    & Delicate Right Hand Clearly Supporting the Open Book
    // -------------------------------------------------------------------------
    final rShoulder = Offset(7.2, -44.0 + breath);
    final rElbow = Offset(2.6, -27.2 + breath * 0.4);
    final rWrist = Offset(-10.2, -23.4);

    // Subtle shadow cast by her near arm onto her bodice for crystal-clear depth
    cache.setFillColor(const Color(0xFFCC9388).withValues(alpha: 0.28));
    canvas.drawPath(
      Path()
        ..moveTo(rShoulder.dx - 2.6, rShoulder.dy)
        ..cubicTo(
          rShoulder.dx - 4.8,
          rShoulder.dy + 8.5,
          rElbow.dx - 5.2,
          rElbow.dy + 4.0,
          rWrist.dx + 4.0,
          rWrist.dy + 4.4,
        )
        ..lineTo(rWrist.dx + 5.2, rWrist.dy + 0.8)
        ..cubicTo(
          rElbow.dx - 1.5,
          rElbow.dy - 1.5,
          rShoulder.dx - 0.5,
          rShoulder.dy + 2.0,
          rShoulder.dx - 2.6,
          rShoulder.dy,
        )
        ..close(),
      fill,
    );

    // Distinct warm pastel-peach/blush silk bell sleeve draping naturally down
    final nearSleeve = Path()
      ..moveTo(rShoulder.dx + 2.2, rShoulder.dy - 1.8)
      ..cubicTo(
        rShoulder.dx + 5.0,
        rShoulder.dy + 6.8,
        rElbow.dx + 5.2,
        rElbow.dy + 3.4,
        rWrist.dx + 4.5,
        rWrist.dy + 3.6,
      )
      ..cubicTo(
        rWrist.dx + 1.8,
        rWrist.dy + 5.8 + gust * 1.4,
        rElbow.dx - 1.4,
        rElbow.dy + 8.4 + gust * 1.2,
        rElbow.dx - 4.5,
        rElbow.dy + 2.0,
      )
      ..cubicTo(
        rShoulder.dx - 3.8,
        rShoulder.dy + 6.4,
        rShoulder.dx - 3.4,
        rShoulder.dy + 0.5,
        rShoulder.dx - 2.2,
        rShoulder.dy - 1.2,
      )
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFF4EA),
          Color(0xFFFBD9C9),
          Color(0xFFEBB6A6),
        ],
      ).createShader(const Rect.fromLTWH(-14, -47, 27, 32)),
    );
    canvas.drawPath(nearSleeve, fill);
    stroke
      ..strokeWidth = 0.72
      ..color = const Color(0xFFD69A8D).withValues(alpha: 0.62);
    canvas.drawPath(nearSleeve, stroke);
    // Dainty gold cuff trim separating sleeve from her porcelain wrist
    stroke
      ..strokeWidth = 0.85
      ..color = const Color(0xFFE8BC84).withValues(alpha: 0.88);
    canvas.drawLine(
      Offset(rWrist.dx + 4.2, rWrist.dy - 1.4),
      Offset(rWrist.dx + 4.4, rWrist.dy + 3.4),
      stroke,
    );

    // Slender porcelain right forearm & wrist emerging clearly from the cuff
    final rightForearm = Path()
      ..moveTo(rWrist.dx + 4.2, rWrist.dy - 1.4)
      ..quadraticBezierTo(
        rWrist.dx + 0.2,
        rWrist.dy - 1.8,
        rWrist.dx - 3.2,
        rWrist.dy - 1.1,
      )
      ..lineTo(rWrist.dx - 2.8, rWrist.dy + 1.9)
      ..quadraticBezierTo(
        rWrist.dx + 0.8,
        rWrist.dy + 2.3,
        rWrist.dx + 4.6,
        rWrist.dy + 2.2,
      )
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [skinLight, skinMid],
      ).createShader(const Rect.fromLTWH(-15, -26, 12, 7)),
    );
    canvas.drawPath(rightForearm, fill);

    // Delicate right hand & curved fingers gently cradling the right book cover
    final handCenter = Offset(rWrist.dx - 3.6, rWrist.dy - 0.1);
    cache.setFillColor(skinLight);
    canvas.drawOval(
      Rect.fromCenter(center: handCenter, width: 5.5, height: 3.6),
      fill,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: handCenter.translate(-1.3, -1.6),
        width: 3.3,
        height: 1.55,
      ),
      fill,
    );
    stroke
      ..strokeWidth = 0.52
      ..color = skinShade;
    canvas.drawLine(
      handCenter.translate(-2.0, -0.3),
      handCenter.translate(0.5, -0.1),
      stroke,
    );
    canvas.drawLine(
      handCenter.translate(-1.8, 0.8),
      handCenter.translate(0.6, 0.9),
      stroke,
    );

    // -------------------------------------------------------------------------
    // 8. Slender Natural Neck & Exquisite Serene Vietnamese Mỹ Nhân Face
    // -------------------------------------------------------------------------
    final neck = Path()
      ..moveTo(-1.8, -54.8 + breath)
      ..lineTo(3.4, -54.2 + breath)
      ..cubicTo(3.8, -51.4 + breath, 4.2, -49.0 + breath, 4.4, -47.0 + breath)
      ..lineTo(-2.2, -47.4 + breath)
      ..cubicTo(-2.0, -49.8 + breath, -2.0, -52.2 + breath, -1.8, -54.8 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [skinMid, skinShade],
      ).createShader(const Rect.fromLTWH(-3, -55, 8, 9)),
    );
    canvas.drawPath(neck, fill);

    // Soft warm chin shadow blending seamlessly onto upper neck
    cache.setFillColor(const Color(0xFFD9A395).withValues(alpha: 0.42));
    canvas.drawOval(
      Rect.fromCenter(center: Offset(0.4, -53.2 + breath), width: 5.2, height: 2.5),
      fill,
    );

    // Head frame: naturally settled on the neck, tilted softly ~11° down-left
    // gazing lovingly at her open book!
    canvas.save();
    canvas.translate(-0.2, -64.4 + breath);
    canvas.rotate(-0.19);

    // Refined luminous porcelain 3/4 oval-heart face silhouette with a softly
    // tapered graceful chin
    final face = Path()
      ..moveTo(-0.6, -11.8)
      ..cubicTo(6.6, -11.8, 10.2, -5.8, 9.2, 1.6)
      ..cubicTo(8.2, 6.8, 3.6, 10.4, -1.6, 11.2)
      ..cubicTo(-5.8, 11.6, -8.8, 9.2, -10.2, 5.8)
      ..cubicTo(-11.2, 3.0, -11.4, -0.4, -10.8, -4.0)
      ..cubicTo(-10.1, -8.0, -6.8, -11.8, -0.6, -11.8)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [skinLight, skinMid, Color(0xFFF3C8B6)],
        stops: [0.0, 0.68, 1.0],
      ).createShader(const Rect.fromLTWH(-12, -12, 23, 24)),
    );
    canvas.drawPath(face, fill);

    // Subtle warm golden-apricot light reflecting up from the sunlit open book
    // pages onto her chin and lower cheek
    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-7.2, 9.2),
        7.0,
        [
          const Color(0xFFFFE4A6).withValues(alpha: 0.24),
          Colors.transparent,
        ],
      ),
    );
    canvas.drawPath(face, fill);

    // Delicate ear peeking from behind tucked hair + luminous pearl earring
    cache.setFillColor(skinMid);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(3.8, 2.0), width: 3.3, height: 5.0),
      fill,
    );
    cache.setFillColor(const Color(0xFFFFF8E8));
    canvas.drawCircle(const Offset(3.6, 4.8), 1.05, fill);

    // Warm sunlit rose-peach cheek blush (luminous & tender)
    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-5.0, 3.0),
        4.2,
        [
          const Color(0xFFF68A94).withValues(alpha: 0.34),
          Colors.transparent,
        ],
      ),
    );
    canvas.drawCircle(const Offset(-5.0, 3.0), 4.2, fill);
    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-9.4, 3.0),
        2.6,
        [
          const Color(0xFFF68A94).withValues(alpha: 0.22),
          Colors.transparent,
        ],
      ),
    );
    canvas.drawCircle(const Offset(-9.4, 3.0), 2.6, fill);

    // Refined willow-arched brows
    stroke
      ..strokeWidth = 0.58
      ..color = const Color(0xFF472C36);
    canvas.drawPath(
      Path()
        ..moveTo(-5.6, -3.6)
        ..quadraticBezierTo(-3.5, -4.5, -1.4, -3.4),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10.0, -3.5)
        ..quadraticBezierTo(-8.9, -4.2, -7.8, -3.5),
      stroke,
    );

    // Peaceful lowered reading eyelids & delicate dark-espresso sweeping lashes
    stroke
      ..strokeWidth = 0.40
      ..color = const Color(0xFFD69F91).withValues(alpha: 0.68);
    canvas.drawPath(
      Path()
        ..moveTo(-5.4, -2.0)
        ..quadraticBezierTo(-3.5, -2.6, -1.6, -1.8),
      stroke,
    );
    stroke
      ..strokeWidth = 0.82
      ..color = const Color(0xFF261524);
    canvas.drawPath(
      Path()
        ..moveTo(-5.8, -1.0)
        ..quadraticBezierTo(-3.6, 0.35, -1.4, -0.75),
      stroke,
    );
    // Dainty fluttering outer eyelash wisps
    stroke.strokeWidth = 0.52;
    canvas.drawLine(const Offset(-1.6, -0.65), const Offset(-0.7, -1.2), stroke);
    canvas.drawLine(const Offset(-2.1, -0.42), const Offset(-1.1, -0.6), stroke);
    // Far eye lowered lash (foreshortened cleanly in 3/4 view)
    stroke.strokeWidth = 0.78;
    canvas.drawPath(
      Path()
        ..moveTo(-10.0, -1.0)
        ..quadraticBezierTo(-8.9, 0.15, -7.8, -0.75),
      stroke,
    );

    // Subtle sunlit nose bridge highlight & soft dainty shadow
    stroke
      ..strokeWidth = 0.50
      ..color = const Color(0xFFFFFDF9).withValues(alpha: 0.85);
    canvas.drawPath(
      Path()
        ..moveTo(-7.6, -2.2)
        ..quadraticBezierTo(-8.2, -0.4, -8.6, 1.0),
      stroke,
    );
    stroke
      ..strokeWidth = 0.44
      ..color = const Color(0xFFD9A395).withValues(alpha: 0.70);
    canvas.drawArc(
      const Rect.fromLTWH(-9.0, 0.6, 1.7, 1.1),
      0.3,
      2.2,
      false,
      stroke,
    );

    // Soft rose-coral lips with a gentle, blissful reading half-smile!
    cache.setFillColor(const Color(0xFFE36E80));
    canvas.drawPath(
      Path()
        ..moveTo(-8.5, 4.4)
        ..quadraticBezierTo(-6.9, 4.9, -5.2, 4.2)
        ..quadraticBezierTo(-6.8, 6.1, -8.5, 4.9)
        ..close(),
      fill,
    );
    // Delicate warm smile highlight on lower lip
    cache.setFillColor(const Color(0xFFFFE0E4).withValues(alpha: 0.82));
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-6.9, 5.15), width: 1.5, height: 0.50),
      fill,
    );

    // Sculpted silky dark crown hair framing her forehead & tucked cleanly
    // behind her ear (no harsh slash across her cheek!)
    final crown = Path()
      ..moveTo(-8.8, -6.2)
      ..cubicTo(-10.5, -13.0, -1.0, -15.8, 6.6, -12.8)
      ..cubicTo(12.6, -10.4, 14.0, -1.8, 11.6, 6.2)
      ..cubicTo(9.6, 10.8, 6.4, 9.6, 5.2, 4.2)
      ..cubicTo(4.8, 1.0, 4.6, -2.6, 2.2, -5.8)
      ..cubicTo(-0.6, -8.6, -4.8, -9.2, -8.8, -6.2)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [hairSheen, hairMid, hairDeep],
        stops: [0.0, 0.36, 1.0],
      ).createShader(const Rect.fromLTWH(-12, -16, 27, 27)),
    );
    canvas.drawPath(crown, fill);

    // Silky golden-hour crown sheen arc
    stroke
      ..strokeWidth = 1.25
      ..color = const Color(0xFFFFDEAE).withValues(alpha: 0.50);
    canvas.drawPath(
      Path()
        ..moveTo(-5.8, -10.8)
        ..cubicTo(-1.4, -13.4, 4.0, -12.6, 7.8, -9.6),
      stroke,
    );

    // Soft parted curtain bangs curving gently around her forehead & temple
    // (swaying delicately in the breeze without ever forming a stiff beak!)
    final bangSway = gust * 2.2 + ripple1 * (0.35 + gust * 0.65);
    cache.setFillColor(hairMid);
    // Left-temple soft curved framing wisp
    canvas.drawPath(
      Path()
        ..moveTo(-6.2, -9.8)
        ..cubicTo(
          -9.2 - bangSway * 0.35,
          -8.6,
          -10.8 - bangSway * 0.72,
          -6.2,
          -10.6 - bangSway * 0.85,
          -3.6,
        )
        ..cubicTo(
          -9.5 - bangSway * 0.45,
          -5.5,
          -8.0,
          -7.2,
          -4.2,
          -8.6,
        )
        ..close(),
      fill,
    );
    // Right-temple delicate sweeping lock curving cleanly back toward her ear
    canvas.drawPath(
      Path()
        ..moveTo(-3.4, -9.2)
        ..cubicTo(0.2, -8.0, 2.4, -5.2, 3.0, -1.6)
        ..cubicTo(3.8, -4.6, 2.8, -7.8, -0.4, -9.8)
        ..close(),
      fill,
    );

    // Dainty cream-peach blossom hairclip tucked softly behind her ear
    const clipPos = Offset(5.0, -2.0);
    cache.setFillColor(const Color(0xFFFFE5CE));
    for (var k = 0; k < 5; k++) {
      final a = k * _tau / 5.0 - 0.3;
      canvas.drawCircle(
        clipPos + Offset(math.cos(a) * 1.85, math.sin(a) * 1.85),
        1.4,
        fill,
      );
    }
    cache.setFillColor(const Color(0xFFF6C05A));
    canvas.drawCircle(clipPos, 0.95, fill);

    canvas.restore(); // exit head tilt

    // -------------------------------------------------------------------------
    // 9. Front Shoulder Silky Hair Cascade (draping gracefully down her near
    //    shoulder & sweeping softly BELOW her open book in a golden S-wave!)
    // -------------------------------------------------------------------------
    final frontTress = Path()
      ..moveTo(8.4, -57.5 + breath)
      ..cubicTo(
        12.2,
        -48.5 + breath,
        13.0 - waveMid * 0.08,
        -37.0,
        11.2 - waveMid * 0.22,
        -25.0,
      )
      ..cubicTo(
        8.8 - waveTip * 0.42,
        -15.5,
        3.2 - waveTip * 0.62,
        -9.5 - waveLift * 0.16,
        -3.2 - waveTip * 0.78,
        -6.5 - waveLift * 0.18 + ripple1 * (0.7 + billow * 1.4),
      )
      ..cubicTo(
        2.8 - waveTip * 0.48,
        -12.5 - waveLift * 0.12,
        7.2 - waveMid * 0.20,
        -22.5,
        8.2 - waveMid * 0.05,
        -34.5,
      )
      ..cubicTo(8.6, -43.5 + breath, 7.0, -52.0 + breath, 8.4, -57.5 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomLeft,
        colors: [hairMid, hairDeep],
      ).createShader(const Rect.fromLTWH(-34, -59, 50, 54)),
    );
    canvas.drawPath(frontTress, fill);

    // Warm golden sunlit specular highlight along the flowing shoulder lock
    stroke
      ..strokeWidth = 0.85
      ..color = hairGoldRim.withValues(alpha: 0.44 + 0.32 * gust);
    canvas.drawPath(
      Path()
        ..moveTo(8.8, -51.0 + breath)
        ..cubicTo(
          10.4 - waveMid * 0.06,
          -38.5,
          8.4 - waveMid * 0.24,
          -24.5,
          -1.8 - waveTip * 0.72,
          -7.6 - waveLift * 0.16 + ripple1 * (0.6 + billow * 1.2),
        ),
      stroke,
    );

    canvas.restore();
  }

  /// Open hardcover book cradled naturally in both hands above her lap, with
  /// warm reflected golden page light, subtle text hints, and gentle page ripple.
  void _paintOpenBook(Canvas canvas, double gust, double ripple) {
    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;

    canvas.save();
    canvas.translate(-19.2, -26.6);
    canvas.rotate(0.26);

    // Soft golden reflected light aura radiating gently off the open pages
    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(0, -3),
        20,
        [
          const Color(0xFFFFEEB6).withValues(alpha: 0.34),
          const Color(0xFFFFD488).withValues(alpha: 0.12),
          Colors.transparent,
        ],
        const [0.0, 0.52, 1.0],
      ),
    );
    canvas.drawCircle(const Offset(0, -3), 20, fill);

    // Warm rose-burgundy hardcover binding underneath
    final cover = Path()
      ..moveTo(-14.0, 0.4)
      ..quadraticBezierTo(-7.0, 2.8, 0.0, 4.4)
      ..quadraticBezierTo(7.0, 2.8, 14.0, 0.4)
      ..lineTo(13.4, 2.6)
      ..quadraticBezierTo(6.8, 4.8, 0.0, 6.2)
      ..quadraticBezierTo(-6.8, 4.8, -13.4, 2.6)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        colors: [Color(0xFF833D48), Color(0xFF5D2733), Color(0xFF833D48)],
      ).createShader(const Rect.fromLTWH(-15, 0, 30, 7)),
    );
    canvas.drawPath(cover, fill);

    // Gold spine trim accent
    stroke
      ..strokeWidth = 0.65
      ..color = const Color(0xFFEEC87E).withValues(alpha: 0.85);
    canvas.drawLine(const Offset(-2.2, 5.4), const Offset(2.2, 5.4), stroke);

    // Creamy page-block edge thickness
    final edge = Path()
      ..moveTo(-13.0, -0.4)
      ..quadraticBezierTo(-6.5, 1.8, 0.0, 3.3)
      ..quadraticBezierTo(6.5, 1.8, 13.0, -0.4)
      ..lineTo(13.0, 1.0)
      ..quadraticBezierTo(6.5, 3.2, 0.0, 4.6)
      ..quadraticBezierTo(-6.5, 3.2, -13.0, 1.0)
      ..close();
    cache.setFillColor(const Color(0xFFE8D4B6));
    canvas.drawPath(edge, fill);

    // Open curved LEFT page
    final leftPage = Path()
      ..moveTo(0.0, 3.2)
      ..cubicTo(-4.8, 0.2, -9.6, -1.8, -13.2, -0.8)
      ..lineTo(-10.6, -11.4)
      ..cubicTo(-7.0, -12.8, -3.2, -10.8, 0.0, -7.8)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFEF8), Color(0xFFF6E8CC)],
      ).createShader(const Rect.fromLTWH(-14, -13, 15, 17)),
    );
    canvas.drawPath(leftPage, fill);

    // Open curved RIGHT page
    final rightPage = Path()
      ..moveTo(0.0, 3.2)
      ..cubicTo(4.8, 0.2, 9.6, -1.8, 13.2, -0.8)
      ..lineTo(10.6, -11.4)
      ..cubicTo(7.0, -12.8, 3.2, -10.8, 0.0, -7.8)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xFFFFF9EC), Color(0xFFEBD6B4)],
      ).createShader(const Rect.fromLTWH(0, -13, 15, 17)),
    );
    canvas.drawPath(rightPage, fill);

    // Center spine crease shadow
    stroke
      ..strokeWidth = 0.72
      ..color = const Color(0xFFB89A78).withValues(alpha: 0.78);
    canvas.drawLine(const Offset(0.0, -7.8), const Offset(0.0, 3.2), stroke);

    // Delicate printed text-line hints
    stroke
      ..strokeWidth = 0.42
      ..color = const Color(0xFF9C8166).withValues(alpha: 0.48);
    for (var i = 0; i < 4; i++) {
      final y = -8.4 + i * 2.15;
      canvas.drawLine(Offset(-9.2, y - 0.6), Offset(-2.6, y + 0.8), stroke);
      canvas.drawLine(Offset(2.6, y + 0.8), Offset(9.0, y - 0.6), stroke);
    }

    // Gentle slow-motion breeze page ripple during wind gusts!
    final lift = ((gust - 0.25) / 0.75).clamp(0.0, 1.0);
    if (lift > 0.02) {
      final archX = 9.0 - lift * 13.2 + ripple * 0.45;
      final archY = -11.4 - math.sin(lift * math.pi) * 4.5;
      final flutterPage = Path()
        ..moveTo(0.0, 3.0)
        ..quadraticBezierTo(archX * 0.55, -2.5 - lift * 2.8, archX, archY + 9.2)
        ..lineTo(archX * 0.92, archY)
        ..quadraticBezierTo(archX * 0.45, -10.5 - lift * 2.4, 0.0, -7.8)
        ..close();
      cache.setFillColor(const Color(0xFFFFFCF2).withValues(alpha: 0.90));
      canvas.drawPath(flutterPage, fill);
      stroke
        ..strokeWidth = 0.48
        ..color = const Color(0xFFD9BE99).withValues(alpha: 0.68);
      canvas.drawPath(flutterPage, stroke);
    }

    canvas.restore();
  }

  // ===========================================================================
  // Dynamic Layer: Multi-Depth Delicate Grass & Painterly Wildflower Meadow
  // ===========================================================================

  void _paintMeadowBack(Canvas canvas, _Layout l, double s) {
    _paintGrassLayer(canvas, l, s, minDepth: 0.0, maxDepth: 0.46);
    _paintFlowerLayer(canvas, l, s, minDepth: 0.0, maxDepth: 0.48);
  }

  void _paintMeadowFront(Canvas canvas, _Layout l, double s) {
    _paintGrassLayer(canvas, l, s, minDepth: 0.46, maxDepth: 1.01);
    _paintFlowerLayer(canvas, l, s, minDepth: 0.48, maxDepth: 1.01);
  }

  /// Slender, gracefully tapered grass blades sweeping in a traveling wind wave.
  void _paintGrassLayer(
    Canvas canvas,
    _Layout l,
    double s, {
    required double minDepth,
    required double maxDepth,
  }) {
    final path = cache.workPath;
    const colors = [
      Color(0xFF2B4835),
      Color(0xFF496E41),
      Color(0xFF7D9A4C),
    ];
    final scNorm = l.figScale.clamp(0.82, 1.32);

    for (final g in _grassBlades) {
      if (g.depth < minDepth || g.depth >= maxDepth) continue;
      final x = l.w * g.nx;
      final topY = l.meadowTopY(g.nx);
      final y = ui.lerpDouble(topY + 2.0, l.h + 4.0, g.depth)!;

      final waveGust = _windGust(s, lag: (1.0 - g.nx) * 0.95);
      final sway = -(waveGust * (7.5 + g.depth * 9.5)) +
          math.sin(s / _loop * _tau * 8.0 + g.phase) * (1.2 + waveGust * 1.8);
      final bh = g.height * (0.70 + 0.34 * scNorm);
      // Slender delicate blade width (avoids thick dark spikes!)
      final baseHalf = (0.42 + g.depth * 0.36) * scNorm;
      final ctrlX = x + (g.lean + sway) * 0.38;
      final ctrlY = y - bh * 0.56;
      final tipX = x + g.lean + sway;
      final tipY = y - bh;

      path
        ..reset()
        ..moveTo(x - baseHalf, y)
        ..quadraticBezierTo(ctrlX - baseHalf * 0.32, ctrlY, tipX, tipY)
        ..quadraticBezierTo(ctrlX + baseHalf * 0.32, ctrlY, x + baseHalf, y)
        ..close();

      cache.setFillColor(
        colors[g.shade].withValues(alpha: 0.68 + g.depth * 0.25),
      );
      canvas.drawPath(path, cache.fillPaint);
    }
  }

  /// Four distinct botanical wildflowers catching the golden-hour breeze.
  void _paintFlowerLayer(
    Canvas canvas,
    _Layout l,
    double s, {
    required double minDepth,
    required double maxDepth,
  }) {
    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;
    final path = cache.workPath;
    final scNorm = l.figScale.clamp(0.82, 1.35);

    for (final f in _wildflowers) {
      if (f.depth < minDepth || f.depth >= maxDepth) continue;
      final baseX = l.w * f.nx;
      final topY = l.meadowTopY(f.nx);
      final baseY = ui.lerpDouble(topY + 4.0, l.h - 2.0, f.depth)!;

      final waveGust = _windGust(s, lag: (1.0 - f.nx) * 0.95);
      final sway = -(waveGust * (8.5 + f.depth * 10.5)) +
          math.sin(s / _loop * _tau * 6.0 + f.phase) * (1.4 + waveGust * 2.1);
      final stemH = f.stemH * scNorm;
      final head = Offset(baseX + sway + f.tilt * 5.5, baseY - stemH);

      path
        ..reset()
        ..moveTo(baseX, baseY)
        ..quadraticBezierTo(
          baseX + sway * 0.38,
          baseY - stemH * 0.54,
          head.dx,
          head.dy,
        );
      stroke
        ..strokeWidth = (0.76 + f.depth * 0.44) * scNorm
        ..color = Color.lerp(
          const Color(0xFF395D3D),
          const Color(0xFF6B8A49),
          f.depth,
        )!;
      canvas.drawPath(path, stroke);

      final r = f.scale * 4.3 * scNorm;
      final headAngle = (sway * 0.024 + f.tilt).clamp(-0.62, 0.52);

      canvas.save();
      canvas.translate(head.dx, head.dy);
      canvas.rotate(headAngle);

      switch (f.kind) {
        case _FlowerKind.cosmosGold:
          for (var p = 0; p < 6; p++) {
            canvas.save();
            canvas.rotate(p * _tau / 6.0 + f.phase);
            cache.setFillColor(
              p.isEven ? const Color(0xFFFFCF66) : const Color(0xFFF3A148),
            );
            canvas.drawOval(
              Rect.fromCenter(
                center: Offset(0, -r * 0.80),
                width: r * 0.64,
                height: r * 1.28,
              ),
              fill,
            );
            canvas.restore();
          }
          cache.setFillColor(const Color(0xFF9E521C));
          canvas.drawCircle(Offset.zero, r * 0.34, fill);
          cache.setFillColor(const Color(0xFFFFF0A8));
          canvas.drawCircle(Offset(-r * 0.07, -r * 0.07), r * 0.16, fill);

        case _FlowerKind.blushPoppy:
          cache.setFillColor(const Color(0xFFE77E8B));
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(-r * 0.44, -r * 0.24),
              width: r * 1.12,
              height: r * 1.15,
            ),
            fill,
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(r * 0.44, -r * 0.24),
              width: r * 1.12,
              height: r * 1.15,
            ),
            fill,
          );
          cache.setFillColor(const Color(0xFFFFB8B8));
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(0, -r * 0.48),
              width: r * 1.05,
              height: r * 0.92,
            ),
            fill,
          );
          cache.setFillColor(const Color(0xFFFFD5CE));
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(0, r * 0.12),
              width: r * 1.26,
              height: r * 0.98,
            ),
            fill,
          );
          cache.setFillColor(const Color(0xFFB85466));
          canvas.drawCircle(Offset(0, -r * 0.08), r * 0.22, fill);
          cache.setFillColor(const Color(0xFFFFE598));
          canvas.drawCircle(Offset(-r * 0.06, -r * 0.12), r * 0.10, fill);

        case _FlowerKind.ivoryDaisy:
          for (var p = 0; p < 7; p++) {
            canvas.save();
            canvas.rotate(p * _tau / 7.0 + f.phase * 0.5);
            cache.setFillColor(
              p.isEven ? const Color(0xFFFFFDF5) : const Color(0xFFF6ECD8),
            );
            canvas.drawOval(
              Rect.fromCenter(
                center: Offset(0, -r * 0.74),
                width: r * 0.48,
                height: r * 1.14,
              ),
              fill,
            );
            canvas.restore();
          }
          cache.setFillColor(const Color(0xFFF5B842));
          canvas.drawCircle(Offset.zero, r * 0.34, fill);

        case _FlowerKind.lavenderSpike:
          for (var k = 0; k < 5; k++) {
            final fy = -k * r * 0.52;
            final side = k.isEven ? -r * 0.20 : r * 0.20;
            final scaleK = 1.0 - k * 0.09;
            cache.setFillColor(
              Color.lerp(
                const Color(0xFF8A6DB8),
                const Color(0xFFD6B9F8),
                k / 4.0,
              )!,
            );
            canvas.drawOval(
              Rect.fromCenter(
                center: Offset(side, fy),
                width: r * 0.58 * scaleK,
                height: r * 0.76 * scaleK,
              ),
              fill,
            );
          }
      }

      canvas.restore();
    }
  }

  // ===========================================================================
  // Dynamic Layer: Floating Golden Sun Dust & Drifting Blossoms
  // ===========================================================================

  void _paintSunDust(Canvas canvas, _Layout l, double u) {
    final fill = cache.fillPaint;
    final faceX = l.seatX;
    final faceY = l.seatY - 64.0 * l.figScale;
    final faceClear = 24.0 * l.figScale;
    for (final m in _sunDust) {
      final px = _tau * 2.0 * u + m.phase;
      final x = l.w * (m.nx + m.ax * math.sin(px));
      final y = l.h * (m.ny + m.ay * math.cos(px * 0.5 + m.phase));
      if ((x - faceX).abs() < faceClear && (y - faceY).abs() < faceClear) {
        continue;
      }
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(_tau * 4.0 * u + m.phase));
      cache.setFillColor(const Color(0xFFFFECA8).withValues(alpha: 0.14 * tw));
      canvas.drawCircle(Offset(x, y), m.r * 2.8, fill);
      cache.setFillColor(const Color(0xFFFFFCE8).withValues(alpha: 0.68 * tw));
      canvas.drawCircle(Offset(x, y), m.r, fill);
    }
  }

  void _paintDriftingPetals(Canvas canvas, _Layout l, double s, double u) {
    final fill = cache.fillPaint;
    final gust = _windGust(s, lag: 0.15);
    final faceX = l.seatX;
    final faceY = l.seatY - 64.0 * l.figScale;
    final faceClear = 20.0 * l.figScale;

    for (var i = 0; i < _driftingPetals.length; i++) {
      final pt = _driftingPetals[i];
      final k = (u * pt.cycles + i / _driftingPetals.length) % 1.0;
      final windBoost = gust * 0.055 * math.sin(k * math.pi);
      final x = l.w * (pt.seedX - 0.86 * k - windBoost) +
          math.sin(k * _tau * 2.0 + pt.phase) * 10.5;
      final y = l.h * (pt.seedY + 0.62 * k) +
          math.cos(k * _tau * 2.0 + pt.phase) * 7.0;
      final distFace = math.sqrt(
        (x - faceX) * (x - faceX) + (y - faceY) * (y - faceY),
      );
      if (distFace < faceClear) continue;
      final fade = math.sin(k * math.pi).clamp(0.0, 1.0);
      final sz = pt.size * l.figScale.clamp(0.85, 1.25);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(k * _tau * 2.5 + pt.phase + gust * 0.85);
      cache.setFillColor(
        (pt.golden ? const Color(0xFFFFE09A) : const Color(0xFFFFC7C0))
            .withValues(alpha: 0.82 * fade),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: sz * 2.0, height: sz * 1.02),
        fill,
      );
      canvas.restore();
    }
  }

  // ===========================================================================
  // Dynamic Layer: 8 Sculpted Golden Butterflies (Bươm Bướm Vàng)
  // ===========================================================================

  void _paintButterflies(Canvas canvas, _Layout l, double u) {
    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;
    final path = cache.workPath;
    final path2 = cache.workPath2;
    final sizeScale = l.figScale.clamp(0.84, 1.38);

    for (var i = 0; i < _butterflies.length; i++) {
      final bf = _butterflies[i];
      final pos = bf.position(l.w, l.h, u);
      final prevPos = bf.position(l.w, l.h, (u - 0.003 + 1.0) % 1.0);
      final vel = pos - prevPos;
      final sc = bf.scale * sizeScale * 1.06;

      // 1. Soft golden sparkle trail following flight path
      for (var t = 1; t <= 4; t++) {
        final backU = (u - t * 0.0085 + 1.0) % 1.0;
        final tp = bf.position(l.w, l.h, backU);
        final a = (1.0 - t / 4.8) * 0.50;
        cache.setFillColor(const Color(0xFFFFE68C).withValues(alpha: a * 0.42));
        canvas.drawCircle(tp, (2.4 - t * 0.32) * sc, fill);
        cache.setFillColor(const Color(0xFFFFFCE6).withValues(alpha: a));
        canvas.drawCircle(tp, (0.90 - t * 0.13) * sc, fill);
      }

      // 2. Luminous golden atmospheric halo around the butterfly
      cache.setFillShader(
        ui.Gradient.radial(
          pos,
          14.5 * sc,
          [
            const Color(0xFFFFE688).withValues(alpha: 0.32),
            const Color(0xFFFFBE46).withValues(alpha: 0.10),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
      );
      canvas.drawCircle(pos, 14.5 * sc, fill);

      // 3. Smooth cubic-eased wing flapping (graceful open hover, min spread 0.42)
      final rawFlap = math.sin(_tau * bf.flapCycles * u + bf.phase * 2.3);
      final open01 = 0.5 + 0.5 * rawFlap;
      final eased = open01 * open01 * (3.0 - 2.0 * open01);
      final spread = 0.42 + 0.58 * eased;

      final heading = math.atan2(vel.dy, vel.dx);
      final bodyTilt = (heading * 0.22 - 0.26).clamp(-0.78, 0.62);

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(bodyTilt);
      canvas.scale(sc);

      final wingGoldLight = Color.lerp(
        const Color(0xFFFFF7BE),
        const Color(0xFFFFE6A4),
        bf.hueShift,
      )!;
      final wingGoldMid = Color.lerp(
        const Color(0xFFFFC13E),
        const Color(0xFFF6A538),
        bf.hueShift,
      )!;
      final wingAmberEdge = Color.lerp(
        const Color(0xFFD26E1B),
        const Color(0xFFB9541A),
        bf.hueShift,
      )!;
      const borderCol = Color(0xFF6B3010);

      for (final side in const [-1.0, 1.0]) {
        final sx = side * spread * (side < 0 ? 0.88 : 1.0);
        canvas.save();
        canvas.scale(sx, 1.0);

        // Sculpted Forewing
        path
          ..reset()
          ..moveTo(0.4, -0.8)
          ..cubicTo(2.8, -6.2, 8.6, -8.2, 10.6, -4.4)
          ..cubicTo(11.4, -2.0, 8.6, 1.4, 4.8, 1.6)
          ..cubicTo(2.6, 1.6, 1.2, 0.8, 0.4, 0.2)
          ..close();

        // Sculpted Hindwing
        path2
          ..reset()
          ..moveTo(0.4, 0.2)
          ..cubicTo(3.8, 0.4, 7.8, 2.2, 7.2, 5.4)
          ..cubicTo(6.4, 8.0, 2.4, 7.6, 1.2, 4.8)
          ..cubicTo(0.6, 3.2, 0.4, 1.6, 0.4, 0.2)
          ..close();

        cache.setFillShader(
          ui.Gradient.radial(
            const Offset(2.5, -1.0),
            10.5,
            [wingGoldLight, wingGoldMid, wingAmberEdge],
            const [0.0, 0.58, 1.0],
          ),
        );
        canvas.drawPath(path2, fill);
        canvas.drawPath(path, fill);

        // Delicate dark-amber border trim
        stroke
          ..strokeWidth = 0.72
          ..color = borderCol.withValues(alpha: 0.80);
        canvas.drawPath(path2, stroke);
        canvas.drawPath(path, stroke);

        // Bright golden-ivory accent spot near forewing tip
        cache.setFillColor(const Color(0xFFFFFCE2).withValues(alpha: 0.88));
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(6.6, -3.6), width: 2.2, height: 1.4),
          fill,
        );
        // Subtle inner wing veins
        stroke
          ..strokeWidth = 0.42
          ..color = const Color(0xFF8C4618).withValues(alpha: 0.45);
        canvas.drawLine(const Offset(1.2, -0.5), const Offset(7.4, -3.8), stroke);
        canvas.drawLine(const Offset(1.2, 0.8), const Offset(5.2, 4.2), stroke);

        canvas.restore();
      }

      // Slender dark-amber body & golden head glint
      cache.setFillColor(const Color(0xFF4A210D));
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, 0.6), width: 1.5, height: 6.4),
        fill,
      );
      cache.setFillColor(const Color(0xFFFFE092));
      canvas.drawCircle(const Offset(0, -2.4), 0.75, fill);

      // Delicate curved antennae
      stroke
        ..strokeWidth = 0.48
        ..color = const Color(0xFF5C2B10).withValues(alpha: 0.85);
      canvas.drawPath(
        Path()
          ..moveTo(-0.3, -2.8)
          ..quadraticBezierTo(-1.8, -5.2, -2.8, -5.6),
        stroke,
      );
      canvas.drawPath(
        Path()
          ..moveTo(0.3, -2.8)
          ..quadraticBezierTo(1.8, -5.2, 2.8, -5.6),
        stroke,
      );

      canvas.restore();
    }
  }
}
