import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/motion_kit.dart';
import 'dm_api.dart';
import 'dm_models.dart';

/// Where a sticker is drawn from (v3.5.0 R1).
///
/// The server only sends an id: the art itself is bundled with the app. Ids are
/// grouped into three families so each one gets a distinct, recognizable
/// silhouette instead of 18 identical smileys — a sticker that looks the same
/// as every other one defeats the point of sending a sticker.
enum _StickerFamily {
  /// Custom-painted chibi mascot character expressions (`nhan_vat`).
  character,

  /// Round face with expressive eyes (cảm xúc).
  face,

  /// Heart / creature shapes (đáng yêu).
  cute,

  /// Symbolic badges (phong cách).
  badge,
}

_StickerFamily _familyOf(String id) {
  if (id.startsWith('nv_')) return _StickerFamily.character;
  switch (id) {
    case 'vui_ve':
    case 'cuoi_ngat':
    case 'khoc_vo':
    case 'tuc_gian':
    case 'ngai_ngung':
    case 'ngac_nhien':
      return _StickerFamily.face;
    case 'yeu_thuong':
    case 'om_ap':
    case 'hon_gio':
    case 'tim_rong':
    case 'meo_con':
    case 'gau_bong':
      return _StickerFamily.cute;
    default:
      return _StickerFamily.badge;
  }
}

Color _accentFor(String id) {
  // Stable per-id hue so a sticker always has the same colour way.
  const palette = <Color>[
    DnkColors.goldBright,
    DnkColors.lotus,
    DnkColors.jade,
    DnkColors.moon,
    DnkColors.heart,
    DnkColors.warning,
  ];
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7FFFFFFF;
  }
  return palette[hash % palette.length];
}

/// Paints one sticker at [size] logical pixels.
///
/// Deliberately pure CustomPainter art (no sprites, no network): a sticker must
/// render instantly, offline, on every platform. The emoji fallback is drawn as
/// text on top when the platform font has it, so the art never looks empty.
class DmStickerArt extends StatelessWidget {
  const DmStickerArt({
    super.key,
    required this.stickerId,
    this.emoji,
    this.size = 132,
  });

