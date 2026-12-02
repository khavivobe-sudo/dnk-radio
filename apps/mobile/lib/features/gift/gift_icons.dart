import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Hand-painted catalog icons Ã¢â‚¬â€ one bespoke vector glyph per gift family, so
/// the gift sheet never looks like an emoji dump.
///
/// Every glyph is authored on a 24Ãƒâ€”24 grid, filled with flat two-tone cel
/// colours and closed with a soft ink outline. Scaling is done with a canvas
/// transform, so the icons stay crisp at every DPR.
class GiftIcon extends StatelessWidget {
  const GiftIcon({
    super.key,
    required this.code,
    this.size = 28,
    this.emoji = '',
    this.tint,
    this.glow = false,
  });

  /// Catalog `GiftDef.code` (e.g. `hangnga`, `tim`, `longden`).
  final String code;

  /// Glyph edge length in logical pixels.
  final double size;

  /// Fallback emoji used when [code] has no bespoke glyph.
  final String emoji;

  /// Optional override for the main fill (selection states, heroes).
  final Color? tint;

  /// Adds a soft outer bloom behind the glyph.
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final known = GiftGlyph.forCode(code);
    if (known == null) {
      if (emoji.isNotEmpty) {
        return SizedBox(
          width: size,
          height: size,
          child: Center(
            child: Text(
              emoji,
              style: TextStyle(fontSize: size * 0.82, height: 1),
            ),
          ),
        );
      }
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: GiftIconPainter(code: code, tint: tint)),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: GiftIconPainter(code: code, tint: tint, glow: glow),
        isComplex: false,
      ),
    );
  }
}

/// The glyph families the catalog knows how to draw.
enum GiftGlyph {
  flower,
  heart,
  star,
  moon,
  lantern,
  changE,
  phoenix,
  mic,
  lotus,
  crown,
  diamond,
  zither,
  meadow,
  rain,
  couple,
  fireworks,
  confession,
  cosmos,
  memory,
  loveStory,
  fairyCastle,
  supercar,
  yacht,
  lightDragon,
  dnkUniverse,
  redRose,
  heartCluster,
  loveBalloon,
  ringBox,
  giftBox,
  // ---- v7.0.0 alpha vector gifts ----
  flowerBouquet,
  moonGaze,
  courtDance,
  // ---- v8.0.0 alpha vector gifts ----
  sakuraPetal,
  starRainbow,
  skyLantern,
  moonLantern;

  static GiftGlyph? forCode(String code) {
    final c = code.toLowerCase();
    // Specific families first: `phuonghoang` contains "hoa" and must not fall
    // through to the flower glyph.
    if (c == 'hoahong') return redRose;
    if (c == 'timbay') return heartCluster;
    if (c == 'bongbay_tinhyeu') return loveBalloon;
    if (c == 'hopnhan_nho') return ringBox;
    if (c == 'canhdong_gio' || c == 'canhdong' || c.contains('meadow')) return meadow;
    if (c == 'mua_saobang' || c.contains('rain')) return rain;
    if (c == 'capdoi_tinhyeu' || c.contains('couple')) return couple;
    if (c == 'phaohoa_ruc_ro' || c == 'phaohoa' || c.contains('firework')) return fireworks;
    if (c == 'totinh_langman' || c.contains('confess') || c.contains('totinh')) return confession;
    if (c == 'vutru_nganha' || c == 'aurora' || c == 'void' || c.contains('cosmos')) return cosmos;
    if (c == 'hoiuc_muathu' || c.contains('hoiuc') || c.contains('memory')) return memory;
    if (c == 'chuyendoita' || c.contains('lovestory')) return loveStory;
    if (c == 'thienduong_cotich' || c.contains('cotich') || c.contains('castle')) return fairyCastle;
    if (c == 'sieuxe_neon' || c.contains('sieuxe') || c.contains('supercar')) return supercar;
    if (c == 'duthuyen_hoanggia' || c.contains('duthuyen') || c.contains('yacht')) return yacht;
    if (c == 'rong_anhsang' || c.contains('rong_anh')) return lightDragon;
    if (c == 'dnk_universe') return dnkUniverse;
    // ---- v7.0.0 alpha vector gifts ----
    // Mapped explicitly (not left to the fuzzy fallbacks below) because each one
    // would otherwise land on a wrong glyph: `tang_hoa` would fall through to the
    // generic flower instead of the bouquet, `soi_trang` would hit the moon glyph
    // rather than the lantern-lit night scene it actually is, and
    // `co_trang_mua` would match the `trang` substring and become a moon.
    if (c == 'tang_hoa') return flowerBouquet;
    if (c == 'soi_trang') return moonGaze;
    if (c == 'co_trang_mua') return courtDance;
    // ---- v8.0.0 ----
    // Explicit, because the fuzzy fallbacks below would send `phao_dang` to the
    // generic firework and `den_long` to the plain lantern instead of the
    // moon-and-lantern arrangement they actually are.
    if (c == 'hoa_anh_dao') return sakuraPetal;
    if (c == 'cau_vong_sao') return starRainbow;
    if (c == 'phao_dang') return skyLantern;
    if (c == 'den_long') return moonLantern;
    if (c == 'hangnga' || c.contains('change') || c.contains('chang_e')) return changE;
    if (c == 'phuonghoang' || c.contains('phoenix') || c.contains('phuong')) return phoenix;
    if (c == 'bonghoa' || c == 'flower' || c == 'hoa') return flower;
    if (c == 'tim' || c == 'heart' || c.contains('heart')) return heart;
    if (c == 'sao' || c == 'star' || c.contains('star')) return star;
    if (c == 'trangsang' || c == 'moon' || c.contains('moon') || c.contains('trang')) return moon;
    if (c == 'longden' || c == 'lantern' || c.contains('lantern') || c.contains('longden')) {
      return lantern;
    }
    if (c.contains('mic') || c.contains('micro')) return mic;
    if (c.contains('lotus') || c.contains('sen')) return lotus;
    if (c.contains('crown') || c.contains('vuong')) return crown;
    if (c.contains('diamond') || c.contains('kimcuong')) return diamond;
    if (c.contains('guzheng') || c.contains('zither') || c.contains('tranh') || c == 'dan') {
      return zither;
    }
    return null;
  }
}

/// Paint-only icon renderer (used directly by the gift grid when it wants to
/// avoid a widget wrapper).
class GiftIconPainter extends CustomPainter {
  GiftIconPainter({required this.code, this.tint, this.glow = false});

  final String code;
  final Color? tint;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / 24.0;
    canvas.save();
    canvas.translate((size.width - 24 * k) / 2, (size.height - 24 * k) / 2);
    canvas.scale(k);

    if (glow) {
      final halo = Paint()
        ..shader = RadialGradient(
          colors: [DnkColors.gold.withValues(alpha: 0.32), DnkColors.gold.withValues(alpha: 0)],
        ).createShader(const Rect.fromLTWH(-6, -6, 36, 36));
      canvas.drawCircle(const Offset(12, 12), 18, halo);
    }

