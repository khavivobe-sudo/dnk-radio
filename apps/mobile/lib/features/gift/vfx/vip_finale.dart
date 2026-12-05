/// Act III & IV of the 12.0 s 1,000-xu VIP gift ("Vũ Điệu Sao Băng VIP"):
/// - Act III (6.2–8.8 s): 320 (130 low tier) luminous capsule sky lanterns rise
///   in staggered depth waves (distant mountain swarm, mid golden vortex,
///   foreground soft-bokeh heroes) alongside twin ascending golden phoenix-light
///   ribbons.
/// - Act IV (8.8–12.0 s): Majestic reveal flash & concentric lub-dub shockwave
///   rings, pre-recorded cached `ui.Picture` Sacred Golden Trống Đồng Đông Sơn
///   mandala halo (16-ray sunburst + geometric Đông Sơn rings + 12 Lạc birds)
///   rotating behind the radiant S-shaped Việt Nam lantern map, Hà Nội 5-point
///   star, Đà Nẵng & TP.HCM beacons linked by a flowing North-to-South golden
///   light thread, Hoàng Sa & Trường Sa with sea-ripple rings, diagonal golden
///   shimmer wave, lotus petals & bamboo leaves, and regal safe-zone caption.
///
/// Performance contract: every lantern, firefly, aura, and stardust sparkle is
/// ONE entry of a single `drawRawAtlas` call over a pre-built 128×64 atlas;
/// the Trống Đồng mandala is pre-recorded ONCE into a static `ui.Picture`; all
/// paths, paints, shaders, and paragraphs are cached; buffers are preallocated.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../gift_density_governor.dart';
import 'vfx_common.dart';
import 'vietnam_map.dart';
import 'vip_timeline.dart';

class _Field {
  _Field(this.n) {
    final slots = <Offset>[];
    final heart = <int>[];
    final cities = VietnamMap.cityPoints();
    for (var i = 0; i < cities.length; i++) {
      slots.add(cities[i]);
      heart.add(i); // 0 = Hà Nội, 1 = Đà Nẵng, 2 = TP.HCM
    }
    for (final p in VietnamMap.islandClusters()) {
      slots.add(p);
      heart.add(-2); // Hoàng Sa & Trường Sa
    }
    final body = VietnamMap.sample(count: 176, fillRows: 42);
    final need = n - slots.length;
    for (var k = 0; k < need; k++) {
      final p = body[(k * body.length ~/ need).clamp(0, body.length - 1)];
      final jit = k >= body.length ? 0.009 : 0.0;
      slots.add(p.translate((hash(k + 41) - 0.5) * jit, (hash(k + 77) - 0.5) * jit));
      heart.add(-1);
    }

    // Deterministic shuffled assignment so waves spread organically across the map.
    final order = List<int>.generate(n, (i) => i)
      ..sort((a, b) => hash(a + 5000).compareTo(hash(b + 5000)));

    mx = Float32List(n);
    my = Float32List(n);
    this.heart = Int8List(n);
    depth = Int8List(n);
    sx = Float32List(n);
    sy = Float32List(n);
    launch = Float32List(n);
    dur = Float32List(n);
    swirlDir = Float32List(n);

    for (var i = 0; i < n; i++) {
      final s = order[i];
      mx[i] = slots[s].dx;
      my[i] = slots[s].dy;
      final hTag = heart[s];
      this.heart[i] = hTag;

      // 3 depth waves: 0 = distant mountain swarm (~35%), 1 = mid golden vortex (~53%),
      // 2 = foreground large soft-bokeh lanterns (~12%, never on island micro-nodes).
      final rDepth = hash(i + 1700);
      final dLayer = hTag == -2
          ? 0
          : (rDepth < 0.35 ? 0 : (rDepth < 0.88 ? 1 : 2));
      depth[i] = dLayer;

      if (dLayer == 0) {
        // Distant misty mountain ridges
        sx[i] = 0.08 + 0.84 * hash(i + 100);
        sy[i] = 0.55 + 0.12 * hash(i + 200);
        launch[i] = kVipLaunchSec + 0.16 + 0.96 * hash(i + 300);
      } else if (dLayer == 1) {
        // Campfire & valley golden vortex
        sx[i] = 0.5 + (hash(i + 100) - 0.5) * 0.58;
        sy[i] = 0.63 + 0.15 * hash(i + 200);
        launch[i] = kVipLaunchSec + 0.04 + 0.98 * hash(i + 300);
      } else {
        // Foreground large soft-bokeh hero lanterns launching early
        sx[i] = 0.14 + 0.72 * hash(i + 100);
        sy[i] = 0.72 + 0.17 * hash(i + 200);
        launch[i] = kVipLaunchSec + 0.62 * hash(i + 300);
      }
      // Guarantee every lantern converges cleanly into the S-shape by kVipRevealSec (8.8 s).
      final maxFlight = (kVipRevealSec - 0.04 - launch[i]).clamp(1.05, 1.48);
      dur[i] = math.min(maxFlight, 1.15 + 0.35 * hash(i + 400));
      swirlDir[i] = (i.isEven ? 1.0 : -1.0) * (0.65 + 0.75 * hash(i + 910));
    }
  }

  final int n;
  late final Float32List mx, my, sx, sy, launch, dur, swirlDir;
  late final Int8List heart, depth;

  static final Map<int, _Field> _cache = <int, _Field>{};
  static _Field of(int n) => _cache.putIfAbsent(n, () => _Field(n));
}

class VipFinale {
  VipFinale({GiftDensityGovernor? governor})
      : _gov = governor ?? GiftDensityGovernor.instance;

  /// 320 lanterns on high tier, 130 on low tier.
  static int lanternCountFor(GiftDensityGovernor g) => math.max(130, g.scale(320));

  /// Atlas entries drawn last frame (for object-count assertions).
  int lastDrawnEntries = 0;

  final GiftDensityGovernor _gov;
  late final int lanternCount = lanternCountFor(_gov);
  late final _Field _f = _Field.of(lanternCount);
  late final int _sparkles = math.max(18, _gov.scale(56));
  static const int _fireflies = 26;
  static const int _auras = 18;

  late final int _cap = lanternCount + _fireflies + _auras + _sparkles;
  late final Float32List _xf = Float32List(_cap * 4);
  late final Float32List _rect = _makeRects();
  late final Int32List _col = Int32List(_cap);

  Float32List _makeRects() {
    final r = Float32List(_cap * 4);
    for (var i = 0; i < _cap; i++) {
      r[i * 4 + 2] = 64;
      r[i * 4 + 3] = 64;
    }
    return r;
  }

  static const List<int> _tints = <int>[
    0xFFFFD066, // warm imperial gold
    0xFFFF9A2E, // amber tangerine
    0xFFFF5E36, // crimson-vermilion silk
    0xFFFFEEA8, // pale ivory-gold
  ];
  static ui.Image? _sprite;
  static bool _spriteTried = false;

