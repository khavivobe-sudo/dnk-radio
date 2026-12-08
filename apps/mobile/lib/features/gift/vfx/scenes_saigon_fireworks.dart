import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/painting.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

/// Total duration (seconds) of the redesigned Saigon Countdown Fireworks gift.
/// Synchronized 1:1 with `assets/gifts/audio/gift_fireworks.wav` (`8500 ms`):
/// - `0.00 – 0.90 s`: Giant radiant `3` sky countdown
/// - `0.90 – 1.80 s`: Electric sapphire-gold `2` sky countdown
/// - `1.80 – 2.70 s`: Blazing ruby-gold `1` + barge rocket ignition
/// - `2.70 – 7.30 s`: Multi-wave grand Saigon fireworks (6 styles)
/// - `7.30 – 8.50 s`: Sparkling riverfront afterglow & floating lanterns
const double kSaigonFireworksSeconds = 8.5;

/// Pre-baked 1-blit static architectural backdrop for `SaigonFireworksScene`:
/// luminous bright festival twilight sky, sculpted horizon clouds, Landmark 81,
/// Bitexco Financial Tower (with cantilevered helipad), Cầu Ba Son (Thủ Thiêm 2)
/// cable-stayed bridge, surrounding Saigon skyline, Bến Bạch Đằng promenade, and
/// base Saigon River. Capped at `420×840` on mobile (`360×680` on Web) so every
/// live frame paints the entire detailed metropolis in a single GPU blit.
class _SaigonBackdropCache {
  _SaigonBackdropCache._();

  static ui.Image? _img;
  static int _w = 0;
  static int _h = 0;
  static bool _bakingWeb = false;

  static (int, int) _targetDims(Size size) {
    final maxW = kIsWeb ? 360.0 : 420.0;
    final maxH = kIsWeb ? 680.0 : 840.0;
    final aspect = size.width / math.max(1.0, size.height);
    int w;
    int h;
    if (maxW / maxH > aspect) {
      h = maxH.round();
      w = (h * aspect).round().clamp(140, maxW.round());
    } else {
      w = maxW.round();
      h = (w / math.max(0.25, aspect)).round().clamp(160, maxH.round());
    }
    return (w, h);
  }

  static ui.Image? peek(Size size) {
    if (size.isEmpty || !size.isFinite) return null;
    final dims = _targetDims(size);
    if (_img != null && _w == dims.$1 && _h == dims.$2) return _img;
    return null;
  }

  static void scheduleWebBake(Size size) {
    if (_bakingWeb || size.isEmpty || !size.isFinite) return;
    final dims = _targetDims(size);
    if (_img != null && _w == dims.$1 && _h == dims.$2) return;
    _bakingWeb = true;
    Timer(Duration.zero, () {
      try {
        _bakeSync(dims.$1, dims.$2);
      } finally {
        _bakingWeb = false;
      }
    });
  }

  static ui.Image? ensure(Size size) {
    if (size.isEmpty || !size.isFinite) return null;
    final dims = _targetDims(size);
    if (_img != null && _w == dims.$1 && _h == dims.$2) return _img;
    return _bakeSync(dims.$1, dims.$2);
  }

