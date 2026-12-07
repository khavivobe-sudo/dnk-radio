import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../social/stream_scene.dart' show streamReduceMotion;

/// Default living background for Live Radio rooms when the DJ has not set a
/// custom cover image: a serene midnight coastal bay where gentle translucent
/// night waves wash onto wet moonlit sand, a cozy vintage camping tent and
/// glowing brass lantern rest on the dry beach rise, an ancient gnarled coastal
/// tree shelters a graceful Vietnamese mỹ nhân reading an open book on a woven
/// blanket, and a rich volumetric beach campfire flickers warmly beside her.
///
/// 60 FPS Zero-Lag Architecture:
/// - Static sky, moon, coastal mountains, ocean base, and static campsite
///   ground/tent/logs/blanket/tree trunk are pre-recorded into cached
///   `ui.Picture` layers once per viewport [Size].
/// - Zero `MaskFilter.blur` per frame (every glow uses smooth radial/linear
///   gradients).
/// - Pre-allocated `Paint` & `Path` instances inside [_CampfireCache].
/// - Respects [streamReduceMotion] and supports deterministic [fixedSeconds].
class LiveCampfireBeachScene extends StatefulWidget {
  const LiveCampfireBeachScene({super.key, this.fixedSeconds});

  /// Freezes animation at this timestamp in seconds (tests & golden renders).
  final double? fixedSeconds;

  @override
  State<LiveCampfireBeachScene> createState() => _LiveCampfireBeachSceneState();
}