    final glyph = GiftGlyph.forCode(code) ?? GiftGlyph.giftBox;
    final palette = _Palette.of(glyph, tint);
    switch (glyph) {
      case GiftGlyph.flower:
        _flower(canvas, palette);
        break;
      case GiftGlyph.heart:
        _heart(canvas, palette);
        break;
      case GiftGlyph.star:
        _star(canvas, palette);
        break;
      case GiftGlyph.moon:
        _moon(canvas, palette);
        break;
      case GiftGlyph.lantern:
        _lantern(canvas, palette);
        break;
      case GiftGlyph.changE:
        _changE(canvas, palette);
        break;
      case GiftGlyph.phoenix:
        _phoenix(canvas, palette);
        break;
      case GiftGlyph.mic:
        _mic(canvas, palette);
        break;
      case GiftGlyph.lotus:
        _lotus(canvas, palette);
        break;
      case GiftGlyph.crown:
        _crown(canvas, palette);
        break;
      case GiftGlyph.diamond:
        _diamond(canvas, palette);
        break;
      case GiftGlyph.zither:
        _zither(canvas, palette);
        break;
      case GiftGlyph.meadow:
        _meadow(canvas, palette);
        break;
      case GiftGlyph.rain:
        _rain(canvas, palette);
        break;
      case GiftGlyph.couple:
        _couple(canvas, palette);
        break;
      case GiftGlyph.fireworks:
        _fireworks(canvas, palette);
        break;
      case GiftGlyph.confession:
        _confession(canvas, palette);
        break;
      case GiftGlyph.cosmos:
        _cosmos(canvas, palette);
        break;
      case GiftGlyph.memory:
        _memory(canvas, palette);
        break;
      case GiftGlyph.loveStory:
        _loveStory(canvas, palette);
        break;
      case GiftGlyph.fairyCastle:
        _fairyCastle(canvas, palette);
        break;
      case GiftGlyph.supercar:
        _supercar(canvas, palette);
        break;
      case GiftGlyph.yacht:
        _yacht(canvas, palette);
        break;
      case GiftGlyph.lightDragon:
        _lightDragon(canvas, palette);
        break;
      case GiftGlyph.dnkUniverse:
        _dnkUniverse(canvas, palette);
        break;
      case GiftGlyph.redRose:
        _redRose(canvas, palette);
        break;
      case GiftGlyph.heartCluster:
        _heartCluster(canvas, palette);
        break;
      case GiftGlyph.loveBalloon:
        _loveBalloon(canvas, palette);
        break;
      case GiftGlyph.ringBox:
        _ringBox(canvas, palette);
        break;
      case GiftGlyph.giftBox:
        _giftBox(canvas, palette);
        break;
      // ---- v7.0.0 alpha vector gifts ----
      case GiftGlyph.flowerBouquet:
        _flowerBouquet(canvas, palette);
        break;
      case GiftGlyph.moonGaze:
        _moonGaze(canvas, palette);
        break;
      case GiftGlyph.courtDance:
        _courtDance(canvas, palette);
        break;
      // ---- v8.0.0 alpha vector gifts ----
      case GiftGlyph.sakuraPetal:
        _sakuraPetal(canvas, palette);
        break;
      case GiftGlyph.starRainbow:
        _starRainbow(canvas, palette);
        break;
      case GiftGlyph.skyLantern:
        _skyLantern(canvas, palette);
        break;
      case GiftGlyph.moonLantern:
        _moonLantern(canvas, palette);
        break;
    }
    canvas.restore();
  }

  // ---------------------------------------------------------------- glyphs
  void _flower(Canvas canvas, _Palette p) {
    const center = Offset(12, 12.6);
    final petal = Paint()..color = p.primary;
    final petalEdge = Paint()..color = p.deep;
    for (var i = 0; i < 5; i++) {
      final a = -math.pi / 2 + i * math.pi * 2 / 5;
      final c = center + Offset(math.cos(a), math.sin(a)) * 4.6;
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..cubicTo(
          c.dx - math.sin(a) * 3.4,
          c.dy + math.cos(a) * 3.4,
          c.dx + math.sin(a) * 3.4,
          c.dy - math.cos(a) * 3.4,
          center.dx + math.cos(a) * 8.4,
          center.dy + math.sin(a) * 8.4,
        )
        ..cubicTo(
          c.dx + math.sin(a) * 3.1,
          c.dy - math.cos(a) * 3.1,
          c.dx - math.sin(a) * 3.1,
          c.dy + math.cos(a) * 3.1,
          center.dx,
          center.dy,
        )
        ..close();
      canvas.drawPath(path, petal);
      // Hard cel shadow on the lower half of each petal.
      final shadow = Path()
        ..moveTo(center.dx, center.dy)
        ..cubicTo(
          c.dx - math.sin(a) * 3.1,
          c.dy + math.cos(a) * 3.1,
          c.dx + math.sin(a) * 3.1,
          c.dy - math.cos(a) * 3.1,
          center.dx + math.cos(a) * 8.4,
          center.dy + math.sin(a) * 8.4,
        )
        ..lineTo(center.dx + math.cos(a + 0.85) * 3.2, center.dy + math.sin(a + 0.85) * 3.2)
        ..close();
      canvas.drawPath(shadow, petalEdge);
    }
    canvas.drawCircle(center, 3.1, Paint()..color = p.accent);
    canvas.drawCircle(center.translate(-0.8, -0.9), 1.2, Paint()..color = p.highlight);
  }

  void _heart(Canvas canvas, _Palette p) {
    final heart = Path()
      ..moveTo(12, 20.6)
      ..cubicTo(4.8, 15.6, 2.4, 12.5, 2.4, 9.2)
      ..cubicTo(2.4, 5.9, 5.0, 3.6, 8.0, 3.6)
      ..cubicTo(9.8, 3.6, 11.2, 4.5, 12, 5.9)
      ..cubicTo(12.8, 4.5, 14.2, 3.6, 16.0, 3.6)
      ..cubicTo(19.0, 3.6, 21.6, 5.9, 21.6, 9.2)
      ..cubicTo(21.6, 12.5, 19.2, 15.6, 12, 20.6)
      ..close();
    canvas.drawPath(heart, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..moveTo(12, 20.6)
        ..cubicTo(4.8, 15.6, 2.4, 12.5, 2.4, 9.2)
        ..cubicTo(2.4, 8.4, 2.5, 7.7, 2.8, 7.0)
        ..cubicTo(6.0, 11.0, 8.6, 15.3, 12, 20.6)
        ..close(),
      Paint()..color = p.deep,
    );
    canvas.drawPath(
      Path()
        ..moveTo(6.6, 6.4)
        ..cubicTo(7.5, 5.4, 8.6, 5.0, 9.7, 5.1)
        ..cubicTo(8.6, 6.3, 8.0, 7.7, 7.8, 9.2)
        ..cubicTo(7.0, 8.4, 6.4, 7.4, 6.6, 6.4)
        ..close(),
      Paint()..color = p.highlight.withValues(alpha: 0.85),
    );
    _outline(canvas, heart, p, width: 0.9);
  }

  void _star(Canvas canvas, _Palette p) {
    final star = _starPath(const Offset(12, 12.4), 9.2, 4.2);
    canvas.drawPath(star, Paint()..color = p.primary);
    final shadow = _starPath(const Offset(12.4, 12.8), 7.0, 3.1);
    canvas.save();
    canvas.clipPath(star);
    canvas.drawPath(shadow, Paint()..color = p.deep);
    canvas.restore();
    canvas.drawCircle(const Offset(9.4, 8.6), 1.1, Paint()..color = p.highlight);
    _outline(canvas, star, p, width: 0.9);
  }

  void _moon(Canvas canvas, _Palette p) {
    final halo = Paint()
      ..shader = RadialGradient(
        colors: [p.accent.withValues(alpha: 0.28), p.accent.withValues(alpha: 0)],
      ).createShader(const Rect.fromLTWH(0, 0, 24, 24));
    canvas.drawCircle(const Offset(12, 12), 12, halo);
    final disc = Path()..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.2));
    canvas.drawPath(disc, Paint()..color = p.primary);
    canvas.save();
    canvas.clipPath(disc);
    canvas.drawCircle(const Offset(9, 15.2), 7.2, Paint()..color = p.deep.withValues(alpha: 0.55));
    for (final crater in const [
      Offset(8.2, 9.1),
      Offset(14.4, 8.2),
      Offset(15.2, 14.6),
      Offset(9.8, 13.4),
    ]) {
      canvas.drawCircle(crater, 1.35, Paint()..color = p.deep.withValues(alpha: 0.5));
    }
    canvas.restore();
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(12, 12), radius: 8.2),
      math.pi * 1.05,
      math.pi * 0.85,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = p.highlight.withValues(alpha: 0.7),
    );
  }

  void _lantern(Canvas canvas, _Palette p) {
    final body = Path()
      ..moveTo(12, 3.4)
      ..cubicTo(17.6, 3.4, 20.2, 8.0, 19.6, 12.4)
      ..cubicTo(19.1, 16.0, 16.0, 18.2, 12, 18.2)
      ..cubicTo(8.0, 18.2, 4.9, 16.0, 4.4, 12.4)
      ..cubicTo(3.8, 8.0, 6.4, 3.4, 12, 3.4)
      ..close();
    canvas.drawPath(body, Paint()..color = p.primary);
    canvas.save();
    canvas.clipPath(body);
    canvas.drawRect(const Rect.fromLTWH(0, 13.4, 24, 6), Paint()..color = p.deep);
    canvas.drawRect(const Rect.fromLTWH(0, 3.0, 24, 3.0), Paint()..color = p.accent.withValues(alpha: 0.5));
    for (var i = 1; i < 5; i++) {
      final x = 4.8 + i * 3.0;
      canvas.drawLine(
        Offset(x, 4.0),
        Offset(x + 0.3, 18.0),
        Paint()
          ..strokeWidth = 0.65
          ..color = p.deep.withValues(alpha: 0.55),
      );
    }
    canvas.restore();
    _outline(canvas, body, p, width: 0.9);
    // top cap + bottom cap + tassel
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(9.2, 1.0, 5.6, 2.2), const Radius.circular(0.9)),
      Paint()..color = p.accent,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(9.2, 17.9, 5.6, 2.0), const Radius.circular(0.9)),
      Paint()..color = p.accent,
    );
    final tassel = Path()
      ..moveTo(12, 19.9)
      ..lineTo(12, 21.0)
      ..cubicTo(10.4, 21.4, 10.1, 22.2, 10.3, 23.0)
      ..lineTo(13.7, 23.0)
      ..cubicTo(13.9, 22.2, 13.6, 21.4, 12, 21.0)
      ..close();
    canvas.drawPath(tassel, Paint()..color = p.accent);
  }

  void _changE(Canvas canvas, _Palette p) {
    // A crescent cradling a tiny dancing silhouette with a ribbon curl Ã¢â‚¬â€
    // the catalog's hero glyph.
    final halo = Paint()
      ..shader = RadialGradient(
        colors: [p.accent.withValues(alpha: 0.34), p.accent.withValues(alpha: 0)],
      ).createShader(const Rect.fromLTWH(-2, -2, 28, 28));
    canvas.drawCircle(const Offset(12, 11.5), 13.5, halo);

    final moon = Path()
      ..moveTo(6.0, 3.2)
      ..cubicTo(2.7, 5.2, 1.2, 8.6, 2.0, 12.0)
      ..cubicTo(2.9, 15.9, 6.5, 18.8, 10.6, 18.8)
      ..cubicTo(12.8, 18.8, 14.8, 18.0, 16.3, 16.7)
      ..cubicTo(12.5, 17.2, 8.5, 14.6, 7.4, 10.8)
      ..cubicTo(6.6, 7.9, 7.6, 5.0, 10.2, 3.3)
      ..cubicTo(8.8, 2.9, 7.3, 2.9, 6.0, 3.2)
      ..close();
    canvas.drawPath(moon, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..moveTo(6.0, 3.2)
        ..cubicTo(2.7, 5.2, 1.2, 8.6, 2.0, 12.0)
        ..cubicTo(2.4, 13.8, 3.3, 15.4, 4.5, 16.6)
        ..cubicTo(4.2, 12.1, 5.3, 8.1, 8.4, 4.4)
        ..cubicTo(7.6, 3.8, 6.8, 3.4, 6.0, 3.2)
        ..close(),
      Paint()..color = p.deep,
    );

    // silhouette: head + robe + raised arm
    final ink = Paint()..color = p.deep.withValues(alpha: 0.92);
    canvas.drawCircle(const Offset(14.6, 6.2), 1.6, ink);
    final body = Path()
      ..moveTo(14.4, 8.0)
      ..cubicTo(16.2, 8.6, 16.8, 10.4, 16.2, 12.2)
      ..lineTo(17.6, 18.0)
      ..cubicTo(15.6, 18.8, 13.4, 18.8, 11.6, 18.0)
      ..cubicTo(12.4, 15.4, 13.2, 11.4, 14.4, 8.0)
      ..close();
    canvas.drawPath(body, ink);
    final arm = Path()
      ..moveTo(15.4, 9.4)
      ..cubicTo(17.2, 8.6, 18.4, 7.2, 18.8, 5.6);
    canvas.drawPath(
      arm,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round
        ..color = p.deep,
    );
    final ribbon = Path()
      ..moveTo(18.8, 5.6)
      ..cubicTo(21.4, 4.6, 22.2, 7.0, 20.6, 8.4)
      ..cubicTo(19.0, 9.8, 17.4, 8.4, 18.4, 7.2);
    canvas.drawPath(
      ribbon,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeCap = StrokeCap.round
        ..color = p.accent,
    );
    canvas.drawCircle(const Offset(21.4, 3.6), 0.9, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(5.4, 20.6), 0.7, Paint()..color = p.accent.withValues(alpha: 0.8));
  }

  void _phoenix(Canvas canvas, _Palette p) {
    final wing = Paint()..color = p.primary;
    final wingShade = Paint()..color = p.deep;
    final accent = Paint()..color = p.accent;

    // Swept wings.
    final rightWing = Path()
      ..moveTo(11.6, 12.4)
      ..cubicTo(14.0, 8.4, 18.6, 5.4, 22.6, 5.0)
      ..cubicTo(21.0, 8.4, 19.0, 11.2, 16.0, 13.4)
      ..cubicTo(14.6, 14.4, 13.0, 13.8, 11.6, 12.4)
      ..close();
    canvas.drawPath(rightWing, wing);
    final leftWing = Path()
      ..moveTo(12.4, 12.4)
      ..cubicTo(10.0, 8.4, 5.4, 5.4, 1.4, 5.0)
      ..cubicTo(3.0, 8.4, 5.0, 11.2, 8.0, 13.4)
      ..cubicTo(9.4, 14.4, 11.0, 13.8, 12.4, 12.4)
      ..close();
    canvas.drawPath(leftWing, wing);
    // Cel shadow on the inner wing edge.
    canvas.drawPath(
      Path()
        ..moveTo(11.6, 12.4)
        ..cubicTo(13.6, 10.2, 15.8, 8.4, 18.0, 7.2)
        ..cubicTo(16.0, 10.4, 14.2, 12.4, 12.4, 13.6)
        ..close(),
      wingShade,
    );

    // Tail feathers.
    for (final spread in const [-1.0, 0.0, 1.0]) {
      final tail = Path()
        ..moveTo(12, 16.4)
        ..cubicTo(
          12 + spread * 2.2,
          18.6,
          12 + spread * 3.4,
          20.4,
          12 + spread * 4.6,
          22.4,
        )
        ..cubicTo(
          12 + spread * 2.4,
          21.6,
          12 + spread * 1.2,
          19.6,
          12,
          17.4,
        )
        ..close();
      canvas.drawPath(tail, spread == 0 ? accent : wing);
    }

    // Body + head.
    final body = Path()
      ..moveTo(12, 9.4)
      ..cubicTo(13.8, 10.4, 14.2, 13.2, 12.0, 16.6)
      ..cubicTo(9.8, 13.2, 10.2, 10.4, 12, 9.4)
      ..close();
    canvas.drawPath(body, accent);
    canvas.drawCircle(const Offset(12, 8.2), 1.9, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..moveTo(13.7, 8.0)
        ..lineTo(15.6, 8.9)
        ..lineTo(13.8, 9.4)
        ..close(),
      Paint()..color = p.accent,
    );
    canvas.drawCircle(const Offset(12.7, 7.7), 0.45, Paint()..color = p.outline);
    // Flame crest.
    final crest = Path()
      ..moveTo(12, 6.2)
      ..cubicTo(11.0, 4.6, 11.8, 3.0, 12.4, 2.2)
      ..cubicTo(12.2, 3.8, 13.4, 4.4, 13.0, 6.0)
      ..close();
    canvas.drawPath(crest, accent);
    canvas.drawCircle(const Offset(12, 12), 1.0, Paint()..color = p.highlight.withValues(alpha: 0.8));
  }

  void _mic(Canvas canvas, _Palette p) {
    final head = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(9.4, 2.6, 5.2, 9.6),
          const Radius.circular(2.6),
        ),
      );
    canvas.drawPath(head, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(12.4, 2.6, 2.2, 9.6),
            const Radius.circular(1.1),
          ),
        ),
      Paint()..color = p.deep,
    );
    final cradle = Path()
      ..moveTo(5.8, 10.2)
      ..cubicTo(5.8, 14.8, 8.6, 17.4, 12.0, 17.4)
      ..cubicTo(15.4, 17.4, 18.2, 14.8, 18.2, 10.2);
    canvas.drawPath(
      cradle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = p.accent,
    );
    canvas.drawLine(const Offset(12, 17.4), const Offset(12, 21.2), Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = p.accent);
    canvas.drawLine(const Offset(8.6, 21.4), const Offset(15.4, 21.4), Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = p.accent);
    canvas.drawCircle(const Offset(10.4, 5.0), 0.8, Paint()..color = p.highlight.withValues(alpha: 0.9));
  }

  void _lotus(Canvas canvas, _Palette p) {
    final back = Paint()..color = p.deep;
    final front = Paint()..color = p.primary;
    for (final a in [-1.02, 1.02]) {
      final path = Path()
        ..moveTo(12, 19.4)
        ..cubicTo(12 + math.sin(a) * 8.6, 15.4, 12 + math.sin(a) * 8.0, 8.2, 12, 3.2)
        ..cubicTo(12 + math.sin(a) * 4.6, 8.6, 12 + math.sin(a) * 4.4, 15.8, 12, 19.4)
        ..close();
      canvas.drawPath(path, back);
    }
    for (final a in [-0.52, 0.52]) {
      final path = Path()
        ..moveTo(12, 19.6)
        ..cubicTo(12 + math.sin(a) * 6.4, 14.6, 12 + math.sin(a) * 6.0, 7.4, 12, 2.6)
        ..cubicTo(12 + math.sin(a) * 3.4, 8.0, 12 + math.sin(a) * 3.2, 15.4, 12, 19.6)
        ..close();
      canvas.drawPath(path, Paint()..color = p.accent);
    }
    final center = Path()
      ..moveTo(12, 20.4)
      ..cubicTo(8.0, 18.8, 6.6, 13.4, 12, 8.4)
      ..cubicTo(17.4, 13.4, 16.0, 18.8, 12, 20.4)
      ..close();
    canvas.drawPath(center, front);
    canvas.drawPath(
      Path()
        ..moveTo(12, 20.4)
        ..cubicTo(10.6, 18.6, 10.2, 15.6, 12, 12.6)
        ..cubicTo(12.6, 15.6, 12.8, 18.2, 12, 20.4)
        ..close(),
      Paint()..color = p.highlight.withValues(alpha: 0.55),
    );
  }

  void _crown(Canvas canvas, _Palette p) {
    final crown = Path()
      ..moveTo(3.4, 8.0)
      ..lineTo(7.4, 12.4)
      ..lineTo(12, 5.4)
      ..lineTo(16.6, 12.4)
      ..lineTo(20.6, 8.0)
      ..lineTo(19.2, 18.4)
      ..cubicTo(16.8, 19.4, 7.2, 19.4, 4.8, 18.4)
      ..close();
    canvas.drawPath(crown, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..moveTo(3.4, 8.0)
        ..lineTo(7.4, 12.4)
        ..lineTo(12, 5.4)
        ..lineTo(12, 19.0)
        ..cubicTo(9.0, 19.4, 6.0, 19.1, 4.8, 18.4)
        ..close(),
      Paint()..color = p.deep,
    );
    canvas.drawPath(
      Path()
        ..moveTo(5.4, 15.0)
        ..lineTo(18.6, 15.0)
        ..lineTo(18.4, 17.6)
        ..cubicTo(15.6, 18.2, 8.4, 18.2, 5.6, 17.6)
        ..close(),
      Paint()..color = p.accent,
    );
    for (final c in const [Offset(7.2, 7.6), Offset(16.8, 7.6)]) {
      canvas.drawCircle(c, 1.1, Paint()..color = p.highlight);
    }
    _outline(canvas, crown, p, width: 0.85);
  }

  void _diamond(Canvas canvas, _Palette p) {
    final gem = Path()
      ..moveTo(7.0, 4.0)
      ..lineTo(17.0, 4.0)
      ..lineTo(21.0, 9.4)
      ..lineTo(12, 21.0)
      ..lineTo(3.0, 9.4)
      ..close();
    canvas.drawPath(gem, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..moveTo(7.0, 4.0)
        ..lineTo(12, 4.0)
        ..lineTo(12, 21.0)
        ..lineTo(3.0, 9.4)
        ..close(),
      Paint()..color = p.deep,
    );
    canvas.drawPath(
      Path()
        ..moveTo(3.0, 9.4)
        ..lineTo(21.0, 9.4)
        ..lineTo(12, 21.0)
        ..close(),
      Paint()..color = p.primary,
    );
    canvas.drawPath(
      Path()
        ..moveTo(7.0, 4.0)
        ..lineTo(9.6, 9.4)
        ..lineTo(12, 4.0)
        ..close(),
      Paint()..color = p.highlight,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12, 4.0)
        ..lineTo(12, 21.0)
        ..lineTo(21.0, 9.4)
        ..close(),
      Paint()..color = p.accent.withValues(alpha: 0.55),
    );
    _outline(canvas, gem, p, width: 0.8);
  }

  void _zither(Canvas canvas, _Palette p) {
    final body = Path()
      ..moveTo(3.0, 7.0)
      ..cubicTo(7.6, 6.2, 16.4, 6.2, 21.0, 7.0)
      ..cubicTo(21.6, 10.6, 21.6, 14.6, 21.0, 18.2)
      ..cubicTo(16.2, 19.0, 7.8, 19.0, 3.0, 18.2)
      ..cubicTo(2.4, 14.6, 2.4, 10.6, 3.0, 7.0)
      ..close();
    canvas.drawPath(body, Paint()..color = p.primary);
    canvas.save();
    canvas.clipPath(body);
    canvas.drawRect(const Rect.fromLTWH(0, 14.4, 24, 5.4), Paint()..color = p.deep);
    for (var i = 0; i < 5; i++) {
      final y = 8.6 + i * 1.6;
      canvas.drawLine(
        Offset(4.4, y),
        Offset(19.8, y + 0.4),
        Paint()
          ..strokeWidth = 0.8
          ..color = (i.isEven ? p.accent : p.highlight).withValues(alpha: 0.85),
      );
    }
    canvas.restore();
    _outline(canvas, body, p, width: 0.85);
    for (var i = 0; i < 3; i++) {
      final x = 6.6 + i * 1.0;
      canvas.drawCircle(Offset(x, 6.9), 0.7, Paint()..color = p.accent);
    }
  }

  void _giftBox(Canvas canvas, _Palette p) {
    final box = Path()
      ..addRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(3.4, 9.4, 17.2, 11.6), const Radius.circular(1.8)),
      );
    canvas.drawPath(box, Paint()..color = p.primary);
    canvas.drawPath(
      Path()
        ..addRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(10.6, 9.4, 2.8, 11.6), const Radius.circular(0.6)),
        ),
      Paint()..color = p.accent,
    );
    final lid = Path()
      ..addRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(2.4, 6.4, 19.2, 3.4), const Radius.circular(1.2)),
      );
    canvas.drawPath(lid, Paint()..color = p.deep);
    final bow = Path()
      ..moveTo(12, 6.4)
      ..cubicTo(9.0, 6.2, 7.0, 2.2, 10.0, 2.4)
      ..cubicTo(12.0, 2.5, 12.0, 5.0, 12, 6.4)
      ..cubicTo(12.0, 5.0, 12.0, 2.5, 14.0, 2.4)
      ..cubicTo(17.0, 2.2, 15.0, 6.2, 12, 6.4)
      ..close();
    canvas.drawPath(bow, Paint()..color = p.accent);
  }

  // ---------------------------------------------------------------- helpers
  void _outline(Canvas canvas, Path path, _Palette p, {double width = 1.0}) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..color = p.outline.withValues(alpha: 0.55),
    );
  }

  void _meadow(Canvas canvas, _Palette p) {
    // Rolling emerald hill + glowing sun + golden wheat stalks
    canvas.drawCircle(const Offset(17.5, 6.5), 3.2, Paint()..color = p.accent);
    final hill = Path()
      ..moveTo(2, 20.5)
      ..quadraticBezierTo(9, 13.5, 16, 16.5)
      ..quadraticBezierTo(20, 18.2, 22, 16.5)
      ..lineTo(22, 21.5)
      ..lineTo(2, 21.5)
      ..close();
    canvas.drawPath(hill, Paint()..color = p.primary);
    final stalk = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = p.accent;
    for (final (x, h) in const [(6.5, 11.0), (11.0, 9.2), (15.5, 11.4)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, 19.5)
          ..quadraticBezierTo(x + 1.4, (19.5 + h) / 2, x + 2.2, h),
        stalk,
      );
      canvas.drawCircle(Offset(x + 2.2, h), 1.4, Paint()..color = p.highlight);
    }
  }

  void _rain(Canvas canvas, _Palette p) {
    // Luminous cyan umbrella + falling crystal rain droplets
    final dome = Path()
      ..arcTo(const Rect.fromLTWH(4, 7.5, 16, 12), math.pi, math.pi, false)
      ..close();
    canvas.drawPath(dome, Paint()..color = p.primary);
    canvas.drawPath(
      dome,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = p.highlight,
    );
    final handle = Path()
      ..moveTo(12, 7.2)
      ..lineTo(12, 19.2)
      ..arcToPoint(const Offset(14.8, 19.2), radius: const Radius.circular(1.4), clockwise: false);
    canvas.drawPath(
      handle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = p.highlight,
    );
    final drop = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..color = p.accent;
    for (final o in const [Offset(6.5, 3.2), Offset(12.2, 2.2), Offset(18.0, 3.8)]) {
      canvas.drawLine(o, o + const Offset(-0.9, 2.8), drop);
    }
  }

  void _couple(Canvas canvas, _Palette p) {
    // Golden crescent moon + two glowing hearts nestled inside
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: const Offset(11.5, 12.5), radius: 8.2)),
      Path()..addOval(Rect.fromCircle(center: const Offset(14.5, 10.6), radius: 6.7)),
    );
    canvas.drawPath(moon, Paint()..color = p.accent);
    canvas.drawCircle(const Offset(9.5, 13.8), 1.8, Paint()..color = p.deep);
    canvas.drawCircle(const Offset(12.7, 14.2), 1.6, Paint()..color = p.deep);
    final heart = Path()
      ..moveTo(12.2, 10.8)
      ..cubicTo(9.4, 8.8, 9.8, 6.2, 12.2, 7.8)
      ..cubicTo(14.6, 6.2, 15.0, 8.8, 12.2, 10.8)
      ..close();
    canvas.drawPath(heart, Paint()..color = p.primary);
  }

  void _fireworks(Canvas canvas, _Palette p) {
    // Radiant multi-ray golden-magenta firework blossom
    const c = Offset(12, 11.5);
    for (var i = 0; i < 10; i++) {
      final a = (i * math.pi * 2) / 10;
      final r = i.isEven ? 8.2 : 5.8;
      final end = c + Offset(math.cos(a) * r, math.sin(a) * r);
      canvas.drawLine(
        c + Offset(math.cos(a) * 2.2, math.sin(a) * 2.2),
        end,
        Paint()
          ..strokeWidth = i.isEven ? 1.6 : 1.2
          ..strokeCap = StrokeCap.round
          ..color = i.isEven ? p.primary : p.accent,
      );
      canvas.drawCircle(end, 1.1, Paint()..color = p.highlight);
    }
    canvas.drawCircle(c, 2.2, Paint()..color = p.highlight);
  }

  void _confession(Canvas canvas, _Palette p) {
    // Faceted diamond ring framed by glowing pink heart aura
    canvas.drawCircle(
      const Offset(12, 14.5),
      5.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = p.accent,
    );
    final gem = Path()
      ..moveTo(9.2, 4.8)
      ..lineTo(14.8, 4.8)
      ..lineTo(16.6, 7.2)
      ..lineTo(12.0, 10.6)
      ..lineTo(7.4, 7.2)
      ..close();
    canvas.drawPath(gem, Paint()..color = p.primary);
    canvas.drawPath(
      gem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = p.highlight,
    );
    canvas.drawCircle(const Offset(18.5, 5.2), 1.3, Paint()..color = p.highlight);
  }

  void _cosmos(Canvas canvas, _Palette p) {
    // Tilted iridescent ringed Saturn planet + sparkling stars
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(-0.35);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 19.5, height: 6.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = p.accent,
    );
    canvas.drawCircle(Offset.zero, 5.2, Paint()..color = p.primary);
    canvas.drawArc(
      Rect.fromCenter(center: Offset.zero, width: 19.5, height: 6.2),
      0,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = p.highlight,
    );
    canvas.restore();
    canvas.drawCircle(const Offset(5.2, 5.5), 1.1, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(19.2, 17.5), 1.0, Paint()..color = p.accent);
  }

  void _memory(Canvas canvas, _Palette p) {
    // Polaroid frame + glowing autumn maple leaf
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(-0.12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-7.5, -8.5, 15, 17), const Radius.circular(2)),
      Paint()..color = p.highlight,
    );
    canvas.drawRect(const Rect.fromLTWH(-6, -7, 12, 11), Paint()..color = p.deep);
    canvas.drawCircle(const Offset(0, -1.5), 3.2, Paint()..color = p.accent);
    canvas.restore();
    canvas.drawCircle(const Offset(18.5, 6.2), 2.5, Paint()..color = p.primary);
  }

  void _loveStory(Canvas canvas, _Palette p) {
    // Glowing origami boat on rainbow arc with floating heart
    canvas.drawArc(
      const Rect.fromLTWH(2, 12, 20, 12),
      math.pi * 1.1,
      math.pi * 0.8,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = p.accent,
    );
    final boat = Path()
      ..moveTo(5.5, 13.5)
      ..lineTo(18.5, 13.5)
      ..lineTo(16, 17.5)
      ..lineTo(8, 17.5)
      ..close();
    canvas.drawPath(boat, Paint()..color = p.highlight);
    final sail = Path()
      ..moveTo(8.5, 13.5)
      ..lineTo(12, 6.5)
      ..lineTo(15.5, 13.5)
      ..close();
    canvas.drawPath(sail, Paint()..color = p.primary);
    canvas.drawCircle(const Offset(12, 4.5), 1.6, Paint()..color = p.accent);
  }

  void _fairyCastle(Canvas canvas, _Palette p) {
    // Crystal fairytale castle spires on cloud with magic halo
    canvas.drawArc(
      const Rect.fromLTWH(2.5, 3, 19, 18),
      math.pi * 1.05,
      math.pi * 0.90,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = p.accent,
    );
    for (final (x, topY, w) in const [(6.8, 10.5, 3.2), (12.0, 6.2, 4.4), (17.2, 10.5, 3.2)]) {
      canvas.drawRect(Rect.fromLTWH(x - w / 2, topY, w, 18 - topY), Paint()..color = p.highlight);
      final spire = Path()
        ..moveTo(x - w * 0.72, topY)
        ..lineTo(x, topY - 4.0)
        ..lineTo(x + w * 0.72, topY)
        ..close();
      canvas.drawPath(spire, Paint()..color = p.primary);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(3.5, 16.5, 17, 4.2), const Radius.circular(2.5)),
      Paint()..color = p.highlight,
    );
  }

  void _supercar(Canvas canvas, _Palette p) {
    // Sleek cyber hypercar silhouette with cyan neon trim & wheels
    final body = Path()
      ..moveTo(2.5, 15.5)
      ..lineTo(4.0, 12.2)
      ..lineTo(8.5, 9.0)
      ..lineTo(15.5, 9.2)
      ..lineTo(20.5, 12.6)
      ..lineTo(21.5, 15.5)
      ..close();
    canvas.drawPath(body, Paint()..color = p.primary);
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = p.accent,
    );
    canvas.drawCircle(const Offset(7.2, 16.0), 2.4, Paint()..color = p.deep);
    canvas.drawCircle(const Offset(17.0, 16.0), 2.4, Paint()..color = p.deep);
    canvas.drawCircle(const Offset(7.2, 16.0), 1.3, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(17.0, 16.0), 1.3, Paint()..color = p.highlight);
  }

  void _yacht(Canvas canvas, _Palette p) {
    // Multi-deck golden-white luxury yacht over cyan ocean wave
    canvas.drawRect(const Rect.fromLTWH(9, 7.5, 8, 3.2), Paint()..color = p.highlight);
    final hull = Path()
      ..moveTo(3, 11)
      ..lineTo(21, 11)
      ..lineTo(19.5, 16.5)
      ..lineTo(6.5, 16.5)
      ..close();
    canvas.drawPath(hull, Paint()..color = p.highlight);
    canvas.drawLine(
      const Offset(4.5, 13.5),
      const Offset(20.0, 13.5),
      Paint()
        ..strokeWidth = 1.6
        ..color = p.accent,
    );
    canvas.drawLine(
      const Offset(2.5, 19.0),
      const Offset(21.5, 19.0),
      Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = p.primary,
    );
  }

  void _lightDragon(Canvas canvas, _Palette p) {
    // S-coiling luminous golden-jade dragon with glowing energy pearl
    final coil = Path()
      ..moveTo(5, 18.5)
      ..cubicTo(2, 12, 10, 13, 12, 9.5)
      ..cubicTo(14, 6, 20.5, 7, 18.5, 13.5);
    canvas.drawPath(
      coil,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..color = p.primary,
    );
    canvas.drawPath(
      coil,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = p.highlight,
    );
    canvas.drawCircle(const Offset(12, 16.2), 2.5, Paint()..color = p.accent);
    canvas.drawCircle(const Offset(12, 16.2), 1.2, Paint()..color = p.highlight);
  }

  void _redRose(Canvas canvas, _Palette p) {
    // Stem + emerald leaves
    canvas.drawLine(
      const Offset(12, 11.5),
      const Offset(12, 21.2),
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF34D399),
    );
    canvas.drawOval(const Rect.fromLTWH(7.2, 15.2, 4.4, 2.4), Paint()..color = const Color(0xFF10B981));
    canvas.drawOval(const Rect.fromLTWH(12.4, 16.4, 4.4, 2.4), Paint()..color = const Color(0xFF34D399));
    // Layered ruby petals
    canvas.drawCircle(const Offset(12, 8.6), 5.4, Paint()..color = p.deep);
    canvas.drawCircle(const Offset(10.6, 8.2), 3.6, Paint()..color = p.primary);
    canvas.drawCircle(const Offset(13.4, 8.2), 3.6, Paint()..color = p.primary);
    canvas.drawCircle(const Offset(12, 7.6), 2.8, Paint()..color = p.accent);
    canvas.drawCircle(const Offset(11.3, 6.8), 1.1, Paint()..color = p.highlight);
  }

  void _heartCluster(Canvas canvas, _Palette p) {
    // Twin overlapping glowing hearts + sparkle dot
    final h1 = Path()
      ..moveTo(9.2, 18.4)
      ..cubicTo(4.0, 14.8, 3.0, 11.2, 5.2, 9.2)
      ..cubicTo(7.0, 7.6, 8.8, 8.8, 9.2, 10.2)
      ..cubicTo(9.6, 8.8, 11.4, 7.6, 13.2, 9.2)
      ..cubicTo(15.4, 11.2, 14.4, 14.8, 9.2, 18.4)
      ..close();
    canvas.drawPath(h1, Paint()..color = p.primary);
    final h2 = Path()
      ..moveTo(15.8, 15.6)
      ..cubicTo(11.8, 12.8, 11.2, 9.8, 13.0, 8.2)
      ..cubicTo(14.4, 7.0, 15.5, 8.0, 15.8, 9.0)
      ..cubicTo(16.1, 8.0, 17.2, 7.0, 18.6, 8.2)
      ..cubicTo(20.4, 9.8, 19.8, 12.8, 15.8, 15.6)
      ..close();
    canvas.drawPath(h2, Paint()..color = p.accent);
    canvas.drawCircle(const Offset(7.2, 10.6), 1.0, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(18.2, 5.2), 1.1, Paint()..color = p.highlight);
  }

  void _loveBalloon(Canvas canvas, _Palette p) {
    final str = Paint()
      ..strokeWidth = 1.0
      ..color = p.highlight.withValues(alpha: 0.8);
    canvas.drawLine(const Offset(8.2, 13.4), const Offset(12, 20.6), str);
    canvas.drawLine(const Offset(15.8, 13.4), const Offset(12, 20.6), str);
    canvas.drawLine(const Offset(12.0, 11.2), const Offset(12, 20.6), str);
    canvas.drawOval(Rect.fromCenter(center: const Offset(8.0, 10.0), width: 6.4, height: 8.0), Paint()..color = p.primary);
    canvas.drawOval(Rect.fromCenter(center: const Offset(16.0, 10.4), width: 6.4, height: 8.0), Paint()..color = const Color(0xFF72E8FF));
    canvas.drawOval(Rect.fromCenter(center: const Offset(12.0, 7.6), width: 7.2, height: 8.8), Paint()..color = p.accent);
    canvas.drawCircle(const Offset(10.6, 5.8), 1.0, Paint()..color = p.highlight);
  }

  void _dnkUniverse(Canvas canvas, _Palette p) {
    // Pearl-white Sound-Cruiser spacecraft + cyan/gold ringed DNK planet
    // Drawn on a 24Ãƒâ€”24 reference grid matching GiftIconPainter coordinate space.
    final Paint fill = Paint()..style = PaintingStyle.fill;
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    // 1. Deep cosmic background circle
    fill.color = const Color(0xFF070B1E);
    canvas.drawCircle(const Offset(12, 12), 10.8, fill);
    // 2. Outer glow ring (neon violet)
    stroke.color = p.deep.withValues(alpha: 0.55);
    stroke.strokeWidth = 1.4;
    canvas.drawCircle(const Offset(12, 12), 10.0, stroke);
    // 3. DNK planet (cyan glass sphere)
    final Rect planetRect = Rect.fromCenter(center: const Offset(12, 11.2), width: 9.6, height: 9.6);
    fill.shader = RadialGradient(
      center: const Alignment(-0.25, -0.35),
      radius: 0.9,
      colors: [p.accent.withValues(alpha: 0.9), p.deep.withValues(alpha: 0.85)],
    ).createShader(planetRect);
    canvas.drawOval(planetRect, fill);
    fill.shader = null;
    // 4. Saturn-style equalizer rings (gold)
    stroke.color = p.primary.withValues(alpha: 0.85);
    stroke.strokeWidth = 1.1;
    canvas.drawOval(Rect.fromCenter(center: const Offset(12, 11.2), width: 15.6, height: 4.4), stroke);
    stroke.strokeWidth = 0.65;
    stroke.color = p.primary.withValues(alpha: 0.5);
    canvas.drawOval(Rect.fromCenter(center: const Offset(12, 11.2), width: 18.0, height: 5.4), stroke);
    // 5. DNK text label (pearl white highlight)
    fill.color = p.highlight;
    canvas.drawCircle(const Offset(10.0, 11.2), 0.9, fill);
    canvas.drawCircle(const Offset(12.0, 11.2), 0.9, fill);
    canvas.drawCircle(const Offset(14.0, 11.2), 0.9, fill);
    // 6. Sound-Cruiser ship silhouette (pearl top-left)
    final Path ship = Path()
      ..moveTo(5.5, 7.0)
      ..lineTo(8.5, 5.0)
      ..lineTo(10.5, 6.5)
      ..lineTo(8.0, 8.5)
      ..close();
    fill.color = p.highlight.withValues(alpha: 0.92);
    canvas.drawPath(ship, fill);
    stroke.color = p.accent.withValues(alpha: 0.7);
    stroke.strokeWidth = 0.5;
    canvas.drawPath(ship, stroke);
    // 7. Thruster glow (cyan dot)
    fill.color = p.accent;
    canvas.drawCircle(const Offset(6.0, 8.2), 0.7, fill);
    // 8. Star sparkles (gold)
    fill.color = p.primary;
    for (final Offset pos in const [Offset(18.5, 5.0), Offset(20.0, 9.0), Offset(16.0, 4.0)]) {
      canvas.drawCircle(pos, 0.5, fill);
    }
  }

  void _ringBox(Canvas canvas, _Palette p) {    // Open velvet box + gleaming gold band + diamond top
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(4.4, 12.2, 15.2, 8.2), const Radius.circular(2.2)),
      Paint()..color = p.deep,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(4.4, 12.2, 15.2, 8.2), const Radius.circular(2.2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = p.accent,
    );
    canvas.drawCircle(
      const Offset(12, 11.2),
      3.8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..color = p.accent,
    );
    final gem = Path()
      ..moveTo(9.8, 6.2)
      ..lineTo(14.2, 6.2)
      ..lineTo(15.2, 8.0)
      ..lineTo(12.0, 10.2)
      ..lineTo(8.8, 8.0)
      ..close();
    canvas.drawPath(gem, Paint()..color = p.primary);
    canvas.drawCircle(const Offset(17.5, 5.2), 1.2, Paint()..color = p.highlight);
  }

  Path _starPath(Offset c, double outer, double inner) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final r = i.isEven ? outer : inner;
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant GiftIconPainter old) =>
      old.code != code || old.tint != tint || old.glow != glow;

  // ==========================================================================
  // v8.0.0 — shop icons for the four new alpha vector gifts.
  // Same 24x24 space and _Palette contract as every glyph above.
  // ==========================================================================

  /// Hoa Anh Đào Bay — three petals tumbling, plus a couple of loose ones.
  void _sakuraPetal(Canvas canvas, _Palette p) {
    void petal(Offset c, double s, double rot, Color col) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(rot);
      final path = Path()
        ..moveTo(0, -s)
        ..cubicTo(s * 0.95, -s * 0.5, s * 0.8, s * 0.5, s * 0.14, s)
        ..lineTo(0, s * 0.68)
        ..lineTo(-s * 0.14, s)
        ..cubicTo(-s * 0.8, s * 0.5, -s * 0.95, -s * 0.5, 0, -s)
        ..close();
      canvas.drawPath(path, Paint()..color = col);
      canvas.restore();
    }

    petal(const Offset(9.0, 8.4), 4.4, -0.5, p.deep);
    petal(const Offset(15.4, 8.0), 4.0, 0.62, p.accent);
    petal(const Offset(12.2, 14.2), 4.8, 0.06, p.primary);
    canvas.drawCircle(const Offset(12.2, 13.6), 1.0, Paint()..color = p.highlight);
    // Loose petals drifting away.
    petal(const Offset(5.2, 16.6), 1.9, 1.1, p.accent);
    petal(const Offset(18.8, 16.0), 1.7, -0.9, p.primary);
  }

  /// Cầu Vồng Sao — three concentric arcs with a sparkle.
  void _starRainbow(Canvas canvas, _Palette p) {
    const center = Offset(12, 19.4);
    final bands = <Color>[p.accent, p.primary, p.deep];
    for (var i = 0; i < bands.length; i++) {
      final r = 9.4 - i * 2.5;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        3.34,
        2.74,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..color = bands[i],
      );
    }
    // Sparkles at the arc's feet.
    canvas.drawCircle(const Offset(4.0, 18.2), 0.9, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(20.0, 18.2), 0.9, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(12.0, 5.4), 1.1, Paint()..color = p.highlight);
  }

  /// Pháo Đăng Trời — two paper lanterns rising, one small behind.
  void _skyLantern(Canvas canvas, _Palette p) {
    void lantern(Offset c, double s) {
      final body = Path()
        ..moveTo(c.dx - s * 0.62, c.dy - s * 0.8)
        ..cubicTo(c.dx - s * 1.02, c.dy - s * 0.1, c.dx - s * 0.9, c.dy + s * 0.62,
            c.dx - s * 0.36, c.dy + s * 0.9)
        ..lineTo(c.dx + s * 0.36, c.dy + s * 0.9)
        ..cubicTo(c.dx + s * 0.9, c.dy + s * 0.62, c.dx + s * 1.02, c.dy - s * 0.1,
            c.dx + s * 0.62, c.dy - s * 0.8)
        ..close();
      canvas.drawPath(body, Paint()..color = p.primary);
      // Gold caps.
      canvas.drawOval(Rect.fromCenter(center: Offset(c.dx, c.dy - s * 0.8), width: s * 0.8, height: s * 0.28),
          Paint()..color = p.accent);
      canvas.drawOval(Rect.fromCenter(center: Offset(c.dx, c.dy + s * 0.9), width: s * 0.8, height: s * 0.26),
          Paint()..color = p.accent);
      // Inner flame.
      canvas.drawCircle(Offset(c.dx, c.dy + s * 0.1), s * 0.34, Paint()..color = p.highlight);
      // Tassel.
      canvas.drawLine(
        Offset(c.dx, c.dy + s * 1.02),
        Offset(c.dx, c.dy + s * 1.34),
        Paint()
          ..strokeWidth = 0.9
          ..strokeCap = StrokeCap.round
          ..color = p.deep,
      );
    }

    lantern(const Offset(16.2, 7.6), 3.0);
    lantern(const Offset(8.6, 13.4), 4.0);
  }

  /// Đèn Lồng Đêm Trăng — a moon ringed by small hanging lanterns.
  void _moonLantern(Canvas canvas, _Palette p) {
    canvas.drawCircle(const Offset(12, 10.6), 4.0, Paint()..color = p.primary);
    canvas.drawCircle(const Offset(12, 10.6), 2.6, Paint()..color = p.highlight);
    // Lanterns on a ring around the moon.
    const ring = <Offset>[
      Offset(12, 3.4),
      Offset(17.6, 6.6),
      Offset(17.6, 14.6),
      Offset(12, 17.8),
      Offset(6.4, 14.6),
      Offset(6.4, 6.6),
    ];
    for (final o in ring) {
      canvas.drawCircle(o, 1.5, Paint()..color = p.deep);
      canvas.drawCircle(o, 0.7, Paint()..color = p.accent);
    }
  }

  // ==========================================================================
  // v7.0.0 - shop icons for the three alpha vector gifts.
  // Same 24x24 coordinate space and the same _Palette contract as every glyph
  // above, so they scale crisply and never need an image asset.
  // ==========================================================================

  /// Dang Hoa - a bouquet: three layered blooms over a fan of stems with a
  void _flowerBouquet(Canvas canvas, _Palette p) {
    // Wrapping paper cone.
    final wrap = Path()
      ..moveTo(7.4, 13.2)
      ..lineTo(16.6, 13.2)
      ..lineTo(14.0, 21.4)
      ..lineTo(10.0, 21.4)
      ..close();
    canvas.drawPath(wrap, Paint()..color = p.deep);
    canvas.drawPath(
      wrap,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = p.accent,
    );
    // Stems fanning out of the wrap.
    final stem = Paint()
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF3E7D4A);
    canvas.drawLine(const Offset(11.2, 14.4), const Offset(8.2, 6.6), stem);
    canvas.drawLine(const Offset(12.0, 14.4), const Offset(12.0, 4.8), stem);
    canvas.drawLine(const Offset(12.8, 14.4), const Offset(15.8, 6.6), stem);
    // Three blooms, back to front.
    _bloomHead(canvas, const Offset(8.0, 6.0), 2.6, p, 0.55);
    _bloomHead(canvas, const Offset(16.0, 6.0), 2.6, p, 0.75);
    _bloomHead(canvas, const Offset(12.0, 4.2), 3.1, p, 1.0);
    // Ribbon bow at the wrap mouth.
    canvas.drawCircle(const Offset(12, 13.4), 1.5, Paint()..color = p.accent);
    canvas.drawCircle(const Offset(12, 13.4), 0.6, Paint()..color = p.highlight);
    // Two small sparkles.
    canvas.drawCircle(const Offset(5.6, 9.6), 0.7, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(18.6, 10.6), 0.6, Paint()..color = p.highlight);
  }

  /// One flower head: concentric petal rings, dimmed by `strength` so the back
  /// blooms sit behind the front one.
  void _bloomHead(Canvas canvas, Offset c, double r, _Palette p, double strength) {
    final deep = Color.lerp(p.deep, p.accent, 0.35 * strength)!;
    final petal = Color.lerp(p.primary, Colors.white, 0.15 * strength)!;
    canvas.drawCircle(c, r, Paint()..color = deep);
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      canvas.drawCircle(
        Offset(c.dx + math.cos(a) * r * 0.48, c.dy + math.sin(a) * r * 0.48),
        r * 0.44,
        Paint()..color = petal,
      );
    }
    canvas.drawCircle(c, r * 0.32, Paint()..color = p.highlight);
  }

  /// Soi TrÃ„Æ’ng Ã¢â‚¬â€ the moon over water, with a lantern-lit shore and a ripple.
  void _moonGaze(Canvas canvas, _Palette p) {
    // Water band.
    final water = Path()
      ..moveTo(3.0, 16.4)
      ..quadraticBezierTo(12.0, 14.4, 21.0, 16.4)
      ..lineTo(21.0, 21.0)
      ..lineTo(3.0, 21.0)
      ..close();
    canvas.drawPath(water, Paint()..color = p.deep.withValues(alpha: 0.85));
    // Full moon with a soft halo.
    canvas.drawCircle(const Offset(13.4, 7.8), 5.6, Paint()..color = p.primary.withValues(alpha: 0.22));
    canvas.drawCircle(const Offset(13.4, 7.8), 4.2, Paint()..color = p.primary);
    canvas.drawCircle(const Offset(13.4, 7.8), 3.0, Paint()..color = p.highlight);
    // Craters, low contrast so the disc still reads at small sizes.
    final crater = Paint()..color = p.accent.withValues(alpha: 0.35);
    canvas.drawCircle(const Offset(12.2, 6.4), 0.8, crater);
    canvas.drawCircle(const Offset(14.4, 8.6), 0.6, crater);
    // Mirrored moon: a bright column on the water.
    canvas.drawOval(const Rect.fromLTWH(11.6, 17.0, 3.6, 1.1), Paint()..color = p.highlight.withValues(alpha: 0.9));
    canvas.drawOval(const Rect.fromLTWH(12.4, 18.6, 2.0, 0.8), Paint()..color = p.highlight.withValues(alpha: 0.6));
    // Shore lantern on the left.
    canvas.drawRect(const Rect.fromLTWH(4.4, 12.0, 3.0, 3.6), Paint()..color = p.accent);
    canvas.drawRect(const Rect.fromLTWH(4.4, 12.0, 3.0, 3.6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = p.outline);
    canvas.drawLine(const Offset(5.9, 10.8), const Offset(5.9, 12.0),
        Paint()
          ..strokeWidth = 0.7
          ..color = p.outline);
    // A couple of drifting stars.
    canvas.drawCircle(const Offset(19.4, 4.6), 0.6, Paint()..color = p.highlight);
    canvas.drawCircle(const Offset(6.6, 4.2), 0.45, Paint()..color = p.highlight);
  }

  /// VÃ…Â© KhÃƒÂºc CÃ¡Â»â€¢ Trang Ã¢â‚¬â€ a court dancer mid-turn: fan, raised sleeve, red skirt.
  void _courtDance(Canvas canvas, _Palette p) {
    // Skirt: a wide red cone with a gold hem.
    final skirt = Path()
      ..moveTo(12.0, 11.0)
      ..cubicTo(9.2, 13.6, 7.6, 17.4, 7.2, 20.6)
      ..quadraticBezierTo(12.0, 22.0, 16.8, 20.6)
      ..cubicTo(16.4, 17.4, 14.8, 13.6, 12.0, 11.0)
      ..close();
    canvas.drawPath(skirt, Paint()..color = p.deep);
    canvas.drawPath(
      skirt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = p.accent,
    );
    // Bodice.
    canvas.drawRect(const Rect.fromLTWH(10.6, 7.6, 2.8, 4.0), Paint()..color = p.accent);
    // Head + hair.
    canvas.drawCircle(const Offset(12.0, 5.6), 2.1, Paint()..color = p.primary);
    final hair = Path()
      ..moveTo(9.9, 5.4)
      ..quadraticBezierTo(11.2, 2.4, 14.1, 5.4)
      ..quadraticBezierTo(15.2, 10.0, 14.0, 12.6)
      ..lineTo(13.0, 8.2)
      ..close();
    canvas.drawPath(hair, Paint()..color = p.outline);
    // Raised arm + long silk sleeve sweeping left.
    final sleeve = Path()
      ..moveTo(10.2, 9.0)
      ..cubicTo(7.4, 7.4, 4.6, 7.0, 3.0, 9.2)
      ..cubicTo(5.4, 9.8, 7.6, 10.4, 9.6, 11.0)
      ..close();
    canvas.drawPath(sleeve, Paint()..color = p.highlight);
    // Open fan on the right.
    final fan = Path()
      ..moveTo(14.6, 8.8)
      ..arcTo(const Rect.fromLTWH(13.0, 4.0, 8.4, 8.4), -0.5, 1.5, false)
      ..close();
    canvas.drawPath(fan, Paint()..color = p.accent);
    canvas.drawPath(
      fan,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = p.outline,
    );
    // Fan ribs.
    for (var i = 0; i < 3; i++) {
      final a = -0.35 + i * 0.34;
      canvas.drawLine(
        const Offset(14.6, 8.8),
        Offset(14.6 + math.cos(a) * 4.4, 8.8 + math.sin(a) * 4.4),
        Paint()
          ..strokeWidth = 0.5
          ..color = p.outline.withValues(alpha: 0.6),
      );
    }
    // Hair ornament glint.
    canvas.drawCircle(const Offset(14.2, 4.4), 0.7, Paint()..color = p.highlight);
  }
}


