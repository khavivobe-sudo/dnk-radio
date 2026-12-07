import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';

// ───────────────────── BICYCLE (5 s — 10 💎 — Original Anime Couple) ─────────────────────

class _BicycleBackdropCache {
  _BicycleBackdropCache._();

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
      _paintGoldenAvenue(c, bakeSize);
      // Pre-bake soft elliptical vignette ONCE into cached image so steady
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
            Color(0x52000000),
            Color(0xBC000000),
            Color(0xFF000000),
          ], const [0.0, 0.64, 0.80, 0.92, 1.0]),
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

  static void _paintGoldenAvenue(Canvas c, Size size) {
    final w = size.width;
    final h = size.height;
    final sc = w / 400.0;
    final roadY = h * 0.60 + 44 * sc;

    // 1. Warm dreamy golden-hour anime sky wash (peach-amber -> rose-blush -> warm violet zenith)
    c.drawRect(
      Rect.fromLTWH(0, h * 0.14, w, h * 0.66),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w * 0.5, h * 0.14),
          Offset(w * 0.5, roadY + 56 * sc),
          const [
            Color(0x002B1D4A),
            Color(0xAA4D366E),
            Color(0xCCE08E98),
            Color(0xDDFFCA96),
            Color(0xCCFFE4BA),
            Color(0x00241A36),
          ],
          const [0.0, 0.18, 0.46, 0.70, 0.86, 1.0],
        ),
    );

    // 2. Luminous low golden-hour sun disc & soft sunlight haze
    final sunCtr = Offset(w * 0.74, roadY - 122 * sc);
    c.drawCircle(
      sunCtr,
      118 * sc,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          sunCtr,
          118 * sc,
          const [Color(0x99FFF8DC), Color(0x44FFBE78), Color(0x00FFBE78)],
          const [0.0, 0.45, 1.0],
        ),
    );
    c.drawCircle(sunCtr, 22 * sc, Paint()..color = const Color(0xE8FFF9E6));

    // 3. Soft painterly golden-hour boulevard treeline ridge (scalloped silhouette, zero circles!)
    final ridge = Path()..moveTo(0, roadY + 2 * sc);
    ridge.lineTo(0, roadY - 52 * sc);
    const ridgePeaks = [
      (0.10, 68.0),
      (0.24, 58.0),
      (0.38, 72.0),
      (0.52, 54.0),
      (0.68, 66.0),
      (0.84, 76.0),
      (1.00, 56.0),
    ];
    for (var i = 0; i < ridgePeaks.length; i++) {
      final prevX = i == 0 ? 0.0 : w * ridgePeaks[i - 1].$1;
      final curX = w * ridgePeaks[i].$1;
      final midX = (prevX + curX) * 0.5;
      final peakY = roadY - ridgePeaks[i].$2 * sc;
      ridge.quadraticBezierTo(midX, peakY - 12 * sc, curX, peakY + 10 * sc);
    }
    ridge
      ..lineTo(w, roadY + 2 * sc)
      ..close();
    c.drawPath(
      ridge,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, roadY - 82 * sc),
          Offset(0, roadY + 2 * sc),
          const [Color(0x988C5C6E), Color(0xB84A324C)],
        ),
    );

    // 4. Sunlit golden-rose tree-lined promenade & shimmering sunset curb
    c.drawRect(
      Rect.fromLTWH(0, roadY - 10 * sc, w, 78 * sc),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, roadY - 10 * sc),
          Offset(0, roadY + 68 * sc),
          const [
            Color(0x002E213C),
            Color(0xB83C2B48),
            Color(0xAA4B3552),
            Color(0x0021162C),
          ],
          const [0.0, 0.24, 0.72, 1.0],
        ),
    );
    c.drawLine(
      Offset(w * 0.04, roadY - 2 * sc),
      Offset(w * 0.96, roadY - 2 * sc),
      Paint()
        ..blendMode = BlendMode.plus
        ..strokeWidth = 1.6 * sc
        ..shader = ui.Gradient.linear(
          Offset(w * 0.04, 0),
          Offset(w * 0.96, 0),
          const [Color(0x00FFE4A0), Color(0x66FFE4A0), Color(0x88FFF6D4), Color(0x00FFE4A0)],
          const [0.0, 0.35, 0.72, 1.0],
        ),
    );
  }
}

/// 100% Original Romantic Golden-Hour Anime Couple Bicycle VFX —
/// "Xe Đạp" (10 💎, 5.0 s):
/// - **Boy (front, pedaling)**: Stylish modern casual anime boy (soft oatmeal
///   cardigan over pale sky-blue tee, navy-charcoal trousers, white sneakers —
///   ZERO military/soldier uniform!), wind-swept chestnut hair, smiling side
///   profile, genuine 2-bone analytical IK pedaling legs.
/// - **Girl (rear seat, leaning on his shoulder)**: Lovely anime girl in a
///   flowing pastel blush-white sundress with long silky dark hair trailing in
///   the breeze, blissful closed-crescent smiling eyes, head resting warmly on
///   his shoulder, cradling a vibrant blooming bouquet of roses, peach peonies,
///   and white daisies with fluttering satin ribbons!
/// - **Vintage Mint & Brushed Rose-Gold City Bicycle**: Spinning 16-spoke
///   wheels, curved fenders, glowing headlamp, woven honey-wicker front basket
///   brimming with wildflowers, gliding along a golden-hour tree-lined avenue!
///
/// 60 FPS Extreme Mobile & Web Contract:
/// - ZERO `MaskFilter.blur`, pre-baked 1-blit avenue backdrop, hoisted static
///   paths, ONE `SpriteBatch.flush()` (`drawRawAtlas`) for golden bokeh & motes.
class BicycleScene extends VfxScene {
  static const _mint = Color(0xFF8BEAD0);
  static const _mintDeep = Color(0xFF4FB89E);
  static const _roseGold = Color(0xFFF3B396);
  static const _pink = Color(0xFFFF96C2);
  static const _sakura = Color(0xFFFFD4E6);
  static const _gold = Color(0xFFFFE59E);
  static const _amber = Color(0xFFFFB24A);
  static const _ivory = Color(0xFFFFFAF0);

  final SpriteBatch _batch = SpriteBatch(200);

  static final Path _petal = Path()
    ..moveTo(0, -6.2)
    ..cubicTo(5.0, -3.4, 4.6, 3.0, 0, 6.5)
    ..cubicTo(-4.6, 3.0, -5.0, -3.4, 0, -6.2)
    ..close();

  static final Path _noteSingle = Path()
    ..addOval(const Rect.fromLTWH(-4.8, 1.5, 5.4, 4.0))
    ..moveTo(0.2, 3.0)
    ..lineTo(0.2, -9.5)
    ..quadraticBezierTo(6.2, -8.5, 5.2, -3.2)
    ..quadraticBezierTo(4.0, -5.8, 1.5, -6.4)
    ..lineTo(1.5, 3.0)
    ..close();

  static final Path _noteBeamed = Path()
    ..addOval(const Rect.fromLTWH(-7.2, 2.2, 5.0, 3.8))
    ..addOval(const Rect.fromLTWH(2.2, 0.8, 5.0, 3.8))
    ..moveTo(-2.6, 3.8)
    ..lineTo(-2.6, -8.2)
    ..lineTo(7.0, -10.0)
    ..lineTo(7.0, 2.2)
    ..lineTo(5.6, 2.2)
    ..lineTo(5.6, -7.2)
    ..lineTo(-1.2, -5.6)
    ..lineTo(-1.2, 3.8)
    ..close();

  @override
  double get vignetteRadius => 0.96;

  Offset _pos(double t, Size s) {
    final eased = lerp(t, smoothstep(0.0, 1.0, t), 0.24);
    final sc = s.width / 400.0;
    return Offset(
      lerp(s.width * 0.14, s.width * 0.86, eased),
      s.height * 0.60 + math.sin(eased * math.pi * 6.0) * 2.6 * sc,
    );
  }