  final String stickerId;
  final String? emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    final family = _familyOf(stickerId);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (family == _StickerFamily.character) {
      return RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            size: Size.square(size),
            painter: _CharacterExpressionPainter(stickerId: stickerId),
          ),
        ),
      );
    }
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _StickerPainter(
                family: family,
                accent: _accentFor(stickerId),
              ),
            ),
            // The emoji is the same glyph the server stores as the fallback
            // text, so web/desktop and mobile agree on what was sent.
            if ((emoji ?? '').isNotEmpty)
              Text(
                emoji!,
                style: TextStyle(
                  fontSize: size * (reduceMotion ? 0.40 : 0.36),
                  height: 1,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Custom-painted chibi mascot character expressions (`nhan_vat` pack).
///
/// Renders 5 original DNK mascot species (Mèo, Thỏ, Gấu, Cáo, Cún) across
/// 12 rich animated-feel facial expressions in pure Canvas — 60 FPS offline
/// on both Android and Web with zero image network requests.
class _CharacterExpressionPainter extends CustomPainter {
  const _CharacterExpressionPainter({required this.stickerId});

  final String stickerId;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = size.center(Offset.zero);
    final r = s * 0.34;
    final headCenter = Offset(c.dx, c.dy + s * 0.05);

    final (furLight, furDark, earInner, haloColor, species) = switch (stickerId) {
      'nv_meo_vui' => (
          const Color(0xFFFFF0C8),
          const Color(0xFFE9B96E),
          const Color(0xFFFFB2C1),
          const Color(0xFFFFD873),
          'cat',
        ),
      'nv_meo_yeu' => (
          const Color(0xFFFFEFE6),
          const Color(0xFFF3B5C8),
          const Color(0xFFFF88AA),
          const Color(0xFFFF7AA8),
          'cat',
        ),
      'nv_meo_ngu' => (
          const Color(0xFFE6E4FF),
          const Color(0xFFA7A2E6),
          const Color(0xFFD8B8F8),
          const Color(0xFF9EA8FF),
          'cat',
        ),
      'nv_meo_dj' => (
          const Color(0xFFFFE5B8),
          const Color(0xFFE09F48),
          const Color(0xFFFFA8B8),
          const Color(0xFF6FE3FF),
          'cat',
        ),
      'nv_tho_khoc' => (
          const Color(0xFFFFFFFF),
          const Color(0xFFDDE5F7),
          const Color(0xFFFFB8CC),
          const Color(0xFF7AC2FF),
          'bunny',
        ),
      'nv_tho_hon' => (
          const Color(0xFFFFF7FB),
          const Color(0xFFF5CBE0),
          const Color(0xFFFF8EB6),
          const Color(0xFFFF85B3),
          'bunny',
        ),
      'nv_gau_gian' => (
          const Color(0xFFE5AE7C),
          const Color(0xFFB56E45),
          const Color(0xFFFFC9A0),
          const Color(0xFFFF6B6B),
          'bear',
        ),
      'nv_gau_co_len' => (
          const Color(0xFFF3C68F),
          const Color(0xFFC98548),
          const Color(0xFFFFDFB8),
          const Color(0xFFFFCA4F),
          'bear',
        ),
      'nv_cao_ngai' => (
          const Color(0xFFFFB57A),
          const Color(0xFFE06D3B),
          const Color(0xFFFFE6CC),
          const Color(0xFFFF9885),
          'fox',
        ),
      'nv_cao_bat_ngo' => (
          const Color(0xFFFFC285),
          const Color(0xFFDF743A),
          const Color(0xFFFFE9D2),
          const Color(0xFF7BE8D0),
          'fox',
        ),
      'nv_cun_chao' => (
          const Color(0xFFFFECCE),
          const Color(0xFFD9A673),
          const Color(0xFF9E6B43),
          const Color(0xFF8BE8A8),
          'puppy',
        ),
      _ => (
          const Color(0xFFFFE7B8),
          const Color(0xFFDCA260),
          const Color(0xFF9A663E),
          const Color(0xFFFFD45A),
          'puppy',
        ),
    };

    // Soft glowing backdrop halo
    canvas.drawCircle(
      headCenter,
      r * 1.48,
      Paint()
        ..shader = RadialGradient(
          colors: [haloColor.withValues(alpha: 0.34), haloColor.withValues(alpha: 0.0)],
        ).createShader(Rect.fromCircle(center: headCenter, radius: r * 1.48)),
    );

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (s * 0.028).clamp(1.2, 3.2)
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF2B1C14);

    // 1. Species ears behind head
    _paintEars(canvas, headCenter, r, species, furLight, furDark, earInner, outline);

    // 2. Plump chibi head silhouette with warm 3D radial shading
    final headRect = Rect.fromCenter(center: headCenter, width: r * 2.08, height: r * 1.88);
    canvas.drawOval(
      headRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.32, -0.38),
          radius: 0.95,
          colors: [furLight, furDark],
        ).createShader(headRect),
    );
    // Fox/puppy soft cream lower cheeks
    if (species == 'fox' || species == 'puppy') {
      final cheekRect = Rect.fromCenter(
        center: Offset(headCenter.dx, headCenter.dy + r * 0.36),
        width: r * 1.42,
        height: r * 0.88,
      );
      canvas.drawOval(
        cheekRect,
        Paint()..color = const Color(0xFFFFFAF0).withValues(alpha: 0.85),
      );
    }
    canvas.drawOval(headRect, outline);

    // Specular forehead shine
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(headCenter.dx - r * 0.36, headCenter.dy - r * 0.48),
        width: r * 0.34,
        height: r * 0.16,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.48),
    );

    // 3. Cute rosy cheeks
    final blushAlpha = (stickerId == 'nv_cao_ngai' || stickerId == 'nv_tho_hon') ? 0.62 : 0.36;
    final blushColor = (stickerId == 'nv_gau_gian')
        ? const Color(0xFFFF5252).withValues(alpha: 0.50)
        : const Color(0xFFFF7AA2).withValues(alpha: blushAlpha);
    final blushPaint = Paint()..color = blushColor;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(headCenter.dx - r * 0.56, headCenter.dy + r * 0.22),
        width: r * 0.38,
        height: r * 0.22,
      ),
      blushPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(headCenter.dx + r * 0.56, headCenter.dy + r * 0.22),
        width: r * 0.38,
        height: r * 0.22,
      ),
      blushPaint,
    );

    // 4. Tiny nose
    final nosePaint = Paint()..color = const Color(0xFF3E241C);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(headCenter.dx, headCenter.dy + r * 0.14),
        width: r * 0.16,
        height: r * 0.11,
      ),
      nosePaint,
    );

    // 5. Eyes, mouth, and signature props per expression
    _paintExpression(canvas, headCenter, r, s, outline);

    // Cat whiskers
    if (species == 'cat') {
      final wPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (s * 0.015).clamp(0.9, 1.8)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xAA3A261B);
      for (final side in const [-1.0, 1.0]) {
        canvas.drawLine(
          Offset(headCenter.dx + side * r * 0.68, headCenter.dy + r * 0.10),
          Offset(headCenter.dx + side * r * 1.02, headCenter.dy + r * 0.04),
          wPaint,
        );
        canvas.drawLine(
          Offset(headCenter.dx + side * r * 0.68, headCenter.dy + r * 0.24),
          Offset(headCenter.dx + side * r * 1.00, headCenter.dy + r * 0.28),
          wPaint,
        );
      }
    }
  }

  void _paintEars(
    Canvas canvas,
    Offset c,
    double r,
    String species,
    Color furLight,
    Color furDark,
    Color earInner,
    Paint outline,
  ) {
    final earFill = Paint()..color = furDark;
    final innerFill = Paint()..color = earInner;

    if (species == 'cat' || species == 'fox') {
      final tipLift = species == 'fox' ? 1.24 : 1.08;
      for (final side in const [-1.0, 1.0]) {
        final ear = Path()
          ..moveTo(c.dx + side * r * 0.84, c.dy - r * 0.34)
          ..lineTo(c.dx + side * r * 0.62, c.dy - r * tipLift)
          ..lineTo(c.dx + side * r * 0.18, c.dy - r * 0.78)
          ..close();
        canvas.drawPath(ear, earFill);
        canvas.drawPath(ear, outline);

        final inner = Path()
          ..moveTo(c.dx + side * r * 0.70, c.dy - r * 0.44)
          ..lineTo(c.dx + side * r * 0.58, c.dy - r * (tipLift - 0.18))
          ..lineTo(c.dx + side * r * 0.30, c.dy - r * 0.70)
          ..close();
        canvas.drawPath(inner, innerFill);
      }
    } else if (species == 'bunny') {
      for (final side in const [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(c.dx + side * r * 0.42, c.dy - r * 0.96);
        canvas.rotate(side * 0.18);
        final outer = Rect.fromCenter(center: Offset.zero, width: r * 0.44, height: r * 1.12);
        final inner = Rect.fromCenter(center: Offset(0, r * 0.04), width: r * 0.22, height: r * 0.78);
        canvas.drawOval(outer, Paint()..color = furLight);
        canvas.drawOval(inner, innerFill);
        canvas.drawOval(outer, outline);
        canvas.restore();
      }
    } else if (species == 'bear') {
      for (final side in const [-1.0, 1.0]) {
        final pos = Offset(c.dx + side * r * 0.74, c.dy - r * 0.66);
        canvas.drawCircle(pos, r * 0.36, earFill);
        canvas.drawCircle(pos, r * 0.19, innerFill);
        canvas.drawCircle(pos, r * 0.36, outline);
      }
    } else {
      // Puppy floppy ears
      for (final side in const [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(c.dx + side * r * 0.92, c.dy - r * 0.06);
        canvas.rotate(side * -0.22);
        final earRect = Rect.fromCenter(center: Offset.zero, width: r * 0.48, height: r * 0.96);
        canvas.drawOval(earRect, innerFill);
        canvas.drawOval(earRect, outline);
        canvas.restore();
      }
    }
  }

  void _paintExpression(Canvas canvas, Offset c, double r, double s, Paint outline) {
    final eyePaint = Paint()..color = const Color(0xFF281914);
    final strokeEye = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (s * 0.032).clamp(1.5, 3.4)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF281914);
    final leftEye = Offset(c.dx - r * 0.40, c.dy - r * 0.04);
    final rightEye = Offset(c.dx + r * 0.40, c.dy - r * 0.04);

    void drawHeart(Offset pos, double hr, Color col) {
      final p = Path()
        ..moveTo(pos.dx, pos.dy + hr * 0.85)
        ..cubicTo(pos.dx - hr * 1.2, pos.dy, pos.dx - hr * 0.6, pos.dy - hr * 0.95, pos.dx, pos.dy - hr * 0.3)
        ..cubicTo(pos.dx + hr * 0.6, pos.dy - hr * 0.95, pos.dx + hr * 1.2, pos.dy, pos.dx, pos.dy + hr * 0.85)
        ..close();
      canvas.drawPath(p, Paint()..color = col);
    }

    switch (stickerId) {
      case 'nv_meo_vui':
      case 'nv_cun_cuoi':
        // Happy laughing crescent eyes
        for (final ep in [leftEye, rightEye]) {
          canvas.drawArc(
            Rect.fromCircle(center: ep, radius: r * 0.19),
            math.pi * 1.1,
            math.pi * 0.8,
            false,
            strokeEye,
          );
        }
        // Big cheerful open smile
        final smile = Path()
          ..moveTo(c.dx - r * 0.28, c.dy + r * 0.28)
          ..quadraticBezierTo(c.dx, c.dy + r * 0.66, c.dx + r * 0.28, c.dy + r * 0.28)
          ..close();
        canvas.drawPath(smile, Paint()..color = const Color(0xFFFF6D8A));
        canvas.drawPath(smile, outline);
        if (stickerId == 'nv_cun_cuoi') {
          // Laughing tears on outer corners
          final tear = Paint()..color = const Color(0xFF63D0FF);
          canvas.drawOval(Rect.fromCenter(center: Offset(c.dx - r * 0.78, c.dy + r * 0.04), width: r * 0.26, height: r * 0.14), tear);
          canvas.drawOval(Rect.fromCenter(center: Offset(c.dx + r * 0.78, c.dy + r * 0.04), width: r * 0.26, height: r * 0.14), tear);
        } else {
          // Sparkles around happy cat
          _drawSparkle(canvas, Offset(c.dx + r * 0.94, c.dy - r * 0.64), r * 0.20, const Color(0xFFFFE066));
          _drawSparkle(canvas, Offset(c.dx - r * 0.96, c.dy - r * 0.44), r * 0.14, const Color(0xFFFFE066));
        }
        break;

      case 'nv_meo_yeu':
        // Glowing pink heart eyes + floating mini hearts
        drawHeart(leftEye, r * 0.22, const Color(0xFFFF4D82));
        drawHeart(rightEye, r * 0.22, const Color(0xFFFF4D82));
        // Cute cat "w" mouth
        final wMouth = Path()
          ..moveTo(c.dx - r * 0.22, c.dy + r * 0.32)
          ..quadraticBezierTo(c.dx - r * 0.11, c.dy + r * 0.46, c.dx, c.dy + r * 0.32)
          ..quadraticBezierTo(c.dx + r * 0.11, c.dy + r * 0.46, c.dx + r * 0.22, c.dy + r * 0.32);
        canvas.drawPath(wMouth, strokeEye);
        drawHeart(Offset(c.dx + r * 0.92, c.dy - r * 0.62), r * 0.18, const Color(0xFFFF6D9E));
        drawHeart(Offset(c.dx - r * 0.92, c.dy - r * 0.48), r * 0.13, const Color(0xFFFF90B8));
        break;

      case 'nv_tho_khoc':
        // Teary shimmering wide eyes + streaming tears + wobbly sad mouth
        for (final ep in [leftEye, rightEye]) {
          canvas.drawCircle(ep, r * 0.18, eyePaint);
          canvas.drawCircle(Offset(ep.dx - r * 0.06, ep.dy - r * 0.06), r * 0.07, Paint()..color = Colors.white);
          canvas.drawCircle(Offset(ep.dx + r * 0.05, ep.dy + r * 0.06), r * 0.04, Paint()..color = const Color(0xFF9DE2FF));
        }
        final tearPaint = Paint()..color = const Color(0xCC6CCBFF);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(leftEye.dx - r * 0.10, leftEye.dy + r * 0.14, r * 0.20, r * 0.44), Radius.circular(r * 0.1)),
          tearPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(rightEye.dx - r * 0.10, rightEye.dy + r * 0.14, r * 0.20, r * 0.44), Radius.circular(r * 0.1)),
          tearPaint,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.46), width: r * 0.38, height: r * 0.24),
          math.pi * 1.15,
          math.pi * 0.7,
          false,
          strokeEye,
        );
        break;

      case 'nv_gau_gian':
        // Furrowed angry V-brows + fierce eyes + grumpy mouth + red anger mark
        for (final ep in [leftEye, rightEye]) {
          canvas.drawCircle(ep, r * 0.15, eyePaint);
          canvas.drawCircle(Offset(ep.dx - r * 0.04, ep.dy - r * 0.04), r * 0.05, Paint()..color = Colors.white);
        }
        canvas.drawLine(Offset(leftEye.dx - r * 0.18, leftEye.dy - r * 0.26), Offset(leftEye.dx + r * 0.18, leftEye.dy - r * 0.12), strokeEye);
        canvas.drawLine(Offset(rightEye.dx + r * 0.18, rightEye.dy - r * 0.26), Offset(rightEye.dx - r * 0.18, rightEye.dy - r * 0.12), strokeEye);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.48), width: r * 0.36, height: r * 0.22),
          math.pi * 1.1,
          math.pi * 0.8,
          false,
          strokeEye,
        );
        // Anime anger cross mark
        final anger = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (s * 0.024).clamp(1.2, 2.4)
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFFF4D5A);
        final ap = Offset(c.dx + r * 0.82, c.dy - r * 0.56);
        canvas.drawLine(Offset(ap.dx - r * 0.12, ap.dy - r * 0.12), Offset(ap.dx + r * 0.12, ap.dy + r * 0.12), anger);
        canvas.drawLine(Offset(ap.dx + r * 0.12, ap.dy - r * 0.12), Offset(ap.dx - r * 0.12, ap.dy + r * 0.12), anger);
        break;

      case 'nv_cao_ngai':
        // Shy sparkling round eyes looking slightly aside + tiny bashful smile + blush lines
        for (final ep in [leftEye, rightEye]) {
          canvas.drawCircle(ep, r * 0.17, eyePaint);
          canvas.drawCircle(Offset(ep.dx + r * 0.05, ep.dy - r * 0.05), r * 0.06, Paint()..color = Colors.white);
        }
        canvas.drawArc(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.34), width: r * 0.24, height: r * 0.18),
          0.2,
          math.pi - 0.4,
          false,
          strokeEye,
        );
        // Bashful blush slash marks
        final slash = Paint()
          ..strokeWidth = (s * 0.016).clamp(0.9, 1.8)
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFFF4D7E);
        for (final bx in [c.dx - r * 0.62, c.dx - r * 0.50, c.dx + r * 0.50, c.dx + r * 0.62]) {
          canvas.drawLine(Offset(bx, c.dy + r * 0.16), Offset(bx - r * 0.05, c.dy + r * 0.28), slash);
        }
        break;

      case 'nv_meo_ngu':
        // Peaceful downward sleepy crescents + tiny 'o' mouth + floating 'Z'
        for (final ep in [leftEye, rightEye]) {
          canvas.drawArc(
            Rect.fromCircle(center: ep, radius: r * 0.18),
            0.15,
            math.pi - 0.3,
            false,
            strokeEye,
          );
        }
        canvas.drawCircle(Offset(c.dx, c.dy + r * 0.38), r * 0.09, Paint()..color = const Color(0xFFFF88A4));
        // Cute painted Zzz
        final zPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (s * 0.024).clamp(1.2, 2.4)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF9AC8FF);
        final zp = Offset(c.dx + r * 0.80, c.dy - r * 0.62);
        final zPath = Path()
          ..moveTo(zp.dx - r * 0.12, zp.dy - r * 0.12)
          ..lineTo(zp.dx + r * 0.12, zp.dy - r * 0.12)
          ..lineTo(zp.dx - r * 0.12, zp.dy + r * 0.12)
          ..lineTo(zp.dx + r * 0.12, zp.dy + r * 0.12);
        canvas.drawPath(zPath, zPaint);
        break;

      case 'nv_tho_hon':
        // Left eye open sparkling, right eye winking + puckered kiss mouth + flying heart!
        canvas.drawCircle(leftEye, r * 0.17, eyePaint);
        canvas.drawCircle(Offset(leftEye.dx - r * 0.05, leftEye.dy - r * 0.05), r * 0.06, Paint()..color = Colors.white);
        canvas.drawArc(
          Rect.fromCircle(center: rightEye, radius: r * 0.18),
          math.pi * 1.1,
          math.pi * 0.8,
          false,
          strokeEye,
        );
        // Cute '3' kiss mouth
        final kiss = Path()
          ..moveTo(c.dx - r * 0.08, c.dy + r * 0.28)
          ..quadraticBezierTo(c.dx + r * 0.12, c.dy + r * 0.34, c.dx - r * 0.04, c.dy + r * 0.40)
          ..quadraticBezierTo(c.dx + r * 0.12, c.dy + r * 0.46, c.dx - r * 0.08, c.dy + r * 0.50);
        canvas.drawPath(kiss, strokeEye);
        drawHeart(Offset(c.dx + r * 0.86, c.dy + r * 0.24), r * 0.22, const Color(0xFFFF4B8B));
        break;

      case 'nv_cao_bat_ngo':
        // Wide surprised eyes + big 'O' mouth + exclamation / sweat drop
        for (final ep in [leftEye, rightEye]) {
          canvas.drawCircle(ep, r * 0.21, Paint()..color = Colors.white);
          canvas.drawCircle(ep, r * 0.21, outline);
          canvas.drawCircle(ep, r * 0.10, eyePaint);
        }
        canvas.drawOval(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.42), width: r * 0.28, height: r * 0.34),
          Paint()..color = const Color(0xFFFF6D8A),
        );
        canvas.drawOval(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.42), width: r * 0.28, height: r * 0.34),
          outline,
        );
        // Sweat drop
        final drop = Path()
          ..moveTo(c.dx + r * 0.86, c.dy - r * 0.56)
          ..quadraticBezierTo(c.dx + r * 1.04, c.dy - r * 0.22, c.dx + r * 0.86, c.dy - r * 0.18)
          ..quadraticBezierTo(c.dx + r * 0.68, c.dy - r * 0.22, c.dx + r * 0.86, c.dy - r * 0.56)
          ..close();
        canvas.drawPath(drop, Paint()..color = const Color(0xFF6DD6FF));
        break;

      case 'nv_meo_dj':
        // Cool studio DJ headphones over cat ears + happy music wink + glowing note!
        final hpArc = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (s * 0.055).clamp(2.4, 6.0)
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF28203E);
        canvas.drawArc(Rect.fromCircle(center: c, radius: r * 1.06), math.pi * 1.08, math.pi * 0.84, false, hpArc);
        final hpGold = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (s * 0.022).clamp(1.2, 2.6)
          ..color = DnkColors.goldBright;
        canvas.drawArc(Rect.fromCircle(center: c, radius: r * 1.06), math.pi * 1.12, math.pi * 0.76, false, hpGold);
        for (final side in const [-1.0, 1.0]) {
          final cup = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(c.dx + side * r * 1.06, c.dy + r * 0.04), width: r * 0.34, height: r * 0.62),
            Radius.circular(r * 0.16),
          );
          canvas.drawRRect(cup, Paint()..color = const Color(0xFF28203E));
          canvas.drawRRect(cup, hpGold);
        }
        for (final ep in [leftEye, rightEye]) {
          canvas.drawArc(Rect.fromCircle(center: ep, radius: r * 0.18), math.pi * 1.1, math.pi * 0.8, false, strokeEye);
        }
        canvas.drawArc(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.32), width: r * 0.42, height: r * 0.28),
          0.15,
          math.pi - 0.3,
          false,
          strokeEye,
        );
        _drawSparkle(canvas, Offset(c.dx + r * 0.88, c.dy - r * 0.72), r * 0.20, const Color(0xFF6FE3FF));
        break;

      case 'nv_gau_co_len':
      case 'nv_cun_chao':
      default:
        // Bright cheerful sparkling eyes + confident happy smile + star/paw accent
        for (final ep in [leftEye, rightEye]) {
          canvas.drawCircle(ep, r * 0.18, eyePaint);
          canvas.drawCircle(Offset(ep.dx - r * 0.06, ep.dy - r * 0.06), r * 0.065, Paint()..color = Colors.white);
          canvas.drawCircle(Offset(ep.dx + r * 0.06, ep.dy + r * 0.06), r * 0.035, Paint()..color = Colors.white);
        }
        canvas.drawArc(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.30), width: r * 0.42, height: r * 0.30),
          0.15,
          math.pi - 0.3,
          false,
          strokeEye,
        );
        // Cute raised paw waving / cheering at bottom-right
        final pawCenter = Offset(c.dx + r * 0.86, c.dy + r * 0.48);
        canvas.drawCircle(pawCenter, r * 0.28, Paint()..color = const Color(0xFFFFF0D4));
        canvas.drawCircle(pawCenter, r * 0.28, outline);
        canvas.drawCircle(pawCenter, r * 0.10, Paint()..color = const Color(0xFFFF96B2));
        _drawSparkle(
          canvas,
          Offset(c.dx + r * 0.90, c.dy - r * 0.62),
          r * 0.22,
          stickerId == 'nv_gau_co_len' ? const Color(0xFFFFD447) : const Color(0xFF8BE8A8),
        );
        break;
    }
  }

  void _drawSparkle(Canvas canvas, Offset p, double r, Color color) {
    final path = Path()
      ..moveTo(p.dx, p.dy - r)
      ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
      ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _CharacterExpressionPainter old) =>
      old.stickerId != stickerId;
}