  static ui.Image? _bakeSync(int bw, int bh) {
    try {
      final rec = ui.PictureRecorder();
      final bounds = Rect.fromLTWH(0, 0, bw.toDouble(), bh.toDouble());
      final c = Canvas(rec, bounds);
      // Pre-bake soft elliptical outer edge feathering ONCE into the cached
      // architectural plate so release mobile & Web need ZERO steady-state
      // fullscreen `saveLayer` while blending seamlessly into the live room.
      c.saveLayer(bounds, Paint());
      _paintStaticSaigon(c, bw.toDouble(), bh.toDouble());
      c.save();
      c.translate(bw * 0.5, bh * 0.5);
      c.scale(bw * 0.5, bh * 0.5);
      c.drawRect(
        const Rect.fromLTRB(-1.2, -1.2, 1.2, 1.2),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.02,
            const [
              Color(0x00000000),
              Color(0x00000000),
              Color(0x55000000),
              Color(0xD8000000),
              Color(0xFF000000),
            ],
            const [0.0, 0.76, 0.88, 0.96, 1.0],
          ),
      );
      c.restore();
      c.restore();
      final pic = rec.endRecording();
      final img = pic.toImageSync(bw, bh);
      pic.dispose();
      _img?.dispose();
      _img = img;
      _w = bw;
      _h = bh;
      return _img;
    } catch (_) {
      return null;
    }
  }

  static void _paintStaticSaigon(Canvas c, double w, double h) {
    final sc = w / 390.0;
    final skyEnd = h * 0.665;
    final riverTop = h * 0.675;

    // 1. Bright Luminous Festival Twilight Sky ("trên bầu trời sáng")
    c.drawRect(
      Rect.fromLTWH(0, 0, w, skyEnd + 16 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, skyEnd),
          const [
            Color(0xFF15327A), // radiant sapphire zenith
            Color(0xFF2858B6), // bright cobalt sky
            Color(0xFF568BD6), // luminous cerulean mid-sky
            Color(0xFFAA95CF), // pastel twilight lilac
            Color(0xFFF0AD9A), // warm coral glow
            Color(0xFFFFDE9F), // golden-amber horizon
          ],
          const [0.0, 0.22, 0.48, 0.70, 0.86, 1.0],
        ),
    );

    // Radiant golden festival horizon dome behind downtown Saigon
    c.drawCircle(
      Offset(w * 0.50, skyEnd - 12 * sc),
      w * 0.62,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(w * 0.50, skyEnd - 12 * sc),
          w * 0.62,
          const [
            Color(0x66FFF0B8),
            Color(0x36FFC08A),
            Color(0x14FF94B4),
            Color(0x00FF94B4),
          ],
          const [0.0, 0.36, 0.68, 1.0],
        ),
    );

    // Sculpted backlit twilight cumulus clouds framing the upper/mid horizon
    void paintCloudBank(double baseY, List<(double, double, double)> peaks, List<Color> cols) {
      final path = Path()..moveTo(-10 * sc, baseY);
      var prevX = -10 * sc;
      var prevY = baseY;
      for (final pk in peaks) {
        final cx = pk.$1 * w;
        final cy = pk.$2 * h;
        final r = pk.$3 * sc;
        path.quadraticBezierTo(
          (prevX + cx) * 0.5,
          math.min(prevY, cy) - r * 0.55,
          cx,
          cy,
        );
        prevX = cx;
        prevY = cy;
      }
      path
        ..lineTo(w + 10 * sc, baseY)
        ..close();
      c.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(w * 0.5, baseY - 95 * sc),
            Offset(w * 0.5, baseY),
            cols,
            const [0.0, 0.55, 1.0],
          ),
      );
    }

    paintCloudBank(
      skyEnd + 4 * sc,
      const [
        (0.05, 0.50, 34),
        (0.18, 0.45, 42),
        (0.32, 0.51, 30),
        (0.49, 0.47, 36),
        (0.65, 0.52, 28),
        (0.82, 0.44, 44),
        (0.96, 0.49, 32),
      ],
      const [Color(0x88FFF4E4), Color(0x66F5BBD0), Color(0x337680C0)],
    );
    paintCloudBank(
      skyEnd + 6 * sc,
      const [
        (0.10, 0.56, 26),
        (0.26, 0.54, 30),
        (0.44, 0.58, 22),
        (0.58, 0.55, 28),
        (0.76, 0.54, 32),
        (0.92, 0.57, 24),
      ],
      const [Color(0x99FFF7D6), Color(0x66FFD2A2), Color(0x30C88CA8)],
    );

    // High-altitude sunlit wispy cloud streaks
    for (final wisp in const [
      (0.18, 0.19, 0.24, 0.022),
      (0.78, 0.16, 0.28, 0.024),
      (0.48, 0.26, 0.20, 0.018),
    ]) {
      c.save();
      c.translate(w * wisp.$1, h * wisp.$2);
      c.scale(w * wisp.$3, h * wisp.$4);
      c.drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            const [Color(0x55FFF2E0), Color(0x22FFD8DC), Color(0x00FFD8DC)],
            const [0.0, 0.55, 1.0],
          ),
      );
      c.restore();
    }

    // 2. Distant Saigon Riverbank Haze & Far Skyline Silhouette (Thủ Thiêm / District 4)
    final farP = Paint()..color = const Color(0xAA293664);
    const farTowers = [
      (0.01, 0.06, 0.10),
      (0.08, 0.055, 0.14),
      (0.145, 0.05, 0.12),
      (0.32, 0.05, 0.13),
      (0.38, 0.055, 0.16),
      (0.45, 0.045, 0.11),
      (0.55, 0.05, 0.13),
      (0.61, 0.05, 0.15),
      (0.84, 0.06, 0.14),
      (0.91, 0.07, 0.12),
    ];
    for (final ft in farTowers) {
      final bx = w * ft.$1;
      final bw2 = w * ft.$2;
      final bh2 = h * ft.$3;
      c.drawRect(Rect.fromLTWH(bx, skyEnd - bh2, bw2, bh2 + 8 * sc), farP);
    }

    // Helper: draw crisp modern Saigon skyscraper with faceted shading + lit window grid
    void drawSaigonTower({
      required double cx,
      required double tw,
      required double th,
      required int seed,
      bool steppedCrown = false,
      bool spire = false,
      Color tint = const Color(0xFF1F2B56),
    }) {
      final left = cx - tw * 0.5;
      final top = skyEnd - th;
      final rect = Rect.fromLTWH(left, top, tw, th + 6 * sc);

      c.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.centerLeft,
            rect.centerRight,
            [
              Color.lerp(tint, const Color(0xFF4C6BB0), 0.34)!,
              tint,
              Color.lerp(tint, const Color(0xFF0C1228), 0.45)!,
            ],
            const [0.0, 0.46, 1.0],
          ),
      );
      // Warm twilight edge rim on sunlit side
      c.drawLine(
        Offset(left + 0.6 * sc, top),
        Offset(left + 0.6 * sc, skyEnd),
        Paint()
          ..strokeWidth = 1.0 * sc
          ..color = const Color(0x66FFDAA8),
      );
      if (steppedCrown) {
        final crownW = tw * 0.66;
        final crownH = 9.0 * sc;
        c.drawRect(
          Rect.fromLTWH(cx - crownW * 0.5, top - crownH, crownW, crownH + 1),
          Paint()..color = Color.lerp(tint, const Color(0xFF3E5694), 0.35)!,
        );
        c.drawLine(
          Offset(cx - crownW * 0.5, top - crownH),
          Offset(cx + crownW * 0.5, top - crownH),
          Paint()
            ..strokeWidth = 1.6 * sc
            ..color = const Color(0xCCFFE49E),
        );
      }
      if (spire) {
        c.drawLine(
          Offset(cx, top - (steppedCrown ? 9 * sc : 0)),
          Offset(cx, top - 24 * sc),
          Paint()
            ..strokeWidth = 1.3 * sc
            ..color = const Color(0xFFDCEBFF),
        );
      }
      // Fine architectural window lights
      final cols = math.max(3, (tw / (4.4 * sc)).floor());
      final rows = math.max(6, (th / (5.2 * sc)).floor());
      final winP = Paint();
      final padX = tw * 0.14;
      final cellW = (tw - padX * 2) / cols;
      final cellH = (th - 8 * sc) / rows;
      for (var r = 0; r < rows; r++) {
        for (var col = 0; col < cols; col++) {
          final hVal = hash(seed + r * 37 + col * 13);
          if (hVal < 0.42) continue;
          winP.color = hVal > 0.84
              ? const Color(0xEEFFF2B8)
              : (hVal > 0.64 ? const Color(0xBBFFD68A) : const Color(0x88A8E4FF));
          c.drawRect(
            Rect.fromLTWH(
              left + padX + col * cellW + cellW * 0.14,
              top + 5 * sc + r * cellH + cellH * 0.22,
              math.max(1.2 * sc, cellW * 0.66),
              math.max(1.2 * sc, cellH * 0.48),
            ),
            winP,
          );
        }
      }
    }

    // 3. Supporting Iconic District 1 & Vinhomes Central Park High-Rises
    drawSaigonTower(cx: w * 0.06, tw: 34 * sc, th: 112 * sc, seed: 101, steppedCrown: true);
    drawSaigonTower(cx: w * 0.145, tw: 36 * sc, th: 146 * sc, seed: 202, steppedCrown: true, tint: const Color(0xFF233262)); // Vietcombank / Marina feel
    drawSaigonTower(cx: w * 0.365, tw: 32 * sc, th: 124 * sc, seed: 303, tint: const Color(0xFF1D2954)); // Saigon Centre / Sunwah
    drawSaigonTower(cx: w * 0.435, tw: 26 * sc, th: 96 * sc, seed: 404);
    drawSaigonTower(cx: w * 0.595, tw: 32 * sc, th: 118 * sc, seed: 505, tint: const Color(0xFF223060)); // Vinhomes West
    drawSaigonTower(cx: w * 0.855, tw: 34 * sc, th: 132 * sc, seed: 606, steppedCrown: true, tint: const Color(0xFF1D2A56)); // Vinhomes Park
    drawSaigonTower(cx: w * 0.94, tw: 34 * sc, th: 104 * sc, seed: 707);

    // 4. BITEXCO FINANCIAL TOWER (Left-center hero icon: lotus-bud curve + cantilevered helipad!)
    _paintBitexcoTower(c, w * 0.245, skyEnd, sc);

    // 5. LANDMARK 81 (Right-center iconic titan: 25-tube bundled staggered spire!)
    _paintLandmark81(c, w * 0.725, skyEnd, sc);

    // 6. CẦU BA SON (THỦ THIÊM 2 BRIDGE): Slanted cable-stayed pylon + glowing golden harp cables!
    _paintCauBaSonBridge(c, w, h, skyEnd, sc);

    // 7. Bến Bạch Đằng Waterfront Embankment, Palms & Promenade Globe Lamps
    c.drawRect(
      Rect.fromLTWH(0, skyEnd - 2 * sc, w, riverTop - skyEnd + 10 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, skyEnd - 2 * sc),
          Offset(0, riverTop + 8 * sc),
          const [Color(0xFF182242), Color(0xFF0E152E)],
        ),
    );
    // Warm golden waterfront balustrade strip
    c.drawLine(
      Offset(0, riverTop + 1 * sc),
      Offset(w, riverTop + 1 * sc),
      Paint()
        ..strokeWidth = 2.0 * sc
        ..color = const Color(0xCCFFCE7A),
    );
    // Waterfront silhouette palms along Bến Bạch Đằng
    final palmP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF0E1730);
    for (final pxNorm in const [0.05, 0.11, 0.31, 0.65, 0.89, 0.95]) {
      final px = w * pxNorm;
      final py = riverTop + 1 * sc;
      final lean = (pxNorm < 0.5 ? 5.0 : -5.0) * sc;
      c.drawPath(
        Path()
          ..moveTo(px, py)
          ..quadraticBezierTo(px + lean * 0.5, py - 14 * sc, px + lean, py - 24 * sc),
        palmP..strokeWidth = 2.2 * sc,
      );
      final crown = Offset(px + lean, py - 24 * sc);
      for (var f = 0; f < 5; f++) {
        final a = -math.pi * 0.92 + f * 0.46;
        c.drawPath(
          Path()
            ..moveTo(crown.dx, crown.dy)
            ..quadraticBezierTo(
              crown.dx + math.cos(a) * 7 * sc,
              crown.dy + math.sin(a) * 6 * sc - 3 * sc,
              crown.dx + math.cos(a) * 12 * sc,
              crown.dy + math.sin(a) * 5 * sc + 3 * sc,
            ),
          palmP..strokeWidth = 1.3 * sc,
        );
      }
    }
    // Warm promenade globe lamps along the riverwall
    for (var i = 0; i < 15; i++) {
      final lx = w * (0.04 + i * 0.066);
      final ly = riverTop - 4.5 * sc;
      c.drawLine(
        Offset(lx, riverTop + 1 * sc),
        Offset(lx, ly),
        Paint()
          ..strokeWidth = 1.0 * sc
          ..color = const Color(0xFF283458),
      );
      c.drawCircle(Offset(lx, ly), 2.1 * sc, Paint()..color = const Color(0xFFFFF4C8));
      c.drawCircle(
        Offset(lx, ly),
        6.5 * sc,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset(lx, ly),
            6.5 * sc,
            const [Color(0x99FFD882), Color(0x00FFD882)],
          ),
      );
    }

    // 8. Base Saigon River ("Sông Sài Gòn") Reflective Twilight Water
    c.drawRect(
      Rect.fromLTWH(0, riverTop + 2 * sc, w, h - riverTop),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, riverTop + 2 * sc),
          Offset(w * 0.5, h),
          const [
            Color(0xFF2B3568), // twilight reflection band near bank
            Color(0xFF1F2B5B),
            Color(0xFF152048),
            Color(0xFF0C1432),
            Color(0xFF070C1E),
          ],
          const [0.0, 0.22, 0.50, 0.78, 1.0],
        ),
    );
    // Warm golden horizon reflection sheen along upper river surface
    c.drawRect(
      Rect.fromLTWH(0, riverTop + 2 * sc, w, 34 * sc),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, riverTop + 2 * sc),
          Offset(w * 0.5, riverTop + 36 * sc),
          const [Color(0x40FFD69A), Color(0x18F0A8C0), Color(0x00F0A8C0)],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Subtle static architectural shimmer reflections of Bitexco, Cầu Ba Son & Landmark 81
    void paintWaterMirror(double cx, double spreadW, double depthH, Color col) {
      final p = Paint()..blendMode = BlendMode.plus;
      for (var k = 0; k < 14; k++) {
        final u = k / 13.0;
        final ry = riverTop + 6 * sc + u * depthH;
        final rw = spreadW * (1.0 - u * 0.52) * (0.72 + 0.45 * hash(k * 17 + cx.round()));
        p.color = withA(col, (1.0 - u * 0.75) * 0.30);
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, ry), width: rw, height: 2.2 * sc),
            Radius.circular(1.2 * sc),
          ),
          p,
        );
      }
    }

    paintWaterMirror(w * 0.245, 34 * sc, 92 * sc, const Color(0xFF9AD8FF));
    paintWaterMirror(w * 0.49, 44 * sc, 82 * sc, const Color(0xFFFFD88A));
    paintWaterMirror(w * 0.725, 38 * sc, 118 * sc, const Color(0xFFFFB2DC));
  }

  /// Iconic Bitexco Financial Tower: tapered curved lotus-bud skyscraper with
  /// diagonal glass ribs, illuminated crown, and signature cantilevered Helipad!
  static void _paintBitexcoTower(Canvas c, double cx, double baseY, double sc) {
    final th = 216.0 * sc;
    final topY = baseY - th;
    final baseW = 46.0 * sc;
    final topW = 24.0 * sc;

    final body = Path()
      ..moveTo(cx - baseW * 0.5, baseY + 4 * sc)
      ..cubicTo(
        cx - baseW * 0.52,
        baseY - th * 0.38,
        cx - topW * 0.66,
        baseY - th * 0.74,
        cx - topW * 0.48,
        topY + 10 * sc,
      )
      ..quadraticBezierTo(cx, topY - 4 * sc, cx + topW * 0.46, topY + 14 * sc)
      ..cubicTo(
        cx + topW * 0.68,
        baseY - th * 0.72,
        cx + baseW * 0.54,
        baseY - th * 0.36,
        cx + baseW * 0.5,
        baseY + 4 * sc,
      )
      ..close();

    c.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cx - baseW * 0.5, topY),
          Offset(cx + baseW * 0.5, baseY),
          const [
            Color(0xFF5D8AD4),
            Color(0xFF284382),
            Color(0xFF14224A),
          ],
          const [0.0, 0.48, 1.0],
        ),
    );

    // Architectural glass facade striations & glowing office bands clipped cleanly
    c.save();
    c.clipPath(body);
    final bandP = Paint();
    for (var i = 0; i < 34; i++) {
      final y = topY + 14 * sc + i * ((th - 18 * sc) / 34.0);
      final lit = hash(901 + i * 7);
      bandP.color = lit > 0.62
          ? const Color(0xBBFFE9A8)
          : (lit > 0.30 ? const Color(0x7096D8FF) : const Color(0x38203468));
      c.drawRect(Rect.fromLTWH(cx - baseW * 0.55, y, baseW * 1.1, 2.0 * sc), bandP);
    }
    // Signature vertical lotus rib highlights
    for (final rx in const [-0.26, 0.0, 0.24]) {
      c.drawLine(
        Offset(cx + baseW * rx * 0.65, topY + 4 * sc),
        Offset(cx + baseW * rx, baseY),
        Paint()
          ..strokeWidth = 1.0 * sc
          ..color = const Color(0x55D4ECFF),
      );
    }
    // Warm sunlit lotus crown rim
    c.drawRect(
      Rect.fromLTWH(cx - topW, topY - 4 * sc, topW * 2, 18 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cx, topY - 2 * sc),
          Offset(cx, topY + 14 * sc),
          const [Color(0xDDFFF0C4), Color(0x00FFF0C4)],
        ),
    );
    c.restore();

    // Subtle sunlit outer outline
    c.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1 * sc
        ..color = const Color(0x88BEE0FF),
    );

    // SIGNATURE CANTILEVERED HELIPAD DECK jutting right from the 52nd floor!
    final heliY = topY + th * 0.255;
    final heliStart = cx + topW * 0.48;
    final heliEnd = heliStart + 22.0 * sc;
    // Diagonal steel support struts beneath helipad
    final strutP = Paint()
      ..strokeWidth = 1.5 * sc
      ..color = const Color(0xFF9EC4F0);
    c.drawLine(Offset(heliStart - 2 * sc, heliY + 11 * sc), Offset(heliEnd - 3 * sc, heliY + 2 * sc), strutP);
    c.drawLine(Offset(heliStart - 2 * sc, heliY + 7 * sc), Offset(heliStart + 12 * sc, heliY + 2 * sc), strutP);
    // Helipad elliptical slab
    final deckRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(heliStart - 2 * sc, heliY - 2.6 * sc, 25 * sc, 5.2 * sc),
      Radius.circular(2.6 * sc),
    );
    c.drawRRect(
      deckRect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(heliStart, heliY - 3 * sc),
          Offset(heliEnd, heliY + 3 * sc),
          const [Color(0xFFE6F4FF), Color(0xFF7EA6D8)],
        ),
    );
    // Glowing golden-white helipad perimeter ring lights
    for (var k = 0; k < 5; k++) {
      final lx = lerp(heliStart + 2 * sc, heliEnd - 1 * sc, k / 4.0);
      c.drawCircle(Offset(lx, heliY - 2.4 * sc), 1.2 * sc, Paint()..color = const Color(0xFFFFF4B8));
    }
  }

  /// Iconic Landmark 81: unmistakable staggered 25-tube bundled bamboo-cluster
  /// skyscraper with setback terraces, glowing glass curtain wall & tall spire!
  static void _paintLandmark81(Canvas c, double cx, double baseY, double sc) {
    // Bundled vertical tubes: (dxNorm from cx, widthSc, heightSc, shadeFactor)
    const tubes = [
      (-24.0, 9.5, 134.0, 0.16),
      (-16.5, 10.0, 178.0, 0.28),
      (-9.0, 10.5, 224.0, 0.44),
      (-2.0, 11.5, 268.0, 0.62), // core central summit tube
      (6.5, 10.5, 240.0, 0.32),
      (14.0, 10.0, 196.0, 0.20),
      (21.5, 9.5, 148.0, 0.12),
    ];

    // Soft atmospheric twilight aura directly behind Landmark 81's crown
    c.drawCircle(
      Offset(cx, baseY - 245 * sc),
      72 * sc,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(cx, baseY - 245 * sc),
          72 * sc,
          const [Color(0x489EE2FF), Color(0x20FF9ED0), Color(0x00FF9ED0)],
          const [0.0, 0.52, 1.0],
        ),
    );

    final winP = Paint();
    for (var i = 0; i < tubes.length; i++) {
      final tb = tubes[i];
      final tx = cx + tb.$1 * sc;
      final tw = tb.$2 * sc;
      final th = tb.$3 * sc;
      final topY = baseY - th;
      final rect = Rect.fromLTWH(tx - tw * 0.5, topY, tw, th + 5 * sc);

      c.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.topLeft,
            rect.bottomRight,
            [
              Color.lerp(const Color(0xFF284588), const Color(0xFF7CB6F6), tb.$4)!,
              const Color(0xFF1D336B),
              const Color(0xFF0E1A3E),
            ],
            const [0.0, 0.48, 1.0],
          ),
      );
      // Glowing crown terrace cap on every setback step!
      c.drawLine(
        Offset(tx - tw * 0.5, topY + 0.6 * sc),
        Offset(tx + tw * 0.5, topY + 0.6 * sc),
        Paint()
          ..strokeWidth = 2.0 * sc
          ..color = const Color(0xEEFFF2C4),
      );
      // Fine illuminated curtain-wall horizontal glass floors
      final rows = (th / (4.8 * sc)).floor();
      for (var r = 1; r < rows; r++) {
        final y = topY + r * 4.8 * sc;
        final v = hash(1700 + i * 97 + r * 19);
        if (v < 0.34) continue;
        winP.color = v > 0.78
            ? const Color(0xDDFFF3C4)
            : (v > 0.54 ? const Color(0xAA96E2FF) : const Color(0x70FFBEE6));
        c.drawRect(
          Rect.fromLTWH(tx - tw * 0.34, y, tw * 0.68, 1.4 * sc),
          winP,
        );
      }
      // Crisp metallic vertical tube edge highlight
      c.drawLine(
        Offset(tx - tw * 0.5, topY),
        Offset(tx - tw * 0.5, baseY),
        Paint()
          ..strokeWidth = 0.85 * sc
          ..color = const Color(0x70C6E8FF),
      );
    }

    // Sleek tapered glass summit pinnacle + tall gleaming spire!
    final peakY = baseY - 268 * sc;
    final spireBase = Offset(cx - 2.0 * sc, peakY);
    final spireTip = Offset(cx - 2.0 * sc, peakY - 46 * sc);
    c.drawPath(
      Path()
        ..moveTo(spireBase.dx - 4.2 * sc, spireBase.dy)
        ..lineTo(spireBase.dx, spireBase.dy - 14 * sc)
        ..lineTo(spireBase.dx + 4.2 * sc, spireBase.dy)
        ..close(),
      Paint()..color = const Color(0xFFD6EEFF),
    );
    c.drawLine(
      Offset(spireBase.dx, spireBase.dy - 12 * sc),
      spireTip,
      Paint()
        ..strokeWidth = 1.9 * sc
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          spireBase,
          spireTip,
          const [Color(0xFFFFFFFF), Color(0xFFFFE59A)],
        ),
    );
    // Warm spire crown beacon glow
    c.drawCircle(spireTip, 2.2 * sc, Paint()..color = const Color(0xFFFF5C7A));
  }

  /// Iconic Cầu Ba Son (Thủ Thiêm 2): dramatic slanted ivory-gold cable-stayed
  /// pylon spanning the Saigon River with twin harp fans of glowing golden cables!
  static void _paintCauBaSonBridge(
      Canvas c, double w, double h, double skyEnd, double sc) {
    final deckY = skyEnd + 5.0 * sc;
    final pylonBaseX = w * 0.525;
    final pylonTop = Offset(w * 0.455, skyEnd - 122.0 * sc);

    // Glowing golden harp stay-cables fanning left (long span) and right (back span)
    final cableP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05 * sc
      ..color = const Color(0xB8FFE296);
    final cableGlow = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * sc
      ..color = const Color(0x2EFFC862);

    // 10 main river-span cables (left)
    for (var i = 0; i < 10; i++) {
      final u = i / 9.0;
      final anchorTop = Offset(
        lerp(pylonTop.dx + 2 * sc, lerp(pylonTop.dx, pylonBaseX, 0.34), u),
        lerp(pylonTop.dy + 6 * sc, lerp(pylonTop.dy, deckY, 0.34), u),
      );
      final anchorDeck = Offset(lerp(w * 0.05, pylonBaseX - 30 * sc, u), deckY - 1 * sc);
      c.drawLine(anchorTop, anchorDeck, cableGlow);
      c.drawLine(anchorTop, anchorDeck, cableP);
    }
    // 7 anchor back-span cables (right)
    for (var i = 0; i < 7; i++) {
      final u = i / 6.0;
      final anchorTop = Offset(
        lerp(pylonTop.dx + 4 * sc, lerp(pylonTop.dx, pylonBaseX, 0.32), u),
        lerp(pylonTop.dy + 8 * sc, lerp(pylonTop.dy, deckY, 0.32), u),
      );
      final anchorDeck = Offset(lerp(w * 0.86, pylonBaseX + 24 * sc, u), deckY - 1 * sc);
      c.drawLine(anchorTop, anchorDeck, cableGlow);
      c.drawLine(anchorTop, anchorDeck, cableP);
    }

    // Iconic slanted curved white-champagne twin-legged pylon tower!
    final pylonPath = Path()
      ..moveTo(pylonBaseX - 14 * sc, deckY + 12 * sc)
      ..quadraticBezierTo(
        pylonBaseX - 18 * sc,
        deckY - 52 * sc,
        pylonTop.dx - 2.6 * sc,
        pylonTop.dy,
      )
      ..lineTo(pylonTop.dx + 4.2 * sc, pylonTop.dy + 1.5 * sc)
      ..quadraticBezierTo(
        pylonBaseX + 4 * sc,
        deckY - 52 * sc,
        pylonBaseX + 12 * sc,
        deckY + 12 * sc,
      )
      ..close();
    c.drawPath(
      pylonPath,
      Paint()
        ..shader = ui.Gradient.linear(
          pylonTop,
          Offset(pylonBaseX, deckY + 12 * sc),
          const [Color(0xFFFFFAF0), Color(0xFFFFDFAA), Color(0xFF8C9EC4)],
          const [0.0, 0.48, 1.0],
        ),
    );
    // Sculpted arched opening inside the lower legs of the pylon
    c.drawPath(
      Path()
        ..moveTo(pylonBaseX - 5.5 * sc, deckY + 12 * sc)
        ..quadraticBezierTo(pylonBaseX - 4 * sc, deckY - 26 * sc, pylonBaseX + 0.5 * sc, deckY - 32 * sc)
        ..quadraticBezierTo(pylonBaseX + 4 * sc, deckY - 26 * sc, pylonBaseX + 5.5 * sc, deckY + 12 * sc)
        ..close(),
      Paint()..color = const Color(0xFF1A254E),
    );

    // Elevated graceful arched bridge deck + piers across river
    final deckPath = Path()
      ..moveTo(0, deckY + 3 * sc)
      ..quadraticBezierTo(w * 0.48, deckY - 5 * sc, w, deckY + 4 * sc);
    c.drawPath(
      deckPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6 * sc
        ..color = const Color(0xFF1B274C),
    );
    c.drawPath(
      deckPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * sc
        ..color = const Color(0xEEFFE49A),
    );
  }
}