  /// Analytical 2-bone knee solver for smooth realistic cycling cadence.
  static Offset _solveKnee(Offset hip, Offset foot, double thigh, double shin) {
    final dVec = foot - hip;
    final dist = dVec.distance.clamp(4.0, (thigh + shin) * 0.985);
    final ux = dVec.dx / math.max(1e-4, dVec.distance);
    final uy = dVec.dy / math.max(1e-4, dVec.distance);
    final a = ((thigh * thigh - shin * shin + dist * dist) / (2.0 * dist)).clamp(0.0, thigh);
    final h = math.sqrt(math.max(0.0, thigh * thigh - a * a));
    final px = hip.dx + ux * a;
    final py = hip.dy + uy * a;
    // Choose the forward-bending (+x) knee candidate (rider faces right)
    final c1 = Offset(px - uy * h, py + ux * h);
    final c2 = Offset(px + uy * h, py - ux * h);
    return c1.dx >= c2.dx ? c1 : c2;
  }

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 400.0;
    final pos = _pos(t, size);
    final roadY = h * 0.60 + 44 * sc;

    _batch.clear();

    // 1. Pre-baked 1-blit Golden-Hour Avenue Backdrop
    ui.Image? bg;
    if (kIsWeb) {
      bg = _BicycleBackdropCache.peek(size);
      if (bg == null) {
        _BicycleBackdropCache.scheduleWebBake(size);
        softGlow(canvas, Offset(w * 0.5, roadY - 40 * sc), w * 0.52, h * 0.22, _amber, 0.22);
      }
    } else {
      bg = _BicycleBackdropCache.ensure(size);
    }
    if (bg != null) {
      canvas.drawImageRect(
        bg,
        Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
        Offset.zero & size,
        pooledPaint()..filterQuality = FilterQuality.medium,
      );
    }

