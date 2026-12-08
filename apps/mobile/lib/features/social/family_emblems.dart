import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Frame silhouettes giving the 30 Family Emblems strong visual variety.
enum FamilyFrameShape { shield, medallion, diamond, hex, lotusSeal, crest }

/// Metadata for one of the 30 official Gia tộc (Family / Clan) heraldic emblems.
class FamilyEmblemSpec {
  const FamilyEmblemSpec({
    required this.id,
    required this.name,
    required this.primary,
    required this.secondary,
    required this.highlight,
    required this.shape,
    required this.motifIndex,
  });

  final String id;
  final String name;
  final Color primary;
  final Color secondary;
  final Color highlight;
  final FamilyFrameShape shape;
  final int motifIndex;
}

/// Complete catalog of 30 luxury custom vector emblems (1:1 synced with backend `FAMILY_EMBLEM_IDS`).
class FamilyEmblems {
  const FamilyEmblems._();

  static const List<FamilyEmblemSpec> all = <FamilyEmblemSpec>[
    FamilyEmblemSpec(
      id: 'phoenix_gold',
      name: 'Phượng Hoàng Kim',
      primary: Color(0xFFFFB830),
      secondary: Color(0xFFB83214),
      highlight: Color(0xFFFFF4C4),
      shape: FamilyFrameShape.crest,
      motifIndex: 0,
    ),
    FamilyEmblemSpec(
      id: 'dragon_imperial',
      name: 'Hắc Long Đế Vương',
      primary: Color(0xFFE8B43C),
      secondary: Color(0xFF1F1630),
      highlight: Color(0xFFFFEEAA),
      shape: FamilyFrameShape.shield,
      motifIndex: 1,
    ),
    FamilyEmblemSpec(
      id: 'white_tiger',
      name: 'Bạch Hổ Thần Uy',
      primary: Color(0xFFB8E8FF),
      secondary: Color(0xFF1C3554),
      highlight: Color(0xFFFFFFFF),
      shape: FamilyFrameShape.hex,
      motifIndex: 2,
    ),
    FamilyEmblemSpec(
      id: 'qilin_jade',
      name: 'Kỳ Lân Ngọc Bích',
      primary: Color(0xFF3CE0A8),
      secondary: Color(0xFF0E4B3E),
      highlight: Color(0xFFC8FFF0),
      shape: FamilyFrameShape.lotusSeal,
      motifIndex: 3,
    ),
    FamilyEmblemSpec(
      id: 'golden_lion',
      name: 'Sư Tử Hoàng Gia',
      primary: Color(0xFFFFCA3A),
      secondary: Color(0xFF7A280A),
      highlight: Color(0xFFFFF6CC),
      shape: FamilyFrameShape.shield,
      motifIndex: 4,
    ),
    FamilyEmblemSpec(
      id: 'royal_crown',
      name: 'Vương Miện Chí Tôn',
      primary: Color(0xFFFFD44C),
      secondary: Color(0xFF7D1138),
      highlight: Color(0xFFFFF8D6),
      shape: FamilyFrameShape.crest,
      motifIndex: 5,
    ),
    FamilyEmblemSpec(
      id: 'moon_palace',
      name: 'Nguyệt Cung Tiên',
      primary: Color(0xFFD8E4FF),
      secondary: Color(0xFF28205A),
      highlight: Color(0xFFFFF3C6),
      shape: FamilyFrameShape.medallion,
      motifIndex: 6,
    ),
    FamilyEmblemSpec(
      id: 'solar_flame',
      name: 'Thái Dương Hỏa',
      primary: Color(0xFFFF7A29),
      secondary: Color(0xFF6B1410),
      highlight: Color(0xFFFFEC9E),
      shape: FamilyFrameShape.medallion,
      motifIndex: 7,
    ),
    FamilyEmblemSpec(
      id: 'holy_sword',
      name: 'Thánh Kiếm Bất Bại',
      primary: Color(0xFF7CE8FF),
      secondary: Color(0xFF1E294C),
      highlight: Color(0xFFFFF2B8),
      shape: FamilyFrameShape.shield,
      motifIndex: 8,
    ),
    FamilyEmblemSpec(
      id: 'aegis_shield',
      name: 'Khiên Bất Diệt',
      primary: Color(0xFFF0B848),
      secondary: Color(0xFF2B223D),
      highlight: Color(0xFFFFF4CC),
      shape: FamilyFrameShape.shield,
      motifIndex: 9,
    ),
    FamilyEmblemSpec(
      id: 'golden_lotus',
      name: 'Liên Hoa Hoàng Kim',
      primary: Color(0xFFFF88B8),
      secondary: Color(0xFF5A1638),
      highlight: Color(0xFFFFE598),
      shape: FamilyFrameShape.lotusSeal,
      motifIndex: 10,
    ),
    FamilyEmblemSpec(
      id: 'angel_wings',
      name: 'Cánh Thiên Thần',
      primary: Color(0xFFFFE4A8),
      secondary: Color(0xFF34245C),
      highlight: Color(0xFFFFFFFF),
      shape: FamilyFrameShape.crest,
      motifIndex: 11,
    ),
    FamilyEmblemSpec(
      id: 'silver_wolf',
      name: 'Lang Vương Bạc',
      primary: Color(0xFF9FB8DC),
      secondary: Color(0xFF1A2238),
      highlight: Color(0xFFEAF4FF),
      shape: FamilyFrameShape.hex,
      motifIndex: 12,
    ),
    FamilyEmblemSpec(
      id: 'sky_eagle',
      name: 'Đại Bàng Thiên Không',
      primary: Color(0xFFE6A440),
      secondary: Color(0xFF2C1E14),
      highlight: Color(0xFFFFF0B8),
      shape: FamilyFrameShape.shield,
      motifIndex: 13,
    ),
    FamilyEmblemSpec(
      id: 'fairy_butterfly',
      name: 'Hồ Điệp Bụi Tiên',
      primary: Color(0xFFD884FF),
      secondary: Color(0xFF42165E),
      highlight: Color(0xFFFFCFE8),
      shape: FamilyFrameShape.medallion,
      motifIndex: 14,
    ),
    FamilyEmblemSpec(
      id: 'star_diamond',
      name: 'Kim Cương Bắc Đẩu',
      primary: Color(0xFF6AEBFF),
      secondary: Color(0xFF143456),
      highlight: Color(0xFFFFFFFF),
      shape: FamilyFrameShape.diamond,
      motifIndex: 15,
    ),
    FamilyEmblemSpec(
      id: 'north_star',
      name: 'Tinh Tú Phương Bắc',
      primary: Color(0xFFFFE27A),
      secondary: Color(0xFF1E1A48),
      highlight: Color(0xFFFFFFFF),
      shape: FamilyFrameShape.diamond,
      motifIndex: 16,
    ),
    FamilyEmblemSpec(
      id: 'ocean_wave',
      name: 'Hải Thần Ba Đào',
      primary: Color(0xFF38C4FF),
      secondary: Color(0xFF0E2C54),
      highlight: Color(0xFFCFF5FF),
      shape: FamilyFrameShape.medallion,
      motifIndex: 17,
    ),
    FamilyEmblemSpec(
      id: 'cloud_dragon',
      name: 'Vân Long Phi Thiên',
      primary: Color(0xFFFFC852),
      secondary: Color(0xFF281C46),
      highlight: Color(0xFFFFF5CE),
      shape: FamilyFrameShape.lotusSeal,
      motifIndex: 18,
    ),
    FamilyEmblemSpec(
      id: 'vermilion_bird',
      name: 'Chu Tước Lửa Hồng',
      primary: Color(0xFFFF4D6D),
      secondary: Color(0xFF520C1E),
      highlight: Color(0xFFFFD87A),
      shape: FamilyFrameShape.crest,
      motifIndex: 19,
    ),
    FamilyEmblemSpec(
      id: 'black_tortoise',
      name: 'Huyền Vũ Trấn Hải',
      primary: Color(0xFF42D6A4),
      secondary: Color(0xFF142C2C),
      highlight: Color(0xFFC2FFE8),
      shape: FamilyFrameShape.hex,
      motifIndex: 20,
    ),
    FamilyEmblemSpec(
      id: 'ice_phoenix',
      name: 'Băng Phượng Tuyết',
      primary: Color(0xFF8CEBFF),
      secondary: Color(0xFF16324E),
      highlight: Color(0xFFFFFFFF),
      shape: FamilyFrameShape.diamond,
      motifIndex: 21,
    ),
    FamilyEmblemSpec(
      id: 'thunder_lord',
      name: 'Lôi Thần Thiên Giáng',
      primary: Color(0xFFA878FF),
      secondary: Color(0xFF23134A),
      highlight: Color(0xFFFFEB7A),
      shape: FamilyFrameShape.hex,
      motifIndex: 22,
    ),
    FamilyEmblemSpec(
      id: 'sakura_bloom',
      name: 'Anh Đào Tiên Các',
      primary: Color(0xFFFF98C0),
      secondary: Color(0xFF541838),
      highlight: Color(0xFFFFEAF2),
      shape: FamilyFrameShape.lotusSeal,
      motifIndex: 23,
    ),
    FamilyEmblemSpec(
      id: 'nine_tails',
      name: 'Cửu Vĩ Hồ Ly',
      primary: Color(0xFFFF68A8),
      secondary: Color(0xFF48123C),
      highlight: Color(0xFFFFE594),
      shape: FamilyFrameShape.crest,
      motifIndex: 24,
    ),
    FamilyEmblemSpec(
      id: 'crescent_blade',
      name: 'Trăng Khuyết Kiếm',
      primary: Color(0xFF5AE6C4),
      secondary: Color(0xFF12363A),
      highlight: Color(0xFFE8FFF8),
      shape: FamilyFrameShape.diamond,
      motifIndex: 25,
    ),
    FamilyEmblemSpec(
      id: 'jade_pendant',
      name: 'Ngọc Bội Hoàng Tộc',
      primary: Color(0xFF52E08E),
      secondary: Color(0xFF0E4026),
      highlight: Color(0xFFFFE89C),
      shape: FamilyFrameShape.lotusSeal,
      motifIndex: 26,
    ),
    FamilyEmblemSpec(
      id: 'peacock_plume',
      name: 'Khổng Tước Minh Châu',
      primary: Color(0xFF2CE2D8),
      secondary: Color(0xFF1A2858),
      highlight: Color(0xFFFFE078),
      shape: FamilyFrameShape.medallion,
      motifIndex: 27,
    ),
    FamilyEmblemSpec(
      id: 'immortal_bird',
      name: 'Bất Tử Điểu',
      primary: Color(0xFFFF6E42),
      secondary: Color(0xFF5E1420),
      highlight: Color(0xFFFFEC9E),
      shape: FamilyFrameShape.shield,
      motifIndex: 28,
    ),
    FamilyEmblemSpec(
      id: 'music_lyre',
      name: 'Thiên Âm Radio',
      primary: Color(0xFFFFCE52),
      secondary: Color(0xFF2B1848),
      highlight: Color(0xFFFFF5D2),
      shape: FamilyFrameShape.medallion,
      motifIndex: 29,
    ),
  ];