enum _BurstStyle {
  chrysanthemum,
  doublePeony,
  weepingWillow,
  saturnPalm,
  heart,
  crownBrocade,
}

class _ShellSpec {
  const _ShellSpec({
    required this.burstSec,
    required this.launchDur,
    required this.bargeX,
    required this.x,
    required this.y,
    required this.radius,
    required this.primary,
    required this.secondary,
    required this.style,
    required this.seed,
  });

  final double burstSec;
  final double launchDur;
  final double bargeX;
  final double x;
  final double y;
  final double radius;
  final Color primary;
  final Color secondary;
  final _BurstStyle style;
  final int seed;
}

/// Flagship 8.5s Redesigned Saigon Countdown Fireworks Gift (`gift_fireworks`, `10 xu`).
///
/// Features:
/// - Luminous bright twilight sky over hyper-detailed iconic Saigon landmarks
///   (Landmark 81, Bitexco + cantilevered helipad, Cầu Ba Son cable-stayed bridge,
///   Bến Bạch Đằng waterfront, animated Saigon River reflections & dinner-cruise boat).
/// - Synchronized giant 3D golden/sapphire/ruby `3 · 2 · 1` countdown (`0.0–2.7s`).
/// - 14 multi-wave barge-launched fireworks across 6 high-detail styles (`2.7–7.3s`),
///   including Golden Chrysanthemum, Ruby/Cyan Double Peony, Cascading Gold Weeping
///   Willow, Saturn/Palm Burst, Centerpiece Celebration Heart, and Grand Finale Barrage
///   with live sky flashes & dynamic Saigon River color reflections!
/// - Sparkling afterglow & rising festival sky lanterns (`7.3–8.5s`).
class SaigonFireworksScene extends VfxScene {
  static const _gold = Color(0xFFFFC42A);
  static const _champagne = Color(0xFFFFEFA8);
  static const _ruby = Color(0xFFFF2B6D);
  static const _cyan = Color(0xFF18E2FF);
  static const _emerald = Color(0xFF1CF08A);
  static const _violet = Color(0xFFB858FF);
  static const _amber = Color(0xFFFF9624);
  static const _coral = Color(0xFFFF5C4D);
  static const _ivory = Color(0xFFFFFDF6);