    // 2. Smooth Parallax Golden-Hour Avenue Trees (organic branching crowns, zero lollipops!),
    //    Diagonal Sunbeams & Vintage Streetlamps
    final scroll = t * w * 0.68;
    for (var i = 0; i < 4; i++) {
      final tx = ((i * w * 0.34 + w * 0.14 - scroll * 0.58) % (w * 1.36)) - w * 0.16;
      if (tx < -60 * sc || tx > w + 60 * sc) continue;
      // Soft diagonal golden sunbeam slicing past tree canopies
      final beam = Path()
        ..moveTo(tx + 28 * sc, roadY - 190 * sc)
        ..lineTo(tx + 62 * sc, roadY - 190 * sc)
        ..lineTo(tx - 16 * sc, roadY + 18 * sc)
        ..lineTo(tx - 48 * sc, roadY + 18 * sc)
        ..close();
      canvas.drawPath(
        beam,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(tx + 40 * sc, roadY - 190 * sc),
            Offset(tx - 24 * sc, roadY + 18 * sc),
            const [Color(0x00FFE8AA), Color(0x1FFFE29A), Color(0x00FFE8AA)],
            const [0.0, 0.45, 1.0],
          ),
      );
      // Graceful tapered boulevard tree trunk + forked limbs
      final trunkP = pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x96442C3E);
      canvas.drawPath(
        Path()
          ..moveTo(tx, roadY + 2 * sc)
          ..quadraticBezierTo(tx - 3 * sc, roadY - 68 * sc, tx + 2 * sc, roadY - 132 * sc),
        trunkP..strokeWidth = 4.6 * sc,
      );
      canvas.drawLine(Offset(tx, roadY - 96 * sc), Offset(tx - 18 * sc, roadY - 126 * sc), trunkP..strokeWidth = 2.4 * sc);
      canvas.drawLine(Offset(tx + 1 * sc, roadY - 104 * sc), Offset(tx + 22 * sc, roadY - 130 * sc), trunkP..strokeWidth = 2.2 * sc);

      // Organic scalloped anime autumn-blossom canopy cloud (zero flat lollipop circles!)
      final canopy = Path()
        ..moveTo(tx - 36 * sc, roadY - 124 * sc)
        ..quadraticBezierTo(tx - 42 * sc, roadY - 154 * sc, tx - 16 * sc, roadY - 160 * sc)
        ..quadraticBezierTo(tx + 2 * sc, roadY - 178 * sc, tx + 22 * sc, roadY - 158 * sc)
        ..quadraticBezierTo(tx + 44 * sc, roadY - 150 * sc, tx + 34 * sc, roadY - 126 * sc)
        ..quadraticBezierTo(tx, roadY - 116 * sc, tx - 36 * sc, roadY - 124 * sc)
        ..close();
      canvas.drawPath(
        canopy,
        pooledPaint()
          ..shader = ui.Gradient.linear(
            Offset(tx, roadY - 176 * sc),
            Offset(tx, roadY - 118 * sc),
            const [Color(0xA8C87A8E), Color(0x946E4460), Color(0x88422A44)],
            const [0.0, 0.55, 1.0],
          ),
      );
      // Warm backlit golden-hour streetlamp lantern beside every second tree
      if (i.isEven) {
        final lx = tx + 46 * sc;
        final globe = Offset(lx + 8 * sc, roadY - 114 * sc);
        canvas.drawLine(
          Offset(lx, roadY + 2 * sc),
          Offset(lx, roadY - 118 * sc),
          pooledPaint()
            ..strokeWidth = 1.9 * sc
            ..color = const Color(0xA43E2E4D),
        );
        canvas.drawCircle(globe, 3.6 * sc, pooledPaint()..color = _ivory);
        _batch.addColor(globe.dx, globe.dy, 22 * sc, _amber, 0.46);
        _batch.addColor(globe.dx, globe.dy, 7.5 * sc, _ivory, 0.72, tile: VfxGlowSprites.tileStar);
      }
    }

    // 3. Batched Golden-Hour Bokeh Sparkles & Slipstream Stardust
    final nDust = GiftDensityGovernor.instance.scale(64);
    for (var i = 0; i < nDust; i++) {
      final birth = t - (i / nDust) * 0.44;
      final age = (t - birth) / 0.44;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final drift = Offset(
        (hash(i) - 0.5) * 22 * age * sc,
        (hash(i + 31) - 0.4) * 34 * age * sc + 10 * sc,
      );
      final o = b.translate(-38 * sc, 4 * sc) + drift;
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 34 + i * 2.1));
      final col = i % 3 == 0 ? _gold : (i % 3 == 1 ? _sakura : _mint);
      _batch.addColor(
        o.dx,
        o.dy,
        (i % 4 == 0 ? (4.8 + 3.8 * hash(i + 7)) : (2.2 + 2.2 * hash(i + 3))) * sc,
        col,
        (1.0 - age) * tw * 0.88,
        tile: i % 4 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileRadial,
      );
    }

    // 4. Drifting Blossom Petals from the Girl's Bouquet & Avenue Trees!
    final nPetals = GiftDensityGovernor.instance.scale(26);
    for (var p = 0; p < nPetals; p++) {
      final birth = t - ((p / nPetals) * 0.46 + 0.01);
      final age = (t - birth) / 0.46;
      if (age < 0 || age > 1 || birth < 0) continue;
      final b = _pos(birth, size);
      final isCanopy = p % 3 == 0;
      final px = isCanopy
          ? w * (0.14 + 0.78 * hash(p + 120)) - age * 115 * sc + math.sin(age * 8 + p) * 10 * sc
          : b.dx + (-16 - age * 145) * sc + math.sin(age * 9 + p) * 7 * sc;
      final py = isCanopy
          ? roadY - (140 - age * 145) * sc + math.cos(age * 9 + p) * 8 * sc
          : b.dy + (-46 + age * 52) * sc + math.cos(age * 11 + p) * 8 * sc;
      final fade = smoothstep(0.0, 0.14, age) * (1.0 - smoothstep(0.72, 1.0, age));
      if (fade <= 0.02) continue;
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(age * 7.2 + p * 1.4);
      canvas.scale(sc * 0.92, sc * 0.92 * (0.45 + 0.55 * math.sin(t * 15 + p).abs()));
      canvas.drawPath(
        _petal,
        pooledPaint()
          ..color = withA(isCanopy ? _gold : (p.isEven ? _sakura : _pink), fade * 0.90),
      );
      canvas.restore();
    }

    // 5. Floating Romantic Musical Notes (♪ ♫) trailing behind the couple!
    for (var m = 0; m < 6; m++) {
      final ph = ((t * 1.35) + m / 6.0) % 1.0;
      final b = _pos((t - ph * 0.24).clamp(0.0, 1.0), size);
      final nx = b.dx - (26 + ph * 86) * sc + math.sin(ph * 7.5 + m) * 7 * sc;
      final ny = b.dy - (62 + ph * 56) * sc + math.cos(ph * 6.0 + m) * 5 * sc;
      final fade = smoothstep(0.0, 0.18, ph) * (1.0 - smoothstep(0.74, 1.0, ph));
      if (fade <= 0.02) continue;
      final col = m.isEven ? _gold : _sakura;
      _batch.addColor(nx, ny, 9.0 * sc, col, fade * 0.38);
      canvas.save();
      canvas.translate(nx, ny);
      canvas.rotate(math.sin(t * 9 + m) * 0.18);
      final ns = (0.76 + 0.24 * math.sin(ph * math.pi)) * sc;
      canvas.scale(ns, ns);
      canvas.drawPath(
        m % 3 == 0 ? _noteBeamed : _noteSingle,
        pooledPaint()..color = withA(col, fade * 0.94),
      );
      canvas.restore();
    }

    // Soft golden sunset shadow & glow beneath bicycle wheels
    canvas.drawOval(
      Rect.fromCenter(center: pos.translate(0, 40 * sc), width: 146 * sc, height: 14 * sc),
      pooledPaint()..color = const Color(0x52160D20),
    );
    softGlow(canvas, pos.translate(0, 40 * sc), 94 * sc, 13 * sc, _amber, 0.36);
    softGlow(canvas, pos.translate(0, -24 * sc), 116 * sc, 82 * sc, _pink, 0.16);

    // Flush ALL golden bokeh, lamp halos & music glows in ONE drawRawAtlas!
    _batch.flush(canvas, blendMode: BlendMode.plus);

    // 6. Hero Vintage Mint & Rose-Gold Bicycle + Original Anime Couple!
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.scale(sc * 1.34);
    _paintAnimeCoupleOnBicycle(canvas, t);
    canvas.restore();
  }

  void _paintAnimeCoupleOnBicycle(Canvas c, double t) {
    // Local bicycle coordinates (origin between hubs, +x = riding right, +y = down)
    const rw = Offset(-44, 0);
    const fw = Offset(44, 0);
    const bb = Offset(-3, 3);
    const seatPost = Offset(-13, -34);
    const headTube = Offset(30, -35);
    const rackTop = Offset(-38, -26);
    const r = 29.0;
    final spin = t * math.pi * 2 * 8.8;
    final ca = spin * 0.52;
    final bob = math.sin(ca * 2) * 1.1;

    Paint stroke(double w, Color col, double a, {BlendMode mode = BlendMode.srcOver}) =>
        pooledPaint()
          ..blendMode = mode
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w
          ..color = withA(col, a);

    // 1. Warm golden vintage headlamp beam
    final lamp = Offset(headTube.dx + 8, headTube.dy - 3);
    final beam = Path()
      ..moveTo(lamp.dx, lamp.dy - 2.5)
      ..lineTo(lamp.dx + 104, lamp.dy - 22)
      ..lineTo(lamp.dx + 104, lamp.dy + 28)
      ..lineTo(lamp.dx, lamp.dy + 2.5)
      ..close();
    c.drawPath(
      beam,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          lamp,
          lamp.translate(104, 4),
          [withA(_ivory, 0.42), withA(_gold, 0.18), withA(_gold, 0.0)],
          const [0.0, 0.48, 1.0],
        ),
    );
    glowDot(c, lamp, 3.2, _ivory, 0.96);

    // 2. Boy's FAR pedaling leg (behind bicycle frame for genuine 3D depth)
    final pFar = bb + Offset(math.cos(ca + math.pi), math.sin(ca + math.pi)) * 9.5;
    final pNear = bb + Offset(math.cos(ca), math.sin(ca)) * 9.5;
    final boyHip = Offset(seatPost.dx + 1.5, seatPost.dy - 5.5 + bob);
    final kneeFar = _solveKnee(boyHip, pFar, 25.0, 24.5);
    c.drawPath(
      Path()
        ..moveTo(boyHip.dx, boyHip.dy)
        ..lineTo(kneeFar.dx, kneeFar.dy)
        ..lineTo(pFar.dx, pFar.dy),
      stroke(6.4, const Color(0xFF1F2B46), 0.95), // dark navy casual trousers
    );
    // Far white casual sneaker
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: pFar.translate(3.0, 1.0), width: 11.0, height: 5.0),
        const Radius.circular(2.5),
      ),
      pooledPaint()..color = const Color(0xFFDDE2EC),
    );

    // 3. Detailed 16-spoke spinning wheels + dark tires + curved mint fenders
    final wheels = Path()
      ..addOval(Rect.fromCircle(center: rw, radius: r))
      ..addOval(Rect.fromCircle(center: fw, radius: r));
    c.drawPath(wheels, stroke(5.0, const Color(0xFF282032), 0.96)); // rubber tire
    c.drawPath(
      Path()
        ..addOval(Rect.fromCircle(center: rw, radius: r - 2.4))
        ..addOval(Rect.fromCircle(center: fw, radius: r - 2.4)),
      stroke(1.9, _roseGold, 0.94), // brushed rose-gold alloy rim
    );
    final sp = Path();
    for (final hub in [rw, fw]) {
      for (var i = 0; i < 16; i++) {
        final a = spin + i * math.pi * 2 / 16;
        sp.moveTo(hub.dx + math.cos(a) * 3.5, hub.dy + math.sin(a) * 3.5);
        sp.lineTo(hub.dx + math.cos(a) * (r - 3.2), hub.dy + math.sin(a) * (r - 3.2));
      }
    }
    c.drawPath(sp, stroke(0.75, const Color(0xFFDCEBF0), 0.72));
    // Curved pastel mint mudguard fenders over both wheels
    c.drawArc(
      Rect.fromCircle(center: rw, radius: r + 3.2),
      -math.pi * 0.90,
      math.pi * 0.78,
      false,
      stroke(3.8, _mint, 0.98),
    );
    c.drawArc(
      Rect.fromCircle(center: fw, radius: r + 3.2),
      -math.pi * 0.85,
      math.pi * 0.68,
      false,
      stroke(3.8, _mint, 0.98),
    );
    // Wheel hubs
    c.drawCircle(rw, 4.2, pooledPaint()..color = _roseGold);
    c.drawCircle(fw, 4.2, pooledPaint()..color = _roseGold);

    // 4. Sleek Mint-Jade & Brushed Rose-Gold Vintage City Bicycle Frame + Rear Rack
    final frame = Path()
      ..moveTo(rw.dx, rw.dy)
      ..lineTo(bb.dx, bb.dy)
      ..lineTo(seatPost.dx, seatPost.dy)
      ..lineTo(rw.dx, rw.dy)
      // Step-through swan-neck down tube
      ..moveTo(seatPost.dx + 1, seatPost.dy + 8)
      ..quadraticBezierTo(6, -10, headTube.dx, headTube.dy + 4)
      ..moveTo(headTube.dx, headTube.dy)
      ..lineTo(bb.dx, bb.dy)
      // Front fork + rear passenger carrier rack
      ..moveTo(headTube.dx, headTube.dy)
      ..lineTo(fw.dx, fw.dy)
      ..moveTo(rw.dx, rw.dy)
      ..lineTo(rackTop.dx - 8, rackTop.dy)
      ..moveTo(seatPost.dx - 1, seatPost.dy + 10)
      ..lineTo(rackTop.dx - 14, rackTop.dy);
    c.drawPath(frame, stroke(4.4, _mintDeep, 1.0));
    c.drawPath(frame.shift(const Offset(-0.6, -0.9)), stroke(2.0, _mint, 0.95));

    // Brushed rose-gold chain guard + crank hub
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-44, -2.5, 4, 8.5),
        const Radius.circular(5.5),
      ),
      pooledPaint()
        ..shader = ui.Gradient.linear(
          const Offset(-44, -2),
          const Offset(4, 8),
          [_roseGold, const Color(0xFFD6866D)],
        ),
    );
    // Rose-gold handlebars + leather saddle + rear passenger cushion
    c.drawPath(
      Path()
        ..moveTo(headTube.dx - 1, headTube.dy - 11)
        ..lineTo(headTube.dx + 1.5, headTube.dy + 2)
        ..moveTo(headTube.dx - 9, headTube.dy - 10)
        ..quadraticBezierTo(headTube.dx - 1, headTube.dy - 13, headTube.dx + 5, headTube.dy - 10),
      stroke(2.8, _roseGold, 0.98),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: seatPost.translate(-1, -1.5), width: 17, height: 6),
        const Radius.circular(3.0),
      ),
      pooledPaint()..color = const Color(0xFF4F342C),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rackTop.dx - 15, rackTop.dy - 2.5, 32, 5.2),
        const Radius.circular(2.6),
      ),
      pooledPaint()..color = _roseGold,
    );

    // 5. Front Honey-Wicker Basket brimming with fresh wildflowers!
    final basket = RRect.fromRectAndRadius(
      const Rect.fromLTWH(36, -34, 22, 14),
      const Radius.circular(3.2),
    );
    c.drawRRect(
      basket,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          const Offset(36, -34),
          const Offset(58, -20),
          const [Color(0xFFE0A868), Color(0xFF9C6634)],
        ),
    );
    c.drawRRect(basket, stroke(1.5, _gold, 0.92));
    for (var i = 0; i < 3; i++) {
      c.drawLine(Offset(41.5 + i * 5.2, -34), Offset(41.5 + i * 5.2, -20), stroke(0.75, const Color(0xFF7D4C24), 0.7));
    }
    c.drawLine(const Offset(36, -27), const Offset(58, -27), stroke(0.75, const Color(0xFF7D4C24), 0.65));
    // Mini wildflowers peeking over basket rim
    const basketFlowers = [
      (40.0, -35.8, 3.0, Color(0xFFFF88B8)),
      (45.5, -37.2, 3.3, Color(0xFFFFD466)),
      (51.5, -36.5, 3.1, Color(0xFFFFF5E8)),
      (55.5, -34.8, 2.7, Color(0xFFFF6E9C)),
    ];
    for (final bf in basketFlowers) {
      c.drawCircle(Offset(bf.$1, bf.$2), bf.$3, pooledPaint()..color = bf.$4);
      c.drawCircle(Offset(bf.$1, bf.$2), bf.$3 * 0.35, pooledPaint()..color = _amber);
    }

    // 6. GIRL ON REAR RACK — Tenderly Leaning Head on Boy's Shoulder & Hugging a Bouquet!
    final girlSeat = Offset(rackTop.dx + 4, rackTop.dy - 3 + bob * 0.85);
    final dressWave = math.sin(t * 24) * 3.8;
    final hairWave1 = math.sin(t * 26) * 4.2;
    final hairWave2 = math.cos(t * 21) * 5.6;

    // Girl's graceful side-saddle swinging lower legs & pearl-cream Mary-Jane flats
    final footSwing = math.sin(t * 14) * 2.2;
    c.drawLine(
      girlSeat.translate(2, 16),
      girlSeat.translate(-3 + footSwing, 34),
      stroke(4.2, const Color(0xFFFFDFD0), 0.98),
    );
    c.drawLine(
      girlSeat.translate(7, 16),
      girlSeat.translate(4 - footSwing * 0.7, 35),
      stroke(4.4, const Color(0xFFFFE5D8), 0.98),
    );
    c.drawOval(
      Rect.fromCenter(center: girlSeat.translate(-1 + footSwing, 36.2), width: 8.8, height: 4.2),
      pooledPaint()..color = const Color(0xFFFFF4FA),
    );
    c.drawOval(
      Rect.fromCenter(center: girlSeat.translate(6 - footSwing * 0.7, 37.2), width: 8.8, height: 4.2),
      pooledPaint()..color = const Color(0xFFFFF4FA),
    );

    // Girl's flowing pastel blush-white chiffon sundress skirt billowing gracefully!
    final girlShoulder = Offset(girlSeat.dx + 12.0, girlSeat.dy - 26.0);
    final dressSkirt = Path()
      ..moveTo(girlSeat.dx - 4, girlSeat.dy - 8)
      ..cubicTo(
        girlSeat.dx - 16 - dressWave * 0.6,
        girlSeat.dy + 4,
        girlSeat.dx - 20 - dressWave,
        girlSeat.dy + 17,
        girlSeat.dx - 12 - dressWave * 0.8,
        girlSeat.dy + 21,
      )
      ..quadraticBezierTo(girlSeat.dx + 4, girlSeat.dy + 24, girlSeat.dx + 14, girlSeat.dy + 17)
      ..quadraticBezierTo(girlSeat.dx + 14, girlSeat.dy + 4, girlSeat.dx + 10, girlSeat.dy - 8)
      ..close();
    c.drawPath(
      dressSkirt,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          girlSeat.translate(-14, -6),
          girlSeat.translate(14, 22),
          const [Color(0xFFFFFAFD), Color(0xFFFFDCEB), Color(0xFFF5B6D2)],
          const [0.0, 0.55, 1.0],
        ),
    );
    // Soft ruffled hem highlight
    c.drawPath(
      Path()
        ..moveTo(girlSeat.dx - 12 - dressWave * 0.8, girlSeat.dy + 20.5)
        ..quadraticBezierTo(girlSeat.dx + 4, girlSeat.dy + 23.5, girlSeat.dx + 14, girlSeat.dy + 16.5),
      stroke(1.5, _ivory, 0.90),
    );

    // Girl's bodice leaning gently forward toward boy's back
    final girlTorso = Path()
      ..moveTo(girlShoulder.dx - 6, girlShoulder.dy)
      ..lineTo(girlSeat.dx - 3, girlSeat.dy - 4)
      ..lineTo(girlSeat.dx + 9, girlSeat.dy - 4)
      ..lineTo(girlShoulder.dx + 6.5, girlShoulder.dy + 2)
      ..close();
    c.drawPath(
      girlTorso,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          girlShoulder,
          girlSeat,
          const [Color(0xFFFFD0E4), Color(0xFFFFEEF6)],
        ),
    );

    // Girl's long silky dark-espresso hair streaming in multi-strand S-waves behind her!
    final girlHead = Offset(girlShoulder.dx + 10.0, girlShoulder.dy - 7.0);
    final longHair = Path()
      ..moveTo(girlHead.dx - 2, girlHead.dy - 6)
      ..cubicTo(
        girlHead.dx - 16,
        girlHead.dy - 6 + hairWave1 * 0.4,
        girlHead.dx - 28,
        girlHead.dy + 5 - hairWave1 * 0.4,
        girlHead.dx - 40,
        girlHead.dy + 13 + hairWave2 * 0.6,
      )
      ..quadraticBezierTo(
        girlHead.dx - 26,
        girlHead.dy + 20 + hairWave1 * 0.45,
        girlHead.dx - 11,
        girlHead.dy + 14,
      )
      ..quadraticBezierTo(girlHead.dx - 3, girlHead.dy + 9, girlHead.dx + 2, girlHead.dy + 2)
      ..close();
    c.drawPath(
      longHair,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          girlHead.translate(-38, 10),
          girlHead.translate(2, -6),
          const [Color(0xFF28182C), Color(0xFF442838), Color(0xFF221324)],
          const [0.0, 0.55, 1.0],
        ),
    );
    // Wispy trailing ribbon strands catching golden sunset rim light
    c.drawPath(
      Path()
        ..moveTo(girlHead.dx - 8, girlHead.dy + 2)
        ..cubicTo(girlHead.dx - 22, girlHead.dy + 6 + hairWave1 * 0.3, girlHead.dx - 34, girlHead.dy + 10 - hairWave1 * 0.3, girlHead.dx - 44, girlHead.dy + 16 + hairWave2 * 0.5),
      stroke(1.4, const Color(0x88FFE6BE), 0.72),
    );

    // 7. BOY (FRONT SEAT — Stylish Modern Casual Anime Style, ZERO military elements!)
    final boyShoulder = Offset(seatPost.dx + 11.0, seatPost.dy - 29.0 + bob);
    final boyHead = Offset(boyShoulder.dx + 4.5, boyShoulder.dy - 11.5);
    final hands = Offset(headTube.dx - 5.5, headTube.dy - 10.5);

    // Boy's stylish cream-oatmeal cardigan / overshirt over a pale sky-blue tee!
    final boyTorso = Path()
      ..moveTo(boyShoulder.dx - 8.5, boyShoulder.dy)
      ..quadraticBezierTo(boyHip.dx - 9.0, boyHip.dy - 10, boyHip.dx - 6.5, boyHip.dy + 3.0)
      ..lineTo(boyHip.dx + 9.0, boyHip.dy + 3.0)
      ..quadraticBezierTo(boyShoulder.dx + 10.5, boyShoulder.dy + 14, boyShoulder.dx + 8.0, boyShoulder.dy + 1.0)
      ..close();
    c.drawPath(
      boyTorso,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          boyShoulder.translate(-8, 0),
          boyHip.translate(10, 4),
          const [Color(0xFFFFF6EB), Color(0xFFECDAC5), Color(0xFFD2B89E)],
          const [0.0, 0.52, 1.0],
        ),
    );
    // Crisp pale sky-blue inner crew-neck tee visible at front chest/collar!
    c.drawPath(
      Path()
        ..moveTo(boyShoulder.dx + 3.5, boyShoulder.dy - 0.5)
        ..lineTo(boyShoulder.dx + 8.5, boyShoulder.dy + 1.5)
        ..lineTo(boyHip.dx + 8.2, boyHip.dy + 1.5)
        ..lineTo(boyHip.dx + 3.5, boyHip.dy + 1.5)
        ..close(),
      pooledPaint()..color = const Color(0xFFBFE4FA),
    );

    // Boy's NEAR pedaling leg (2-bone IK -> crisp navy trousers + white-gold sneakers!)
    final kneeNear = _solveKnee(boyHip, pNear, 25.0, 24.5);
    c.drawPath(
      Path()
        ..moveTo(boyHip.dx + 1.0, boyHip.dy + 1.5)
        ..lineTo(kneeNear.dx, kneeNear.dy)
        ..lineTo(pNear.dx, pNear.dy),
      stroke(6.8, const Color(0xFF2B3B5E), 1.0),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: pNear.translate(3.5, 1.0), width: 11.6, height: 5.2),
        const Radius.circular(2.6),
      ),
      pooledPaint()..color = _ivory,
    );
    c.drawLine(
      pNear.translate(-1.5, 3.0),
      pNear.translate(8.5, 3.0),
      stroke(1.4, _gold, 0.95),
    );
    // Pedal crank arm
    c.drawLine(bb, pNear, stroke(2.1, _roseGold, 0.98));
    c.drawCircle(bb, 3.4, pooledPaint()..color = _gold);

    // Boy's arm in oatmeal cardigan sleeve reaching gracefully to the handlebars
    final boyElbow = Offset.lerp(boyShoulder, hands, 0.50)!.translate(-1.0, 4.5);
    c.drawPath(
      Path()
        ..moveTo(boyShoulder.dx + 2.0, boyShoulder.dy + 2.5)
        ..quadraticBezierTo(boyElbow.dx, boyElbow.dy, hands.dx - 4.0, hands.dy + 1.0),
      stroke(5.8, const Color(0xFFF2E2CE), 1.0),
    );
    c.drawLine(
      Offset.lerp(boyElbow, hands, 0.65)!,
      hands,
      stroke(3.6, const Color(0xFFFFE2D4), 1.0),
    );
    c.drawCircle(hands, 2.6, pooledPaint()..color = const Color(0xFFFFE2D4));

    // Boy's anime side-profile head (smiling warmly, chestnut tousled hair!)
    c.drawLine(
      boyShoulder.translate(1.5, 0),
      boyHead.translate(-1.0, 5.5),
      stroke(4.8, const Color(0xFFFFDCCB), 1.0),
    );
    c.drawOval(
      Rect.fromCenter(center: boyHead, width: 13.4, height: 14.4),
      pooledPaint()..color = const Color(0xFFFFE5D8),
    );
    // Warm anime smiling eye, blush & subtle smile facing right
    c.drawArc(
      Rect.fromCenter(center: boyHead.translate(3.6, -0.4), width: 3.4, height: 2.2),
      math.pi * 1.08,
      math.pi * 0.84,
      false,
      stroke(1.15, const Color(0xFF3A2220), 0.95),
    );
    c.drawCircle(boyHead.translate(3.4, 2.2), 1.8, pooledPaint()..color = const Color(0x55FF84A6));
    c.drawArc(
      Rect.fromCenter(center: boyHead.translate(3.8, 3.4), width: 3.6, height: 2.2),
      0.15,
      math.pi * 0.72,
      false,
      stroke(0.95, const Color(0xFF9C5A58), 0.85),
    );
    // Wind-tousled chestnut anime hair
    final boyHair = Path()
      ..moveTo(boyHead.dx + 6.8, boyHead.dy - 2.2)
      ..cubicTo(boyHead.dx + 4.8, boyHead.dy - 10.2, boyHead.dx - 5.5, boyHead.dy - 10.5, boyHead.dx - 7.8, boyHead.dy - 3.2)
      ..cubicTo(boyHead.dx - 10.0, boyHead.dy + 1.5, boyHead.dx - 7.5, boyHead.dy + 5.8, boyHead.dx - 3.0, boyHead.dy + 5.4)
      ..quadraticBezierTo(boyHead.dx - 1.5, boyHead.dy + 0.5, boyHead.dx + 1.2, boyHead.dy - 2.6)
      ..quadraticBezierTo(boyHead.dx + 4.0, boyHead.dy - 3.4, boyHead.dx + 6.8, boyHead.dy - 2.2)
      ..close();
    c.drawPath(
      boyHair,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          boyHead.translate(-8, -10),
          boyHead.translate(6, 5),
          const [Color(0xFF5A392E), Color(0xFF2D1B18)],
        ),
    );

    // 8. Girl's Head Resting Tenderly RIGHT Against Boy's Shoulder + Lush Flower Bouquet!
    // Drawn AFTER boy's back so her affectionate head-lean & blooming bouquet read with 100% clarity!
    c.save();
    c.translate(girlHead.dx, girlHead.dy);
    c.rotate(0.24); // affectionate tilt resting lovingly onto boy's shoulder!
    c.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 12.6, height: 13.4),
      pooledPaint()..color = const Color(0xFFFFE8DC),
    );
    // Blissful closed-crescent smiling eyes + rosy cheek blush + gentle smile
    c.drawArc(
      const Rect.fromLTWH(-3.6, -1.2, 3.0, 2.2),
      math.pi * 1.1,
      math.pi * 0.8,
      false,
      stroke(1.1, const Color(0xFF3E2228), 0.95),
    );
    c.drawArc(
      const Rect.fromLTWH(1.2, -1.0, 3.0, 2.2),
      math.pi * 1.1,
      math.pi * 0.8,
      false,
      stroke(1.1, const Color(0xFF3E2228), 0.95),
    );
    c.drawCircle(const Offset(-2.4, 2.0), 1.7, pooledPaint()..color = const Color(0x66FF7CA4));
    c.drawCircle(const Offset(3.0, 2.0), 1.7, pooledPaint()..color = const Color(0x66FF7CA4));
    c.drawArc(
      const Rect.fromLTWH(-1.2, 2.4, 3.2, 2.2),
      0.15,
      math.pi * 0.72,
      false,
      stroke(0.95, const Color(0xFFB45B6E), 0.90),
    );
    // Crown hair & delicate parted anime bangs + pearl-gold clip
    final girlCrown = Path()
      ..moveTo(-6.8, 1.5)
      ..cubicTo(-7.6, -7.8, 1.2, -9.8, 6.2, -4.4)
      ..quadraticBezierTo(7.4, -1.0, 5.6, 1.8)
      ..quadraticBezierTo(3.4, -3.0, 0.2, -2.6)
      ..quadraticBezierTo(-3.4, -2.8, -6.8, 1.5)
      ..close();
    c.drawPath(girlCrown, pooledPaint()..color = const Color(0xFF2B182A));
    c.drawCircle(const Offset(-4.2, -3.4), 1.6, pooledPaint()..color = _gold);
    c.restore();

    // Lush Freshly Blooming Flower Bouquet cradled warmly in the girl's arms!
    final bq = Offset(girlSeat.dx + 12.5, girlSeat.dy - 10.5);
    // Cream-kraft paper wrap cone + fluttering blush satin ribbon tails
    final wrap = Path()
      ..moveTo(bq.dx - 11, bq.dy - 4)
      ..lineTo(bq.dx + 10, bq.dy - 6)
      ..lineTo(bq.dx + 2, bq.dy + 13)
      ..lineTo(bq.dx - 6, bq.dy + 11)
      ..close();
    c.drawPath(
      wrap,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          bq.translate(-10, -4),
          bq.translate(8, 13),
          const [Color(0xFFFFF2DF), Color(0xFFE6C4A2)],
        ),
    );
    // Fluttering pink satin bow & trailing ribbons
    c.drawPath(
      Path()
        ..moveTo(bq.dx - 2, bq.dy + 7)
        ..quadraticBezierTo(bq.dx - 11, bq.dy + 11 + hairWave1 * 0.25, bq.dx - 16, bq.dy + 16),
      stroke(1.8, _pink, 0.95),
    );
    c.drawCircle(bq.translate(-2, 6.5), 2.3, pooledPaint()..color = const Color(0xFFFF5E9A));
    // Emerald eucalyptus leaves framing the bouquet mound
    for (var i = 0; i < 6; i++) {
      final a = -math.pi * 0.92 + i * 0.36;
      c.drawOval(
        Rect.fromCenter(
          center: bq.translate(math.cos(a) * 11.0, math.sin(a) * 8.2 - 5.0),
          width: 6.8,
          height: 3.4,
        ),
        pooledPaint()..color = i.isEven ? const Color(0xFF42A86C) : const Color(0xFF66CA86),
      );
    }
    // 7 Sculpted Roses, Peach Peonies & White Cúc Họa Mi Daisies (zero white blowout!)
    const bouquetBlooms = [
      (-6.8, -7.8, 4.2, Color(0xFFE83A70), Color(0xFFFFA8C6)), // crimson rose
      (-1.2, -10.8, 4.5, Color(0xFFFF6E9E), Color(0xFFFFD4E6)), // sakura rose
      (5.0, -9.8, 4.3, Color(0xFFFFB266), Color(0xFFFFF0C8)), // peach peony
      (8.2, -5.0, 3.8, Color(0xFFFFF8F2), Color(0xFFFFE294)), // white daisy
      (2.4, -5.2, 4.1, Color(0xFFF24E84), Color(0xFFFFBDD6)), // deep pink rose
      (-3.8, -3.8, 3.8, Color(0xFFFFD266), Color(0xFFFFF8D8)), // golden daisy
      (-9.2, -3.5, 3.4, Color(0xFFFF9CC8), Color(0xFFFFECF4)), // blush bud
    ];
    for (var i = 0; i < bouquetBlooms.length; i++) {
      final fl = bouquetBlooms[i];
      final fc = bq.translate(fl.$1, fl.$2 + math.sin(t * 20 + i) * 0.45);
      c.drawCircle(fc, fl.$3, pooledPaint()..color = fl.$4);
      c.drawCircle(fc.translate(-0.6, -0.6), fl.$3 * 0.56, pooledPaint()..color = fl.$5);
      c.drawCircle(fc, fl.$3 * 0.24, pooledPaint()..color = _gold);
    }
    // Girl's gentle arm hugging the bouquet cleanly
    c.drawPath(
      Path()
        ..moveTo(girlShoulder.dx + 1, girlShoulder.dy + 4)
        ..quadraticBezierTo(bq.dx - 10, bq.dy + 4, bq.dx + 1, bq.dy + 4),
      stroke(3.6, const Color(0xFFFFE5D8), 1.0),
    );
    softGlow(c, bq.translate(0, -6), 20, 14, _sakura, 0.24);
  }
}