  /// Builds the 128×64 sprite sheet ONCE:
  /// - Left  64×64: soft rounded capsule sky lantern (warm ivory-yellow core,
  ///   orange-red silk body, circular warm glow bloom, golden top cap).
  /// - Right 64×64: pure silky radial glow (auras, city halos, fireflies, stardust).
  static ui.Image? ensureSprite() {
    if (_sprite != null || _spriteTried) return _sprite;
    _spriteTried = true;
    try {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      const ctr = Offset(32, 32);

      // 1. Wide soft circular golden-crimson bloom (feathers cleanly to 0 at r=32)
      c.drawCircle(
        ctr,
        32,
        Paint()
          ..shader = ui.Gradient.radial(ctr, 32, const [
            Color(0xC8FFE0A3),
            Color(0x78FF9E44),
            Color(0x2EE54828),
            Color(0x00E54828),
          ], const [0.0, 0.28, 0.60, 1.0]),
      );

      // 2. Soft capsule sky-lantern body (1 : 1.30 ratio) + warm outer halo
      final body = RRect.fromRectAndCorners(
        Rect.fromCenter(center: ctr.translate(0, 0.8), width: 15.6, height: 20.2),
        topLeft: const Radius.circular(7.4),
        topRight: const Radius.circular(7.4),
        bottomLeft: const Radius.circular(5.4),
        bottomRight: const Radius.circular(5.4),
      );
      c.drawRRect(
        body.inflate(2.4),
        Paint()
          ..color = const Color(0x70FF8533)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
      );
      c.drawRRect(
        body,
        Paint()
          ..shader = ui.Gradient.radial(ctr.translate(0, 2.2), 11.5, const [
            Color(0xFFFFFFF4),
            Color(0xFFFFE492),
            Color(0xFFFF8E32),
            Color(0xFFDC3B20),
          ], const [0.0, 0.36, 0.74, 1.0]),
      );

      // Subtle vertical silk-rib highlights inside capsule
      final ribPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = const Color(0x48FFF6D6);
      c.drawArc(
        Rect.fromCenter(center: ctr.translate(0, 0.8), width: 8.6, height: 18.0),
        -1.15,
        2.3,
        false,
        ribPaint,
      );
      c.drawArc(
        Rect.fromCenter(center: ctr.translate(0, 0.8), width: 8.6, height: 18.0),
        math.pi - 1.15,
        2.3,
        false,
        ribPaint,
      );

      // 3. Golden top cap & delicate glowing base flame rim
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: ctr.translate(0, -9.8), width: 8.2, height: 2.3),
          const Radius.circular(1.15),
        ),
        Paint()..color = const Color(0xFFFFF4D2),
      );
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: ctr.translate(0, 10.6), width: 5.2, height: 1.5),
          const Radius.circular(0.75),
        ),
        Paint()..color = const Color(0xFFFFE69A),
      );

      // Right 64×64: pure soft glow (auras, fireflies, sparkles — zero hard edges)
      const g2 = Offset(96, 32);
      c.drawCircle(
        g2,
        32,
        Paint()
          ..shader = ui.Gradient.radial(g2, 32, const [
            Color(0xE0FFFFFF),
            Color(0x66FFFFFF),
            Color(0x18FFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.22, 0.58, 1.0]),
      );

      final pic = rec.endRecording();
      _sprite = pic.toImageSync(128, 64);
      pic.dispose();
    } catch (_) {
      _sprite = null;
    }
    return _sprite;
  }

  // ---- Pre-recorded ONCE Sacred Trống Đồng Đông Sơn Mandala (`ui.Picture`) ----
  static const double _drumRefRadius = 200.0;
  static ui.Picture? _trongDongPic;

  /// Pre-records the intricate Golden Bronze Drum (Trống Đồng Đông Sơn) mandala
  /// ONCE into a cached `ui.Picture` at subtle ethereal gold opacity (~0.24),
  /// so drawing it every frame costs < 0.1 ms.
  static ui.Picture ensureTrongDongPicture() {
    final cached = _trongDongPic;
    if (cached != null) return cached;

    final rec = ui.PictureRecorder();
    final c = Canvas(rec, const Rect.fromLTRB(-212, -212, 212, 212));
    const goldBright = Color(0xFFFFE79E);
    const goldMid = Color(0xFFFFC95C);
    const goldDeep = Color(0xFFD99534);

    // 1. Ethereal radial bronze-gold medallion wash
    c.drawCircle(
      Offset.zero,
      _drumRefRadius,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, _drumRefRadius, [
          withA(goldBright, 0.14),
          withA(goldMid, 0.08),
          withA(goldDeep, 0.04),
          withA(goldDeep, 0.0),
        ], const [0.0, 0.35, 0.80, 1.0]),
    );

    final ringStroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = withA(goldBright, 0.30);
    final fineStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = withA(goldMid, 0.25);
    final fillGold = Paint()
      ..style = PaintingStyle.fill
      ..color = withA(goldBright, 0.26);
    final fillSoft = Paint()
      ..style = PaintingStyle.fill
      ..color = withA(goldMid, 0.20);

    // 2. Central 16-ray Star Sunburst (Mặt Trời 16 cánh) + peacock-feather chevrons
    c.drawCircle(Offset.zero, 15.0, fillGold);
    c.drawCircle(Offset.zero, 20.0, ringStroke..strokeWidth = 1.4);

    const rays = 16;
    const step = math.pi * 2 / rays;
    final starPath = Path();
    for (var i = 0; i < rays; i++) {
      final a = i * step;
      final aL = a - step * 0.28;
      final aR = a + step * 0.28;
      starPath
        ..moveTo(math.cos(aL) * 20.5, math.sin(aL) * 20.5)
        ..lineTo(math.cos(a) * 64.0, math.sin(a) * 64.0)
        ..lineTo(math.cos(aR) * 20.5, math.sin(aR) * 20.5)
        ..close();
    }
    c.drawPath(starPath, fillGold);
    c.drawPath(starPath, fineStroke);

    // Peacock-feather / nested V chevrons nestled between every pair of rays
    final chevronPath = Path();
    for (var i = 0; i < rays; i++) {
      final mid = (i + 0.5) * step;
      for (var k = 0; k < 3; k++) {
        final rTip = 34.0 + k * 9.5;
        final rBase = 58.0;
        final spread = step * (0.24 - k * 0.045);
        chevronPath
          ..moveTo(math.cos(mid - spread) * rBase, math.sin(mid - spread) * rBase)
          ..lineTo(math.cos(mid) * rTip, math.sin(mid) * rTip)
          ..lineTo(math.cos(mid + spread) * rBase, math.sin(mid + spread) * rBase);
      }
    }
    c.drawPath(chevronPath, fineStroke);

    // 3. Concentric Geometric Đông Sơn Border Rings
    for (final spec in const [
      (67.0, 1.5),
      (73.0, 0.9),
      (85.0, 1.4),
      (90.0, 0.9),
      (114.0, 1.4),
      (119.0, 0.9),
      (165.0, 1.5),
      (172.0, 0.9),
      (188.0, 1.4),
      (195.0, 1.8),
      (199.0, 0.9),
    ]) {
      ringStroke.strokeWidth = spec.$2;
      c.drawCircle(Offset.zero, spec.$1, ringStroke);
    }

    // Inner pearl dot band (r = 70) + sawtooth band (r = 74..84)
    for (var i = 0; i < 48; i++) {
      final a = i * math.pi * 2 / 48;
      c.drawCircle(Offset(math.cos(a) * 70.0, math.sin(a) * 70.0), 1.35, fillGold);
    }
    final innerTeeth = Path();
    const nInner = 48;
    for (var i = 0; i < nInner; i++) {
      final a0 = i * math.pi * 2 / nInner;
      final aMid = (i + 0.5) * math.pi * 2 / nInner;
      final a1 = (i + 1) * math.pi * 2 / nInner;
      innerTeeth
        ..moveTo(math.cos(a0) * 74.0, math.sin(a0) * 74.0)
        ..lineTo(math.cos(aMid) * 84.0, math.sin(aMid) * 84.0)
        ..lineTo(math.cos(a1) * 74.0, math.sin(a1) * 74.0);
    }
    c.drawPath(innerTeeth, fineStroke);

    // 4. Authentic Tangent-Circle Scroll Ring (Vòng tròn tiếp tuyến, r = 102)
    const nCircles = 24;
    const rScroll = 102.0;
    const rMedallion = 6.8;
    final tangents = Path();
    for (var i = 0; i < nCircles; i++) {
      final a = i * math.pi * 2 / nCircles;
      final nextA = (i + 1) * math.pi * 2 / nCircles;
      final p = Offset(math.cos(a) * rScroll, math.sin(a) * rScroll);
      c.drawCircle(p, rMedallion, fineStroke);
      c.drawCircle(p, 2.0, fillGold);
      // Tangent bridge connecting outer edge of circle i to inner edge of circle i+1
      final pFrom = Offset(math.cos(a + 0.06) * (rScroll + rMedallion),
          math.sin(a + 0.06) * (rScroll + rMedallion));
      final pTo = Offset(math.cos(nextA - 0.06) * (rScroll - rMedallion),
          math.sin(nextA - 0.06) * (rScroll - rMedallion));
      tangents
        ..moveTo(pFrom.dx, pFrom.dy)
        ..lineTo(pTo.dx, pTo.dy);
    }
    c.drawPath(tangents, fineStroke);

    // 5. 12 Stylized Lạc Bird Silhouettes (Chim Lạc) orbiting counter-clockwise (r = 142)
    final lacBird = Path()
      // Forward spear beak -> crested head -> arched back -> forked tail -> lower wing
      ..moveTo(21.0, -2.5)
      ..lineTo(9.0, -5.0)
      ..quadraticBezierTo(5.0, -9.5, -1.5, -10.5) // swept crest plume
      ..quadraticBezierTo(3.5, -6.0, 5.5, -2.5)
      ..quadraticBezierTo(0.5, -4.5, -4.5, -16.5) // upper sweeping wing tip
      ..quadraticBezierTo(-8.5, -6.0, -6.5, -0.5)
      ..lineTo(-19.5, -4.8) // upper tail fork
      ..lineTo(-12.5, 1.5)
      ..lineTo(-20.5, 6.2) // lower tail fork
      ..quadraticBezierTo(-9.5, 4.0, -4.0, 3.8)
      ..quadraticBezierTo(-6.5, 11.5, -10.5, 16.0) // lower sweeping wing tip
      ..quadraticBezierTo(-1.5, 9.0, 4.5, 2.8)
      ..quadraticBezierTo(8.5, 0.5, 10.0, -1.2)
      ..close();

    const birdCount = 12;
    const birdR = 142.0;
    for (var i = 0; i < birdCount; i++) {
      final a = i * math.pi * 2 / birdCount;
      c.save();
      c.translate(math.cos(a) * birdR, math.sin(a) * birdR);
      // Tangent pointing counter-clockwise: angle a - pi/2
      c.rotate(a - math.pi / 2);
      c.scale(0.95, 0.95);
      c.drawPath(lacBird, fillGold);
      c.drawPath(lacBird, fineStroke);
      c.restore();

      // Delicate solar diamond dot between birds
      final midA = (i + 0.5) * math.pi * 2 / birdCount;
      c.drawCircle(
        Offset(math.cos(midA) * birdR, math.sin(midA) * birdR),
        2.3,
        fillSoft,
      );
    }

    // 6. Outermost sawtooth + beaded border (r = 168..188)
    for (var i = 0; i < 64; i++) {
      final a = i * math.pi * 2 / 64;
      c.drawCircle(Offset(math.cos(a) * 168.5, math.sin(a) * 168.5), 1.3, fillGold);
    }
    final outerTeeth = Path();
    const nOuter = 64;
    for (var i = 0; i < nOuter; i++) {
      final a0 = i * math.pi * 2 / nOuter;
      final aMid = (i + 0.5) * math.pi * 2 / nOuter;
      final a1 = (i + 1) * math.pi * 2 / nOuter;
      outerTeeth
        ..moveTo(math.cos(a0) * 173.0, math.sin(a0) * 173.0)
        ..lineTo(math.cos(aMid) * 187.0, math.sin(aMid) * 187.0)
        ..lineTo(math.cos(a1) * 173.0, math.sin(a1) * 173.0);
    }
    c.drawPath(outerTeeth, fineStroke);

    _trongDongPic = rec.endRecording();
    return _trongDongPic!;
  }

  // ---- cached drawing objects ----
  static final Paint _atlasPaint = Paint()
    ..blendMode = BlendMode.plus
    ..filterQuality = FilterQuality.low;
  static final Paint _petalPaint = Paint();
  static final Paint _textLayer = Paint();
  static final Paint _drumLayer = Paint();
  static final Paint _starPaint = Paint();

  static final Path _petal = Path()
    ..moveTo(0, -1)
    ..cubicTo(0.85, -0.55, 0.72, 0.55, 0, 1)
    ..cubicTo(-0.72, 0.55, -0.85, -0.55, 0, -1)
    ..close();
  static final Path _leaf = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(0.30, 0, 0, 1)
    ..quadraticBezierTo(-0.30, 0, 0, -1)
    ..close();
  static final Path _star = _makeStar();
  static Path _makeStar() {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? 1.0 : 0.40;
      final a = -math.pi / 2 + i * math.pi / 5;
      final x = math.cos(a) * r, y = math.sin(a) * r;
      i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
    }
    return p..close();
  }

  // Smooth filled map silhouette & spine in unit map coordinates (0..1).
  static final Path _silhouette = VietnamMap.smoothOutlinePath();
  static final Path _spine = VietnamMap.spinePath();
  static final List<Offset> _spinePts = VietnamMap.spinePoints();
  static final List<Offset> _cities = VietnamMap.cityPoints();

  static final Paint _silFill = Paint()
    ..shader = ui.Gradient.radial(const Offset(0.42, 0.48), 0.78, const [
      Color(0xFFFFC857),
      Color(0xFFE84C28),
      Color(0xFF94151E),
    ], const [0.0, 0.52, 1.0]);
  static final Paint _silGlowEdge = Paint()
    ..style = PaintingStyle.stroke
    ..blendMode = BlendMode.plus
    ..strokeWidth = 0.032
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0x44FFAE3D);
  static final Paint _silEdge = Paint()
    ..style = PaintingStyle.stroke
    ..blendMode = BlendMode.plus
    ..strokeWidth = 0.011
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xCCFFE99E);

  static final List<ColorFilter> _alphaSteps = <ColorFilter>[
    for (var i = 0; i <= 20; i++)
      ColorFilter.mode(Color.fromRGBO(255, 255, 255, i / 20), BlendMode.modulate),
  ];

  ui.Paragraph? _title, _sub;
  double _paraW = -1;

  void _ensureText(double w, double sc) {
    if (_paraW == w) return;
    _paraW = w;
    ui.Paragraph build(
      String text,
      double size,
      Color col,
      double spacing,
      FontWeight weight,
      List<Shadow> shadows,
    ) {
      final b = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center))
        ..pushStyle(ui.TextStyle(
          fontFamily: 'BeVietnamPro',
          color: col,
          fontSize: size,
          fontWeight: weight,
          letterSpacing: spacing,
          shadows: shadows,
        ))
        ..addText(text);
      return b.build()..layout(ui.ParagraphConstraints(width: w));
    }

    _title = build(
      'VIỆT NAM',
      40 * sc,
      const Color(0xFFFFEBA8),
      3.8 * sc,
      FontWeight.w800,
      const [
        Shadow(color: Color(0xF0520E09), offset: Offset(0, 2.0), blurRadius: 2.0),
        Shadow(color: Color(0xCC520E09), offset: Offset(-1.2, 0), blurRadius: 1.5),
        Shadow(color: Color(0xCC520E09), offset: Offset(1.2, 0), blurRadius: 1.5),
        Shadow(color: Color(0xAAFF9C38), blurRadius: 12.0),
      ],
    );
    _sub = build(
      'DNK RADIO',
      17 * sc,
      const Color(0xFFFFD884),
      5.5 * sc,
      FontWeight.w700,
      const [
        Shadow(color: Color(0xD8380D0B), offset: Offset(0, 1.2), blurRadius: 2.0),
        Shadow(color: Color(0x80FFB84D), blurRadius: 7.0),
      ],
    );
  }

  /// Paints Acts I–II fireflies, Act III lantern ascent & phoenix ribbons, and
  /// Act IV Trống Đồng mandala + radiant Việt Nam S-map + caption.
  void paint(Canvas c, Size size, double t) {
    final sec = t * kVipSeconds;
    final sprite = ensureSprite();
    final w = size.width, h = size.height, sc = w / 400.0;
    final hb = vipHeartbeat(sec);
    final buildPulse = vipBuildPulse(sec);

    // Safe-zone map placement: y = 11% .. 67%, leaving 68.5% .. 80.5% for the
    // regal caption (strictly above 82% reaction bar) and keeping Hà Giang inside
    // the bright elliptical vignette core!
    final mapH = h * 0.56;
    final mapW = mapH * VietnamMap.aspect;
    final ox = w * 0.5 - mapW * 0.58;
    final oy = h * 0.11;

    final revealT = smoothstep(kVipRevealSec - 0.35, kVipRevealSec + 0.15, sec);
    final outroFade = 1.0 - smoothstep(11.2, 12.0, sec);

    // ── A. Act III Twin Ascending Golden Phoenix-Light Ribbons (6.15–8.95 s) ──
    if (sec >= 6.10 && sec <= 9.05) {
      _phoenixRibbons(c, size, sc, sec, ox + mapW * 0.46, oy + mapH * 0.48);
    }

    // ── B. Act IV Sacred Golden Bronze Drum (Trống Đồng Đông Sơn) Mandala Halo ──
    if (sec >= kVipRevealSec - 0.25 && outroFade > 0.01) {
      final drumRadius = math.min(mapH * 0.495, w * 0.445);
      _paintTrongDong(c, ox + mapW * 0.46, oy + mapH * 0.48, drumRadius, sec, hb, outroFade);
    }

    // ── C. Act IV Expanding Concentric Lub-Dub Shockwave Rings (8.8 s+) ──
    if (sec >= kVipRevealSec - 0.04 && outroFade > 0.01) {
      _paintShockwaves(c, ox + mapW * 0.45, oy + mapH * 0.48, mapH, sc, sec, hb, outroFade);
    }

    // ── D. Act IV Pulsing S-Map Silhouette, Gold Coastline & Diagonal Shimmer ──
    if (revealT > 0.01 && outroFade > 0.01) {
      _paintMapBodyAndShimmer(c, ox, oy, mapW, mapH, sec, revealT, hb, outroFade);
    }

    // ── E. Build Single `drawRawAtlas` Batch (Fireflies + 320 Lanterns + Auras + Stardust) ──
    var k = 0;
    final f = _f;

    // 1. Ambient warm fireflies (Acts I–II anticipation, fading into Act III launch)
    final ffA = smoothstep(0.3, 1.2, sec) * (1.0 - smoothstep(5.6, 6.7, sec));
    if (ffA > 0.01) {
      for (var i = 0; i < _fireflies; i++) {
        final x = w * (0.10 + 0.80 * hash(i + 900)) + math.sin(sec * 0.95 + i * 1.7) * 16 * sc;
        final y = h * (0.48 + 0.32 * hash(i + 950)) + math.cos(sec * 0.72 + i * 2.1) * 11 * sc;
        final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * 3.4 + i * 2.7));
        final col = i % 3 == 0 ? 0xFFFFE59A : 0xFFC8FF9E;
        k = _put(k, x, y, (2.2 + 1.8 * hash(i + 990)) * sc, 0, col, ffA * tw * 0.85);
      }
    }

    // 2. 320 (130 low tier) Capsule Sky Lanterns: Act III staggered waves -> Act IV S-Map
    if (sec >= kVipLaunchSec && outroFade > 0.01) {
      for (var i = 0; i < f.n; i++) {
        final lt = (sec - f.launch[i]) / f.dur[i];
        if (lt <= 0) continue;
        final u = lt.clamp(0.0, 1.0);
        final e = Curves.easeInOutCubic.transform(u);
        final tx = ox + f.mx[i] * mapW, ty = oy + f.my[i] * mapH;
        final p0x = f.sx[i] * w, p0y = f.sy[i] * h;
        final dLayer = f.depth[i];

        // Graceful cubic Bezier lift + helical vortex swirl peaking mid-flight (Act III)
        final swirlEnv = math.sin(u * math.pi);
        final vortexAngle = u * math.pi * 2.35 * f.swirlDir[i] + hash(i + 800) * 6.28;
        final vortexRad = (dLayer == 1 ? 0.20 : (dLayer == 2 ? 0.14 : 0.11)) * w * swirlEnv;

        final p1x = p0x + (hash(i + 500) - 0.5) * 0.34 * w + math.cos(vortexAngle) * vortexRad * 0.65;
        final p1y = p0y - h * (0.28 + 0.24 * hash(i + 600));
        final p2x = tx + (hash(i + 700) - 0.5) * 0.16 * w + math.sin(vortexAngle) * vortexRad * 0.35;
        final p2y = ty - h * 0.06;

        final v = 1.0 - e;
        final b0 = v * v * v, b1 = 3 * v * v * e, b2 = 3 * v * e * e, b3 = e * e * e;
        var x = b0 * p0x + b1 * p1x + b2 * p2x + b3 * tx;
        var y = b0 * p0y + b1 * p1y + b2 * p2y + b3 * ty;

        final swayPh = hash(i + 800) * 6.283;
        x += math.sin(u * 8.5 + swayPh) * 7.5 * sc * (1 - e);
        if (u >= 1.0) {
          // Gentle alive breathing hover once formed in the Việt Nam map
          x += math.sin(sec * 1.65 + swayPh) * 1.15 * sc;
          y += math.cos(sec * 1.25 + swayPh) * 1.15 * sc;
        }

        final tag = f.heart[i];
        final aIn = smoothstep(0, 0.14, u);
        // Foreground depth-wave lanterns enlarge softly mid-flight (cinematic bokeh!)
        final bokehBoost = dLayer == 2 ? (1.0 + 0.72 * swirlEnv) : (dLayer == 0 ? 0.86 : 1.0 + 0.28 * swirlEnv);
        var r = (10.6 + 5.6 * hash(i + 60)) * sc * bokehBoost * (1.0 + 0.25 * v);
        var tint = i % 4;
        var alpha = aIn * (0.80 + 0.20 * hash(i + 61)) * outroFade;
        final rot = math.sin(u * 7.0 + swayPh) * 0.14 * (1 - e);

        if (tag >= 0) {
          // Hà Nội (0), Đà Nẵng (1), TP.HCM (2)
          r *= (tag == 0 ? 1.85 : 1.55) * (1.0 + 0.30 * hb * revealT);
          tint = 3;
          alpha = aIn * outroFade;
        } else if (tag == -2) {
          // Hoàng Sa & Trường Sa warm glowing clusters
          r *= 1.12 * (1.0 + 0.24 * hb * revealT);
          tint = i.isEven ? 0 : 3;
          alpha = aIn * 0.96 * outroFade;
        } else {
          // Diagonal golden shimmer boosts lantern luminance as the wave passes North -> South
          final waveU = ((sec - 9.1) / 2.1).clamp(-0.2, 1.2);
          final shimmerBand = (sec >= 9.0 && sec <= 11.4)
              ? math.exp(-math.pow((f.my[i] + f.mx[i] * 0.28 - waveU) / 0.12, 2))
              : 0.0;
          r *= 1.0 + 0.22 * hb * revealT + 0.18 * shimmerBand + 0.08 * buildPulse * (1 - revealT);
          if (shimmerBand > 0.45) tint = 3;
        }
        k = _put(k, x, y, r, rot, _tints[tint], alpha, glow: false);
      }
    }

    // 3. Auras: Act III rising horizon glow, Act IV map bloom, reveal flash, city & island halos
    if (sec >= 5.9 && sec <= 9.2) {
      final riseGlow = smoothstep(5.9, 7.6, sec) * (1.0 - smoothstep(8.5, 9.2, sec));
      k = _put(k, w * 0.5, h * 0.66, w * 0.58, 0, 0xFFFFA838, 0.22 * riseGlow);
    }
    if (revealT > 0.01 && outroFade > 0.01) {
      final cx = ox + mapW * 0.45, cy = oy + mapH * 0.48;
      // Soft golden-amber ambient map aura
      k = _put(k, cx, cy, mapH * (0.62 + 0.05 * hb), 0, 0xFFFF9A2E, 0.22 * revealT * outroFade);
      // Majestic golden-white reveal flash peaking right at 8.80 s
      final fl = math.exp(-math.pow((sec - (kVipRevealSec + 0.03)) / 0.24, 2)).toDouble();
      if (fl > 0.01) {
        k = _put(k, cx, cy, mapH * 0.96, 0, 0xFFFFF4CC, 0.58 * fl);
      }
      // City beacon halos (Hà Nội crimson-gold, Đà Nẵng & TP.HCM radiant gold)
      for (var i = 0; i < _cities.length; i++) {
        k = _put(
          k,
          ox + _cities[i].dx * mapW,
          oy + _cities[i].dy * mapH,
          (i == 0 ? 40 : 26) * sc * (1 + 0.42 * hb),
          0,
          i == 0 ? 0xFFFF4626 : 0xFFFFDE7A,
          (i == 0 ? 0.70 : 0.58) * revealT * outroFade,
        );
      }
      // Hoàng Sa & Trường Sa warm island glow halos
      k = _put(
        k,
        ox + VietnamMap.hoangSaCenter.dx * mapW,
        oy + VietnamMap.hoangSaCenter.dy * mapH,
        24 * sc * (1 + 0.25 * hb),
        0,
        0xFFFFBE55,
        0.42 * revealT * outroFade,
      );
      k = _put(
        k,
        ox + VietnamMap.truongSaCenter.dx * mapW,
        oy + VietnamMap.truongSaCenter.dy * mapH,
        28 * sc * (1 + 0.25 * hb),
        0,
        0xFFFFBE55,
        0.44 * revealT * outroFade,
      );
    }

    // 4. Twinkling gold stardust on & around the revealed map (also in single drawRawAtlas!)
    final shim = smoothstep(kVipRevealSec + 0.05, kVipRevealSec + 0.45, sec) * outroFade;
    if (shim > 0.01) {
      for (var i = 0; i < _sparkles; i++) {
        final onMap = i < (_sparkles * 0.65);
        final double sxPos;
        final double syPos;
        if (onMap) {
          final p = (i * f.n ~/ (_sparkles * 0.65)).clamp(0, f.n - 1);
          sxPos = ox + f.mx[p] * mapW;
          syPos = oy + f.my[p] * mapH;
        } else {
          // Surrounding golden stardust drifting gently around the Trống Đồng halo
          final a = hash(i + 2100) * math.pi * 2 + sec * 0.14;
          final rr = mapH * (0.28 + 0.28 * hash(i + 2200));
          sxPos = ox + mapW * 0.46 + math.cos(a) * rr * 0.85;
          syPos = oy + mapH * 0.48 + math.sin(a) * rr;
        }
        final tw = math.max(0.0, math.sin(sec * 6.8 + i * 1.9));
        final col = i % 3 == 0 ? 0xFFFFE38E : 0xFFFFFFFF;
        k = _put(k, sxPos, syPos, (2.6 + 4.8 * tw) * sc, 0, col, shim * tw * 0.92);
      }
    }

    lastDrawnEntries = k;
    if (sprite != null && k > 0) {
      c.drawRawAtlas(
        sprite,
        Float32List.sublistView(_xf, 0, k * 4),
        Float32List.sublistView(_rect, 0, k * 4),
        Int32List.sublistView(_col, 0, k),
        BlendMode.modulate,
        null,
        _atlasPaint,
      );
    }

    // ── F. Act IV Flowing North-to-South Golden Light Thread, Hà Nội Star, Beacons & Sea Ripples ──
    if (revealT > 0.01 && outroFade > 0.01) {
      _paintGoldenThreadAndBeacons(c, ox, oy, mapW, mapH, sc, sec, revealT, hb, outroFade);
      _paintIslandSeaRipples(c, ox, oy, mapW, mapH, sc, sec, revealT, outroFade);
    }

    // ── G. Act IV Drifting Pink Lotus Petals & Bamboo Leaves + Regal Safe-Zone Caption ──
    if (sec > 8.45 && outroFade > 0.01) {
      _petals(c, w, h, sc, sec, outroFade);
    }
    if (sec > kVipRevealSec + 0.02 && outroFade > 0.01) {
      _title_(c, w, h, sc, sec, ox, oy, mapW, mapH, hb, outroFade);
    }
  }

  void _paintTrongDong(
    Canvas c,
    double cx,
    double cy,
    double targetRadius,
    double sec,
    double hb,
    double outroFade,
  ) {
    final fadeIn = smoothstep(kVipRevealSec - 0.25, kVipRevealSec + 0.35, sec);
    final drumFade = (fadeIn * outroFade).clamp(0.0, 1.0);
    if (drumFade <= 0.01) return;

    final pic = ensureTrongDongPicture();
    final rot = math.max(0.0, sec - kVipRevealSec) * 0.12;
    final scale = (targetRadius / _drumRefRadius) * (0.94 + 0.06 * fadeIn) * (1.0 + 0.016 * hb);

    c.save();
    c.translate(cx, cy);
    c.rotate(rot);
    c.scale(scale, scale);
    // Steady state (9.15–11.2 s) draws directly with ZERO saveLayer (< 0.1 ms)!
    if (drumFade < 0.96) {
      _drumLayer.color = Color.fromRGBO(255, 255, 255, drumFade);
      c.saveLayer(const Rect.fromLTRB(-208, -208, 208, 208), _drumLayer);
      c.drawPicture(pic);
      c.restore();
    } else {
      c.drawPicture(pic);
    }
    c.restore();
  }

  void _paintShockwaves(
    Canvas c,
    double cx,
    double cy,
    double mapH,
    double sc,
    double sec,
    double hb,
    double outroFade,
  ) {
    final center = Offset(cx, cy);
    // 1. Grand reveal 3-ring concentric shockwave at 8.80 s
    final dt = sec - kVipRevealSec;
    if (dt >= 0 && dt < 1.15) {
      const specs = [
        (0.00, 0.90, Color(0xFFFFF2C4), 3.0),
        (0.08, 0.95, Color(0xFFFFC857), 2.2),
        (0.18, 1.02, Color(0xFFFF7A3C), 1.5),
      ];
      for (final sp in specs) {
        final u = ((dt - sp.$1) / sp.$2).clamp(0.0, 1.0);
        if (u <= 0 || u >= 1) continue;
        final ease = 1.0 - math.pow(1.0 - u, 3).toDouble();
        final r = mapH * (0.10 + 0.56 * ease);
        final alpha = (1.0 - u) * (1.0 - u) * 0.62 * outroFade;
        c.drawCircle(
          center,
          r,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (sp.$4 * (1.0 - u * 0.6)) * sc
            ..color = withA(sp.$3, alpha),
        );
      }
    }
    // 2. Gentle recurring lub-dub heartbeat ring pulse at 1.15 Hz
    if (dt >= 0.45 && sec < 11.75) {
      final ph = ((sec - kVipRevealSec) * kVipSettledHeartbeatHz) % 1.0;
      final r = mapH * (0.20 + 0.34 * Curves.easeOutCubic.transform(ph));
      final a = (1.0 - ph) * 0.20 * outroFade;
      c.drawCircle(
        center,
        r,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * sc
          ..color = withA(const Color(0xFFFFDC88), a),
      );
    }
  }

  void _paintMapBodyAndShimmer(
    Canvas c,
    double ox,
    double oy,
    double mapW,
    double mapH,
    double sec,
    double revealT,
    double hb,
    double outroFade,
  ) {
    final fillA = (revealT * (0.32 + 0.16 * hb) * outroFade).clamp(0.0, 1.0);
    _silFill.colorFilter = _alphaSteps[(fillA * 20).round()];
    final edgeA = (revealT * outroFade).clamp(0.0, 1.0);
    _silGlowEdge.color = withA(const Color(0xFFFFAE3D), 0.34 * edgeA);
    _silEdge.color = withA(const Color(0xFFFFEA9E), 0.85 * edgeA);

    c.save();
    c.translate(ox, oy);
    c.scale(mapW, mapH);
    c.drawPath(_silhouette, _silFill);

    // Diagonal Golden Shimmer Wave sweeping smoothly North -> South across 9.1–11.2 s
    if (sec >= 9.05 && sec <= 11.35) {
      final u = ((sec - 9.10) / 2.10).clamp(0.0, 1.0);
      final waveEnv = smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.85, 1.0, u)) * outroFade;
      if (waveEnv > 0.01) {
        final sweepY = lerp(-0.28, 1.28, Curves.easeInOutSine.transform(u));
        c.save();
        c.clipPath(_silhouette);
        c.drawRect(
          const Rect.fromLTWH(-0.1, -0.1, 1.2, 1.2),
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.linear(
              Offset(0.0, sweepY - 0.16),
              Offset(0.45, sweepY + 0.16),
              [
                withA(const Color(0xFFFFF4C8), 0.0),
                withA(const Color(0xFFFFE592), 0.42 * waveEnv),
                withA(const Color(0xFFFFFFFF), 0.62 * waveEnv),
                withA(const Color(0xFFFFD466), 0.35 * waveEnv),
                withA(const Color(0xFFFFF4C8), 0.0),
              ],
              const [0.0, 0.34, 0.50, 0.66, 1.0],
            ),
        );
        c.restore();
      }
    }

    c.drawPath(_silhouette, _silGlowEdge);
    c.drawPath(_silhouette, _silEdge);
    c.restore();
  }

  void _paintGoldenThreadAndBeacons(
    Canvas c,
    double ox,
    double oy,
    double mapW,
    double mapH,
    double sc,
    double sec,
    double revealT,
    double hb,
    double outroFade,
  ) {
    final fade = revealT * outroFade;

    // 1. Delicate Flowing Golden Light Thread linking Hà Nội -> Đà Nẵng -> TP. Hồ Chí Minh
    final threadGrow = smoothstep(kVipRevealSec, kVipRevealSec + 0.70, sec);
    if (threadGrow > 0.01) {
      c.save();
      c.translate(ox, oy);
      c.scale(mapW, mapH);
      c.drawPath(
        _spine,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.018
          ..color = withA(const Color(0xFFFFCA58), 0.32 * threadGrow * fade),
      );
      c.drawPath(
        _spine,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.0065
          ..color = withA(const Color(0xFFFFF5CC), 0.78 * threadGrow * fade),
      );
      c.restore();

      // Travelling luminous golden light bead gliding smoothly North -> South
      final beadU = ((sec - kVipRevealSec) * 0.52) % 1.0;
      final segF = beadU * (_spinePts.length - 1);
      final idx = segF.floor().clamp(0, _spinePts.length - 2);
      final frac = segF - idx;
      final bp = Offset.lerp(_spinePts[idx], _spinePts[idx + 1], frac)!;
      final bWorld = Offset(ox + bp.dx * mapW, oy + bp.dy * mapH);
      star4(c, bWorld, (6.0 + 2.5 * hb) * sc, const Color(0xFFFFF7D6), 0.92 * threadGrow * fade);
    }

    // 2. Bright golden beacon lanterns at Đà Nẵng (1) & TP. Hồ Chí Minh (2)
    for (var i = 1; i < _cities.length; i++) {
      final pos = Offset(ox + _cities[i].dx * mapW, oy + _cities[i].dy * mapH);
      final r = (6.8 + 1.8 * hb) * sc * revealT;
      c.drawCircle(
        pos,
        r * 1.45,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 * sc
          ..color = withA(const Color(0xFFFFE38E), 0.65 * fade),
      );
      star4(c, pos, (8.5 + 3.0 * hb) * sc * revealT, const Color(0xFFFFF2BC), 0.95 * fade);
      glowDot(c, pos, 2.8 * sc, const Color(0xFFFFE588), 0.95 * fade);
    }

    // 3. Radiant 5-pointed Golden Star with crimson rim & pulsing light ripples over Hà Nội
    final hn = Offset(ox + _cities.first.dx * mapW, oy + _cities.first.dy * mapH);
    // Pulsing concentric light ripples around Hà Nội
    for (var rIdx = 0; rIdx < 2; rIdx++) {
      final rPh = ((sec - kVipRevealSec) * kVipSettledHeartbeatHz + rIdx * 0.45) % 1.0;
      final rad = (13.0 + 26.0 * Curves.easeOut.transform(rPh)) * sc;
      c.drawCircle(
        hn,
        rad,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.6 * (1 - rPh) + 0.4) * sc
          ..color = withA(const Color(0xFFFFDF76), (1 - rPh) * 0.58 * fade),
      );
    }
    final sr = 17.0 * sc * (1.0 + 0.18 * hb) * revealT;
    c.save();
    c.translate(hn.dx, hn.dy);
    // Subtle dark-crimson halo shadow so the star pops like a royal jewel over bright lanterns
    _starPaint.color = const Color(0xFF4A0805).withValues(alpha: 0.48 * fade);
    c.save();
    c.scale(sr * 1.48, sr * 1.48);
    c.drawPath(_star, _starPaint);
    c.restore();
    // Crisp crimson-red outer border
    c.scale(sr * 1.32, sr * 1.32);
    _starPaint.color = const Color(0xFFCF1912).withValues(alpha: 0.98 * fade);
    c.drawPath(_star, _starPaint);
    // Rich imperial golden 5-point star interior
    c.scale(0.74, 0.74);
    _starPaint.color = const Color(0xFFFFD832).withValues(alpha: fade);
    c.drawPath(_star, _starPaint);
    // Warm sunlit inner core highlight
    c.scale(0.46, 0.46);
    _starPaint.color = const Color(0xFFFFF8CC).withValues(alpha: 0.72 * fade);
    c.drawPath(_star, _starPaint);
    c.restore();
  }

  void _paintIslandSeaRipples(
    Canvas c,
    double ox,
    double oy,
    double mapW,
    double mapH,
    double sc,
    double sec,
    double revealT,
    double outroFade,
  ) {
    final fade = revealT * outroFade;
    const islands = [VietnamMap.hoangSaCenter, VietnamMap.truongSaCenter];
    for (var idx = 0; idx < islands.length; idx++) {
      final ctr = Offset(ox + islands[idx].dx * mapW, oy + islands[idx].dy * mapH);
      for (var ring = 0; ring < 2; ring++) {
        final ph = ((sec * 0.58) + idx * 0.35 + ring * 0.50) % 1.0;
        final rx = (11.0 + 20.0 * Curves.easeOut.transform(ph)) * sc;
        final ry = rx * 0.72;
        final a = (1.0 - ph) * 0.36 * fade;
        c.drawOval(
          Rect.fromCenter(center: ctr, width: rx * 2, height: ry * 2),
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.15 * (1 - ph) + 0.35) * sc
            ..color = withA(ring == 0 ? const Color(0xFFFFDF8A) : const Color(0xFF8BE4FF), a),
        );
      }
    }
  }

  /// Twin ascending golden phoenix-light ribbons spiraling upward during Act III (6.15–8.95 s).
  void _phoenixRibbons(Canvas c, Size size, double sc, double sec, double cx, double targetY) {
    final w = size.width, h = size.height;
    final u = ((sec - 6.15) / (kVipRevealSec - 6.15)).clamp(0.0, 1.0);
    final env = smoothstep(6.15, 6.60, sec) * (1.0 - smoothstep(kVipRevealSec - 0.15, kVipRevealSec + 0.25, sec));
    if (env <= 0.01) return;

    const steps = 30;
    for (var rib = 0; rib < 2; rib++) {
      final phase = rib * math.pi;
      final headFrac = Curves.easeOutCubic.transform(u);
      final tailFrac = math.max(0.0, headFrac - 0.56);
      final colOuter = rib == 0 ? const Color(0xFFFFB23C) : const Color(0xFFFF824A);
      final colCore = rib == 0 ? const Color(0xFFFFF3C6) : const Color(0xFFFFDC8C);

      Offset pointAt(double f) {
        final y = lerp(h * 0.73, targetY - h * 0.13, f);
        final rad = w * (0.25 * (1.0 - 0.50 * f) + 0.035 * math.sin(f * 6.0));
        final ang = f * math.pi * 3.1 + sec * 2.1 + phase;
        return Offset(cx + math.cos(ang) * rad, y);
      }

      // Tapered silky segments (feathered tail -> glowing mid -> luminous phoenix head)
      var prev = pointAt(tailFrac);
      for (var i = 1; i <= steps; i++) {
        final s = i / steps; // 0 = tail, 1 = head
        final f = lerp(tailFrac, headFrac, s);
        final curr = pointAt(f);
        final taper = math.pow(s, 1.35).toDouble();
        final segAlpha = smoothstep(0.0, 0.25, s) * env;

        // Soft amber bloom wake
        c.drawLine(
          prev,
          curr,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..strokeCap = StrokeCap.round
            ..strokeWidth = (3.0 + 11.0 * taper) * sc
            ..maskFilter = blurMask(5.0 * sc)
            ..color = withA(colOuter, 0.22 * segAlpha),
        );
        // Silky mid golden ribbon
        c.drawLine(
          prev,
          curr,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..strokeCap = StrokeCap.round
            ..strokeWidth = (0.8 + 2.8 * taper) * sc
            ..color = withA(colOuter, 0.58 * segAlpha),
        );
        // Fine incandescent spine
        c.drawLine(
          prev,
          curr,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..strokeCap = StrokeCap.round
            ..strokeWidth = (0.4 + 0.9 * taper) * sc
            ..color = withA(colCore, 0.72 * segAlpha),
        );
        // Trailing golden feather-sparks
        if (i % 4 == 0 && s > 0.2) {
          final jitter = Offset(
            (hash(i * 13 + rib * 71) - 0.5) * 14 * sc * (1 - s * 0.5),
            (hash(i * 19 + rib * 37) - 0.5) * 10 * sc,
          );
          glowDot(c, curr + jitter, (0.9 + 1.1 * s) * sc, colCore, 0.72 * segAlpha);
        }
        prev = curr;
      }

      // Radiant phoenix head flare
      star4(c, prev, 9.0 * sc, const Color(0xFFFFF8DC), 0.96 * env);
      softGlow(c, prev, 18 * sc, 18 * sc, colOuter, 0.45 * env);
    }
  }

  int _put(int k, double x, double y, double r, double rot, int argb, double alpha,
      {bool glow = true}) {
    if (k >= _cap) return k;
    final s = r * 2 / 64;
    final cs = s * math.cos(rot), sn = s * math.sin(rot);
    final i = k * 4;
    _xf[i] = cs;
    _xf[i + 1] = sn;
    _xf[i + 2] = x - cs * 32 + sn * 32;
    _xf[i + 3] = y - sn * 32 - cs * 32;
    _rect[i] = glow ? 64 : 0;
    _rect[i + 2] = glow ? 128 : 64;
    final a = (alpha.clamp(0.0, 1.0) * 255).round();
    _col[k] = (a << 24) | (argb & 0x00FFFFFF);
    return k + 1;
  }

  void _petals(Canvas c, double w, double h, double sc, double sec, double outroFade) {
    final n = math.max(10, _gov.scale(28));
    for (var i = 0; i < n; i++) {
      final st = 8.45 + 1.45 * hash(i + 1200);
      final u = (sec - st) / 2.8;
      if (u <= 0 || u >= 1) continue;
      final x = w * (0.06 + 0.88 * hash(i + 1300)) + math.sin(u * 5.2 + i) * 20 * sc;
      final y = h * (-0.04 + 0.96 * u);
      final fade = smoothstep(0, 0.15, u) * (1 - smoothstep(0.75, 1, u)) * outroFade;
      if (fade <= 0.01) continue;
      final leaf = i % 3 == 0;
      final col = leaf
          ? (i % 6 == 0 ? const Color(0xFF9EE08A) : const Color(0xFF7EC87A))
          : (i.isEven ? const Color(0xFFFFB8CF) : const Color(0xFFFFD4E3));
      _petalPaint.color = col.withValues(alpha: 0.78 * fade);
      c.save();
      c.translate(x, y);
      c.rotate(sec * (1.1 + hash(i + 1400)) + i);
      final flip = 0.55 + 0.45 * math.sin(sec * 3.4 + i).abs();
      c.scale((leaf ? 3.1 : 5.0) * sc * flip, (leaf ? 9.0 : 7.0) * sc);
      c.drawPath(leaf ? _leaf : _petal, _petalPaint);
      c.restore();
    }
  }

  void _title_(Canvas c, double w, double h, double sc, double sec, double ox, double oy,
      double mapW, double mapH, double hb, double outroFade) {
    _ensureText(w, sc);
    final a = (smoothstep(kVipRevealSec + 0.05, kVipRevealSec + 0.65, sec) * outroFade).clamp(0.0, 1.0);
    if (a <= 0.01) return;

    // Caption sits cleanly in y ≈ 68.5%..80.5% (< 82% safe-zone limit above reaction bar).
    final ty = oy + mapH + 10 * sc;
    final crestY = ty + 6 * sc;

    // Flanking subtle imperial gold filigree lines + small golden star crest
    final linePaint = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 * sc
      ..shader = ui.Gradient.linear(
        Offset(w * 0.24, crestY),
        Offset(w * 0.76, crestY),
        [
          withA(const Color(0xFFFFD478), 0.0),
          withA(const Color(0xFFFFE59A), 0.55 * a),
          withA(const Color(0xFFFFD478), 0.0),
          withA(const Color(0xFFFFE59A), 0.55 * a),
          withA(const Color(0xFFFFD478), 0.0),
        ],
        const [0.0, 0.36, 0.50, 0.64, 1.0],
      );
    c.drawLine(Offset(w * 0.24, crestY), Offset(w * 0.44, crestY), linePaint);
    c.drawLine(Offset(w * 0.56, crestY), Offset(w * 0.76, crestY), linePaint);

    _petalPaint.color = const Color(0xFFFFE28A).withValues(alpha: a);
    c.save();
    c.translate(w * 0.5, crestY);
    final starSc = 7.2 * sc * (1.0 + 0.14 * hb);
    c.scale(starSc, starSc);
    c.drawPath(_star, _petalPaint);
    c.restore();

    final textTop = ty + 14 * sc;
    final rect = Rect.fromLTWH(0, textTop - 4 * sc, w, 92 * sc);
    _textLayer.color = Color.fromRGBO(255, 255, 255, a);
    c.saveLayer(rect, _textLayer);
    c.drawParagraph(_title!, Offset(0, textTop));
    c.drawParagraph(_sub!, Offset(0, textTop + 49 * sc));
    c.restore();
  }
}