  /// 14 choreographed shells timed tightly to `gift_fireworks.wav` (`2.70–7.30s`).
  static const List<_ShellSpec> _shells = [
    // Opening grand 3-barge synchronized salvo igniting during "1" (`2.16–2.70s`)!
    _ShellSpec(
      burstSec: 2.74,
      launchDur: 0.62,
      bargeX: 0.50,
      x: 0.50,
      y: 0.24,
      radius: 118,
      primary: _gold,
      secondary: _ruby,
      style: _BurstStyle.chrysanthemum,
      seed: 101,
    ),
    _ShellSpec(
      burstSec: 2.86,
      launchDur: 0.60,
      bargeX: 0.34,
      x: 0.24,
      y: 0.29,
      radius: 94,
      primary: _ruby,
      secondary: _cyan,
      style: _BurstStyle.doublePeony,
      seed: 202,
    ),
    _ShellSpec(
      burstSec: 2.98,
      launchDur: 0.60,
      bargeX: 0.66,
      x: 0.78,
      y: 0.26,
      radius: 96,
      primary: _cyan,
      secondary: _gold,
      style: _BurstStyle.saturnPalm,
      seed: 303,
    ),

    // Wave 2 — Signature Gold Weeping Willow over Landmark 81 + Celebration Heart centerpiece!
    _ShellSpec(
      burstSec: 3.72,
      launchDur: 0.64,
      bargeX: 0.66,
      x: 0.70,
      y: 0.21,
      radius: 122,
      primary: _gold,
      secondary: _amber,
      style: _BurstStyle.weepingWillow,
      seed: 404,
    ),
    _ShellSpec(
      burstSec: 4.18,
      launchDur: 0.60,
      bargeX: 0.50,
      x: 0.49,
      y: 0.26,
      radius: 102,
      primary: _ruby,
      secondary: _champagne,
      style: _BurstStyle.heart,
      seed: 505,
    ),
    _ShellSpec(
      burstSec: 4.55,
      launchDur: 0.54,
      bargeX: 0.34,
      x: 0.22,
      y: 0.24,
      radius: 94,
      primary: _emerald,
      secondary: _gold,
      style: _BurstStyle.doublePeony,
      seed: 606,
    ),

    // Wave 3 — High rhythmic symmetry over Bitexco & Cầu Ba Son
    _ShellSpec(
      burstSec: 4.95,
      launchDur: 0.56,
      bargeX: 0.66,
      x: 0.80,
      y: 0.31,
      radius: 88,
      primary: _violet,
      secondary: _champagne,
      style: _BurstStyle.chrysanthemum,
      seed: 707,
    ),
    _ShellSpec(
      burstSec: 5.26,
      launchDur: 0.58,
      bargeX: 0.34,
      x: 0.34,
      y: 0.20,
      radius: 104,
      primary: _cyan,
      secondary: _ruby,
      style: _BurstStyle.saturnPalm,
      seed: 808,
    ),
    _ShellSpec(
      burstSec: 5.56,
      launchDur: 0.56,
      bargeX: 0.66,
      x: 0.64,
      y: 0.24,
      radius: 100,
      primary: _coral,
      secondary: _gold,
      style: _BurstStyle.doublePeony,
      seed: 909,
    ),

    // Wave 4 — GRAND PANORAMIC SAIGON FINALE BARRAGE (5.90s – 7.30s!)
    _ShellSpec(
      burstSec: 5.92,
      launchDur: 0.54,
      bargeX: 0.34,
      x: 0.19,
      y: 0.28,
      radius: 96,
      primary: _emerald,
      secondary: _cyan,
      style: _BurstStyle.chrysanthemum,
      seed: 1010,
    ),
    _ShellSpec(
      burstSec: 6.08,
      launchDur: 0.54,
      bargeX: 0.66,
      x: 0.82,
      y: 0.24,
      radius: 102,
      primary: _ruby,
      secondary: _gold,
      style: _BurstStyle.chrysanthemum,
      seed: 1111,
    ),
    _ShellSpec(
      burstSec: 6.26,
      launchDur: 0.60,
      bargeX: 0.50,
      x: 0.50,
      y: 0.21,
      radius: 138,
      primary: _gold,
      secondary: _champagne,
      style: _BurstStyle.weepingWillow,
      seed: 1212,
    ),
    _ShellSpec(
      burstSec: 6.50,
      launchDur: 0.52,
      bargeX: 0.34,
      x: 0.33,
      y: 0.32,
      radius: 92,
      primary: _violet,
      secondary: _cyan,
      style: _BurstStyle.crownBrocade,
      seed: 1313,
    ),
    _ShellSpec(
      burstSec: 6.66,
      launchDur: 0.52,
      bargeX: 0.66,
      x: 0.69,
      y: 0.30,
      radius: 98,
      primary: _amber,
      secondary: _ruby,
      style: _BurstStyle.crownBrocade,
      seed: 1414,
    ),
  ];

  final SpriteBatch _batch = SpriteBatch(420);
  final Paint _colorTrailP = Paint()
    ..blendMode = BlendMode.srcOver
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _strokeP = Paint()
    ..blendMode = BlendMode.plus
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _coreP = Paint()
    ..blendMode = BlendMode.plus
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _fillP = Paint();

  // Cached TextPainters for zero per-frame text layout allocations!
  final Map<String, TextPainter> _textCache = <String, TextPainter>{};

  @override
  double get vignetteRadius => 0.97;

  TextPainter _cachedText(
    String key,
    String text,
    TextStyle style,
  ) {
    final existing = _textCache[key];
    if (existing != null) return existing;
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    if (_textCache.length > 24) _textCache.clear();
    _textCache[key] = tp;
    return tp;
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final sec = t.clamp(0.0, 1.0) * kSaigonFireworksSeconds;
    final riverTop = h * 0.675;

    _batch.clear();

    // 1. Pre-baked 1-blit Saigon Bright Twilight Sky + Landmarks + River
    ui.Image? bg;
    if (kIsWeb) {
      bg = _SaigonBackdropCache.peek(size);
      if (bg == null) {
        _SaigonBackdropCache.scheduleWebBake(size);
        // Instant luminous twilight sky fallback on Web Frame 0 (zero freeze)
        canvas.drawRect(
          Offset.zero & size,
          pooledPaint()
            ..shader = ui.Gradient.linear(
              Offset(w * 0.5, 0),
              Offset(w * 0.5, h),
              const [Color(0xFF1A3A8A), Color(0xFF5D8ED6), Color(0xFFFFD8A4), Color(0xFF142048)],
              const [0.0, 0.42, 0.66, 1.0],
            ),
        );
      }
    } else {
      bg = _SaigonBackdropCache.ensure(size);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.medium,
      );
    }

    // 2. Twinkling High-Altitude Twilight Stars & Sweeping Riverfront Searchlights
    _paintStarsAndSearchlights(canvas, w, h, sc, sec);

    // 3. Live Animated Saigon City Life:
    //    - Landmark 81 vertical chasing color LED facade ribbons
    //    - Aviation red beacons on Landmark 81 & Bitexco
    //    - Cầu Ba Son gliding golden bridge traffic lights
    //    - Animated Saigon River ripples + Firework Barge beacons + Gliding Cruise Ship!
    _paintLiveSaigonAnimations(canvas, w, h, riverTop, sc, sec);

    // 4. Launching Rockets + Multi-Wave Grand Fireworks + Live Sky Flashes & River Reflections
    _paintFireworksAndReflections(canvas, w, h, riverTop, sc, sec);

    // 5. Giant Radiant 3D Sky Countdown (`3 · 2 · 1`, 0.00s – 2.70s)
    if (sec < 2.76) {
      _paintCountdown(canvas, w, h, sc, sec);
    }

    // 6. Beat 3 Sparkling Afterglow: Rising Festival Sky Lanterns & Golden Caption (6.7s – 8.5s)
    if (sec >= 6.45) {
      _paintAfterglowAndCaption(canvas, w, h, riverTop, sc, sec);
    }