// ───────────────────────────── FIREWORKS (7 s — 100 💎) ─────────────────────────────

class _Shell {
  const _Shell(this.t0, this.fx, this.fy, this.kind, this.c1, this.c2, {this.scale = 1.0});
  final double t0, fx, fy, scale;
  // 0: double-ring peony, 1: chrysanthemum, 2: golden willow waterfall,
  // 3: tilted Saturn ring, 4: rose heart
  final int kind;
  final Color c1, c2;
}

/// Dramatic Multi-Stage Saigon Riverfront Night Fireworks ("Pháo Hoa Bến Bạch Đằng"):
/// - Subtle iconic Saigon skyline silhouette (Landmark 81, Bitexco, Ba Son bridge)
///   resting above the Saigon River with LIVE dynamic color-matched water reflections!
/// - 10 choreographed multi-stage shells: whistling spirals -> double-ring peony,
///   chrysanthemum, glowing heart, Saturn ring -> grand 3-shell Golden Willow finale!
/// - Glittering cascading waterfall embers drifting gently toward the river.
///
/// 60 FPS Extreme Mobile & Web Contract:
/// - ZERO per-spark `ui.Gradient.linear` allocations (uses fast zero-alloc
///   2-segment tapered strokes + ONE `SpriteBatch.flush()` for all 1,000 sparks!).
class FireworksScene extends VfxScene {
  static const _cyan = Color(0xFF55E8FF);
  static const _mag = Color(0xFFFF5CE2);
  static const _rose = Color(0xFFFF689D);
  static const _gold = Color(0xFFFFD05C);
  static const _amber = Color(0xFFFF9838);
  static const _mint = Color(0xFF6EFFC8);
  static const _white = Color(0xFFFFF8E6);

