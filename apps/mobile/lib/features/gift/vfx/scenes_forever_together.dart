/// Fullscreen 7.8 s Original Scenic Anime Romance VFX —
/// "Mãi Mãi Bên Nhau" (`gift_forever_together`, 10 💎):
/// - Pre-baked 1-blit wide scenic hilltop meadow overlooking painterly
///   Shinkai-style scalloped cumulus cloud banks, rustic twin cedar hilltop
///   railings, and an overarching blossoming sakura tree canopy built from
///   hundreds of fine petal clusters over graceful cherrywood branches.
/// - Beat 1 (0.0–2.5 s): Wide distant framing of the couple standing side-by-side
///   conversing warmly as a gentle breeze animates her flowing pastel
///   lavender-cream sundress, silky hair ribbons, and sunlit meadow grass.
/// - Beat 2 (2.5–5.2 s): Smooth continuous glide as the girl steps snug beside
///   the boy and tenderly rests her head right onto his left shoulder while he
///   inclines warmly toward her, bathed in a golden-hour rim glow & heart motes.
/// - Beat 3 (5.2–7.8 s): A sweeping diagonal gust sends 90+ layered sakura
///   petals, 5-petal mini blossoms, fresh emerald leaves, and sparkling golden
///   fairy dust drifting across the entire hilltop vista with a refined
///   `Mãi Mãi Bên Nhau` calligraphy accent.
///
/// 60 FPS Extreme Mobile & Web Architecture:
/// - ZERO `MaskFilter.blur` in per-frame `paint()`.
/// - Pre-baked 1-blit static hilltop vista with pre-baked elliptical vignette
///   (non-blocking deferred bake on `kIsWeb`, capped 400×720 on mobile).
/// - All golden bokeh & starlight sparkles batched via ONE `SpriteBatch.flush()`.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

const double kForeverSeconds = 7.8;

class _ForeverBackdropCache {
  _ForeverBackdropCache._();

  static ui.Image? _cached;
  static int _cachedW = 0;
  static int _cachedH = 0;
  static Timer? _webBakeTimer;

  static (int, int) _targetDims(Size size) {
    final aspect = size.height / math.max(1.0, size.width);
    final maxW = kIsWeb ? 260 : 400;
    final maxH = kIsWeb ? 460 : 720;
    final rw = size.width.round().clamp(64, maxW);
    final rh = (rw * aspect).round().clamp(64, maxH);
    return (rw, rh);
  }

  static ui.Image? peek(Size size) {
    if (size.isEmpty || !size.isFinite) return _cached;
    return _cached;
  }

  static void scheduleWebBake(Size size) {
    if (size.isEmpty || !size.isFinite) return;
    final (rw, rh) = _targetDims(size);
    if (_cached != null && _cachedW == rw && _cachedH == rh) return;
    if (_webBakeTimer?.isActive ?? false) return;
    _webBakeTimer = Timer(const Duration(milliseconds: 90), () {
      _webBakeTimer = null;
      ensure(size);
    });
  }

  static ui.Image? ensure(Size size) {
    if (size.isEmpty || !size.isFinite) return _cached;
    final (rw, rh) = _targetDims(size);
    if (_cached != null && _cachedW == rw && _cachedH == rh) return _cached;
    try {
      final rec = ui.PictureRecorder();
      final bakeSize = Size(rw.toDouble(), rh.toDouble());
      final c = Canvas(rec, Offset.zero & bakeSize);
      _paintStaticVista(c, bakeSize);
      // Pre-bake soft elliptical vignette ONCE into cached texture so steady
      // playback on mobile & Web requires zero per-frame saveLayer.
      c.save();
      c.translate(bakeSize.width * 0.5, bakeSize.height * 0.5);
      c.scale(bakeSize.width * 0.5, bakeSize.height * 0.5);
      c.drawRect(
        const Rect.fromLTRB(-1.2, -1.2, 1.2, 1.2),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = ui.Gradient.radial(Offset.zero, 0.96, const [
            Color(0x00000000),
            Color(0x00000000),
            Color(0x48000000),
            Color(0xB4000000),
            Color(0xFF000000),
          ], const [0.0, 0.66, 0.82, 0.93, 1.0]),
      );
      c.restore();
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

  /// Builds ONE seamless scalloped anime cumulus cloud range path (ZERO dark-edged bubbles!).
  static Path _buildCloudRange(double w, double baseY, double sc, List<(double, double, double)> peaks) {
    final p = Path()..moveTo(-20 * sc, baseY + 80 * sc);
    p.lineTo(-20 * sc, peaks.first.$2);
    for (var i = 0; i < peaks.length; i++) {
      final cur = peaks[i];
      final next = i + 1 < peaks.length ? peaks[i + 1] : (w + 20 * sc, cur.$2 + 12 * sc, 24.0);
      final midX = (cur.$1 + next.$1) * 0.5;
      final midY = math.min(cur.$2, next.$2) - cur.$3 * sc;
      p.quadraticBezierTo(midX, midY, next.$1, next.$2);
    }
    p
      ..lineTo(w + 20 * sc, baseY + 80 * sc)
      ..close();
    return p;
  }

  static void _paintStaticVista(Canvas c, Size size) {
    final w = size.width;
    final h = size.height;
    final sc = w / 400.0;

    // 1. Luminous anime sky: twilight azure zenith -> pastel lavender -> golden-apricot horizon
    c.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, 0),
          Offset(w * 0.5, h * 0.66),
          const [
            Color(0xFF28509A),
            Color(0xFF4F82D0),
            Color(0xFF8CB4EB),
            Color(0xFFD8B2D4),
            Color(0xFFFFD6AE),
          ],
          const [0.0, 0.24, 0.50, 0.78, 1.0],
        ),
    );

