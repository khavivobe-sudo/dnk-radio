/// Pre-baked static Highland Village Backdrop ("Bản Làng Vùng Cao Đêm Hội")
/// for the 12-second 1,000-xu VIP gift (`gift_campfire_meteor_vip`).
///
/// Renders 180+ detailed architectural and scenic elements ONCE per viewport
/// size into an offscreen `ui.Image`:
/// - Deep indigo-velvet cosmos, painted Milky Way nebula, luminous Full Moon
/// - 3 layered misty Tây Bắc / Tây Nguyên mountain ranges & pine ridge trees
/// - Sweeping moonlit terraced rice fields (ruộng bậc thang) + distant stilt house
/// - Hyper-detailed hero Nhà Sàn (curved thatched roof, crossed khau cút finials,
///   carved timber stilts, under-house firewood & rattan basket, woven bamboo
///   walls, glowing amber lattice windows, veranda with woven thổ cẩm tapestry,
///   hanging dried corn & scarlet chilies, 7-rung bamboo staircase)
/// - Lush bamboo groves, wild banana leaves, winding mountain stream (suối bản),
///   arched bamboo footbridge (cầu tre)
/// - Wooden Cồng Chiêng rack with 3 hammered bronze gongs & Chum Rượu Cần jars
///   with arching bamboo drinking straws
/// - Earthen festival courtyard clearing & stone hearth ring
///
/// Runtime cost per frame: literally ONE GPU `drawImageRect` blit!
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

/// Exact shared layout anchors so live dynamic elements (fire, dancers,
/// swinging red lanterns, window flicker, bunting, floating lotus) lock
/// cleanly to the pre-baked village backdrop.
class HighlandLayout {
  HighlandLayout(Size size)
      : w = size.width,
        h = size.height,
        sc = size.width / 400.0,
        moonCenter = Offset(size.width * 0.765, size.height * 0.175),
        moonRadius = 23.0 * (size.width / 400.0),
        fireCenter = Offset(size.width * 0.50, size.height * 0.692),
        danceCenter = Offset(size.width * 0.50, size.height * 0.708),
        danceRx = size.width * 0.252,
        danceRy = size.height * 0.052,
        streamY = size.height * 0.578,
        eaveLanternAnchors = <Offset>[
          Offset(size.width * 0.125, size.height * 0.453),
          Offset(size.width * 0.275, size.height * 0.456),
          Offset(size.width * 0.432, size.height * 0.453),
        ],
        windowCenters = <Offset>[
          Offset(size.width * 0.185, size.height * 0.481),
          Offset(size.width * 0.295, size.height * 0.481),
          Offset(size.width * 0.365, size.height * 0.486),
        ],
        buntingLeft = Offset(size.width * 0.468, size.height * 0.440),
        buntingRight = Offset(size.width * 0.875, size.height * 0.485),
        gongCenters = <Offset>[
          Offset(size.width * 0.752, size.height * 0.542),
          Offset(size.width * 0.806, size.height * 0.544),
          Offset(size.width * 0.854, size.height * 0.547),
        ];

  final double w;
  final double h;
  final double sc;
  final Offset moonCenter;
  final double moonRadius;
  final Offset fireCenter;
  final Offset danceCenter;
  final double danceRx;
  final double danceRy;
  final double streamY;
  final List<Offset> eaveLanternAnchors;
  final List<Offset> windowCenters;
  final Offset buntingLeft;
  final Offset buntingRight;
  final List<Offset> gongCenters;
}

class HighlandVillageBackdropCache {
  HighlandVillageBackdropCache._();

  static ui.Image? _cached;
  static int _cachedW = 0;
  static int _cachedH = 0;
  static Timer? _webBakeTimer;

  static bool get isBaked => _cached != null;

  static (int, int) _targetDims(Size size) {
    final aspect = size.height / math.max(1.0, size.width);
    final maxW = kIsWeb ? 240 : 540;
    final maxH = kIsWeb ? 420 : 1080;
    final rw = size.width.round().clamp(64, maxW);
    final rh = (rw * aspect).round().clamp(64, maxH);
    return (rw, rh);
  }

  /// Non-blocking cache lookup used on Flutter Web frame 0 so the first paint
  /// of `CampfireMeteorScene` never stalls while the Gift Drawer closes.
  static ui.Image? peek(Size size) {
    if (size.isEmpty || !size.isFinite) return _cached;
    final (rw, rh) = _targetDims(size);
    if (_cached != null && _cachedW == rw && _cachedH == rh) return _cached;
    return _cached;
  }

  /// Schedules a single deferred bake on Flutter Web after frame 0 paints,
  /// avoiding a stacked `Surface._flush` stall during Gift Drawer dismissal.
  static void scheduleWebBake(Size size) {
    if (size.isEmpty || !size.isFinite) return;
    final (rw, rh) = _targetDims(size);
    if (_cached != null && _cachedW == rw && _cachedH == rh) return;
    if (_webBakeTimer?.isActive ?? false) return;
    _webBakeTimer = Timer(const Duration(milliseconds: 140), () {
      _webBakeTimer = null;
      ensure(size);
    });
  }

  /// Returns a size-matched pre-baked `ui.Image`, baking synchronously ONCE
  /// when the viewport aspect/size changes (capped at 240×420 on Web CanvasKit
  /// and 540×1080 on native so bake latency & WebGL VRAM stay featherweight).
  static ui.Image? ensure(Size size) {
    if (size.isEmpty || !size.isFinite) return _cached;
    final (rw, rh) = _targetDims(size);
    if (_cached != null && _cachedW == rw && _cachedH == rh) {
      return _cached;
    }
    try {
      final rec = ui.PictureRecorder();
      final bakeSize = Size(rw.toDouble(), rh.toDouble());
      final canvas = Canvas(rec, Offset.zero & bakeSize);
      _paintStaticVillage(canvas, HighlandLayout(bakeSize));
      if (kIsWeb) {
        // Pre-bake the soft elliptical vignette ONCE into the static texture so
        // per-frame Web painting needs zero `saveLayer` + `BlendMode.dstOut`.
        canvas.save();
        canvas.translate(bakeSize.width / 2, bakeSize.height / 2);
        canvas.scale(bakeSize.width / 2, bakeSize.height / 2);
        canvas.drawRect(
          const Rect.fromLTRB(-1.2, -1.2, 1.2, 1.2),
          Paint()
            ..blendMode = BlendMode.dstOut
            ..shader = ui.Gradient.radial(Offset.zero, 0.98, const [
              Color(0x00000000),
              Color(0x00000000),
              Color(0x59000000),
              Color(0xBF000000),
              Color(0xFF000000),
            ], const [0, 0.65, 0.8, 0.92, 1]),
        );
        canvas.restore();
      }
      final pic = rec.endRecording();
      final img = pic.toImageSync(rw, rh);
      pic.dispose();
      _cached?.dispose();
      _cached = img;
      _cachedW = rw;
      _cachedH = rh;
      return img;
    } catch (_) {
      return _cached;
    }
  }

  static void _paintStaticVillage(Canvas c, HighlandLayout L) {
    _paintSkyAndMilkyWay(c, L);
    _paintFullMoon(c, L);
    _paintFarAndMidMountains(c, L);
    _paintTerracedRiceFields(c, L);
    _paintDistantStiltHouse(c, L);
    _paintBambooAndFoliageBack(c, L);
    _paintMountainStreamAndBridge(c, L);
    _paintHeroNhaSan(c, L);
    _paintFestivalCourtyard(c, L);
    _paintGongRack(c, L);
    _paintChumRuouCan(c, L);
    _paintForegroundFoliageFrame(c, L);
  }

  // ─────────────── 1. VELVET NIGHT SKY & MILKY WAY ───────────────