  static const _shells = [
    // Stage 1: Opening whistling salvo
    _Shell(0.02, 0.48, 0.28, 0, _gold, _white, scale: 1.02),
    _Shell(0.11, 0.26, 0.36, 1, _cyan, _mint, scale: 0.94),
    _Shell(0.20, 0.72, 0.33, 4, _rose, _white, scale: 0.98),
    // Stage 2: Rich mid-festival variety (willow + Saturn + chrysanthemum)
    _Shell(0.31, 0.38, 0.25, 2, _gold, Color(0xFFFFEDBA), scale: 1.06),
    _Shell(0.41, 0.68, 0.40, 3, _mag, _cyan, scale: 0.98),
    _Shell(0.50, 0.28, 0.30, 0, _rose, _gold, scale: 0.96),
    _Shell(0.57, 0.54, 0.34, 1, _cyan, _white, scale: 0.96),
    // Stage 3: Grand Triple-Salvo Saigon Finale (all 3 blossom together at t = 0.72..0.94!)
    _Shell(0.64, 0.50, 0.24, 2, _gold, _white, scale: 1.24),
    _Shell(0.65, 0.25, 0.33, 0, _mag, _gold, scale: 1.00),
    _Shell(0.66, 0.75, 0.32, 1, _cyan, _mint, scale: 1.00),
  ];