// ---------------------------------------------------------------------------- palette
class _Palette {
  const _Palette({
    required this.primary,
    required this.deep,
    required this.accent,
    required this.highlight,
    required this.outline,
  });

  final Color primary;
  final Color deep;
  final Color accent;
  final Color highlight;
  final Color outline;

  static const _ink = Color(0xFF17101F);

  static _Palette of(GiftGlyph glyph, Color? tint) {
    switch (glyph) {
      case GiftGlyph.flower:
      case GiftGlyph.lotus:
        return _Palette(
          primary: tint ?? DnkColors.lotus,
          deep: const Color(0xFFB8617F),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFFFDCE8),
          outline: _ink,
        );
      case GiftGlyph.heart:
        return _Palette(
          primary: tint ?? DnkColors.heart,
          deep: const Color(0xFFB02A50),
          accent: const Color(0xFFFF9CB8),
          highlight: const Color(0xFFFFE2EA),
          outline: _ink,
        );
      case GiftGlyph.star:
      case GiftGlyph.crown:
      case GiftGlyph.lantern:
        return _Palette(
          primary: tint ?? DnkColors.goldBright,
          deep: DnkColors.goldDeep,
          accent: DnkColors.gold,
          highlight: const Color(0xFFFFF6DE),
          outline: _ink,
        );
      case GiftGlyph.moon:
      case GiftGlyph.changE:
        return _Palette(
          primary: tint ?? DnkColors.moon,
          deep: const Color(0xFF7E9CBE),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFF8FCFF),
          outline: _ink,
        );
      case GiftGlyph.phoenix:
        return _Palette(
          primary: tint ?? const Color(0xFFFFB15C),
          deep: const Color(0xFFB4482A),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFFFF0C2),
          outline: _ink,
        );
      case GiftGlyph.mic:
        return _Palette(
          primary: tint ?? DnkColors.goldBright,
          deep: DnkColors.goldDeep,
          accent: DnkColors.moon,
          highlight: const Color(0xFFFFF6DE),
          outline: _ink,
        );
      case GiftGlyph.diamond:
        return _Palette(
          primary: tint ?? const Color(0xFFB6E4FF),
          deep: const Color(0xFF5D93B8),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFEFF9FF),
          outline: _ink,
        );
      case GiftGlyph.zither:
        return _Palette(
          primary: tint ?? const Color(0xFFC98B52),
          deep: const Color(0xFF7C4E2A),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFFFEBC7),
          outline: _ink,
        );
      case GiftGlyph.meadow:
        return _Palette(
          primary: tint ?? const Color(0xFF5CCB6F),
          deep: const Color(0xFF1F5D40),
          accent: const Color(0xFFFFD86B),
          highlight: const Color(0xFFFFFCE2),
          outline: _ink,
        );
      case GiftGlyph.rain:
        return _Palette(
          primary: tint ?? const Color(0xFF7AD6FF),
          deep: const Color(0xFF3E68C8),
          accent: const Color(0xFFA8F0FF),
          highlight: const Color(0xFFEFFBFF),
          outline: _ink,
        );
      case GiftGlyph.couple:
        return _Palette(
          primary: tint ?? const Color(0xFFFF6EB8),
          deep: const Color(0xFF28153E),
          accent: const Color(0xFFFFD670),
          highlight: const Color(0xFFFFEBF6),
          outline: _ink,
        );
      case GiftGlyph.fireworks:
        return _Palette(
          primary: tint ?? const Color(0xFFFFD452),
          deep: const Color(0xFFD8436E),
          accent: const Color(0xFFFF6DB2),
          highlight: const Color(0xFFFFF8DC),
          outline: _ink,
        );
      case GiftGlyph.confession:
        return _Palette(
          primary: tint ?? const Color(0xFFBDF2FF),
          deep: const Color(0xFFFF3A8C),
          accent: const Color(0xFFFFC864),
          highlight: const Color(0xFFFFFFFF),
          outline: _ink,
        );
      case GiftGlyph.cosmos:
        return _Palette(
          primary: tint ?? const Color(0xFF7568FF),
          deep: const Color(0xFF251256),
          accent: const Color(0xFF7CEBFF),
          highlight: const Color(0xFFFFBCEF),
          outline: _ink,
        );
      case GiftGlyph.memory:
        return _Palette(
          primary: tint ?? const Color(0xFFFF6B4A),
          deep: const Color(0xFF6E2C4E),
          accent: const Color(0xFFFFCA64),
          highlight: const Color(0xFFFFF8EC),
          outline: _ink,
        );
      case GiftGlyph.loveStory:
        return _Palette(
          primary: tint ?? const Color(0xFFFF7EB8),
          deep: const Color(0xFF3A1A52),
          accent: const Color(0xFFFFD37A),
          highlight: const Color(0xFFFFF5FA),
          outline: _ink,
        );
      case GiftGlyph.fairyCastle:
        return _Palette(
          primary: tint ?? const Color(0xFFC084FC),
          deep: const Color(0xFF4C2A85),
          accent: const Color(0xFF7CEBFF),
          highlight: const Color(0xFFFFF7FF),
          outline: _ink,
        );
      case GiftGlyph.supercar:
        return _Palette(
          primary: tint ?? const Color(0xFF6B38E8),
          deep: const Color(0xFF140B29),
          accent: const Color(0xFF4CF0FF),
          highlight: const Color(0xFFFFDF78),
          outline: _ink,
        );
      case GiftGlyph.yacht:
        return _Palette(
          primary: tint ?? const Color(0xFF3AD8FF),
          deep: const Color(0xFF0E3E78),
          accent: const Color(0xFFFFCE5C),
          highlight: const Color(0xFFFFFFFF),
          outline: _ink,
        );
      case GiftGlyph.lightDragon:
        return _Palette(
          primary: tint ?? const Color(0xFFFFC947),
          deep: const Color(0xFFB45309),
          accent: const Color(0xFF5CF6FF),
          highlight: const Color(0xFFFFFBE0),
          outline: _ink,
        );
      case GiftGlyph.dnkUniverse:
        return _Palette(
          primary: tint ?? const Color(0xFFF5C451), // liquid gold
          deep: const Color(0xFF8A2BE2),             // neon violet
          accent: const Color(0xFF00F0FF),            // electric cyan
          highlight: const Color(0xFFF8F4FF),         // pearl white
          outline: _ink,
        );
      case GiftGlyph.redRose:
        return _Palette(
          primary: tint ?? const Color(0xFFFF3870),
          deep: const Color(0xFFB31445),
          accent: const Color(0xFFFF88B2),
          highlight: const Color(0xFFFFF0F5),
          outline: _ink,
        );
      case GiftGlyph.heartCluster:
        return _Palette(
          primary: tint ?? const Color(0xFFFF4D94),
          deep: const Color(0xFFC2185B),
          accent: const Color(0xFFFF9BD2),
          highlight: const Color(0xFFFFF5FA),
          outline: _ink,
        );
      case GiftGlyph.loveBalloon:
        return _Palette(
          primary: tint ?? const Color(0xFFFF72B6),
          deep: const Color(0xFF8E24AA),
          accent: const Color(0xFFFFD670),
          highlight: const Color(0xFFFFFFFF),
          outline: _ink,
        );
      case GiftGlyph.ringBox:
        return _Palette(
          primary: tint ?? const Color(0xFFBFF5FF),
          deep: const Color(0xFF5E1742),
          accent: const Color(0xFFFFD466),
          highlight: const Color(0xFFFFFFFF),
          outline: _ink,
        );
      case GiftGlyph.giftBox:
        return _Palette(
          primary: tint ?? DnkColors.lotus,
          deep: const Color(0xFF8E4A68),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFFFE2EA),
          outline: _ink,
        );
      // ---- v7.0.0 alpha vector gifts ----
      case GiftGlyph.flowerBouquet:
        return _Palette(
          primary: tint ?? const Color(0xFFFFE9EE),
          deep: const Color(0xFFF08CB0),
          accent: const Color(0xFFE8C87A),
          highlight: const Color(0xFFFFFBF2),
          outline: _ink,
        );
      case GiftGlyph.moonGaze:
        return _Palette(
          primary: tint ?? const Color(0xFFEDF0DA),
          deep: const Color(0xFF16284A),
          accent: const Color(0xFFC81D4E),
          highlight: const Color(0xFFFBFDF2),
          outline: _ink,
        );
      case GiftGlyph.courtDance:
        return _Palette(
          primary: tint ?? const Color(0xFFF6D8C0),
          deep: const Color(0xFFC81D4E),
          accent: DnkColors.goldBright,
          highlight: const Color(0xFFE8C87A),
          outline: _ink,
        );
      // ---- v8.0.0 alpha vector gifts ----
      case GiftGlyph.sakuraPetal:
        return _Palette(
          primary: tint ?? const Color(0xFFFFE4EE),
          deep: const Color(0xFFE879A6),
          accent: const Color(0xFFFFC2D6),
          highlight: const Color(0xFFFFF6FA),
          outline: _ink,
        );
      case GiftGlyph.starRainbow:
        return _Palette(
          primary: tint ?? const Color(0xFFB48CFF),
          deep: const Color(0xFF4A5FD0),
          accent: const Color(0xFF5BE0E8),
          highlight: const Color(0xFFFBFCE0),
          outline: _ink,
        );
      case GiftGlyph.skyLantern:
        return _Palette(
          primary: tint ?? const Color(0xFFFFCE84),
          deep: const Color(0xFFDC6428),
          accent: const Color(0xFFEAB664),
          highlight: const Color(0xFFFFF0C8),
          outline: _ink,
        );
      case GiftGlyph.moonLantern:
        return _Palette(
          primary: tint ?? const Color(0xFFFBF6DC),
          deep: const Color(0xFFD63642),
          accent: const Color(0xFFF2CE7A),
          highlight: const Color(0xFFFFFFF2),
          outline: _ink,
        );
    }
  }
}