  static FamilyEmblemSpec byId(String? id) {
    final clean = (id ?? '').trim();
    for (final spec in all) {
      if (spec.id == clean) return spec;
    }
    return all.first;
  }
}

/// Renders any of the 30 custom vector Gia tộc emblems with metallic bevel
/// framing, subtle radial glow, and handcrafted geometric heraldic artwork.
class FamilyEmblemBadge extends StatelessWidget {
  const FamilyEmblemBadge({
    super.key,
    required this.emblemId,
    this.size = 48,
    this.showGlow = true,
  });

  final String? emblemId;
  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final spec = FamilyEmblems.byId(emblemId);
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _FamilyEmblemPainter(spec: spec, showGlow: showGlow),
        ),
      ),
    );
  }
}

class _FamilyEmblemPainter extends CustomPainter {
  const _FamilyEmblemPainter({required this.spec, required this.showGlow});

  final FamilyEmblemSpec spec;
  final bool showGlow;

  Path _framePath(Offset c, double r) {
    final p = Path();
    switch (spec.shape) {
      case FamilyFrameShape.shield:
        p
          ..moveTo(c.dx, c.dy - r)
          ..quadraticBezierTo(c.dx + r * 0.55, c.dy - r * 0.88, c.dx + r * 0.88, c.dy - r * 0.62)
          ..lineTo(c.dx + r * 0.82, c.dy + r * 0.12)
          ..quadraticBezierTo(c.dx + r * 0.62, c.dy + r * 0.72, c.dx, c.dy + r)
          ..quadraticBezierTo(c.dx - r * 0.62, c.dy + r * 0.72, c.dx - r * 0.82, c.dy + r * 0.12)
          ..lineTo(c.dx - r * 0.88, c.dy - r * 0.62)
          ..quadraticBezierTo(c.dx - r * 0.55, c.dy - r * 0.88, c.dx, c.dy - r)
          ..close();
        return p;
      case FamilyFrameShape.medallion:
        p.addOval(Rect.fromCircle(center: c, radius: r * 0.94));
        return p;
      case FamilyFrameShape.diamond:
        p
          ..moveTo(c.dx, c.dy - r)
          ..lineTo(c.dx + r * 0.86, c.dy)
          ..lineTo(c.dx, c.dy + r)
          ..lineTo(c.dx - r * 0.86, c.dy)
          ..close();
        return p;
      case FamilyFrameShape.hex:
        for (var i = 0; i < 6; i++) {
          final a = -math.pi / 2 + i * math.pi / 3;
          final pt = Offset(c.dx + math.cos(a) * r * 0.95, c.dy + math.sin(a) * r * 0.95);
          if (i == 0) {
            p.moveTo(pt.dx, pt.dy);
          } else {
            p.lineTo(pt.dx, pt.dy);
          }
        }
        p.close();
        return p;
      case FamilyFrameShape.lotusSeal:
        const lobes = 8;
        for (var i = 0; i < lobes; i++) {
          final a1 = i * (2 * math.pi / lobes);
          final mid = a1 + math.pi / lobes;
          final a2 = (i + 1) * (2 * math.pi / lobes);
          final p1 = Offset(c.dx + math.cos(a1) * r * 0.84, c.dy + math.sin(a1) * r * 0.84);
          final ctrl = Offset(c.dx + math.cos(mid) * r * 1.04, c.dy + math.sin(mid) * r * 1.04);
          final p2 = Offset(c.dx + math.cos(a2) * r * 0.84, c.dy + math.sin(a2) * r * 0.84);
          if (i == 0) p.moveTo(p1.dx, p1.dy);
          p.quadraticBezierTo(ctrl.dx, ctrl.dy, p2.dx, p2.dy);
        }
        p.close();
        return p;
      case FamilyFrameShape.crest:
        p
          ..moveTo(c.dx, c.dy - r * 1.0)
          ..lineTo(c.dx + r * 0.34, c.dy - r * 0.72)
          ..lineTo(c.dx + r * 0.88, c.dy - r * 0.76)
          ..lineTo(c.dx + r * 0.84, c.dy + r * 0.16)
          ..quadraticBezierTo(c.dx + r * 0.56, c.dy + r * 0.78, c.dx, c.dy + r * 0.98)
          ..quadraticBezierTo(c.dx - r * 0.56, c.dy + r * 0.78, c.dx - r * 0.84, c.dy + r * 0.16)
          ..lineTo(c.dx - r * 0.88, c.dy - r * 0.76)
          ..lineTo(c.dx - r * 0.34, c.dy - r * 0.72)
          ..close();
        return p;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.45;
    final bounds = Rect.fromCircle(center: c, radius: r);

    if (showGlow) {
      canvas.drawCircle(
        c,
        r * 1.15,
        Paint()
          ..shader = RadialGradient(
            colors: [
              spec.primary.withValues(alpha: 0.34),
              spec.primary.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r * 1.15)),
      );
    }

    final frame = _framePath(c, r);
    // Rich dark enameled heraldic core
    canvas.drawPath(
      frame,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.35),
          radius: 1.15,
          colors: [
            Color.lerp(spec.secondary, spec.primary, 0.25)!,
            spec.secondary,
            Color.lerp(spec.secondary, Colors.black, 0.42)!,
          ],
        ).createShader(bounds),
    );