    // 7. Single GPU `drawRawAtlas` flush for ALL batched star sparkles, crackles, embers & bokeh!
    _batch.flush(canvas);
  }

  void _paintStarsAndSearchlights(
      Canvas canvas, double w, double h, double sc, double sec) {
    // Twinkling high twilight stars in the upper sapphire sky
    final nStars = GiftDensityGovernor.instance.scale(34);
    for (var i = 0; i < nStars; i++) {
      final sx = w * (0.06 + 0.88 * hash(i * 19 + 5));
      final sy = h * (0.04 + 0.34 * hash(i * 31 + 11));
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * (2.6 + 3.0 * hash(i)) + i));
      final r = (2.0 + 3.2 * hash(i + 7)) * sc;
      _batch.addColor(
        sx,
        sy,
        r,
        i % 3 == 0 ? _champagne : const Color(0xFFD6EEFF),
        tw * 0.72,
        tile: i % 4 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }

    // 4 sweeping festival searchlight beams rising from Bến Bạch Đằng & Thủ Thiêm!
    const origins = [
      (0.14, -0.34, 0.24, 0.85, Color(0x28FFE6A8)),
      (0.38, -0.18, 0.26, 1.05, Color(0x248AE6FF)),
      (0.62, 0.16, 0.25, 0.92, Color(0x24FF9ED0)),
      (0.86, 0.34, 0.24, 0.78, Color(0x28FFE6A8)),
    ];
    final baseY = h * 0.675;
    final beamH = h * 0.68;
    for (var i = 0; i < origins.length; i++) {
      final ob = origins[i];
      final ox = w * ob.$1;
      final angle = ob.$2 + math.sin(sec * ob.$4 + i * 1.4) * ob.$3;
      final tipX = ox + math.sin(angle) * beamH;
      final tipY = baseY - math.cos(angle) * beamH;
      final halfW = 32.0 * sc;
      final beam = Path()
        ..moveTo(ox - 2.4 * sc, baseY)
        ..lineTo(tipX - halfW, tipY)
        ..lineTo(tipX + halfW, tipY)
        ..lineTo(ox + 2.4 * sc, baseY)
        ..close();
      canvas.drawPath(
        beam,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(ox, baseY),
            Offset(tipX, tipY),
            [ob.$5, ob.$5.withAlpha(0)],
          ),
      );
    }
  }

  void _paintLiveSaigonAnimations(
      Canvas canvas, double w, double h, double riverTop, double sc, double sec) {
    final skyEnd = h * 0.665;

    // A. Landmark 81 animated color-shifting vertical LED facade ribbons!
    final l81X = w * 0.725;
    final ledPhase = (sec * 0.42) % 1.0;
    final ledCol = ledPhase < 0.33
        ? mix(_gold, _cyan, ledPhase / 0.33)
        : (ledPhase < 0.66
            ? mix(_cyan, _ruby, (ledPhase - 0.33) / 0.33)
            : mix(_ruby, _gold, (ledPhase - 0.66) / 0.34));
    const ribbonSpines = [
      (-16.5, 174.0),
      (-9.0, 220.0),
      (-2.0, 264.0),
      (6.5, 236.0),
      (14.0, 192.0),
    ];
    _strokeP
      ..strokeWidth = 1.6 * sc
      ..color = withA(ledCol, 0.72);
    for (var i = 0; i < ribbonSpines.length; i++) {
      final sp = ribbonSpines[i];
      final rx = l81X + sp.$1 * sc;
      final topY = skyEnd - sp.$2 * sc;
      final pulseY = lerp(skyEnd - 24 * sc, topY + 6 * sc, ((sec * 0.65 + i * 0.17) % 1.0));
      canvas.drawLine(Offset(rx, topY + 3 * sc), Offset(rx, skyEnd - 4 * sc), _strokeP);
      _batch.addColor(rx, pulseY, 7.5 * sc, _ivory, 0.85, tile: VfxGlowSprites.tileStar);
    }

    // Flashing red aviation beacons atop Landmark 81 spire & Bitexco crown
    final blink = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * 5.2));
    _batch.addColor(l81X - 2.0 * sc, skyEnd - 314.0 * sc, 9.5 * sc, _ruby, blink * 0.92);
    _batch.addColor(w * 0.245, skyEnd - 216.0 * sc, 7.5 * sc, _ruby, blink * 0.75);
    // Bitexco helipad beacon sparkle
    _batch.addColor(w * 0.245 + 26 * sc, skyEnd - 161.0 * sc, 6.5 * sc, _gold, 0.65 + 0.35 * blink,
        tile: VfxGlowSprites.tileStar);

    // B. Cầu Ba Son animated gliding golden bridge traffic lights!
    final deckY = skyEnd + 3.5 * sc;
    for (var i = 0; i < 8; i++) {
      final dir = i.isEven ? 1.0 : -1.0;
      final u = ((hash(i * 29 + 3) + sec * 0.085 * dir) % 1.0 + 1.0) % 1.0;
      final cx = w * (0.04 + 0.92 * u);
      final archLift = -4.2 * sc * math.sin(u * math.pi);
      _batch.addColor(
        cx,
        deckY + archLift,
        3.6 * sc,
        i.isEven ? _champagne : const Color(0xFFFF6868),
        0.78,
      );
    }

    // C. 3 Anchored River Firework Launch Barges with amber safety beacons
    final bargeY = riverTop + 26 * sc;
    for (final bxNorm in const [0.34, 0.50, 0.66]) {
      final bx = w * bxNorm;
      _fillP
        ..blendMode = BlendMode.srcOver
        ..color = const Color(0xFF101936);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(bx, bargeY), width: 28 * sc, height: 5.5 * sc),
          Radius.circular(2.0 * sc),
        ),
        _fillP,
      );
      _batch.addColor(bx - 10 * sc, bargeY - 3 * sc, 4.5 * sc, _amber, 0.72);
      _batch.addColor(bx + 10 * sc, bargeY - 3 * sc, 4.5 * sc, _amber, 0.72);
    }

    // D. Animated Shimmering Saigon River Water Ripples
    final nRipples = GiftDensityGovernor.instance.scale(26);
    _strokeP.strokeWidth = 1.2 * sc;
    for (var i = 0; i < nRipples; i++) {
      final u = hash(i * 41 + 9);
      final ry = riverTop + 8 * sc + u * (h - riverTop - 28 * sc);
      final rx = w * (0.08 + 0.84 * hash(i * 17 + 23)) + math.sin(sec * 2.2 + i) * 7 * sc;
      final rw = (12.0 + 24.0 * u) * sc;
      final a = (0.14 + 0.16 * (0.5 + 0.5 * math.sin(sec * 3.4 + i * 1.9))) * (1.0 - u * 0.45);
      _strokeP.color = withA(i % 3 == 0 ? _champagne : const Color(0xFF9CD8FF), a);
      canvas.drawLine(Offset(rx - rw * 0.5, ry), Offset(rx + rw * 0.5, ry), _strokeP);
    }

    // E. Animated Saigon Dinner-Cruise Boat gliding across the foreground river!
    final shipX = lerp(w * 0.14, w * 0.84, sec / kSaigonFireworksSeconds);
    final shipY = riverTop + 78 * sc + math.sin(sec * 2.4) * 1.6 * sc;
    _paintSaigonCruiseBoat(canvas, shipX, shipY, sc, sec);
  }

  void _paintSaigonCruiseBoat(
      Canvas canvas, double x, double y, double sc, double sec) {
    // Sparkling V-wake trailing behind the stern
    _strokeP
      ..strokeWidth = 1.6 * sc
      ..color = const Color(0x55D8F0FF);
    canvas.drawLine(Offset(x - 30 * sc, y + 6 * sc), Offset(x - 74 * sc, y + 13 * sc), _strokeP);
    canvas.drawLine(Offset(x - 28 * sc, y + 7 * sc), Offset(x - 68 * sc, y + 2 * sc), _strokeP);
    // Water reflection glow directly beneath the illuminated cruise decks
    softGlow(canvas, Offset(x, y + 14 * sc), 38 * sc, 9 * sc, _amber, 0.34);

    // Sculpted dark mahogany/navy hull with curved upturned golden prow
    final hull = Path()
      ..moveTo(x - 32 * sc, y + 5 * sc)
      ..lineTo(x + 28 * sc, y + 5 * sc)
      ..quadraticBezierTo(x + 38 * sc, y + 2 * sc, x + 42 * sc, y - 5 * sc)
      ..lineTo(x + 32 * sc, y - 2 * sc)
      ..lineTo(x - 34 * sc, y - 2 * sc)
      ..close();
    _fillP
      ..blendMode = BlendMode.srcOver
      ..color = const Color(0xFF19223E);
    canvas.drawPath(hull, _fillP);
    // Warm golden hull waterline stripe
    canvas.drawLine(
      Offset(x - 32 * sc, y + 2 * sc),
      Offset(x + 35 * sc, y + 1 * sc),
      Paint()
        ..strokeWidth = 1.4 * sc
        ..color = const Color(0xEEFFD988),
    );

    // Twin warm glowing restaurant passenger decks
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 26 * sc, y - 10.5 * sc, 52 * sc, 8.5 * sc),
        Radius.circular(2.0 * sc),
      ),
      Paint()..color = const Color(0xFF28345C),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 19 * sc, y - 17.5 * sc, 37 * sc, 7.2 * sc),
        Radius.circular(2.0 * sc),
      ),
      Paint()..color = const Color(0xFF334172),
    );
    // Glowing golden-ivory cabin dining windows
    final winP = Paint()..color = const Color(0xF0FFF0B4);
    for (var i = 0; i < 8; i++) {
      canvas.drawRect(
        Rect.fromLTWH(x - 23 * sc + i * 6.0 * sc, y - 8.5 * sc, 4.0 * sc, 4.5 * sc),
        winP,
      );
    }
    for (var i = 0; i < 6; i++) {
      canvas.drawRect(
        Rect.fromLTWH(x - 16 * sc + i * 5.6 * sc, y - 15.5 * sc, 3.8 * sc, 3.8 * sc),
        winP,
      );
    }
    // Festive string lights draped bow -> mast -> stern
    final mastTop = Offset(x + 2 * sc, y - 26 * sc);
    canvas.drawLine(
      Offset(x + 2 * sc, y - 17 * sc),
      mastTop,
      Paint()
        ..strokeWidth = 1.2 * sc
        ..color = const Color(0xFFFFE59A),
    );
    for (var k = 0; k < 5; k++) {
      final u = k / 4.0;
      final lx = lerp(x - 28 * sc, mastTop.dx, u);
      final ly = lerp(y - 9 * sc, mastTop.dy, u) + math.sin(u * math.pi) * 3 * sc;
      final rx = lerp(mastTop.dx, x + 39 * sc, u);
      final ry = lerp(mastTop.dy, y - 5 * sc, u) + math.sin(u * math.pi) * 3 * sc;
      final tw = 0.65 + 0.35 * math.sin(sec * 7 + k);
      _batch.addColor(lx, ly, 3.8 * sc, _gold, tw * 0.85);
      _batch.addColor(rx, ry, 3.8 * sc, _gold, tw * 0.85);
    }
  }

  void _paintFireworksAndReflections(
      Canvas canvas, double w, double h, double riverTop, double sc, double sec) {
    final bargeY = riverTop + 24 * sc;

    for (final s in _shells) {
      final launchStart = s.burstSec - s.launchDur;
      if (sec < launchStart) continue;

      final cx = w * s.x;
      final cy = h * s.y;
      final startX = w * s.bargeX;

      // Phase A: Glowing curved rocket ascent from Saigon River barge -> burst point!
      if (sec < s.burstSec) {
        final u = ((sec - launchStart) / s.launchDur).clamp(0.0, 1.0);
        // Smooth ease-out upward climb with slight natural parabolic bend
        final ease = 1.0 - math.pow(1.0 - u, 1.85);
        final bend = (cx - startX) * 0.16 * math.sin(u * math.pi);
        final head = Offset(lerp(startX, cx, ease) + bend, lerp(bargeY, cy, ease));
        final tailU = (u - 0.24).clamp(0.0, 1.0);
        final tailEase = 1.0 - math.pow(1.0 - tailU, 1.85);
        final tailBend = (cx - startX) * 0.16 * math.sin(tailU * math.pi);
        final tail = Offset(lerp(startX, cx, tailEase) + tailBend, lerp(bargeY, cy, tailEase));

        _strokeP
          ..strokeWidth = 3.2 * sc
          ..color = withA(s.primary, 0.45);
        canvas.drawLine(tail, head, _strokeP);
        _coreP
          ..strokeWidth = 1.4 * sc
          ..color = withA(_ivory, 0.92);
        canvas.drawLine(Offset.lerp(tail, head, 0.45)!, head, _coreP);
        _batch.addColor(head.dx, head.dy, 10.5 * sc, s.primary, 0.92);
        _batch.addColor(head.dx, head.dy, 4.5 * sc, _ivory, 0.98, tile: VfxGlowSprites.tileStar);
        // Tiny trailing sparks
        for (var k = 1; k <= 3; k++) {
          final sp = Offset.lerp(tail, head, 1.0 - k * 0.26)!;
          _batch.addColor(
            sp.dx + (hash(s.seed + k * 7) - 0.5) * 5 * sc,
            sp.dy + k * 2.5 * sc,
            (3.4 - k * 0.6) * sc,
            _gold,
            0.62 * (1.0 - k * 0.2),
            tile: VfxGlowSprites.tileEmber,
          );
        }
        continue;
      }

      // Phase B: Multi-style explosive firework bloom + live sky & Saigon River reflections!
      final dur = s.style == _BurstStyle.weepingWillow ? 2.25 : 1.78;
      final age = (sec - s.burstSec) / dur;
      if (age < 0.0 || age > 1.0) continue;

      final center = Offset(cx, cy);
      final rMax = s.radius * sc;

      // 1. Live sky-illumination flash & Saigon River color reflection!
      final flash = (1.0 - smoothstep(0.0, 0.22, age));
      final glowEnv = (1.0 - smoothstep(0.18, 0.92, age));
      if (flash > 0.01) {
        softGlow(canvas, center, rMax * 1.35, rMax * 1.10, s.primary, flash * 0.42);
        softGlow(canvas, center, rMax * 0.36, rMax * 0.36, _champagne, flash * 0.56);
        // Delicate starburst flare at detonation center (zero hard circle disc!)
        _batch.addColor(center.dx, center.dy, rMax * 0.34 * (0.4 + 0.6 * flash),
            s.primary, flash * 0.85,
            tile: VfxGlowSprites.tileStar);
      }
      if (glowEnv > 0.02) {
        // Dynamic colored sky bounce behind Saigon towers
        softGlow(canvas, Offset(cx, riverTop - 48 * sc), rMax * 1.1, 76 * sc, s.primary,
            glowEnv * 0.20);
        // Live colored shimmering reflection column on the Saigon River!
        softGlow(canvas, Offset(cx, riverTop + 44 * sc), rMax * 0.58, 42 * sc, s.primary,
            glowEnv * 0.34);
        final nRefl = 5;
        _strokeP.strokeWidth = 2.0 * sc;
        for (var k = 0; k < nRefl; k++) {
          final u = k / (nRefl - 1);
          final ry = riverTop + 10 * sc + u * 86 * sc;
          final rw = (14.0 + 36.0 * (1.0 - u * 0.55)) * sc * glowEnv;
          final sway = math.sin(sec * 5.0 + k * 1.7 + s.seed) * 5.5 * sc;
          _strokeP.color = withA(k.isEven ? s.primary : s.secondary, glowEnv * (0.48 - u * 0.25));
          canvas.drawLine(Offset(cx + sway - rw * 0.5, ry), Offset(cx + sway + rw * 0.5, ry), _strokeP);
        }
      }

      // 2. Dispatch exact burst style!
      switch (s.style) {
        case _BurstStyle.chrysanthemum:
          _paintChrysanthemum(canvas, center, rMax, age, sc, s);
        case _BurstStyle.doublePeony:
          _paintDoublePeony(canvas, center, rMax, age, sc, s);
        case _BurstStyle.weepingWillow:
          _paintWeepingWillow(canvas, center, rMax, age, sc, s);
        case _BurstStyle.saturnPalm:
          _paintSaturnPalm(canvas, center, rMax, age, sc, s);
        case _BurstStyle.heart:
          _paintHeartBurst(canvas, center, rMax, age, sc, s);
        case _BurstStyle.crownBrocade:
          _paintCrownBrocade(canvas, center, rMax, age, sc, s);
      }
    }
  }

  /// Style 1: Dense radial Golden Chrysanthemum with vivid jewel trails & crackling tips.
  void _paintChrysanthemum(Canvas canvas, Offset c, double rMax, double age,
      double sc, _ShellSpec s) {
    final n = GiftDensityGovernor.instance.scale(44);
    final drag = 1.0 - math.pow(1.0 - age, 2.75);
    final tailDrag = 1.0 - math.pow(1.0 - (age - 0.19).clamp(0.0, 1.0), 2.75);
    final grav = 44.0 * sc * age * age;
    final tailGrav = 44.0 * sc * math.pow((age - 0.19).clamp(0.0, 1.0), 2);
    final fade = 1.0 - smoothstep(0.58, 1.0, age);
    if (fade <= 0.01) return;

    for (var i = 0; i < n; i++) {
      final a = (i / n) * math.pi * 2 + (hash(s.seed + i) - 0.5) * 0.09;
      final spd = 0.64 + 0.42 * hash(s.seed + i * 7 + 13);
      final ca = math.cos(a);
      final sa = math.sin(a);
      final head = Offset(c.dx + ca * rMax * spd * drag, c.dy + sa * rMax * spd * drag + grav);
      final tail = Offset(
          c.dx + ca * rMax * spd * tailDrag, c.dy + sa * rMax * spd * tailDrag + tailGrav);
      final mid = Offset.lerp(tail, head, 0.46)!;

      final col = i % 3 == 0 ? s.secondary : s.primary;
      // Tapered saturated comet tail (`srcOver` preserves deep jewel hue over bright sky!)
      _colorTrailP
        ..strokeWidth = (1.5 - age * 0.5) * sc
        ..color = withA(col, fade * 0.48);
      canvas.drawLine(tail, mid, _colorTrailP);
      _colorTrailP
        ..strokeWidth = (3.2 - age * 1.1) * sc
        ..color = withA(col, fade * 0.92);
      canvas.drawLine(mid, head, _colorTrailP);

      // Subtle glowing additive core near comet tip only (zero blowout to white!)
      _coreP
        ..strokeWidth = (1.05 - age * 0.35) * sc
        ..color = withA(_champagne, fade * 0.62);
      canvas.drawLine(Offset.lerp(mid, head, 0.45)!, head, _coreP);

      final tw = age > 0.45 ? (0.35 + 0.65 * (0.5 + 0.5 * math.sin(age * 48 + i * 3.1))) : 1.0;
      _batch.addColor(
        head.dx,
        head.dy,
        (age > 0.50 && i.isEven ? 6.8 : 4.8) * sc,
        col,
        fade * tw * 0.92,
        tile: i % 3 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileEmber,
      );
    }
  }

  /// Style 2: Vivid Dual-Shell Ruby & Cyan Double Peony with strobing jewel star ring.
  void _paintDoublePeony(Canvas canvas, Offset c, double rMax, double age,
      double sc, _ShellSpec s) {
    final outerN = GiftDensityGovernor.instance.scale(32);
    final innerN = GiftDensityGovernor.instance.scale(20);
    final drag = 1.0 - math.pow(1.0 - age, 2.55);
    final tailDrag = 1.0 - math.pow(1.0 - (age - 0.14).clamp(0.0, 1.0), 2.55);
    final grav = 32.0 * sc * age * age;
    final fade = 1.0 - smoothstep(0.56, 1.0, age);
    if (fade <= 0.01) return;

    for (var i = 0; i < outerN; i++) {
      final a = (i / outerN) * math.pi * 2 + 0.06;
      final spd = 0.88 + 0.16 * hash(s.seed + i * 5);
      final ca = math.cos(a);
      final sa = math.sin(a);
      final head = Offset(c.dx + ca * rMax * spd * drag, c.dy + sa * rMax * spd * drag + grav);
      final tail = Offset(c.dx + ca * rMax * spd * tailDrag, c.dy + sa * rMax * spd * tailDrag + grav * 0.72);
      _colorTrailP
        ..strokeWidth = 2.8 * sc
        ..color = withA(s.primary, fade * 0.90);
      canvas.drawLine(tail, head, _colorTrailP);
      final strobe = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(age * 42 + i * 2.3));
      _batch.addColor(head.dx, head.dy, 6.2 * sc, s.primary, fade * strobe * 0.92,
          tile: VfxGlowSprites.tileStar);
      _batch.addColor(head.dx, head.dy, 2.2 * sc, _ivory, fade * strobe * 0.72);
    }
    // Inner contrasting jewel ring
    for (var i = 0; i < innerN; i++) {
      final a = (i / innerN) * math.pi * 2;
      final r = rMax * 0.52 * drag;
      final pt = Offset(c.dx + math.cos(a) * r, c.dy + math.sin(a) * r + grav * 0.65);
      _fillP
        ..blendMode = BlendMode.srcOver
        ..color = withA(s.secondary, fade * 0.92);
      canvas.drawCircle(pt, 2.2 * sc, _fillP);
      _batch.addColor(pt.dx, pt.dy, 5.6 * sc, s.secondary, fade * 0.90,
          tile: VfxGlowSprites.tileStar);
    }
  }

  /// Style 3: Majestic Cascading Gold Weeping Willow draping gracefully over Saigon!
  void _paintWeepingWillow(Canvas canvas, Offset c, double rMax, double age,
      double sc, _ShellSpec s) {
    final n = GiftDensityGovernor.instance.scale(44);
    final drag = 1.0 - math.pow(1.0 - age, 2.10);
    final tailAge = (age - 0.34).clamp(0.0, 1.0);
    final tailDrag = 1.0 - math.pow(1.0 - tailAge, 2.10);
    final grav = 118.0 * sc * age * age;
    final midAge = (age - 0.16).clamp(0.0, 1.0);
    final midDrag = 1.0 - math.pow(1.0 - midAge, 2.10);
    final midGrav = 118.0 * sc * midAge * midAge;
    final tailGrav = 118.0 * sc * tailAge * tailAge;
    final fade = 1.0 - smoothstep(0.64, 1.0, age);
    if (fade <= 0.01) return;

    for (var i = 0; i < n; i++) {
      final a = (i / n) * math.pi * 2 + (hash(s.seed + i * 11) - 0.5) * 0.12;
      final spd = 0.56 + 0.48 * hash(s.seed + i * 13);
      final ca = math.cos(a);
      final sa = math.sin(a);
      final head = Offset(c.dx + ca * rMax * spd * drag, c.dy + sa * rMax * spd * drag + grav);
      final mid = Offset(c.dx + ca * rMax * spd * midDrag, c.dy + sa * rMax * spd * midDrag + midGrav);
      final tail = Offset(c.dx + ca * rMax * spd * tailDrag, c.dy + sa * rMax * spd * tailDrag + tailGrav);

      final arc = Path()
        ..moveTo(tail.dx, tail.dy)
        ..quadraticBezierTo(mid.dx, mid.dy, head.dx, head.dy);

      // Rich saturated molten-amber weeping arc (`srcOver`) so gold pops vibrantly over blue twilight!
      _colorTrailP
        ..strokeWidth = (3.2 - age * 1.1) * sc
        ..color = withA(s.secondary, fade * 0.88);
      canvas.drawPath(arc, _colorTrailP);

      _colorTrailP
        ..strokeWidth = (1.45 - age * 0.45) * sc
        ..color = withA(s.primary, fade * 0.96);
      canvas.drawPath(arc, _colorTrailP);

      final shimmer = 0.42 + 0.58 * (0.5 + 0.5 * math.sin(age * 38 + i * 4.1));
      _batch.addColor(head.dx, head.dy, 5.8 * sc, _gold, fade * shimmer * 0.95,
          tile: VfxGlowSprites.tileEmber);
      if (i.isEven) {
        _batch.addColor(mid.dx, mid.dy, 4.0 * sc, _champagne, fade * shimmer * 0.72,
            tile: VfxGlowSprites.tileStar);
      }
      if (i % 3 == 0) {
        final trailPt = Offset.lerp(tail, mid, 0.5)!;
        _batch.addColor(trailPt.dx, trailPt.dy, 2.8 * sc, _amber, fade * shimmer * 0.55,
            tile: VfxGlowSprites.tileEmber);
      }
    }
  }

  /// Style 4: Tilted Elliptical Saturn Ring + Thick Golden Palm Frond Burst!
  void _paintSaturnPalm(Canvas canvas, Offset c, double rMax, double age,
      double sc, _ShellSpec s) {
    final drag = 1.0 - math.pow(1.0 - age, 2.5);
    final grav = 28.0 * sc * age * age;
    final fade = 1.0 - smoothstep(0.56, 1.0, age);
    if (fade <= 0.01) return;

    // 12 thick glowing palm-frond comets radiating from core
    const palms = 12;
    final tailDrag = 1.0 - math.pow(1.0 - (age - 0.24).clamp(0.0, 1.0), 2.5);
    for (var i = 0; i < palms; i++) {
      final a = (i / palms) * math.pi * 2 + 0.25;
      final ca = math.cos(a);
      final sa = math.sin(a);
      final head = Offset(c.dx + ca * rMax * 0.74 * drag, c.dy + sa * rMax * 0.74 * drag + grav);
      final tail = Offset(c.dx + ca * rMax * 0.74 * tailDrag, c.dy + sa * rMax * 0.74 * tailDrag + grav * 0.6);
      _colorTrailP
        ..strokeWidth = 3.8 * sc * fade
        ..color = withA(s.secondary, fade * 0.92);
      canvas.drawLine(tail, head, _colorTrailP);
      _coreP
        ..strokeWidth = 1.3 * sc * fade
        ..color = withA(_champagne, fade * 0.68);
      canvas.drawLine(Offset.lerp(tail, head, 0.45)!, head, _coreP);
      _batch.addColor(head.dx, head.dy, 6.2 * sc, s.secondary, fade * 0.95);
    }

    // Tilted sparkling Saturn ring orbiting at -22 deg!
    final ringN = GiftDensityGovernor.instance.scale(30);
    const tilt = -0.38;
    final ct = math.cos(tilt);
    final st = math.sin(tilt);
    final rx = rMax * 1.06 * drag;
    final ry = rMax * 0.34 * drag;
    for (var i = 0; i < ringN; i++) {
      final a = (i / ringN) * math.pi * 2 + age * 0.6;
      final lx = math.cos(a) * rx;
      final ly = math.sin(a) * ry;
      final px = c.dx + lx * ct - ly * st;
      final py = c.dy + lx * st + ly * ct + grav;
      final tw = 0.55 + 0.45 * math.sin(age * 36 + i * 2.1);
      _fillP
        ..blendMode = BlendMode.srcOver
        ..color = withA(s.primary, fade * tw * 0.95);
      canvas.drawCircle(Offset(px, py), 2.1 * sc, _fillP);
      _batch.addColor(px, py, 5.4 * sc, s.primary, fade * tw * 0.9, tile: VfxGlowSprites.tileStar);
    }
  }

  /// Style 5: Iconic Radiant Celebration Heart Burst framed between Bitexco & Landmark 81!
  void _paintHeartBurst(Canvas canvas, Offset c, double rMax, double age,
      double sc, _ShellSpec s) {
    final n = GiftDensityGovernor.instance.scale(42);
    final drag = 1.0 - math.pow(1.0 - age, 2.35);
    final tailDrag = 1.0 - math.pow(1.0 - (age - 0.14).clamp(0.0, 1.0), 2.35);
    final grav = 20.0 * sc * age * age;
    final fade = 1.0 - smoothstep(0.60, 1.0, age);
    if (fade <= 0.01) return;

    final scaleUnit = (rMax / 17.5);
    for (var i = 0; i < n; i++) {
      final theta = (i / n) * math.pi * 2;
      final st = math.sin(theta);
      final hx = 16.0 * st * st * st;
      final hy = -(13.0 * math.cos(theta) -
          5.0 * math.cos(2 * theta) -
          2.0 * math.cos(3 * theta) -
          math.cos(4 * theta));
      final head = Offset(c.dx + hx * scaleUnit * drag, c.dy + hy * scaleUnit * drag + grav);
      final tail = Offset(c.dx + hx * scaleUnit * tailDrag, c.dy + hy * scaleUnit * tailDrag + grav * 0.7);
      _colorTrailP
        ..strokeWidth = 3.0 * sc
        ..color = withA(s.primary, fade * 0.94);
      canvas.drawLine(tail, head, _colorTrailP);
      _fillP
        ..blendMode = BlendMode.srcOver
        ..color = withA(i.isEven ? s.primary : _gold, fade * 0.95);
      canvas.drawCircle(head, 2.1 * sc, _fillP);
      final tw = 0.55 + 0.45 * math.sin(age * 40 + i * 1.9);
      _batch.addColor(head.dx, head.dy, 6.4 * sc, i.isEven ? s.primary : s.secondary, fade * tw * 0.9,
          tile: VfxGlowSprites.tileStar);
    }
    // Delicate inner golden heart sparkles
    for (var i = 0; i < 18; i++) {
      final theta = (i / 18) * math.pi * 2;
      final st = math.sin(theta);
      final hx = 16.0 * st * st * st * 0.54;
      final hy = -(13.0 * math.cos(theta) -
              5.0 * math.cos(2 * theta) -
              2.0 * math.cos(3 * theta) -
              math.cos(4 * theta)) *
          0.54;
      _batch.addColor(
        c.dx + hx * scaleUnit * drag,
        c.dy + hy * scaleUnit * drag + grav,
        4.6 * sc,
        _gold,
        fade * 0.92,
        tile: VfxGlowSprites.tileStar,
      );
    }
  }

  /// Style 6: Grand Finale Crown Brocade with cascading secondary crackle clusters!
  void _paintCrownBrocade(Canvas canvas, Offset c, double rMax, double age,
      double sc, _ShellSpec s) {
    final n = GiftDensityGovernor.instance.scale(36);
    final drag = 1.0 - math.pow(1.0 - age, 2.45);
    final tailDrag = 1.0 - math.pow(1.0 - (age - 0.18).clamp(0.0, 1.0), 2.45);
    final grav = 56.0 * sc * age * age;
    final fade = 1.0 - smoothstep(0.58, 1.0, age);
    if (fade <= 0.01) return;

    for (var i = 0; i < n; i++) {
      final a = (i / n) * math.pi * 2 + (hash(s.seed + i * 3) - 0.5) * 0.1;
      final spd = 0.62 + 0.42 * hash(s.seed + i * 17);
      final ca = math.cos(a);
      final sa = math.sin(a);
      final head = Offset(c.dx + ca * rMax * spd * drag, c.dy + sa * rMax * spd * drag + grav);
      final tail = Offset(c.dx + ca * rMax * spd * tailDrag, c.dy + sa * rMax * spd * tailDrag + grav * 0.7);
      final col = i.isEven ? s.primary : s.secondary;
      _colorTrailP
        ..strokeWidth = 2.9 * sc
        ..color = withA(col, fade * 0.92);
      canvas.drawLine(tail, head, _colorTrailP);
      _batch.addColor(head.dx, head.dy, 5.8 * sc, col, fade * 0.94, tile: VfxGlowSprites.tileStar);
      // Secondary golden micro-crackle cluster late in bloom!
      if (age > 0.36 && i % 3 == 0) {
        final cr = ((age - 0.36) / 0.64) * 18.0 * sc;
        final ca2 = hash(s.seed + i * 29) * math.pi * 2;
        _batch.addColor(
          head.dx + math.cos(ca2) * cr,
          head.dy + math.sin(ca2) * cr,
          4.2 * sc,
          _gold,
          fade * (0.5 + 0.5 * math.sin(age * 60 + i)),
          tile: VfxGlowSprites.tileStar,
        );
      }
    }
  }

  /// Giant Radiant 3D-Beveled Sky Countdown (`3` -> `2` -> `1`) over the bright Saigon sky!
  void _paintCountdown(
      Canvas canvas, double w, double h, double sc, double sec) {
    final idx = sec < 0.90 ? 0 : (sec < 1.80 ? 1 : 2);
    final local = (sec - idx * 0.90) / 0.90;
    if (local < 0.0 || local > 1.05) return;

    final digit = idx == 0 ? '3' : (idx == 1 ? '2' : '1');
    final colMain = idx == 0 ? _gold : (idx == 1 ? _cyan : _ruby);
    final colHi = idx == 0 ? _champagne : (idx == 1 ? _ivory : _gold);

    final appear = smoothstep(0.0, 0.16, local);
    final vanish = 1.0 - smoothstep(0.76, 0.98, local);
    final alpha = appear * vanish;
    if (alpha <= 0.01) return;

    // Punchy spring scale overshoot (0.52 -> 1.09 -> 1.00 -> gentle expand on dissolve)
    final overshoot = local < 0.24
        ? lerp(0.52, 1.09, smoothstep(0.0, 0.24, local))
        : (local < 0.42
            ? lerp(1.09, 1.00, smoothstep(0.24, 0.42, local))
            : lerp(1.00, 1.12, smoothstep(0.76, 1.0, local)));

    final center = Offset(w * 0.50, h * 0.252);

    // 1. Radiant sky light burst & twin concentric golden shockwave rings
    softGlow(canvas, center, 136 * sc * overshoot, 128 * sc * overshoot, colMain, alpha * 0.50);
    softGlow(canvas, center, 64 * sc * overshoot, 64 * sc * overshoot, colHi, alpha * 0.56);

    final ring1R = (48 + 112 * smoothstep(0.0, 0.85, local)) * sc;
    final ring1A = (1.0 - smoothstep(0.08, 0.88, local)) * 0.72;
    if (ring1A > 0.01) {
      _strokeP
        ..strokeWidth = 2.8 * sc
        ..color = withA(colMain, ring1A);
      canvas.drawCircle(center, ring1R, _strokeP);
      _coreP
        ..strokeWidth = 1.1 * sc
        ..color = withA(_ivory, ring1A * 0.85);
      canvas.drawCircle(center, ring1R * 0.84, _coreP);
    }

    // 2. Orbiting starlight spark ring around the countdown numeral!
    const nOrbit = 22;
    for (var i = 0; i < nOrbit; i++) {
      final a = (i / nOrbit) * math.pi * 2 + local * 2.1 + idx * 0.8;
      final r = (58 + 38 * smoothstep(0.0, 0.95, local) + 12 * hash(i * 13 + idx)) * sc;
      final px = center.dx + math.cos(a) * r;
      final py = center.dy + math.sin(a) * r;
      final tw = 0.45 + 0.55 * math.sin(local * 20 + i * 2.3);
      _batch.addColor(
        px,
        py,
        (i % 3 == 0 ? 7.2 : 4.2) * sc,
        i.isEven ? colMain : colHi,
        alpha * tw * 0.92,
        tile: i % 2 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }

    // 3. Giant 3D-Beveled Sculpted Numeral (`3` / `2` / `1`)
    final fontPx = (118.0 * sc).roundToDouble();
    final shadowTp = _cachedText(
      'cd-sh-$digit-$fontPx',
      digit,
      TextStyle(
        fontFamily: 'Playfair',
        fontSize: fontPx,
        fontWeight: FontWeight.w900,
        color: const Color(0x88161030),
      ),
    );
    final outlineTp = _cachedText(
      'cd-out-$digit-$fontPx',
      digit,
      TextStyle(
        fontFamily: 'Playfair',
        fontSize: fontPx,
        fontWeight: FontWeight.w900,
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.5 * sc
          ..color = colMain,
      ),
    );
    final fillTp = _cachedText(
      'cd-fill-$digit-$fontPx',
      digit,
      TextStyle(
        fontFamily: 'Playfair',
        fontSize: fontPx,
        fontWeight: FontWeight.w900,
        foreground: Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, 0),
            Offset(0, fontPx),
            [_ivory, colHi, colMain],
            const [0.0, 0.42, 1.0],
          ),
      ),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(overshoot, overshoot);
    final off = Offset(-fillTp.width * 0.5, -fillTp.height * 0.5);
    final digitLayerBounds = Rect.fromCenter(
      center: Offset.zero,
      width: fillTp.width + 28 * sc,
      height: fillTp.height + 28 * sc,
    );
    final needAlphaLayer = alpha < 0.97;
    if (needAlphaLayer) {
      canvas.saveLayer(digitLayerBounds, _fillP
        ..blendMode = BlendMode.srcOver
        ..color = withA(_ivory, alpha));
    }
    shadowTp.paint(canvas, off.translate(3 * sc, 5 * sc));
    outlineTp.paint(canvas, off);
    fillTp.paint(canvas, off);
    if (needAlphaLayer) {
      canvas.restore();
    }
    canvas.restore();

    // Subtle glowing Saigon Countdown subtitle pill cleanly spaced below the giant numeral
    final subPx = (10.5 * sc).roundToDouble();
    final subTp = _cachedText(
      'cd-sub-$subPx',
      'SÀI GÒN · ĐẾM NGƯỢC PHÁO HOA',
      TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: subPx,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.9 * sc,
        color: const Color(0xEEFFF5D8),
      ),
    );
    final subCenter = Offset(w * 0.50, center.dy + 86 * sc);
    final pillW = subTp.width + 26 * sc;
    final pillH = subTp.height + 10 * sc;
    final pillRect = Rect.fromCenter(center: subCenter, width: pillW, height: pillH);
    final pill = RRect.fromRectAndRadius(pillRect, Radius.circular(pillH * 0.5));
    if (needAlphaLayer) {
      canvas.saveLayer(pillRect.inflate(4 * sc), _fillP
        ..blendMode = BlendMode.srcOver
        ..color = withA(_ivory, alpha));
    }
    canvas.drawRRect(pill, Paint()..color = const Color(0x9E141E46));
    canvas.drawRRect(
      pill,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0 * sc
        ..color = withA(colMain, 0.78),
    );
    subTp.paint(
      canvas,
      Offset(subCenter.dx - subTp.width * 0.5, subCenter.dy - subTp.height * 0.5),
    );
    if (needAlphaLayer) {
      canvas.restore();
    }
  }

  /// Beat 3: Shimmering golden ember rain, rising festival sky lanterns & Saigon caption!
  void _paintAfterglowAndCaption(
      Canvas canvas, double w, double h, double riverTop, double sc, double sec) {
    final u = ((sec - 6.45) / (kSaigonFireworksSeconds - 6.45)).clamp(0.0, 1.0);
    final fade = smoothstep(0.0, 0.24, u) * (1.0 - smoothstep(0.76, 1.0, u));
    if (fade <= 0.01) return;

    // 1. Shimmering golden brocade ember rain drifting gently down across the skyline
    final nEmbers = GiftDensityGovernor.instance.scale(38);
    for (var i = 0; i < nEmbers; i++) {
      final ex = w * (0.08 + 0.84 * hash(i * 23 + 11)) + math.sin(sec * 2.4 + i) * 12 * sc;
      final ey = h * (0.14 + 0.42 * hash(i * 37 + 5)) + u * 94 * sc;
      final tw = 0.45 + 0.55 * math.sin(sec * 11 + i * 2.7);
      _batch.addColor(
        ex,
        ey,
        (3.4 + 2.8 * hash(i + 19)) * sc,
        i % 3 == 0 ? _champagne : _gold,
        fade * tw * 0.86,
        tile: i.isEven ? VfxGlowSprites.tileStar : VfxGlowSprites.tileEmber,
      );
    }

    // 2. 10 sculpted 3D glowing rice-paper sky lanterns rising gracefully into the Saigon twilight sky
    for (var i = 0; i < 10; i++) {
      final lx = w * (0.14 + 0.72 * hash(i * 19 + 41)) + math.sin(sec * 1.5 + i * 1.3) * 8 * sc;
      final ly = lerp(h * (0.44 + 0.14 * hash(i * 23 + 3)), h * (0.14 + 0.24 * hash(i * 13 + 7)), u);
      final lr = (4.6 + 2.4 * hash(i + 5)) * sc;
      final lPath = Path()
        ..moveTo(lx - lr * 0.56, ly + lr * 0.95)
        ..cubicTo(lx - lr * 0.92, ly + lr * 0.1, lx - lr * 0.86, ly - lr * 0.95, lx, ly - lr * 1.05)
        ..cubicTo(lx + lr * 0.86, ly - lr * 0.95, lx + lr * 0.92, ly + lr * 0.1, lx + lr * 0.56, ly + lr * 0.95)
        ..close();
      canvas.drawPath(
        lPath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(lx, ly - lr),
            Offset(lx, ly + lr),
            [
              withA(const Color(0xFFFF6E2E), fade * 0.92),
              withA(const Color(0xFFFFBC42), fade * 0.96),
              withA(const Color(0xFFFFF6C8), fade * 0.98),
            ],
            const [0.0, 0.52, 1.0],
          ),
      );
      canvas.drawLine(
        Offset(lx - lr * 0.54, ly + lr * 0.94),
        Offset(lx + lr * 0.54, ly + lr * 0.94),
        Paint()
          ..strokeWidth = 0.9 * sc
          ..color = withA(const Color(0xFF422214), fade * 0.8),
      );
      _batch.addColor(lx, ly, lr * 3.8, _amber, fade * 0.50);
      _batch.addColor(lx, ly + lr * 0.35, lr * 1.2, _ivory, fade * 0.92);
    }

    // 3. Refined illuminated calligraphic title floating cleanly above river reflections
    final capPx = (24.0 * sc).roundToDouble();
    final capShadow = _cachedText(
      'sg-cap-sh-$capPx',
      'Pháo Hoa Sài Gòn',
      TextStyle(
        fontFamily: 'Playfair',
        fontSize: capPx,
        fontWeight: FontWeight.w800,
        fontStyle: FontStyle.italic,
        color: const Color(0x990A1026),
      ),
    );
    final capFill = _cachedText(
      'sg-cap-fill-$capPx',
      'Pháo Hoa Sài Gòn',
      TextStyle(
        fontFamily: 'Playfair',
        fontSize: capPx,
        fontWeight: FontWeight.w800,
        fontStyle: FontStyle.italic,
        color: const Color(0xFFFFF4CC),
      ),
    );
    final capY = riverTop + 104 * sc;
    // Delicate illuminated golden hairline above caption
    canvas.drawLine(
      Offset(w * 0.26, capY - 8 * sc),
      Offset(w * 0.74, capY - 8 * sc),
      Paint()
        ..blendMode = BlendMode.plus
        ..strokeWidth = 1.2 * sc
        ..shader = ui.Gradient.linear(
          Offset(w * 0.26, capY - 8 * sc),
          Offset(w * 0.74, capY - 8 * sc),
          [const Color(0x00FFE49A), withA(_gold, fade * 0.85), const Color(0x00FFE49A)],
          const [0.0, 0.5, 1.0],
        ),
    );
    final off = Offset((w - capFill.width) * 0.5, capY);
    if (fade > 0.04) {
      final capBounds = Rect.fromLTWH(
        off.dx - 8 * sc,
        off.dy - 6 * sc,
        capFill.width + 18 * sc,
        capFill.height + 14 * sc,
      );
      canvas.saveLayer(capBounds, _fillP
        ..blendMode = BlendMode.srcOver
        ..color = withA(_ivory, fade));
      capShadow.paint(canvas, off.translate(1.5 * sc, 2.5 * sc));
      capFill.paint(canvas, off);
      canvas.restore();
    }
  }
}