class _StickerPainter extends CustomPainter {
  _StickerPainter({required this.family, required this.accent});

  final _StickerFamily family;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.42;

    // Soft outer glow so the sticker lifts off the chat background.
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: 0.34), accent.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.6));
    canvas.drawCircle(center, radius * 1.55, glow);

    switch (family) {
      case _StickerFamily.character:
        break;
      case _StickerFamily.face:
        _paintFace(canvas, center, radius);
        break;
      case _StickerFamily.cute:
        _paintCute(canvas, center, radius);
        break;
      case _StickerFamily.badge:
        _paintBadge(canvas, center, radius);
        break;
    }
  }

  void _paintFace(Canvas canvas, Offset center, double radius) {
    final fill = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: 0.95), accent.withValues(alpha: 0.55)],
        center: const Alignment(-0.3, -0.35),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, fill);

    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.075
      ..color = Colors.white.withValues(alpha: 0.42);
    canvas.drawCircle(center, radius * 0.96, rim);

    // Highlight arc (upper-left) — reads as a glossy ceramic finish.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.74),
      math.pi * 1.05,
      math.pi * 0.55,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.09
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.30),
    );
  }

  void _paintCute(Canvas canvas, Offset center, double radius) {
    final path = Path();
    // Rounded heart: two lobes + a soft point, drawn with cubics so the
    // silhouette stays smooth at every size.
    path.moveTo(center.dx, center.dy + radius * 0.92);
    path.cubicTo(
      center.dx - radius * 1.42,
      center.dy - radius * 0.10,
      center.dx - radius * 0.62,
      center.dy - radius * 1.16,
      center.dx,
      center.dy - radius * 0.44,
    );
    path.cubicTo(
      center.dx + radius * 0.62,
      center.dy - radius * 1.16,
      center.dx + radius * 1.42,
      center.dy - radius * 0.10,
      center.dx,
      center.dy + radius * 0.92,
    );
    path.close();

    final fill = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: 0.98), accent.withValues(alpha: 0.52)],
        center: const Alignment(-0.35, -0.4),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawPath(path, fill);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.07
        ..color = Colors.white.withValues(alpha: 0.40),
    );
  }

  void _paintBadge(Canvas canvas, Offset center, double radius) {
    // Six-point rosette: two rotated triangles, golden-ratio offset for depth.
    final outer = _polygon(center, radius, 6, offset: -math.pi / 2);
    final inner = _polygon(center, radius * 0.58, 6, offset: -math.pi / 6);

    canvas.drawPath(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent.withValues(alpha: 0.98), accent.withValues(alpha: 0.48)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.07
        ..color = Colors.white.withValues(alpha: 0.46),
    );
    canvas.drawCircle(center, radius * 0.20, Paint()..color = Colors.white.withValues(alpha: 0.34));
  }

  Path _polygon(Offset center, double radius, int sides, {double offset = 0}) {
    final path = Path();
    for (var index = 0; index < sides; index += 1) {
      final angle = offset + (math.pi * 2 * index) / sides;
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (index == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(_StickerPainter oldDelegate) =>
      oldDelegate.family != family || oldDelegate.accent != accent;
}

/// Opens the sticker picker and resolves with the picked sticker id.
Future<String?> showDmStickerPicker(
  BuildContext context, {
  required DmApi api,
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
    builder: (_) => _StickerPickerSheet(api: api),
  );
}

class _StickerPickerSheet extends StatefulWidget {
  const _StickerPickerSheet({required this.api});

  final DmApi api;

  @override
  State<_StickerPickerSheet> createState() => _StickerPickerSheetState();
}

class _StickerPickerSheetState extends State<_StickerPickerSheet>
    with TickerProviderStateMixin {
  TabController? _tabs;
  List<DmStickerPack> _packs = const [];
  bool _loading = true;
  Object? _error;

  static const List<DmStickerPack> _offlineFallbackPacks = <DmStickerPack>[
    DmStickerPack(
      pack: 'nhan_vat',
      items: <DmSticker>[
        DmSticker(id: 'nv_meo_vui', name: 'Mèo Vui Vẻ', emoji: '😸', pack: 'nhan_vat'),
        DmSticker(id: 'nv_meo_yeu', name: 'Mèo Tim Bay', emoji: '😻', pack: 'nhan_vat'),
        DmSticker(id: 'nv_tho_khoc', name: 'Thỏ Mếu Máu', emoji: '😿', pack: 'nhan_vat'),
        DmSticker(id: 'nv_gau_gian', name: 'Gấu Phồng Má', emoji: '😤', pack: 'nhan_vat'),
        DmSticker(id: 'nv_cao_ngai', name: 'Cáo Đỏ Mặt', emoji: '😳', pack: 'nhan_vat'),
        DmSticker(id: 'nv_cun_chao', name: 'Cún Chào Bạn', emoji: '🐶', pack: 'nhan_vat'),
        DmSticker(id: 'nv_meo_ngu', name: 'Mèo Buồn Ngủ', emoji: '😴', pack: 'nhan_vat'),
        DmSticker(id: 'nv_tho_hon', name: 'Thỏ Gửi Hôn', emoji: '😘', pack: 'nhan_vat'),
        DmSticker(id: 'nv_gau_co_len', name: 'Gấu Cố Lên', emoji: '💪', pack: 'nhan_vat'),
        DmSticker(id: 'nv_cao_bat_ngo', name: 'Cáo Hết Hồn', emoji: '😮', pack: 'nhan_vat'),
        DmSticker(id: 'nv_meo_dj', name: 'Mèo DJ Quẩy', emoji: '🎧', pack: 'nhan_vat'),
        DmSticker(id: 'nv_cun_cuoi', name: 'Cún Cười Xỉu', emoji: '🤣', pack: 'nhan_vat'),
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs?.dispose();
    super.dispose();
  }

  void _syncTabs(int count) {
    final safeCount = count > 0 ? count : 1;
    if (_tabs != null && _tabs!.length == safeCount) return;
    _tabs?.dispose();
    _tabs = TabController(length: safeCount, vsync: this);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await widget.api.stickerPacks();
      if (!mounted) return;
      final packs = fetched.isNotEmpty ? fetched : _offlineFallbackPacks;
      _syncTabs(packs.length);
      setState(() {
        _packs = packs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      // Graceful offline/legacy fallback: still let users browse character expressions.
      _syncTabs(_offlineFallbackPacks.length);
      setState(() {
        _packs = _offlineFallbackPacks;
        _loading = false;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.52;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
            child: Row(
              children: [
                const Icon(
                  Icons.emoji_emotions_rounded,
                  size: 18,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'Nhãn dán',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: DnkColors.textTertiary,
                  ),
                  tooltip: 'Đóng',
                ),
              ],
            ),
          ),
          if (_loading)
            // Stickers are a grid of tiles, so the skeleton is a grid of tiles.
            const Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: ShimmerGrid(count: 8, crossAxisCount: 4, aspectRatio: 1),
              ),
            )
          else if (_error != null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Không tải được nhãn dán',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            if (_packs.length > 1 && _tabs != null)
              TabBar(
                controller: _tabs,
                isScrollable: true,
                labelColor: DnkColors.goldBright,
                unselectedLabelColor: DnkColors.textTertiary,
                indicatorColor: DnkColors.goldBright,
                labelStyle: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                tabs: [for (final pack in _packs) Tab(text: pack.label)],
              ),
            Expanded(
              child: _tabs == null
                  ? (_packs.isEmpty ? const SizedBox.shrink() : _packGrid(_packs.first))
                  : TabBarView(
                      controller: _tabs,
                      children: [
                        for (final pack in _packs) _packGrid(pack),
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _packGrid(DmStickerPack pack) {
    final isCharPack = pack.pack == 'nhan_vat';
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: isCharPack ? 0.84 : 1.0,
      ),
      itemCount: pack.items.length,
      itemBuilder: (context, index) {
        final sticker = pack.items[index];
        return InkWell(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          onTap: () => Navigator.of(context).pop(sticker.id),
          child: Semantics(
            label: sticker.name,
            button: true,
            child: Container(
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(
                  color: isCharPack
                      ? DnkColors.gold.withValues(alpha: 0.24)
                      : DnkColors.borderSoft,
                ),
              ),
              padding: const EdgeInsets.fromLTRB(4, 5, 4, 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: DmStickerArt(
                          stickerId: sticker.id,
                          emoji: sticker.emoji,
                          size: isCharPack ? 58 : 52,
                        ),
                      ),
                    ),
                  ),
                  if (isCharPack)
                    Text(
                      sticker.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
