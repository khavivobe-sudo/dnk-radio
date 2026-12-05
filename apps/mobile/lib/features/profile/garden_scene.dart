import 'dart:math' as math;
import 'dart:ui' as ui;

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
    this.living = true,
    this.fixedSeconds,
  });

  final int followers;
  final int posts;
  final int diamonds;
  final int streak;
  final double height;

  /// Paint the living night scene (tree, swing, stream, shooting stars).
  /// alse keeps the original quiet garden backdrop.
  final bool living;

  /// Freezes the scene at this second (tests / golden review only).
  final double? fixedSeconds;

  @override
  State<GardenScene> createState() => _GardenSceneState();
}

class _GardenSceneState extends State<GardenScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 36),
  );
  final _LivingCache _cache = _LivingCache();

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
          painter: widget.living ? _LivingPainter(time: _sway, cache: _cache, animate: !streamReduceMotion(context), fixed: widget.fixedSeconds) : null,
          foregroundPainter: _GardenPainter(
            backdrop: !widget.living,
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
    required this.backdrop,
    required this.sway,
    required this.animate,
    required this.followers,
    required this.posts,
    required this.diamonds,
    required this.streak,
  }) : super(repaint: sway);

  final bool backdrop;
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
    // sway spans 36 s; x3 keeps the original ~12 s flower feel and loops.
    final t = animate ? (sway.value * 3) % 1 : 0.25;
    final horizon = h * 0.56;
    final rect = Offset.zero & size;

    if (backdrop) {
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
    if (!hasGarden && backdrop) {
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

    if (backdrop) {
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
  }

  @override
  bool shouldRepaint(covariant _GardenPainter oldDelegate) =>
      oldDelegate.followers != followers ||
      oldDelegate.posts != posts ||
      oldDelegate.diamonds != diamonds ||
      oldDelegate.streak != streak ||
      oldDelegate.animate != animate ||
      oldDelegate.backdrop != backdrop;
}




// =============================================================================
// Living night scene: sky · shooting stars · hills · ancient tree · swing girl ·
// stream · fireflies. Two cached `Picture`s hold the static layers (sky, land);
// only stars, canopy, water, swing and fireflies are repainted per frame.
// All motion is a function of seconds on a 36 s loop, and every frequency is an
// integer count of cycles per loop, so the animation wraps seamlessly.
// =============================================================================

const double _loop = 36.0;
const double _tau = math.pi * 2;

/// Shooting star start times (s) inside the 36 s loop: first star at 1.0 s,
/// then graceful gaps of 4.5-5.2 s so viewers always spot shooting stars.
const List<double> _shootStarts = [1.0, 5.5, 10.2, 15.0, 19.8, 24.8, 30.0];
const double _shootDur = 1.60;

class _LivingCache {
  Size? size;
  ui.Picture? sky;
  ui.Picture? land;
}

class _Blob {
  const _Blob(this.x, this.y, this.r, this.layer, this.phase);
  final double x, y, r, phase;
  final int layer;
}

final List<_Blob> _blobs = () {
  final r = math.Random(5);
  final out = <_Blob>[];
  for (var layer = 0; layer < 3; layer++) {
    for (var i = 0; i < 26; i++) {
      final a = r.nextDouble() * _tau;
      final d = math.sqrt(r.nextDouble()) * (1.0 - layer * 0.12);
      out.add(
        _Blob(
          math.cos(a) * d,
          math.sin(a) * d * (a > math.pi ? 0.9 : 1.0),
          0.6 + r.nextDouble() * 0.7,
          layer,
          r.nextDouble() * _tau,
        ),
      );
    }
  }
  return out;
}();

class _Fly {
  const _Fly(
    this.bx,
    this.by,
    this.ax,
    this.ay,
    this.kx,
    this.ky,
    this.kp,
    this.phase,
    this.size,
    this.hue,
  );
  final double bx, by, ax, ay, phase, size, hue;
  final int kx, ky, kp;
}

/// Fractions of width/height. 58 flies, deterministic.
final List<_Fly> _flies = () {
  final r = math.Random(7);
  final out = <_Fly>[];
  for (var i = 0; i < 58; i++) {
    double bx, by, ax, ay;
    final g = i % 10;
    if (g < 3) {
      // orbit the swing
      bx = 0.58 + (r.nextDouble() - 0.5) * 0.30;
      by = 0.52 + (r.nextDouble() - 0.5) * 0.26;
      ax = 0.05 + r.nextDouble() * 0.04;
      ay = 0.03 + r.nextDouble() * 0.03;
    } else if (g < 6) {
      // over the stream + banks
      bx = 0.10 + r.nextDouble() * 0.38;
      by = 0.68 + r.nextDouble() * 0.20;
      ax = 0.04 + r.nextDouble() * 0.05;
      ay = 0.02 + r.nextDouble() * 0.02;
    } else if (g < 8) {
      // around the old tree
      bx = 0.62 + r.nextDouble() * 0.34;
      by = 0.20 + r.nextDouble() * 0.50;
      ax = 0.04 + r.nextDouble() * 0.04;
      ay = 0.03 + r.nextDouble() * 0.04;
    } else {
      bx = 0.04 + r.nextDouble() * 0.92;
      by = 0.38 + r.nextDouble() * 0.46;
      ax = 0.05 + r.nextDouble() * 0.06;
      ay = 0.03 + r.nextDouble() * 0.04;
    }
    out.add(
      _Fly(
        bx,
        by,
        ax,
        ay,
        2 + r.nextInt(6),
        2 + r.nextInt(5),
        4 + r.nextInt(7),
        r.nextDouble() * _tau,
        0.8 + r.nextDouble() * 0.9,
        r.nextDouble(),
      ),
    );
  }
  return out;
}();

class _LivingPainter extends CustomPainter {
  _LivingPainter({
    required this.time,
    required this.cache,
    required this.animate,
    this.fixed,
  }) : super(repaint: time);

  final Animation<double> time;
  final _LivingCache cache;
  final bool animate;
  final double? fixed;

  // ---- geometry (fractions) -------------------------------------------------
  static const double _pivotX = 0.575, _pivotY = 0.395, _ropeLen = 0.30;

  Offset _p(Size s, double fx, double fy) => Offset(s.width * fx, s.height * fy);

  /// Stream edges, top (u=0) to bottom (u=1).
  Offset _edgeL(Size s, double u) => Offset(
    s.width * (0.40 - 0.46 * u - 0.10 * math.sin(u * math.pi)),
    s.height * (0.66 + 0.26 * u),
  );
  Offset _edgeR(Size s, double u) => Offset(
    s.width * (0.47 - 0.15 * u + 0.03 * math.sin(u * math.pi * 1.4)),
    s.height * (0.66 + 0.26 * u),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (cache.size != size) {
      cache.size = size;
      cache.sky = _recordSky(size);
      cache.land = _recordLand(size);
    }
    final s = fixed ?? (animate ? time.value * _loop : 1.2);
    canvas.drawPicture(cache.sky!);
    _stars(canvas, size, s);
    canvas.drawPicture(cache.land!);
    _water(canvas, size, s);
    _canopy(canvas, size, s);
    if (animate || fixed != null) _shooting(canvas, size, s);
    _swing(canvas, size, s);
    _fireflies(canvas, size, s);
    _petals(canvas, size, s);
  }

  @override
  bool shouldRepaint(covariant _LivingPainter old) =>
      old.animate != animate || old.fixed != fixed;

  // ------------------------------------------------------------------ sky
  ui.Picture _recordSky(Size size) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    c.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0A0B24),
            Color(0xFF1A1550),
            Color(0xFF3A2A6E),
            Color(0xFF51397F),
          ],
          stops: [0.0, 0.34, 0.62, 0.78],
        ).createShader(rect),
    );
    // violet horizon haze
    c.drawRect(
      Rect.fromLTWH(0, h * 0.40, w, h * 0.32),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFF8E5FA8).withValues(alpha: 0.28),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.40, w, h * 0.32)),
    );
    // moon (clock-based phase, kept in the upper-left sky as before)
    final now = DateTime.now();
    final moonT = ((now.hour + now.minute / 60.0) / 24).clamp(0.06, 0.94);
    final mc = Offset(w * (0.09 + 0.155 * moonT), h * (0.12 + 0.045 * (1 - moonT)));
    final mr = math.min(w * 0.055, 20.0);
    c.drawCircle(
      mc,
      mr * 4.2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            StreamPalette.moon.withValues(alpha: 0.28),
            const Color(0xFFB9A8FF).withValues(alpha: 0.07),
            Colors.transparent,
          ],
          stops: const [0.0, 0.4, 1.0],
        ).createShader(Rect.fromCircle(center: mc, radius: mr * 4.2)),
    );
    c.drawCircle(
      mc,
      mr,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFFF8E6), Color(0xFFE6D7B8)],
        ).createShader(Rect.fromCircle(center: mc, radius: mr)),
    );
    c.drawCircle(
      mc.translate(mr * (0.28 + 0.34 * moonT), -mr * 0.14),
      mr * 0.92,
      Paint()..color = const Color(0xFF14123A),
    );
    return rec.endRecording();
  }


  // ------------------------------------------------------------------ land
  ui.Picture _recordLand(Size size) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = size.width, h = size.height;

    // far hills + rim light
    final far = Path()
      ..moveTo(0, h * 0.64)
      ..cubicTo(w * 0.12, h * 0.56, w * 0.25, h * 0.60, w * 0.38, h * 0.62)
      ..cubicTo(w * 0.52, h * 0.64, w * 0.60, h * 0.55, w * 0.78, h * 0.58)
      ..cubicTo(w * 0.90, h * 0.60, w * 0.96, h * 0.57, w, h * 0.58)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      far,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A2150), Color(0xFF181638)],
        ).createShader(Rect.fromLTWH(0, h * 0.5, w, h * 0.5)),
    );
    c.drawPath(
      far,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = const Color(0xFFC7B2F2).withValues(alpha: 0.38),
    );
    // tiny distant tree line
    final tl = Paint()..color = const Color(0xFF1B1840);
    final tr = math.Random(3);
    for (var i = 0; i < 26; i++) {
      final x = w * (0.02 + 0.5 * i / 26 + tr.nextDouble() * 0.01);
      final y = h * (0.62 - 0.03 * math.sin(i * 0.5).abs());
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: 6 + tr.nextDouble() * 7, height: 14 + tr.nextDouble() * 10),
        tl,
      );
    }

    // near ground
    final ground = Path()
      ..moveTo(0, h * 0.70)
      ..cubicTo(w * 0.15, h * 0.67, w * 0.32, h * 0.72, w * 0.46, h * 0.735)
      ..cubicTo(w * 0.60, h * 0.76, w * 0.72, h * 0.775, w * 0.86, h * 0.78)
      ..cubicTo(w * 0.94, h * 0.785, w, h * 0.77, w, h * 0.76)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      ground,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1C1B3E), Color(0xFF0E0E22), Color(0xFF080815)],
        ).createShader(Rect.fromLTWH(0, h * 0.66, w, h * 0.34)),
    );
    c.drawPath(
      ground,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFFB9A8E8).withValues(alpha: 0.30),
    );

    // stream bed + banks
    final bed = Path()..moveTo(_edgeL(size, 0).dx, _edgeL(size, 0).dy);
    for (var i = 1; i <= 16; i++) {
      final p = _edgeL(size, i / 16);
      bed.lineTo(p.dx, p.dy);
    }
    for (var i = 16; i >= 0; i--) {
      final p = _edgeR(size, i / 16);
      bed.lineTo(p.dx, p.dy);
    }
    bed.close();
    c.drawPath(
      bed.shift(const Offset(0, -1.5)),
      Paint()..color = const Color(0xFF05060F).withValues(alpha: 0.9),
    );
    final wr = Rect.fromLTWH(0, h * 0.72, w * 0.5, h * 0.3);
    c.drawPath(
      bed,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3F4F93), Color(0xFF1C3A6C), Color(0xFF0D2347)],
        ).createShader(wr),
    );
    // bank rim light
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = const Color(0xFFBFD6FF).withValues(alpha: 0.35);
    final rimL = Path()..moveTo(_edgeL(size, 0).dx, _edgeL(size, 0).dy);
    final rimR = Path()..moveTo(_edgeR(size, 0).dx, _edgeR(size, 0).dy);
    for (var i = 1; i <= 16; i++) {
      rimL.lineTo(_edgeL(size, i / 16).dx, _edgeL(size, i / 16).dy);
      rimR.lineTo(_edgeR(size, i / 16).dx, _edgeR(size, i / 16).dy);
    }
    c.drawPath(rimL, rimPaint);
    c.drawPath(rimR, rimPaint);

    // smooth stones on banks
    final st = math.Random(9);
    for (var i = 0; i < 9; i++) {
      final u = 0.12 + st.nextDouble() * 0.8;
      final onRight = i.isEven;
      final e = onRight ? _edgeR(size, u) : _edgeL(size, u);
      final off = onRight ? 4.0 + st.nextDouble() * 8 : -(2.0 + st.nextDouble() * 6);
      final rc = Rect.fromCenter(
        center: e.translate(off, 2),
        width: 8 + st.nextDouble() * 12,
        height: 4 + st.nextDouble() * 5,
      );
      c.drawOval(
        rc,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF7A7AA8), Color(0xFF26264A)],
          ).createShader(rc),
      );
      c.drawArc(rc.deflate(0.6), math.pi, math.pi * 0.8, false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8
            ..color = const Color(0xFFD7DCFF).withValues(alpha: 0.35));
    }
    // reeds on the right bank
    final rd = math.Random(21);
    final reed = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1
      ..color = const Color(0xFF2B3F4C);
    for (var i = 0; i < 26; i++) {
      final u = 0.05 + rd.nextDouble() * 0.7;
      final e = _edgeR(size, u).translate(3 + rd.nextDouble() * 12, 3);
      final hh = 12 + rd.nextDouble() * 20;
      final lean = (rd.nextDouble() - 0.4) * 7;
      c.drawLine(e, e.translate(lean, -hh), reed);
      if (i % 4 == 0) {
        c.drawLine(
          e.translate(lean, -hh),
          e.translate(lean, -hh - 5),
          Paint()
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFF5B4B3A),
        );
      }
    }
    // grass tufts along the ground
    for (var i = 0; i < 40; i++) {
      final x = rd.nextDouble() * w;
      final y = h * (0.76 + rd.nextDouble() * 0.08);
      if (x < w * 0.50 && y > h * 0.74) continue;
      for (var k = -1; k <= 1; k++) {
        c.drawLine(Offset(x, y), Offset(x + k * 2.2, y - 4 - rd.nextDouble() * 4), reed);
      }
    }

    _tree(c, size);
    return rec.endRecording();
  }

  void _tree(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final bark = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF3C2E4E), Color(0xFF1E1830), Color(0xFF0F0C1C)],
      ).createShader(Rect.fromLTWH(w * 0.66, h * 0.3, w * 0.28, h * 0.55));
    // thick gnarled trunk with root flare
    final trunk = Path()
      ..moveTo(w * 0.69, h * 0.865)
      ..cubicTo(w * 0.725, h * 0.83, w * 0.735, h * 0.79, w * 0.74, h * 0.74)
      ..cubicTo(w * 0.745, h * 0.62, w * 0.725, h * 0.52, w * 0.745, h * 0.40)
      ..lineTo(w * 0.84, h * 0.40)
      ..cubicTo(w * 0.855, h * 0.52, w * 0.835, h * 0.64, w * 0.845, h * 0.74)
      ..cubicTo(w * 0.85, h * 0.80, w * 0.87, h * 0.84, w * 0.93, h * 0.875)
      ..cubicTo(w * 0.87, h * 0.865, w * 0.84, h * 0.855, w * 0.80, h * 0.862)
      ..cubicTo(w * 0.76, h * 0.87, w * 0.72, h * 0.875, w * 0.69, h * 0.865)
      ..close();
    c.drawPath(trunk, bark);
    // main swing branch curving left, with a knot
    final br = Path()
      ..moveTo(w * 0.75, h * 0.435)
      ..cubicTo(w * 0.70, h * 0.405, w * 0.64, h * 0.385, w * 0.54, h * 0.375)
      ..lineTo(w * 0.535, h * 0.395)
      ..cubicTo(w * 0.64, h * 0.405, w * 0.70, h * 0.44, w * 0.75, h * 0.49)
      ..close();
    c.drawPath(br, bark);
    // second branch to the right + a small upward one
    final br2 = Path()
      ..moveTo(w * 0.83, h * 0.46)
      ..cubicTo(w * 0.88, h * 0.43, w * 0.93, h * 0.38, w * 0.97, h * 0.30)
      ..lineTo(w * 0.985, h * 0.315)
      ..cubicTo(w * 0.94, h * 0.40, w * 0.89, h * 0.46, w * 0.83, h * 0.52)
      ..close();
    c.drawPath(br2, bark);
    // moonlit rim on the left edge of trunk + branch top
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.3
      ..color = const Color(0xFFC9B6FF).withValues(alpha: 0.45);
    c.drawPath(
      Path()
        ..moveTo(w * 0.70, h * 0.86)
        ..cubicTo(w * 0.725, h * 0.82, w * 0.735, h * 0.79, w * 0.74, h * 0.74)
        ..cubicTo(w * 0.745, h * 0.62, w * 0.725, h * 0.52, w * 0.745, h * 0.44),
      rim,
    );
    c.drawPath(
      Path()
        ..moveTo(w * 0.745, h * 0.43)
        ..cubicTo(w * 0.70, h * 0.40, w * 0.64, h * 0.38, w * 0.54, h * 0.373),
      rim,
    );
    // bark furrows
    final fr = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF080612).withValues(alpha: 0.7);
    final r = math.Random(14);
    for (var i = 0; i < 12; i++) {
      final x = w * (0.755 + r.nextDouble() * 0.075);
      final y0 = h * (0.46 + r.nextDouble() * 0.28);
      c.drawPath(
        Path()
          ..moveTo(x, y0)
          ..cubicTo(x - 3, y0 + 14, x + 3, y0 + 26, x - 1, y0 + 44 + r.nextDouble() * 20),
        fr,
      );
    }
    // knot hollow
    c.drawOval(Rect.fromCenter(center: Offset(w * 0.79, h * 0.62), width: 16, height: 24),
        Paint()..color = const Color(0xFF05040C));
    // moss on roots
    c.drawOval(Rect.fromCenter(center: Offset(w * 0.72, h * 0.855), width: 30, height: 6),
        Paint()..color = const Color(0xFF2E5A55).withValues(alpha: 0.5));
  }

  // ------------------------------------------------------------------ stars
  void _stars(Canvas canvas, Size size, double s) {
    final r = math.Random(11);
    final p = Paint();
    for (var i = 0; i < 70; i++) {
      final x = r.nextDouble() * size.width;
      final y = r.nextDouble() * size.height * 0.60;
      final rad = 0.5 + r.nextDouble() * 1.1;
      final base = 0.25 + r.nextDouble() * 0.35;
      final k = 2 + r.nextInt(8);
      final ph = r.nextDouble() * _tau;
      final tw = 0.5 + 0.5 * math.sin(s / _loop * _tau * k * 2 + ph);
      final a = base * (0.35 + 0.65 * tw);
      p.color = Color.lerp(const Color(0xFFDDE4FF), const Color(0xFFFFE9C2), (i % 5) / 4)!
          .withValues(alpha: a.clamp(0.0, 1.0));
      canvas.drawCircle(Offset(x, y), rad, p);
      if (rad > 1.2 && tw > 0.7) {
        p.strokeWidth = 0.6;
        canvas.drawLine(Offset(x - 3, y), Offset(x + 3, y), p);
        canvas.drawLine(Offset(x, y - 3), Offset(x, y + 3), p);
      }
    }
  }

  void _shooting(Canvas canvas, Size size, double s) {
    for (var e = 0; e < _shootStarts.length; e++) {
      var base = s - _shootStarts[e];
      if (base < -_loop + 3) base += _loop;
      if (base < -0.3 || base > _shootDur + 0.6) continue;
      final r = math.Random(100 + e);
      final start = Offset(
        size.width * (0.54 + 0.36 * r.nextDouble()),
        size.height * (0.16 + 0.12 * r.nextDouble()),
      );
      final ang = math.pi * (0.83 + 0.05 * r.nextDouble());
      for (var comp = 0; comp < (e.isOdd ? 2 : 1); comp++) {
        final k = comp == 0 ? 1.0 : 0.55;
        final u = (base - comp * 0.18) / _shootDur;
        if (u < 0 || u > 1.5) continue;
        final st = comp == 0 ? start : start.translate(-34, 26);
        final dir = Offset(math.cos(ang + comp * 0.04), math.sin(ang + comp * 0.04));
        final travel = size.width * 0.62 * k;
        final uc = u.clamp(0.0, 1.0);
        final ease = 1 - math.pow(1 - uc, 1.8).toDouble();
        final head = st + dir * (travel * ease);
        final a = (u < 0.1 ? u / 0.1 : (u > 1 ? (1.5 - u) / 0.5 : 1.0 - 0.25 * u)).clamp(0.0, 1.0);
        final tailLen = (170.0 * k) * (0.35 + 0.65 * math.min(1.0, uc * 3));
        final tail = head - dir * tailLen;
        const gold = Color(0xFFFFE9A8);
        for (final spec in const [
          [7.0, 0.22],
          [3.2, 0.55],
          [1.6, 1.0],
        ]) {
          canvas.drawLine(
            tail,
            head,
            Paint()
              ..strokeCap = StrokeCap.round
              ..strokeWidth = spec[0] * k
              ..shader = ui.Gradient.linear(
                tail,
                head,
                [
                  Colors.transparent,
                  const Color(0xFF8FA6FF).withValues(alpha: a * spec[1] * 0.25),
                  const Color(0xFFCFD8FF).withValues(alpha: a * spec[1] * 0.6),
                  Colors.white.withValues(alpha: a * spec[1]),
                ],
                const [0.0, 0.45, 0.8, 1.0],
              ),
          );
        }
        canvas.drawCircle(
          head,
          16 * k,
          Paint()
            ..shader = ui.Gradient.radial(head, 16 * k, [
              gold.withValues(alpha: 0.75 * a),
              const Color(0xFFFFFFFF).withValues(alpha: 0.18 * a),
              Colors.transparent,
            ], const [0.0, 0.35, 1.0]),
        );
        canvas.drawCircle(head, 3.0 * k, Paint()..color = Colors.white.withValues(alpha: a));
        if (u < 0.22) {
          final fl = 1 - u / 0.22;
          canvas.drawCircle(
            st,
            62 * k,
            Paint()
              ..shader = ui.Gradient.radial(st, 62 * k, [
                Colors.white.withValues(alpha: 0.6 * fl),
                const Color(0xFFCFD8FF).withValues(alpha: 0.25 * fl),
                Colors.transparent,
              ], const [0.0, 0.3, 1.0]),
          );
        }
      }
    }
  }
  // ------------------------------------------------------------------ canopy
  void _canopy(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final cx = w * 0.78, cy = h * 0.21;
    final rx = w * 0.36, ry = h * 0.17;
    const colors = [Color(0xFF14183A), Color(0xFF1B2A4A), Color(0xFF25405A)];
    final p = Paint();
    for (final b in _blobs) {
      final sway = math.sin(s / _loop * _tau * 6 + b.phase) * (1.6 + b.layer * 0.6);
      final sy = math.cos(s / _loop * _tau * 4 + b.phase) * 1.0;
      final c = Offset(cx + b.x * rx + sway, cy + b.y * ry + sy + b.layer * 5);
      final rad = (0.075 * w) * b.r * (1.0 - b.layer * 0.10);
      p.color = colors[b.layer];
      canvas.drawCircle(c, rad, p);
      if (b.layer == 2 && b.y < 0.1) {
        // moonlit top edge of the front leaves
        p.color = const Color(0xFFA9B8F0).withValues(alpha: 0.20);
        canvas.drawCircle(c.translate(-rad * 0.28, -rad * 0.32), rad * 0.45, p);
      }
    }
    // hanging vines
    final vine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF284A55).withValues(alpha: 0.9);
    final leaf = Paint()..color = const Color(0xFF3B6E6A).withValues(alpha: 0.85);
    final r = math.Random(33);
    for (var i = 0; i < 9; i++) {
      final x = cx - rx * 0.85 + rx * 1.7 * (i / 8) + r.nextDouble() * 6;
      final y0 = cy + ry * (0.55 + r.nextDouble() * 0.35);
      final len = 26 + r.nextDouble() * 38;
      final sw = math.sin(s / _loop * _tau * 5 + i) * 4;
      final path = Path()
        ..moveTo(x, y0)
        ..quadraticBezierTo(x + sw * 0.4, y0 + len * 0.5, x + sw, y0 + len);
      canvas.drawPath(path, vine);
      for (var k = 1; k <= 3; k++) {
        final f = k / 3.4;
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x + sw * f * f, y0 + len * f), width: 4, height: 7),
          leaf,
        );
      }
    }
    // soft fireflies-lit underside of the canopy
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx - rx * 0.2, cy + ry * 0.9), width: rx * 1.8, height: 30),
      Paint()
        ..shader = ui.Gradient.radial(Offset(cx - rx * 0.2, cy + ry * 0.9), rx * 0.9, [
          const Color(0xFFFFE16B).withValues(alpha: 0.10),
          Colors.transparent,
        ]),
    );
  }

  // ------------------------------------------------------------------ water
  void _water(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop;
    // flowing highlight bands
    for (var i = 0; i < 12; i++) {
      final u = ((ph * 3 + i / 12) % 1.0);
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final width = rr.dx - l.dx;
      final lane = 0.2 + 0.6 * ((i * 0.37) % 1.0);
      final center = Offset(l.dx + width * lane, l.dy);
      final a = math.sin(u * math.pi) * 0.45;
      final rect = Rect.fromCenter(center: center, width: width * 0.45, height: 2.0 + u * 2.5);
      canvas.drawOval(rect, Paint()..color = const Color(0xFFBFD8FF).withValues(alpha: a));
    }
    // moon / star shimmer reflections
    for (var i = 0; i < 28; i++) {
      final u = 0.06 + 0.9 * ((i * 0.173) % 1.0);
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final x = l.dx + (rr.dx - l.dx) * (0.15 + 0.7 * ((i * 0.311) % 1.0));
      final tw = 0.5 + 0.5 * math.sin(ph * _tau * (3 + i % 5) + i);
      final isGold = i % 3 == 0;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, l.dy), width: 3 + tw * 5, height: 1.2),
        Paint()
          ..color = (isGold ? const Color(0xFFFFE9A8) : Colors.white)
              .withValues(alpha: 0.15 + 0.45 * tw),
      );
    }
    // moon reflection column (broken)
    final mcx = size.width * 0.20;
    for (var i = 0; i < 9; i++) {
      final u = 0.30 + i * 0.07;
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final wob = math.sin(ph * _tau * 5 + i * 1.3) * 6;
      final x = (l.dx + rr.dx) / 2 + wob;
      if (x < l.dx || x > rr.dx) continue;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, l.dy), width: 18 - i * 1.5, height: 1.8),
        Paint()..color = const Color(0xFFFFF3D0).withValues(alpha: 0.35 - i * 0.04),
      );
    }
    // ripples
    for (var i = 0; i < 3; i++) {
      final k = (ph * 4 + i / 3) % 1.0;
      final u = 0.35 + i * 0.22;
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final c = Offset(l.dx + (rr.dx - l.dx) * (0.3 + 0.2 * i), l.dy);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: 4 + k * 26, height: 1.5 + k * 7),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = const Color(0xFFD6E6FF).withValues(alpha: 0.5 * (1 - k)),
      );
    }
    // water edge glow from the swing-side fireflies is added in _fireflies
    mcx.isNaN;
    h.isNaN;
    w.isNaN;
  }

  // ------------------------------------------------------------------ swing
  void _swing(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final phase = s / 3.6 * _tau; // 10 swings per loop
    // easing: pendulum slows at the extremes (sin), slight asymmetric push
    final theta = 0.30 * math.sin(phase) + 0.015 * math.sin(phase * 2);
    final omega = 0.30 * math.cos(phase); // normalised velocity
    final pivot = _p(size, _pivotX, _pivotY);
    final len = h * _ropeLen;

    // warm glow around the swinger
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(theta);
    final seat = Offset(0, len);
    canvas.drawCircle(
      seat.translate(-4, -26),
      70,
      Paint()
        ..shader = ui.Gradient.radial(seat.translate(-4, -26), 70, [
          const Color(0xFFFFD98A).withValues(alpha: 0.13),
          Colors.transparent,
        ]),
    );
    // ropes
    final rope = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFB9A07A);
    canvas.drawLine(const Offset(-16, 0), seat.translate(-16, 0), rope);
    canvas.drawLine(const Offset(16, 0), seat.translate(16, 0), rope);
    // rope knots on the branch
    final knot = Paint()..color = const Color(0xFF8A7050);
    canvas.drawCircle(const Offset(-16, 0), 2.2, knot);
    canvas.drawCircle(const Offset(16, 0), 2.2, knot);

    // girl (drawn in swing frame, origin = seat top-centre)
    canvas.save();
    canvas.translate(seat.dx, seat.dy);
    canvas.scale(1.32);
    _girl(canvas, s, phase, theta, omega);
    canvas.restore();

    // seat board (in front of the dress)
    final board = RRect.fromRectAndRadius(
      Rect.fromCenter(center: seat.translate(0, 3), width: 42, height: 5),
      const Radius.circular(2),
    );
    canvas.drawRRect(board, Paint()..color = const Color(0xFF6A4630));
    canvas.drawLine(
      seat.translate(-19, 1.2),
      seat.translate(19, 1.2),
      Paint()
        ..strokeWidth = 0.8
        ..color = const Color(0xFFFFD9A0).withValues(alpha: 0.55),
    );
    canvas.restore();
    // pivot flare on branch
    canvas.drawCircle(pivot.translate(0, -2), 14,
        Paint()
          ..shader = ui.Gradient.radial(pivot.translate(0, -2), 14, [
            const Color(0xFFFFE9A8).withValues(alpha: 0.10),
            Colors.transparent,
          ]));
    w.isNaN;
  }

  void _girl(Canvas c, double s, double phase, double theta, double omega) {
    const skin = Color(0xFFF0CDB4);
    const skinShade = Color(0xFFB88A86);
    final lag = math.sin(phase - 0.9);
    final lag2 = math.sin(phase - 1.7);
    final flutter = math.sin(s / _loop * _tau * 14);
    final kick = -omega * 7; // legs trail the motion
    final lean = -theta * 0.25;

    // ---- back hair (behind everything) ----
    final hairBack = Path()
      ..moveTo(-9, -57)
      ..cubicTo(-7, -68, 4, -68, 7.5, -59)
      ..cubicTo(13, -52 - lag * 1, 14 + lag * 2, -40, 10 + lag2 * 3, -26)
      ..cubicTo(8 + lag2 * 3, -20, 4, -22, 3, -28)
      ..cubicTo(4, -42, 2, -47, -8, -50)
      ..close();
    final hairPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2B2140), Color(0xFF0E0A1C)],
      ).createShader(const Rect.fromLTWH(-12, -70, 28, 50));
    c.drawPath(hairBack, hairPaint);

    // ---- legs (swing forward, trailing) ----
    final legPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4.6
      ..color = skinShade;
    c.drawLine(const Offset(-17, 9), Offset(-19 + kick, 29), legPaint);
    legPaint.color = skin;
    c.drawLine(const Offset(-23, 8), Offset(-26 + kick * 1.2, 29), legPaint);
    // bare feet
    final foot = Paint()..color = skin;
    c.drawOval(Rect.fromCenter(center: Offset(-28.5 + kick * 1.2, 30), width: 8.5, height: 3.6), foot);
    c.drawOval(Rect.fromCenter(center: Offset(-21.5 + kick, 30), width: 8, height: 3.4),
        Paint()..color = skinShade);
    // toe rim
    c.drawArc(Rect.fromCenter(center: Offset(-31 + kick * 1.2, 29.6), width: 4, height: 3), math.pi * 0.7, math.pi * 0.9, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = const Color(0xFFFFE8D0).withValues(alpha: 0.7));

    // ---- torso + dress (upper body leans with the swing) ----
    c.save();
    c.translate(2, -4);
    c.rotate(lean);
    c.translate(-2, 4);
    final dressPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF6E8DC), Color(0xFFD9B5C2), Color(0xFF7E6490)],
      ).createShader(const Rect.fromLTWH(-30, -40, 48, 56));
    // bodice
    final bodice = Path()
      ..moveTo(-6.5, -37)
      ..cubicTo(-3, -39, 2, -39, 5.5, -37.5)
      ..cubicTo(6.5, -30, 5.5, -24, 5, -19)
      ..lineTo(-5, -19)
      ..cubicTo(-6.5, -25, -7, -31, -6.5, -37)
      ..close();
    c.drawPath(bodice, dressPaint);
    // neck
    c.drawPath(
      Path()
        ..moveTo(-4.4, -47)
        ..lineTo(-0.6, -47)
        ..lineTo(-0.8, -38)
        ..lineTo(-4.8, -38)
        ..close(),
      Paint()..color = skinShade,
    );
    // collarbone V skin
    c.drawPath(
      Path()
        ..moveTo(-5.5, -38)
        ..quadraticBezierTo(-2.5, -33.5, 1.5, -38.2)
        ..close(),
      Paint()..color = skin,
    );
    // far arm (behind) holding right rope
    final arm = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.0
      ..color = skinShade;
    c.drawLine(const Offset(4, -36), const Offset(11, -39), arm);
    c.drawLine(const Offset(11, -39), const Offset(16, -45), arm);

    // ---- head ----
    final head = Rect.fromCenter(center: const Offset(-3, -54), width: 14.6, height: 17.4);
    c.drawOval(
      head,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFFFE6CE), Color(0xFFF0CDB4), Color(0xFFC59490)],
        ).createShader(head),
    );
    // chin softening
    c.drawOval(Rect.fromCenter(center: const Offset(-4, -47), width: 9, height: 5),
        Paint()..color = skin.withValues(alpha: 0.9));
    // hairline / fringe sweeping across the forehead
    final fringe = Path()
      ..moveTo(-10.6, -52)
      ..cubicTo(-10.5, -64, 3, -65, 4.5, -54)
      ..cubicTo(2, -58, -4, -58.5, -8.2, -55)
      ..cubicTo(-9.2, -54, -10.2, -53, -10.6, -52)
      ..close();
    c.drawPath(fringe, hairPaint);
    // eye (closed-gentle, lashes), brow, nose, smile
    final fine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF3A2430);
    c.drawArc(Rect.fromCenter(center: const Offset(-7.2, -53.3), width: 4.2, height: 2.6), 0.15, math.pi * 0.75, false, fine..strokeWidth = 0.85);
    c.drawArc(Rect.fromCenter(center: const Offset(-0.6, -53.3), width: 3.4, height: 2.2), 0.15, math.pi * 0.75, false, fine..strokeWidth = 0.7);
    c.drawArc(Rect.fromCenter(center: const Offset(-7.4, -56.2), width: 5, height: 2.4), math.pi * 1.1, math.pi * 0.7, false, fine..strokeWidth = 0.55);
    c.drawLine(const Offset(-9.9, -51), const Offset(-10.6, -49.6), Paint()..strokeWidth = 0.7..strokeCap = StrokeCap.round..color = skinShade);
    c.drawArc(Rect.fromCenter(center: const Offset(-6.2, -48.9), width: 5.6, height: 3.2), 0.25, math.pi * 0.55, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.9
          ..color = const Color(0xFFB8546A));
    c.drawCircle(const Offset(-5.4, -50.6), 2.3, Paint()..color = const Color(0xFFFF9AA2).withValues(alpha: 0.28));
    // warm rim light (fireflies / lantern glow) on the other cheek
    c.drawArc(head.deflate(0.3), -math.pi * 0.35, math.pi * 0.7, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = const Color(0xFFFFD08A).withValues(alpha: 0.7));
    // rim light on the moon side of the face
    c.drawArc(head.deflate(0.3), math.pi * 0.62, math.pi * 0.62, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = const Color(0xFFE6EEFF).withValues(alpha: 0.75));

    // ---- skirt ----
    final f1 = flutter * 0.9 + lag * 1.6 + kick * 0.2;
    final f2 = -flutter * 0.8 + lag2 * 1.4;
    final skirt = Path()
      ..moveTo(-5, -22)
      ..cubicTo(-12, -20, -26, -13, -30, -6)
      ..cubicTo(-31, 3 + f1, -20, 10 + f2, -9, 12 + f1)
      ..cubicTo(-3, 15 + f2, 4, 15 + f1, 9, 11 + f2)
      ..cubicTo(15 + f1, 8, 16, -2, 6, -22)
      ..close();
    c.drawPath(skirt, dressPaint);
    // hem highlight
    c.drawPath(
      Path()
        ..moveTo(-29, -3)
        ..cubicTo(-30, 3 + f1, -20, 9 + f2, -9, 11 + f1)
        ..cubicTo(-3, 14 + f2, 4, 14 + f1, 9, 10 + f2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFFFFF1E4).withValues(alpha: 0.55),
    );
    // folds
    final fold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = const Color(0xFF5B4570).withValues(alpha: 0.45);
    c.drawLine(const Offset(-6, -18), Offset(-9 + f1 * 0.3, 11), fold);
    c.drawLine(const Offset(0, -17), Offset(2 + f2 * 0.3, 13), fold);
    c.drawLine(const Offset(-14, -14), Offset(-19, 8 + f2), fold);

    // ---- near arm gripping the left rope ----
    final nearArm = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2
      ..color = skin;
    c.drawLine(const Offset(-5, -36), const Offset(-11, -29), nearArm);
    c.drawLine(const Offset(-11, -29), const Offset(-15.5, -38), nearArm);
    c.drawCircle(const Offset(-15.8, -39), 1.9, Paint()..color = skin);

    // ---- long hair falling over ONE shoulder, to the front ----
    final w1 = lag * 1.8;
    final w2 = lag2 * 2.6;
    final front = Path()
      ..moveTo(0.5, -63)
      ..cubicTo(5.5, -61, 6.5, -55, 5.2, -49)
      ..cubicTo(6.5 + w1 * 0.5, -42, 5 + w1, -34, 5.6 + w1, -27)
      ..cubicTo(6.5 + w2, -21, 3.5 + w2, -14, 5.2 + w2, -8)
      ..cubicTo(2.5 + w2, -10, 0.5 + w1, -13, -1.2 + w1, -19)
      ..cubicTo(-1.5 + w1, -28, -2.6, -36, -1.6, -44)
      ..cubicTo(-0.6, -50, -1.4, -56, 0.5, -63)
      ..close();
    c.drawPath(
      front,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A2C52), Color(0xFF150F28)],
        ).createShader(const Rect.fromLTWH(-3, -64, 12, 58)),
    );
    // glossy strands + moon rim
    final strand = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.7;
    strand.color = const Color(0xFFB9A8E8).withValues(alpha: 0.55);
    c.drawPath(
      Path()
        ..moveTo(1.2, -58)
        ..cubicTo(3, -52, 3.5, -46, 3.6 + w1 * 0.5, -38)
        ..cubicTo(3.8 + w1, -30, 4.2 + w2, -22, 4 + w2, -12),
      strand,
    );
    strand.color = const Color(0xFFFFD08A).withValues(alpha: 0.8);
    c.drawPath(
      Path()
        ..moveTo(-1.2, -44)
        ..cubicTo(-1.8, -36, -0.4 + w1, -26, 0.2 + w1, -18),
      strand,
    );
    // loose stray wisps drifting back
    strand.color = const Color(0xFF2B2140).withValues(alpha: 0.9);
    strand.strokeWidth = 0.9;
    c.drawPath(
      Path()
        ..moveTo(7, -60)
        ..quadraticBezierTo(14 + lag * 3, -56, 17 + lag2 * 3, -62 + flutter),
      strand,
    );
    c.restore();
  }

  // ------------------------------------------------------------------ flies
  void _fireflies(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop * _tau;
    final p = Paint();
    for (final f in _flies) {
      final x = w * f.bx + w * f.ax * math.sin(ph * f.kx + f.phase) +
          w * f.ax * 0.4 * math.sin(ph * (f.kx + 3) + f.phase * 2);
      final y = h * f.by + h * f.ay * math.cos(ph * f.ky + f.phase * 1.3);
      final pulse = math.pow(0.5 + 0.5 * math.sin(ph * f.kp + f.phase), 1.6).toDouble();
      final a = 0.25 + 0.75 * pulse;
      final col = Color.lerp(const Color(0xFFFFE15A), const Color(0xFFB6FF5E), f.hue)!;
      final o = Offset(x, y);
      p.color = col.withValues(alpha: 0.05 * a);
      canvas.drawCircle(o, 11 * f.size, p);
      p.color = col.withValues(alpha: 0.12 * a);
      canvas.drawCircle(o, 7 * f.size, p);
      p.color = col.withValues(alpha: 0.38 * a);
      canvas.drawCircle(o, 4.2 * f.size, p);
      p.color = const Color(0xFFFFFBD0).withValues(alpha: (0.55 + 0.45 * pulse));
      canvas.drawCircle(o, 1.5 * f.size, p);
      // reflection when over the stream
      if (y > h * 0.66 && y < h * 0.92) {
        final u = ((y - h * 0.66) / (h * 0.26)).clamp(0.0, 1.0);
        if (x > _edgeL(size, u).dx && x < _edgeR(size, u).dx) {
          p.color = col.withValues(alpha: 0.30 * a);
          canvas.drawOval(Rect.fromCenter(center: o.translate(0, 7), width: 7 * f.size, height: 2.2), p);
          p.color = col.withValues(alpha: 0.10 * a);
          canvas.drawOval(Rect.fromCenter(center: o.translate(0, 7), width: 18 * f.size, height: 5), p);
        }
      }
    }
  }

  void _petals(Canvas canvas, Size size, double s) {
    final ph = s / _loop;
    final p = Paint();
    for (var i = 0; i < 7; i++) {
      final k = (ph * (2 + i % 2) + i / 7) % 1.0;
      final x = size.width * (0.92 - 0.55 * k + 0.05 * math.sin(k * 9 + i));
      final y = size.height * (0.22 + 0.55 * k);
      p.color = const Color(0xFFFFC6DA).withValues(alpha: 0.55 * math.sin(k * math.pi));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(k * 9 + i);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 5, height: 2.6), p);
      canvas.restore();
    }
  }
}