  static const _rise = 0.085;
  static const _life = 0.29;

  final SpriteBatch _batch = SpriteBatch(1024);

  @override
  double get vignetteRadius => 0.94;

  @override
  void paint(Canvas canvas, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 400.0;
    final riverY = h * 0.695;
    final sparksPerShell = GiftDensityGovernor.instance.scale(84);

    _batch.clear();

    // 1. Subtle Saigon twilight river & skyline silhouette (softly framed inside vignette)
    _paintSaigonRiverfront(canvas, size, riverY, sc, t);

    // 2. Choreographed 10-shell barrage + live water reflections!
    for (var si = 0; si < _shells.length; si++) {
      final s = _shells[si];
      final lt = t - s.t0;
      if (lt < 0) continue;
      final target = Offset(w * s.fx, h * s.fy);
      final start = Offset(w * (0.5 + (s.fx - 0.5) * 0.48), riverY + 6 * sc);

      if (lt < _rise) {
        final u = lt / _rise;
        final e = 1.0 - math.pow(1.0 - u, 2).toDouble();
        final head = Offset.lerp(start, target, e)!.translate(math.sin(u * 20 + si) * 3.8 * sc, 0);
        // Whistling comet tail
        for (var k = 0; k < 14; k++) {
          final kk = k / 14.0;
          final eu = (e - kk * 0.24).clamp(0.0, 1.0);
          final o = Offset.lerp(start, target, eu)!.translate(
            math.sin(eu * 24 + si) * 3.2 * sc + (hash(k + si * 50) - 0.5) * 5.5 * sc * kk,
            kk * 4.5 * sc,
          );
          _batch.addColor(o.dx, o.dy, (3.8 - kk * 2.2) * sc, _gold, (1.0 - kk) * 0.92);
        }
        _batch.addColor(head.dx, head.dy, 10.5 * sc, _white, 0.98, tile: VfxGlowSprites.tileStar);
        continue;
      }

      final bt = (lt - _rise) / _life;
      if (bt > 1.0) continue;
      final core = 0.28 + 0.72 * smoothstep(0.0, 0.16, bt);
      final flash = math.exp(-bt * 6.5) * (1.0 - bt);

      // Luminous night-sky flash illumination around the detonating shell
      softGlow(canvas, target, 210 * sc * s.scale, 210 * sc * s.scale, s.c1, 0.34 * flash);
      softGlow(canvas, target, 78 * sc * s.scale, 78 * sc * s.scale, _white, 0.28 * math.exp(-bt * 16));

      // Soft feathered detonation air-pulse (fades rapidly by bt=0.28)
      if (bt < 0.28) {
        final st = bt / 0.28;
        final pulseA = (1.0 - st) * (1.0 - st) * 0.26;
        canvas.drawCircle(
          target,
          (16 + 110 * st) * sc * s.scale,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.8 * (1.0 - st) + 0.3) * sc
            ..color = withA(s.c2, pulseA),
        );
      }

      // Live shimmering water reflection directly beneath each detonating shell!
      final refFade = (1.0 - smoothstep(0.32, 0.96, bt)) * (0.55 + 0.45 * core);
      if (refFade > 0.02) {
        _paintWaterReflection(canvas, target.dx, riverY, sc, s.c1, s.c2, refFade, t, si);
      }

      _burst(canvas, target, sc, s, si, bt, core, sparksPerShell);
    }