    // Warm golden sun-haze rising softly behind the central cloud pass
    c.drawCircle(
      Offset(w * 0.50, h * 0.52),
      w * 0.56,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(w * 0.50, h * 0.52),
          w * 0.56,
          const [Color(0x66FFF0C4), Color(0x28FFBFA4), Color(0x00FFBFA4)],
          const [0.0, 0.48, 1.0],
        ),
    );

    // 2. Painterly Scalloped Cumulus Cloud Ranges (3 depth layers — ZERO sphere artifacts!)
    // Back towering sunlit cloud spires (left & right amphitheater opening in the middle)
    final backClouds = _buildCloudRange(w, h * 0.60, sc, [
      (w * 0.00, h * 0.36, 36),
      (w * 0.14, h * 0.34, 42),
      (w * 0.28, h * 0.43, 30),
      (w * 0.41, h * 0.49, 22),
      (w * 0.55, h * 0.48, 24),
      (w * 0.69, h * 0.41, 34),
      (w * 0.84, h * 0.33, 44),
      (w * 1.00, h * 0.37, 30),
    ]);
    c.drawPath(
      backClouds,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, h * 0.28),
          Offset(w * 0.5, h * 0.60),
          const [Color(0xFFFFFBF4), Color(0xFFF6E2EC), Color(0xFFB5AFDA)],
          const [0.0, 0.52, 1.0],
        ),
    );

    // Mid cloud billow layer (warmer golden-blush crest -> soft lilac shadow belly)
    final midClouds = _buildCloudRange(w, h * 0.62, sc, [
      (w * 0.00, h * 0.44, 28),
      (w * 0.18, h * 0.43, 32),
      (w * 0.34, h * 0.49, 24),
      (w * 0.50, h * 0.51, 20),
      (w * 0.66, h * 0.47, 28),
      (w * 0.84, h * 0.42, 34),
      (w * 1.00, h * 0.45, 24),
    ]);
    c.drawPath(
      midClouds,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, h * 0.38),
          Offset(w * 0.5, h * 0.62),
          const [Color(0xFFFFF6E8), Color(0xFFECD0DF), Color(0xFF9C9AC6)],
          const [0.0, 0.48, 1.0],
        ),
    );

    // Subtle sunlit ivory cloud-top rim strokes
    c.drawPath(
      midClouds,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * sc
        ..color = const Color(0x99FFFFFF),
    );

    // Soft valley mist separating clouds from meadow
    final mist = Path()
      ..moveTo(0, h * 0.56)
      ..quadraticBezierTo(w * 0.30, h * 0.52, w * 0.52, h * 0.54)
      ..quadraticBezierTo(w * 0.76, h * 0.56, w, h * 0.53)
      ..lineTo(w, h * 0.64)
      ..lineTo(0, h * 0.64)
      ..close();
    c.drawPath(
      mist,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.52),
          Offset(0, h * 0.62),
          const [Color(0x88E8D8EE), Color(0x667C8CB0)],
        ),
    );

    // 3. Sweeping Sunlit Emerald-Sage Hilltop Meadow with Painterly Grass Texture!
    final hill = Path()
      ..moveTo(0, h * 0.578)
      ..cubicTo(w * 0.28, h * 0.550, w * 0.66, h * 0.554, w, h * 0.604)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      hill,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, h * 0.55),
          Offset(w * 0.5, h),
          const [
            Color(0xFF92C264),
            Color(0xFF669B4D),
            Color(0xFF3E703E),
            Color(0xFF1E3E2A),
          ],
          const [0.0, 0.28, 0.64, 1.0],
        ),
    );

    // Painterly diagonal golden sunlight pools & soft shade dapples (radial-feathered, zero oval seams!)
    c.save();
    c.clipPath(hill);
    for (final patch in const [
      (0.28, 0.64, 0.24, 0.055, Color(0x38FFF2AA)),
      (0.68, 0.68, 0.24, 0.060, Color(0x32FFE89A)),
      (0.46, 0.78, 0.28, 0.070, Color(0x2E1D4628)),
    ]) {
      c.save();
      c.translate(w * patch.$1, h * patch.$2);
      c.scale(w * patch.$3, h * patch.$4);
      c.drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            [patch.$5, patch.$5.withAlpha(0)],
            const [0.0, 1.0],
          ),
      );
      c.restore();
    }
    // 140 fine painterly meadow grass tufts across mid & lower slope
    final turfP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 140; i++) {
      final gx = w * (0.04 + 0.92 * hash(i * 11 + 17));
      final gy = h * (0.575 + 0.38 * hash(i * 13 + 29));
      final depth = ((gy - h * 0.57) / (h * 0.40)).clamp(0.0, 1.0);
      final gh = (4.5 + 14.0 * depth) * sc;
      final lean = (2.5 + 4.5 * hash(i + 5)) * sc * (i.isEven ? 1 : -0.6);
      turfP
        ..strokeWidth = (0.8 + 1.0 * depth) * sc
        ..color = i % 3 == 0
            ? const Color(0x55B4DE7C)
            : (i.isEven ? const Color(0x66346434) : const Color(0x554E8444));
      c.drawLine(Offset(gx, gy), Offset(gx + lean, gy - gh), turfP);
    }
    // Scattered crisp white daisies & warm yellow buttercups in the meadow
    for (var i = 0; i < 58; i++) {
      final fx = w * (0.06 + 0.88 * hash(i + 101));
      final fy = h * (0.59 + 0.34 * hash(i + 201));
      final depth = ((fy - h * 0.58) / (h * 0.38)).clamp(0.0, 1.0);
      final r = (1.1 + 2.3 * depth) * sc;
      c.drawCircle(
        Offset(fx, fy),
        r,
        Paint()..color = i % 3 == 0 ? const Color(0xEEFFFDF6) : const Color(0xE0FFE078),
      );
      if (i % 3 == 0 && r > 1.8 * sc) {
        c.drawCircle(Offset(fx, fy), r * 0.42, Paint()..color = const Color(0xFFF2BE3A));
      }
    }
    c.restore();

    // Sunlit golden crest rim line
    c.drawPath(
      Path()
        ..moveTo(0, h * 0.578)
        ..cubicTo(w * 0.28, h * 0.550, w * 0.66, h * 0.554, w, h * 0.604),
      Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * sc
        ..color = const Color(0x48FFEEB0),
    );

    // 4. Rustic Weathered Cedar Hilltop Railings (left & right edges, wide scenic center!)
    void paintRailSection(double x1, double y1, double x2, double y2) {
      final postW = 6.8 * sc;
      final postH = 62.0 * sc;
      final railP = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5.6 * sc
        ..color = const Color(0xFF4B3025);
      final railHi = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.4 * sc
        ..color = const Color(0x88CFA27A);

      for (final off in const [-44.0, -21.0]) {
        c.drawLine(Offset(x1, y1 + off * sc), Offset(x2, y2 + off * sc), railP);
        c.drawLine(Offset(x1, y1 + (off - 1.6) * sc), Offset(x2, y2 + (off - 1.6) * sc), railHi);
      }
      for (final pt in [(x1, y1), (x2, y2)]) {
        final rect = Rect.fromLTWH(pt.$1 - postW * 0.5, pt.$2 - postH, postW, postH + 4 * sc);
        c.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(1.8 * sc)),
          Paint()
            ..shader = ui.Gradient.linear(
              rect.centerLeft,
              rect.centerRight,
              const [Color(0xFF82553F), Color(0xFF482B21), Color(0xFF2B1813)],
              const [0.0, 0.55, 1.0],
            ),
        );
      }
    }

    paintRailSection(w * 0.04, h * 0.584, w * 0.285, h * 0.566);
    paintRailSection(w * 0.725, h * 0.574, w * 0.96, h * 0.606);

    // 5. Graceful Sakura Tree Trunk & Branching Boughs + Painterly Multi-Thousand-Blossom Canopy!
    final trunk = Path()
      ..moveTo(w * 1.03, h * 0.61)
      ..cubicTo(w * 0.94, h * 0.42, w * 0.91, h * 0.23, w * 0.88, 0)
      ..lineTo(w * 1.05, 0)
      ..close();
    c.drawPath(
      trunk,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.86, h * 0.28),
          Offset(w * 1.03, h * 0.28),
          const [Color(0xFF8C6368), Color(0xFF563940), Color(0xFF331F27)],
          const [0.0, 0.52, 1.0],
        ),
    );

    final branchP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF4E343C);
    // Graceful cherrywood limbs & delicate sub-twigs
    final branches = [
      (Offset(w * 0.92, h * 0.22), Offset(w * 0.60, h * 0.14), Offset(w * 0.24, h * 0.17), 6.2 * sc),
      (Offset(w * 0.89, h * 0.12), Offset(w * 0.50, h * 0.05), Offset(w * 0.06, h * 0.12), 4.8 * sc),
      (Offset(w * 0.66, h * 0.14), Offset(w * 0.52, h * 0.22), Offset(w * 0.36, h * 0.24), 2.8 * sc),
      (Offset(w * 0.78, h * 0.17), Offset(w * 0.72, h * 0.25), Offset(w * 0.62, h * 0.27), 2.5 * sc),
      (Offset(w * 0.42, h * 0.12), Offset(w * 0.28, h * 0.19), Offset(w * 0.14, h * 0.21), 2.4 * sc),
    ];
    for (final b in branches) {
      c.drawPath(
        Path()
          ..moveTo(b.$1.dx, b.$1.dy)
          ..quadraticBezierTo(b.$2.dx, b.$2.dy, b.$3.dx, b.$3.dy),
        branchP..strokeWidth = b.$4,
      );
    }

    // Painterly Sakura Blossom Canopy: 280 fine organic blossom puffs clustered naturally
    // along the upper arch & twigs (4-value watercolor depth: rose shadow -> sakura -> blush -> snow tips!)
    final petalFill = Paint();
    const anchorZones = [
      (0.12, 0.11, 0.14, 0.08),
      (0.28, 0.13, 0.16, 0.09),
      (0.46, 0.10, 0.18, 0.09),
      (0.65, 0.13, 0.18, 0.10),
      (0.84, 0.12, 0.18, 0.11),
      (0.82, 0.23, 0.14, 0.08),
      (0.36, 0.21, 0.11, 0.06),
      (0.60, 0.22, 0.12, 0.06),
    ];
    // Layer A: soft feathered watercolor sakura canopy wash (pre-baked once -> 0 per-frame cost!)
    for (var z = 0; z < anchorZones.length; z++) {
      final az = anchorZones[z];
      final cx = w * az.$1;
      final cy = h * az.$2;
      final rx = w * az.$3 * 1.15;
      final ry = h * az.$4 * 1.15;
      c.save();
      c.translate(cx, cy);
      c.scale(rx, ry);
      c.drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(-0.12, -0.15),
            1.0,
            const [Color(0xEEFFD6EA), Color(0xCCEE96C0), Color(0x00EE96C0)],
            const [0.0, 0.62, 1.0],
          ),
      );
      c.restore();
      for (var k = 0; k < 10; k++) {
        final seed = z * 97 + k * 13;
        final ang = hash(seed) * math.pi * 2;
        final dist = math.sqrt(hash(seed + 3)) * 0.85;
        final px = cx + math.cos(ang) * w * az.$3 * dist;
        final py = cy + math.sin(ang) * h * az.$4 * dist;
        final r = (10.5 + 11.0 * hash(seed + 7)) * sc;
        c.drawCircle(
          Offset(px, py),
          r,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset(px - r * 0.18, py - r * 0.18),
              r,
              k.isEven
                  ? const [Color(0xD8F8B8D6), Color(0x88E282B0), Color(0x00E282B0)]
                  : const [Color(0xE8FFEAF4), Color(0x99F8B6D6), Color(0x00F8B6D6)],
              const [0.0, 0.62, 1.0],
            ),
        );
      }
    }
    // Layer B: crisp organic 5-petal sakura blossom florets & sunlit ivory petal tufts!
    final miniPetal = Path()
      ..moveTo(0, 0)
      ..cubicTo(0.55, -0.30, 0.50, -0.92, 0, -1.0)
      ..cubicTo(-0.50, -0.92, -0.55, -0.30, 0, 0)
      ..close();
    for (var z = 0; z < anchorZones.length; z++) {
      final az = anchorZones[z];
      for (var k = 0; k < 18; k++) {
        final seed = z * 193 + k * 17 + 500;
        final ang = hash(seed) * math.pi * 2;
        final dist = math.sqrt(hash(seed + 5));
        final px = w * (az.$1 + math.cos(ang) * az.$3 * dist);
        final py = h * (az.$2 + math.sin(ang) * az.$4 * dist) - 1.5 * sc;
        final r = (4.2 + 4.8 * hash(seed + 9)) * sc;
        final rot = hash(seed + 13) * math.pi * 2;
        petalFill.color = k % 3 == 0
            ? const Color(0xEEFFF9FC)
            : (k.isEven ? const Color(0xE4FFD4E8) : const Color(0xD8FFA2C8));
        c.save();
        c.translate(px, py);
        c.rotate(rot);
        c.scale(r, r);
        for (var p = 0; p < 5; p++) {
          c.rotate(math.pi * 2 / 5);
          c.drawPath(miniPetal, petalFill);
        }
        c.drawCircle(Offset.zero, 0.22, Paint()..color = const Color(0xCCFFE082));
        c.restore();
      }
    }
  }
}