class _LiveCampfireBeachSceneState extends State<LiveCampfireBeachScene>
    with SingleTickerProviderStateMixin {
  // 24 s seamless master loop: every ocean wave, flame harmonic, spark updraft,
  // twinkle, and sea-breeze wave uses an integer multiple of 2*pi / 24 s.
  // On Flutter Web (`kIsWeb`), throttle repaint cadence to 15 FPS so the serene
  // campfire backdrop never saturates CanvasKit WASM on software/integrated GPUs.
  static const Duration _kWebFrameGap = Duration(milliseconds: 66);

  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _clock = ValueNotifier<double>(0.0);
  Duration _lastPaintAt = Duration.zero;
  final _CampfireCache _cache = _CampfireCache();

  void _onTick(Duration elapsed) {
    if (kIsWeb &&
        _lastPaintAt > Duration.zero &&
        elapsed - _lastPaintAt < _kWebFrameGap) {
      return;
    }
    _lastPaintAt = elapsed;
    const periodMs = 24000;
    _clock.value = (elapsed.inMilliseconds % periodMs) / periodMs;
  }

  @override
  void initState() {
    super.initState();
    if (widget.fixedSeconds == null) {
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant LiveCampfireBeachScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixedSeconds != widget.fixedSeconds) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    final shouldRun =
        widget.fixedSeconds == null && !streamReduceMotion(context);
    if (!shouldRun) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _lastPaintAt = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animate = widget.fixedSeconds == null && !streamReduceMotion(context);
    return SizedBox.expand(
      child: RepaintBoundary(
        child: CustomPaint(
          isComplex: true,
          willChange: animate,
          painter: _LiveCampfireBeachPainter(
            clock: _clock,
            cache: _cache,
            animate: !streamReduceMotion(context),
            fixed: widget.fixedSeconds,
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Constants, Reusable Cache & Responsive Layout Metrics
// =============================================================================

const double _kLoop = 24.0;
const double _kTau = math.pi * 2.0;

class _CampfireCache {
  Size? size;
  ui.Picture? skyAndSeaPicture;
  ui.Picture? campsiteStaticPicture;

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
    skyAndSeaPicture?.dispose();
    skyAndSeaPicture = null;
    campsiteStaticPicture?.dispose();
    campsiteStaticPicture = null;
  }
}

/// Responsive layout keeping:
/// - Upper-center (0..22%) deep calm starry night sky for the Live DJ header.
/// - Coastal mountain bay + moonlit midnight ocean (34..53%) with gentle slow
///   waves washing onto wet dark shoreline strictly BEHIND the campsite.
/// - Elevated dry beach campsite focal stage (55..70%): vintage tent & glowing
///   lantern (left), flickering volumetric campfire (center-left), reading mỹ
///   nhân on woven blanket (center-right), ancient coastal tree (right).
/// - Lower foreground (70..100%) velvety dark coastal sand for live room chat.
class _BeachLayout {
  _BeachLayout(Size size)
      : w = size.width,
        h = size.height {
    final aspect = w / math.max(1.0, h);
    isTall = aspect < 0.72;

    horizonY = h * (isTall ? 0.355 : 0.385);
    moonCenter = Offset(w * 0.20, h * (isTall ? 0.145 : 0.165));
    moonRadius = (math.min(w, h) * 0.055).clamp(16.0, 32.0);

    scale = (math.min(w * 0.44, h * 0.27) / 118.0).clamp(0.76, 1.85);

    // Focal dry-sand campsite sitting cleanly in front of the bay shoreline
    // and cleanly above the 70..100% live-chat zone.
    campBaseY = h * (isTall ? 0.658 : 0.695);
    firePos = Offset(w * 0.395, campBaseY + 7.0 * scale);
    seatPos = Offset(w * 0.675, campBaseY - 2.0 * scale);
    tentPos = Offset(w * 0.155, campBaseY - 40.0 * scale);
    lanternPos = Offset(w * 0.278, campBaseY - 48.0 * scale);

    // Couple gnarled ancient tree trunk directly behind the reading girl's back
    trunkAnchorX = seatPos.dx + 33.0 * scale;
    trunkBaseY = seatPos.dy + 17.0 * scale;
    canopyCenter = Offset(
      math.min(w * 0.87, trunkAnchorX + 8.0 * scale),
      math.max(h * 0.26, seatPos.dy - 122.0 * scale),
    );
    canopyRx = math.max(w * 0.36, 122.0 * scale);
    canopyRy = math.max(h * 0.092, 54.0 * scale);
  }

  final double w;
  final double h;
  late final bool isTall;
  late final double horizonY;
  late final Offset moonCenter;
  late final double moonRadius;
  late final double scale;
  late final double campBaseY;
  late final Offset firePos;
  late final Offset seatPos;
  late final Offset tentPos;
  late final Offset lanternPos;
  late final double trunkAnchorX;
  late final double trunkBaseY;
  late final Offset canopyCenter;
  late final double canopyRx;
  late final double canopyRy;

  /// Graceful curving shoreline behind the dry beach campsite where gentle
  /// ocean waves wash in and recede (`y ~ 0.46..0.505 * h`, keeping the
  /// reading girl's serene face framed cleanly against dark coastal shade!).
  double shoreY(double nx) {
    final base = h * (isTall ? 0.474 : 0.502);
    final bayArc = math.sin(nx * math.pi * 0.88 + 0.20) * (h * 0.024);
    final gentleCove = -(nx - 0.28) * (h * 0.022);
    return base + bayArc + gentleCove;
  }

  /// Gentle dry coastal dune rise edge separating wet tideline from campsite.
  double dryBeachRidgeY(double nx) {
    return shoreY(nx) + (24.0 + nx * 10.0) * scale;
  }
}

// =============================================================================
// Deterministic Pre-Computed Scene Element Tables
// =============================================================================

class _StarSpec {
  const _StarSpec(this.nx, this.ny, this.r, this.alpha, this.phase, this.freq);
  final double nx, ny, r, alpha, phase;
  final int freq;
}

final List<_StarSpec> _stars = () {
  final rng = math.Random(147);
  final list = <_StarSpec>[];
  for (var i = 0; i < 54; i++) {
    final nx = 0.03 + rng.nextDouble() * 0.94;
    final ny = 0.022 + rng.nextDouble() * 0.30;
    // Calm upper-center zone for live room DJ header legibility
    final centerCalm = (nx > 0.33 && nx < 0.67 && ny < 0.16) ? 0.50 : 1.0;
    list.add(
      _StarSpec(
        nx,
        ny,
        0.45 + rng.nextDouble() * 0.85,
        (0.26 + rng.nextDouble() * 0.64) * centerCalm,
        rng.nextDouble() * _kTau,
        2 + rng.nextInt(4),
      ),
    );
  }
  return list;
}();

class _FoliageTuft {
  const _FoliageTuft(
    this.ox,
    this.oy,
    this.rx,
    this.ry,
    this.angle,
    this.layer,
    this.phase,
    this.moonlit,
    this.firelit,
  );
  final double ox, oy, rx, ry, angle, phase;
  final int layer;
  final bool moonlit;
  final bool firelit;
}

final List<_FoliageTuft> _canopyTufts = () {
  final rng = math.Random(712);
  final list = <_FoliageTuft>[];
  for (var layer = 0; layer < 4; layer++) {
    final count = switch (layer) {
      0 => 24, // deep silhouette mass
      1 => 38, // mid organic scalloped clusters
      2 => 44, // fine leafy layered sprays
      _ => 56, // feathery botanical outer sprigs
    };
    for (var i = 0; i < count; i++) {
      final a = rng.nextDouble() * _kTau;
      final d = layer == 3
          ? (0.64 + rng.nextDouble() * 0.38)
          : math.sqrt(rng.nextDouble()) * (1.0 - layer * 0.04);
      var ox = math.cos(a) * d;
      var oy = math.sin(a) * d * (a > math.pi ? 0.72 : 0.85);
      // Graceful sheltered pocket arching over the reading girl's head
      if (ox < -0.14 && oy > 0.22) {
        oy -= 0.42;
      }
      final base = switch (layer) {
        0 => 0.12 + rng.nextDouble() * 0.075,
        1 => 0.082 + rng.nextDouble() * 0.055,
        2 => 0.052 + rng.nextDouble() * 0.040,
        _ => 0.032 + rng.nextDouble() * 0.026,
      };
      final moonlit = oy < -0.14 && ox < 0.50;
      final firelit = oy > 0.08 && ox < 0.18;
      list.add(
        _FoliageTuft(
          ox,
          oy,
          base,
          base * (0.50 + rng.nextDouble() * 0.26),
          (rng.nextDouble() - 0.5) * 1.15,
          layer,
          rng.nextDouble() * _kTau,
          moonlit,
          firelit,
        ),
      );
    }
  }
  return list;
}();

class _SparkSpec {
  const _SparkSpec(
    this.offsetX,
    this.driftX,
    this.riseH,
    this.swirlAmp,
    this.size,
    this.cycles,
    this.phase,
    this.warmTint,
  );
  final double offsetX, driftX, riseH, swirlAmp, size, phase, warmTint;
  final int cycles;
}

final List<_SparkSpec> _sparks = () {
  final rng = math.Random(919);
  final list = <_SparkSpec>[];
  for (var i = 0; i < 24; i++) {
    list.add(
      _SparkSpec(
        (rng.nextDouble() - 0.5) * 16.0,
        (rng.nextDouble() - 0.34) * 34.0,
        46.0 + rng.nextDouble() * 88.0,
        4.0 + rng.nextDouble() * 9.0,
        0.55 + rng.nextDouble() * 0.85,
        2 + (i % 3),
        rng.nextDouble(),
        rng.nextDouble(),
      ),
    );
  }
  return list;
}();

// =============================================================================
// Organic Slow-Motion Envelopes
// =============================================================================

double _firePulse(double u, {double shift = 0.0}) {
  final t = (u + shift) * _kTau;
  final w1 = math.sin(t * 7.0);
  final w2 = math.sin(t * 11.0 + 1.4);
  final w3 = math.cos(t * 5.0 + 0.7);
  return (0.52 + 0.22 * w1 + 0.16 * w2 + 0.10 * w3).clamp(0.0, 1.0);
}

double _seaBreeze(double u, {double lag = 0.0}) {
  final t = (u - lag) * _kTau;
  final swell = 0.5 + 0.5 * math.sin(t * 2.0 - 0.6);
  final gust = math.pow(swell, 2.0).toDouble();
  final ripple = 0.08 + 0.05 * math.sin(t * 5.0 + 0.8);
  return (ripple + 0.76 * gust).clamp(0.0, 1.0);
}

// =============================================================================
// Main CustomPainter
// =============================================================================

class _LiveCampfireBeachPainter extends CustomPainter {
  _LiveCampfireBeachPainter({
    required this.clock,
    required this.cache,
    required this.animate,
    this.fixed,
  }) : super(repaint: clock);

  final ValueListenable<double> clock;
  final _CampfireCache cache;
  final bool animate;
  final double? fixed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final l = _BeachLayout(size);

    if (cache.size != size) {
      cache.dispose();
      cache.size = size;
      cache.skyAndSeaPicture = _recordSkyAndSea(l);
      cache.campsiteStaticPicture = _recordCampsiteStatic(l);
    }

    final s = fixed ?? (animate ? clock.value * _kLoop : 3.2);
    final u = (s / _kLoop) % 1.0;
    final pulse = _firePulse(u);

    // 1. Cached deep starry midnight sky, silver-gold moon, layered misty
    //    coastal mountains, midnight sea & wet tideline base.
    canvas.drawPicture(cache.skyAndSeaPicture!);

    // 2. Twinkling pin-sharp starlight & liquid silver moon shimmer on the bay.
    _paintTwinklingStars(canvas, l, u);
    _paintMoonSeaShimmer(canvas, l, u);

    // 3. Slow-motion translucent night ocean waves washing gently onto the
    //    wet coastal sand BEHIND the campsite (strictly behind tent & girl!).
    _paintOceanWaves(canvas, l, u, pulse);

    // 4. Cached dry beach slope, vintage A-frame camping tent, woven picnic
    //    blanket, stone fire ring, charred firewood logs & ancient tree trunk.
    canvas.drawPicture(cache.campsiteStaticPicture!);

    // 5. Flickering warm campfire light pools on beach sand, tent wall & tree
    //    bark + gently swaying glowing brass camp lantern.
    _paintCampfireAmbientLight(canvas, l, u, pulse);
    _paintCampLantern(canvas, l, u);

    // 6. Swaying multi-scale botanical tree canopy (cool silver moonlight on
    //    top + soft flickering orange-amber campfire warmth underneath).
    _paintCanopy(canvas, l, u, pulse);

    // 7. Hero Vietnamese mỹ nhân sitting peacefully on the woven blanket
    //    leaning against the gnarled trunk, cradling her firelit open book.
    _paintReadingGirl(canvas, l, u, pulse);

    // 8. Rich 5-layer organic sinuous flickering beach campfire (`lửa đẹp phập
    //    phùng`), glowing charcoal embers, crisp tiny sparks & gossamer smoke.
    _paintCampfire(canvas, l, u, pulse);

    // 9. Velvety bottom atmospheric blend so live room chat sits seamlessly
    //    on the night foreground without harsh edges.
    _paintForegroundCalmVeil(canvas, l);
  }

  @override
  bool shouldRepaint(covariant _LiveCampfireBeachPainter old) =>
      old.animate != animate || old.fixed != fixed;

  // ===========================================================================
  // Static Cached Layer 1: Starry Midnight Sky, Moon, Mountains, Ocean & Wet Sand
  // ===========================================================================

  ui.Picture _recordSkyAndSea(_BeachLayout l) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = l.w, h = l.h;
    final fullRect = Offset.zero & Size(w, h);

    // Deep midnight-velvet starry sky transitioning to moonlit sea horizon
    c.drawRect(
      fullRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF030612), // velvety midnight zenith (calm for DJ header)
            Color(0xFF071024), // deep sapphire night
            Color(0xFF0D1E3B), // misty coastal indigo
            Color(0xFF183152), // luminous horizon atmosphere
            Color(0xFF0C1D35), // sea horizon transition
          ],
          stops: [0.0, 0.20, 0.31, 0.365, 0.50],
        ).createShader(fullRect),
    );

    // Soft silver-blue misty horizon glow band
    final mistRect = Rect.fromLTWH(0, l.horizonY - h * 0.13, w, h * 0.16);
    c.drawRect(
      mistRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFF6B96C4).withValues(alpha: 0.15),
            const Color(0xFFA8CAE8).withValues(alpha: 0.20),
            Colors.transparent,
          ],
          stops: const [0.0, 0.50, 0.82, 1.0],
        ).createShader(mistRect),
    );

    // Subtle starry milky-way band arcing softly across upper sky
    final nebulaCenter = Offset(w * 0.62, h * 0.16);
    c.drawOval(
      Rect.fromCenter(center: nebulaCenter, width: w * 1.12, height: h * 0.19),
      Paint()
        ..shader = ui.Gradient.radial(
          nebulaCenter,
          w * 0.54,
          [
            const Color(0xFF45699A).withValues(alpha: 0.10),
            const Color(0xFF283E68).withValues(alpha: 0.04),
            Colors.transparent,
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Luminous silver-gold moon + layered soft halos
    final mc = l.moonCenter;
    final mr = l.moonRadius;
    c.drawCircle(
      mc,
      mr * 6.5,
      Paint()
        ..shader = ui.Gradient.radial(
          mc,
          mr * 6.5,
          [
            const Color(0xFFECE2C6).withValues(alpha: 0.24),
            const Color(0xFF8DB4DC).withValues(alpha: 0.10),
            const Color(0xFF3E618C).withValues(alpha: 0.03),
            Colors.transparent,
          ],
          const [0.0, 0.28, 0.62, 1.0],
        ),
    );
    c.drawCircle(
      mc,
      mr * 2.15,
      Paint()
        ..shader = ui.Gradient.radial(
          mc,
          mr * 2.15,
          [
            const Color(0xFFFFFBEB).withValues(alpha: 0.44),
            const Color(0xFFF3E4BA).withValues(alpha: 0.15),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
    );
    // Moon disc
    c.drawCircle(
      mc,
      mr,
      Paint()
        ..shader = ui.Gradient.radial(
          mc.translate(-mr * 0.26, -mr * 0.26),
          mr * 1.45,
          const [
            Color(0xFFFFFEF8),
            Color(0xFFF8EED5),
            Color(0xFFD9C9A2),
          ],
          const [0.0, 0.66, 1.0],
        ),
    );
    // Soft feathered lunar maria shading (never hard flat grey blobs)
    for (final cr in [
      (mc.translate(-mr * 0.20, -mr * 0.14), mr * 0.34, 0.14),
      (mc.translate(mr * 0.26, mr * 0.20), mr * 0.30, 0.12),
      (mc.translate(mr * 0.10, -mr * 0.34), mr * 0.20, 0.10),
    ]) {
      c.drawCircle(
        cr.$1,
        cr.$2,
        Paint()
          ..shader = ui.Gradient.radial(
            cr.$1,
            cr.$2,
            [
              const Color(0xFFA6B2C4).withValues(alpha: cr.$3),
              Colors.transparent,
            ],
          ),
      );
    }

    // Soft wispy moonlit clouds resting away from top-center header
    for (final cl in const [
      [0.10, 0.21, 0.30, 0.020, 0.10],
      [0.37, 0.23, 0.26, 0.016, 0.07],
      [0.82, 0.17, 0.30, 0.018, 0.08],
    ]) {
      final cx = w * cl[0];
      final cy = h * cl[1];
      final cw = w * cl[2];
      final ch = h * cl[3];
      c.drawOval(
        Rect.fromCenter(center: Offset(cx, cy), width: cw, height: ch * 2.0),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(cx, cy),
            cw * 0.52,
            [
              const Color(0xFFAED0EE).withValues(alpha: cl[4]),
              Colors.transparent,
            ],
          ),
      );
    }

    // -------------------------------------------------------------------------
    // Layered Misty Coastal Mountains Framing the Bay
    // -------------------------------------------------------------------------
    final hy = l.horizonY;

    // Layer A: Far hazy mountain range spanning across the bay
    final farMtn = Path()
      ..moveTo(0, hy + 2)
      ..cubicTo(w * 0.10, hy - h * 0.070, w * 0.21, hy - h * 0.064, w * 0.33, hy - h * 0.028)
      ..cubicTo(w * 0.45, hy - h * 0.008, w * 0.55, hy - h * 0.048, w * 0.68, hy - h * 0.072)
      ..cubicTo(w * 0.80, hy - h * 0.088, w * 0.90, hy - h * 0.056, w, hy - h * 0.048)
      ..lineTo(w, hy + 8)
      ..lineTo(0, hy + 8)
      ..close();
    c.drawPath(
      farMtn,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF213A5E).withValues(alpha: 0.86),
            const Color(0xFF132642).withValues(alpha: 0.92),
          ],
        ).createShader(Rect.fromLTWH(0, hy - h * 0.095, w, h * 0.11)),
    );

    // Layer B: Left coastal headland promontory jutting into the bay
    final leftHeadland = Path()
      ..moveTo(0, hy + 4)
      ..lineTo(0, hy - h * 0.068)
      ..cubicTo(w * 0.08, hy - h * 0.076, w * 0.17, hy - h * 0.044, w * 0.28, hy - h * 0.020)
      ..cubicTo(w * 0.35, hy - h * 0.006, w * 0.41, hy + 1, w * 0.46, hy + 4)
      ..close();
    c.drawPath(
      leftHeadland,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF152946), Color(0xFF0A1629)],
        ).createShader(Rect.fromLTWH(0, hy - h * 0.08, w * 0.48, h * 0.09)),
    );

    // Layer C: Right coastal mountain silhouette curving into the bay
    final rightHeadland = Path()
      ..moveTo(w * 0.50, hy + 4)
      ..cubicTo(w * 0.60, hy - h * 0.010, w * 0.70, hy - h * 0.052, w * 0.82, hy - h * 0.066)
      ..cubicTo(w * 0.91, hy - h * 0.074, w * 0.96, hy - h * 0.058, w, hy - h * 0.048)
      ..lineTo(w, hy + 4)
      ..close();
    c.drawPath(
      rightHeadland,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF12233E), Color(0xFF081224)],
        ).createShader(Rect.fromLTWH(w * 0.48, hy - h * 0.08, w * 0.52, h * 0.09)),
    );

    // Soft coastal mist dissolving the mountain base into the sea
    c.drawRect(
      Rect.fromLTWH(0, hy - h * 0.016, w, h * 0.032),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFFA2C8E8).withValues(alpha: 0.16),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, hy - h * 0.016, w, h * 0.032)),
    );

    // -------------------------------------------------------------------------
    // Midnight Ocean Water Base & Wet Dark Tideline Sand
    // -------------------------------------------------------------------------
    final seaRect = Rect.fromLTWH(0, hy, w, h * 0.28);
    c.drawRect(
      seaRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0A1B33), // deep horizon sea
            Color(0xFF0F2645), // moonlit mid-bay
            Color(0xFF163559), // shallow coastal swell
            Color(0xFF18293D), // wet dark shoreline sand
          ],
          stops: [0.0, 0.34, 0.68, 1.0],
        ).createShader(seaRect),
    );

    // Soft broad moonlit sheen glowing on the sea beneath the moon
    final waterGlowCenter = Offset(l.moonCenter.dx + w * 0.015, hy + h * 0.068);
    c.drawOval(
      Rect.fromCenter(center: waterGlowCenter, width: w * 0.44, height: h * 0.14),
      Paint()
        ..shader = ui.Gradient.radial(
          waterGlowCenter,
          w * 0.22,
          [
            const Color(0xFFE6E4CE).withValues(alpha: 0.20),
            const Color(0xFF7CAAD4).withValues(alpha: 0.10),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
    );

    // Damp tideline sand sloping softly up from the shoreline
    final wetSand = Path()..moveTo(0, l.shoreY(0) - 4);
    const segs = 28;
    for (var i = 1; i <= segs; i++) {
      final nx = i / segs;
      wetSand.lineTo(w * nx, l.shoreY(nx) - 4);
    }
    wetSand
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      wetSand,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF15283C),
            Color(0xFF1B1D29),
            Color(0xFF1D1720),
          ],
          stops: [0.0, 0.22, 0.55],
        ).createShader(Rect.fromLTWH(0, h * 0.47, w, h * 0.30)),
    );

    return rec.endRecording();
  }

  // ===========================================================================
  // Static Cached Layer 2: Dry Beach Bluff, Tent, Blanket, Fire Pit & Tree Trunk
  // (Painted AFTER ocean waves so waves stay strictly on the shoreline behind!)
  // ===========================================================================

  ui.Picture _recordCampsiteStatic(_BeachLayout l) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = l.w, h = l.h;
    final s = l.scale;

    // 1. Dry Elevated Coastal Sand Slope & Right Tree Knoll (cleanly in front
    //    of the wet shoreline so tent, campfire & girl rest on dry sand!)
    final drySand = Path()..moveTo(0, l.dryBeachRidgeY(0));
    const segs = 30;
    for (var i = 1; i <= segs; i++) {
      final nx = i / segs;
      final mound = math.exp(-math.pow((nx - 0.80) / 0.28, 2)) * (18.0 * s);
      final leftRise = math.exp(-math.pow((nx - 0.14) / 0.24, 2)) * (12.0 * s);
      drySand.lineTo(w * nx, l.dryBeachRidgeY(nx) - mound - leftRise);
    }
    drySand
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    c.drawPath(
      drySand,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF1B1D2A), // moonlit dry sand crest
            Color(0xFF211A22), // warm campsite sand
            Color(0xFF14101A), // calm lower sand
            Color(0xFF090710), // velvety chat-zone bottom
          ],
          stops: [0.0, 0.24, 0.58, 1.0],
        ).createShader(Rect.fromLTWH(0, h * 0.51, w, h * 0.49)),
    );

    // Soft silver moonlight grazing the dry dune ridge above the wet tideline
    final ridgeLine = Path()..moveTo(0, l.dryBeachRidgeY(0));
    for (var i = 1; i <= segs; i++) {
      final nx = i / segs;
      final mound = math.exp(-math.pow((nx - 0.80) / 0.28, 2)) * (18.0 * s);
      final leftRise = math.exp(-math.pow((nx - 0.14) / 0.24, 2)) * (12.0 * s);
      ridgeLine.lineTo(w * nx, l.dryBeachRidgeY(nx) - mound - leftRise);
    }
    c.drawPath(
      ridgeLine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF567494).withValues(alpha: 0.20),
    );

    // 2. Cozy Vintage A-Frame Canvas Camping Tent & Lantern Pole
    _drawCampingTentStatic(c, l);

    // 3. Sculpted Gnarled Ancient Coastal Tree Trunk & Roots
    _drawAncientTreeStatic(c, l);

    // 4. Woven Bohemian Picnic Blanket Beneath the Reading Girl
    _drawPicnicBlanket(c, l);

    // 5. Stone Campfire Ring & Prominent Crossed Charred Firewood Logs
    _drawFirePitStatic(c, l);

    // 6. Quiet edge sea-grass tufts & smooth coastal pebbles
    _drawBeachDetailsStatic(c, l);

    return rec.endRecording();
  }

  void _drawCampingTentStatic(Canvas c, _BeachLayout l) {
    final s = l.scale * 0.90;
    final tx = l.tentPos.dx;
    final ty = l.tentPos.dy;

    // Ground contact shadow beneath tent
    c.drawOval(
      Rect.fromCenter(center: Offset(tx + 2 * s, ty + 20 * s), width: 96 * s, height: 18 * s),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(tx + 2 * s, ty + 20 * s),
          48 * s,
          [const Color(0xFF07060C).withValues(alpha: 0.62), Colors.transparent],
        ),
    );

    final peakFront = Offset(tx + 6 * s, ty - 28 * s);
    final peakBack = Offset(tx - 24 * s, ty - 24 * s);
    final frontLeft = Offset(tx - 18 * s, ty + 18 * s);
    final frontRight = Offset(tx + 36 * s, ty + 16 * s);
    final backLeft = Offset(tx - 44 * s, ty + 11 * s);

    // Left (moonlit cool) side slope of tent canvas
    c.drawPath(
      Path()
        ..moveTo(peakBack.dx, peakBack.dy)
        ..lineTo(peakFront.dx, peakFront.dy)
        ..lineTo(frontLeft.dx, frontLeft.dy)
        ..lineTo(backLeft.dx, backLeft.dy)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4C546B), Color(0xFF2D3044), Color(0xFF1B1C2B)],
        ).createShader(Rect.fromLTRB(backLeft.dx, peakFront.dy, peakFront.dx, frontLeft.dy)),
    );

    // Front gable canvas catching warm amber firelight
    c.drawPath(
      Path()
        ..moveTo(peakFront.dx, peakFront.dy)
        ..lineTo(frontRight.dx, frontRight.dy)
        ..lineTo(frontLeft.dx, frontLeft.dy)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: [Color(0xFF935E3F), Color(0xFF5F3F38), Color(0xFF3A292F)],
        ).createShader(Rect.fromLTRB(frontLeft.dx, peakFront.dy, frontRight.dx, frontLeft.dy)),
    );

    // Open glowing triangular tent entrance revealing cozy golden interior
    final doorTop = Offset(tx + 7 * s, ty - 19 * s);
    final doorLeft = Offset(tx - 7 * s, ty + 17 * s);
    final doorRight = Offset(tx + 23 * s, ty + 16 * s);
    c.drawPath(
      Path()
        ..moveTo(doorTop.dx, doorTop.dy)
        ..lineTo(doorRight.dx, doorRight.dy)
        ..lineTo(doorLeft.dx, doorLeft.dy)
        ..close(),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(tx + 8 * s, ty + 6 * s),
          28 * s,
          const [Color(0xFFFFE7A4), Color(0xFFF09F48), Color(0xFF8C4321)],
          const [0.0, 0.50, 1.0],
        ),
    );
    // Rolled sleeping bag inside tent
    c.drawOval(
      Rect.fromCenter(center: Offset(tx + 6 * s, ty + 14 * s), width: 18 * s, height: 5.2 * s),
      Paint()..color = const Color(0xFF6B2D22).withValues(alpha: 0.72),
    );

    // Rolled-back tent door flap on right
    c.drawPath(
      Path()
        ..moveTo(doorTop.dx, doorTop.dy)
        ..quadraticBezierTo(tx + 24 * s, ty - 2 * s, doorRight.dx + 4 * s, doorRight.dy - 1 * s)
        ..lineTo(doorRight.dx, doorRight.dy)
        ..close(),
      Paint()..color = const Color(0xFFB57A50),
    );

    // Ridge pole & taut guy-ropes
    final ropePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3 * s
      ..color = const Color(0xFFD5B796).withValues(alpha: 0.45);
    c.drawLine(peakBack, peakFront, ropePaint);
    ropePaint.strokeWidth = 0.75 * s;
    c.drawLine(peakFront, Offset(frontRight.dx + 12 * s, frontRight.dy + 4 * s), ropePaint);
    c.drawLine(peakBack, Offset(backLeft.dx - 10 * s, backLeft.dy + 5 * s), ropePaint);

    // Slim wooden camping lantern pole beside the tent
    final lp = l.lanternPos;
    c.drawPath(
      Path()
        ..moveTo(lp.dx - 7 * s, ty + 20 * s)
        ..lineTo(lp.dx - 7 * s, lp.dy - 10 * s)
        ..quadraticBezierTo(lp.dx - 7 * s, lp.dy - 15 * s, lp.dx, lp.dy - 14 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.9 * s
        ..color = const Color(0xFF53372E),
    );
  }

  void _drawAncientTreeStatic(Canvas c, _BeachLayout l) {
    final s = l.scale;
    final tx = l.trunkAnchorX;
    final by = l.trunkBaseY;
    final topY = l.canopyCenter.dy + l.canopyRy * 0.40;

    final barkRect = Rect.fromLTWH(tx - 54 * s, topY - 22 * s, 118 * s, by - topY + 46 * s);
    final barkPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF8C4C2E), // warm firelit left bark rim
          Color(0xFF422625), // deep umber bark
          Color(0xFF201623), // midnight groove
          Color(0xFF17182A), // cool moonlit right edge
        ],
        stops: [0.0, 0.28, 0.72, 1.0],
      ).createShader(barkRect);

    // Sculpted gnarled ancient trunk with spreading roots
    final trunk = Path()
      ..moveTo(tx - 52 * s, by + 5 * s)
      ..cubicTo(tx - 35 * s, by - 3 * s, tx - 26 * s, by - 14 * s, tx - 22 * s, by - 34 * s)
      ..cubicTo(tx - 20 * s, by - 64 * s, tx - 11 * s, (by + topY) * 0.52, tx - 16 * s, topY)
      ..lineTo(tx + 24 * s, topY - 4 * s)
      ..cubicTo(tx + 20 * s, (by + topY) * 0.54, tx + 26 * s, by - 44 * s, tx + 38 * s, by - 16 * s)
      ..cubicTo(tx + 50 * s, by - 2 * s, tx + 64 * s, by + 4 * s, tx + 74 * s, by + 8 * s)
      ..cubicTo(tx + 46 * s, by + 11 * s, tx + 24 * s, by + 6 * s, tx + 10 * s, by + 11 * s)
      ..cubicTo(tx - 8 * s, by + 14 * s, tx - 28 * s, by + 9 * s, tx - 52 * s, by + 5 * s)
      ..close();
    c.drawPath(trunk, barkPaint);

    // Foreground gnarled coastal root
    c.drawPath(
      Path()
        ..moveTo(tx - 20 * s, by - 24 * s)
        ..cubicTo(tx - 28 * s, by - 10 * s, tx - 42 * s, by - 2 * s, tx - 58 * s, by + 6 * s)
        ..cubicTo(tx - 38 * s, by + 5 * s, tx - 22 * s, by + 1 * s, tx - 9 * s, by + 6 * s)
        ..close(),
      barkPaint,
    );

    // Sweeping organic overarching left bough sheltering the reading girl
    c.drawPath(
      Path()
        ..moveTo(tx - 14 * s, topY + 24 * s)
        ..cubicTo(tx - 42 * s, topY + 4 * s, tx - 74 * s, topY - 12 * s, tx - 98 * s, topY - 8 * s)
        ..lineTo(tx - 95 * s, topY - 2 * s)
        ..cubicTo(tx - 68 * s, topY - 2 * s, tx - 38 * s, topY + 15 * s, tx - 12 * s, topY + 40 * s)
        ..close(),
      barkPaint,
    );

    // Secondary forked sub-branch into upper-left canopy
    c.drawPath(
      Path()
        ..moveTo(tx - 36 * s, topY + 12 * s)
        ..cubicTo(tx - 52 * s, topY - 8 * s, tx - 64 * s, topY - 24 * s, tx - 78 * s, topY - 32 * s)
        ..lineTo(tx - 74 * s, topY - 27 * s)
        ..cubicTo(tx - 58 * s, topY - 16 * s, tx - 46 * s, topY - 2 * s, tx - 30 * s, topY + 18 * s)
        ..close(),
      barkPaint,
    );

    // Rightward bough
    c.drawPath(
      Path()
        ..moveTo(tx + 16 * s, topY + 18 * s)
        ..cubicTo(tx + 38 * s, topY + 2 * s, tx + 62 * s, topY - 8 * s, tx + 84 * s, topY - 12 * s)
        ..lineTo(tx + 86 * s, topY - 5 * s)
        ..cubicTo(tx + 62 * s, topY + 2 * s, tx + 38 * s, topY + 15 * s, tx + 18 * s, topY + 32 * s)
        ..close(),
      barkPaint,
    );

    // Organic carved bark grooves
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.05 * s
      ..color = const Color(0xFF0E0912).withValues(alpha: 0.60);
    for (final off in const [-8.0, 0.0, 7.5, 15.0]) {
      c.drawPath(
        Path()
          ..moveTo(tx + off * s, topY + 10 * s)
          ..cubicTo(
            tx + (off + 2.8) * s,
            (by + topY) * 0.52,
            tx + (off - 2.5) * s,
            by - 32 * s,
            tx + (off * 1.45) * s,
            by + 3 * s,
          ),
        groove,
      );
    }

    // Subtle cool silver moonlight glint on far-right bark edge
    c.drawPath(
      Path()
        ..moveTo(tx + 22 * s, topY + 2 * s)
        ..cubicTo(tx + 19 * s, (by + topY) * 0.52, tx + 24 * s, by - 42 * s, tx + 36 * s, by - 16 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15 * s
        ..color = const Color(0xFF7B9FC4).withValues(alpha: 0.30),
    );
  }

  void _drawPicnicBlanket(Canvas c, _BeachLayout l) {
    final s = l.scale;
    final sx = l.seatPos.dx;
    final sy = l.seatPos.dy;

    final blanket = Path()
      ..moveTo(sx - 56 * s, sy + 12 * s)
      ..quadraticBezierTo(sx - 18 * s, sy + 2 * s, sx + 26 * s, sy + 6 * s)
      ..quadraticBezierTo(sx + 38 * s, sy + 16 * s, sx + 22 * s, sy + 24 * s)
      ..quadraticBezierTo(sx - 18 * s, sy + 30 * s, sx - 64 * s, sy + 21 * s)
      ..close();
    c.drawPath(
      blanket,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFC46840), Color(0xFF7D3735), Color(0xFF3E1F28)],
        ).createShader(Rect.fromLTWH(sx - 66 * s, sy, 108 * s, 32 * s)),
    );

    // Woven bohemian stripes & dainty fringe tassels on left edge
    final weave = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9 * s
      ..color = const Color(0xFFF5CF92).withValues(alpha: 0.38);
    for (var i = 0; i < 4; i++) {
      final frac = 0.20 + i * 0.20;
      c.drawLine(
        Offset(sx - 56 * s + frac * 78 * s, sy + 8 * s + frac * 2 * s),
        Offset(sx - 60 * s + frac * 80 * s, sy + 22 * s + frac * 3 * s),
        weave,
      );
    }
    c.drawPath(
      Path()
        ..moveTo(sx - 58 * s, sy + 16 * s)
        ..quadraticBezierTo(sx - 18 * s, sy + 18 * s, sx + 26 * s, sy + 15 * s),
      weave..color = const Color(0xFFF6D5A0).withValues(alpha: 0.28),
    );
    // Dainty woven cream fringe tassels along the left blanket edge
    final fringe = Paint()
      ..strokeWidth = 0.85 * s
      ..color = const Color(0xFFE7C28D).withValues(alpha: 0.55);
    for (var f = 0; f < 5; f++) {
      final fy = sy + 13.0 * s + f * 1.9 * s;
      final fx = sx - 57.0 * s - f * 1.4 * s;
      c.drawLine(Offset(fx, fy), Offset(fx - 4.2 * s, fy + 1.2 * s), fringe);
    }
  }

  void _drawFirePitStatic(Canvas c, _BeachLayout l) {
    final s = l.scale;
    final fx = l.firePos.dx;
    final fy = l.firePos.dy;

    // Dark ash pit center
    c.drawOval(
      Rect.fromCenter(center: Offset(fx, fy + 4 * s), width: 52 * s, height: 16 * s),
      Paint()..color = const Color(0xFF150A09),
    );

    // Back half of sculpted coastal stone ring
    const stonesBack = [
      [-24.5, 0.5, 11.0, 6.4],
      [-15.5, -2.5, 11.6, 6.2],
      [-4.2, -3.6, 12.0, 6.0],
      [7.2, -3.2, 11.4, 6.0],
      [17.2, -1.5, 11.0, 6.4],
      [25.0, 1.5, 10.2, 6.2],
    ];
    for (final st in stonesBack) {
      _drawRingStone(c, fx + st[0] * s, fy + st[1] * s, st[2] * s, st[3] * s, true);
    }

    // Prominent crossed charred firewood logs (clearly readable timber!)
    void drawLog(Offset a, Offset b, double thickness) {
      final dir = b - a;
      final angle = math.atan2(dir.dy, dir.dx);
      final len = dir.distance;
      c.save();
      c.translate(a.dx, a.dy);
      c.rotate(angle);
      final logRect = Rect.fromLTWH(0, -thickness * 0.5, len, thickness);
      c.drawRRect(
        RRect.fromRectAndRadius(logRect, Radius.circular(thickness * 0.45)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF834527), // firelit upper bark
              Color(0xFF3E2119), // rich charred wood
              Color(0xFF1A0D0C), // dark underside
            ],
          ).createShader(logRect),
      );
      // Cut timber end-grain highlight
      c.drawOval(
        Rect.fromCenter(center: Offset(thickness * 0.35, 0), width: thickness * 0.65, height: thickness * 0.85),
        Paint()..color = const Color(0xFFA6663E).withValues(alpha: 0.72),
      );
      // Glowing ember fissure line
      c.drawLine(
        Offset(len * 0.28, -thickness * 0.14),
        Offset(len * 0.76, -thickness * 0.06),
        Paint()
          ..strokeWidth = 1.15 * s
          ..color = const Color(0xFFFF7E26).withValues(alpha: 0.75),
      );
      c.restore();
    }

    // Classic criss-cross camp lay protruding visibly beyond the flame base
    drawLog(Offset(fx - 26 * s, fy + 4.5 * s), Offset(fx + 18 * s, fy - 7.5 * s), 6.2 * s);
    drawLog(Offset(fx + 26 * s, fy + 4.0 * s), Offset(fx - 17 * s, fy - 8.0 * s), 6.0 * s);
    drawLog(Offset(fx - 21 * s, fy + 8.0 * s), Offset(fx + 23 * s, fy + 5.5 * s), 5.6 * s);

    // Front half of coastal stone fire ring
    const stonesFront = [
      [-21.0, 6.8, 11.4, 6.4],
      [-10.2, 9.8, 12.2, 6.6],
      [1.8, 10.4, 12.8, 6.8],
      [13.8, 9.2, 11.6, 6.4],
      [22.5, 6.0, 10.6, 6.0],
    ];
    for (final st in stonesFront) {
      _drawRingStone(c, fx + st[0] * s, fy + st[1] * s, st[2] * s, st[3] * s, false);
    }
  }

  void _drawRingStone(
    Canvas c,
    double cx,
    double cy,
    double rw,
    double rh,
    bool isBack,
  ) {
    final rect = Rect.fromCenter(center: Offset(cx, cy), width: rw, height: rh);
    c.drawOval(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: isBack ? Alignment.bottomCenter : Alignment.topCenter,
          end: isBack ? Alignment.topCenter : Alignment.bottomCenter,
          colors: const [
            Color(0xFFA85930), // fire-facing warm rim
            Color(0xFF45343C), // coastal stone body
            Color(0xFF1D1A26), // cool night shadow
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
  }

  void _drawBeachDetailsStatic(Canvas c, _BeachLayout l) {
    final w = l.w, h = l.h, s = l.scale;
    final bladePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.15 * s
      ..color = const Color(0xFF19242C).withValues(alpha: 0.72);
    for (final cluster in [
      Offset(w * 0.055, l.campBaseY + 14 * s),
      Offset(w * 0.935, l.campBaseY + 26 * s),
    ]) {
      for (var k = -2; k <= 2; k++) {
        final lean = k * 5.0 * s;
        final bh = (15.0 + (2 - k.abs()) * 4.2) * s;
        c.drawPath(
          Path()
            ..moveTo(cluster.dx + k * 2.4 * s, cluster.dy)
            ..quadraticBezierTo(
              cluster.dx + lean * 0.5,
              cluster.dy - bh * 0.6,
              cluster.dx + lean,
              cluster.dy - bh,
            ),
          bladePaint,
        );
      }
    }
    final peb = Paint()..color = const Color(0xFF28202B).withValues(alpha: 0.54);
    c.drawOval(Rect.fromCenter(center: Offset(w * 0.14, h * 0.755), width: 10 * s, height: 4.5 * s), peb);
    c.drawOval(Rect.fromCenter(center: Offset(w * 0.86, h * 0.745), width: 12 * s, height: 5.0 * s), peb);
  }

  // ===========================================================================
  // Dynamic Layer 1: Pin-Sharp Twinkling Stars & Liquid Moon Sea Shimmer
  // ===========================================================================

  void _paintTwinklingStars(Canvas canvas, _BeachLayout l, double u) {
    final fill = cache.fillPaint;
    for (final st in _stars) {
      final tw = 0.46 + 0.54 * math.sin(_kTau * st.freq * u + st.phase);
      final pos = Offset(l.w * st.nx, l.h * st.ny);
      final alpha = st.alpha * tw;
      if (st.r > 1.05) {
        cache.setFillColor(const Color(0xFFD6EAFF).withValues(alpha: alpha * 0.22));
        canvas.drawCircle(pos, st.r * 1.9, fill);
      }
      cache.setFillColor(const Color(0xFFFFFBF0).withValues(alpha: alpha));
      canvas.drawCircle(pos, st.r, fill);
    }
  }

  void _paintMoonSeaShimmer(Canvas canvas, _BeachLayout l, double u) {
    final fill = cache.fillPaint;
    final mx = l.moonCenter.dx;
    final topY = l.horizonY + 4.0;
    final botY = l.shoreY(0.20) - 6.0;
    final span = math.max(14.0, botY - topY);

    const rows = 22;
    for (var i = 0; i < rows; i++) {
      final t = i / (rows - 1);
      final y = topY + span * math.pow(t, 1.15).toDouble();
      final waveX = math.sin(_kTau * 2.0 * u + i * 0.88) * (3.5 + t * 8.5);
      final shimmer = 0.50 + 0.50 * math.sin(_kTau * 3.0 * u + i * 1.38);
      final barW = (12.0 + t * 52.0) * (0.76 + 0.28 * shimmer);
      final barH = (1.0 + t * 1.75);
      final alpha = (0.62 - t * 0.28) * shimmer;

      cache.setFillShader(
        ui.Gradient.linear(
          Offset(mx + waveX - barW * 0.5, y),
          Offset(mx + waveX + barW * 0.5, y),
          [
            Colors.transparent,
            const Color(0xFFFFF6D6).withValues(alpha: alpha),
            const Color(0xFFE2ECFC).withValues(alpha: alpha * 0.72),
            Colors.transparent,
          ],
          const [0.0, 0.36, 0.66, 1.0],
        ),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(mx + waveX, y), width: barW, height: barH),
          Radius.circular(barH),
        ),
        fill,
      );
    }
  }

  // ===========================================================================
  // Dynamic Layer 2: Gentle Slow-Motion Translucent Night Ocean Waves
  // (Strictly on the water & wet shoreline BEHIND the dry campsite!)
  // ===========================================================================

  void _paintOceanWaves(
    Canvas canvas,
    _BeachLayout l,
    double u,
    double firePulse,
  ) {
    final w = l.w;
    final s = l.scale;
    final path = cache.workPath;
    final foamPath = cache.workPath2;
    const steps = 32;

    // 1. Subtle distant open-water moonlit wave ripples rolling smoothly inward
    for (var rIdx = 0; rIdx < 3; rIdx++) {
      final rp = (u * 2.0 + rIdx * 0.33) % 1.0;
      final rAlpha = math.sin(rp * math.pi) * 0.22;
      final yFrac = 0.26 + rp * 0.42;
      final ry = l.horizonY + (l.shoreY(0.5) - l.horizonY) * yFrac;
      foamPath.reset();
      for (var i = 0; i <= 20; i++) {
        final nx = i / 20.0;
        final x = w * nx;
        final dy = math.sin(nx * _kTau * 2.5 + rIdx * 1.4 + u * _kTau) * (1.8 * s);
        if (i == 0) {
          foamPath.moveTo(x, ry + dy);
        } else {
          foamPath.lineTo(x, ry + dy);
        }
      }
      cache.strokePaint
        ..strokeWidth = 1.0 * s
        ..color = const Color(0xFF9AC5E8).withValues(alpha: rAlpha);
      canvas.drawPath(foamPath, cache.strokePaint);
    }

    // 2. Three staggered slow-motion shore waves gliding gracefully onto the
    //    wet coastal sand with delicate scalloped crescent foam crests
    for (var waveIdx = 0; waveIdx < 3; waveIdx++) {
      final p = (u * 3.0 + waveIdx * 0.33) % 1.0;
      final reach = math.pow(math.sin(p * math.pi), 0.85).toDouble();
      final alphaEnv = math.sin(p * math.pi).clamp(0.0, 1.0);
      final washOffset = (-12.0 + reach * 24.0 + (waveIdx - 1) * 4.5) * s;

      path.reset();
      foamPath.reset();
      for (var i = 0; i <= steps; i++) {
        final nx = i / steps;
        final x = w * nx;
        final scallop =
            math.sin(nx * _kTau * 2.8 + waveIdx * 1.7 + u * _kTau * 2.0) * (2.6 * s) +
                math.cos(nx * _kTau * 6.0 - waveIdx * 1.1) * (1.1 * s);
        final y = l.shoreY(nx) + washOffset + scallop;
        if (i == 0) {
          path.moveTo(x, y - 16.0 * s);
          path.lineTo(x, y);
          foamPath.moveTo(x, y);
        } else {
          path.lineTo(x, y);
          foamPath.lineTo(x, y);
        }
      }
      for (var i = steps; i >= 0; i--) {
        final nx = i / steps;
        path.lineTo(w * nx, l.shoreY(nx) + washOffset - (12.0 + reach * 10.0) * s);
      }
      path.close();

      // Translucent night sea-glass wave sheet
      final waterAlpha = (0.20 + 0.16 * reach) * alphaEnv;
      cache.setFillShader(
        ui.Gradient.linear(
          Offset(0, l.shoreY(0.5) + washOffset - 18 * s),
          Offset(0, l.shoreY(0.5) + washOffset + 3 * s),
          [
            const Color(0xFF143254).withValues(alpha: 0.0),
            const Color(0xFF2B5B82).withValues(alpha: waterAlpha),
            const Color(0xFF9AC8E8).withValues(alpha: waterAlpha * 1.25),
          ],
          const [0.0, 0.58, 1.0],
        ),
      );
      canvas.drawPath(path, cache.fillPaint);

      // Soft feathered sea-foam veil
      cache.strokePaint
        ..strokeWidth = (2.8 + reach * 1.4) * s
        ..color = const Color(0xFF9ECAF0).withValues(alpha: 0.16 * alphaEnv);
      canvas.drawPath(foamPath, cache.strokePaint);

      // Delicate foamy white-silver crescent lace crest (softly tapers on far right)
      cache.strokePaint
        ..strokeWidth = (1.05 + reach * 0.45) * s
        ..color = const Color(0xFFE6F3FF).withValues(alpha: (0.42 + 0.22 * reach) * alphaEnv);
      canvas.drawPath(foamPath, cache.strokePaint);

      // Subtle warm amber reflection from campfire kissing the nearest wave
      if (waveIdx == 2) {
        final fx = l.firePos.dx;
        final wy = l.shoreY(fx / w) + washOffset;
        cache.setFillShader(
          ui.Gradient.radial(
            Offset(fx, wy),
            44 * s,
            [
              const Color(0xFFFFB25E).withValues(alpha: (0.14 + 0.08 * firePulse) * alphaEnv),
              Colors.transparent,
            ],
          ),
        );
        canvas.drawOval(
          Rect.fromCenter(center: Offset(fx, wy), width: 84 * s, height: 12 * s),
          cache.fillPaint,
        );
      }
    }
  }

  // ===========================================================================
  // Dynamic Layer 3: Flickering Campfire Ambient Light & Swaying Brass Lantern
  // ===========================================================================

  void _paintCampfireAmbientLight(
    Canvas canvas,
    _BeachLayout l,
    double u,
    double pulse,
  ) {
    final s = l.scale;
    final fx = l.firePos.dx;
    final fy = l.firePos.dy;
    final intensity = 0.84 + 0.28 * pulse;

    // Smooth elliptical warm orange-gold ground light pool (fades cleanly to
    // zero before the oval edge so there is NEVER a visible oval cutoff ring!)
    final poolCenter = Offset(fx + 14 * s, fy + 10 * s);
    final poolRx = 185 * s * (0.97 + 0.05 * pulse);
    final poolRy = 76 * s * (0.97 + 0.05 * pulse);
    canvas.save();
    canvas.translate(poolCenter.dx, poolCenter.dy);
    canvas.scale(1.0, poolRy / poolRx);
    cache.setFillShader(
      ui.Gradient.radial(
        Offset.zero,
        poolRx,
        [
          const Color(0xFFFFAD4A).withValues(alpha: 0.34 * intensity),
          const Color(0xFFE56A24).withValues(alpha: 0.17 * intensity),
          const Color(0xFF9C3718).withValues(alpha: 0.05 * intensity),
          Colors.transparent,
        ],
        const [0.0, 0.32, 0.62, 0.94],
      ),
    );
    canvas.drawCircle(Offset.zero, poolRx, cache.fillPaint);
    canvas.restore();

    // Warm flickering firelight rim along left bark edge of the ancient tree
    final tx = l.trunkAnchorX;
    final by = l.trunkBaseY;
    final topY = l.canopyCenter.dy + l.canopyRy * 0.44;
    cache.strokePaint
      ..strokeWidth = 2.0 * s
      ..color = const Color(0xFFFFA548).withValues(alpha: 0.42 + 0.24 * pulse);
    canvas.drawPath(
      Path()
        ..moveTo(tx - 48 * s, by + 4 * s)
        ..cubicTo(tx - 32 * s, by - 5 * s, tx - 24 * s, by - 15 * s, tx - 21.5 * s, by - 34 * s)
        ..cubicTo(tx - 19.5 * s, by - 62 * s, tx - 10.5 * s, (by + topY) * 0.52, tx - 15.0 * s, topY + 18 * s),
      cache.strokePaint,
    );

    // Warm glow spilling out onto the sand from the open tent entrance
    final tentGlow = Offset(l.tentPos.dx + 10 * s, l.tentPos.dy + 14 * s);
    cache.setFillShader(
      ui.Gradient.radial(
        tentGlow,
        52 * s,
        [
          const Color(0xFFFFC970).withValues(alpha: 0.22 + 0.05 * math.sin(_kTau * 4.0 * u)),
          const Color(0xFFE07D32).withValues(alpha: 0.07),
          Colors.transparent,
        ],
        const [0.0, 0.45, 0.95],
      ),
    );
    canvas.drawCircle(tentGlow, 52 * s, cache.fillPaint);
  }

  void _paintCampLantern(Canvas canvas, _BeachLayout l, double u) {
    final s = l.scale * 0.90;
    final lp = l.lanternPos;
    final sway = math.sin(_kTau * 2.0 * u + 0.4) * 0.08;
    final breath = 0.86 + 0.14 * math.sin(_kTau * 6.0 * u + 1.1);

    canvas.save();
    canvas.translate(lp.dx, lp.dy - 14 * s);
    canvas.rotate(sway);

    final lanternCenter = Offset(0, 12 * s);
    cache.setFillShader(
      ui.Gradient.radial(
        lanternCenter,
        36 * s,
        [
          const Color(0xFFFFE79E).withValues(alpha: 0.40 * breath),
          const Color(0xFFF39C3D).withValues(alpha: 0.14 * breath),
          Colors.transparent,
        ],
        const [0.0, 0.42, 0.96],
      ),
    );
    canvas.drawCircle(lanternCenter, 36 * s, cache.fillPaint);

    cache.strokePaint
      ..strokeWidth = 0.9 * s
      ..color = const Color(0xFF8C6944);
    canvas.drawLine(Offset.zero, Offset(0, 5 * s), cache.strokePaint);

    cache.setFillColor(const Color(0xFF5D3F2A));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, 6.2 * s), width: 8.6 * s, height: 2.6 * s),
        Radius.circular(1.3 * s),
      ),
      cache.fillPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, 17.5 * s), width: 9.2 * s, height: 2.8 * s),
        Radius.circular(1.4 * s),
      ),
      cache.fillPaint,
    );

    cache.setFillShader(
      ui.Gradient.radial(
        Offset(0, 12 * s),
        6.2 * s,
        const [Color(0xFFFFFEF0), Color(0xFFFFD874), Color(0xFFEA8A30)],
        const [0.0, 0.55, 1.0],
      ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, 11.8 * s), width: 7.0 * s, height: 9.0 * s),
        Radius.circular(2.6 * s),
      ),
      cache.fillPaint,
    );

    canvas.restore();
  }

  // ===========================================================================
  // Dynamic Layer 4: Painterly Botanical Canopy (Feathered Leaves + Fire Glow)
  // ===========================================================================

  void _paintCanopy(
    Canvas canvas,
    _BeachLayout l,
    double u,
    double pulse,
  ) {
    final cx = l.canopyCenter.dx;
    final cy = l.canopyCenter.dy;
    final rx = l.canopyRx;
    final ry = l.canopyRy;
    final breeze = _seaBreeze(u, lag: 0.04);
    final path = cache.workPath;

    const shadowCols = [
      Color(0xFF060E1A),
      Color(0xFF0B1829),
      Color(0xFF12263A),
      Color(0xFF19334B),
    ];
    const moonCols = [
      Color(0xFF12253B),
      Color(0xFF1F3B58),
      Color(0xFF345B7E),
      Color(0xFF5C86AB),
    ];

    for (final pf in _canopyTufts) {
      final swayBase = math.sin(_kTau * 3.0 * u + pf.phase);
      final windPush = -breeze * (2.4 + pf.layer * 1.4) * l.scale;
      final dx = windPush + swayBase * (0.9 + breeze * 1.3);
      final dy = math.cos(_kTau * 2.0 * u + pf.phase) * (0.5 + breeze * 0.7);

      final pcx = cx + pf.ox * rx + dx;
      final pcy = cy + pf.oy * ry + dy + pf.layer * 1.2 * l.scale;
      final prx = pf.rx * rx;
      final pry = pf.ry * rx;

      canvas.save();
      canvas.translate(pcx, pcy);
      canvas.rotate(pf.angle - breeze * 0.08);

      // Feathered pointed botanical leaf-sprig cluster (never balloon ovals!)
      path
        ..reset()
        ..moveTo(-prx, 0)
        ..quadraticBezierTo(-prx * 0.35, -pry * 1.45, 0, -pry * 1.15)
        ..quadraticBezierTo(prx * 0.45, -pry * 1.40, prx, 0)
        ..quadraticBezierTo(prx * 0.40, pry * 1.32, 0, pry * 1.05)
        ..quadraticBezierTo(-prx * 0.45, pry * 1.36, -prx, 0)
        ..close();

      if (pf.firelit) {
        final warmLeaf = Color.lerp(
          shadowCols[pf.layer],
          const Color(0xFF6B3624),
          0.42 + 0.32 * pulse,
        )!;
        cache.setFillShader(
          ui.Gradient.linear(
            Offset(-prx, pry),
            Offset(prx, -pry),
            [warmLeaf, shadowCols[pf.layer]],
          ),
        );
      } else if (pf.moonlit) {
        cache.setFillShader(
          ui.Gradient.linear(
            Offset(-prx, -pry),
            Offset(prx, pry),
            [moonCols[pf.layer], shadowCols[pf.layer]],
          ),
        );
      } else {
        cache.setFillColor(shadowCols[pf.layer].withValues(alpha: 0.92));
      }
      canvas.drawPath(path, cache.fillPaint);
      canvas.restore();
    }

    // Soft overarching campfire glow softly kissing the underside of the canopy
    final undersideCenter = Offset(cx - rx * 0.36, cy + ry * 0.42);
    cache.setFillShader(
      ui.Gradient.radial(
        undersideCenter,
        rx * 0.65,
        [
          const Color(0xFFFF9F42).withValues(alpha: 0.14 + 0.08 * pulse),
          const Color(0xFFD65E24).withValues(alpha: 0.06 + 0.04 * pulse),
          Colors.transparent,
        ],
        const [0.0, 0.48, 1.0],
      ),
    );
    canvas.drawCircle(undersideCenter, rx * 0.65, cache.fillPaint);
  }

  // ===========================================================================
  // Dynamic Layer 5: Graceful Vietnamese Mỹ Nhân Reading Beside the Campfire
  // ===========================================================================

  void _paintReadingGirl(
    Canvas canvas,
    _BeachLayout l,
    double u,
    double pulse,
  ) {
    final breeze = _seaBreeze(u, lag: 0.08);
    final breezeLag = _seaBreeze(u, lag: 0.14);
    final ripple1 = math.sin(_kTau * 6.0 * u);
    final ripple2 = math.sin(_kTau * 8.0 * u + 1.1);
    final ripple3 = math.cos(_kTau * 5.0 * u + 0.4);
    final breath = math.sin(_kTau * 3.0 * u) * 0.38;

    final waveMid = breeze * 15.0 + ripple1 * (1.0 + breeze * 2.0);
    final waveTip = breezeLag * 24.0 + ripple2 * (1.4 + breezeLag * 3.0);
    final waveLift = breeze * 6.0 + ripple3 * (0.5 + breeze * 1.2);
    final warmBoost = 0.72 + 0.28 * pulse;

    canvas.save();
    canvas.translate(l.seatPos.dx, l.seatPos.dy);
    canvas.scale(l.scale);

    final skinLight = Color.lerp(const Color(0xFFFFE5CC), const Color(0xFFFFF2DF), pulse)!;
    const skinMid = Color(0xFFF3C3A3);
    const skinShade = Color(0xFFC48C78);
    const hairDeep = Color(0xFF0E0B1A);
    const hairMid = Color(0xFF1E172E);
    const hairMoonSheen = Color(0xFF5D769A);
    final hairFireRim = Color.lerp(const Color(0xFFE3823D), const Color(0xFFFFB55E), pulse)!;

    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;

    // 1. Soft warm firelit aura grazing her left silhouette
    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-18, -32),
        58,
        [
          const Color(0xFFFFB55E).withValues(alpha: 0.18 * warmBoost),
          const Color(0xFFE86F28).withValues(alpha: 0.06 * warmBoost),
          Colors.transparent,
        ],
        const [0.0, 0.52, 1.0],
      ),
    );
    canvas.drawCircle(const Offset(-18, -32), 58, fill);

    // 2. Long Silky Back Hair Cascade with gentle coastal breeze motion
    final swayA = breeze * 14.0 + ripple1 * (0.8 + breeze * 1.6);
    final swayB = breezeLag * 22.0 + ripple2 * (1.0 + breezeLag * 2.2);
    final liftA = breeze * 5.0 + ripple3 * (0.4 + breeze * 1.0);

    final mainMane = Path()
      ..moveTo(6.2, -70.0 + breath)
      ..cubicTo(13.2, -60.5 + breath, 14.4 - swayA * 0.07, -44.0, 12.6 - swayA * 0.18, -26.0)
      ..cubicTo(
        10.6 - swayA * 0.36,
        -12.5,
        5.5 - swayB * 0.55,
        -3.5 - liftA * 0.10,
        -4.5 - swayB * 0.85,
        -2.8 - liftA * 0.18 + ripple1 * (0.5 + breeze * 1.1),
      )
      ..cubicTo(
        -1.5 - swayB * 0.52,
        -10.2 - liftA * 0.18,
        1.5 - swayA * 0.30,
        -23.5 - liftA * 0.12,
        -1.4 - swayA * 0.14,
        -40.0 + breath * 0.5,
      )
      ..cubicTo(-3.2, -50.0 + breath, -2.5, -60.0 + breath, 6.2, -70.0 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [hairMid, hairDeep, Color(0xFF0A0816), Color(0xFF1F162D)],
        stops: [0.0, 0.36, 0.72, 1.0],
      ).createShader(const Rect.fromLTWH(-46, -76, 66, 86)),
    );
    canvas.drawPath(mainMane, fill);

    if (breeze > 0.12) {
      final wAlpha = ((breeze - 0.12) / 0.88).clamp(0.0, 1.0);
      final wReach = wAlpha * 20.0;
      final wLift = wAlpha * 5.8;
      for (final (sx, sy, dy1, mult, ey, isLit) in const [
        (7.8, -42.0, -2.5, 1.08, -26.5, true),
        (8.4, -34.0, 0.8, 1.12, -17.5, false),
        (8.6, -24.5, 3.2, 1.00, -8.5, true),
      ]) {
        final reach = wReach * mult;
        stroke
          ..strokeWidth = isLit ? 0.95 : 0.80
          ..color = (isLit ? hairFireRim : hairMoonSheen).withValues(alpha: 0.48 * wAlpha);
        canvas.drawPath(
          Path()
            ..moveTo(sx, sy + breath * 0.5)
            ..cubicTo(
              sx - reach * 0.36,
              sy + dy1 - wLift * 0.24,
              sx - reach * 0.74,
              ey - wLift * 0.36,
              sx - reach - 6.5,
              ey - wLift * 0.20 + ripple1 * 1.2 * wAlpha,
            ),
          stroke,
        );
      }
    }

    // 3. Flowing Firelit Cream-Apricot & Twilight-Rose Dress Over Tucked Knees
    cache.setFillColor(const Color(0xFF0C0811).withValues(alpha: 0.48));
    canvas.drawOval(Rect.fromCenter(center: const Offset(-10, 13.0), width: 72, height: 10.5), fill);

    final underSkirt = Path()
      ..moveTo(11.0, -21.0)
      ..cubicTo(17.5, -9.5, 22.0, 2.5, 21.2, 11.5)
      ..cubicTo(7.5, 16.5, -14.5, 17.5, -36.5 - breeze * 2.4, 13.0)
      ..cubicTo(-43.0 - breeze * 3.0, 11.4, -44.2 - breeze * 2.5, 6.2, -37.2, 2.2)
      ..cubicTo(-27.8, -4.0, -15.5, -14.0, -6.0, -22.0)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xFFF6B783), Color(0xFFC47B6A), Color(0xFF6B4250)],
      ).createShader(const Rect.fromLTWH(-46, -24, 70, 42)),
    );
    canvas.drawPath(underSkirt, fill);

    final mainSkirt = Path()
      ..moveTo(-4.0, -24.5)
      ..cubicTo(-13.5, -19.5, -24.5, -13.8, -29.5, -6.2)
      ..cubicTo(-33.0, -0.2, -35.0 - breeze * 1.8, 6.2, -38.5 - breeze * 2.8, 11.6)
      ..cubicTo(-24.0 - breeze * 1.4, 15.2 + ripple1 * 0.45, -6.0, 15.0 - ripple2 * 0.35, 13.8, 11.2)
      ..cubicTo(17.2, 2.8, 15.2, -10.5, 9.6, -23.5)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color.lerp(const Color(0xFFFFDFB4), const Color(0xFFFFECC9), pulse)!,
          const Color(0xFFE7B697),
          const Color(0xFFA77A7C),
          const Color(0xFF6B4D62),
        ],
        stops: const [0.0, 0.36, 0.72, 1.0],
      ).createShader(const Rect.fromLTWH(-42, -26, 62, 42)),
    );
    canvas.drawPath(mainSkirt, fill);

    stroke
      ..strokeWidth = 0.85
      ..color = const Color(0xFF8A5860).withValues(alpha: 0.46);
    for (final fold in const [
      [-1.0, -20.0, -14.0, -9.0, -26.5, 7.8],
      [2.5, -19.5, -5.5, -6.5, -13.5, 11.2],
      [6.5, -19.0, 4.5, -5.5, 0.5, 11.6],
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(fold[0], fold[1])
          ..quadraticBezierTo(fold[2], fold[3], fold[4] - breeze * 1.1, fold[5]),
        stroke,
      );
    }
    stroke
      ..strokeWidth = 1.30
      ..color = const Color(0xFFFFCC82).withValues(alpha: 0.68 + 0.24 * pulse);
    canvas.drawPath(
      Path()
        ..moveTo(-4.0, -24.5)
        ..cubicTo(-13.5, -19.5, -24.5, -13.8, -29.5, -6.2),
      stroke,
    );

    // 4. Far Arm (Her Left Arm) Reaching Forward to Cradle the Open Book
    final farArmPath = Path()
      ..moveTo(-4.4, -44.8 + breath)
      ..cubicTo(-10.2, -40.2 + breath, -14.0, -34.2, -16.2, -29.0)
      ..cubicTo(-20.2, -27.4, -24.0, -26.4, -27.4, -25.2)
      ..lineTo(-26.0, -21.8)
      ..cubicTo(-21.2, -22.8, -15.4, -24.0, -11.4, -26.4)
      ..cubicTo(-8.8, -31.8, -6.0, -36.8, -1.2, -41.0 + breath)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [skinLight, skinMid, skinShade],
      ).createShader(const Rect.fromLTWH(-28, -46, 28, 26)),
    );
    canvas.drawPath(farArmPath, fill);

    final farSleeve = Path()
      ..moveTo(-4.8, -45.6 + breath)
      ..cubicTo(-11.2, -41.6 + breath, -15.2, -36.0, -17.4, -30.5)
      ..cubicTo(-14.0, -28.0, -10.8, -28.0, -8.8, -29.6)
      ..cubicTo(-6.0, -34.4, -3.2, -38.8, -0.4, -42.4 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        colors: [Color(0xFFFFD8B0), Color(0xFFD59684)],
      ).createShader(const Rect.fromLTWH(-18, -46, 19, 19)),
    );
    canvas.drawPath(farSleeve, fill);

    // 5. Graceful Torso, Firelit Ivory-Blush Bodice & Waist Ribbon Sash
    final bodice = Path()
      ..moveTo(-4.8, -46.2 + breath)
      ..cubicTo(-1.0, -48.8 + breath, 5.2, -48.8 + breath, 8.8, -45.2 + breath)
      ..cubicTo(11.8, -38.2 + breath, 12.2, -30.2, 9.6, -23.0)
      ..lineTo(-3.8, -23.8)
      ..cubicTo(-5.6, -31.5, -6.2, -39.2 + breath, -4.8, -46.2 + breath)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color.lerp(const Color(0xFFFFE5C0), const Color(0xFFFFF0D4), pulse)!,
          const Color(0xFFE7B69A),
          const Color(0xFF966B75),
        ],
      ).createShader(const Rect.fromLTWH(-7, -50, 21, 28)),
    );
    canvas.drawPath(bodice, fill);

    final sashPath = Path()
      ..moveTo(-4.2, -25.2)
      ..quadraticBezierTo(2.8, -23.6, 10.2, -24.4)
      ..lineTo(9.8, -21.2)
      ..quadraticBezierTo(2.8, -20.5, -4.0, -22.2)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        colors: [Color(0xFFEB8968), Color(0xFF9E444A)],
      ).createShader(const Rect.fromLTWH(-5, -26, 16, 6)),
    );
    canvas.drawPath(sashPath, fill);

    for (final (ox, len, mult) in const [(-2.6, 17.5, 1.0), (-1.2, 13.5, 0.78)]) {
      final rw = (breeze * 11.5 + ripple2 * (0.9 + breeze * 1.8)) * mult;
      final rl = breeze * 3.8 * mult;
      stroke
        ..strokeWidth = 1.55
        ..color = mult == 1.0 ? const Color(0xFFEB906F) : const Color(0xFFB35356);
      canvas.drawPath(
        Path()
          ..moveTo(ox, -21.8)
          ..cubicTo(
            ox - 3.0 - rw * 0.35,
            -21.8 + len * 0.38 - rl * 0.25,
            ox - 6.0 - rw * 0.75,
            -21.8 + len * 0.72 - rl * 0.65,
            ox - 9.0 - rw,
            -21.8 + len - rl,
          ),
        stroke,
      );
    }

    // 6. Warm Firelit Open Hardcover Book
    _paintOpenBook(canvas, breeze, ripple1, pulse);

    // Left hand wrapping delicately around the left cover edge
    cache.setFillColor(skinLight);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(-27.8, -26.0), width: 4.5, height: 3.6),
        const Radius.circular(1.7),
      ),
      fill,
    );

    // 7. Near Arm (Her Right Arm), Distinct Sculpted Bell Sleeve & Right Hand
    final rShoulder = Offset(7.2, -44.0 + breath);
    final rElbow = Offset(2.6, -27.2 + breath * 0.4);
    final rWrist = Offset(-10.2, -23.4);

    // Soft arm shadow cast onto her bodice for clear anatomical separation
    cache.setFillColor(const Color(0xFF7B4A54).withValues(alpha: 0.32));
    canvas.drawPath(
      Path()
        ..moveTo(rShoulder.dx - 2.6, rShoulder.dy)
        ..cubicTo(rShoulder.dx - 4.8, rShoulder.dy + 8.5, rElbow.dx - 5.2, rElbow.dy + 4.0, rWrist.dx + 4.0, rWrist.dy + 4.4)
        ..lineTo(rWrist.dx + 5.2, rWrist.dy + 0.8)
        ..cubicTo(rElbow.dx - 1.5, rElbow.dy - 1.5, rShoulder.dx - 0.5, rShoulder.dy + 2.0, rShoulder.dx - 2.6, rShoulder.dy)
        ..close(),
      fill,
    );

    final nearSleeve = Path()
      ..moveTo(rShoulder.dx + 2.2, rShoulder.dy - 1.8)
      ..cubicTo(rShoulder.dx + 5.0, rShoulder.dy + 6.8, rElbow.dx + 5.2, rElbow.dy + 3.4, rWrist.dx + 4.5, rWrist.dy + 3.6)
      ..cubicTo(
        rWrist.dx + 1.8,
        rWrist.dy + 5.8 + breeze * 1.0,
        rElbow.dx - 1.4,
        rElbow.dy + 8.4 + breeze * 0.9,
        rElbow.dx - 4.5,
        rElbow.dy + 2.0,
      )
      ..cubicTo(rShoulder.dx - 3.8, rShoulder.dy + 6.4, rShoulder.dx - 3.4, rShoulder.dy + 0.5, rShoulder.dx - 2.2, rShoulder.dy - 1.2)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xFFFFDCBA), Color(0xFFDAA490), Color(0xFF8B5D69)],
      ).createShader(const Rect.fromLTWH(-14, -47, 27, 32)),
    );
    canvas.drawPath(nearSleeve, fill);
    stroke
      ..strokeWidth = 0.72
      ..color = const Color(0xFF9F6A6C).withValues(alpha: 0.55);
    canvas.drawPath(nearSleeve, stroke);

    final rightForearm = Path()
      ..moveTo(rWrist.dx + 4.2, rWrist.dy - 1.4)
      ..quadraticBezierTo(rWrist.dx + 0.2, rWrist.dy - 1.8, rWrist.dx - 3.2, rWrist.dy - 1.1)
      ..lineTo(rWrist.dx - 2.8, rWrist.dy + 1.9)
      ..quadraticBezierTo(rWrist.dx + 0.8, rWrist.dy + 2.3, rWrist.dx + 4.6, rWrist.dy + 2.2)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [skinLight, skinMid],
      ).createShader(const Rect.fromLTWH(-15, -26, 12, 7)),
    );
    canvas.drawPath(rightForearm, fill);

    final handCenter = Offset(rWrist.dx - 3.6, rWrist.dy - 0.1);
    cache.setFillColor(skinLight);
    canvas.drawOval(Rect.fromCenter(center: handCenter, width: 5.5, height: 3.6), fill);

    // 8. Slender Neck & Firelit Serene Vietnamese Mỹ Nhân Face
    final neck = Path()
      ..moveTo(-1.8, -54.8 + breath)
      ..lineTo(3.4, -54.2 + breath)
      ..cubicTo(3.8, -51.4 + breath, 4.2, -49.0 + breath, 4.4, -47.0 + breath)
      ..lineTo(-2.2, -47.4 + breath)
      ..cubicTo(-2.0, -49.8 + breath, -2.0, -52.2 + breath, -1.8, -54.8 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [skinMid, skinShade],
      ).createShader(const Rect.fromLTWH(-3, -55, 8, 9)),
    );
    canvas.drawPath(neck, fill);

    canvas.save();
    canvas.translate(-0.2, -64.4 + breath);
    canvas.rotate(-0.19);

    final face = Path()
      ..moveTo(-0.6, -11.8)
      ..cubicTo(6.6, -11.8, 10.2, -5.8, 9.2, 1.6)
      ..cubicTo(8.2, 6.8, 3.6, 10.4, -1.6, 11.2)
      ..cubicTo(-5.8, 11.6, -8.8, 9.2, -10.2, 5.8)
      ..cubicTo(-11.2, 3.0, -11.4, -0.4, -10.8, -4.0)
      ..cubicTo(-10.1, -8.0, -6.8, -11.8, -0.6, -11.8)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [skinLight, skinMid, const Color(0xFFBC867C)],
        stops: const [0.0, 0.62, 1.0],
      ).createShader(const Rect.fromLTWH(-12, -12, 23, 24)),
    );
    canvas.drawPath(face, fill);

    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-8.5, 6.5),
        10.5,
        [const Color(0xFFFFC974).withValues(alpha: 0.30 + 0.14 * pulse), Colors.transparent],
      ),
    );
    canvas.drawPath(face, fill);

    cache.setFillColor(skinMid);
    canvas.drawOval(Rect.fromCenter(center: const Offset(3.8, 2.0), width: 3.3, height: 5.0), fill);
    cache.setFillColor(const Color(0xFFFFF4DA));
    canvas.drawCircle(const Offset(3.6, 4.8), 1.05, fill);

    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(-5.0, 3.0),
        4.2,
        [const Color(0xFFF27D84).withValues(alpha: 0.30), Colors.transparent],
      ),
    );
    canvas.drawCircle(const Offset(-5.0, 3.0), 4.2, fill);

    stroke
      ..strokeWidth = 0.58
      ..color = const Color(0xFF341E26);
    canvas.drawPath(Path()..moveTo(-5.6, -3.6)..quadraticBezierTo(-3.5, -4.5, -1.4, -3.4), stroke);
    canvas.drawPath(Path()..moveTo(-10.0, -3.5)..quadraticBezierTo(-8.9, -4.2, -7.8, -3.5), stroke);

    stroke
      ..strokeWidth = 0.84
      ..color = const Color(0xFF1F111E);
    canvas.drawPath(Path()..moveTo(-5.8, -1.0)..quadraticBezierTo(-3.6, 0.35, -1.4, -0.75), stroke);
    stroke.strokeWidth = 0.52;
    canvas.drawLine(const Offset(-1.6, -0.65), const Offset(-0.7, -1.2), stroke);
    stroke.strokeWidth = 0.78;
    canvas.drawPath(Path()..moveTo(-10.0, -1.0)..quadraticBezierTo(-8.9, 0.15, -7.8, -0.75), stroke);

    stroke
      ..strokeWidth = 0.50
      ..color = const Color(0xFFFFF5E0).withValues(alpha: 0.80);
    canvas.drawPath(Path()..moveTo(-7.6, -2.2)..quadraticBezierTo(-8.2, -0.4, -8.6, 1.0), stroke);

    cache.setFillColor(const Color(0xFFDC6474));
    canvas.drawPath(
      Path()
        ..moveTo(-8.5, 4.4)
        ..quadraticBezierTo(-6.9, 4.9, -5.2, 4.2)
        ..quadraticBezierTo(-6.8, 6.1, -8.5, 4.9)
        ..close(),
      fill,
    );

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
        colors: [Color(0xFF3E3A58), hairMid, hairDeep],
        stops: [0.0, 0.36, 1.0],
      ).createShader(const Rect.fromLTWH(-12, -16, 27, 27)),
    );
    canvas.drawPath(crown, fill);

    stroke
      ..strokeWidth = 1.15
      ..color = const Color(0xFFBBD7F4).withValues(alpha: 0.44);
    canvas.drawPath(Path()..moveTo(-4.8, -11.4)..cubicTo(0.0, -13.6, 4.6, -12.6, 8.2, -9.4), stroke);

    final bangSway = breeze * 1.8 + ripple1 * (0.3 + breeze * 0.5);
    cache.setFillColor(hairMid);
    canvas.drawPath(
      Path()
        ..moveTo(-6.2, -9.8)
        ..cubicTo(-9.2 - bangSway * 0.35, -8.6, -10.8 - bangSway * 0.72, -6.2, -10.6 - bangSway * 0.85, -3.6)
        ..cubicTo(-9.5 - bangSway * 0.45, -5.5, -8.0, -7.2, -4.2, -8.6)
        ..close(),
      fill,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-3.4, -9.2)
        ..cubicTo(0.2, -8.0, 2.4, -5.2, 3.0, -1.6)
        ..cubicTo(3.8, -4.6, 2.8, -7.8, -0.4, -9.8)
        ..close(),
      fill,
    );

    const clipPos = Offset(5.0, -2.0);
    cache.setFillColor(const Color(0xFFFFD8AC));
    for (var k = 0; k < 5; k++) {
      final a = k * _kTau / 5.0 - 0.3;
      canvas.drawCircle(clipPos + Offset(math.cos(a) * 1.75, math.sin(a) * 1.75), 1.3, fill);
    }
    cache.setFillColor(const Color(0xFFF5B248));
    canvas.drawCircle(clipPos, 0.9, fill);

    canvas.restore();

    // 9. Front Shoulder Silky Hair Tress catching flickering warm firelight
    final frontTress = Path()
      ..moveTo(8.4, -57.5 + breath)
      ..cubicTo(12.2, -48.5 + breath, 12.8 - waveMid * 0.08, -37.0, 11.0 - waveMid * 0.20, -25.0)
      ..cubicTo(
        8.6 - waveTip * 0.38,
        -15.5,
        3.2 - waveTip * 0.56,
        -9.5 - waveLift * 0.14,
        -2.8 - waveTip * 0.70,
        -6.5 - waveLift * 0.16 + ripple1 * (0.6 + breeze * 1.1),
      )
      ..cubicTo(2.8 - waveTip * 0.44, -12.5 - waveLift * 0.10, 7.2 - waveMid * 0.18, -22.5, 8.2 - waveMid * 0.05, -34.5)
      ..cubicTo(8.6, -43.5 + breath, 7.0, -52.0 + breath, 8.4, -57.5 + breath)
      ..close();
    cache.setFillShader(
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomLeft,
        colors: [hairMid, hairDeep],
      ).createShader(const Rect.fromLTWH(-32, -59, 48, 54)),
    );
    canvas.drawPath(frontTress, fill);

    stroke
      ..strokeWidth = 0.9
      ..color = hairFireRim.withValues(alpha: 0.46 + 0.26 * pulse);
    canvas.drawPath(
      Path()
        ..moveTo(8.5, -51.0 + breath)
        ..cubicTo(10.0 - waveMid * 0.06, -38.5, 8.2 - waveMid * 0.22, -24.5, -1.6 - waveTip * 0.64, -7.6 - waveLift * 0.14),
      stroke,
    );

    canvas.restore();
  }

  void _paintOpenBook(Canvas canvas, double breeze, double ripple, double pulse) {
    final fill = cache.fillPaint;
    final stroke = cache.strokePaint;

    canvas.save();
    canvas.translate(-19.2, -26.6);
    canvas.rotate(0.26);

    cache.setFillShader(
      ui.Gradient.radial(
        const Offset(0, -3),
        22,
        [
          const Color(0xFFFFD88A).withValues(alpha: 0.34 + 0.14 * pulse),
          const Color(0xFFFFA546).withValues(alpha: 0.12),
          Colors.transparent,
        ],
        const [0.0, 0.52, 1.0],
      ),
    );
    canvas.drawCircle(const Offset(0, -3), 22, fill);

    final cover = Path()
      ..moveTo(-14.0, 0.4)
      ..quadraticBezierTo(-7.0, 2.8, 0.0, 4.4)
      ..quadraticBezierTo(7.0, 2.8, 14.0, 0.4)
      ..lineTo(13.4, 2.6)
      ..quadraticBezierTo(6.8, 4.8, 0.0, 6.2)
      ..quadraticBezierTo(-6.8, 4.8, -13.4, 2.6)
      ..close();
    cache.setFillColor(const Color(0xFF642830));
    canvas.drawPath(cover, fill);

    final leftPage = Path()
      ..moveTo(0.0, 3.2)
      ..cubicTo(-4.8, 0.2, -9.6, -1.8, -13.2, -0.8)
      ..lineTo(-10.6, -11.4)
      ..cubicTo(-7.0, -12.8, -3.2, -10.8, 0.0, -7.8)
      ..close();
    cache.setFillShader(
      LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(const Color(0xFFFFF4DC), const Color(0xFFFFFAE8), pulse)!,
          const Color(0xFFF3D4A8),
        ],
      ).createShader(const Rect.fromLTWH(-14, -13, 15, 17)),
    );
    canvas.drawPath(leftPage, fill);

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
        colors: [Color(0xFFFFEDD0), Color(0xFFDFBE94)],
      ).createShader(const Rect.fromLTWH(0, -13, 15, 17)),
    );
    canvas.drawPath(rightPage, fill);

    stroke
      ..strokeWidth = 0.68
      ..color = const Color(0xFF9F7C5B).withValues(alpha: 0.78);
    canvas.drawLine(const Offset(0.0, -7.8), const Offset(0.0, 3.2), stroke);

    stroke
      ..strokeWidth = 0.42
      ..color = const Color(0xFF8C6B50).withValues(alpha: 0.45);
    for (var i = 0; i < 4; i++) {
      final y = -8.4 + i * 2.15;
      canvas.drawLine(Offset(-9.2, y - 0.6), Offset(-2.6, y + 0.8), stroke);
      canvas.drawLine(Offset(2.6, y + 0.8), Offset(9.0, y - 0.6), stroke);
    }

    final lift = ((breeze - 0.35) / 0.65).clamp(0.0, 1.0);
    if (lift > 0.03) {
      final archX = 8.8 - lift * 11.2 + ripple * 0.4;
      final archY = -11.2 - math.sin(lift * math.pi) * 3.8;
      final flutter = Path()
        ..moveTo(0.0, 3.0)
        ..quadraticBezierTo(archX * 0.55, -2.5 - lift * 2.2, archX, archY + 9.0)
        ..lineTo(archX * 0.92, archY)
        ..quadraticBezierTo(archX * 0.45, -10.4 - lift * 2.0, 0.0, -7.8)
        ..close();
      cache.setFillColor(const Color(0xFFFFF6E0).withValues(alpha: 0.90));
      canvas.drawPath(flutter, fill);
    }

    canvas.restore();
  }

  // ===========================================================================
  // Dynamic Layer 6: Rich 5-Layer Organic Sinuous Volumetric Campfire
  // (`lửa đẹp phập phùng` — fluid S-curved flames, embers, fine sparks & smoke)
  // ===========================================================================

  void _paintCampfire(
    Canvas canvas,
    _BeachLayout l,
    double u,
    double pulse,
  ) {
    final s = l.scale;
    final fx = l.firePos.dx;
    final fy = l.firePos.dy;
    final t = u * _kTau;

    // 1. Subtle gossamer rising campfire smoke wisps curling upward
    for (var i = 0; i < 4; i++) {
      final p = (u * 2.0 + i * 0.25) % 1.0;
      final fade = math.sin(p * math.pi).clamp(0.0, 1.0);
      final sy = fy - (34.0 + p * 84.0) * s;
      final sx = fx + math.sin(p * _kTau * 1.4 + i * 1.6) * (8.0 + p * 11.0) * s - p * 14.0 * s;
      final rad = (9.0 + p * 18.0) * s;
      cache.setFillShader(
        ui.Gradient.radial(
          Offset(sx, sy),
          rad,
          [
            const Color(0xFFC8C2D2).withValues(alpha: 0.065 * fade),
            const Color(0xFF9EA8BC).withValues(alpha: 0.025 * fade),
            Colors.transparent,
          ],
          const [0.0, 0.50, 1.0],
        ),
      );
      canvas.drawCircle(Offset(sx, sy), rad, cache.fillPaint);
    }

    // 2. Volumetric outer warm fire-bloom aura (soft feathered radial glow)
    final bloomCenter = Offset(fx, fy - 18.0 * s);
    final bloomR = (76.0 + 12.0 * pulse) * s;
    cache.setFillShader(
      ui.Gradient.radial(
        bloomCenter,
        bloomR,
        [
          const Color(0xFFFFC560).withValues(alpha: 0.36 + 0.14 * pulse),
          const Color(0xFFFF6D1E).withValues(alpha: 0.22 + 0.08 * pulse),
          const Color(0xFFC43412).withValues(alpha: 0.06),
          Colors.transparent,
        ],
        const [0.0, 0.34, 0.64, 0.96],
      ),
    );
    canvas.drawCircle(bloomCenter, bloomR, cache.fillPaint);

    // 3. Pulsing glowing charcoal ember bed nestled between crossed firewood logs
    cache.setFillShader(
      ui.Gradient.radial(
        Offset(fx, fy + 2.0 * s),
        22.0 * s,
        [
          const Color(0xFFFFE78E).withValues(alpha: 0.88 + 0.12 * pulse),
          const Color(0xFFFF6E1A).withValues(alpha: 0.84),
          const Color(0xFF9A1E0C).withValues(alpha: 0.52),
          Colors.transparent,
        ],
        const [0.0, 0.38, 0.72, 1.0],
      ),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(fx, fy + 2.0 * s), width: 38 * s, height: 11 * s),
      cache.fillPaint,
    );

    // Hot glowing charcoal nuggets breathing between the logs
    for (final cSpec in const [
      [-10.5, 2.6, 3.4, 0.4],
      [-3.5, 3.8, 4.0, 1.8],
      [4.8, 3.2, 3.8, 3.1],
      [11.0, 2.2, 3.0, 4.7],
      [0.2, 0.8, 4.2, 2.4],
    ]) {
      final glow = 0.55 + 0.45 * math.sin(t * 6.0 + cSpec[3]);
      cache.setFillColor(Color.lerp(const Color(0xFFDF320E), const Color(0xFFFFBD48), glow)!);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(fx + cSpec[0] * s, fy + cSpec[1] * s),
          width: cSpec[2] * s,
          height: cSpec[2] * 0.58 * s,
        ),
        cache.fillPaint,
      );
    }

    // 4. Five Sinuous Organic Flame Layers (`lửa đẹp phập phùng`)
    // Asymmetric rounded organic teardrop/S-wave flame silhouettes with soft
    // glowing top transparency (never flat sharp triangles!).
    final swayA = (math.sin(t * 5.0) * 4.5 + math.sin(t * 9.0 + 1.1) * 2.4 - 2.6) * s;
    final swayB = (math.sin(t * 6.0 + 2.1) * 4.2 + 2.4) * s;
    final swayC = (math.cos(t * 7.0 + 0.8) * 3.8 - 4.2) * s;
    final stretchA = 0.90 + 0.22 * pulse + 0.05 * math.sin(t * 11.0);
    final stretchB = 0.88 + 0.20 * _firePulse(u, shift: 0.31);

    void paintOrganicFlame({
      required double baseX,
      required double baseY,
      required double bellyW,
      required double height,
      required double midShift,
      required double tipShift,
      required List<Color> colors,
      required List<double> stops,
    }) {
      // Smooth rounded belly curving inward into a graceful S-licking flame spire
      final p = cache.workPath
        ..reset()
        ..moveTo(baseX, baseY + bellyW * 0.22)
        // Left rounded organic flame belly rising into sinuous S-curve tip
        ..cubicTo(
          baseX - bellyW * 1.28,
          baseY - height * 0.10,
          baseX - bellyW * 0.95 + midShift,
          baseY - height * 0.48,
          baseX - bellyW * 0.16 + midShift * 0.65,
          baseY - height * 0.72,
        )
        ..quadraticBezierTo(
          baseX + tipShift * 0.55 - bellyW * 0.08,
          baseY - height * 0.88,
          baseX + tipShift,
          baseY - height,
        )
        // Right returning S-curve tapering smoothly back down into the ember bed
        ..quadraticBezierTo(
          baseX + tipShift * 0.45 + bellyW * 0.28,
          baseY - height * 0.82,
          baseX + bellyW * 0.48 + midShift * 0.45,
          baseY - height * 0.58,
        )
        ..cubicTo(
          baseX + bellyW * 1.18 + midShift * 0.20,
          baseY - height * 0.34,
          baseX + bellyW * 1.24,
          baseY - height * 0.06,
          baseX,
          baseY + bellyW * 0.22,
        )
        ..close();

      cache.setFillShader(
        ui.Gradient.linear(
          Offset(baseX, baseY + bellyW * 0.2),
          Offset(baseX + tipShift * 0.7, baseY - height),
          colors,
          stops,
        ),
      );
      canvas.drawPath(p, cache.fillPaint);
    }

    // Layer 1 (Outermost): Translucent deep vermilion-red enveloping flame tongues
    paintOrganicFlame(
      baseX: fx - 8.5 * s,
      baseY: fy - 1.5 * s,
      bellyW: 8.4 * s,
      height: 31.0 * s * stretchB,
      midShift: -4.2 * s + swayC * 0.45,
      tipShift: swayC - 5.2 * s,
      colors: [
        const Color(0xFFC4280A).withValues(alpha: 0.85),
        const Color(0xFFEF5416).withValues(alpha: 0.72),
        const Color(0xFFFF8628).withValues(alpha: 0.0),
      ],
      stops: const [0.0, 0.55, 1.0],
    );
    paintOrganicFlame(
      baseX: fx + 8.8 * s,
      baseY: fy - 1.5 * s,
      bellyW: 8.0 * s,
      height: 29.0 * s * (0.90 + 0.18 * math.sin(t * 8.0 + 0.9)),
      midShift: 4.0 * s + swayB * 0.45,
      tipShift: swayB + 4.8 * s,
      colors: [
        const Color(0xFFC4280A).withValues(alpha: 0.84),
        const Color(0xFFF05818).withValues(alpha: 0.70),
        const Color(0xFFFF8C2C).withValues(alpha: 0.0),
      ],
      stops: const [0.0, 0.55, 1.0],
    );
    paintOrganicFlame(
      baseX: fx,
      baseY: fy - 0.8 * s,
      bellyW: 14.5 * s,
      height: 49.0 * s * stretchA,
      midShift: -swayA * 0.55,
      tipShift: swayA * 1.25,
      colors: [
        const Color(0xFFD0320E).withValues(alpha: 0.90),
        const Color(0xFFF76218).withValues(alpha: 0.82),
        const Color(0xFFFF9830).withValues(alpha: 0.16),
      ],
      stops: const [0.0, 0.56, 1.0],
    );

    // Layer 2 (Mid-Outer): Luminous tangerine-orange curling twin flame bodies
    paintOrganicFlame(
      baseX: fx - 4.6 * s,
      baseY: fy - 1.0 * s,
      bellyW: 7.8 * s,
      height: 36.5 * s * stretchB,
      midShift: swayC * 0.35,
      tipShift: swayC * 0.70 - 1.8 * s,
      colors: [
        const Color(0xFFFF6E18).withValues(alpha: 0.92),
        const Color(0xFFFF9F2A).withValues(alpha: 0.84),
        const Color(0xFFFFCE52).withValues(alpha: 0.12),
      ],
      stops: const [0.0, 0.58, 1.0],
    );
    paintOrganicFlame(
      baseX: fx + 5.0 * s,
      baseY: fy - 1.0 * s,
      bellyW: 7.4 * s,
      height: 33.5 * s * stretchA,
      midShift: swayB * 0.35,
      tipShift: swayB * 0.75 + 1.6 * s,
      colors: [
        const Color(0xFFFF721A).withValues(alpha: 0.90),
        const Color(0xFFFFA42D).withValues(alpha: 0.82),
        const Color(0xFFFFD258).withValues(alpha: 0.12),
      ],
      stops: const [0.0, 0.58, 1.0],
    );

    // Layer 3 (Mid-Inner): Vibrant golden-amber sinuous central dancing spire
    paintOrganicFlame(
      baseX: fx + 0.5 * s,
      baseY: fy - 1.0 * s,
      bellyW: 10.6 * s,
      height: 38.5 * s * (0.94 + 0.16 * math.sin(t * 9.0 + 0.5)),
      midShift: swayA * 0.42,
      tipShift: swayA * 0.92,
      colors: [
        const Color(0xFFFF9622).withValues(alpha: 0.95),
        const Color(0xFFFFCA42).withValues(alpha: 0.88),
        const Color(0xFFFFEA84).withValues(alpha: 0.25),
      ],
      stops: const [0.0, 0.55, 1.0],
    );

    // Layer 4 (Inner Hot): Bright honey-champagne core
    paintOrganicFlame(
      baseX: fx,
      baseY: fy - 0.6 * s,
      bellyW: 6.8 * s,
      height: 24.5 * s * (0.94 + 0.14 * pulse),
      midShift: -swayA * 0.22,
      tipShift: swayA * 0.44,
      colors: [
        const Color(0xFFFFCE52),
        const Color(0xFFFFF0A4).withValues(alpha: 0.92),
        const Color(0xFFFFFAD8).withValues(alpha: 0.42),
      ],
      stops: const [0.0, 0.56, 1.0],
    );

    // Layer 5 (Heart): Incandescent ivory-gold flame heart above hot embers
    paintOrganicFlame(
      baseX: fx,
      baseY: fy - 0.2 * s,
      bellyW: 4.0 * s,
      height: 13.5 * s * (0.92 + 0.14 * pulse),
      midShift: 0.0,
      tipShift: swayA * 0.18,
      colors: const [Color(0xFFFFF8CA), Color(0xFFFFFFF5)],
      stops: const [0.0, 1.0],
    );

    // Detached tiny dancing flame-tip wisps lifting gracefully from the crest
    for (var wIdx = 0; wIdx < 2; wIdx++) {
      final wp = (u * 5.0 + wIdx * 0.5) % 1.0;
      final wFade = math.sin(wp * math.pi).clamp(0.0, 1.0);
      final wx = fx + swayA * 0.95 + (wIdx == 0 ? -4.2 : 4.6) * s + math.sin(wp * _kTau) * 2.2 * s;
      final wy = fy - (42.0 + wp * 18.0) * s;
      final wr = (1.9 - wp * 0.9) * s;
      cache.setFillColor(const Color(0xFFFFAD3A).withValues(alpha: 0.68 * wFade));
      canvas.drawOval(
        Rect.fromCenter(center: Offset(wx, wy), width: wr * 1.1, height: wr * 2.3),
        cache.fillPaint,
      );
    }

    // 5. Crisp Tiny Incandescent Campfire Sparks Rising Into the Night Sky
    //    (delicate glowing embers, never puffy bubbles!)
    for (final sp in _sparks) {
      final p = (u * sp.cycles + sp.phase) % 1.0;
      final fade = (math.pow(1.0 - p, 0.90) * math.min(1.0, p * 6.0)).toDouble();
      if (fade <= 0.03) continue;

      final sx = fx +
          sp.offsetX * s +
          sp.driftX * s * p +
          math.sin(p * _kTau * 1.5 + sp.phase * _kTau) * sp.swirlAmp * s;
      final sy = fy - (14.0 + sp.riseH * math.pow(p, 0.82).toDouble()) * s;
      final r = sp.size * (1.0 - p * 0.45) * s.clamp(0.85, 1.30);

      final emberGlow = Color.lerp(
        const Color(0xFFFF8C28),
        const Color(0xFFFFE588),
        sp.warmTint,
      )!;
      // Tight warm ember halo
      cache.setFillColor(emberGlow.withValues(alpha: 0.30 * fade));
      canvas.drawCircle(Offset(sx, sy), r * 2.1, cache.fillPaint);
      // Crisp tiny glowing spark streak
      cache.setFillColor(const Color(0xFFFFFAE2).withValues(alpha: 0.94 * fade));
      canvas.drawOval(
        Rect.fromCenter(center: Offset(sx, sy), width: r * 1.1, height: r * 2.0),
        cache.fillPaint,
      );
    }
  }

  // ===========================================================================
  // Dynamic Layer 7: Calm Foreground Atmospheric Veil for Chat Legibility
  // ===========================================================================

  void _paintForegroundCalmVeil(Canvas canvas, _BeachLayout l) {
    final w = l.w, h = l.h;
    // Soft upper sky calm wash so top Live DJ header blends effortlessly
    final topRect = Rect.fromLTWH(0, 0, w, h * 0.15);
    cache.setFillShader(
      ui.Gradient.linear(
        Offset.zero,
        Offset(0, h * 0.15),
        [
          const Color(0xFF03050F).withValues(alpha: 0.30),
          Colors.transparent,
        ],
      ),
    );
    canvas.drawRect(topRect, cache.fillPaint);

    // Velvety dark bottom coastal vignette (70..100%) for crisp live room chat
    final botTop = h * 0.70;
    final botRect = Rect.fromLTWH(0, botTop, w, h - botTop);
    cache.setFillShader(
      ui.Gradient.linear(
        Offset(0, botTop),
        Offset(0, h),
        [
          Colors.transparent,
          const Color(0xFF0A0810).withValues(alpha: 0.56),
          const Color(0xFF06050B).withValues(alpha: 0.92),
        ],
        const [0.0, 0.54, 1.0],
      ),
    );
    canvas.drawRect(botRect, cache.fillPaint);
  }
}