  static void _paintSkyAndMilkyWay(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;
    c.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h),
          const [
            Color(0xFF070617),
            Color(0xFF101030),
            Color(0xFF1F163B),
            Color(0xFF281938),
            Color(0xFF1B1028),
            Color(0xFF0C0716),
          ],
          const [0.0, 0.22, 0.42, 0.58, 0.74, 1.0],
        ),
    );

    // Subtle painted Milky Way nebula ribbon rising diagonally across the upper sky
    const clouds = [
      (0.24, 0.29, 0.34, 0.11, Color(0xFF47378C), 0.22),
      (0.42, 0.23, 0.38, 0.12, Color(0xFF3E6A9C), 0.18),
      (0.58, 0.18, 0.32, 0.10, Color(0xFF6B428C), 0.17),
      (0.32, 0.25, 0.24, 0.08, Color(0xFF6AE0D4), 0.09),
      (0.50, 0.21, 0.22, 0.07, Color(0xFFE08AC4), 0.09),
      (0.76, 0.18, 0.36, 0.14, Color(0xFFFFCF7A), 0.11),
    ];
    for (final cl in clouds) {
      final ctr = Offset(w * cl.$1, h * cl.$2);
      final rx = w * cl.$3;
      final ry = h * cl.$4;
      c.save();
      c.translate(ctr.dx, ctr.dy);
      c.scale(1.0, ry / rx);
      c.drawCircle(
        Offset.zero,
        rx,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(Offset.zero, rx, [
            withA(cl.$5, cl.$6),
            withA(cl.$5, cl.$6 * 0.42),
            withA(cl.$5, 0.0),
          ], const [0.0, 0.48, 1.0]),
      );
      c.restore();
    }

    // Fine distant star dust baked into the cosmos (140 varied micro-stars)
    final starP = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 140; i++) {
      final u = hash(i * 13 + 7);
      final v = hash(i * 29 + 19);
      final x = w * (0.05 + 0.90 * u);
      final y = h * (0.04 + 0.36 * v);
      // Concentrate gently along diagonal Milky Way band
      final bandDist = ((y / h) - (0.31 - 0.17 * u)).abs();
      final bandBoost = math.exp(-bandDist * bandDist / 0.012);
      final r = (0.45 + 0.85 * hash(i * 7 + 3) + 0.35 * bandBoost) * sc;
      final col = i % 7 == 0
          ? const Color(0xFFFFE7AE)
          : (i % 5 == 0 ? const Color(0xFFB5E8FF) : const Color(0xFFE8EEFF));
      final alpha = (0.18 + 0.55 * hash(i * 17 + 11) + 0.20 * bandBoost).clamp(0.0, 0.90);
      starP.color = withA(col, alpha);
      c.drawCircle(Offset(x, y), r, starP);
    }
  }

  static void _paintFullMoon(Canvas c, HighlandLayout L) {
    final pos = L.moonCenter;
    final r = L.moonRadius;

    // Multi-tier lunar halo (silky, zero banding)
    c.drawCircle(
      pos,
      r * 4.5,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(pos, r * 4.5, const [
          Color(0x45FFE39B),
          Color(0x20FFCA72),
          Color(0x0A8CA8FF),
          Color(0x008CA8FF),
        ], const [0.0, 0.25, 0.58, 1.0]),
    );
    c.drawCircle(
      pos,
      r * 1.9,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(pos, r * 1.9, const [
          Color(0x70FFF8DF),
          Color(0x2EFFDF95),
          Color(0x00FFDF95),
        ], const [0.0, 0.45, 1.0]),
    );

    // Moon disc
    c.drawCircle(
      pos,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          pos.translate(-r * 0.22, -r * 0.22),
          r * 1.30,
          const [
            Color(0xFFFFFFF4),
            Color(0xFFFFEDC0),
            Color(0xFFFFD37C),
            Color(0xFFE6AC52),
          ],
          const [0.0, 0.52, 0.84, 1.0],
        ),
    );

    // Subtle poetic lunar mare shadows (cây đa silhouette texture) — all 3
    // ovals sit strictly inside radius `r`, avoiding a stencil clipPath shader.
    final mareP = Paint()..color = const Color(0x24B87E34);
    c.drawOval(Rect.fromCenter(center: pos.translate(r * 0.22, -r * 0.08), width: r * 0.68, height: r * 0.46), mareP);
    c.drawOval(Rect.fromCenter(center: pos.translate(-r * 0.26, r * 0.18), width: r * 0.52, height: r * 0.36), mareP);
    c.drawOval(Rect.fromCenter(center: pos.translate(r * 0.06, r * 0.36), width: r * 0.44, height: r * 0.24), mareP);

    // Fine luminous rim
    c.drawCircle(
      pos,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0x90FFFDF0),
    );
  }

  // ─────────────── 2. LAYERED MOUNTAINS & PINE RIDGES ───────────────

  static void _paintFarAndMidMountains(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;

    double farY(double u) {
      // Dramatic jagged Hoàng Liên Sơn mountain peaks
      final p1 = math.exp(-math.pow((u - 0.16) / 0.11, 2)) * 0.085;
      final p2 = math.exp(-math.pow((u - 0.39) / 0.13, 2)) * 0.095;
      final p3 = math.exp(-math.pow((u - 0.62) / 0.10, 2)) * 0.072;
      final p4 = math.exp(-math.pow((u - 0.86) / 0.12, 2)) * 0.090;
      final jag = 0.011 * math.sin(u * 23.0 + 0.5) + 0.006 * math.cos(u * 41.0);
      return h * (0.435 - p1 - p2 - p3 - p4 - jag);
    }

    double midY(double u) {
      // Mid highland terraced hills sloping gently down toward the village valley
      final leftHill = math.exp(-math.pow((u - 0.10) / 0.18, 2)) * 0.072;
      final rightHill = math.exp(-math.pow((u - 0.84) / 0.22, 2)) * 0.088;
      final centerSaddle = math.exp(-math.pow((u - 0.50) / 0.16, 2)) * 0.024;
      final wave = 0.008 * math.sin(u * 14.0 + 1.2);
      return h * (0.482 - leftHill - rightHill - centerSaddle - wave);
    }

    // Far mountain range fill + silver moonlight rim
    final farFill = Path()..moveTo(-2, h * 0.64);
    final farRim = Path();
    const steps = 110;
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = u * w, y = farY(u);
      farFill.lineTo(x, y);
      i == 0 ? farRim.moveTo(x, y) : farRim.lineTo(x, y);
    }
    farFill
      ..lineTo(w + 2, h * 0.64)
      ..close();
    c.drawPath(
      farFill,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.30),
          Offset(0, h * 0.54),
          const [Color(0xFF342E66), Color(0xFF211C48), Color(0xFF181434)],
          const [0.0, 0.55, 1.0],
        ),
    );
    c.drawPath(
      farRim,
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 * sc
        ..shader = ui.Gradient.linear(
          Offset(w * 0.08, 0),
          Offset(w * 0.92, 0),
          const [Color(0x10A8C0FF), Color(0x22D6DCFF), Color(0x3EFFEBBA)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Subtle mountain valley haze sitting between far & mid ranges
    c.drawRect(
      Rect.fromLTWH(0, h * 0.39, w, h * 0.13),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.39),
          Offset(0, h * 0.52),
          const [Color(0x008098DA), Color(0x2692ACE8), Color(0x008098DA)],
          const [0.0, 0.52, 1.0],
        ),
    );

    // Mid mountain hillside fill
    final midFill = Path()..moveTo(-2, h * 0.66);
    final midRim = Path();
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = u * w, y = midY(u);
      midFill.lineTo(x, y);
      i == 0 ? midRim.moveTo(x, y) : midRim.lineTo(x, y);
    }
    midFill
      ..lineTo(w + 2, h * 0.66)
      ..close();
    c.drawPath(
      midFill,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.37),
          Offset(0, h * 0.60),
          const [Color(0xFF242449), Color(0xFF1A1736), Color(0xFF140F26)],
          const [0.0, 0.55, 1.0],
        ),
    );
    c.drawPath(
      midRim,
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0 * sc
        ..color = const Color(0x38D5D8FF),
    );

    // Tiny highland pine & sa-mu tree silhouettes dotting the mid-mountain crests
    final pineP = Paint()..color = const Color(0xFF181934);
    for (var i = 0; i < 42; i++) {
      final u = 0.03 + 0.94 * (i / 41.0) + (hash(i + 70) - 0.5) * 0.015;
      // Leave crisp clearing right behind the main Nhà Sàn roof silhouette
      if (u > 0.14 && u < 0.43) continue;
      final tx = u * w;
      final ty = midY(u) + 1.5 * sc;
      final th = (6.5 + 7.5 * hash(i + 91)) * sc;
      final tw = th * 0.42;
      final tree = Path()
        ..moveTo(tx, ty - th)
        ..lineTo(tx + tw * 0.55, ty - th * 0.55)
        ..lineTo(tx + tw * 0.25, ty - th * 0.55)
        ..lineTo(tx + tw * 0.85, ty - th * 0.22)
        ..lineTo(tx + tw * 0.38, ty - th * 0.22)
        ..lineTo(tx + tw, ty + 2 * sc)
        ..lineTo(tx - tw, ty + 2 * sc)
        ..lineTo(tx - tw * 0.38, ty - th * 0.22)
        ..lineTo(tx - tw * 0.85, ty - th * 0.22)
        ..lineTo(tx - tw * 0.25, ty - th * 0.55)
        ..lineTo(tx - tw * 0.55, ty - th * 0.55)
        ..close();
      c.drawPath(tree, pineP);
    }
  }

  // ─────────────── 3. MOONLIT RUỘNG BẬC THANG (TERRACED RICE FIELDS) ───────────────

  static void _paintTerracedRiceFields(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;

    // Sculpted organic moonlit Tây Bắc terraced hillsides (2 interlocking curved
    // hill-mound bowls with deep indigo twilight earth & soft moonlit water sheen —
    // zero harsh zebra stripes!).
    void paintTerraceHill({
      required Offset apex,
      required double spanX,
      required int tiers,
      required double stepY,
      required double startW,
      required double spreadW,
      required double archSign,
    }) {
      for (var row = 0; row < tiers; row++) {
        final frac = row / math.max(1, tiers - 1);
        final y = apex.dy + row * stepY * (0.85 + 0.35 * frac);
        final halfW = (startW + spreadW * math.pow(frac, 0.82)) * spanX;
        final arch = (7.5 + 8.5 * frac) * sc * archSign;
        final waterH = (2.6 + 2.4 * frac) * sc;
        final earthH = (5.0 + 4.0 * frac) * sc;

        final xL = apex.dx - halfW;
        final xR = apex.dx + halfW;
        final ctrl = Offset(apex.dx + archSign * 8 * sc * frac, y + arch);

        // 1. Soft twilight paddy water pool catching directional moonlight
        final water = Path()
          ..moveTo(xL, y)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy, xR, y - 3.5 * sc * archSign)
          ..lineTo(xR, y - 3.5 * sc * archSign + waterH)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy + waterH * 1.15, xL, y + waterH)
          ..close();

        c.drawPath(
          water,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(xL, y),
              Offset(xR, y),
              [
                withA(const Color(0xFF1F2142), 0.15),
                withA(const Color(0xFF333A68), 0.55 + frac * 0.12),
                withA(const Color(0xFF6B6E9E), 0.44 + frac * 0.12),
                withA(const Color(0xFFA89C9E), 0.28 + frac * 0.10),
                withA(const Color(0xFF202246), 0.15),
              ],
              const [0.0, 0.24, 0.58, 0.78, 1.0],
            ),
        );

        // 2. Soft dark earth embankment directly below water
        final bank = Path()
          ..moveTo(xL, y + waterH)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy + waterH * 1.15, xR, y - 3.5 * sc * archSign + waterH)
          ..lineTo(xR, y - 3.5 * sc * archSign + waterH + earthH)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy + waterH + earthH, xL, y + waterH + earthH)
          ..close();
        c.drawPath(
          bank,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(xL, y),
              Offset(xR, y),
              [
                withA(const Color(0xFF141128), 0.25),
                withA(const Color(0xFF16132E), 0.85),
                withA(const Color(0xFF1A142D), 0.88),
                withA(const Color(0xFF120D22), 0.30),
              ],
              const [0.0, 0.25, 0.78, 1.0],
            ),
        );

        // 3. Delicate moonlit silver-gold specular edge kissing the upper paddy lip
        final lip = Path()
          ..moveTo(xL + halfW * 0.16, y + arch * 0.14)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy, xR - halfW * 0.14, y - 2.5 * sc * archSign);
        c.drawPath(
          lip,
          Paint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (0.65 + frac * 0.30) * sc
            ..shader = ui.Gradient.linear(
              Offset(xL, 0),
              Offset(xR, 0),
              const [
                Color(0x00A8B8EE),
                Color(0x32C4D2FF),
                Color(0x52FFEBC4),
                Color(0x00A8B8EE),
              ],
              const [0.0, 0.38, 0.72, 1.0],
            ),
        );
      }
    }

    // Back-right sweeping hillside terraces descending gently from the distant stilt house
    paintTerraceHill(
      apex: Offset(w * 0.77, h * 0.445),
      spanX: w * 0.34,
      tiers: 7,
      stepY: 11.5 * sc,
      startW: 0.30,
      spreadW: 0.78,
      archSign: 1.0,
    );
    // Center-mid interlocking bowl terrace curving behind the bamboo footbridge
    paintTerraceHill(
      apex: Offset(w * 0.56, h * 0.478),
      spanX: w * 0.26,
      tiers: 5,
      stepY: 11.0 * sc,
      startW: 0.38,
      spreadW: 0.72,
      archSign: 0.85,
    );
  }

  // ─────────────── 4. DISTANT SECONDARY NHÀ SÀN (VILLAGE DEPTH) ───────────────

  static void _paintDistantStiltHouse(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;
    final cx = w * 0.785;
    final floorY = h * 0.448;
    final s = sc * 0.44;

    // Stilts
    final woodDark = Paint()
      ..color = const Color(0xFF181020)
      ..strokeWidth = 2.6 * s
      ..strokeCap = StrokeCap.round;
    for (final dx in const [-32.0, -10.0, 12.0, 32.0]) {
      c.drawLine(Offset(cx + dx * s, floorY), Offset(cx + dx * s, floorY + 26 * s), woodDark);
    }
    // Cabin body
    c.drawRect(
      Rect.fromLTRB(cx - 38 * s, floorY - 30 * s, cx + 38 * s, floorY + 2 * s),
      Paint()..color = const Color(0xFF23162B),
    );
    // Two cozy glowing amber windows
    for (final dx in const [-16.0, 14.0]) {
      final wr = Rect.fromCenter(center: Offset(cx + dx * s, floorY - 15 * s), width: 13 * s, height: 11 * s);
      c.drawCircle(
        wr.center,
        16 * s,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(wr.center, 16 * s, const [
            Color(0x70FFBE55),
            Color(0x00FFBE55),
          ]),
      );
      c.drawRect(wr, Paint()..color = const Color(0xFFFFD878));
    }
    // Sweeping roof + tiny khau cút
    final roof = Path()
      ..moveTo(cx - 56 * s, floorY - 24 * s)
      ..quadraticBezierTo(cx - 36 * s, floorY - 56 * s, cx - 24 * s, floorY - 64 * s)
      ..lineTo(cx + 24 * s, floorY - 64 * s)
      ..quadraticBezierTo(cx + 36 * s, floorY - 56 * s, cx + 56 * s, floorY - 24 * s)
      ..quadraticBezierTo(cx, floorY - 29 * s, cx - 56 * s, floorY - 24 * s)
      ..close();
    c.drawPath(
      roof,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cx, floorY - 65 * s),
          Offset(cx, floorY - 22 * s),
          const [Color(0xFF392848), Color(0xFF1C1226)],
        ),
    );
    final hornP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * s
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF9684B0);
    for (final endX in [cx - 24 * s, cx + 24 * s]) {
      c.drawLine(Offset(endX - 4 * s, floorY - 62 * s), Offset(endX + 4 * s, floorY - 73 * s), hornP);
      c.drawLine(Offset(endX + 4 * s, floorY - 62 * s), Offset(endX - 4 * s, floorY - 73 * s), hornP);
    }
  }

  // ─────────────── 5. BAMBOO GROVES & WILD BANANA FOLIAGE ───────────────

  static void _paintBambooAndFoliageBack(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;

    void drawBambooStalk(Offset base, double height, double lean, double thickness, Color col) {
      final tip = Offset(base.dx + lean, base.dy - height);
      final ctrl = Offset(base.dx + lean * 0.35, base.dy - height * 0.55);
      final stalkP = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = thickness
        ..color = col;
      final path = Path()
        ..moveTo(base.dx, base.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy);
      c.drawPath(path, stalkP);

      // Segmented bamboo nodes + feathery pointed leaf clusters
      final nodeP = Paint()
        ..strokeWidth = 1.1 * sc
        ..color = Color.lerp(col, const Color(0xFF6B8A7A), 0.38)!;
      final leafP = Paint()..color = Color.lerp(col, const Color(0xFF1A353B), 0.45)!;
      const nodes = 6;
      for (var n = 1; n <= nodes; n++) {
        final t = n / (nodes + 0.3);
        final mt = 1 - t;
        final px = mt * mt * base.dx + 2 * mt * t * ctrl.dx + t * t * tip.dx;
        final py = mt * mt * base.dy + 2 * mt * t * ctrl.dy + t * t * tip.dy;
        c.drawLine(Offset(px - thickness * 0.7, py), Offset(px + thickness * 0.7, py), nodeP);

        if (n >= 3) {
          final side = n.isEven ? 1.0 : -1.0;
          for (var lf = 0; lf < 4; lf++) {
            final ang = side * (0.35 + lf * 0.34) - 0.65;
            final len = (11.0 + lf * 2.5) * sc;
            c.save();
            c.translate(px, py);
            c.rotate(ang);
            final leaf = Path()
              ..moveTo(0, 0)
              ..quadraticBezierTo(len * 0.45, -2.3 * sc, len, 0)
              ..quadraticBezierTo(len * 0.45, 2.3 * sc, 0, 0)
              ..close();
            c.drawPath(leaf, leafP);
            c.restore();
          }
        }
      }
    }

    // Left bamboo grove framing behind the hero Nhà Sàn
    drawBambooStalk(Offset(w * 0.055, h * 0.61), h * 0.24, 16 * sc, 3.2 * sc, const Color(0xFF162733));
    drawBambooStalk(Offset(w * 0.085, h * 0.60), h * 0.27, -8 * sc, 3.6 * sc, const Color(0xFF1C323E));
    drawBambooStalk(Offset(w * 0.112, h * 0.59), h * 0.21, 12 * sc, 2.8 * sc, const Color(0xFF172B36));

    // Right bamboo grove framing behind the gong rack & village entrance
    drawBambooStalk(Offset(w * 0.895, h * 0.61), h * 0.24, -18 * sc, 3.5 * sc, const Color(0xFF192D3A));
    drawBambooStalk(Offset(w * 0.925, h * 0.62), h * 0.26, -12 * sc, 3.8 * sc, const Color(0xFF132330));
    drawBambooStalk(Offset(w * 0.865, h * 0.59), h * 0.19, -14 * sc, 2.7 * sc, const Color(0xFF1E3642));

    // Wild banana leaf cluster tucked beside left Nhà Sàn foundation
    void drawBananaLeaf(Offset root, double len, double angle, Color col) {
      c.save();
      c.translate(root.dx, root.dy);
      c.rotate(angle);
      final leaf = Path()
        ..moveTo(0, 0)
        ..cubicTo(len * 0.28, -len * 0.20, len * 0.72, -len * 0.18, len, 0)
        ..cubicTo(len * 0.72, len * 0.18, len * 0.28, len * 0.16, 0, 0)
        ..close();
      c.drawPath(leaf, Paint()..color = col);
      // Leaf midrib catching soft firelight
      c.drawLine(
        Offset.zero,
        Offset(len * 0.92, 0),
        Paint()
          ..strokeWidth = 0.9 * sc
          ..color = Color.lerp(col, const Color(0xFF5A7868), 0.45)!,
      );
      c.restore();
    }

    final bananaRoot = Offset(w * 0.10, h * 0.585);
    drawBananaLeaf(bananaRoot, 38 * sc, -2.35, const Color(0xFF162C2B));
    drawBananaLeaf(bananaRoot, 44 * sc, -1.90, const Color(0xFF1C3833));
    drawBananaLeaf(bananaRoot, 35 * sc, -1.42, const Color(0xFF21423A));
    drawBananaLeaf(bananaRoot, 30 * sc, -2.72, const Color(0xFF122325));
  }

  // ─────────────── 6. MOUNTAIN STREAM (SUỐI BẢN) & BAMBOO FOOTBRIDGE ───────────────

  static void _paintMountainStreamAndBridge(Canvas c, HighlandLayout L) {
    final w = L.w, sc = L.sc;
    final sy = L.streamY;

    // Winding highland stream behind the festival clearing (right -> center)
    final stream = Path()
      ..moveTo(w * 0.40, sy + 18 * sc)
      ..cubicTo(w * 0.52, sy - 4 * sc, w * 0.68, sy - 8 * sc, w * 0.98, sy - 22 * sc)
      ..lineTo(w * 0.98, sy + 12 * sc)
      ..cubicTo(w * 0.72, sy + 14 * sc, w * 0.55, sy + 20 * sc, w * 0.40, sy + 34 * sc)
      ..close();
    c.drawPath(
      stream,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.45, sy - 16 * sc),
          Offset(w * 0.85, sy + 22 * sc),
          const [
            Color(0xFF151936),
            Color(0xFF233058),
            Color(0xFF2E3C66),
            Color(0xFF161832),
          ],
          const [0.0, 0.35, 0.68, 1.0],
        ),
    );

    // Subtle moonlit specular water sheen
    c.drawOval(
      Rect.fromCenter(center: Offset(w * 0.72, sy - 2 * sc), width: 78 * sc, height: 11 * sc),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(w * 0.72, sy - 2 * sc),
          40 * sc,
          const [Color(0x38FFE5A8), Color(0x00FFE5A8)],
        ),
    );

    // Charming arched bamboo footbridge (cầu tre) spanning the stream at x = 0.54..0.67
    final bx0 = w * 0.545, bx1 = w * 0.675;
    final by0 = sy + 6 * sc, by1 = sy - 1 * sc;
    final bPeak = Offset((bx0 + bx1) * 0.5, sy - 14 * sc);

    final deck = Path()
      ..moveTo(bx0, by0)
      ..quadraticBezierTo(bPeak.dx, bPeak.dy, bx1, by1);
    final rail = Path()
      ..moveTo(bx0, by0 - 11 * sc)
      ..quadraticBezierTo(bPeak.dx, bPeak.dy - 11 * sc, bx1, by1 - 11 * sc);

    // Bridge support stilts dipping into the water
    final postP = Paint()
      ..strokeWidth = 2.0 * sc
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF3E2922);
    for (var i = 0; i <= 4; i++) {
      final t = i / 4.0;
      final mt = 1 - t;
      final px = mt * mt * bx0 + 2 * mt * t * bPeak.dx + t * t * bx1;
      final py = mt * mt * by0 + 2 * mt * t * bPeak.dy + t * t * by1;
      c.drawLine(Offset(px, py - 11 * sc), Offset(px, py + 8 * sc), postP);
    }
    // Bridge deck & curved handrail
    c.drawPath(
      deck,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF4A3124),
    );
    c.drawPath(
      deck,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1 * sc
        ..color = const Color(0x88D99B58),
    );
    c.drawPath(
      rail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF7B5438),
    );
  }

  // ─────────────── 7. HERO NHÀ SÀN (HIGHLAND STILT HOUSE) ───────────────

  static void _paintHeroNhaSan(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;

    final cabinL = w * 0.118;
    final cabinR = w * 0.378;
    final verandaR = w * 0.448;
    final floorY = h * 0.514;
    final wallTopY = h * 0.451;
    final groundY = h * 0.583;

    // A. Warm earthen hillside pad & shadow beneath the stilt house
    c.drawOval(
      Rect.fromCenter(center: Offset(w * 0.275, groundY + 4 * sc), width: w * 0.42, height: 22 * sc),
      Paint()..color = const Color(0xAA0C0714),
    );

    // B. Under-stilt cavity + back row of timber stilts (depth!)
    final backStiltP = Paint()
      ..strokeWidth = 3.8 * sc
      ..strokeCap = StrokeCap.square
      ..color = const Color(0xFF1A0F14);
    for (final frac in const [0.16, 0.26, 0.35, 0.42]) {
      c.drawLine(Offset(w * frac, floorY + 2 * sc), Offset(w * frac, groundY - 3 * sc), backStiltP);
    }

    // Stacked firewood pile (đống củi khô) tucked neatly under the left bay
    final logBaseX = w * 0.155;
    final logBaseY = groundY - 2 * sc;
    for (var row = 0; row < 3; row++) {
      final count = 5 - row;
      for (var k = 0; k < count; k++) {
        final lx = logBaseX + (k + row * 0.5) * 5.2 * sc;
        final ly = logBaseY - row * 4.2 * sc;
        c.drawCircle(Offset(lx, ly), 2.4 * sc, Paint()..color = const Color(0xFF42261C));
        c.drawCircle(Offset(lx + 0.4 * sc, ly - 0.3 * sc), 1.5 * sc, Paint()..color = const Color(0xFF8C5636));
      }
    }

    // Traditional woven rattan back-basket (gùi vùng cao) leaning near middle stilt
    final guiPos = Offset(w * 0.285, groundY - 1 * sc);
    final gui = Path()
      ..moveTo(guiPos.dx - 5.2 * sc, guiPos.dy - 14 * sc)
      ..lineTo(guiPos.dx + 5.2 * sc, guiPos.dy - 14 * sc)
      ..lineTo(guiPos.dx + 3.4 * sc, guiPos.dy)
      ..lineTo(guiPos.dx - 3.4 * sc, guiPos.dy)
      ..close();
    c.drawPath(gui, Paint()..color = const Color(0xFF6B4429));
    c.drawPath(
      gui,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8 * sc
        ..color = const Color(0xFFB37C48),
    );
    // Cross-weave lines on the gùi
    for (var r = 1; r <= 3; r++) {
      final gy = guiPos.dy - r * 3.4 * sc;
      c.drawLine(
        Offset(guiPos.dx - 4.0 * sc, gy),
        Offset(guiPos.dx + 4.0 * sc, gy),
        Paint()
          ..strokeWidth = 0.65 * sc
          ..color = const Color(0x883A1E12),
      );
    }

    // Diagonal structural timber bracing beneath the floor deck
    final braceP = Paint()
      ..strokeWidth = 2.1 * sc
      ..color = const Color(0xFF2B1816);
    c.drawLine(Offset(cabinL + 5 * sc, floorY + 4 * sc), Offset(w * 0.22, groundY - 10 * sc), braceP);
    c.drawLine(Offset(w * 0.22, floorY + 4 * sc), Offset(cabinL + 5 * sc, groundY - 10 * sc), braceP);
    c.drawLine(Offset(w * 0.31, floorY + 4 * sc), Offset(cabinR, groundY - 12 * sc), braceP);

    // Front hardwood stilts (cột gỗ lim) + mossy stone footings + firelit mahogany edge
    const stiltFracs = [0.128, 0.215, 0.302, 0.378, 0.444];
    for (final f in stiltFracs) {
      final sx = w * f;
      // Stone footing
      c.drawOval(
        Rect.fromCenter(center: Offset(sx, groundY + 1.5 * sc), width: 10 * sc, height: 4.5 * sc),
        Paint()..color = const Color(0xFF332E40),
      );
      // Timber stilt column
      c.drawRect(
        Rect.fromLTRB(sx - 2.6 * sc, floorY, sx + 2.6 * sc, groundY + 1 * sc),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(sx - 2.6 * sc, 0),
            Offset(sx + 2.6 * sc, 0),
            const [Color(0xFF221315), Color(0xFF42231B), Color(0xFF8C4C2E)],
            const [0.0, 0.62, 1.0],
          ),
      );
    }

    // Heavy horizontal floor beam (dầm sàn gỗ) + projecting timber floor joists
    c.drawRect(
      Rect.fromLTRB(cabinL - 6 * sc, floorY - 1 * sc, verandaR + 5 * sc, floorY + 5.5 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cabinL, floorY),
          Offset(verandaR, floorY),
          const [Color(0xFF2A1616), Color(0xFF4D291E), Color(0xFF7D4329)],
          const [0.0, 0.55, 1.0],
        ),
    );
    // Joist ends protruding under the deck
    for (var j = 0; j < 9; j++) {
      final jx = lerp(cabinL, verandaR, j / 8.0);
      c.drawRect(
        Rect.fromCenter(center: Offset(jx, floorY + 4.8 * sc), width: 3.0 * sc, height: 3.0 * sc),
        Paint()..color = const Color(0xFF6B3A26),
      );
    }

    // C. Cabin Woven Bamboo Walls (Vách Phên Tre)
    final wallRect = Rect.fromLTRB(cabinL, wallTopY, cabinR, floorY);
    c.drawRect(
      wallRect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cabinL, wallTopY),
          Offset(cabinR, floorY),
          const [Color(0xFF332022), Color(0xFF4F3025), Color(0xFF663B28)],
          const [0.0, 0.60, 1.0],
        ),
    );
    // Subtle woven bamboo wall striations & vertical hardwood corner/wall posts
    final weaveP = Paint()
      ..strokeWidth = 0.65 * sc
      ..color = const Color(0x451D1014);
    for (var y = wallTopY + 3 * sc; y < floorY; y += 3.4 * sc) {
      c.drawLine(Offset(cabinL, y), Offset(cabinR, y), weaveP);
    }
    final vPostP = Paint()
      ..strokeWidth = 2.6 * sc
      ..color = const Color(0xFF281617);
    for (final f in const [0.124, 0.238, 0.340, 0.376]) {
      c.drawLine(Offset(w * f, wallTopY), Offset(w * f, floorY), vPostP);
    }

    // D. Glowing Warm-Amber Lattice Windows & Welcoming Open Veranda Doorway
    void drawLatticeWindow(Offset center, double ww, double wh, {bool isDoor = false}) {
      final rect = Rect.fromCenter(center: center, width: ww, height: wh);
      // Warm hearth light spill around window onto bamboo walls
      c.drawCircle(
        center,
        ww * 1.45,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(center, ww * 1.45, const [
            Color(0x72FFBC54),
            Color(0x30FF7D28),
            Color(0x00FF7D28),
          ], const [0.0, 0.45, 1.0]),
      );
      // Honey-gold glowing window interior
      c.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(
            center.translate(0, wh * 0.12),
            ww * 0.95,
            const [
              Color(0xFFFFF8D6),
              Color(0xFFFFCF66),
              Color(0xFFE87E28),
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
      // Carved wooden lattice mullions (chấn song gỗ)
      final frameP = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * sc
        ..color = const Color(0xFF331B16);
      final barP = Paint()
        ..strokeWidth = 0.95 * sc
        ..color = const Color(0xFF47241A);
      c.drawRect(rect, frameP);
      if (isDoor) {
        c.drawLine(Offset(center.dx, rect.top), Offset(center.dx, rect.bottom), barP);
        c.drawLine(Offset(rect.left, rect.top + wh * 0.35), Offset(rect.right, rect.top + wh * 0.35), barP);
      } else {
        for (var i = 1; i <= 2; i++) {
          final bx = rect.left + ww * (i / 3.0);
          c.drawLine(Offset(bx, rect.top), Offset(bx, rect.bottom), barP);
        }
        c.drawLine(Offset(rect.left, center.dy), Offset(rect.right, center.dy), barP);
      }
      // Wooden window sill
      c.drawRect(
        Rect.fromLTRB(rect.left - 2.2 * sc, rect.bottom, rect.right + 2.2 * sc, rect.bottom + 2.2 * sc),
        Paint()..color = const Color(0xFF5A3122),
      );
    }

    drawLatticeWindow(L.windowCenters[0], 20 * sc, 16 * sc);
    drawLatticeWindow(L.windowCenters[1], 20 * sc, 16 * sc);
    drawLatticeWindow(L.windowCenters[2], 14 * sc, 25 * sc, isDoor: true);

    // E. Open Veranda Balcony (Hiên Nhà Sàn), Carved Railing & Woven Thổ Cẩm Tapestry
    final railTopY = floorY - 15 * sc;
    // Veranda corner roof post
    c.drawLine(
      Offset(verandaR - 1 * sc, wallTopY - 2 * sc),
      Offset(verandaR - 1 * sc, floorY),
      Paint()
        ..strokeWidth = 3.0 * sc
        ..color = const Color(0xFF4F2B1F),
    );
    // Veranda top & mid rails
    final railP = Paint()
      ..strokeWidth = 1.9 * sc
      ..color = const Color(0xFF7B442A);
    c.drawLine(Offset(cabinR, railTopY), Offset(verandaR + 2 * sc, railTopY), railP);
    c.drawLine(Offset(cabinR, railTopY + 7 * sc), Offset(verandaR + 2 * sc, railTopY + 7 * sc), railP);
    // Carved vertical wooden balusters
    for (var b = 0; b <= 5; b++) {
      final bx = lerp(cabinR + 2 * sc, verandaR, b / 5.0);
      c.drawLine(
        Offset(bx, railTopY),
        Offset(bx, floorY),
        Paint()
          ..strokeWidth = 1.3 * sc
          ..color = const Color(0xFF5A3122),
      );
    }

    // Colorful highland woven brocade tapestry (khăn thổ cẩm) draped over the veranda rail!
    final clothRect = Rect.fromLTRB(cabinR + 4 * sc, railTopY - 0.5 * sc, verandaR - 9 * sc, floorY + 2 * sc);
    c.drawRect(clothRect, Paint()..color = const Color(0xFFB5222C));
    // Woven gold & turquoise horizontal brocade stripes + tiny diamond motifs
    c.drawRect(
      Rect.fromLTRB(clothRect.left, clothRect.top + 3.5 * sc, clothRect.right, clothRect.top + 6.0 * sc),
      Paint()..color = const Color(0xFFFFCE54),
    );
    c.drawRect(
      Rect.fromLTRB(clothRect.left, clothRect.bottom - 5.2 * sc, clothRect.right, clothRect.bottom - 2.8 * sc),
      Paint()..color = const Color(0xFF28B8B0),
    );
    for (var d = 0; d < 4; d++) {
      final dx = lerp(clothRect.left + 2.5 * sc, clothRect.right - 2.5 * sc, d / 3.0);
      final dy = clothRect.center.dy;
      final dia = Path()
        ..moveTo(dx, dy - 2.0 * sc)
        ..lineTo(dx + 2.0 * sc, dy)
        ..lineTo(dx, dy + 2.0 * sc)
        ..lineTo(dx - 2.0 * sc, dy)
        ..close();
      c.drawPath(dia, Paint()..color = const Color(0xFFFFE598));
    }

    // F. Bamboo/Timber Staircase (Cầu Thang Nhà Sàn) with 7 rungs & handrail
    final stTopL = Offset(verandaR - 7 * sc, floorY);
    final stTopR = Offset(verandaR + 3 * sc, floorY);
    final stBotL = Offset(verandaR + 13 * sc, groundY + 3 * sc);
    final stBotR = Offset(verandaR + 24 * sc, groundY + 3 * sc);
    final stairP = Paint()
      ..strokeWidth = 2.6 * sc
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF5D3422);
    c.drawLine(stTopL, stBotL, stairP);
    c.drawLine(stTopR, stBotR, stairP);
    // Stair handrail catching warm firelight
    c.drawLine(
      stTopR.translate(0, -13 * sc),
      stBotR.translate(0, -13 * sc),
      Paint()
        ..strokeWidth = 1.6 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF9C5E36),
    );
    c.drawLine(stBotR, stBotR.translate(0, -13 * sc), stairP..strokeWidth = 1.8 * sc);
    // 7 distinct wooden steps catching golden firelight
    for (var s = 1; s <= 7; s++) {
      final f = s / 8.0;
      final pL = Offset.lerp(stTopL, stBotL, f)!;
      final pR = Offset.lerp(stTopR, stBotR, f)!;
      c.drawLine(
        pL,
        pR,
        Paint()
          ..strokeWidth = 2.2 * sc
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF8C5230),
      );
      c.drawLine(
        pL.translate(0, -0.7 * sc),
        pR.translate(0, -0.7 * sc),
        Paint()
          ..strokeWidth = 0.7 * sc
          ..color = const Color(0xAAFFBE6B),
      );
    }

    // G. Sweeping Iconic Curved Thatched Roof (Mái Nhà Sàn) & Crossed Khau Cút Finials
    final roofL = w * 0.068;
    final roofR = w * 0.486;
    final ridgeL = w * 0.162;
    final ridgeR = w * 0.392;
    final ridgeY = h * 0.376;
    final eaveY = h * 0.456;

    // Warm dark under-eave shadow & firelight underside glow
    final eaveUnder = Path()
      ..moveTo(roofL + 4 * sc, eaveY - 1 * sc)
      ..quadraticBezierTo((roofL + roofR) * 0.5, eaveY + 6 * sc, roofR - 4 * sc, eaveY - 1 * sc)
      ..lineTo(roofR - 14 * sc, eaveY - 9 * sc)
      ..lineTo(roofL + 14 * sc, eaveY - 9 * sc)
      ..close();
    c.drawPath(
      eaveUnder,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(roofL, eaveY),
          Offset(roofR, eaveY),
          const [Color(0xFF1D1014), Color(0xFF422119), Color(0xFF7D3B20)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Sweeping Thai/Tây Bắc flared gable roof silhouette
    final roofPath = Path()
      ..moveTo(roofL, eaveY)
      ..cubicTo(
        roofL + 18 * sc,
        eaveY - 22 * sc,
        ridgeL - 16 * sc,
        ridgeY + 12 * sc,
        ridgeL,
        ridgeY,
      )
      ..quadraticBezierTo((ridgeL + ridgeR) * 0.5, ridgeY + 3.5 * sc, ridgeR, ridgeY)
      ..cubicTo(
        ridgeR + 16 * sc,
        ridgeY + 12 * sc,
        roofR - 18 * sc,
        eaveY - 22 * sc,
        roofR,
        eaveY,
      )
      ..quadraticBezierTo((roofL + roofR) * 0.5, eaveY - 7.5 * sc, roofL, eaveY)
      ..close();

    c.drawPath(
      roofPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.28, ridgeY),
          Offset(w * 0.36, eaveY),
          const [
            Color(0xFF3E3050),
            Color(0xFF312136),
            Color(0xFF422424),
            Color(0xFF5C2D22),
          ],
          const [0.0, 0.35, 0.72, 1.0],
        ),
    );

    // Layered thatched palm / wooden shingle texture lines clipped inside the roof
    c.save();
    c.clipPath(roofPath);
    for (var tier = 1; tier <= 6; tier++) {
      final ty = lerp(ridgeY + 4 * sc, eaveY - 3 * sc, tier / 6.5);
      c.drawLine(
        Offset(roofL, ty),
        Offset(roofR, ty),
        Paint()
          ..strokeWidth = 1.0 * sc
          ..color = withA(const Color(0xFF180D16), 0.55),
      );
      c.drawLine(
        Offset(roofL, ty + 1.1 * sc),
        Offset(roofR, ty + 1.1 * sc),
        Paint()
          ..strokeWidth = 0.7 * sc
          ..color = withA(tier < 3 ? const Color(0xFF9EA6D8) : const Color(0xFFD9874E), 0.25),
      );
    }
    // Fine vertical thatch reed striations
    final reedP = Paint()
      ..strokeWidth = 0.65 * sc
      ..color = const Color(0x28100812);
    for (var x = roofL + 6 * sc; x < roofR; x += 6.5 * sc) {
      c.drawLine(Offset(x, ridgeY), Offset(x + (x - w * 0.275) * 0.16, eaveY), reedP);
    }
    c.restore();

    // Moonlit top roof ridge cap (nóc mái) + warm firelit lower eave edge
    c.drawPath(
      Path()
        ..moveTo(ridgeL - 2 * sc, ridgeY + 0.5 * sc)
        ..quadraticBezierTo((ridgeL + ridgeR) * 0.5, ridgeY + 3.8 * sc, ridgeR + 2 * sc, ridgeY + 0.5 * sc),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF5D4B72),
    );
    c.drawPath(
      Path()
        ..moveTo(ridgeL, ridgeY)
        ..quadraticBezierTo((ridgeL + ridgeR) * 0.5, ridgeY + 3.2 * sc, ridgeR, ridgeY),
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1 * sc
        ..color = const Color(0x78E6ECFF),
    );
    // Warm firelight edge kissing the overhanging roof eave
    c.drawPath(
      Path()
        ..moveTo(roofL, eaveY)
        ..quadraticBezierTo((roofL + roofR) * 0.5, eaveY - 7.5 * sc, roofR, eaveY),
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * sc
        ..shader = ui.Gradient.linear(
          Offset(roofL, eaveY),
          Offset(roofR, eaveY),
          const [Color(0x22FF9238), Color(0x68FFB454), Color(0xA8FFCE73)],
          const [0.0, 0.52, 1.0],
        ),
    );

    // Ornate Crossed Khau Cút Gable Finials (icon of Tây Bắc Thái Nhà Sàn!)
    void drawKhauCut(Offset anchor, double flip) {
      final timber = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6 * sc
        ..color = const Color(0xFF473348);
      final rim = Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.0 * sc
        ..color = const Color(0x90FFECC4);

      final horn1 = Path()
        ..moveTo(anchor.dx - 5 * sc * flip, anchor.dy + 6 * sc)
        ..quadraticBezierTo(anchor.dx + 1 * sc * flip, anchor.dy - 6 * sc, anchor.dx + 10 * sc * flip, anchor.dy - 15 * sc);
      final horn2 = Path()
        ..moveTo(anchor.dx + 6 * sc * flip, anchor.dy + 6 * sc)
        ..quadraticBezierTo(anchor.dx - 1 * sc * flip, anchor.dy - 6 * sc, anchor.dx - 9 * sc * flip, anchor.dy - 14 * sc);
      c.drawPath(horn1, timber);
      c.drawPath(horn2, timber);
      c.drawPath(horn1, rim);
      c.drawPath(horn2, rim);
      // Decorative carved lotus finial bud at center of the X
      c.drawCircle(anchor.translate(0, -3 * sc), 2.2 * sc, Paint()..color = const Color(0xFFD6A868));
    }

    drawKhauCut(Offset(ridgeL, ridgeY), 1.0);
    drawKhauCut(Offset(ridgeR, ridgeY), -1.0);

    // H. Hanging Harvest Details under the Eaves: Golden Dried Corn & Scarlet Chili Strings
    void drawCornCluster(Offset top) {
      for (var k = -1; k <= 1; k++) {
        final cx = top.dx + k * 2.5 * sc;
        final cy = top.dy + 5.0 * sc + k.abs() * 1.2 * sc;
        c.drawOval(
          Rect.fromCenter(center: Offset(cx, cy), width: 3.1 * sc, height: 7.4 * sc),
          Paint()..color = k == 0 ? const Color(0xFFFFCA42) : const Color(0xFFE09E28),
        );
      }
    }

    void drawChiliString(Offset top) {
      for (var k = 0; k < 4; k++) {
        final cx = top.dx + (k.isEven ? -1.4 : 1.4) * sc;
        final cy = top.dy + (2.5 + k * 2.6) * sc;
        c.drawOval(
          Rect.fromCenter(center: Offset(cx, cy), width: 2.0 * sc, height: 4.0 * sc),
          Paint()..color = const Color(0xFFE53024),
        );
      }
    }

    drawCornCluster(Offset(w * 0.228, eaveY - 3 * sc));
    drawChiliString(Offset(w * 0.246, eaveY - 3 * sc));
    drawCornCluster(Offset(w * 0.342, eaveY - 3 * sc));
    drawChiliString(Offset(w * 0.398, eaveY - 2 * sc));
  }

  // ─────────────── 8. FESTIVAL COURTYARD & STONE HEARTH RING ───────────────

  static void _paintFestivalCourtyard(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;
    final ctr = L.danceCenter;

    // Warm hillside earthen clearing smoothly blending into foreground night meadow
    final yardPath = Path()
      ..moveTo(-2, h * 0.595)
      ..quadraticBezierTo(w * 0.32, h * 0.578, w * 0.55, h * 0.602)
      ..quadraticBezierTo(w * 0.78, h * 0.618, w + 2, h * 0.592)
      ..lineTo(w + 2, h)
      ..lineTo(-2, h)
      ..close();
    c.drawPath(
      yardPath,
      Paint()
        ..shader = ui.Gradient.radial(
          L.fireCenter,
          w * 0.68,
          const [
            Color(0xFF3E2228),
            Color(0xFF28162A),
            Color(0xFF150C20),
            Color(0xFF0A0614),
          ],
          const [0.0, 0.38, 0.72, 1.0],
        ),
    );

    // Subtle earthen dance arena ring & mossy stone firepit border around the hearth
    c.drawOval(
      Rect.fromCenter(center: ctr, width: L.danceRx * 2.18, height: L.danceRy * 2.26),
      Paint()
        ..shader = ui.Gradient.radial(
          ctr,
          L.danceRx * 1.15,
          const [
            Color(0x526A3628),
            Color(0x2A3C1E26),
            Color(0x001A0F24),
          ],
          const [0.0, 0.65, 1.0],
        ),
    );

    // Ring of 12 sculpted hearth river-stones around the campfire base
    const stones = 12;
    for (var i = 0; i < stones; i++) {
      final a = i * math.pi * 2 / stones;
      final sx = L.fireCenter.dx + math.cos(a) * 32.0 * sc;
      final sy = L.fireCenter.dy + 5.5 * sc + math.sin(a) * 8.2 * sc;
      final sw = (7.0 + 3.0 * hash(i + 301)) * sc;
      final sh = (4.2 + 1.6 * hash(i + 311)) * sc;
      c.drawOval(
        Rect.fromCenter(center: Offset(sx, sy), width: sw, height: sh),
        Paint()..color = const Color(0xFF2B1C24),
      );
      // Warm inner firelit rim on the side facing the flames
      c.drawOval(
        Rect.fromCenter(
          center: Offset(sx - math.cos(a) * 1.2 * sc, sy - math.sin(a) * 0.7 * sc),
          width: sw * 0.65,
          height: sh * 0.55,
        ),
        Paint()..color = const Color(0x709A4A28),
      );
    }
  }

  // ─────────────── 9. WOODEN GONG RACK (GIÁ TREO CỒNG CHIÊNG) ───────────────

  static void _paintGongRack(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;
    final leftX = w * 0.715;
    final rightX = w * 0.892;
    final topY = h * 0.510;
    final botY = h * 0.606;

    // Ground shadow
    c.drawOval(
      Rect.fromCenter(center: Offset((leftX + rightX) * 0.5, botY + 2 * sc), width: (rightX - leftX) * 1.15, height: 10 * sc),
      Paint()..color = const Color(0x900A0512),
    );

    // Rustic carved highland timber posts with notched ceremonial tops
    final postP = Paint()
      ..strokeWidth = 3.8 * sc
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF47281D);
    final postLit = Paint()
      ..strokeWidth = 1.2 * sc
      ..color = const Color(0x88B86B38);
    for (final px in [leftX, rightX]) {
      c.drawLine(Offset(px, topY - 11 * sc), Offset(px, botY), postP);
      c.drawLine(Offset(px - 1.2 * sc, topY - 9 * sc), Offset(px - 1.2 * sc, botY), postLit);
      // Carved diamond crest at top of post
      final crest = Path()
        ..moveTo(px, topY - 17 * sc)
        ..lineTo(px + 3.5 * sc, topY - 12 * sc)
        ..lineTo(px, topY - 8 * sc)
        ..lineTo(px - 3.5 * sc, topY - 12 * sc)
        ..close();
      c.drawPath(crest, Paint()..color = const Color(0xFF7D482A));
    }

    // Horizontal heavy bamboo crossbar + scarlet rattan lashings
    c.drawLine(
      Offset(leftX - 8 * sc, topY),
      Offset(rightX + 8 * sc, topY + 2 * sc),
      Paint()
        ..strokeWidth = 3.6 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF694028),
    );
    for (final px in [leftX, rightX]) {
      c.drawRect(
        Rect.fromCenter(center: Offset(px, topY + 1 * sc), width: 6.5 * sc, height: 4.5 * sc),
        Paint()..color = const Color(0xFFB82B24),
      );
    }

    // 3 Gleaming Hammered Bronze Gongs (Cồng Chiêng) in descending scale
    final radii = [12.0 * sc, 10.2 * sc, 8.6 * sc];
    for (var i = 0; i < L.gongCenters.length; i++) {
      final ctr = L.gongCenters[i];
      final r = radii[i];
      final beamY = lerp(topY, topY + 2 * sc, (ctr.dx - leftX) / (rightX - leftX));
      // Scarlet suspension cords
      final cordP = Paint()
        ..strokeWidth = 1.15 * sc
        ..color = const Color(0xFFD6382E);
      c.drawLine(Offset(ctr.dx - r * 0.42, beamY), Offset(ctr.dx - r * 0.36, ctr.dy - r * 0.85), cordP);
      c.drawLine(Offset(ctr.dx + r * 0.42, beamY), Offset(ctr.dx + r * 0.36, ctr.dy - r * 0.85), cordP);

      // Subtle bronze firelight glow behind gong
      c.drawCircle(
        ctr,
        r * 1.45,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(ctr, r * 1.45, const [
            Color(0x36FFC45E),
            Color(0x00FFC45E),
          ]),
      );
      // Hammered bronze disc with directional firelight highlight on left (facing fire!)
      c.drawCircle(
        ctr,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            ctr.translate(-r * 0.28, -r * 0.16),
            r * 1.35,
            const [
              Color(0xFFFFEBA0),
              Color(0xFFD69034),
              Color(0xFF8C4E1C),
              Color(0xFF47240E),
            ],
            const [0.0, 0.38, 0.78, 1.0],
          ),
      );
      // Engraved concentric gong rings
      c.drawCircle(
        ctr,
        r * 0.72,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7 * sc
          ..color = const Color(0x88FFE69E),
      );
      c.drawCircle(
        ctr,
        r * 0.94,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9 * sc
          ..color = const Color(0x703A1B0A),
      );
      // Iconic raised central boss (núm chiêng) gleaming brightly
      c.drawCircle(
        ctr,
        r * 0.30,
        Paint()
          ..shader = ui.Gradient.radial(
            ctr.translate(-r * 0.08, -r * 0.08),
            r * 0.34,
            const [Color(0xFFFFFFE6), Color(0xFFFFCE66), Color(0xFF9C541C)],
            const [0.0, 0.48, 1.0],
          ),
      );
    }
  }

  // ─────────────── 10. CHUM RƯỢU CẦN (RICE-WINE JARS & BAMBOO STRAWS) ───────────────

  static void _paintChumRuouCan(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;

    void drawJar(Offset base, double jw, double jh, List<double> strawDir) {
      // Ground shadow
      c.drawOval(
        Rect.fromCenter(center: base.translate(0, 1.5 * sc), width: jw * 1.35, height: jw * 0.42),
        Paint()..color = const Color(0x90090410),
      );
      // Glazed highland earthenware jar silhouette (chum gốm)
      final jar = Path()
        ..moveTo(base.dx - jw * 0.34, base.dy)
        ..cubicTo(
          base.dx - jw * 0.62,
          base.dy - jh * 0.35,
          base.dx - jw * 0.56,
          base.dy - jh * 0.76,
          base.dx - jw * 0.24,
          base.dy - jh * 0.88,
        )
        ..lineTo(base.dx - jw * 0.30, base.dy - jh)
        ..lineTo(base.dx + jw * 0.30, base.dy - jh)
        ..lineTo(base.dx + jw * 0.24, base.dy - jh * 0.88)
        ..cubicTo(
          base.dx + jw * 0.56,
          base.dy - jh * 0.76,
          base.dx + jw * 0.62,
          base.dy - jh * 0.35,
          base.dx + jw * 0.34,
          base.dy,
        )
        ..close();

      c.drawPath(
        jar,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(base.dx - jw * 0.5, base.dy - jh * 0.5),
            Offset(base.dx + jw * 0.5, base.dy - jh * 0.5),
            const [Color(0xFF3A1B14), Color(0xFF783920), Color(0xFFB56232), Color(0xFF4D2418)],
            const [0.0, 0.35, 0.70, 1.0],
          ),
      );
      // Decorative incised shoulder collar band (hoa văn gốm Tây Nguyên)
      c.drawLine(
        Offset(base.dx - jw * 0.38, base.dy - jh * 0.68),
        Offset(base.dx + jw * 0.38, base.dy - jh * 0.68),
        Paint()
          ..strokeWidth = 1.2 * sc
          ..color = const Color(0xAAE8B468),
      );
      c.drawOval(
        Rect.fromCenter(center: Offset(base.dx, base.dy - jh), width: jw * 0.62, height: jw * 0.18),
        Paint()..color = const Color(0xFF28120E),
      );

      // Gracefully arching long curved bamboo drinking straws (cần hút rượu)
      final strawP = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFD9AE64);
      for (final dir in strawDir) {
        final mouth = Offset(base.dx, base.dy - jh * 0.96);
        final ctrl = Offset(mouth.dx + dir * jw * 0.65, mouth.dy - jh * 0.95);
        final tip = Offset(mouth.dx + dir * jw * 1.45, mouth.dy - jh * 0.62);
        c.drawPath(
          Path()
            ..moveTo(mouth.dx, mouth.dy)
            ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy),
          strawP,
        );
      }
    }

    // Left festival yard cluster (2 chum rượu cần on woven mat near Nhà Sàn stairs)
    c.drawOval(
      Rect.fromCenter(center: Offset(w * 0.175, h * 0.618), width: 42 * sc, height: 12 * sc),
      Paint()..color = const Color(0xFF3E2920),
    );
    drawJar(Offset(w * 0.155, h * 0.618), 16.5 * sc, 22.0 * sc, const [-0.95, 0.85]);
    drawJar(Offset(w * 0.198, h * 0.622), 13.5 * sc, 17.5 * sc, const [-0.75, 1.05]);

    // Right festival yard ceremonial jar right beside the Cồng Chiêng rack
    drawJar(Offset(w * 0.835, h * 0.624), 17.5 * sc, 23.0 * sc, const [-1.05, 0.85]);
  }

  // ─────────────── 11. FOREGROUND FRAMING GRASS & WILDFLOWERS ───────────────

  static void _paintForegroundFoliageFrame(Canvas c, HighlandLayout L) {
    final w = L.w, h = L.h, sc = L.sc;
    final bladeP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.3 * sc;

    for (var i = 0; i < 44; i++) {
      final gx = w * (0.04 + 0.92 * hash(i + 610));
      final gy = h * (0.785 + 0.065 * hash(i + 620));
      final gh = (11.0 + 14.0 * hash(i + 630)) * sc;
      final lean = (hash(i + 640) - 0.5) * 12.0 * sc;
      bladeP.color = Color.lerp(
        const Color(0xFF151226),
        const Color(0xFF422A38),
        hash(i + 650),
      )!;
      c.drawPath(
        Path()
          ..moveTo(gx, gy)
          ..quadraticBezierTo(gx + lean * 0.35, gy - gh * 0.55, gx + lean, gy - gh),
        bladeP,
      );
    }
  }
}
