import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../social/stream_scene.dart' show StreamPalette, streamReduceMotion;

/// “Vườn của tôi” — a small moonlit garden painted from REAL numbers.
///
/// * followers → glowing flowers along the beds;
/// * posts → stepping stones on the path;
/// * diamonds → hanging paper lanterns under the arch;
/// * streak → lit dashes along the path.
///
/// Zero counts paint a quiet, intentional empty plot — never fake decoration.
class GardenScene extends StatefulWidget {
  const GardenScene({
    super.key,
    required this.followers,
    required this.posts,
    required this.diamonds,
    required this.streak,
    this.height = 300,
  });

  final int followers;
  final int posts;
  final int diamonds;
  final int streak;
  final double height;

  @override
  State<GardenScene> createState() => _GardenSceneState();
}

class _GardenSceneState extends State<GardenScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 11),
  );

  @override
  void initState() {
    super.initState();
    _sway.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (streamReduceMotion(context)) {
      if (_sway.isAnimating) _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _GardenPainter(
            sway: _sway,
            animate: !streamReduceMotion(context),
            followers: widget.followers,
            posts: widget.posts,
            diamonds: widget.diamonds,
            streak: widget.streak,
          ),
        ),
      ),
    );
  }
}

class _GardenPainter extends CustomPainter {
  _GardenPainter({
    required this.sway,
    required this.animate,
    required this.followers,
    required this.posts,
    required this.diamonds,
    required this.streak,
  }) : super(repaint: sway);

  final Animation<double> sway;
  final bool animate;
  final int followers;
  final int posts;
  final int diamonds;
  final int streak;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final t = animate ? sway.value : 0.25;
    final horizon = h * 0.56;
    final rect = Offset.zero & size;

