/// Act III & IV of the 12.0 s 1,000-xu VIP gift ("Vũ Điệu Sao Băng VIP"):
/// - Act III (6.2–8.8 s): 320 (130 low tier) luminous capsule sky lanterns rise
///   from the highland village in staggered depth waves alongside twin smooth
///   zero-blur golden phoenix-light ribbons.
/// - Act IV (8.8–12.0 s): Majestic reveal flash & concentric lub-dub shockwave
///   rings, pre-baked 1-blit `ui.Image` Sacred Golden Trống Đồng Đông Sơn +
///   Cồng Chiêng mandala rotating behind the sculpted Catmull-Rom S-shaped
///   Việt Nam map + Đảo Phú Quốc, jewel-balanced lantern constellation, Hà Nội
///   5-point star, Đà Nẵng & TP.HCM beacons linked by a flowing North-to-South
///   golden silk vein, Hoàng Sa & Trường Sa with golden island marks & sea
///   ripples, pearlescent shimmer wave, lotus petals, and regal safe-zone caption.
///
/// 60 FPS Zero-Lag Performance Contract:
/// - ZERO `MaskFilter.blur` per frame (blur used only once during static sprite baking).
/// - Pre-baked `ui.Image` Trống Đồng + Cồng Chiêng mandala -> 1 GPU texture blit
///   per frame with ZERO `saveLayer`.
/// - Every lantern, firefly, aura, phoenix spark, and stardust sparkle is ONE
///   entry of a single preallocated `drawRawAtlas` call over a 128×64 atlas.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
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
    // Perimeter + organic interior sampling
    const perimCount = 164;
    final body = VietnamMap.sample(count: perimCount, fillRows: 42);
    final need = n - slots.length;
    for (var k = 0; k < need; k++) {
      final idx = (k * body.length ~/ need).clamp(0, body.length - 1);
      final p = body[idx];
      final jit = k >= body.length ? 0.008 : 0.0;
      slots.add(p.translate((hash(k + 41) - 0.5) * jit, (hash(k + 77) - 0.5) * jit));
      // Mark coastline perimeter lanterns (-3) vs interior fill lanterns (-1)
      heart.add(idx < perimCount ? -3 : -1);
    }

    // Deterministic shuffled assignment so rising waves spread organically across the map.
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

      // 3 depth waves: 0 = distant hillside (~35%), 1 = mid village vortex (~53%),
      // 2 = foreground large soft-bokeh hero lanterns (~12%, never on island micro-nodes).
      final rDepth = hash(i + 1700);
      final dLayer = hTag == -2 ? 0 : (rDepth < 0.35 ? 0 : (rDepth < 0.88 ? 1 : 2));
      depth[i] = dLayer;

      if (dLayer == 0) {
        sx[i] = 0.08 + 0.84 * hash(i + 100);
        sy[i] = 0.52 + 0.14 * hash(i + 200);
        launch[i] = kVipLaunchSec + 0.14 + 0.94 * hash(i + 300);
      } else if (dLayer == 1) {
        sx[i] = 0.50 + (hash(i + 100) - 0.5) * 0.62;
        sy[i] = 0.62 + 0.16 * hash(i + 200);
        launch[i] = kVipLaunchSec + 0.03 + 0.96 * hash(i + 300);
      } else {
        sx[i] = 0.14 + 0.72 * hash(i + 100);
        sy[i] = 0.71 + 0.16 * hash(i + 200);
        launch[i] = kVipLaunchSec + 0.58 * hash(i + 300);
      }
      // Guarantee every lantern settles smoothly into the S-shape by kVipRevealSec (8.8 s).
      final maxFlight = (kVipRevealSec - 0.04 - launch[i]).clamp(1.08, 1.50);
      dur[i] = math.min(maxFlight, 1.18 + 0.34 * hash(i + 400));
      swirlDir[i] = (i.isEven ? 1.0 : -1.0) * (0.62 + 0.72 * hash(i + 910));
    }
  }

  final int n;
  late final Float32List mx, my, sx, sy, launch, dur, swirlDir;
  late final Int8List heart, depth;

  static final Map<int, _Field> _cache = <int, _Field>{};
  static _Field of(int n) => _cache.putIfAbsent(n, () => _Field(n));
}

/// Exact shared geometry locking the rotating Trống Đồng Đông Sơn and the
/// S-shaped Việt Nam map onto ONE mathematically aligned centerpiece axis.
class VipFinaleLayout {
  const VipFinaleLayout({
    required this.center,
    required this.drumRadius,
    required this.ox,
    required this.oy,
    required this.mapW,
    required this.mapH,
  });

  final Offset center;
  final double drumRadius;
  final double ox;
  final double oy;
  final double mapW;
  final double mapH;

  /// Screen position of the S-map's visual centroid `(0.545, 0.500)`.
  Offset get mapVisualCenter => Offset(ox + mapW * 0.545, oy + mapH * 0.500);

  /// Screen-space bounding rect of the mainland S-map unit box `(0..1)`.
  Rect get mapRect => Rect.fromLTWH(ox, oy, mapW, mapH);
}

class VipFinale {
  VipFinale({GiftDensityGovernor? governor})
      : _gov = governor ?? GiftDensityGovernor.instance;

  /// Computes the dead-center unified layout for the Trống Đồng Bronze Drum
  /// and S-shaped Việt Nam map (with Phú Quốc, Hoàng Sa & Trường Sa).
  static VipFinaleLayout computeLayout(Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.50;
    final cy = h * 0.388;
    final drumRadius = math.min(w * 0.445, h * 0.278);
    // Size the S-map proportionally to the Bronze Drum so Lũng Cú -> Cà Mau
    // nests regally INSIDE the ornate golden drum (with ~16% rim clearance top
    // & bottom) and Hoàng Sa + Trường Sa gleam cleanly within the drum & halo.
    final mapH = drumRadius * 1.68;
    final mapW = mapH * VietnamMap.aspect;
    final ox = cx - mapW * 0.545;
    final oy = cy - mapH * 0.500;
    return VipFinaleLayout(
      center: Offset(cx, cy),
      drumRadius: drumRadius,
      ox: ox,
      oy: oy,
      mapW: mapW,
      mapH: mapH,
    );
  }

  /// 320 lanterns on high tier, 130 on low tier.
  static int lanternCountFor(GiftDensityGovernor g) => math.max(130, g.scale(320));

  /// Atlas entries drawn last frame (inspected by object-count tests).
  int lastDrawnEntries = 0;

  /// Per-frame MaskFilter.blur invocations (guaranteed 0!).
  int lastFrameBlurCount = 0;