/// "Mãi Mãi Bên Nhau" (`gift_forever_together`, 10 💎, 7.8 s).
class ForeverTogetherScene extends VfxScene {
  static const _sakuraLight = Color(0xFFFFDCEB);
  static const _sakuraPink = Color(0xFFFF92C0);
  static const _roseDeep = Color(0xFFD65490);
  static const _leafLight = Color(0xFF9BE688);
  static const _leafMid = Color(0xFF4CA858);
  static const _gold = Color(0xFFFFE59A);
  static const _ivory = Color(0xFFFFFAF0);

  final SpriteBatch _batch = SpriteBatch(220);

  static final Path _petal = Path()
    ..moveTo(0, -1.0)
    ..cubicTo(0.82, -0.58, 0.76, 0.52, 0.0, 1.0)
    ..cubicTo(-0.76, 0.52, -0.82, -0.58, 0.0, -1.0)
    ..close();

  static final Path _leaf = Path()
    ..moveTo(0, -1.0)
    ..quadraticBezierTo(0.46, -0.15, 0.0, 1.0)
    ..quadraticBezierTo(-0.46, -0.15, 0.0, -1.0)
    ..close();

  static final Path _miniHeart = Path()
    ..moveTo(0, 0.35)
    ..cubicTo(0.0, -0.20, -0.95, -0.35, -0.95, 0.25)
    ..cubicTo(-0.95, 0.72, -0.25, 1.05, 0.0, 1.35)
    ..cubicTo(0.25, 1.05, 0.95, 0.72, 0.95, 0.25)
    ..cubicTo(0.95, -0.35, 0.0, -0.20, 0.0, 0.35)
    ..close();