    // 3. Cascading glittering golden waterfall embers drifting smoothly toward Saigon River
    final emberN = GiftDensityGovernor.instance.scale(54);
    for (var i = 0; i < emberN; i++) {
      final st = hash(i + 700) * 0.68 + 0.12;
      final age = (t - st) / 0.32;
      if (age < 0 || age > 1) continue;
      final x = w * (0.14 + 0.72 * hash(i + 10)) + math.sin(t * 7.5 + i) * 10 * sc;
      final y = h * (0.22 + 0.26 * hash(i + 20)) + age * 135 * sc;
      final tw = 0.45 + 0.55 * math.sin(t * 38 + i * 2.3);
      final col = i % 3 == 0 ? _white : (i.isEven ? _gold : _amber);
      _batch.addColor(
        x,
        y,
        (2.8 + 2.4 * hash(i + 30)) * sc * (1.0 - age * 0.35),
        col,
        (1.0 - age) * tw * 0.90,
        tile: i % 4 == 0 ? VfxGlowSprites.tileStar : VfxGlowSprites.tileEmber,
      );
    }

    // Flush ALL firework sparks, crackles, embers & river reflections in ONE drawRawAtlas!
    _batch.flush(canvas, blendMode: BlendMode.plus);
  }

  void _paintSaigonRiverfront(Canvas c, Size size, double riverY, double sc, double t) {
    final w = size.width;
    final h = size.height;

    c.drawRect(
      Rect.fromLTWH(0, riverY, w, h * 0.22),
      pooledPaint()
        ..shader = ui.Gradient.linear(
          Offset(0, riverY),
          Offset(0, riverY + h * 0.22),
          const [
            Color(0xA60E0A22),
            Color(0x88140F2E),
            Color(0x000A0618),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );

    final skyP = pooledPaint()..color = const Color(0xB80E0A1F);
    final skyline = Path()
      ..moveTo(w * 0.04, riverY + 2 * sc)
      ..lineTo(w * 0.04, riverY - 14 * sc)
      ..lineTo(w * 0.14, riverY - 14 * sc)
      ..lineTo(w * 0.14, riverY - 26 * sc)
      ..lineTo(w * 0.20, riverY - 26 * sc)
      ..lineTo(w * 0.20, riverY - 16 * sc)
      // Bitexco Financial Tower
      ..lineTo(w * 0.30, riverY - 16 * sc)
      ..lineTo(w * 0.315, riverY - 58 * sc)
      ..lineTo(w * 0.348, riverY - 54 * sc)
      ..lineTo(w * 0.365, riverY - 46 * sc)
      ..lineTo(w * 0.355, riverY - 42 * sc)
      ..lineTo(w * 0.362, riverY - 14 * sc)
      // Mid riverfront towers
      ..lineTo(w * 0.48, riverY - 14 * sc)
      ..lineTo(w * 0.48, riverY - 30 * sc)
      ..lineTo(w * 0.56, riverY - 30 * sc)
      ..lineTo(w * 0.56, riverY - 18 * sc)
      ..lineTo(w * 0.68, riverY - 18 * sc)
      // Landmark 81 tiered needle spire
      ..lineTo(w * 0.69, riverY - 44 * sc)
      ..lineTo(w * 0.705, riverY - 44 * sc)
      ..lineTo(w * 0.71, riverY - 68 * sc)
      ..lineTo(w * 0.725, riverY - 68 * sc)
      ..lineTo(w * 0.732, riverY - 94 * sc)
      ..lineTo(w * 0.742, riverY - 94 * sc)
      ..lineTo(w * 0.748, riverY - 62 * sc)
      ..lineTo(w * 0.764, riverY - 62 * sc)
      ..lineTo(w * 0.772, riverY - 38 * sc)
      ..lineTo(w * 0.79, riverY - 38 * sc)
      ..lineTo(w * 0.795, riverY - 16 * sc)
      ..lineTo(w * 0.96, riverY - 16 * sc)
      ..lineTo(w * 0.96, riverY + 2 * sc)
      ..close();
    c.drawPath(skyline, skyP);

    final bridgeP = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * sc
      ..color = const Color(0xAA4A3C72);
    final pylonTop = Offset(w * 0.21, riverY - 48 * sc);
    c.drawLine(Offset(w * 0.19, riverY), pylonTop, bridgeP..strokeWidth = 2.4 * sc);
    bridgeP.strokeWidth = 0.8 * sc;
    for (var k = 1; k <= 4; k++) {
      c.drawLine(pylonTop, Offset(w * (0.21 + k * 0.025), riverY - 6 * sc), bridgeP);
      c.drawLine(pylonTop, Offset(w * (0.19 - k * 0.020), riverY - 6 * sc), bridgeP);
    }

    c.drawPath(
      skyline,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 * sc
        ..color = const Color(0x426E84C8),
    );
    for (var i = 0; i < 28; i++) {
      final wx = w * (0.10 + 0.80 * hash(i + 811));
      final wy = riverY - (4 + 22 * hash(i + 841)) * sc;
      final tw = 0.55 + 0.45 * math.sin(t * 9 + i * 2.1);
      _batch.addColor(wx, wy, 2.6 * sc, i % 4 == 0 ? _cyan : _gold, 0.70 * tw);
    }
    for (var tier = 0; tier < 5; tier++) {
      _batch.addColor(w * 0.737, riverY - (24 + tier * 15) * sc, 3.6 * sc, _gold, 0.68);
    }
    _batch.addColor(w * 0.737, riverY - 96 * sc, 7.5 * sc, _cyan, 0.88, tile: VfxGlowSprites.tileStar);
    _batch.addColor(w * 0.355, riverY - 45 * sc, 4.5 * sc, _gold, 0.75);

    c.drawLine(
      Offset(w * 0.08, riverY),
      Offset(w * 0.92, riverY),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..strokeWidth = 1.0 * sc
        ..shader = ui.Gradient.linear(
          Offset(w * 0.08, riverY),
          Offset(w * 0.92, riverY),
          [withA(_gold, 0.0), withA(_gold, 0.34), withA(_cyan, 0.28), withA(_gold, 0.0)],
          const [0.0, 0.35, 0.68, 1.0],
        ),
    );
  }

  void _paintWaterReflection(
    Canvas c,
    double x,
    double riverY,
    double sc,
    Color c1,
    Color c2,
    double fade,
    double t,
    int si,
  ) {
    softGlow(c, Offset(x, riverY + 36 * sc), 52 * sc, 28 * sc, c1, fade * 0.24);
    final ripP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var r = 0; r < 10; r++) {
      final frac = r / 9.0;
      final ry = riverY + (5 + frac * 78) * sc;
      final sway = math.sin(t * 22 + r * 2.1 + si) * (4 + frac * 11) * sc;
      final halfW = (28 - frac * 14 + math.sin(t * 18 + r * 3.1) * 5) * sc;
      final col = r.isEven ? c1 : c2;
      final a = fade * (1.0 - frac * 0.65);
      ripP
        ..strokeWidth = (2.6 - frac * 1.1) * sc
        ..color = withA(col, a * 0.56);
      c.drawLine(Offset(x + sway - halfW, ry), Offset(x + sway + halfW, ry), ripP);
      if (r % 2 == 0) {
        ripP
          ..strokeWidth = 1.0 * sc
          ..color = withA(_white, a * 0.48);
        c.drawLine(Offset(x + sway - halfW * 0.45, ry), Offset(x + sway + halfW * 0.45, ry), ripP);
      }
    }
  }

  void _burst(
    Canvas c,
    Offset ctr,
    double sc,
    _Shell s,
    int si,
    double bt,
    double core,
    int sparkCount,
  ) {
    final maxR = (s.kind == 2 ? 192 : (s.kind == 1 ? 174 : 154)) * sc * s.scale;
    final grav = (s.kind == 2 ? 124 : 44) * sc;
    final decay = s.kind == 2 ? 2.15 : 3.5;

    // Single reusable zero-shader Paint for ultra-fast mobile GPU line trails
    // (eliminates ~270 per-frame ui.Gradient.linear allocations on Android!).
    final trailP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < sparkCount; i++) {
      final seed = si * 1000 + i;
      final aParam = i / sparkCount * math.pi * 2;
      double dx, dy;

      if (s.kind == 4) {
        final hx = 16 * math.pow(math.sin(aParam), 3).toDouble();
        final hy = -(13 * math.cos(aParam) -
            5 * math.cos(2 * aParam) -
            2 * math.cos(3 * aParam) -
            math.cos(4 * aParam));
        final spread = 0.90 + 0.14 * hash(seed + 9);
        dx = (hx / 17.0) * spread;
        dy = (hy / 17.0) * spread;
      } else if (s.kind == 3) {
        if (i % 3 == 0) {
          final ang = hash(seed) * math.pi * 2;
          final sp = 0.46 * math.sqrt(hash(seed + 4));
          dx = math.cos(ang) * sp;
          dy = math.sin(ang) * sp;
        } else {
          dx = math.cos(aParam) * 1.08;
          dy = math.sin(aParam) * 0.34 + math.cos(aParam) * 0.20;
        }
      } else if (s.kind == 0) {
        final isInner = i % 3 == 0;
        final ang = aParam + (hash(seed + 1) - 0.5) * 0.08;
        final sp = isInner ? (0.56 + 0.08 * hash(seed + 11)) : (0.94 + 0.10 * hash(seed + 11));
        final tilt = 0.72 + 0.28 * hash(seed + 5);
        dx = math.cos(ang) * sp;
        dy = math.sin(ang) * sp * tilt;
      } else {
        final ang = hash(seed) * math.pi * 2;
        final sp = math.sqrt(hash(seed + 11)) * (s.kind == 1 ? 1.02 : 0.96) + 0.10;
        final tilt = 0.62 + 0.38 * hash(seed + 5);
        dx = math.cos(ang) * sp;
        dy = math.sin(ang) * sp * tilt;
      }

      double radAt(double u) => (1.0 - math.exp(-u * decay)) * maxR;
      Offset at(double u) {
        final r = radAt(u);
        return ctr.translate(dx * r, dy * r + grav * u * u);
      }

      final life = s.kind == 2 ? 1.0 : 0.78 + 0.22 * hash(seed + 3);
      final a = 1.0 - smoothstep(0.36 * life, life, bt);
      if (a <= 0.01) continue;
      final head = at(bt);
      final isInnerPeony = s.kind == 0 && i % 3 == 0;
      final col = isInnerPeony
          ? s.c2
          : mix(s.c1, s.c2, i % 3 == 0 ? 0.78 : hash(seed + 8) * 0.42);
      final tailBack = s.kind == 2 ? 0.26 : 0.16;
      final tail = at((bt - tailBack).clamp(0.0, 1.0));
      final mid = Offset.lerp(tail, head, 0.55)!;

      // Fast 2-segment tapered filament (zero Gradient allocations!)
      final lineW = (1.9 + 1.4 * a) * sc;
      trailP
        ..strokeWidth = lineW * 0.85
        ..color = withA(col, a * 0.32 * core);
      c.drawLine(tail, mid, trailP);
      trailP
        ..strokeWidth = lineW
        ..color = withA(mix(col, _white, 0.35), a * 0.82 * core);
      c.drawLine(mid, head, trailP);

      final tw = s.kind == 1 ? 0.55 + 0.45 * math.sin(bt * 52 + i) : 1.0;
      _batch.addColor(
        head.dx,
        head.dy,
        (s.kind == 2 ? 5.8 : 4.8) * sc,
        col,
        a * tw * 0.92 * core,
        tile: s.kind == 2 ? VfxGlowSprites.tileEmber : VfxGlowSprites.tileRadial,
      );
      if (i % 4 == 0 && bt > 0.38 && bt < 0.95) {
        final cr = 0.5 + 0.5 * math.sin(bt * 76 + i * 3);
        if (cr > 0.56) {
          _batch.addColor(
            head.dx + 2 * sc,
            head.dy + 2.5 * sc,
            7.2 * sc,
            _white,
            a * cr * 0.96,
            tile: VfxGlowSprites.tileStar,
          );
        }
      }
    }
  }
}