  /// Whether the pre-baked Trống Đồng + Cồng Chiêng `ui.Image` is ready.
  bool get drumImageReady => _trongDongImg != null;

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
    0xFFFFEEA8, // pale champagne ivory-gold
  ];
  static ui.Image? _sprite;
  static bool _spriteTried = false;

  /// Builds the 128×64 sprite sheet ONCE:
  /// - Left  64×64: soft rounded capsule sky lantern.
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
            Color(0x74FF9E44),
            Color(0x28E54828),
            Color(0x00E54828),
          ], const [0.0, 0.28, 0.60, 1.0]),
      );

      // 2. Soft capsule sky-lantern body (1 : 1.30 ratio)
      final body = RRect.fromRectAndCorners(
        Rect.fromCenter(center: ctr.translate(0, 0.8), width: 15.6, height: 20.2),
        topLeft: const Radius.circular(7.4),
        topRight: const Radius.circular(7.4),
        bottomLeft: const Radius.circular(5.4),
        bottomRight: const Radius.circular(5.4),
      );
      c.drawRRect(
        body.inflate(3.2),
        Paint()
          ..shader = ui.Gradient.radial(ctr.translate(0, 0.8), 14.5, const [
            Color(0x88FF9638),
            Color(0x36FF6E24),
            Color(0x00FF6E24),
          ], const [0.0, 0.55, 1.0]),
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

      // Vertical silk-rib highlights inside capsule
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

      // Right 64×64: pure soft glow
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

  // ---- Pre-baked ONCE 512×512 (256×256 on Web) Trống Đồng + 384×384 (224×224 on Web) Outer Halo ----
  static int get _drumTexSize => kIsWeb ? 256 : 512;
  static int get _haloTexSize => kIsWeb ? 224 : 384;
  static const double _drumRefRadius = 200.0;
  static ui.Image? _trongDongImg;
  static ui.Image? _outerHaloImg;
  static bool _drumTried = false;
  static bool _haloTried = false;

  /// Pre-bakes the intricate 3D-embossed Imperial Gold & Burnished Bronze Drum
  /// (Trống Đồng Đông Sơn) + Cồng Chiêng mandala ONCE into a crisp `ui.Image`
  /// so majestic rotation every frame costs 1 GPU texture blit, ZERO
  /// `MaskFilter.blur`, and ZERO `saveLayer`!
  static ui.Image? ensureTrongDongImage() {
    if (_trongDongImg != null || _drumTried) return _trongDongImg;
    _drumTried = true;
    try {
      final rec = ui.PictureRecorder();
      final s = _drumTexSize;
      final c = Canvas(rec, Rect.fromLTWH(0, 0, s.toDouble(), s.toDouble()));
      c.translate(s * 0.5, s * 0.5);
      final fitScale = (s * 0.5 - 10.0) / _drumRefRadius;
      c.scale(fitScale, fitScale);

      const goldSpec = Color(0xFFFFFCE2);
      const goldBright = Color(0xFFFFEE9C);
      const goldMid = Color(0xFFFFC952);
      const goldDeep = Color(0xFFD68822);
      const bronzeDark = Color(0xFF3A1806);

      // 1. Solid burnished antique-bronze & molten-gold medallion backing so the
      //    Bronze Drum reads with regal museum-grade contrast over ANY live room!
      c.drawCircle(
        Offset.zero,
        _drumRefRadius + 6.0,
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, _drumRefRadius + 6.0, [
            withA(const Color(0xFF54280B), 0.90),
            withA(const Color(0xFF3C1B08), 0.86),
            withA(const Color(0xFF2B1306), 0.82),
            withA(const Color(0xFF45210A), 0.78),
            withA(goldMid, 0.52),
            withA(goldDeep, 0.0),
          ], const [0.0, 0.34, 0.68, 0.90, 0.96, 1.0]),
      );
      // Warm sunlit imperial gold sheen radiating from the central Mặt Trời
      c.drawCircle(
        Offset.zero,
        _drumRefRadius,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(Offset.zero, _drumRefRadius, [
            withA(goldSpec, 0.42),
            withA(goldBright, 0.24),
            withA(goldMid, 0.14),
            withA(goldDeep, 0.08),
            withA(goldDeep, 0.0),
          ], const [0.0, 0.26, 0.58, 0.88, 1.0]),
      );

      // High-contrast 3D embossed relief brushes
      final reliefShadow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = withA(bronzeDark, 0.78);
      final reliefFillShadow = Paint()
        ..style = PaintingStyle.fill
        ..color = withA(bronzeDark, 0.76);
      final ringStroke = Paint()
        ..style = PaintingStyle.stroke
        ..color = withA(goldBright, 0.92);
      final fineStroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = withA(goldMid, 0.84);
      final fillGold = Paint()
        ..style = PaintingStyle.fill
        ..color = withA(goldBright, 0.88);
      final fillSoft = Paint()
        ..style = PaintingStyle.fill
        ..color = withA(goldMid, 0.68);

      // 2. Central 16-ray 3D-Embossed Star Sunburst (Mặt Trời 16 cánh) + raised gong boss
      c.drawCircle(
        const Offset(1.5, 1.5),
        17.0,
        reliefFillShadow,
      );
      c.drawCircle(
        Offset.zero,
        16.6,
        Paint()
          ..shader = ui.Gradient.radial(const Offset(-4.5, -4.5), 19.5, [
            withA(goldSpec, 0.96),
            withA(goldMid, 0.82),
            withA(goldDeep, 0.62),
          ], const [0.0, 0.52, 1.0]),
      );
      c.drawCircle(Offset.zero, 21.0, ringStroke..strokeWidth = 2.0);

      const rays = 16;
      const step = math.pi * 2 / rays;
      final starPath = Path();
      for (var i = 0; i < rays; i++) {
        final a = i * step;
        final aL = a - step * 0.28;
        final aR = a + step * 0.28;
        starPath
          ..moveTo(math.cos(aL) * 21.0, math.sin(aL) * 21.0)
          ..lineTo(math.cos(a) * 63.5, math.sin(a) * 63.5)
          ..lineTo(math.cos(aR) * 21.0, math.sin(aR) * 21.0)
          ..close();
      }
      c.drawPath(starPath.shift(const Offset(1.4, 1.4)), reliefFillShadow);
      c.drawPath(starPath, fillGold);
      c.drawPath(starPath, fineStroke);

      // Nested peacock-feather V chevrons + sacred eye dot between every pair of rays
      final chevronPath = Path();
      for (var i = 0; i < rays; i++) {
        final mid = (i + 0.5) * step;
        c.drawCircle(Offset(math.cos(mid) * 58.2, math.sin(mid) * 58.2), 1.9, fillGold);
        for (var k = 0; k < 3; k++) {
          final rTip = 32.0 + k * 9.5;
          final rBase = 56.5;
          final spread = step * (0.24 - k * 0.045);
          chevronPath
            ..moveTo(math.cos(mid - spread) * rBase, math.sin(mid - spread) * rBase)
            ..lineTo(math.cos(mid) * rTip, math.sin(mid) * rTip)
            ..lineTo(math.cos(mid + spread) * rBase, math.sin(mid + spread) * rBase);
        }
      }
      c.drawPath(chevronPath, fineStroke);

      // 3. Concentric Geometric Đông Sơn Relief Border Rings
      for (final spec in const [
        (65.5, 2.0),
        (71.5, 1.2),
        (83.0, 1.8),
        (88.0, 1.2),
        (108.0, 1.9),
        (113.0, 1.2),
        (130.0, 1.8),
        (168.0, 2.0),
        (174.5, 1.2),
        (190.0, 2.1),
        (196.5, 2.8),
        (200.0, 1.3),
      ]) {
        c.drawCircle(const Offset(1.1, 1.1), spec.$1, reliefShadow..strokeWidth = spec.$2);
        ringStroke.strokeWidth = spec.$2;
        c.drawCircle(Offset.zero, spec.$1, ringStroke);
      }

      // Inner pearl dot band (r = 68.5) + sawtooth band (r = 72.5..82)
      for (var i = 0; i < 48; i++) {
        final a = i * math.pi * 2 / 48;
        c.drawCircle(Offset(math.cos(a) * 68.5, math.sin(a) * 68.5), 1.65, fillGold);
      }
      final innerTeeth = Path();
      const nInner = 48;
      for (var i = 0; i < nInner; i++) {
        final a0 = i * math.pi * 2 / nInner;
        final aMid = (i + 0.5) * math.pi * 2 / nInner;
        final a1 = (i + 1) * math.pi * 2 / nInner;
        innerTeeth
          ..moveTo(math.cos(a0) * 72.5, math.sin(a0) * 72.5)
          ..lineTo(math.cos(aMid) * 82.0, math.sin(aMid) * 82.0)
          ..lineTo(math.cos(a1) * 72.5, math.sin(a1) * 72.5);
      }
      c.drawPath(innerTeeth, fineStroke);

      // 4. Authentic Tangent-Circle Scroll Ring (Vòng tròn tiếp tuyến, r = 98)
      const nCircles = 24;
      const rScroll = 98.0;
      const rMedallion = 6.2;
      final tangents = Path();
      for (var i = 0; i < nCircles; i++) {
        final a = i * math.pi * 2 / nCircles;
        final nextA = (i + 1) * math.pi * 2 / nCircles;
        final p = Offset(math.cos(a) * rScroll, math.sin(a) * rScroll);
        c.drawCircle(p, rMedallion, fineStroke);
        c.drawCircle(p, 2.3, fillGold);
        final pFrom = Offset(
          math.cos(a + 0.06) * (rScroll + rMedallion),
          math.sin(a + 0.06) * (rScroll + rMedallion),
        );
        final pTo = Offset(
          math.cos(nextA - 0.06) * (rScroll - rMedallion),
          math.sin(nextA - 0.06) * (rScroll - rMedallion),
        );
        tangents
          ..moveTo(pFrom.dx, pFrom.dy)
          ..lineTo(pTo.dx, pTo.dy);
      }
      c.drawPath(tangents, fineStroke);

      // 5. Highland Ceremonial Cồng Chiêng & Dragon-Boat Wave Band (r = 121.5)
      const gongRingCount = 8;
      const rGongBand = 121.5;
      for (var i = 0; i < gongRingCount; i++) {
        final a = i * math.pi * 2 / gongRingCount;
        final gp = Offset(math.cos(a) * rGongBand, math.sin(a) * rGongBand);
        c.drawCircle(gp.translate(1.1, 1.1), 6.7, reliefFillShadow);
        c.drawCircle(gp, 6.5, fillSoft);
        c.drawCircle(gp, 6.5, fineStroke);
        c.drawCircle(gp, 2.8, fillGold);

        final midA = (i + 0.5) * math.pi * 2 / gongRingCount;
        final mp = Offset(math.cos(midA) * rGongBand, math.sin(midA) * rGongBand);
        c.save();
        c.translate(mp.dx, mp.dy);
        c.rotate(midA + math.pi / 2);
        final motif = Path()
          ..moveTo(-16, 0)
          ..lineTo(-8, -5.0)
          ..lineTo(0, 0)
          ..lineTo(8, -5.0)
          ..lineTo(16, 0)
          ..lineTo(8, 5.0)
          ..lineTo(0, 0)
          ..lineTo(-8, 5.0)
          ..close();
        c.drawPath(motif, fillSoft);
        c.drawPath(motif, fineStroke);
        c.restore();
      }

      // 6. 16 Sculpted Lạc Birds (Chim Lạc) with bold 3D Relief orbiting counter-clockwise (r = 149)
      final lacBird = Path()
        ..moveTo(20.8, -2.5)
        ..lineTo(8.8, -4.8)
        ..quadraticBezierTo(4.8, -9.4, -1.6, -10.5)
        ..quadraticBezierTo(3.4, -5.8, 5.4, -2.4)
        ..quadraticBezierTo(0.4, -4.4, -4.5, -16.2)
        ..quadraticBezierTo(-8.2, -5.8, -6.3, -0.5)
        ..lineTo(-19.5, -4.8)
        ..lineTo(-12.2, 1.4)
        ..lineTo(-20.4, 6.2)
        ..quadraticBezierTo(-9.2, 3.8, -3.9, 3.6)
        ..quadraticBezierTo(-6.3, 11.4, -10.4, 15.8)
        ..quadraticBezierTo(-1.4, 8.8, 4.4, 2.7)
        ..quadraticBezierTo(8.3, 0.5, 9.8, -1.2)
        ..close();

      const birdCount = 16;
      const birdR = 149.0;
      for (var i = 0; i < birdCount; i++) {
        final a = i * math.pi * 2 / birdCount;
        c.save();
        c.translate(math.cos(a) * birdR, math.sin(a) * birdR);
        c.rotate(a - math.pi / 2);
        c.scale(0.86, 0.86);
        c.drawPath(lacBird.shift(const Offset(1.3, 1.3)), reliefFillShadow);
        c.drawPath(lacBird, fillGold);
        c.drawPath(lacBird, fineStroke);
        c.restore();

        final midA = (i + 0.5) * math.pi * 2 / birdCount;
        c.drawCircle(
          Offset(math.cos(midA) * birdR, math.sin(midA) * birdR),
          2.2,
          fillGold,
        );
      }

      // 7. Outermost jewel-beaded & precision sawtooth imperial rim (r = 171..190)
      for (var i = 0; i < 64; i++) {
        final a = i * math.pi * 2 / 64;
        c.drawCircle(Offset(math.cos(a) * 171.2, math.sin(a) * 171.2), 1.75, fillGold);
      }
      final outerTeeth = Path();
      const nOuter = 64;
      for (var i = 0; i < nOuter; i++) {
        final a0 = i * math.pi * 2 / nOuter;
        final aMid = (i + 0.5) * math.pi * 2 / nOuter;
        final a1 = (i + 1) * math.pi * 2 / nOuter;
        outerTeeth
          ..moveTo(math.cos(a0) * 175.5, math.sin(a0) * 175.5)
          ..lineTo(math.cos(aMid) * 189.2, math.sin(aMid) * 189.2)
          ..lineTo(math.cos(a1) * 175.5, math.sin(a1) * 175.5);
      }
      c.drawPath(outerTeeth, fineStroke);

      final pic = rec.endRecording();
      _trongDongImg = pic.toImageSync(s, s);
      pic.dispose();
    } catch (_) {
      _trongDongImg = null;
    }
    return _trongDongImg;
  }

  /// Pre-bakes the companion counter-rotating Outer Celestial Sacred Halo Ring
  /// independently so Web CanvasKit never stacks two offscreen texture bakes on
  /// the same animation frame.
  static ui.Image? ensureOuterHaloImage() {
    if (_outerHaloImg != null || _haloTried) return _outerHaloImg;
    _haloTried = true;
    try {
      const goldSpec = Color(0xFFFFFCE2);
      const goldBright = Color(0xFFFFEE9C);
      final hRec = ui.PictureRecorder();
      final hs = _haloTexSize;
      final hc = Canvas(hRec, Rect.fromLTWH(0, 0, hs.toDouble(), hs.toDouble()));
      hc.translate(hs * 0.5, hs * 0.5);
      final hScale = hs / 512.0;
      hc.scale(hScale, hScale);
      final hRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = withA(goldBright, 0.58);
      final hDot = Paint()..color = withA(goldSpec, 0.78);
      hc.drawCircle(Offset.zero, 224, hRing);
      hc.drawCircle(Offset.zero, 238, hRing..strokeWidth = 1.2);
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi * 2 / 12;
        hc.save();
        hc.translate(math.cos(a) * 231, math.sin(a) * 231);
        hc.rotate(a + math.pi / 2);
        final crest = Path()
          ..moveTo(0, -7.2)
          ..lineTo(5.6, 0)
          ..lineTo(0, 7.2)
          ..lineTo(-5.6, 0)
          ..close();
        hc.drawPath(crest, hDot);
        hc.drawCircle(const Offset(-14, 0), 2.3, hDot);
        hc.drawCircle(const Offset(14, 0), 2.3, hDot);
        hc.restore();
      }
      final hPic = hRec.endRecording();
      _outerHaloImg = hPic.toImageSync(hs, hs);
      hPic.dispose();
    } catch (_) {
      _outerHaloImg = null;
    }
    return _outerHaloImg;
  }

  // ---- cached drawing objects ----
  static final Paint _atlasPaint = Paint()
    ..blendMode = BlendMode.plus
    ..filterQuality = FilterQuality.low;
  static final Paint _petalPaint = Paint();
  static final Paint _textLayer = Paint();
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

  // Smooth Catmull-Rom S-map silhouette, Đảo Phú Quốc & spine in unit map coordinates (0..1).
  static final Path _silhouette = VietnamMap.smoothOutlinePath();
  static final Path _phuQuoc = VietnamMap.phuQuocPath();
  static final Path _spine = VietnamMap.spinePath();
  static final List<Offset> _spinePts = VietnamMap.spinePoints();
  static final List<Offset> _cities = VietnamMap.cityPoints();
  static final List<Offset> _islands = VietnamMap.islandClusters();

  static final Path _filigreeVeins = Path()
    ..moveTo(0.28, 0.09)
    ..quadraticBezierTo(0.42, 0.14, 0.54, 0.17)
    ..moveTo(0.36, 0.24)
    ..quadraticBezierTo(0.46, 0.36, 0.62, 0.48)
    ..quadraticBezierTo(0.68, 0.58, 0.56, 0.72)
    ..moveTo(0.50, 0.76)
    ..quadraticBezierTo(0.44, 0.84, 0.38, 0.90)
    ..moveTo(0.52, 0.78)
    ..quadraticBezierTo(0.52, 0.85, 0.46, 0.92);

  static final Path _godRaysUnit = _makeGodRaysUnit();
  static Path _makeGodRaysUnit() {
    final p = Path();
    const rayCount = 12;
    for (var i = 0; i < rayCount; i++) {
      final a = i * math.pi * 2 / rayCount;
      const rayW = 0.068;
      final rLen = i.isEven ? 1.38 : 1.24;
      p
        ..moveTo(0, 0)
        ..lineTo(math.cos(a - rayW) * rLen, math.sin(a - rayW) * rLen)
        ..lineTo(math.cos(a + rayW) * rLen, math.sin(a + rayW) * rLen)
        ..close();
    }
    return p;
  }

  // Deep ruby-obsidian separation rim so the S-shaped map pops cleanly in 3D relief
  // right over the bright hammered gold engravings of the Trống Đồng Bronze Drum!
  static final Paint _silDropShadow = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.032
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xDC240409);

  // Rich imperial velvet ruby-crimson-to-golden heart gradient (jewel depth, never washed out!)
  static final Paint _silFill = Paint()
    ..shader = ui.Gradient.radial(const Offset(0.54, 0.46), 0.70, const [
      Color(0xFFF5A23C),
      Color(0xFFDD3820),
      Color(0xFFA6141B),
      Color(0xFF6B0812),
    ], const [0.0, 0.36, 0.72, 1.0]);
  static final Paint _silOuterAura = Paint()
    ..style = PaintingStyle.stroke
    ..blendMode = BlendMode.plus
    ..strokeWidth = 0.036
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0x38FF9A2E);
  static final Paint _silMidGlow = Paint()
    ..style = PaintingStyle.stroke
    ..blendMode = BlendMode.plus
    ..strokeWidth = 0.017
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0x66FFCA5C);
  static final Paint _silGoldEdge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.0095
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xF0FFE99E);
  static final Paint _silPearlInner = Paint()
    ..style = PaintingStyle.stroke
    ..blendMode = BlendMode.plus
    ..strokeWidth = 0.0032
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xCCFFFDF2);

  static final List<ColorFilter> _alphaSteps = <ColorFilter>[
    for (var i = 0; i <= 20; i++)
      ColorFilter.mode(Color.fromRGBO(255, 255, 255, i / 20), BlendMode.modulate),
  ];

  ui.Paragraph? _title, _sub;
  double _paraW = -1;

  void _ensureText(double w, double sc) {
    if (w <= 1.0 || !w.isFinite || !sc.isFinite || sc <= 0) return;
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
      const Color(0xFFFFECA8),
      4.0 * sc,
      FontWeight.w800,
      const [
        Shadow(color: Color(0xF04A0A08), offset: Offset(0, 2.0), blurRadius: 2.0),
        Shadow(color: Color(0xCC4A0A08), offset: Offset(-1.2, 0), blurRadius: 1.5),
        Shadow(color: Color(0xCC4A0A08), offset: Offset(1.2, 0), blurRadius: 1.5),
        Shadow(color: Color(0xAAFF9C38), blurRadius: 11.0),
      ],
    );
    _sub = build(
      'DNK RADIO',
      17 * sc,
      const Color(0xFFFFD884),
      5.8 * sc,
      FontWeight.w700,
      const [
        Shadow(color: Color(0xD8380D0B), offset: Offset(0, 1.2), blurRadius: 2.0),
        Shadow(color: Color(0x80FFB84D), blurRadius: 7.0),
      ],
    );
  }

  /// Paints Acts I–II fireflies, Act III lantern ascent & zero-blur phoenix ribbons,
  /// and Act IV pre-baked Trống Đồng mandala + radiant Việt Nam S-map + caption.
  void paint(Canvas c, Size size, double t) {
    if (size.isEmpty || !size.isFinite || !t.isFinite) return;
    final sec = t * kVipSeconds;
    lastFrameBlurCount = 0;
    final w = size.width, h = size.height, sc = w / 400.0;
    final hb = vipHeartbeat(sec);
    final buildPulse = vipBuildPulse(sec);

    // Dead-center shared layout locking the Trống Đồng Bronze Drum AND S-shaped
    // Việt Nam map onto the exact same centerpiece `(w * 0.50, h * 0.388)`!
    final layout = computeLayout(size);
    final cx = layout.center.dx;
    final cy = layout.center.dy;
    final drumRadius = layout.drumRadius;
    final ox = layout.ox;
    final oy = layout.oy;
    final mapW = layout.mapW;
    final mapH = layout.mapH;

    // Unified synchronized reveal curve so BOTH the Trống Đồng Bronze Drum AND
    // the S-shaped Việt Nam Map rise and shine TOGETHER from 8.38 s through 11.65 s!
    final revealT = smoothstep(kVipRevealSec - 0.42, kVipRevealSec + 0.14, sec);
    // VfxPainter applies the smooth 800ms outer dissolve (11.2..12.0 s); keeping
    // outroFade = 1.0 until 11.65 s keeps Drum + S-Map 100% vivid & united!
    final outroFade = 1.0 - smoothstep(11.65, 12.0, sec);

    // ── A. Act IV Sacred Golden Trống Đồng Đông Sơn + Cồng Chiêng (2 GPU blits!) ──
    if (revealT > 0.01 && outroFade > 0.01) {
      _paintTrongDong(c, cx, cy, drumRadius, sec, revealT, hb, outroFade);
    }

    // ── B. Act IV Expanding Concentric Lub-Dub Shockwave Rings (8.8 s+) ──
    if (sec >= kVipRevealSec - 0.04 && outroFade > 0.01) {
      _paintShockwaves(c, cx, cy, drumRadius * 2.0, sc, sec, hb, outroFade);
    }

    // ── C. Act IV Rich Velvet S-Map Body, Đảo Phú Quốc, Crisp Gold Coast & Shimmer ──
    if (revealT > 0.01 && outroFade > 0.01) {
      _paintMapBodyAndShimmer(c, ox, oy, mapW, mapH, sec, revealT, hb, outroFade);
    }

    // ── D. Build Single `drawRawAtlas` Batch (Fireflies / Act IV Framing + 320 Lanterns + Auras + Stardust) ──
    var k = 0;
    final f = _f;

    // 1a. Ambient warm fireflies (Acts I–II highland meadow glow, fading into Act III)
    final ffA = smoothstep(0.3, 1.2, sec) * (1.0 - smoothstep(5.6, 6.7, sec));
    if (ffA > 0.01) {
      for (var i = 0; i < _fireflies; i++) {
        final x = w * (0.10 + 0.80 * hash(i + 900)) + math.sin(sec * 0.72 + i * 1.7) * 16 * sc;
        final y = h * (0.50 + 0.28 * hash(i + 950)) + math.cos(sec * 0.58 + i * 2.1) * 11 * sc;
        final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(sec * 2.5 + i * 2.7));
        final col = i % 3 == 0 ? 0xFFFFE59A : 0xFFC8FF9E;
        k = _put(k, x, y, (2.4 + 1.8 * hash(i + 990)) * sc, 0, col, ffA * tw * 0.82);
      }
    }

    // 1b. Act IV Ceremonial Framing Sky Lanterns & Celebratory Starburst Sparks (reuses
    // the 26 idle firefly slots — ZERO extra draw calls, strictly <= 420 atlas entries!)
    if (revealT > 0.01 && outroFade > 0.01) {
      // 10 gently ascending luminous sky lanterns flanking the left & right edges of the Bronze Drum
      for (var i = 0; i < 10; i++) {
        final side = i.isEven ? -1.0 : 1.0;
        final ph = ((sec * (0.14 + 0.05 * hash(i + 3100))) + hash(i + 3150)) % 1.0;
        final fade = smoothstep(0.0, 0.16, ph) * (1.0 - smoothstep(0.76, 1.0, ph)) * revealT * outroFade;
        if (fade <= 0.02) continue;
        final lx = cx + side * (drumRadius * (0.98 + 0.22 * hash(i + 3200))) +
            math.sin(ph * 5.2 + i * 1.7) * 8.0 * sc;
        final ly = cy + drumRadius * 0.98 - ph * drumRadius * 2.25;
        final lr = (9.5 + 4.5 * hash(i + 3250)) * sc;
        k = _put(k, lx, ly, lr, math.sin(sec * 1.4 + i) * 0.10, _tints[i % 4], fade * 0.94, glow: false);
      }
      // 16 celebratory imperial firework starburst sparks blooming around the upper drum!
      const bursts = [
        (8.88, -0.84, -0.82, 0xFFFFE074),
        (9.35, 0.84, -0.78, 0xFFFF88B8),
        (10.22, -0.80, 0.76, 0xFFFFE694),
        (10.82, 0.82, -0.74, 0xFF84ECFF),
      ];
      for (var b = 0; b < bursts.length; b++) {
        final bt = (sec - bursts[b].$1) / 1.35;
        if (bt <= 0 || bt >= 1) continue;
        final ease = 1.0 - math.pow(1.0 - bt, 3).toDouble();
        final bx = cx + bursts[b].$2 * drumRadius;
        final by = cy + bursts[b].$3 * drumRadius;
        final bf = smoothstep(0.0, 0.08, bt) * (1.0 - smoothstep(0.62, 1.0, bt)) * outroFade;
        for (var sp = 0; sp < 4; sp++) {
          final a = (sp * math.pi * 0.5) + b * 0.42 + bt * 0.22;
          final r = (12.0 + 44.0 * ease) * sc;
          final px = bx + math.cos(a) * r;
          final py = by + math.sin(a) * r + bt * bt * 14.0 * sc;
          k = _put(k, px, py, (6.2 + 3.4 * (1.0 - bt)) * sc, 0, bursts[b].$4, bf * 0.96);
        }
      }
    }

    // 2. Act III Twin Ascending Golden Phoenix Ribbons spiraling straight into (cx, cy)!
    if (sec >= 6.10 && sec <= 9.05) {
      k = _phoenixRibbons(c, size, sc, sec, cx, cy, k);
    }

    // 3. 320 (130 low tier) Capsule Sky Lanterns: Act III rising sea -> Act IV S-Map Jewel Constellation
    if (sec >= kVipLaunchSec && outroFade > 0.01) {
      for (var i = 0; i < f.n; i++) {
        final lt = (sec - f.launch[i]) / f.dur[i];
        if (lt <= 0) continue;
        final u = lt.clamp(0.0, 1.0);
        // Smooth velvet ease-in-out curve for liquid slow-motion ascent & convergence
        final e = Curves.easeInOutCubic.transform(u);
        final tx = ox + f.mx[i] * mapW, ty = oy + f.my[i] * mapH;
        final p0x = f.sx[i] * w, p0y = f.sy[i] * h;
        final dLayer = f.depth[i];

        final swirlEnv = math.sin(u * math.pi);
        final vortexAngle = u * math.pi * 2.15 * f.swirlDir[i] + hash(i + 800) * 6.28;
        final vortexRad = (dLayer == 1 ? 0.19 : (dLayer == 2 ? 0.13 : 0.10)) * w * swirlEnv;

        final p1x = p0x + (hash(i + 500) - 0.5) * 0.32 * w + math.cos(vortexAngle) * vortexRad * 0.65;
        final p1y = p0y - h * (0.28 + 0.22 * hash(i + 600));
        final p2x = tx + (hash(i + 700) - 0.5) * 0.15 * w + math.sin(vortexAngle) * vortexRad * 0.35;
        final p2y = ty - h * 0.06;

        final v = 1.0 - e;
        final b0 = v * v * v, b1 = 3 * v * v * e, b2 = 3 * v * e * e, b3 = e * e * e;
        var x = b0 * p0x + b1 * p1x + b2 * p2x + b3 * tx;
        var y = b0 * p0y + b1 * p1y + b2 * p2y + b3 * ty;

        final swayPh = hash(i + 800) * 6.283;
        x += math.sin(u * 7.2 + swayPh) * 7.0 * sc * (1.0 - e);
        if (u >= 1.0) {
          // Gentle alive slow-motion hover inside the S-map
          x += math.sin(sec * 1.25 + swayPh) * 0.95 * sc;
          y += math.cos(sec * 0.95 + swayPh) * 0.95 * sc;
        }

        final tag = f.heart[i];
        final aIn = smoothstep(0.0, 0.14, u);
        final settle = smoothstep(0.74, 1.0, u);
        final bokehBoost = dLayer == 2 ? (1.0 + 0.68 * swirlEnv) : (dLayer == 0 ? 0.86 : 1.0 + 0.26 * swirlEnv);

        // Balanced jewel settlement: big lush floating lanterns in Act III -> crisp golden
        // sparkle jewels in Act IV so the ruby-gold S-map & Hà Nội star NEVER blow out to white!
        final settledSizeScale = tag == -3 ? 0.66 : 0.58;
        final sizeBlend = lerp(1.12, settledSizeScale, settle);
        var r = (10.2 + 4.8 * hash(i + 60)) * sc * bokehBoost * sizeBlend;
        var tint = i % 4;
        final settledAlpha = tag == -3 ? 0.64 : 0.48;
        var alpha = aIn * lerp(0.84 + 0.16 * hash(i + 61), settledAlpha + 0.14 * hash(i + 61), settle) * outroFade;
        final rot = math.sin(u * 6.0 + swayPh) * 0.14 * (1.0 - e);

        if (tag >= 0) {
          // Hà Nội (0), Đà Nẵng (1), TP.HCM (2)
          r *= (tag == 0 ? 1.50 : 1.42) * (1.0 + 0.24 * hb * revealT);
          tint = 3;
          alpha = aIn * 0.85 * outroFade;
        } else if (tag == -2) {
          // Hoàng Sa & Trường Sa glowing golden island clusters
          r *= 1.18 * (1.0 + 0.22 * hb * revealT);
          tint = i.isEven ? 0 : 3;
          alpha = aIn * 0.94 * outroFade;
        } else {
          // Pearlescent golden shimmer wave gliding smoothly North -> South
          final waveU = ((sec - 9.10) / 2.25).clamp(-0.2, 1.25);
          final shimmerBand = (sec >= 9.0 && sec <= 11.55)
              ? math.exp(-math.pow((f.my[i] + f.mx[i] * 0.25 - waveU) / 0.11, 2))
              : 0.0;
          r *= 1.0 + 0.18 * hb * revealT + 0.24 * shimmerBand + 0.08 * buildPulse * (1.0 - revealT);
          alpha = (alpha + 0.28 * shimmerBand * outroFade).clamp(0.0, 1.0);
          if (shimmerBand > 0.42) tint = 3;
        }
        k = _put(k, x, y, r, rot, _tints[tint], alpha, glow: false);
      }
    }

    // 4. Auras: Act III rising horizon glow, Act IV map bloom, reveal flash, city & island halos
    if (sec >= 5.9 && sec <= 9.15) {
      final riseGlow = smoothstep(5.9, 7.6, sec) * (1.0 - smoothstep(8.5, 9.15, sec));
      k = _put(k, w * 0.5, h * 0.66, w * 0.58, 0, 0xFFFFA838, 0.22 * riseGlow);
    }
    if (revealT > 0.01 && outroFade > 0.01) {
      // Soft golden-crimson ambient centerpiece aura locked to (cx, cy)
      k = _put(k, cx, cy, drumRadius * (1.28 + 0.08 * hb), 0, 0xFFFF902E, 0.24 * revealT * outroFade);
      // Majestic golden-white reveal flash peaking at 8.80 s
      final fl = math.exp(-math.pow((sec - (kVipRevealSec + 0.03)) / 0.24, 2)).toDouble();
      if (fl > 0.01) {
        k = _put(k, cx, cy, drumRadius * 1.85, 0, 0xFFFFF4CC, 0.56 * fl);
      }
      // City beacon halos (Hà Nội warm ruby-gold, Đà Nẵng & TP.HCM radiant champagne gold)
      for (var i = 0; i < _cities.length; i++) {
        k = _put(
          k,
          ox + _cities[i].dx * mapW,
          oy + _cities[i].dy * mapH,
          (i == 0 ? 34 : 24) * sc * (1.0 + 0.34 * hb),
          0,
          i == 0 ? 0xFFFF4626 : 0xFFFFDF7E,
          (i == 0 ? 0.56 : 0.52) * revealT * outroFade,
        );
      }
      // Hoàng Sa & Trường Sa warm island glow halos
      k = _put(
        k,
        ox + VietnamMap.hoangSaCenter.dx * mapW,
        oy + VietnamMap.hoangSaCenter.dy * mapH,
        26 * sc * (1.0 + 0.22 * hb),
        0,
        0xFFFFC458,
        0.44 * revealT * outroFade,
      );
      k = _put(
        k,
        ox + VietnamMap.truongSaCenter.dx * mapW,
        oy + VietnamMap.truongSaCenter.dy * mapH,
        30 * sc * (1.0 + 0.22 * hb),
        0,
        0xFFFFC458,
        0.46 * revealT * outroFade,
      );
    }

    // 5. Twinkling gold stardust on & around the revealed map (in the same single drawRawAtlas!)
    final shim = smoothstep(kVipRevealSec + 0.05, kVipRevealSec + 0.45, sec) * outroFade;
    if (shim > 0.01) {
      for (var i = 0; i < _sparkles; i++) {
        final onMap = i < (_sparkles * 0.62);
        final double sxPos;
        final double syPos;
        if (onMap) {
          final p = (i * f.n ~/ (_sparkles * 0.62)).clamp(0, f.n - 1);
          sxPos = ox + f.mx[p] * mapW;
          syPos = oy + f.my[p] * mapH;
        } else {
          final a = hash(i + 2100) * math.pi * 2 + sec * 0.14;
          final rr = drumRadius * (0.58 + 0.56 * hash(i + 2200));
          sxPos = cx + math.cos(a) * rr;
          syPos = cy + math.sin(a) * rr;
        }
        final tw = math.max(0.0, math.sin(sec * 5.2 + i * 1.9));
        final col = i % 3 == 0 ? 0xFFFFE38E : 0xFFFFFFFF;
        k = _put(k, sxPos, syPos, (2.4 + 4.4 * tw) * sc, 0, col, shim * tw * 0.88);
      }
    }

    lastDrawnEntries = k;
    if (k > 0) {
      final sprite = ensureSprite();
      if (sprite != null) {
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
    }

    // ── E. Act IV Flowing Golden Silk Vein, Hà Nội Royal Star, Beacons, Islands & Sea Ripples ──
    if (revealT > 0.01 && outroFade > 0.01) {
      _paintGoldenThreadAndBeacons(c, ox, oy, mapW, mapH, sc, sec, revealT, hb, outroFade);
      _paintIslandsAndSeaRipples(c, ox, oy, mapW, mapH, sc, sec, revealT, hb, outroFade);
    }

    // ── F. Act IV Drifting Rose-Pink Lotus Petals & Bamboo Leaves + Regal Safe-Zone Caption ──
    if (sec > 8.45 && outroFade > 0.01) {
      _petals(c, w, h, sc, sec, outroFade);
    }
    if (sec > kVipRevealSec - 0.12 && outroFade > 0.01) {
      _title_(c, w, h, sc, sec, cy, drumRadius, hb, outroFade);
    }
  }

  /// Pre-baked 3D Trống Đồng Đông Sơn + cached volumetric golden god-rays +
  /// counter-rotating sacred outer halo — 100% locked onto `(cx, cy)` and
  /// synchronized with `revealT`!
  void _paintTrongDong(
    Canvas c,
    double cx,
    double cy,
    double targetRadius,
    double sec,
    double revealT,
    double hb,
    double outroFade,
  ) {
    final drumFade = (revealT * outroFade).clamp(0.0, 1.0);
    if (drumFade <= 0.01) return;

    final img = ensureTrongDongImage();
    if (img == null) return;

    final dt = math.max(0.0, sec - kVipRevealSec);
    final rot = dt * 0.11;
    final springScale = 0.86 + 0.14 * Curves.easeOutBack.transform(revealT.clamp(0.0, 1.0)).clamp(0.0, 1.04);
    final drawR = targetRadius * springScale * (1.0 + 0.018 * hb);

    // 1. Cached volumetric golden starlight god-rays radiating symmetrically behind the drum
    // (ZERO per-frame Path allocations!)
    c.save();
    c.translate(cx, cy);
    c.rotate(rot * 0.45);
    c.scale(drawR, drawR);
    c.drawPath(
      _godRaysUnit,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(Offset.zero, 1.38, [
          withA(const Color(0xFFFFEEAA), 0.24 * drumFade),
          withA(const Color(0xFFFFB844), 0.08 * drumFade),
          withA(const Color(0xFFFFB844), 0.0),
        ], const [0.0, 0.56, 1.0]),
    );
    c.restore();

    // 2. Main 512×512 3D-Embossed Imperial Bronze Drum (1 GPU texture blit)
    c.save();
    c.translate(cx, cy);
    c.rotate(rot);
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromCenter(center: Offset.zero, width: drawR * 2.06, height: drawR * 2.06),
      pooledPaint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, drumFade),
    );
    c.restore();

    // 3. Companion Counter-Rotating Outer Celestial Sacred Halo Ring (1 GPU texture blit)
    final halo = ensureOuterHaloImage();
    if (halo != null) {
      c.save();
      c.translate(cx, cy);
      c.rotate(-rot * 0.72);
      c.drawImageRect(
        halo,
        Rect.fromLTWH(0, 0, halo.width.toDouble(), halo.height.toDouble()),
        Rect.fromCenter(center: Offset.zero, width: drawR * 2.26, height: drawR * 2.26),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, drumFade * 0.84),
      );
      c.restore();
    }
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
    final dt = sec - kVipRevealSec;
    if (dt >= 0 && dt < 1.25) {
      const specs = [
        (0.00, 0.95, Color(0xFFFFF2C4), 2.8),
        (0.09, 1.02, Color(0xFFFFC857), 2.0),
        (0.20, 1.10, Color(0xFFFF7A3C), 1.4),
      ];
      for (final sp in specs) {
        final u = ((dt - sp.$1) / sp.$2).clamp(0.0, 1.0);
        if (u <= 0 || u >= 1) continue;
        final ease = 1.0 - math.pow(1.0 - u, 3).toDouble();
        final r = mapH * (0.10 + 0.56 * ease);
        final alpha = (1.0 - u) * (1.0 - u) * 0.58 * outroFade;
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
    if (dt >= 0.45 && sec < 11.75) {
      final ph = ((sec - kVipRevealSec) * kVipSettledHeartbeatHz) % 1.0;
      final r = mapH * (0.20 + 0.34 * Curves.easeOutCubic.transform(ph));
      final a = (1.0 - ph) * 0.18 * outroFade;
      c.drawCircle(
        center,
        r,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35 * sc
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
    final fillA = (revealT * (0.86 + 0.10 * hb) * outroFade).clamp(0.0, 1.0);
    _silFill.colorFilter = _alphaSteps[(fillA * 20).round()];
    final edgeA = (revealT * outroFade).clamp(0.0, 1.0);
    _silDropShadow.color = withA(const Color(0xFF220408), 0.86 * edgeA);
    _silOuterAura.color = withA(const Color(0xFFFF982C), 0.34 * edgeA);
    _silMidGlow.color = withA(const Color(0xFFFFCA58), 0.56 * edgeA);
    _silGoldEdge.color = withA(const Color(0xFFFFEEAA), 0.98 * edgeA);
    _silPearlInner.color = withA(const Color(0xFFFFFDF0), 0.84 * edgeA);

    // Synchronized subtle heroic spring scale matching the Bronze Drum!
    final mapSpring = 0.88 + 0.12 * Curves.easeOutBack.transform(revealT.clamp(0.0, 1.0)).clamp(0.0, 1.03);
    final mcx = ox + mapW * 0.545;
    final mcy = oy + mapH * 0.500;

    c.save();
    c.translate(mcx, mcy);
    c.scale(mapSpring, mapSpring);
    c.translate(-mcx, -mcy);
    c.translate(ox, oy);
    c.scale(mapW, mapH);

    // 3D royal crimson-obsidian drop-rim separating S-map crisply from golden Bronze Drum!
    c.drawPath(_silhouette, _silDropShadow);
    c.drawPath(_phuQuoc, _silDropShadow);

    // Rich imperial velvet ruby-to-gold interior fill for mainland S + Đảo Phú Quốc
    c.drawPath(_silhouette, _silFill);
    c.drawPath(_phuQuoc, _silFill);

    // Cached golden Trường Sơn highland ridge & delta filigree veins clipped inside S-map!
    c.save();
    c.clipPath(_silhouette);
    c.drawPath(
      _filigreeVeins,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0048
        ..strokeCap = StrokeCap.round
        ..color = withA(const Color(0xFFFFE290), 0.28 * edgeA),
    );
    c.restore();

    // Sweeping Pearlescent Golden Shimmer Wave gliding smoothly North -> South (9.05..11.45 s)
    if (sec >= 9.05 && sec <= 11.50) {
      final u = ((sec - 9.05) / 2.35).clamp(0.0, 1.0);
      final waveEnv = smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.84, 1.0, u)) * outroFade;
      if (waveEnv > 0.01) {
        final sweepY = lerp(-0.25, 1.25, Curves.easeInOutSine.transform(u));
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
                withA(const Color(0xFFFFE592), 0.36 * waveEnv),
                withA(const Color(0xFFFFFFFF), 0.56 * waveEnv),
                withA(const Color(0xFFFFD466), 0.30 * waveEnv),
                withA(const Color(0xFFFFF4C8), 0.0),
              ],
              const [0.0, 0.34, 0.50, 0.66, 1.0],
            ),
        );
        c.restore();
      }
    }

    // Refined multi-layered jewel-inlaid golden coastline (mainland S + Đảo Phú Quốc)
    c.drawPath(_silhouette, _silOuterAura);
    c.drawPath(_silhouette, _silMidGlow);
    c.drawPath(_silhouette, _silGoldEdge);
    c.drawPath(_silhouette, _silPearlInner);

    c.drawPath(_phuQuoc, _silMidGlow);
    c.drawPath(_phuQuoc, _silGoldEdge);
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

    // 1. Delicate Luminous North-to-South Golden Silk Light Vein (Hà Nội -> Huế -> Đà Nẵng -> TP.HCM)
    final threadGrow = smoothstep(kVipRevealSec, kVipRevealSec + 0.72, sec);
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
          ..strokeWidth = 0.016
          ..color = withA(const Color(0xFFFFC854), 0.26 * threadGrow * fade),
      );
      c.drawPath(
        _spine,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.0052
          ..color = withA(const Color(0xFFFFF2B8), 0.64 * threadGrow * fade),
      );
      c.restore();

      // Travelling luminous golden starlight pulse gliding smoothly North -> South
      final beadU = ((sec - kVipRevealSec) * 0.46) % 1.0;
      final segF = beadU * (_spinePts.length - 1);
      final idx = segF.floor().clamp(0, _spinePts.length - 2);
      final frac = segF - idx;
      final bp = Offset.lerp(_spinePts[idx], _spinePts[idx + 1], frac)!;
      final bWorld = Offset(ox + bp.dx * mapW, oy + bp.dy * mapH);
      star4(c, bWorld, (6.5 + 2.4 * hb) * sc, const Color(0xFFFFF9DC), 0.94 * threadGrow * fade);
    }

    // 2. Sparkling jewel markers at Đà Nẵng (1) & TP. Hồ Chí Minh (2)
    for (var i = 1; i < _cities.length; i++) {
      final pos = Offset(ox + _cities[i].dx * mapW, oy + _cities[i].dy * mapH);
      final r = (6.2 + 1.6 * hb) * sc * revealT;
      c.drawCircle(
        pos,
        r * 1.45,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 * sc
          ..color = withA(const Color(0xFFFFE594), 0.72 * fade),
      );
      star4(c, pos, (8.2 + 2.8 * hb) * sc * revealT, const Color(0xFFFFF5C8), 0.96 * fade);
      glowDot(c, pos, 2.5 * sc, const Color(0xFFFFE68A), 0.95 * fade);
    }

    // 3. Exquisite 5-Point Crimson-Rimmed Golden Star over Hà Nội
    final hn = Offset(ox + _cities.first.dx * mapW, oy + _cities.first.dy * mapH);
    for (var rIdx = 0; rIdx < 2; rIdx++) {
      final rPh = ((sec - kVipRevealSec) * kVipSettledHeartbeatHz + rIdx * 0.45) % 1.0;
      final rad = (12.0 + 24.0 * Curves.easeOut.transform(rPh)) * sc;
      c.drawCircle(
        hn,
        rad,
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.5 * (1.0 - rPh) + 0.35) * sc
          ..color = withA(const Color(0xFFFFE27A), (1.0 - rPh) * 0.56 * fade),
      );
    }
    final sr = 16.5 * sc * (1.0 + 0.15 * hb) * revealT;
    c.save();
    c.translate(hn.dx, hn.dy);
    // Deep ruby contrast halo so the Hà Nội star pops like a royal crown jewel
    _starPaint.color = const Color(0xFF3E0504).withValues(alpha: 0.62 * fade);
    c.save();
    c.scale(sr * 1.48, sr * 1.48);
    c.drawPath(_star, _starPaint);
    c.restore();
    // Crisp crimson-red outer border
    c.scale(sr * 1.32, sr * 1.32);
    _starPaint.color = const Color(0xFFD61A14).withValues(alpha: 0.98 * fade);
    c.drawPath(_star, _starPaint);
    // Rich imperial golden 5-point star interior
    c.scale(0.76, 0.76);
    _starPaint.color = const Color(0xFFFFDC36).withValues(alpha: fade);
    c.drawPath(_star, _starPaint);
    // Sunlit inner pearl core
    c.scale(0.44, 0.44);
    _starPaint.color = const Color(0xFFFFFBE0).withValues(alpha: 0.80 * fade);
    c.drawPath(_star, _starPaint);
    c.restore();
  }

  /// Gleaming unmistakable Hoàng Sa & Trường Sa island jewels + concentric golden ocean ripples.
  void _paintIslandsAndSeaRipples(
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
    const centers = [VietnamMap.hoangSaCenter, VietnamMap.truongSaCenter];
    for (var idx = 0; idx < centers.length; idx++) {
      final ctr = Offset(ox + centers[idx].dx * mapW, oy + centers[idx].dy * mapH);
      for (var ring = 0; ring < 2; ring++) {
        final ph = ((sec * 0.52) + idx * 0.35 + ring * 0.50) % 1.0;
        final rx = (12.0 + 21.0 * Curves.easeOut.transform(ph)) * sc;
        final ry = rx * 0.72;
        final a = (1.0 - ph) * 0.42 * fade;
        c.drawOval(
          Rect.fromCenter(center: ctr, width: rx * 2, height: ry * 2),
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.2 * (1.0 - ph) + 0.35) * sc
            ..color = withA(ring == 0 ? const Color(0xFFFFE28C) : const Color(0xFF7BE8FF), a),
        );
      }
    }

    // Crisp individual golden island jewels for every Hoàng Sa & Trường Sa islet
    for (var i = 0; i < _islands.length; i++) {
      final pt = Offset(ox + _islands[i].dx * mapW, oy + _islands[i].dy * mapH);
      final r = (i == 0 || i == 5 ? 3.0 : 2.1) * sc * (1.0 + 0.14 * hb);
      c.drawCircle(pt, r * 1.25, pooledPaint()..color = withA(const Color(0xFFB82018), 0.90 * fade));
      c.drawCircle(pt, r * 0.88, pooledPaint()..color = withA(const Color(0xFFFFE58A), 0.98 * fade));
      c.drawCircle(pt, r * 0.40, pooledPaint()..color = withA(const Color(0xFFFFFFFF), 0.92 * fade));
    }
  }

  /// Twin ascending golden phoenix-light ribbons spiraling upward during Act III (6.15–8.95 s).
  /// ZERO `MaskFilter.blur`: uses smooth layered translucent strokes + batched atlas sparks!
  int _phoenixRibbons(
    Canvas c,
    Size size,
    double sc,
    double sec,
    double cx,
    double targetY,
    int k,
  ) {
    final w = size.width, h = size.height;
    final u = ((sec - 6.15) / (kVipRevealSec - 6.15)).clamp(0.0, 1.0);
    final env = smoothstep(6.15, 6.60, sec) * (1.0 - smoothstep(kVipRevealSec - 0.15, kVipRevealSec + 0.25, sec));
    if (env <= 0.01) return k;

    const steps = 26;
    for (var rib = 0; rib < 2; rib++) {
      final phase = rib * math.pi;
      final headFrac = Curves.easeOutCubic.transform(u);
      final tailFrac = math.max(0.0, headFrac - 0.54);
      final colOuter = rib == 0 ? const Color(0xFFFFB23C) : const Color(0xFFFF824A);
      final colCore = rib == 0 ? const Color(0xFFFFF5CC) : const Color(0xFFFFDC8C);

      Offset pointAt(double f) {
        final y = lerp(h * 0.72, targetY - h * 0.12, f);
        final rad = w * (0.24 * (1.0 - 0.50 * f) + 0.032 * math.sin(f * 6.0));
        final ang = f * math.pi * 2.9 + sec * 1.85 + phase;
        return Offset(cx + math.cos(ang) * rad, y);
      }

      // Build variable-width tapered calligraphic silk ribbon polygons (pinching cleanly
      // to 0 at the trailing tail and flaring softly toward the phoenix head — ZERO blur!)
      final pts = List<Offset>.generate(
        steps + 1,
        (i) => pointAt(lerp(tailFrac, headFrac, i / steps)),
      );
      Path buildTaperedRibbon(double maxHalfWidth) {
        final leftEdge = <Offset>[];
        final rightEdge = <Offset>[];
        for (var i = 0; i < pts.length; i++) {
          final s = i / steps;
          final prevP = pts[i == 0 ? 0 : i - 1];
          final nextP = pts[i == pts.length - 1 ? pts.length - 1 : i + 1];
          final dx = nextP.dx - prevP.dx;
          final dy = nextP.dy - prevP.dy;
          final len = math.sqrt(dx * dx + dy * dy);
          final nx = len < 1e-4 ? 0.0 : -dy / len;
          final ny = len < 1e-4 ? 1.0 : dx / len;
          // Graceful teardrop silk profile: 0 at tail -> full at 0.82 -> fine tip at head
          final profile = math.pow(s, 1.45).toDouble() * (1.0 - 0.35 * math.pow(math.max(0.0, (s - 0.82) / 0.18), 2));
          final hw = maxHalfWidth * profile;
          leftEdge.add(Offset(pts[i].dx + nx * hw, pts[i].dy + ny * hw));
          rightEdge.add(Offset(pts[i].dx - nx * hw, pts[i].dy - ny * hw));
        }
        final p = Path()..moveTo(leftEdge.first.dx, leftEdge.first.dy);
        for (var i = 1; i < leftEdge.length; i++) {
          p.lineTo(leftEdge[i].dx, leftEdge[i].dy);
        }
        for (var i = rightEdge.length - 1; i >= 0; i--) {
          p.lineTo(rightEdge[i].dx, rightEdge[i].dy);
        }
        return p..close();
      }

      if ((pts.last - pts.first).distanceSquared < 1e-4) continue;

      final wideGrad = ui.Gradient.linear(
        pts.first,
        pts.last,
        [withA(colOuter, 0.0), withA(colOuter, 0.16 * env), withA(colOuter, 0.28 * env)],
        const [0.0, 0.50, 1.0],
      );
      final silkGrad = ui.Gradient.linear(
        pts.first,
        pts.last,
        [withA(colOuter, 0.0), withA(colOuter, 0.55 * env), withA(colCore, 0.90 * env)],
        const [0.0, 0.48, 1.0],
      );

      // Soft outer amber silk wake -> silky golden body -> fine ivory core (ZERO blur!)
      c.drawPath(
        buildTaperedRibbon(6.8 * sc),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = wideGrad,
      );
      c.drawPath(
        buildTaperedRibbon(2.4 * sc),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = silkGrad,
      );
      c.drawPath(
        buildTaperedRibbon(0.85 * sc),
        pooledPaint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            pts.first,
            pts.last,
            [withA(colCore, 0.0), withA(colCore, 0.45 * env), withA(const Color(0xFFFFFFFF), 0.85 * env)],
            const [0.0, 0.55, 1.0],
          ),
      );

      // Queue trailing golden feather-sparks + radiant phoenix head into the single atlas batch!
      for (var i = 4; i < pts.length; i += 3) {
        final s = i / steps;
        final jitter = Offset(
          (hash(i * 13 + rib * 71) - 0.5) * 14 * sc * (1 - s * 0.5),
          (hash(i * 19 + rib * 37) - 0.5) * 10 * sc,
        );
        final sp = pts[i] + jitter;
        k = _put(k, sp.dx, sp.dy, (2.0 + 2.4 * s) * sc, 0, colCore.toARGB32(), 0.78 * s * env);
      }
      final head = pts.last;
      k = _put(k, head.dx, head.dy, 18.0 * sc, 0, colOuter.toARGB32(), 0.50 * env);
      star4(c, head, 7.6 * sc, const Color(0xFFFFF8DC), 0.94 * env);
    }
    return k;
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
      final u = (sec - st) / 3.0;
      if (u <= 0 || u >= 1) continue;
      // Silky slow-motion floating lotus petals & bamboo leaves
      final x = w * (0.06 + 0.88 * hash(i + 1300)) + math.sin(u * 4.4 + i) * 22 * sc;
      final y = h * (-0.04 + 0.94 * u);
      final fade = smoothstep(0, 0.16, u) * (1.0 - smoothstep(0.75, 1.0, u)) * outroFade;
      if (fade <= 0.01) continue;
      final leaf = i % 3 == 0;
      final col = leaf
          ? (i % 6 == 0 ? const Color(0xFF9EE08A) : const Color(0xFF7EC87A))
          : (i.isEven ? const Color(0xFFFFB2CC) : const Color(0xFFFFD4E3));
      _petalPaint.color = col.withValues(alpha: 0.80 * fade);
      c.save();
      c.translate(x, y);
      c.rotate(sec * (0.85 + 0.65 * hash(i + 1400)) + i);
      final flip = 0.55 + 0.45 * math.sin(sec * 2.6 + i).abs();
      c.scale((leaf ? 3.2 : 5.2) * sc * flip, (leaf ? 9.0 : 7.2) * sc);
      c.drawPath(leaf ? _leaf : _petal, _petalPaint);
      c.restore();
    }
  }

  void _title_(Canvas c, double w, double h, double sc, double sec, double drumCy,
      double drumRadius, double hb, double outroFade) {
    _ensureText(w, sc);
    if (_title == null || _sub == null) return;
    final a = (smoothstep(kVipRevealSec - 0.10, kVipRevealSec + 0.48, sec) * outroFade).clamp(0.0, 1.0);
    if (a <= 0.01) return;

    // Caption locked symmetrically under the Bronze Drum on the exact `w * 0.5` axis
    // and well inside the < 82% safe zone above the live reaction bar.
    final ty = math.min(drumCy + drumRadius * 1.08, h * 0.695);
    final crestY = ty + 6 * sc;

    final linePaint = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 * sc
      ..shader = ui.Gradient.linear(
        Offset(w * 0.24, crestY),
        Offset(w * 0.76, crestY),
        [
          withA(const Color(0xFFFFD478), 0.0),
          withA(const Color(0xFFFFE59A), 0.58 * a),
          withA(const Color(0xFFFFD478), 0.0),
          withA(const Color(0xFFFFE59A), 0.58 * a),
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
    // Ornate golden flanking diamond filigree accents beside the "VIỆT NAM" emblem
    for (final side in const [-1.0, 1.0]) {
      final fx = w * 0.5 + side * 124 * sc;
      final fy = textTop + 23 * sc;
      star4(c, Offset(fx, fy), (5.5 + 1.5 * hb) * sc, const Color(0xFFFFEA9E), 0.78 * a);
    }

    if (a >= 0.995) {
      // Steady peak hold: skip offscreen saveLayer completely!
      c.drawParagraph(_title!, Offset(0, textTop));
      c.drawParagraph(_sub!, Offset(0, textTop + 49 * sc));
    } else {
      final rect = Rect.fromLTWH(0, textTop - 4 * sc, w, 92 * sc);
      _textLayer.color = Color.fromRGBO(255, 255, 255, a);
      c.saveLayer(rect, _textLayer);
      c.drawParagraph(_title!, Offset(0, textTop));
      c.drawParagraph(_sub!, Offset(0, textTop + 49 * sc));
      c.restore();
    }

    // Cascading golden fairy-dust sparkles drifting gently down strictly BELOW
    // "DNK RADIO" (starts at textTop + 72*sc) so EVERY letter stays razor-crisp!
    final dustN = math.max(10, _gov.scale(24));
    for (var i = 0; i < dustN; i++) {
      final ph = ((sec * (0.46 + 0.24 * hash(i + 2600))) + hash(i + 2640)) % 1.0;
      final fade = smoothstep(0.0, 0.16, ph) * (1.0 - smoothstep(0.66, 1.0, ph)) * a;
      if (fade <= 0.02) continue;
      final dx = w * (0.20 + 0.60 * hash(i + 2680)) + math.sin(ph * 5.2 + i) * 7.5 * sc;
      final dy = textTop + 72 * sc + ph * 40 * sc;
      final tw = 0.5 + 0.5 * math.sin(sec * 7.5 + i * 2.1);
      final col = i % 3 == 0 ? const Color(0xFFFFFFFF) : const Color(0xFFFFE590);
      if (i % 4 == 0) {
        star4(c, Offset(dx, dy), (2.0 + 2.2 * tw) * sc, col, fade * 0.88);
      } else {
        c.drawCircle(
          Offset(dx, dy),
          (0.85 + 1.1 * tw) * sc,
          pooledPaint()
            ..blendMode = BlendMode.plus
            ..color = withA(col, fade * 0.82),
        );
      }
    }
  }
}