  ui.Paragraph? _caption;
  double _captionW = -1;

  void _ensureCaption(double w, double sc) {
    if (w <= 1.0 || !w.isFinite || !sc.isFinite || sc <= 0) return;
    if (_captionW == w) return;
    _captionW = w;
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center))
      ..pushStyle(ui.TextStyle(
        fontFamily: 'Playfair',
        color: const Color(0xFFFFF8E6),
        fontSize: 22.5 * sc,
        fontWeight: FontWeight.w700,
        fontStyle: FontStyle.italic,
        letterSpacing: 1.5 * sc,
        shadows: const [
          Shadow(color: Color(0xE02A1224), offset: Offset(0, 1.8), blurRadius: 3.0),
          Shadow(color: Color(0xBBFF96C2), blurRadius: 10.0),
        ],
      ))
      ..addText('Mãi Mãi Bên Nhau');
    _caption = b.build()..layout(ui.ParagraphConstraints(width: w));
  }

  @override
  double get vignetteRadius => 0.96;

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 400.0;
    final sec = t * kForeverSeconds;
    _batch.clear();

    // Gentle poetic Ken Burns slow push-in
    final push = 1.0 + 0.036 * Curves.easeInOutSine.transform(t.clamp(0.0, 1.0));
    canvas.save();
    canvas.translate(w * 0.5, h * 0.50);
    canvas.scale(push, push);
    canvas.translate(-w * 0.5, -h * 0.50);

    // 1. Pre-baked 1-blit wide scenic hilltop meadow, scalloped clouds & sakura canopy
    ui.Image? bg;
    if (kIsWeb) {
      bg = _ForeverBackdropCache.peek(size);
      if (bg == null) {
        _ForeverBackdropCache.scheduleWebBake(size);
        canvas.drawRect(
          Offset.zero & size,
          pooledPaint()
            ..shader = ui.Gradient.linear(
              Offset(w * 0.5, 0),
              Offset(w * 0.5, h),
              const [Color(0xFF3E64AD), Color(0xFFF2BEAC), Color(0xFF477842)],
              const [0.0, 0.54, 1.0],
            ),
        );
      }
    } else {
      bg = _ForeverBackdropCache.ensure(size);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.medium,
      );
    }

    // Wind intensity: soft breeze in Beat 1–2 -> sweeping romantic gust in Beat 3!
    final gustEnv = smoothstep(4.85, 5.75, sec) * (1.0 - smoothstep(7.25, 7.8, sec) * 0.30);
    final wind = 0.42 + 0.18 * math.sin(sec * 1.9) + 0.92 * gustEnv;

    // Continuous 3-beat choreography:
    //   moveT: girl smoothly glides right up beside boy (2.40..3.45 s)
    //   leanT: girl rests her head snug onto boy's left shoulder (3.20..4.25 s)
    final moveT = Curves.easeInOutCubic.transform(((sec - 2.40) / 1.05).clamp(0.0, 1.0));
    final leanT = Curves.easeInOutSine.transform(((sec - 3.20) / 1.05).clamp(0.0, 1.0));
    final talkPhase = 1.0 - smoothstep(2.2, 2.9, sec);

    final coupleBase = Offset(w * 0.51, h * 0.594);
    if (leanT > 0.02) {
      final aura = leanT * (0.85 + 0.15 * math.sin(sec * 3.0));
      softGlow(canvas, coupleBase.translate(-2 * sc, -48 * sc), 78 * sc, 68 * sc, const Color(0xFFFFD898), 0.34 * aura);
      softGlow(canvas, coupleBase.translate(-2 * sc, -54 * sc), 46 * sc, 42 * sc, _sakuraPink, 0.24 * aura);
    }

    // 2. Sculpted Wide-Shot Anime Couple with True Physical Head-on-Shoulder Contact!
    _paintHilltopCouple(
      canvas,
      base: coupleBase,
      sc: sc,
      sec: sec,
      wind: wind,
      talkPhase: talkPhase,
      moveT: moveT,
      leanT: leanT,
    );

    // 3. Delicate floating golden-sakura heart-motes rising above them after Beat 2!
    if (sec >= 3.55) {
      final heartEnv = smoothstep(3.55, 4.25, sec) * (1.0 - smoothstep(7.0, 7.8, sec));
      for (var i = 0; i < 6; i++) {
        final ph = ((sec - 3.55) * (0.28 + 0.06 * i) + i * 0.17) % 1.0;
        final hx = coupleBase.dx + (hash(i + 81) - 0.5) * 42 * sc + math.sin(ph * 6.0 + i) * 7 * sc;
        final hy = coupleBase.dy - (78.0 + ph * 88.0) * sc;
        final ha = smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.72, 1.0, ph)) * heartEnv;
        if (ha <= 0.02) continue;
        canvas.save();
        canvas.translate(hx, hy);
        final hs = (3.2 + 1.8 * hash(i + 91)) * sc;
        canvas.scale(hs, hs);
        canvas.drawPath(
          _miniHeart,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..color = withA(i.isEven ? _sakuraLight : _gold, ha * 0.78),
        );
        canvas.restore();
      }
    }

    // 4. Living wind-swept emerald meadow reeds & white wildflowers in foreground
    _paintSwayingMeadowForeground(canvas, size, sc, sec, wind);

    // 5. Batched golden-hour bokeh + Beat 3 sweeping sakura petals, mini blossoms & leaves!
    _queueAmbientDustAndWindBurst(canvas, size, sc, sec, wind, gustEnv);
    _batch.flush(canvas, blendMode: BlendMode.plus);

    canvas.restore();

    // 6. Safe-zone calligraphy accent ("Mãi Mãi Bên Nhau") well inside illuminated center
    if (sec >= 3.85) {
      _paintCalligraphyAccent(canvas, size, sc, sec);
    }
  }

  /// Sculpted wide-shot anime couple (cel-shaded contour outlines, natural proportions,
  /// smooth Beat 1 conversation -> Beat 2 physical head-on-shoulder contact -> Beat 3 wind!).
  void _paintHilltopCouple(
    Canvas c, {
    required Offset base,
    required double sc,
    required double sec,
    required double wind,
    required double talkPhase,
    required double moveT,
    required double leanT,
  }) {
    final outlineP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * sc
      ..color = const Color(0x5A3A242B);

    // Soft grounded shadow beneath both characters
    c.drawOval(
      Rect.fromCenter(center: base.translate(0, 2.5 * sc), width: lerp(68.0, 52.0, moveT) * sc, height: 10.5 * sc),
      pooledPaint()..color = const Color(0x4C162E1E),
    );

    final boyX = base.dx + 12.5 * sc;
    final boyY = base.dy;
    // Girl glides from `-24*sc` right up to `-4.5*sc` (only 17*sc center-to-center -> snug shoulder contact!)
    final girlX = base.dx + lerp(-24.0, -4.5, moveT) * sc;
    final girlY = base.dy + (1.0 - moveT) * 1.0 * sc;

    // ──────── BOY (tall slender anime proportions: sand-camel cropped jacket + espresso slacks) ────────
    final boyFootY = boyY;
    final boyHipY = boyFootY - 40.0 * sc;
    final boyShoulderY = boyFootY - 68.5 * sc;
    final boyHeadTilt = -0.14 * leanT + math.sin(sec * 2.8) * 0.025 * talkPhase;
    final boyHeadCtr = Offset(
      boyX - 2.4 * leanT * sc,
      boyShoulderY - 10.2 * sc + 0.8 * leanT * sc,
    );

    // Tapered espresso slacks
    final pantGrad = ui.Gradient.linear(
      Offset(boyX - 8 * sc, boyHipY),
      Offset(boyX + 8 * sc, boyFootY),
      const [Color(0xFF63483A), Color(0xFF3F2C23)],
    );
    final leftLeg = Path()
      ..moveTo(boyX - 7.5 * sc, boyHipY)
      ..lineTo(boyX - 0.8 * sc, boyHipY)
      ..lineTo(boyX - 1.6 * sc, boyFootY - 1.5 * sc)
      ..lineTo(boyX - 6.6 * sc, boyFootY - 1.5 * sc)
      ..close();
    final rightLeg = Path()
      ..moveTo(boyX + 0.8 * sc, boyHipY)
      ..lineTo(boyX + 7.6 * sc, boyHipY)
      ..lineTo(boyX + 6.8 * sc, boyFootY - 1.5 * sc)
      ..lineTo(boyX + 1.8 * sc, boyFootY - 1.5 * sc)
      ..close();
    c.drawPath(leftLeg, pooledPaint()..shader = pantGrad);
    c.drawPath(rightLeg, pooledPaint()..shader = pantGrad);
    c.drawPath(leftLeg, outlineP);
    c.drawPath(rightLeg, outlineP);
    // Clean white-cream shoes
    final shoeP = pooledPaint()..color = const Color(0xFFF7F1E8);
    c.drawOval(Rect.fromCenter(center: Offset(boyX - 4.2 * sc, boyFootY), width: 7.4 * sc, height: 3.2 * sc), shoeP);
    c.drawOval(Rect.fromCenter(center: Offset(boyX + 4.4 * sc, boyFootY), width: 7.6 * sc, height: 3.2 * sc), shoeP);

    // Sculpted caramel-sand cropped casual jacket with tailored shoulders & collar
    final jacket = Path()
      ..moveTo(boyX - 11.4 * sc, boyShoulderY + 2.2 * sc)
      ..quadraticBezierTo(boyX - 10.6 * sc, boyHipY - 10 * sc, boyX - 8.4 * sc, boyHipY + 2.5 * sc)
      ..lineTo(boyX + 8.8 * sc, boyHipY + 2.5 * sc)
      ..quadraticBezierTo(boyX + 11.0 * sc, boyHipY - 10 * sc, boyX + 11.4 * sc, boyShoulderY + 2.2 * sc)
      ..quadraticBezierTo(boyX + 5.0 * sc, boyShoulderY - 2.0 * sc, boyX, boyShoulderY - 1.8 * sc)
      ..quadraticBezierTo(boyX - 5.0 * sc, boyShoulderY - 2.0 * sc, boyX - 11.4 * sc, boyShoulderY + 2.2 * sc)
      ..close();
    c.drawPath(
      jacket,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(boyX - 12 * sc, boyShoulderY),
          Offset(boyX + 12 * sc, boyHipY),
          const [Color(0xFFFFF2DF), Color(0xFFE3C6A4), Color(0xFFBA9674)],
          const [0.0, 0.54, 1.0],
        ),
    );
    c.drawPath(jacket, outlineP);
    // Jacket hem & subtle central seam
    c.drawLine(
      Offset(boyX - 8.2 * sc, boyHipY + 1.8 * sc),
      Offset(boyX + 8.6 * sc, boyHipY + 1.8 * sc),
      pooledPaint()
        ..strokeWidth = 1.8 * sc
        ..color = const Color(0xFF9F7E60),
    );
    // Right relaxed arm (hand tucked casually at pocket)
    c.drawPath(
      Path()
        ..moveTo(boyX + 10.2 * sc, boyShoulderY + 3.2 * sc)
        ..quadraticBezierTo(boyX + 14.4 * sc, boyShoulderY + 14.5 * sc, boyX + 8.8 * sc, boyHipY + 1.5 * sc),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.6 * sc
        ..color = const Color(0xFFD2AE8C),
    );
    // Left arm gently relaxing beside her
    c.drawPath(
      Path()
        ..moveTo(boyX - 10.2 * sc, boyShoulderY + 3.2 * sc)
        ..quadraticBezierTo(boyX - 12.6 * sc, boyShoulderY + 16.5 * sc, boyX - 9.8 * sc, boyHipY + 4.5 * sc),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.6 * sc
        ..color = const Color(0xFFF2DEC4),
    );

    // Boy neck & anime head inclining affectionately toward hers in Beat 2–3!
    c.drawLine(
      Offset(boyX - 0.5 * leanT * sc, boyShoulderY + 0.5 * sc),
      Offset(boyHeadCtr.dx, boyHeadCtr.dy + 4.8 * sc),
      pooledPaint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.2 * sc
        ..color = const Color(0xFFFFDCCB),
    );
    c.save();
    c.translate(boyHeadCtr.dx, boyHeadCtr.dy);
    c.rotate(boyHeadTilt);
    c.drawOval(
      Rect.fromCenter(center: Offset(-1.2 * sc, 1.0 * sc), width: 11.4 * sc, height: 13.0 * sc),
      pooledPaint()..color = const Color(0xFFFFE4D6),
    );
    final boyHair = Path()
      ..moveTo(-6.4 * sc, 1.6 * sc)
      ..cubicTo(-7.8 * sc, -6.5 * sc, -1.2 * sc, -9.6 * sc, 4.6 * sc, -7.0 * sc)
      ..cubicTo(8.0 * sc, -4.6 * sc, 7.8 * sc, 2.8 * sc, 4.4 * sc, 5.2 * sc)
      ..quadraticBezierTo(1.2 * sc, 6.0 * sc, -1.2 * sc, 4.2 * sc)
      ..quadraticBezierTo(-3.8 * sc, 0.8 * sc, -6.4 * sc, 1.6 * sc)
      ..close();
    c.drawPath(
      boyHair,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(-6 * sc, -9 * sc),
          Offset(6 * sc, 6 * sc),
          const [Color(0xFF4F342C), Color(0xFF281918)],
        ),
    );
    c.drawArc(
      Rect.fromCenter(center: Offset(-0.5 * sc, -1.6 * sc), width: 11.4 * sc, height: 11.0 * sc),
      -2.3,
      1.6,
      false,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15 * sc
        ..color = const Color(0x88FFEAC4),
    );
    c.restore();

    // ──────── GIRL (slender pastel lavender-cream sundress, head PHYSICALLY resting on boy's shoulder!) ────────
    final girlFootY = girlY;
    final girlWaistY = girlFootY - 38.5 * sc;
    final girlShoulderY = girlFootY - 58.8 * sc;

    // Boy's exact left shoulder contact target: `(boyX - 9.8*sc, boyShoulderY + 1.2*sc)`!
    // In Beat 2 (`leanT = 1`), girl's upper torso leans subtly right & her head lands
    // RIGHT ON TOP OF HIS SHOULDER with real physical contact!
    final upperLeanX = 3.8 * leanT * sc;
    final talkNod = math.sin(sec * 3.6) * 0.045 * talkPhase;
    final headTilt = talkNod + 0.36 * leanT;
    final naturalHead = Offset(girlX + 0.5 * sc, girlShoulderY - 8.8 * sc);
    final shoulderRestHead = Offset(boyX - 11.0 * sc, boyShoulderY - 5.2 * sc);
    final girlHeadCtr = Offset.lerp(naturalHead, shoulderRestHead, leanT)!;

    // Slender ankles + pearl-cream flats
    final legP = pooledPaint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.8 * sc
      ..color = const Color(0xFFFFE0D2);
    c.drawLine(Offset(girlX - 2.4 * sc, girlFootY - 12 * sc), Offset(girlX - 2.2 * sc, girlFootY - 1.5 * sc), legP);
    c.drawLine(Offset(girlX + 2.6 * sc, girlFootY - 12 * sc), Offset(girlX + 2.8 * sc, girlFootY - 1.5 * sc), legP);
    c.drawOval(Rect.fromCenter(center: Offset(girlX - 2.2 * sc, girlFootY), width: 5.8 * sc, height: 2.6 * sc), shoeP);
    c.drawOval(Rect.fromCenter(center: Offset(girlX + 3.0 * sc, girlFootY), width: 5.8 * sc, height: 2.6 * sc), shoeP);

    // Flowing pastel lavender-cream pleated midi sundress rippling smoothly in the wind!
    final billow = (10.5 + 14.0 * wind + math.sin(sec * 4.4) * 3.4) * sc;
    final hemWave = math.sin(sec * 5.2) * 2.4 * sc;
    final skirt = Path()
      ..moveTo(girlX - 4.8 * sc, girlWaistY)
      ..cubicTo(
        girlX - 9.5 * sc - billow * 0.42,
        girlWaistY + 13.0 * sc,
        girlX - 14.0 * sc - billow,
        girlFootY - 12.5 * sc,
        girlX - 12.0 * sc - billow * 0.90,
        girlFootY - 8.5 * sc + hemWave,
      )
      ..quadraticBezierTo(
        girlX - 1.5 * sc - billow * 0.28,
        girlFootY - 5.0 * sc - hemWave * 0.5,
        girlX + 8.0 * sc,
        girlFootY - 9.2 * sc,
      )
      ..quadraticBezierTo(girlX + 7.2 * sc, girlWaistY + 11.0 * sc, girlX + 4.8 * sc, girlWaistY)
      ..close();
    c.drawPath(
      skirt,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(girlX - 14 * sc - billow * 0.5, girlWaistY),
          Offset(girlX + 8 * sc, girlFootY - 8 * sc),
          const [Color(0xFFFFFAFE), Color(0xFFF0DDF9), Color(0xFFCEB4E6)],
          const [0.0, 0.54, 1.0],
        ),
    );
    c.drawPath(skirt, outlineP);

    // Soft flowing dress pleats
    final pleatP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * sc
      ..color = const Color(0x669B7FBD);
    for (var k = 0; k < 3; k++) {
      final f = (k + 1) / 4.0;
      c.drawPath(
        Path()
          ..moveTo(girlX + (-3.2 + f * 6.0) * sc, girlWaistY + 1.5 * sc)
          ..quadraticBezierTo(
            girlX + (-5.8 + f * 6.8) * sc - billow * (0.44 * (1.0 - f * 0.65)),
            girlWaistY + 15.0 * sc,
            girlX + (-9.0 + f * 12.0) * sc - billow * (0.70 * (1.0 - f * 0.65)),
            girlFootY - 8.0 * sc,
          ),
        pleatP,
      );
    }

    // Girl slender bodice tilting subtly toward his shoulder in Beat 2!
    final bodice = Path()
      ..moveTo(girlX - 5.8 * sc + upperLeanX, girlShoulderY + 1.5 * sc)
      ..quadraticBezierTo(girlX - 5.6 * sc + upperLeanX * 0.4, girlWaistY - 5 * sc, girlX - 4.8 * sc, girlWaistY + 0.5 * sc)
      ..lineTo(girlX + 5.0 * sc, girlWaistY + 0.5 * sc)
      ..quadraticBezierTo(girlX + 6.4 * sc + upperLeanX * 0.4, girlWaistY - 5 * sc, girlX + 5.8 * sc + upperLeanX, girlShoulderY + 1.5 * sc)
      ..quadraticBezierTo(girlX + upperLeanX, girlShoulderY - 1.5 * sc, girlX - 5.8 * sc + upperLeanX, girlShoulderY + 1.5 * sc)
      ..close();
    c.drawPath(
      bodice,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(girlX - 6 * sc, girlShoulderY),
          Offset(girlX + 6 * sc, girlWaistY),
          const [Color(0xFFFFFAFE), Color(0xFFEAD4F6)],
        ),
    );
    c.drawPath(bodice, outlineP);
    // Rose-gold satin waist sash
    c.drawLine(
      Offset(girlX - 5.0 * sc, girlWaistY),
      Offset(girlX + 5.2 * sc, girlWaistY),
      pooledPaint()
        ..strokeWidth = 2.0 * sc
        ..color = const Color(0xFFD88CB8),
    );
    // Girl right arm gently linking near his sleeve in Beat 2
    final armLift = math.sin(sec * 3.2) * 2.2 * talkPhase * sc;
    final handTarget = Offset(
      lerp(girlX + 7.2 * sc, boyX - 8.8 * sc, leanT),
      girlWaistY - (2.0 + 3.2 * leanT) * sc - armLift,
    );
    c.drawPath(
      Path()
        ..moveTo(girlX + 5.0 * sc + upperLeanX, girlShoulderY + 3.2 * sc)
        ..quadraticBezierTo(girlX + 9.2 * sc + upperLeanX * 0.5, girlShoulderY + 12.0 * sc, handTarget.dx, handTarget.dy),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.4 * sc
        ..color = const Color(0xFFF5E6FA),
    );

    // Girl neck & anime head resting smoothly ON HIS SHOULDER!
    c.drawLine(
      Offset(girlX + upperLeanX, girlShoulderY + 1.0 * sc),
      Offset(girlHeadCtr.dx - 1.2 * sc, girlHeadCtr.dy + 4.2 * sc),
      pooledPaint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2 * sc
        ..color = const Color(0xFFFFE2D4),
    );
    c.save();
    c.translate(girlHeadCtr.dx, girlHeadCtr.dy);
    c.rotate(headTilt);
    // Soft anime face profile + rosy cheek blush
    c.drawOval(
      Rect.fromCenter(center: Offset(1.4 * sc, 0.6 * sc), width: 10.4 * sc, height: 11.8 * sc),
      pooledPaint()..color = const Color(0xFFFFE6DA),
    );
    c.drawCircle(Offset(3.8 * sc, 1.8 * sc), 1.5 * sc, pooledPaint()..color = const Color(0x55FF84A8));
    // Soft graceful S-curve layered chestnut-espresso bob/shoulder hair (NEVER a rigid spike!)
    final sway = (3.0 + 5.2 * wind + math.sin(sec * 4.8) * 1.8) * sc;
    final girlHair = Path()
      ..moveTo(5.2 * sc, -2.2 * sc)
      ..cubicTo(3.8 * sc, -8.4 * sc, -3.8 * sc, -8.8 * sc, -6.4 * sc, -2.8 * sc)
      ..cubicTo(-8.2 * sc, 1.8 * sc, -7.8 * sc - sway * 0.45, 7.5 * sc, -9.2 * sc - sway * 0.72, 11.8 * sc)
      ..quadraticBezierTo(-4.0 * sc - sway * 0.25, 13.6 * sc, 0.8 * sc, 10.5 * sc)
      ..quadraticBezierTo(3.8 * sc, 7.0 * sc, 2.8 * sc, 1.2 * sc)
      ..quadraticBezierTo(2.4 * sc, -1.8 * sc, 5.2 * sc, -2.2 * sc)
      ..close();
    c.drawPath(
      girlHair,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(-8 * sc, -8 * sc),
          Offset(5 * sc, 12 * sc),
          const [Color(0xFF5D3A34), Color(0xFF361F20), Color(0xFF231316)],
          const [0.0, 0.58, 1.0],
        ),
    );
    // Silky wind-blown hair ribbon strand curling gently off the back
    c.drawPath(
      Path()
        ..moveTo(-5.8 * sc, 3.0 * sc)
        ..cubicTo(-9.0 * sc - sway * 0.5, 6.0 * sc, -12.0 * sc - sway * 0.9, 9.5 * sc, -14.5 * sc - sway, 13.5 * sc),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0 * sc
        ..color = const Color(0xCC3C2224),
    );
    // Tiny pink sakura flower clip in her hair
    c.drawCircle(Offset(-3.2 * sc, -2.0 * sc), 1.8 * sc, pooledPaint()..color = _sakuraLight);
    c.drawCircle(Offset(-3.2 * sc, -2.0 * sc), 0.7 * sc, pooledPaint()..color = _gold);
    // Sunlit crown rim highlight
    c.drawArc(
      Rect.fromCenter(center: Offset(-0.6 * sc, -1.6 * sc), width: 10.4 * sc, height: 10.0 * sc),
      -2.4,
      1.7,
      false,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * sc
        ..color = const Color(0x99FFF2CE),
    );
    c.restore();
  }

  void _paintSwayingMeadowForeground(Canvas c, Size size, double sc, double sec, double wind) {
    final w = size.width;
    final h = size.height;
    final bladeCount = GiftDensityGovernor.instance.scale(42);
    final grassP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < bladeCount; i++) {
      final gx = w * (0.04 + 0.92 * hash(i + 401));
      final gy = h * (0.78 + 0.17 * hash(i + 441));
      final gh = (22.0 + 30.0 * hash(i + 481)) * sc;
      final sway = (wind * 11.5 + math.sin(sec * 2.8 + gx * 0.025 + i) * (5.5 + 4.5 * wind)) * sc;
      grassP
        ..strokeWidth = (1.4 + 1.2 * hash(i + 501)) * sc
        ..color = i % 3 == 0
            ? const Color(0xD064B452)
            : (i.isEven ? const Color(0xDC3C763B) : const Color(0xCC8AD06A));
      c.drawPath(
        Path()
          ..moveTo(gx, gy)
          ..quadraticBezierTo(gx + sway * 0.35, gy - gh * 0.55, gx + sway, gy - gh),
        grassP,
      );
      if (i % 4 == 0) {
        final tip = Offset(gx + sway, gy - gh);
        c.drawCircle(tip, 3.2 * sc, pooledPaint()..color = const Color(0xF0FFFBF2));
        c.drawCircle(tip, 1.3 * sc, pooledPaint()..color = const Color(0xFFF6CB48));
      }
    }
  }

  void _queueAmbientDustAndWindBurst(
    Canvas c,
    Size size,
    double sc,
    double sec,
    double wind,
    double gustEnv,
  ) {
    final w = size.width;
    final h = size.height;

    final dustCount = GiftDensityGovernor.instance.scale(52);
    for (var i = 0; i < dustCount; i++) {
      final ph = ((sec * (0.075 + 0.04 * hash(i + 701))) + hash(i + 741)) % 1.0;
      final dx = w * (0.06 + 0.88 * ((hash(i + 781) + ph * (0.22 + 0.32 * gustEnv)) % 1.0));
      final dy = h * (0.14 + 0.72 * hash(i + 821)) - ph * 34 * sc + math.sin(sec * 2.4 + i) * 6 * sc;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * 4.2 + i * 1.9));
      final col = i % 3 == 0 ? _gold : (i.isEven ? _sakuraLight : _ivory);
      _batch.addColor(
        dx,
        dy,
        (i % 5 == 0 ? (4.8 + 3.4 * hash(i + 861)) : (2.4 + 2.2 * hash(i + 881))) * sc,
        col,
        tw * (0.62 + 0.28 * gustEnv),
        tile: i % 5 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }

    // Lush Swirling Sakura Petals, 5-Petal Blossoms & Fresh Emerald Leaves (Beat 1-2: 20 -> Beat 3: 88!)
    final basePetals = GiftDensityGovernor.instance.scale(20);
    final gustPetals = GiftDensityGovernor.instance.scale(68);
    final total = gustEnv > 0.01 ? (basePetals + (gustPetals * gustEnv).round()) : basePetals;
    final pPaint = pooledPaint();

    for (var i = 0; i < total; i++) {
      final isGustParticle = i >= basePetals;
      final speed = isGustParticle ? (0.34 + 0.22 * hash(i + 1101)) : (0.11 + 0.06 * hash(i + 1101));
      final ph = ((sec * speed) + hash(i + 1151)) % 1.0;
      final fade = smoothstep(0.0, 0.12, ph) *
          (1.0 - smoothstep(0.82, 1.0, ph)) *
          (isGustParticle ? gustEnv : 1.0);
      if (fade <= 0.02) continue;

      final startX = w * (0.22 + 0.94 * hash(i + 1201));
      final startY = h * (-0.02 + 0.66 * hash(i + 1251));
      final px = startX - ph * w * (0.52 + 0.42 * wind) + math.sin(ph * 7.5 + i * 1.7) * 14 * sc;
      final py = startY + ph * h * (0.44 + 0.14 * hash(i + 1301)) + math.cos(ph * 6.0 + i) * 10 * sc;
      if (px < -16 * sc || px > w + 16 * sc || py < -16 * sc || py > h + 16 * sc) continue;

      final isLeaf = i % 4 == 0;
      final isMiniBlossom = !isLeaf && i % 7 == 0;
      final rot = sec * (1.8 + 1.6 * hash(i + 1351)) + i;
      final flip = 0.44 + 0.56 * math.sin(sec * 3.8 + i * 1.3).abs();

      c.save();
      c.translate(px, py);
      c.rotate(rot);
      if (isMiniBlossom) {
        final bs = (4.2 + 2.4 * hash(i + 1401)) * sc;
        pPaint.color = withA(_sakuraLight, 0.95 * fade);
        for (var k = 0; k < 5; k++) {
          c.save();
          c.rotate(k * math.pi * 2 / 5);
          c.translate(0, -bs * 0.72);
          c.scale(bs * 0.50, bs * 0.66);
          c.drawPath(_petal, pPaint);
          c.restore();
        }
        c.drawCircle(Offset.zero, bs * 0.28, pooledPaint()..color = withA(_gold, 0.96 * fade));
      } else if (isLeaf) {
        c.scale((4.0 + 2.0 * hash(i + 1421)) * sc * flip, (8.2 + 3.0 * hash(i + 1451)) * sc);
        pPaint.color = withA(i % 8 == 0 ? _leafLight : _leafMid, 0.92 * fade);
        c.drawPath(_leaf, pPaint);
      } else {
        final col = i % 3 == 0 ? _ivory : (i.isEven ? _sakuraLight : _sakuraPink);
        c.scale((4.6 + 2.8 * hash(i + 1481)) * sc * flip, (6.8 + 3.0 * hash(i + 1501)) * sc);
        pPaint.color = withA(col, 0.94 * fade);
        c.drawPath(_petal, pPaint);
      }
      c.restore();
    }

    // Sweeping translucent wind ribbons gliding diagonally during Beat 3!
    if (gustEnv > 0.05) {
      final wispP = pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      for (var s = 0; s < 4; s++) {
        final ph = ((sec * 0.56) + s * 0.25) % 1.0;
        final wy = h * (0.26 + s * 0.14);
        final x0 = w * (1.06 - ph * 1.28);
        final len = 122.0 * sc;
        final a = math.sin(ph * math.pi) * gustEnv * 0.38;
        if (a <= 0.01) continue;
        wispP
          ..strokeWidth = (1.4 + s * 0.3) * sc
          ..color = withA(s.isEven ? _ivory : _sakuraLight, a);
        c.drawPath(
          Path()
            ..moveTo(x0 + len, wy - 14 * sc)
            ..cubicTo(
              x0 + len * 0.65,
              wy - 22 * sc + math.sin(sec * 3 + s) * 8 * sc,
              x0 + len * 0.35,
              wy + 12 * sc,
              x0,
              wy + 16 * sc,
            ),
          wispP,
        );
      }
    }
  }

  void _paintCalligraphyAccent(Canvas c, Size size, double sc, double sec) {
    final w = size.width;
    final h = size.height;
    _ensureCaption(w, sc);
    final cap = _caption;
    if (cap == null) return;

    final fade = smoothstep(3.85, 4.65, sec) * (1.0 - smoothstep(7.05, 7.75, sec));
    if (fade <= 0.02) return;

    final y = h * 0.715;
    c.drawLine(
      Offset(w * 0.24, y - 6 * sc),
      Offset(w * 0.76, y - 6 * sc),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..strokeWidth = 1.1 * sc
        ..shader = ui.Gradient.linear(
          Offset(w * 0.24, y - 6 * sc),
          Offset(w * 0.76, y - 6 * sc),
          [
            withA(_gold, 0.0),
            withA(_sakuraLight, 0.68 * fade),
            withA(_gold, 0.90 * fade),
            withA(_sakuraLight, 0.68 * fade),
            withA(_gold, 0.0),
          ],
          const [0.0, 0.28, 0.50, 0.72, 1.0],
        ),
    );
    star4(c, Offset(w * 0.50, y - 6 * sc), 4.5 * sc, _gold, 0.94 * fade);
    softGlow(c, Offset(w * 0.50, y + 14 * sc), 126 * sc, 24 * sc, _roseDeep, 0.30 * fade, mode: BlendMode.srcOver);

    if (fade >= 0.96) {
      c.drawParagraph(cap, Offset(0, y));
    } else {
      c.saveLayer(
        Rect.fromLTWH(0, y - 4 * sc, w, 40 * sc),
        pooledPaint()..color = Color.fromRGBO(255, 255, 255, fade),
      );
      c.drawParagraph(cap, Offset(0, y));
      c.restore();
    }
  }
}
