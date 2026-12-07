import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../social/stream_scene.dart' show streamReduceMotion;

/// Shared decoded artwork cache for [ReadingGirlScene] so navigating between
/// profile pages displays the golden-hour painting instantaneously at 60 FPS.
class ReadingGirlArtworkCache {
  ReadingGirlArtworkCache._();

  static const String assetPath = 'assets/scenes/reading_girl_cover.jpg';
  static ui.Image? _image;
  static Future<ui.Image?>? _loading;

  static ui.Image? get current => _image;

  static Future<ui.Image?> ensureLoaded() {
    if (_image != null) return Future<ui.Image?>.value(_image);
    return _loading ??= _load();
  }

  static Future<ui.Image?> _load() async {
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      return await putBytes(bytes);
    } catch (_) {
      _loading = null;
      return null;
    }
  }

  /// Decodes raw image bytes directly (also used by widget render tests).
  static Future<ui.Image?> putBytes(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1440);
      final frame = await codec.getNextFrame();
      _image = frame.image;
      return _image;
    } catch (_) {
      return null;
    }
  }
}

/// Default living profile backdrop for another user's profile when no custom
/// cover photo is set: a studio-quality golden-hour painterly illustration of a
/// serene young Vietnamese woman reading beneath an ancient blossoming tree in a
/// wildflower meadow, brought to life at 60 FPS with breathing sunbeams,
/// drifting petals, warm sun-dust motes, and gliding golden butterflies.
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
  // 32 s seamless master loop = 4 exact 8.0 s wind-gust cycles.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 32),
  );
  final _SceneCache _cache = _SceneCache();
  ui.Image? _art = ReadingGirlArtworkCache.current;

  @override
  void initState() {
    super.initState();
    if (widget.fixedSeconds == null) {
      _clock.repeat();
    }
    if (_art == null) {
      unawaited(
        ReadingGirlArtworkCache.ensureLoaded().then((img) {
          if (!mounted || img == null) return;
          setState(() => _art = img);
        }),
      );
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animate = !streamReduceMotion(context);
    final painted = RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        willChange: widget.fixedSeconds == null && animate,
        painter: _ReadingGirlLivingPainter(
          clock: _clock,
          cache: _cache,
          art: _art,
          animate: animate,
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
// Constants, Reusable Paint Cache & Deterministic Particle Tables
// =============================================================================

const double _loop = 32.0;
const double _tau = math.pi * 2.0;

class _SceneCache {
  final Paint imagePaint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.medium;
  final Paint fillPaint = Paint()..isAntiAlias = true;
  final Paint strokePaint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Path workPath = Path();
  final Path workPath2 = Path();

  void setFillColor(Color color, {BlendMode blend = BlendMode.srcOver}) {
    fillPaint
      ..shader = null
      ..blendMode = blend
      ..color = color;
  }

  void setFillShader(
    Shader shader, {
    double opacity = 1.0,
    BlendMode blend = BlendMode.srcOver,
  }) {
    fillPaint
      ..blendMode = blend
      ..color = opacity >= 1.0
          ? const Color(0xFFFFFFFF)
          : Color.fromRGBO(255, 255, 255, opacity)
      ..shader = shader;
  }
}

/// Velvety periodic breeze gust envelope in [0.0, 1.0], peaking every 8.0 s.
double _windGust(double s, {double lag = 0.0}) {
  final phase = ((s - lag - 6.5) / 8.0) * _tau;
  final raised = 0.5 + 0.5 * math.cos(phase);
  final gust = math.pow(raised, 2.35).toDouble();
  final breath = 0.045 + 0.030 * math.sin((s - lag) / _loop * _tau * 6.0);
  return (breath + 0.92 * gust).clamp(0.0, 1.0);
}

class _PetalSpec {
  const _PetalSpec(
    this.seedX,
    this.seedY,
    this.cycles,
    this.size,
    this.phase,
    this.tintIndex,
  );
  final double seedX, seedY, size, phase;
  final int cycles, tintIndex;
}

final List<_PetalSpec> _driftingPetals = () {
  final rng = math.Random(512);
  final list = <_PetalSpec>[];
  for (var i = 0; i < 24; i++) {
    list.add(
      _PetalSpec(
        0.54 + rng.nextDouble() * 0.48,
        0.02 + rng.nextDouble() * 0.42,
        1 + (i % 2),
        2.3 + rng.nextDouble() * 2.1,
        rng.nextDouble() * _tau,
        i % 3,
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
  for (var i = 0; i < 24; i++) {
    list.add(
      _DustMote(
        0.06 + rng.nextDouble() * 0.72,
        0.10 + rng.nextDouble() * 0.72,
        0.015 + rng.nextDouble() * 0.022,
        0.012 + rng.nextDouble() * 0.018,
        0.9 + rng.nextDouble() * 1.4,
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

/// 7 golden butterflies gliding gracefully across the sunlit left/mid wildflower
/// meadow and hovering poetically near the open book (never obstructing her face).
const List<_ButterflySpec> _butterflies = [
  _ButterflySpec(
    cx: 0.42,
    cy: 0.52,
    rx: 0.046,
    ry: 0.042,
    kx: 1,
    ky: 2,
    phase: 0.45,
    scale: 0.96,
    flapCycles: 28,
    hueShift: 0.0,
  ),
  _ButterflySpec(
    cx: 0.29,
    cy: 0.34,
    rx: 0.064,
    ry: 0.040,
    kx: 2,
    ky: 1,
    phase: 2.0,
    scale: 0.86,
    flapCycles: 32,
    hueShift: 0.32,
  ),
  _ButterflySpec(
    cx: 0.20,
    cy: 0.64,
    rx: 0.072,
    ry: 0.046,
    kx: 1,
    ky: 2,
    phase: 1.1,
    scale: 1.06,
    flapCycles: 24,
    hueShift: 0.14,
  ),
  _ButterflySpec(
    cx: 0.11,
    cy: 0.48,
    rx: 0.054,
    ry: 0.040,
    kx: 2,
    ky: 3,
    phase: 3.3,
    scale: 0.80,
    flapCycles: 30,
    hueShift: 0.55,
  ),
  _ButterflySpec(
    cx: 0.36,
    cy: 0.74,
    rx: 0.064,
    ry: 0.038,
    kx: 1,
    ky: 2,
    phase: 4.4,
    scale: 0.90,
    flapCycles: 26,
    hueShift: 0.24,
  ),
  _ButterflySpec(
    cx: 0.25,
    cy: 0.46,
    rx: 0.058,
    ry: 0.036,
    kx: 2,
    ky: 1,
    phase: 5.0,
    scale: 0.72,
    flapCycles: 34,
    hueShift: 0.72,
  ),
  _ButterflySpec(
    cx: 0.40,
    cy: 0.24,
    rx: 0.052,
    ry: 0.032,
    kx: 2,
    ky: 1,
    phase: 0.9,
    scale: 0.76,
    flapCycles: 32,
    hueShift: 0.10,
  ),
];

// =============================================================================
// Living Artwork Painter (Zero per-frame MaskFilter.blur!)
// =============================================================================

class _ReadingGirlLivingPainter extends CustomPainter {
  _ReadingGirlLivingPainter({
    required this.clock,
    required this.cache,
    required this.art,
    required this.animate,
    required this.fullScreen,
    this.fixed,
  }) : super(repaint: clock);

  final Animation<double> clock;
  final _SceneCache cache;
  final ui.Image? art;
  final bool animate;
  final bool fullScreen;
  final double? fixed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final s = fixed ?? (animate ? clock.value * _loop : 2.0);
    final u = (s / _loop) % 1.0;
    final gust = _windGust(s, lag: 0.15);
    final w = size.width;
    final h = size.height;
    final aspect = w / math.max(1.0, h);
    final sc = (math.min(w, h) / 260.0).clamp(0.75, 1.45);

    // 1. Warm golden-hour twilight fallback base (shown cleanly before decode)
    _paintGoldenFallbackBackdrop(canvas, size);

    // 2. Studio-illustrated Reading Girl artwork with subtle breathing Ken Burns
    final img = art;
    Rect? artSrcRect;
    if (img != null) {
      final breath = animate ? (0.5 + 0.5 * math.sin(u * _tau * 2.0)) : 0.35;
      final driftX = animate ? math.sin(u * _tau) * (w * 0.008) : 0.0;
      final driftY = animate ? math.cos(u * _tau * 2.0) * (h * 0.004) : 0.0;
      final zoom = 1.016 + 0.018 * breath;

      final imgW = img.width.toDouble();
      final imgH = img.height.toDouble();
      final imgAspect = imgW / math.max(1.0, imgH);

      // Cover crop with intelligent focal alignment so her face & book remain
      // beautifully framed across wide headers, squares, and tall portraits.
      final double focalX = aspect > 1.35
          ? 0.54
          : (aspect < 0.85 ? 0.68 : 0.62);
      final double focalY = aspect < 0.85 ? 0.44 : 0.46;

      double srcW = imgW;
      double srcH = imgH;
      if (aspect > imgAspect) {
        srcH = imgW / aspect;
      } else {
        srcW = imgH * aspect;
      }
      srcW /= zoom;
      srcH /= zoom;

      final srcLeft = ((imgW - srcW) * focalX + driftX * 0.5).clamp(0.0, imgW - srcW);
      final srcTop = ((imgH - srcH) * focalY + driftY * 0.5).clamp(0.0, imgH - srcH);
      artSrcRect = Rect.fromLTWH(srcLeft, srcTop, srcW, srcH);

      canvas.drawImageRect(
        img,
        artSrcRect,
        Offset.zero & size,
        cache.imagePaint,
      );
    }

    // 3. Breathing golden diagonal sunbeams + delicate artwork-locked hair wind
    // shimmer & warm book-page glow
    _paintLivingSunbeams(canvas, size, s, gust);
    if (img != null && artSrcRect != null) {
      _paintHairWindAndBookGlow(canvas, size, img, artSrcRect, s, gust, sc);
    }

    // 4. Dreamy soft radial sun-dust bokeh motes (keeping face & book crystal clear)
    _paintSunDust(canvas, size, img, artSrcRect, u, aspect, sc);

    // 5. Drifting translucent cherry-blossom & golden-apricot petals on the breeze
    _paintDriftingPetals(canvas, size, s, u, gust, aspect, sc);

    // 6. 7 sculpted golden butterflies gliding smoothly across the sunlit meadow
    _paintButterflies(canvas, size, u, sc);

    // 7. Gentle romantic vignette & bottom readability veil for profile avatar/name
    _paintFramingVeil(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _ReadingGirlLivingPainter old) =>
      old.art != art ||
      old.animate != animate ||
      old.fixed != fixed ||
      old.fullScreen != fullScreen;

  void _paintGoldenFallbackBackdrop(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          Color(0xFF2D2349),
          Color(0xFF7B4F6D),
          Color(0xFFDF936E),
          Color(0xFFFDE0A8),
        ],
        stops: [0.0, 0.34, 0.68, 1.0],
      ).createShader(rect),
    );
    canvas.drawRect(rect, cache.fillPaint);
  }

  void _paintLivingSunbeams(Canvas canvas, Size size, double s, double gust) {
    final w = size.width;
    final h = size.height;
    final pulse = 0.74 + 0.26 * math.sin(s / _loop * _tau * 4.0);
    final beamAlpha = (0.055 + 0.035 * gust) * pulse;

    // Cross-feathered volumetric golden rays (0 -> soft core -> 0 across beam width
    // so there are ZERO harsh diagonal polygon edges over the painterly illustration).
    const specs = [
      (0.05, 0.27, 0.43, 0.65, 1.0),
      (0.17, 0.37, 0.55, 0.77, 0.80),
      (-0.05, 0.14, 0.27, 0.49, 0.65),
    ];

    for (final sp in specs) {
      final path = cache.workPath
        ..reset()
        ..moveTo(w * sp.$1, 0)
        ..lineTo(w * sp.$2, 0)
        ..lineTo(w * sp.$4, h)
        ..lineTo(w * sp.$3, h)
        ..close();
      final midTop = Offset(w * (sp.$1 + sp.$2) * 0.5, 0);
      final midBot = Offset(w * (sp.$3 + sp.$4) * 0.5, h);
      final dir = midBot - midTop;
      final len = math.max(1.0, dir.distance);
      final perp = Offset(-dir.dy / len, dir.dx / len);
      final halfSpan = w * (sp.$2 - sp.$1) * 0.52;
      final center = Offset.lerp(midTop, midBot, 0.38)!;
      cache.setFillShader(
        ui.Gradient.linear(
          center - perp * halfSpan,
          center + perp * halfSpan,
          [
            Colors.transparent,
            const Color(0xFFFFF2C2).withValues(alpha: beamAlpha * sp.$5),
            const Color(0xFFFFFCE4).withValues(alpha: beamAlpha * 1.25 * sp.$5),
            const Color(0xFFFFE096).withValues(alpha: beamAlpha * sp.$5),
            Colors.transparent,
          ],
          const [0.0, 0.26, 0.50, 0.74, 1.0],
        ),
        blend: BlendMode.plus,
      );
      canvas.drawPath(path, cache.fillPaint);
    }

    // Subtle warm sunlit pulse near the upper-left sun origin
    final sunPos = Offset(w * 0.14, h * 0.18);
    final sunR = math.max(w, h) * 0.34;
    cache.setFillShader(
      ui.Gradient.radial(
        sunPos,
        sunR,
        [
          const Color(0xFFFFF9DC).withValues(alpha: 0.16 * pulse),
          const Color(0xFFFFD27C).withValues(alpha: 0.055 * pulse),
          Colors.transparent,
        ],
        const [0.0, 0.46, 1.0],
      ),
      blend: BlendMode.plus,
    );
    canvas.drawCircle(sunPos, sunR, cache.fillPaint);
  }

  Offset _artToCanvas(
    double nu,
    double nv,
    ui.Image img,
    Rect srcRect,
    Size size,
  ) {
    final sx = nu * img.width.toDouble();
    final sy = nv * img.height.toDouble();
    return Offset(
      ((sx - srcRect.left) / srcRect.width) * size.width,
      ((sy - srcRect.top) / srcRect.height) * size.height,
    );
  }

  /// Artwork-locked gossamer sunlit hair-rim wisps gently swaying with the
  /// periodic wind gust + soft golden warmth kissing the open book pages.
  void _paintHairWindAndBookGlow(
    Canvas canvas,
    Size size,
    ui.Image img,
    Rect srcRect,
    double s,
    double gust,
    double sc,
  ) {
    // 1. Subtle golden sun-bounce glow across the open book pages
    final bookCenter = _artToCanvas(0.605, 0.562, img, srcRect, size);
    final bookPulse = 0.72 + 0.28 * math.sin(s / _loop * _tau * 4.0 + 0.8);
    final bookR = 34.0 * sc;
    cache.setFillShader(
      ui.Gradient.radial(
        bookCenter,
        bookR,
        [
          const Color(0xFFFFF8DC).withValues(alpha: 0.14 * bookPulse),
          const Color(0xFFFFD88A).withValues(alpha: 0.05 * bookPulse),
          Colors.transparent,
        ],
        const [0.0, 0.45, 1.0],
      ),
      blend: BlendMode.plus,
    );
    canvas.drawCircle(bookCenter, bookR, cache.fillPaint);

    // 2. Delicate translucent golden backlit hair-rim glow hugging ONLY the
    // existing sunlit inner edge of her flowing hair (never detaching into sky!)
    final sway1 = math.sin(s * 2.1) * (0.9 + 1.6 * gust) * sc;
    final sway2 = math.cos(s * 1.7 + 0.9) * (0.7 + 1.3 * gust) * sc;
    final rimAlpha = (0.09 + 0.14 * gust).clamp(0.0, 0.26);

    const strands = [
      // (startU, startV, ctrl1U, ctrl1V, ctrl2U, ctrl2V, endU, endV, width, phase)
      (0.656, 0.275, 0.648, 0.348, 0.620, 0.388, 0.596, 0.416, 1.05, 0.0),
      (0.654, 0.325, 0.638, 0.390, 0.614, 0.432, 0.594, 0.464, 0.90, 1.2),
      (0.668, 0.365, 0.644, 0.434, 0.620, 0.472, 0.606, 0.502, 0.80, 2.3),
    ];

    final path = cache.workPath;
    for (final st in strands) {
      final p0 = _artToCanvas(st.$1, st.$2, img, srcRect, size);
      final c1 = _artToCanvas(st.$3, st.$4, img, srcRect, size).translate(
        -sway1 * 0.35,
        -sway2 * 0.18,
      );
      final c2 = _artToCanvas(st.$5, st.$6, img, srcRect, size).translate(
        -sway1 * 0.68,
        math.sin(s * 2.4 + st.$10) * (0.8 + 1.2 * gust) * sc,
      );
      final p3 = _artToCanvas(st.$7, st.$8, img, srcRect, size).translate(
        -sway1 * 0.92,
        -sway2 * 0.32 + math.cos(s * 2.1 + st.$10) * (0.9 + 1.3 * gust) * sc,
      );

      path
        ..reset()
        ..moveTo(p0.dx, p0.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p3.dx, p3.dy);

      cache.strokePaint
        ..blendMode = BlendMode.plus
        ..strokeWidth = st.$9 * sc
        ..shader = ui.Gradient.linear(
          p0,
          p3,
          [
            const Color(0xFFFFE59E).withValues(alpha: 0.0),
            const Color(0xFFFFEAAD).withValues(alpha: rimAlpha),
            const Color(0xFFFFCF72).withValues(alpha: rimAlpha * 0.55),
            const Color(0xFFFFCF72).withValues(alpha: 0.0),
          ],
          const [0.0, 0.35, 0.72, 1.0],
        );
      canvas.drawPath(path, cache.strokePaint);
    }
    cache.strokePaint
      ..shader = null
      ..blendMode = BlendMode.srcOver;
  }

  Offset _faceClearCenter(Size size, double aspect) {
    final fx = aspect > 1.35 ? 0.69 : (aspect < 0.85 ? 0.62 : 0.66);
    final fy = aspect < 0.85 ? 0.34 : 0.30;
    return Offset(size.width * fx, size.height * fy);
  }

  void _paintSunDust(
    Canvas canvas,
    Size size,
    ui.Image? img,
    Rect? artSrcRect,
    double u,
    double aspect,
    double sc,
  ) {
    final face = (img != null && artSrcRect != null)
        ? _artToCanvas(0.70, 0.28, img, artSrcRect, size)
        : _faceClearCenter(size, aspect);
    final book = (img != null && artSrcRect != null)
        ? _artToCanvas(0.61, 0.56, img, artSrcRect, size)
        : Offset(size.width * 0.58, size.height * 0.58);
    final clearFaceR = 48.0 * sc;
    final clearBookR = 38.0 * sc;

    for (final m in _sunDust) {
      final px = _tau * 2.0 * u + m.phase;
      final x = size.width * (m.nx + m.ax * math.sin(px));
      final y = size.height * (m.ny + m.ay * math.cos(px * 0.5 + m.phase));
      final pos = Offset(x, y);
      if ((pos - face).distance < clearFaceR) continue;
      if ((pos - book).distance < clearBookR) continue;

      final tw = 0.28 + 0.72 * (0.5 + 0.5 * math.sin(_tau * 4.0 * u + m.phase));
      final bokehR = (m.r * 3.1) * sc;
      // Soft photographic lens bokeh (zero hard circular step edge!)
      cache.setFillShader(
        ui.Gradient.radial(
          pos,
          bokehR,
          [
            const Color(0xFFFFFDF0).withValues(alpha: 0.42 * tw),
            const Color(0xFFFFE598).withValues(alpha: 0.16 * tw),
            const Color(0xFFFFD478).withValues(alpha: 0.04 * tw),
            Colors.transparent,
          ],
          const [0.0, 0.32, 0.68, 1.0],
        ),
        blend: BlendMode.plus,
      );
      canvas.drawCircle(pos, bokehR, cache.fillPaint);
    }
  }

  void _paintDriftingPetals(
    Canvas canvas,
    Size size,
    double s,
    double u,
    double gust,
    double aspect,
    double sc,
  ) {
    final face = _faceClearCenter(size, aspect);
    final clearR = 36.0 * sc;
    const petalPalette = [
      Color(0xFFFFE4BE), // warm apricot-gold blossom
      Color(0xFFFFCDD0), // soft blush sakura
      Color(0xFFFFF7E4), // ivory-cream blossom
    ];

    final path = cache.workPath;
    for (var i = 0; i < _driftingPetals.length; i++) {
      final pt = _driftingPetals[i];
      final k = (u * pt.cycles + i / _driftingPetals.length) % 1.0;
      final windBoost = gust * 0.08 * math.sin(k * math.pi);
      final x = size.width * (pt.seedX - 0.88 * k - windBoost) +
          math.sin(k * _tau * 2.0 + pt.phase) * 12.0 * sc;
      final y = size.height * (pt.seedY + 0.68 * k) +
          math.cos(k * _tau * 2.0 + pt.phase) * 7.5 * sc;
      if ((Offset(x, y) - face).distance < clearR) continue;

      final fade = math.sin(k * math.pi).clamp(0.0, 1.0);
      final sz = pt.size * sc;
      final flip = 0.42 + 0.58 * math.sin(s * 2.2 + pt.phase).abs();

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(k * _tau * 2.4 + pt.phase + gust * 0.9);
      canvas.scale(sz * flip, sz);

      path
        ..reset()
        ..moveTo(0, -1.0)
        ..cubicTo(0.85, -0.45, 0.70, 0.62, 0, 1.0)
        ..cubicTo(-0.70, 0.62, -0.85, -0.45, 0, -1.0)
        ..close();

      cache.setFillColor(
        petalPalette[pt.tintIndex].withValues(alpha: 0.82 * fade),
      );
      canvas.drawPath(path, cache.fillPaint);
      canvas.restore();
    }
  }

  void _paintButterflies(Canvas canvas, Size size, double u, double baseSc) {
    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;
    final path = cache.workPath;
    final path2 = cache.workPath2;

    for (var i = 0; i < _butterflies.length; i++) {
      final bf = _butterflies[i];
      final pos = bf.position(size.width, size.height, u);
      final prevPos = bf.position(size.width, size.height, (u - 0.003 + 1.0) % 1.0);
      final vel = pos - prevPos;
      final sc = bf.scale * baseSc * 0.86;

      // Soft golden stardust trail
      for (var t = 1; t <= 4; t++) {
        final backU = (u - t * 0.0085 + 1.0) % 1.0;
        final tp = bf.position(size.width, size.height, backU);
        final a = (1.0 - t / 4.8) * 0.45;
        cache.setFillColor(
          const Color(0xFFFFE68C).withValues(alpha: a * 0.42),
          blend: BlendMode.plus,
        );
        canvas.drawCircle(tp, (2.2 - t * 0.28) * sc, fill);
        cache.setFillColor(
          const Color(0xFFFFFCE6).withValues(alpha: a),
          blend: BlendMode.plus,
        );
        canvas.drawCircle(tp, (0.85 - t * 0.12) * sc, fill);
      }

      // Luminous golden aura
      cache.setFillShader(
        ui.Gradient.radial(
          pos,
          13.0 * sc,
          [
            const Color(0xFFFFE890).withValues(alpha: 0.28),
            const Color(0xFFFFBE46).withValues(alpha: 0.08),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
        blend: BlendMode.plus,
      );
      canvas.drawCircle(pos, 13.0 * sc, fill);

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

      for (final side in const [-1.0, 1.0]) {
        final sx = side * spread * (side < 0 ? 0.88 : 1.0);
        canvas.save();
        canvas.scale(sx, 1.0);

        path
          ..reset()
          ..moveTo(0.4, -0.8)
          ..cubicTo(2.8, -6.2, 8.6, -8.2, 10.6, -4.4)
          ..cubicTo(11.4, -2.0, 8.6, 1.4, 4.8, 1.6)
          ..cubicTo(2.6, 1.6, 1.2, 0.8, 0.4, 0.2)
          ..close();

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

        stroke
          ..strokeWidth = 0.48
          ..color = const Color(0xFF6B3010).withValues(alpha: 0.56);
        canvas.drawPath(path2, stroke);
        canvas.drawPath(path, stroke);

        // Delicate warm sunlit wingtip shimmer
        cache.setFillColor(const Color(0xFFFFFCE2).withValues(alpha: 0.90));
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(6.4, -3.5), width: 2.1, height: 1.25),
          fill,
        );
        cache.setFillColor(const Color(0xFFFFF5CC).withValues(alpha: 0.55));
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(4.2, 3.8), width: 1.5, height: 1.0),
          fill,
        );
        canvas.restore();
      }

      cache.setFillColor(const Color(0xFF4A210D));
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, 0.6), width: 1.4, height: 6.0),
        fill,
      );
      canvas.restore();
    }
  }

  void _paintFramingVeil(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Soft bottom dusk vignette so white profile header overlays remain readable
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF140D1E).withValues(alpha: 0.14),
          Colors.transparent,
          Colors.transparent,
          const Color(0xFF0E0916).withValues(alpha: 0.34),
        ],
        stops: const [0.0, 0.22, 0.72, 1.0],
      ).createShader(rect),
    );
    canvas.drawRect(rect, cache.fillPaint);
  }
}