    // ---------------------------------------------------------------- sky
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            StreamPalette.night0,
            StreamPalette.night1,
            Color(0xFF0D1526),
            Color(0xFF0B111D),
          ],
          stops: [0.0, 0.42, 0.72, 1.0],
        ).createShader(rect),
    );

    // ---------------------------------------------------------------- moon (real clock)
    //
    // Placement rules, learned from a rendered screenshot of this header:
    //
    //  * The moon must stay in the UPPER-LEFT sky area, clear of the identity
    //    row drawn over it (avatar at left:20/top:18, and the display name
    //    starting around x≈0.27 of the width). A moon anywhere near the middle
    //    of the top band lands directly behind the name — the crescent then reads
    //    as a smear across the letters, which is exactly what shipped.
    //  * It must also stay above `horizon` (the hills), otherwise it sits on the
    //    grass.
    //
    // So the travel arc is compressed into the left third of the sky and the
    // vertical band is [0.10, 0.34] of the height rather than a flat 0.18 that
    // drifted into the name when the header grew to 318 px.
    final hour = DateTime.now().hour + DateTime.now().minute / 60.0;
    final moonT = (hour / 24).clamp(0.06, 0.94);
    final moonCenter = Offset(
      w * (0.09 + 0.155 * moonT),
      h * (0.13 + 0.055 * (1 - moonT)),
    );
    final moonRadius = math.min(w * 0.055, 20.0);
    canvas.drawCircle(
      moonCenter,
      moonRadius * 3.4,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                StreamPalette.moon.withValues(alpha: 0.20),
                StreamPalette.firefly.withValues(alpha: 0.05),
                Colors.transparent,
              ],
              stops: const [0.0, 0.4, 1.0],
            ).createShader(
              Rect.fromCircle(center: moonCenter, radius: moonRadius * 3.4),
            ),
    );
    canvas.drawCircle(
      moonCenter,
      moonRadius,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFBF4E2), Color(0xFFE6D7B8)],
        ).createShader(Rect.fromCircle(center: moonCenter, radius: moonRadius)),
    );
    // crescent shade (moon phase from the clock: brighter late in the night)
    canvas.drawCircle(
      moonCenter.translate(
        moonRadius * (0.28 + 0.34 * moonT),
        -moonRadius * 0.14,
      ),
      moonRadius * 0.92,
      Paint()..color = const Color(0xFF0A0F1C),
    );

    // faint stars
    final random = math.Random(11);
    for (var i = 0; i < 26; i++) {
      final star = Offset(
        random.nextDouble() * w,
        random.nextDouble() * horizon * 0.92,
      );
      canvas.drawCircle(
        star,
        0.6 + random.nextDouble() * 1.1,
        Paint()
          ..color = StreamPalette.moon.withValues(
            alpha: 0.10 + random.nextDouble() * 0.18,
          ),
      );
    }

    // ---------------------------------------------------------------- moon gate arch
    final gateCenter = Offset(w * 0.5, horizon + 2);
    final gateWidth = math.min(w * 0.30, 120.0);
    final gatePath = Path()
      ..moveTo(gateCenter.dx - gateWidth / 2, gateCenter.dy)
      ..lineTo(gateCenter.dx - gateWidth / 2, horizon - gateWidth * 0.46)
      ..arcToPoint(
        Offset(gateCenter.dx + gateWidth / 2, horizon - gateWidth * 0.46),
        radius: Radius.circular(gateWidth / 2),
        clockwise: true,
      )
      ..lineTo(gateCenter.dx + gateWidth / 2, gateCenter.dy);
    canvas.drawPath(
      gatePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = StreamPalette.paperEdge.withValues(alpha: 0.28),
    );
    // moon-light spilling through the gate
    canvas.drawPath(
      gatePath,
      Paint()
        ..shader =
            RadialGradient(
              center: const Alignment(0, -0.4),
              radius: 1.1,
              colors: [
                StreamPalette.moon.withValues(alpha: 0.10),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromLTWH(
                gateCenter.dx - gateWidth,
                horizon - gateWidth,
                gateWidth * 2,
                gateWidth,
              ),
            ),
    );

    // ---------------------------------------------------------------- distant hills
    final hills = Path()
      ..moveTo(0, horizon)
      ..quadraticBezierTo(w * 0.18, horizon - 26, w * 0.36, horizon - 8)
      ..quadraticBezierTo(w * 0.52, horizon - 30, w * 0.70, horizon - 10)
      ..quadraticBezierTo(w * 0.86, horizon - 22, w, horizon - 4)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      hills,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B1320), Color(0xFF0E1118)],
        ).createShader(Rect.fromLTWH(0, horizon - 30, w, h - horizon + 30)),
    );

    // ---------------------------------------------------------------- soil (garden bed)
    final soilTop = horizon + 2;
    final soil = Path()
      ..moveTo(-10, soilTop + 18)
      ..quadraticBezierTo(w * 0.22, soilTop - 4, w * 0.5, soilTop + 10)
      ..quadraticBezierTo(w * 0.78, soilTop + 22, w + 10, soilTop + 6)
      ..lineTo(w + 10, h + 10)
      ..lineTo(-10, h + 10)
      ..close();
    canvas.drawPath(
      soil,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF161A18), Color(0xFF0C0D0C)],
        ).createShader(Rect.fromLTWH(0, soilTop, w, h - soilTop)),
    );
    // moss rim + warm rim light
    canvas.drawPath(
      soil,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = StreamPalette.paperEdge.withValues(alpha: 0.18),
    );

    // mist
    for (var i = 0; i < 2; i++) {
      final mistY = horizon + 6 + i * 16;
      final drift = math.sin(t * math.pi * 2 + i) * 12;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.5 + drift, mistY),
          width: w * 1.4,
          height: 26,
        ),
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  StreamPalette.moon.withValues(alpha: 0.05),
                  Colors.transparent,
                ],
              ).createShader(
                Rect.fromCenter(
                  center: Offset(w * 0.5 + drift, mistY),
                  width: w * 1.4,
                  height: 26,
                ),
              ),
      );
    }

    final hasGarden = followers > 0 || posts > 0 || diamonds > 0;

    // ---------------------------------------------------------------- stepping stones (posts)
    final stoneCount = math.min(posts, 6);

    // S-curve path from the lower-left bed up to the moon gate.
    Offset stonePoint(double f) {
      final x = w * (0.24 + 0.42 * f) + math.sin(f * math.pi * 2) * w * 0.06;
      final gateX = w * 0.5;
      final y = h - 26 - f * (h * 0.32);
      return Offset(x + (gateX - x) * f * 0.35, y);
    }

    if (stoneCount > 0) {
      final path = Path()..moveTo(stonePoint(0).dx, stonePoint(0).dy);
      for (var i = 1; i <= 10; i++) {
        final point = stonePoint(i / 10);
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = StreamPalette.paperEdge.withValues(alpha: 0.16),
      );

      for (var i = 0; i < stoneCount; i++) {
        final f = (i + 1) / (stoneCount + 1);
        // Stones zig-zag left/right of the path so they read as separate steps.
        final base = stonePoint(f);
        final point = base.translate((i.isEven ? -1 : 1) * w * 0.045, 0);
        final s = 8.0 + 4.0 * (1 - f);
        final stoneRect = Rect.fromCenter(
          center: point,
          width: s * 2.7,
          height: s * 1.15,
        );
        canvas.drawOval(
          stoneRect.translate(0, 2.5),
          Paint()..color = Colors.black.withValues(alpha: 0.32),
        );
        canvas.drawOval(
          stoneRect,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF6A6E68), Color(0xFF3B403E)],
            ).createShader(stoneRect),
        );
        canvas.drawOval(
          stoneRect.deflate(0.8),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9
            ..color = StreamPalette.paperEdge.withValues(alpha: 0.42),
        );
        canvas.drawCircle(
          Offset(point.dx - s * 0.55, point.dy + s * 0.12),
          s * 0.20,
          Paint()..color = DnkColors.jade.withValues(alpha: 0.30),
        );
      }
    }

    // ---------------------------------------------------------------- flowers (followers)
    final flowerCount = math.min(followers, 12);
    if (flowerCount > 0) {
      for (var i = 0; i < flowerCount; i++) {
        final row = i.isEven ? 0 : 1;
        final slots = (flowerCount / 2).ceil();
        final slot = (i ~/ 2 + 1) / (slots + 1);
        final baseX = row == 0
            ? w * (0.04 + 0.30 * slot)
            : w * (0.66 + 0.30 * slot);
        final baseY = h - 30 - (i % 3) * 7 - row * 4;
        final swayX = math.sin(t * math.pi * 2 + i * 1.7) * 2.2;
        final stemHeight = 9.0 + (i % 3) * 3;
        final head = Offset(baseX + swayX, baseY - stemHeight);
        canvas.drawLine(
          Offset(baseX, baseY),
          head,
          Paint()
            ..strokeWidth = 0.9
            ..color = DnkColors.jade.withValues(alpha: 0.35),
        );
        final glow = 0.30 + 0.22 * (0.5 + 0.5 * math.sin(t * math.pi * 2 + i));
        canvas.drawCircle(
          head,
          7,
          Paint()
            ..shader = RadialGradient(
              colors: [
                StreamPalette.firefly.withValues(alpha: glow),
                Colors.transparent,
              ],
            ).createShader(Rect.fromCircle(center: head, radius: 7)),
        );
        final petal = Paint()
          ..color = Color.lerp(
            DnkColors.lotus,
            StreamPalette.firefly,
            (i % 3) / 2,
          )!.withValues(alpha: 0.88);
        for (var p = 0; p < 5; p++) {
          final angle = p * math.pi * 2 / 5 + t * 0.4;
          canvas.drawCircle(
            head + Offset(math.cos(angle), math.sin(angle)) * 2.4,
            1.7,
            petal,
          );
        }
        canvas.drawCircle(head, 1.4, Paint()..color = StreamPalette.paper);
      }
    }

    // ---------------------------------------------------------------- lanterns (diamonds)
    final lanternCount = diamonds <= 0 ? 0 : math.min(5, 1 + diamonds ~/ 200);
    if (lanternCount > 0) {
      for (var i = 0; i < lanternCount; i++) {
        final f = lanternCount == 1 ? 0.5 : i / (lanternCount - 1);
        final swing = math.sin(t * math.pi * 2 + i * 1.1) * 3.2;
        final anchor = Offset(w * (0.14 + 0.72 * f), h * 0.10);
        final bodyCenter = anchor.translate(swing, h * 0.13 + i * 5);
        canvas.drawLine(
          anchor,
          bodyCenter.translate(0, -7),
          Paint()
            ..strokeWidth = 0.8
            ..color = StreamPalette.paperEdge.withValues(alpha: 0.35),
        );
        final body = RRect.fromRectAndRadius(
          Rect.fromCenter(center: bodyCenter, width: 13, height: 17),
          const Radius.circular(6),
        );
        canvas.drawRRect(
          body.inflate(7),
          Paint()
            ..shader = RadialGradient(
              colors: [
                StreamPalette.firefly.withValues(alpha: 0.22),
                Colors.transparent,
              ],
            ).createShader(body.inflate(7).outerRect),
        );
        canvas.drawRRect(
          body,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFF3DEC0), Color(0xFFC98A48)],
            ).createShader(body.outerRect),
        );
        canvas.drawRRect(
          body,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8
            ..color = DnkColors.goldDeep.withValues(alpha: 0.8),
        );
        canvas.drawCircle(
          bodyCenter,
          2,
          Paint()..color = const Color(0xFFFFC97A),
        );
      }
    }

    // ---------------------------------------------------------------- streak dashes (lit path)
    final litCount = math.min(streak, 7);
    if (litCount > 0 && stoneCount > 0) {
      for (var i = 0; i < litCount; i++) {
        final f = (i + 0.5) / (litCount + 0.5);
        final point = stonePoint(f.clamp(0.04, 0.96)).translate(9, 8);
        final pulse = 0.55 + 0.45 * (0.5 + 0.5 * math.sin(t * math.pi * 2 + i));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: point, width: 9, height: 2.4),
            const Radius.circular(2),
          ),
          Paint()
            ..color = StreamPalette.firefly.withValues(alpha: 0.75 * pulse),
        );
      }
    }

    // ---------------------------------------------------------------- empty plot details
    if (!hasGarden) {
      // bare branch + unlit lantern on the right, over the quiet soil
      final branchStart = Offset(w * 0.56, h * 0.36);
      final branchEnd = Offset(w * 0.84, h * 0.28);
      canvas.drawLine(
        branchStart,
        branchEnd,
        Paint()
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF3A2C20),
      );
      canvas.drawLine(
        branchStart,
        branchStart.translate(-18, 8),
        Paint()
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF33261C),
      );
      final lanternCenter = branchEnd.translate(2, 18);
      canvas.drawLine(
        branchEnd,
        lanternCenter.translate(0, -8),
        Paint()
          ..strokeWidth = 0.9
          ..color = StreamPalette.paperEdge.withValues(alpha: 0.45),
      );
      final body = RRect.fromRectAndRadius(
        Rect.fromCenter(center: lanternCenter, width: 14, height: 19),
        const Radius.circular(7),
      );
      canvas.drawRRect(
        body.inflate(9),
        Paint()
          ..shader = RadialGradient(
            colors: [
              StreamPalette.firefly.withValues(alpha: 0.08),
              Colors.transparent,
            ],
          ).createShader(body.inflate(9).outerRect),
      );
      canvas.drawRRect(
        body,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF5A5348), Color(0xFF2E2C27)],
          ).createShader(body.outerRect),
      );
      canvas.drawRRect(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = StreamPalette.paperEdge.withValues(alpha: 0.35),
      );
      // dashed unlit path toward the gate
      final dashPaint = Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = StreamPalette.paperEdge.withValues(alpha: 0.34);
      for (var i = 0; i < 8; i++) {
        final f = i / 8;
        final p1 = Offset(
          w * (0.26 + 0.20 * f) + math.sin(f * 3) * 8,
          h * (0.94 - 0.30 * f),
        );
        final p2 = p1.translate(7, -5);
        canvas.drawLine(p1, p2, dashPaint);
      }
      // a single seed sprout, the only living thing in the empty plot
      final seed = Offset(w * 0.30, h * 0.86);
      canvas.drawLine(
        seed,
        seed.translate(1, -7),
        Paint()
          ..strokeWidth = 1
          ..color = DnkColors.jade.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        seed.translate(3, -8),
        2,
        Paint()..color = DnkColors.jade.withValues(alpha: 0.55),
      );
    }

    // ---------------------------------------------------------------- fireflies
    for (var i = 0; i < 7; i++) {
      final phase = i * 1.37;
      final x =
          w * (0.12 + 0.76 * ((i * 0.137 + 0.08) % 1)) +
          math.sin(t * math.pi * 2 + phase) * 10;
      final y =
          h * (0.34 + 0.42 * ((i * 0.23 + 0.12) % 1)) +
          math.cos(t * math.pi * 2 * 0.7 + phase) * 8;
      final twinkle =
          0.3 + 0.7 * (0.5 + 0.5 * math.sin(t * math.pi * 2 + phase));
      canvas.drawCircle(
        Offset(x, y),
        7,
        Paint()
          ..shader = RadialGradient(
            colors: [
              StreamPalette.firefly.withValues(alpha: 0.16 * twinkle),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset(x, y), radius: 7)),
      );
      canvas.drawCircle(
        Offset(x, y),
        1.2,
        Paint()..color = StreamPalette.firefly.withValues(alpha: 0.8 * twinkle),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GardenPainter oldDelegate) =>
      oldDelegate.followers != followers ||
      oldDelegate.posts != posts ||
      oldDelegate.diamonds != diamonds ||
      oldDelegate.streak != streak ||
      oldDelegate.animate != animate;
}