    // Subtle inner filigree ring
    final innerFrame = _framePath(c, r * 0.82);
    canvas.drawPath(
      innerFrame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (size.shortestSide * 0.018).clamp(0.7, 1.4)
        ..color = spec.highlight.withValues(alpha: 0.35),
    );

    // Metallic bevel outer border
    canvas.drawPath(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (size.shortestSide * 0.055).clamp(1.6, 3.4)
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [spec.highlight, spec.primary, spec.highlight, spec.primary],
        ).createShader(bounds),
    );

    // Paint the bespoke heraldic center motif for this emblem (0..29)
    final fgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [spec.highlight, spec.primary],
      ).createShader(Rect.fromCircle(center: c, radius: r * 0.62));
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.shortestSide * 0.042).clamp(1.2, 2.8)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = fgPaint.shader;

    _drawMotif(canvas, c, r * 0.56, fgPaint, strokePaint);
  }

  void _drawStar(Canvas canvas, Offset c, double outerR, double innerR, int points, Paint p) {
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final rad = i.isEven ? outerR : innerR;
      final a = -math.pi / 2 + i * math.pi / points;
      final pt = Offset(c.dx + math.cos(a) * rad, c.dy + math.sin(a) * rad);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, p);
  }

  void _drawWings(Canvas canvas, Offset c, double s, Paint fill, {bool curved = true}) {
    for (final dir in const [-1.0, 1.0]) {
      final wing = Path()
        ..moveTo(c.dx + dir * s * 0.14, c.dy + s * 0.12)
        ..quadraticBezierTo(
          c.dx + dir * s * (curved ? 0.85 : 0.95),
          c.dy - s * 0.88,
          c.dx + dir * s * 1.05,
          c.dy - s * 0.36,
        )
        ..quadraticBezierTo(
          c.dx + dir * s * 0.88,
          c.dy + s * 0.18,
          c.dx + dir * s * 0.42,
          c.dy + s * 0.56,
        )
        ..quadraticBezierTo(
          c.dx + dir * s * 0.25,
          c.dy + s * 0.35,
          c.dx + dir * s * 0.14,
          c.dy + s * 0.12,
        )
        ..close();
      canvas.drawPath(wing, fill);
    }
  }

  void _drawMotif(Canvas canvas, Offset c, double s, Paint fill, Paint stroke) {
    final hiDot = Paint()..color = spec.highlight;
    switch (spec.motifIndex) {
      case 0: // Phoenix Gold: spreading flame wings + rising crest
        _drawWings(canvas, c, s, fill);
        final body = Path()
          ..moveTo(c.dx, c.dy - s * 0.96)
          ..lineTo(c.dx + s * 0.22, c.dy - s * 0.10)
          ..lineTo(c.dx, c.dy + s * 0.88)
          ..lineTo(c.dx - s * 0.22, c.dy - s * 0.10)
          ..close();
        canvas.drawPath(body, fill);
        break;
      case 1: // Imperial Dragon: sinuous dragon S-spine + horns
        final spine = Path()
          ..moveTo(c.dx - s * 0.45, c.dy - s * 0.72)
          ..cubicTo(c.dx + s * 0.78, c.dy - s * 0.78, c.dx - s * 0.72, c.dy + s * 0.10, c.dx + s * 0.55, c.dy + s * 0.62);
        canvas.drawPath(spine, stroke..strokeWidth = (s * 0.22).clamp(2.0, 4.5));
        _drawStar(canvas, Offset(c.dx + s * 0.42, c.dy - s * 0.45), s * 0.24, s * 0.10, 4, hiDot);
        canvas.drawCircle(Offset(c.dx - s * 0.42, c.dy - s * 0.68), s * 0.18, fill);
        break;
      case 2: // White Tiger: fierce triple claw marks + diamond eye
        for (final dx in const [-0.42, 0.0, 0.42]) {
          final claw = Path()
            ..moveTo(c.dx + s * (dx - 0.14), c.dy - s * 0.72)
            ..quadraticBezierTo(c.dx + s * (dx + 0.08), c.dy, c.dx + s * (dx - 0.10), c.dy + s * 0.76)
            ..quadraticBezierTo(c.dx + s * (dx + 0.22), c.dy, c.dx + s * (dx - 0.02), c.dy - s * 0.72)
            ..close();
          canvas.drawPath(claw, fill);
        }
        break;
      case 3: // Qilin Jade: twin mystical antlers + jade pearl
        for (final dir in const [-1.0, 1.0]) {
          final horn = Path()
            ..moveTo(c.dx + dir * s * 0.14, c.dy + s * 0.55)
            ..quadraticBezierTo(c.dx + dir * s * 0.75, c.dy - s * 0.05, c.dx + dir * s * 0.48, c.dy - s * 0.86);
          canvas.drawPath(horn, stroke);
        }
        canvas.drawCircle(Offset(c.dx, c.dy - s * 0.10), s * 0.28, fill);
        canvas.drawCircle(Offset(c.dx, c.dy - s * 0.10), s * 0.12, hiDot);
        break;
      case 4: // Golden Lion: radiant mane sunburst + heraldic crown brow
        _drawStar(canvas, c, s * 0.88, s * 0.54, 10, fill);
        canvas.drawCircle(c, s * 0.36, Paint()..color = spec.secondary);
        _drawStar(canvas, c, s * 0.28, s * 0.14, 5, hiDot);
        break;
      case 5: // Royal Crown: 5-point sovereign crown with jewels
        final crown = Path()
          ..moveTo(c.dx - s * 0.78, c.dy + s * 0.45)
          ..lineTo(c.dx - s * 0.90, c.dy - s * 0.34)
          ..lineTo(c.dx - s * 0.42, c.dy + s * 0.02)
          ..lineTo(c.dx, c.dy - s * 0.74)
          ..lineTo(c.dx + s * 0.42, c.dy + s * 0.02)
          ..lineTo(c.dx + s * 0.90, c.dy - s * 0.34)
          ..lineTo(c.dx + s * 0.78, c.dy + s * 0.45)
          ..close();
        canvas.drawPath(crown, fill);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(c.dx, c.dy + s * 0.58), width: s * 1.48, height: s * 0.22),
            Radius.circular(s * 0.1),
          ),
          hiDot,
        );
        break;
      case 6: // Moon Palace: luminous crescent moon + celestial star
        final moon = Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: c, radius: s * 0.78)),
          Path()..addOval(Rect.fromCircle(center: Offset(c.dx + s * 0.34, c.dy - s * 0.18), radius: s * 0.64)),
        );
        canvas.drawPath(moon, fill);
        _drawStar(canvas, Offset(c.dx + s * 0.40, c.dy - s * 0.22), s * 0.28, s * 0.11, 4, hiDot);
        break;
      case 7: // Solar Flame: blazing solar disc + 8 flame rays
        _drawStar(canvas, c, s * 0.94, s * 0.46, 8, fill);
        canvas.drawCircle(c, s * 0.38, hiDot);
        break;
      case 8: // Holy Sword: vertical paladin broadsword + crossguard
        final blade = Path()
          ..moveTo(c.dx, c.dy - s * 0.94)
          ..lineTo(c.dx + s * 0.16, c.dy + s * 0.22)
          ..lineTo(c.dx, c.dy + s * 0.32)
          ..lineTo(c.dx - s * 0.16, c.dy + s * 0.22)
          ..close();
        canvas.drawPath(blade, fill);
        canvas.drawLine(Offset(c.dx - s * 0.58, c.dy + s * 0.24), Offset(c.dx + s * 0.58, c.dy + s * 0.24), stroke);
        canvas.drawLine(Offset(c.dx, c.dy + s * 0.24), Offset(c.dx, c.dy + s * 0.84), stroke);
        canvas.drawCircle(Offset(c.dx, c.dy + s * 0.86), s * 0.14, hiDot);
        break;
      case 9: // Aegis Shield: nested chevron shield + center cross
        canvas.drawLine(Offset(c.dx, c.dy - s * 0.75), Offset(c.dx, c.dy + s * 0.75), stroke);
        canvas.drawLine(Offset(c.dx - s * 0.62, c.dy - s * 0.12), Offset(c.dx + s * 0.62, c.dy - s * 0.12), stroke);
        _drawStar(canvas, Offset(c.dx, c.dy - s * 0.12), s * 0.32, s * 0.16, 4, hiDot);
        break;
      case 10: // Golden Lotus: 5 sacred overlapping Vietnamese lotus petals
        for (final angle in const [-0.72, -0.36, 0.0, 0.36, 0.72]) {
          canvas.save();
          canvas.translate(c.dx, c.dy + s * 0.48);
          canvas.rotate(angle);
          final petal = Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(s * 0.34, -s * 0.55, 0, -s * (angle == 0 ? 1.24 : 1.02))
            ..quadraticBezierTo(-s * 0.34, -s * 0.55, 0, 0)
            ..close();
          canvas.drawPath(petal, angle == 0 ? hiDot : fill);
          canvas.restore();
        }
        break;
      case 11: // Angel Wings: double halo + feathered wings
        _drawWings(canvas, Offset(c.dx, c.dy + s * 0.14), s * 0.92, fill);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(c.dx, c.dy - s * 0.66), width: s * 0.82, height: s * 0.24),
          stroke,
        );
        break;
      case 12: // Silver Wolf: geometric wolf crest silhouette
        final wolf = Path()
          ..moveTo(c.dx - s * 0.62, c.dy - s * 0.82)
          ..lineTo(c.dx - s * 0.22, c.dy - s * 0.34)
          ..lineTo(c.dx + s * 0.22, c.dy - s * 0.34)
          ..lineTo(c.dx + s * 0.62, c.dy - s * 0.82)
          ..lineTo(c.dx + s * 0.72, c.dy + s * 0.05)
          ..lineTo(c.dx, c.dy + s * 0.86)
          ..lineTo(c.dx - s * 0.72, c.dy + s * 0.05)
          ..close();
        canvas.drawPath(wolf, fill);
        canvas.drawCircle(Offset(c.dx - s * 0.24, c.dy - s * 0.04), s * 0.09, Paint()..color = spec.secondary);
        canvas.drawCircle(Offset(c.dx + s * 0.24, c.dy - s * 0.04), s * 0.09, Paint()..color = spec.secondary);
        break;
      case 13: // Sky Eagle: angular soaring wings + sharp beak emblem
        _drawWings(canvas, Offset(c.dx, c.dy - s * 0.06), s * 0.95, fill, curved: false);
        final beak = Path()
          ..moveTo(c.dx, c.dy - s * 0.65)
          ..lineTo(c.dx + s * 0.26, c.dy + s * 0.12)
          ..lineTo(c.dx, c.dy + s * 0.72)
          ..lineTo(c.dx - s * 0.26, c.dy + s * 0.12)
          ..close();
        canvas.drawPath(beak, hiDot);
        break;
      case 14: // Fairy Butterfly: 4 iridescent butterfly wings + sparkle
        for (final dir in const [-1.0, 1.0]) {
          canvas.drawOval(
            Rect.fromCenter(center: Offset(c.dx + dir * s * 0.44, c.dy - s * 0.26), width: s * 0.76, height: s * 0.62),
            fill,
          );
          canvas.drawOval(
            Rect.fromCenter(center: Offset(c.dx + dir * s * 0.34, c.dy + s * 0.32), width: s * 0.52, height: s * 0.50),
            fill,
          );
        }
        canvas.drawLine(Offset(c.dx, c.dy - s * 0.62), Offset(c.dx, c.dy + s * 0.66), stroke);
        break;
      case 15: // Star Diamond: faceted royal crystal prism
        final dia = Path()
          ..moveTo(c.dx, c.dy - s * 0.90)
          ..lineTo(c.dx + s * 0.68, c.dy - s * 0.20)
          ..lineTo(c.dx, c.dy + s * 0.90)
          ..lineTo(c.dx - s * 0.68, c.dy - s * 0.20)
          ..close();
        canvas.drawPath(dia, fill);
        canvas.drawLine(Offset(c.dx - s * 0.62, c.dy - s * 0.20), Offset(c.dx + s * 0.62, c.dy - s * 0.20), Paint()..color = spec.secondary..strokeWidth = 1.3);
        canvas.drawLine(Offset(c.dx, c.dy - s * 0.88), Offset(c.dx, c.dy + s * 0.88), Paint()..color = spec.highlight..strokeWidth = 1.2);
        break;
      case 16: // North Star: razor-sharp 8-point compass rose
        _drawStar(canvas, c, s * 0.96, s * 0.24, 4, fill);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(math.pi / 4);
        _drawStar(canvas, Offset.zero, s * 0.64, s * 0.16, 4, hiDot);
        canvas.restore();
        break;
      case 17: // Ocean Wave: triple sweeping crest arcs
        for (var i = 0; i < 3; i++) {
          final dy = (i - 1) * s * 0.36;
          final w = Path()
            ..moveTo(c.dx - s * 0.72, c.dy + dy + s * 0.12)
            ..quadraticBezierTo(c.dx - s * 0.24, c.dy + dy - s * 0.36, c.dx, c.dy + dy)
            ..quadraticBezierTo(c.dx + s * 0.28, c.dy + dy + s * 0.32, c.dx + s * 0.72, c.dy + dy - s * 0.14);
          canvas.drawPath(w, stroke);
        }
        break;
      case 18: // Cloud Dragon: imperial cloud swirl + floating pearl
        final cloud = Path()
          ..addOval(Rect.fromCircle(center: Offset(c.dx - s * 0.36, c.dy + s * 0.12), radius: s * 0.32))
          ..addOval(Rect.fromCircle(center: Offset(c.dx, c.dy - s * 0.08), radius: s * 0.42))
          ..addOval(Rect.fromCircle(center: Offset(c.dx + s * 0.38, c.dy + s * 0.12), radius: s * 0.30));
        canvas.drawPath(cloud, fill);
        _drawStar(canvas, Offset(c.dx, c.dy - s * 0.66), s * 0.24, s * 0.10, 4, hiDot);
        break;
      case 19: // Vermilion Bird: sweeping crimson tail feather + flame jewel
        final feather = Path()
          ..moveTo(c.dx - s * 0.58, c.dy + s * 0.76)
          ..quadraticBezierTo(c.dx - s * 0.44, c.dy - s * 0.56, c.dx + s * 0.64, c.dy - s * 0.76)
          ..quadraticBezierTo(c.dx + s * 0.46, c.dy + s * 0.34, c.dx - s * 0.58, c.dy + s * 0.76)
          ..close();
        canvas.drawPath(feather, fill);
        canvas.drawLine(Offset(c.dx - s * 0.54, c.dy + s * 0.72), Offset(c.dx + s * 0.46, c.dy - s * 0.58), Paint()..color = spec.highlight..strokeWidth = 1.5);
        break;
      case 20: // Black Tortoise: fortress hex shell pattern
        for (var i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          canvas.drawLine(c, Offset(c.dx + math.cos(a) * s * 0.78, c.dy + math.sin(a) * s * 0.78), stroke);
        }
        canvas.drawCircle(c, s * 0.34, fill);
        break;
      case 21: // Ice Phoenix: 6-axis crystalline snowflake star
        for (var i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          final end = Offset(c.dx + math.cos(a) * s * 0.84, c.dy + math.sin(a) * s * 0.84);
          canvas.drawLine(c, end, stroke);
        }
        _drawStar(canvas, c, s * 0.36, s * 0.18, 6, hiDot);
        break;
      case 22: // Thunder Lord: jagged celestial lightning bolt
        final bolt = Path()
          ..moveTo(c.dx + s * 0.24, c.dy - s * 0.88)
          ..lineTo(c.dx - s * 0.44, c.dy + s * 0.06)
          ..lineTo(c.dx + s * 0.04, c.dy + s * 0.06)
          ..lineTo(c.dx - s * 0.24, c.dy + s * 0.88)
          ..lineTo(c.dx + s * 0.46, c.dy - s * 0.12)
          ..lineTo(c.dx - s * 0.04, c.dy - s * 0.12)
          ..close();
        canvas.drawPath(bolt, fill);
        break;
      case 23: // Sakura Bloom: 5 notched cherry-blossom petals
        for (var i = 0; i < 5; i++) {
          canvas.save();
          canvas.translate(c.dx, c.dy);
          canvas.rotate(i * (2 * math.pi / 5));
          final p = Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(s * 0.36, -s * 0.38, s * 0.14, -s * 0.84)
            ..lineTo(0, -s * 0.68)
            ..lineTo(-s * 0.14, -s * 0.84)
            ..quadraticBezierTo(-s * 0.36, -s * 0.38, 0, 0)
            ..close();
          canvas.drawPath(p, fill);
          canvas.restore();
        }
        canvas.drawCircle(c, s * 0.18, hiDot);
        break;
      case 24: // Nine Tails: radiant swirling fox-flame fan
        for (var i = -2; i <= 2; i++) {
          canvas.save();
          canvas.translate(c.dx, c.dy + s * 0.56);
          canvas.rotate(i * 0.34);
          final tail = Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(s * 0.24, -s * 0.68, 0, -s * 1.18)
            ..quadraticBezierTo(-s * 0.24, -s * 0.68, 0, 0)
            ..close();
          canvas.drawPath(tail, i == 0 ? hiDot : fill);
          canvas.restore();
        }
        break;
      case 25: // Crescent Blade: twin crossed curved sabers
        for (final dir in const [-1.0, 1.0]) {
          final saber = Path()
            ..moveTo(c.dx - dir * s * 0.64, c.dy + s * 0.64)
            ..quadraticBezierTo(c.dx, c.dy - s * 0.08, c.dx + dir * s * 0.68, c.dy - s * 0.68);
          canvas.drawPath(saber, stroke);
        }
        _drawStar(canvas, Offset(c.dx, c.dy - s * 0.12), s * 0.26, s * 0.12, 4, hiDot);
        break;
      case 26: // Jade Pendant: concentric imperial seal ring + inner diamond
        canvas.drawCircle(c, s * 0.72, stroke);
        canvas.drawCircle(c, s * 0.40, stroke);
        _drawStar(canvas, c, s * 0.28, s * 0.12, 4, hiDot);
        break;
      case 27: // Peacock Plume: iridescent ocellus eye feather
        final plume = Path()
          ..moveTo(c.dx, c.dy + s * 0.86)
          ..quadraticBezierTo(c.dx + s * 0.72, c.dy - s * 0.18, c.dx, c.dy - s * 0.86)
          ..quadraticBezierTo(c.dx - s * 0.72, c.dy - s * 0.18, c.dx, c.dy + s * 0.86)
          ..close();
        canvas.drawPath(plume, fill);
        canvas.drawCircle(Offset(c.dx, c.dy - s * 0.16), s * 0.26, Paint()..color = spec.secondary);
        canvas.drawCircle(Offset(c.dx, c.dy - s * 0.16), s * 0.13, hiDot);
        break;
      case 28: // Immortal Bird: rising phoenix flame + starlight halo
        final flame = Path()
          ..moveTo(c.dx, c.dy - s * 0.92)
          ..cubicTo(c.dx + s * 0.72, c.dy - s * 0.18, c.dx + s * 0.56, c.dy + s * 0.72, c.dx, c.dy + s * 0.82)
          ..cubicTo(c.dx - s * 0.56, c.dy + s * 0.72, c.dx - s * 0.72, c.dy - s * 0.18, c.dx, c.dy - s * 0.92)
          ..close();
        canvas.drawPath(flame, fill);
        final inner = Path()
          ..moveTo(c.dx, c.dy - s * 0.34)
          ..quadraticBezierTo(c.dx + s * 0.28, c.dy + s * 0.22, c.dx, c.dy + s * 0.56)
          ..quadraticBezierTo(c.dx - s * 0.28, c.dy + s * 0.22, c.dx, c.dy - s * 0.34)
          ..close();
        canvas.drawPath(inner, hiDot);
        break;
      default: // 29 — Music Lyre: golden soundwave lyre crest
        final lyre = Path()
          ..moveTo(c.dx - s * 0.48, c.dy - s * 0.64)
          ..quadraticBezierTo(c.dx - s * 0.72, c.dy + s * 0.52, c.dx, c.dy + s * 0.68)
          ..quadraticBezierTo(c.dx + s * 0.72, c.dy + s * 0.52, c.dx + s * 0.48, c.dy - s * 0.64);
        canvas.drawPath(lyre, stroke);
        canvas.drawLine(Offset(c.dx - s * 0.52, c.dy - s * 0.60), Offset(c.dx + s * 0.52, c.dy - s * 0.60), stroke);
        for (final dx in const [-0.20, 0.0, 0.20]) {
          canvas.drawLine(
            Offset(c.dx + s * dx, c.dy - s * 0.54),
            Offset(c.dx + s * dx, c.dy + s * 0.52),
            Paint()..color = spec.highlight.withValues(alpha: 0.85)..strokeWidth = 1.2,
          );
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _FamilyEmblemPainter old) =>
      old.spec.id != spec.id || old.showGlow != showGlow;
}
