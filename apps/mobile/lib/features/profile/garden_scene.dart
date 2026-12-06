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
    this.fullScreen = false,
    this.fixedSeconds,
  });

  final int followers;
  final int posts;
  final int diamonds;
  final int streak;
  final double height;

  /// Paint the living night scene (tree, swing, stream, shooting stars).
  /// `false` keeps the original quiet garden backdrop.
  final bool living;

  /// When `true`, expands to fill the entire viewport as a fixed full-screen
  /// ambient backdrop (used behind the scrolling Profile page).
  final bool fullScreen;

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
    final painted = RepaintBoundary(
      child: CustomPaint(
        painter: widget.living
            ? _LivingPainter(
                time: _sway,
                cache: _cache,
                animate: !streamReduceMotion(context),
                fullScreen: widget.fullScreen,
                fixed: widget.fixedSeconds,
              )
            : null,
        foregroundPainter: widget.living
            ? null
            : _GardenPainter(
                backdrop: !widget.living,
                sway: _sway,
                animate: !streamReduceMotion(context),
                followers: widget.followers,
                posts: widget.posts,
                diamonds: widget.diamonds,
                streak: widget.streak,
              ),
      ),
    );
    if (widget.fullScreen) {
      return SizedBox.expand(child: painted);
    }
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: painted,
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
// Living miniature cổ trang fairy night scene:
//   sky · Milky Way · shooting stars · misty 3-layer cổ trang mountains ·
//   distant cliff pavilion & waterfall · winding stream · arched bridge ·
//   floating lotus lanterns · blossoming ancient tree & palace lanterns ·
//   celestial cổ trang fairy swinging with 3-layer billowing silk hanfu,
//   angel light-wings, pibo silk ribbon & hair over one front shoulder ·
//   76 multi-depth fireflies & drifting petals.
// =============================================================================

const double _loop = 36.0;
const double _tau = math.pi * 2;

/// Frequent graceful shooting stars across the 36 s loop.
const List<double> _shootStarts = [0.8, 4.8, 9.0, 13.5, 18.0, 22.5, 27.0, 31.5];
const double _shootDur = 1.65;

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
  final r = math.Random(15);
  final out = <_Blob>[];
  for (var layer = 0; layer < 3; layer++) {
    for (var i = 0; i < 30; i++) {
      final a = r.nextDouble() * _tau;
      final d = math.sqrt(r.nextDouble()) * (1.0 - layer * 0.10);
      out.add(
        _Blob(
          math.cos(a) * d,
          math.sin(a) * d * (a > math.pi ? 0.85 : 0.95),
          0.48 + r.nextDouble() * 0.56,
          layer,
          r.nextDouble() * _tau,
        ),
      );
    }
  }
  return out;
}();

class _Blossom {
  const _Blossom(this.x, this.y, this.size, this.hue, this.phase);
  final double x, y, size, hue, phase;
}

final List<_Blossom> _blossoms = () {
  final r = math.Random(29);
  final out = <_Blossom>[];
  for (var i = 0; i < 115; i++) {
    final a = r.nextDouble() * _tau;
    final d = math.pow(r.nextDouble(), 0.62).toDouble();
    out.add(_Blossom(
      math.cos(a) * d,
      math.sin(a) * d * 0.88,
      1.2 + r.nextDouble() * 2.0,
      r.nextDouble(),
      r.nextDouble() * _tau,
    ));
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

/// 14 restrained, softly breathing fireflies tucked along the distant stream
/// and outer tree canopy (kept clear of the swinging beauty so she stays crisp).
final List<_Fly> _flies = () {
  final r = math.Random(29);
  final out = <_Fly>[];
  for (var i = 0; i < 14; i++) {
    double bx, by, ax, ay, sz;
    if (i < 6) {
      // Gently skimming the left winding stream & lotus banks
      bx = 0.07 + r.nextDouble() * 0.28;
      by = 0.65 + r.nextDouble() * 0.25;
      ax = 0.022 + r.nextDouble() * 0.024;
      ay = 0.012 + r.nextDouble() * 0.015;
      sz = 0.52 + r.nextDouble() * 0.36;
    } else if (i < 11) {
      // Drifting softly among the far right canopy boughs
      bx = 0.76 + r.nextDouble() * 0.20;
      by = 0.26 + r.nextDouble() * 0.38;
      ax = 0.020 + r.nextDouble() * 0.022;
      ay = 0.014 + r.nextDouble() * 0.018;
      sz = 0.48 + r.nextDouble() * 0.34;
    } else {
      // A few distant valley glints far from the foreground
      bx = 0.14 + r.nextDouble() * 0.24;
      by = 0.46 + r.nextDouble() * 0.16;
      ax = 0.024 + r.nextDouble() * 0.022;
      ay = 0.012 + r.nextDouble() * 0.014;
      sz = 0.42 + r.nextDouble() * 0.28;
    }
    out.add(
      _Fly(
        bx,
        by,
        ax,
        ay,
        2 + r.nextInt(3),
        2 + r.nextInt(3),
        2 + r.nextInt(4),
        r.nextDouble() * _tau,
        sz,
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
    this.fullScreen = false,
    this.fixed,
  }) : super(repaint: time);

  final Animation<double> time;
  final _LivingCache cache;
  final bool animate;
  final bool fullScreen;
  final double? fixed;

  // Zoomed-out swing pivot on the sweeping left bough of the ancient tree.
  static const double _pivotX = 0.565, _pivotY = 0.442, _ropeLen = 0.215;

  Offset _p(Size s, double fx, double fy) => Offset(s.width * fx, s.height * fy);

  /// Winding S-curve stream edges from distant waterfall base (u=0) to foreground (u=1).
  Offset _edgeL(Size s, double u) {
    final curve = math.sin(u * math.pi * 1.35) * 0.055;
    return Offset(
      s.width * (0.365 - 0.38 * math.pow(u, 0.92) + curve),
      s.height * (0.60 + 0.37 * u),
    );
  }

  Offset _edgeR(Size s, double u) {
    final curve = math.sin(u * math.pi * 1.35 + 0.25) * 0.052;
    return Offset(
      s.width * (0.392 - 0.06 * u + 0.04 * u * u + curve),
      s.height * (0.60 + 0.37 * u),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (cache.size != size) {
      cache.size = size;
      cache.sky = _recordSky(size);
      cache.land = _recordLand(size);
    }
    final s = fixed ?? (animate ? time.value * _loop : 1.8);
    canvas.drawPicture(cache.sky!);
    _stars(canvas, size, s);
    if (animate || fixed != null) _shooting(canvas, size, s);
    canvas.drawPicture(cache.land!);
    _risingRedLanterns(canvas, size, s);
    _valleyMistAndWaterfall(canvas, size, s);
    _waterAndLotusLanterns(canvas, size, s);
    _bridge(canvas, size);
    _canopyAndLanterns(canvas, size, s);
    _swingAndFairy(canvas, size, s);
    _foregroundFlora(canvas, size, s);
    _fireflies(canvas, size, s);
    _petals(canvas, size, s);
  }

  @override
  bool shouldRepaint(covariant _LivingPainter old) =>
      old.animate != animate || old.fixed != fixed || old.fullScreen != fullScreen;

  // ------------------------------------------------------------------ red sky lanterns rising from the far mountains
  void _risingRedLanterns(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    const count = 9;
    for (var i = 0; i < count; i++) {
      // 2 full rises per loop → seamless; staggered start per lantern.
      final u = (s / _loop * 2.0 + i / count) % 1.0;
      final baseX = w * (0.08 + 0.84 * ((i * 0.37) % 1.0));
      final x = baseX + math.sin(u * math.pi * 2 + i) * w * 0.018;
      final y = h * (0.50 - 0.44 * u);
      final fade = math.sin(u * math.pi).clamp(0.0, 1.0);
      final sc = 0.55 + 0.45 * (1 - u * 0.5);
      final bw = 7.0 * sc, bh = 9.5 * sc;
      final flicker = 0.85 + 0.15 * math.sin(s * 3 + i * 1.7);
      canvas.drawCircle(
        Offset(x, y),
        bw * 2.6,
        Paint()
          ..shader = ui.Gradient.radial(Offset(x, y), bw * 2.6, [
            const Color(0xFFFF5A3C).withValues(alpha: 0.34 * fade * flicker),
            Colors.transparent,
          ]),
      );
      final body = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, y), width: bw, height: bh),
        Radius.circular(bw * 0.45),
      );
      canvas.drawRRect(
        body,
        Paint()
          ..shader = ui.Gradient.linear(Offset(x, y - bh / 2), Offset(x, y + bh / 2), [
            const Color(0xFFFFB347).withValues(alpha: 0.95 * fade),
            const Color(0xFFE02A1F).withValues(alpha: 0.95 * fade),
          ]),
      );
      canvas.drawLine(
        Offset(x - bw * 0.3, y - bh * 0.5),
        Offset(x + bw * 0.3, y - bh * 0.5),
        Paint()
          ..strokeWidth = 0.9
          ..color = const Color(0xFFFFE08A).withValues(alpha: 0.8 * fade),
      );
    }
  }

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
            Color(0xFF07081C),
            Color(0xFF14123D),
            Color(0xFF281F5B),
            Color(0xFF432F75),
            Color(0xFF61428A),
          ],
          stops: [0.0, 0.28, 0.50, 0.68, 0.82],
        ).createShader(rect),
    );

    // Gossamer Milky Way (Ngân Hà) sweeping diagonally across the sky
    final mw = Path()
      ..moveTo(w * 0.04, h * 0.48)
      ..cubicTo(w * 0.28, h * 0.30, w * 0.56, h * 0.22, w * 0.96, h * 0.08);
    for (final spec in const [
      [44.0, 0.07, Color(0xFF9C88FF)],
      [22.0, 0.09, Color(0xFFD4C2FF)],
      [9.0, 0.08, Color(0xFFFFE6F7)],
    ]) {
      c.drawPath(
        mw,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = spec[0] as double
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12)
          ..color = (spec[2] as Color).withValues(alpha: spec[1] as double),
      );
    }

    // Horizon rose-gold & violet twilight glow
    c.drawRect(
      Rect.fromLTWH(0, h * 0.42, w, h * 0.26),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFFA774C8).withValues(alpha: 0.22),
            const Color(0xFFFFC9A8).withValues(alpha: 0.14),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.42, w, h * 0.26)),
    );

    // Luminous crescent moon in upper-left sky
    final now = DateTime.now();
    final moonT = ((now.hour + now.minute / 60.0) / 24).clamp(0.08, 0.92);
    final mc = Offset(w * (0.10 + 0.12 * moonT), h * (0.12 + 0.04 * (1 - moonT)));
    final mr = math.min(w * 0.046, 17.5);
    c.drawCircle(
      mc,
      mr * 5.0,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFF6DC).withValues(alpha: 0.26),
            const Color(0xFFC5B4FF).withValues(alpha: 0.09),
            Colors.transparent,
          ],
          stops: const [0.0, 0.38, 1.0],
        ).createShader(Rect.fromCircle(center: mc, radius: mr * 5.0)),
    );
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: mc, radius: mr)),
      Path()..addOval(Rect.fromCircle(center: mc.translate(mr * 0.42, -mr * 0.16), radius: mr * 0.88)),
    );
    c.drawPath(
      crescent,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFFFCEF), Color(0xFFFFE4A8)],
        ).createShader(Rect.fromCircle(center: mc, radius: mr)),
    );
    return rec.endRecording();
  }

  // ------------------------------------------------------------------ land + mountains + pavilion + tree trunk
  ui.Picture _recordLand(Size size) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = size.width, h = size.height;

    // 1. Far misty cổ trang mountain peaks
    final farMtn = Path()
      ..moveTo(0, h * 0.58)
      ..cubicTo(w * 0.08, h * 0.50, w * 0.15, h * 0.45, w * 0.22, h * 0.49)
      ..cubicTo(w * 0.28, h * 0.52, w * 0.33, h * 0.43, w * 0.40, h * 0.47)
      ..cubicTo(w * 0.47, h * 0.51, w * 0.54, h * 0.46, w * 0.63, h * 0.51)
      ..cubicTo(w * 0.74, h * 0.55, w * 0.86, h * 0.47, w, h * 0.52)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      farMtn,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF31255C), Color(0xFF1E1842)],
        ).createShader(Rect.fromLTWH(0, h * 0.42, w, h * 0.26)),
    );

    // 2. Mid cliff range with classical cổ trang pavilion (đình cổ trang mái cong)
    final midMtn = Path()
      ..moveTo(0, h * 0.62)
      ..cubicTo(w * 0.10, h * 0.57, w * 0.22, h * 0.59, w * 0.30, h * 0.53)
      ..cubicTo(w * 0.35, h * 0.50, w * 0.40, h * 0.52, w * 0.45, h * 0.58)
      ..cubicTo(w * 0.56, h * 0.61, w * 0.70, h * 0.55, w * 0.84, h * 0.57)
      ..cubicTo(w * 0.92, h * 0.58, w * 0.97, h * 0.56, w, h * 0.57)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      midMtn,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF231B49), Color(0xFF141231)],
        ).createShader(Rect.fromLTWH(0, h * 0.50, w, h * 0.30)),
    );
    c.drawPath(
      midMtn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFFD5C4FF).withValues(alpha: 0.28),
    );

    // Miniature classical cổ trang pavilion perched on the mid cliff (x ~ 0.335, y ~ 0.508)
    _drawPavilion(c, Offset(w * 0.335, h * 0.508), w / 412.0);

    // Distant pine silhouettes along the left ridge
    final pine = Paint()..color = const Color(0xFF171438);
    final pr = math.Random(3);
    for (var i = 0; i < 22; i++) {
      final px = w * (0.02 + 0.26 * (i / 22) + pr.nextDouble() * 0.008);
      final py = h * (0.585 - 0.022 * math.sin(i * 0.45).abs());
      final ph = 7 + pr.nextDouble() * 8;
      c.drawPath(
        Path()
          ..moveTo(px, py - ph)
          ..lineTo(px - 3.5, py)
          ..lineTo(px + 3.5, py)
          ..close(),
        pine,
      );
    }

    // 3. Foreground enchanted meadow & rolling banks
    final ground = Path()
      ..moveTo(0, h * 0.64)
      ..cubicTo(w * 0.16, h * 0.61, w * 0.28, h * 0.62, w * 0.42, h * 0.63)
      ..cubicTo(w * 0.58, h * 0.65, w * 0.72, h * 0.67, w * 0.88, h * 0.68)
      ..cubicTo(w * 0.95, h * 0.685, w, h * 0.675, w, h * 0.67)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      ground,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1A1A3C), Color(0xFF0F1026), Color(0xFF070814)],
        ).createShader(Rect.fromLTWH(0, h * 0.60, w, h * 0.40)),
    );
    c.drawPath(
      ground,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFFB9ACEB).withValues(alpha: 0.26),
    );

    // 4. Winding stream bed & moonlit stone banks
    final bed = Path()..moveTo(_edgeL(size, 0).dx, _edgeL(size, 0).dy);
    for (var i = 1; i <= 24; i++) {
      final p = _edgeL(size, i / 24);
      bed.lineTo(p.dx, p.dy);
    }
    for (var i = 24; i >= 0; i--) {
      final p = _edgeR(size, i / 24);
      bed.lineTo(p.dx, p.dy);
    }
    bed.close();
    c.drawPath(bed.shift(const Offset(0, -1.2)), Paint()..color = const Color(0xFF050712));
    c.drawPath(
      bed,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF475DA6), Color(0xFF21437A), Color(0xFF0E254D)],
        ).createShader(Rect.fromLTWH(0, h * 0.60, w * 0.48, h * 0.40)),
    );

    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..color = const Color(0xFFC8DEFF).withValues(alpha: 0.36);
    final rimL = Path()..moveTo(_edgeL(size, 0).dx, _edgeL(size, 0).dy);
    final rimR = Path()..moveTo(_edgeR(size, 0).dx, _edgeR(size, 0).dy);
    for (var i = 1; i <= 24; i++) {
      rimL.lineTo(_edgeL(size, i / 24).dx, _edgeL(size, i / 24).dy);
      rimR.lineTo(_edgeR(size, i / 24).dx, _edgeR(size, i / 24).dy);
    }
    c.drawPath(rimL, rimPaint);
    c.drawPath(rimR, rimPaint);

    // Smooth river stones along both banks
    final st = math.Random(9);
    for (var i = 0; i < 14; i++) {
      final u = 0.08 + st.nextDouble() * 0.86;
      final onRight = i.isEven;
      final e = onRight ? _edgeR(size, u) : _edgeL(size, u);
      final off = onRight ? 2.5 + st.nextDouble() * 7 : -(2.0 + st.nextDouble() * 6);
      final rc = Rect.fromCenter(
        center: e.translate(off, 1.5),
        width: 6 + st.nextDouble() * 9,
        height: 3 + st.nextDouble() * 4,
      );
      c.drawOval(
        rc,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF7E82B2), Color(0xFF25264A)],
          ).createShader(rc),
      );
      c.drawArc(
        rc.deflate(0.5),
        math.pi,
        math.pi * 0.85,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = const Color(0xFFE2E8FF).withValues(alpha: 0.38),
      );
    }

    // Sculpted miniature ancient tree on the right bank
    _tree(c, size);
    return rec.endRecording();
  }

  /// Miniature 2-tier upturned-eave cổ trang moon pavilion on the distant cliff.
  void _drawPavilion(Canvas c, Offset base, double sc) {
    final sil = Paint()..color = const Color(0xFF130F2E);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75 * sc
      ..color = const Color(0xFFE0D2FF).withValues(alpha: 0.45);
    // Warm lantern glow inside the pavilion
    c.drawCircle(
      base.translate(0, -6 * sc),
      9 * sc,
      Paint()
        ..shader = ui.Gradient.radial(base.translate(0, -6 * sc), 9 * sc, [
          const Color(0xFFFFD57E).withValues(alpha: 0.55),
          Colors.transparent,
        ]),
    );
    // Stone platform
    c.drawRect(Rect.fromCenter(center: base, width: 20 * sc, height: 2.5 * sc), sil);
    // 4 slender pillars
    for (final dx in [-6.5, -2.2, 2.2, 6.5]) {
      c.drawLine(
        base.translate(dx * sc, -1 * sc),
        base.translate(dx * sc, -9.5 * sc),
        Paint()
          ..strokeWidth = 1.0 * sc
          ..color = const Color(0xFF191339),
      );
    }
    // Tiny warm lantern dot in center
    c.drawCircle(base.translate(0, -6 * sc), 1.4 * sc, Paint()..color = const Color(0xFFFFE5A3));
    // Lower curved cổ trang roof with upturned flying eaves (mái đao cong)
    final roof1 = Path()
      ..moveTo(base.dx - 14 * sc, base.dy - 8.5 * sc)
      ..quadraticBezierTo(base.dx - 7 * sc, base.dy - 10 * sc, base.dx, base.dy - 14.5 * sc)
      ..quadraticBezierTo(base.dx + 7 * sc, base.dy - 10 * sc, base.dx + 14 * sc, base.dy - 8.5 * sc)
      ..quadraticBezierTo(base.dx + 8 * sc, base.dy - 8.2 * sc, base.dx + 8 * sc, base.dy - 9.5 * sc)
      ..lineTo(base.dx - 8 * sc, base.dy - 9.5 * sc)
      ..quadraticBezierTo(base.dx - 8 * sc, base.dy - 8.2 * sc, base.dx - 14 * sc, base.dy - 8.5 * sc)
      ..close();
    c.drawPath(roof1, sil);
    c.drawPath(roof1, rim);
    // Upper tier finial roof
    final roof2 = Path()
      ..moveTo(base.dx - 9.5 * sc, base.dy - 14 * sc)
      ..quadraticBezierTo(base.dx - 4 * sc, base.dy - 15.5 * sc, base.dx, base.dy - 19.5 * sc)
      ..quadraticBezierTo(base.dx + 4 * sc, base.dy - 15.5 * sc, base.dx + 9.5 * sc, base.dy - 14 * sc)
      ..close();
    c.drawPath(roof2, sil);
    c.drawPath(roof2, rim);
    // Spire tip
    c.drawLine(base.translate(0, -19.5 * sc), base.translate(0, -22.5 * sc), rim);
  }

  /// Zoomed-out, gracefully gnarled ancient tree trunk & sweeping boughs.
  void _tree(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final bark = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF3E2F54), Color(0xFF201833), Color(0xFF100C1E)],
      ).createShader(Rect.fromLTWH(w * 0.68, h * 0.34, w * 0.24, h * 0.50));

    // Graceful sculpted trunk with spreading root flare (proportioned smaller)
    final trunk = Path()
      ..moveTo(w * 0.71, h * 0.81)
      ..cubicTo(w * 0.745, h * 0.78, w * 0.76, h * 0.74, w * 0.765, h * 0.68)
      ..cubicTo(w * 0.77, h * 0.58, w * 0.755, h * 0.50, w * 0.77, h * 0.42)
      ..lineTo(w * 0.835, h * 0.42)
      ..cubicTo(w * 0.845, h * 0.51, w * 0.83, h * 0.60, w * 0.84, h * 0.69)
      ..cubicTo(w * 0.85, h * 0.75, w * 0.875, h * 0.79, w * 0.92, h * 0.82)
      ..cubicTo(w * 0.87, h * 0.812, w * 0.84, h * 0.80, w * 0.805, h * 0.808)
      ..cubicTo(w * 0.77, h * 0.815, w * 0.735, h * 0.818, w * 0.71, h * 0.81)
      ..close();
    c.drawPath(trunk, bark);

    // Sweeping main bough reaching left over the meadow (swing hangs at x=0.565, y=0.442)
    final boughL = Path()
      ..moveTo(w * 0.775, h * 0.455)
      ..cubicTo(w * 0.71, h * 0.43, w * 0.63, h * 0.425, w * 0.49, h * 0.435)
      ..lineTo(w * 0.49, h * 0.448)
      ..cubicTo(w * 0.63, h * 0.442, w * 0.71, h * 0.455, w * 0.775, h * 0.495)
      ..close();
    c.drawPath(boughL, bark);

    // Secondary upper-left & right boughs for layered depth
    final boughU = Path()
      ..moveTo(w * 0.78, h * 0.43)
      ..cubicTo(w * 0.73, h * 0.38, w * 0.66, h * 0.35, w * 0.58, h * 0.34)
      ..lineTo(w * 0.58, h * 0.352)
      ..cubicTo(w * 0.66, h * 0.365, w * 0.73, h * 0.398, w * 0.78, h * 0.448)
      ..close();
    c.drawPath(boughU, bark);

    final boughR = Path()
      ..moveTo(w * 0.83, h * 0.46)
      ..cubicTo(w * 0.88, h * 0.43, w * 0.93, h * 0.39, w * 0.985, h * 0.34)
      ..lineTo(w * 0.992, h * 0.355)
      ..cubicTo(w * 0.94, h * 0.405, w * 0.89, h * 0.45, w * 0.83, h * 0.50)
      ..close();
    c.drawPath(boughR, bark);

    // Moonlit rim along trunk & swing bough
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1
      ..color = const Color(0xFFD6C6FF).withValues(alpha: 0.46);
    c.drawPath(
      Path()
        ..moveTo(w * 0.718, h * 0.806)
        ..cubicTo(w * 0.748, h * 0.776, w * 0.76, h * 0.74, w * 0.765, h * 0.68)
        ..cubicTo(w * 0.77, h * 0.58, w * 0.756, h * 0.50, w * 0.77, h * 0.45),
      rim,
    );
    c.drawPath(
      Path()
        ..moveTo(w * 0.77, h * 0.453)
        ..cubicTo(w * 0.71, h * 0.428, w * 0.63, h * 0.424, w * 0.495, h * 0.434),
      rim,
    );

    // Moss cushions around roots
    for (final m in const [
      [0.735, 0.808, 22.0, 5.0],
      [0.805, 0.812, 18.0, 4.5],
      [0.875, 0.815, 20.0, 4.5],
    ]) {
      c.drawOval(
        Rect.fromCenter(center: Offset(w * m[0], h * m[1]), width: m[2], height: m[3]),
        Paint()..color = const Color(0xFF2D635B).withValues(alpha: 0.55),
      );
    }
  }

  // ------------------------------------------------------------------ stars & meteors
  void _stars(Canvas canvas, Size size, double s) {
    final r = math.Random(11);
    final p = Paint();
    for (var i = 0; i < 90; i++) {
      final x = r.nextDouble() * size.width;
      final y = r.nextDouble() * size.height * 0.54;
      final rad = 0.45 + r.nextDouble() * 1.15;
      final base = 0.28 + r.nextDouble() * 0.42;
      final k = 2 + r.nextInt(7);
      final ph = r.nextDouble() * _tau;
      final tw = 0.5 + 0.5 * math.sin(s / _loop * _tau * k * 2 + ph);
      final a = (base * (0.35 + 0.65 * tw)).clamp(0.0, 1.0);
      final col = Color.lerp(const Color(0xFFE0E8FF), const Color(0xFFFFE7C0), (i % 5) / 4)!;
      p.color = col.withValues(alpha: a);
      canvas.drawCircle(Offset(x, y), rad, p);
      if (rad > 1.15 && tw > 0.68) {
        p.strokeWidth = 0.65;
        canvas.drawLine(Offset(x - 3.4, y), Offset(x + 3.4, y), p);
        canvas.drawLine(Offset(x, y - 3.4), Offset(x, y + 3.4), p);
      }
    }
  }

  void _shooting(Canvas canvas, Size size, double s) {
    for (var e = 0; e < _shootStarts.length; e++) {
      var base = s - _shootStarts[e];
      if (base < -_loop + 3) base += _loop;
      if (base < -0.25 || base > _shootDur + 0.55) continue;
      final r = math.Random(120 + e);
      final start = Offset(
        size.width * (0.52 + 0.38 * r.nextDouble()),
        size.height * (0.15 + 0.12 * r.nextDouble()),
      );
      final ang = math.pi * (0.83 + 0.05 * r.nextDouble());
      for (var comp = 0; comp < (e.isEven ? 2 : 1); comp++) {
        final k = comp == 0 ? 1.0 : 0.52;
        final u = (base - comp * 0.22) / _shootDur;
        if (u < 0 || u > 1.45) continue;
        final st = comp == 0 ? start : start.translate(-30, 20);
        final dir = Offset(math.cos(ang + comp * 0.03), math.sin(ang + comp * 0.03));
        final travel = size.width * 0.56 * k;
        final uc = u.clamp(0.0, 1.0);
        final ease = 1 - math.pow(1 - uc, 1.85).toDouble();
        final head = st + dir * (travel * ease);
        final a = (u < 0.12 ? u / 0.12 : (u > 1 ? (1.45 - u) / 0.45 : 1.0 - 0.22 * u)).clamp(0.0, 1.0);
        final tailLen = (155.0 * k) * (0.35 + 0.65 * math.min(1.0, uc * 3));
        final tail = head - dir * tailLen;
        for (final spec in const [
          [6.5, 0.22],
          [3.0, 0.58],
          [1.4, 1.0],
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
                  const Color(0xFF96B2FF).withValues(alpha: a * spec[1] * 0.28),
                  const Color(0xFFFFD8EC).withValues(alpha: a * spec[1] * 0.62),
                  Colors.white.withValues(alpha: a * spec[1]),
                ],
                const [0.0, 0.45, 0.82, 1.0],
              ),
          );
        }
        canvas.drawCircle(
          head,
          13 * k,
          Paint()
            ..shader = ui.Gradient.radial(head, 13 * k, [
              const Color(0xFFFFEAB0).withValues(alpha: 0.75 * a),
              Colors.white.withValues(alpha: 0.20 * a),
              Colors.transparent,
            ], const [0.0, 0.35, 1.0]),
        );
        canvas.drawCircle(head, 2.5 * k, Paint()..color = Colors.white.withValues(alpha: a));
      }
    }
  }

  // ------------------------------------------------------------------ valley mist & distant waterfall
  void _valleyMistAndWaterfall(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop;

    // Shimmering distant cliff waterfall cascading into the stream head
    final wfTop = Offset(w * 0.366, h * 0.526);
    final wfBot = Offset(w * 0.376, h * 0.603);
    final wfRibbon = Path()
      ..moveTo(wfTop.dx - 0.9, wfTop.dy)
      ..cubicTo(wfTop.dx - 1.2, h * 0.558, wfBot.dx - 2.6, h * 0.584, wfBot.dx - 4.2, wfBot.dy)
      ..lineTo(wfBot.dx + 4.4, wfBot.dy)
      ..cubicTo(wfBot.dx + 2.4, h * 0.582, wfTop.dx + 1.5, h * 0.556, wfTop.dx + 1.0, wfTop.dy)
      ..close();
    canvas.drawPath(
      wfRibbon,
      Paint()
        ..shader = ui.Gradient.linear(wfTop, wfBot, [
          const Color(0xFFE4F0FF).withValues(alpha: 0.68),
          const Color(0xFF8FB8FF).withValues(alpha: 0.42),
          const Color(0xFFF2F8FF).withValues(alpha: 0.78),
        ], const [0.0, 0.55, 1.0]),
    );
    // Framing cliff boulders at the waterfall notch
    final rockP = Paint()..color = const Color(0xFF151133);
    canvas.drawOval(Rect.fromCenter(center: wfTop.translate(-2.4, 1.2), width: 4.2, height: 3.0), rockP);
    canvas.drawOval(Rect.fromCenter(center: wfTop.translate(2.5, 1.4), width: 4.0, height: 2.8), rockP);
    for (var i = 0; i < 5; i++) {
      final wy = ((ph * 9 + i / 5) % 1.0);
      final p = Offset.lerp(wfTop, wfBot, wy)!.translate((i.isEven ? -0.9 : 0.9) * wy, 0);
      canvas.drawCircle(
        p,
        0.95 + wy * 0.4,
        Paint()..color = Colors.white.withValues(alpha: 0.62 * math.sin(wy * math.pi)),
      );
    }
    // Splash mist cloud at waterfall base
    final pulse = 0.85 + 0.15 * math.sin(ph * _tau * 6);
    canvas.drawOval(
      Rect.fromCenter(center: wfBot, width: 22 * pulse, height: 7 * pulse),
      Paint()
        ..shader = ui.Gradient.radial(wfBot, 12 * pulse, [
          const Color(0xFFDDEAFF).withValues(alpha: 0.32),
          Colors.transparent,
        ]),
    );

    // Drifting cổ trang valley mist bands
    for (var i = 0; i < 3; i++) {
      final drift = math.sin(ph * _tau * (1 + i) + i * 1.4) * w * 0.05;
      final cy = h * (0.555 + i * 0.032);
      final cx = w * (0.30 + i * 0.22) + drift;
      final rc = Rect.fromCenter(center: Offset(cx, cy), width: w * 0.62, height: 18.0 + i * 4);
      canvas.drawOval(
        rc,
        Paint()
          ..shader = ui.Gradient.radial(Offset(cx, cy), w * 0.31, [
            const Color(0xFFCBBFFF).withValues(alpha: 0.085 - i * 0.018),
            Colors.transparent,
          ]),
      );
    }
  }

  // ------------------------------------------------------------------ stream shimmer & floating lotus lanterns
  void _waterAndLotusLanterns(Canvas canvas, Size size, double s) {
    final ph = s / _loop;
    // Flowing moonlit silk ribbons on water
    for (var i = 0; i < 16; i++) {
      final u = ((ph * 3 + i / 16) % 1.0);
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final width = (rr.dx - l.dx).abs();
      final lane = 0.18 + 0.64 * ((i * 0.37) % 1.0);
      final center = Offset(l.dx + width * lane, l.dy);
      final a = math.sin(u * math.pi) * 0.42;
      canvas.drawOval(
        Rect.fromCenter(center: center, width: width * 0.42, height: 1.5 + u * 2.2),
        Paint()..color = const Color(0xFFCBE2FF).withValues(alpha: a),
      );
    }

    // Starlight & blossom shimmer speckles
    for (var i = 0; i < 32; i++) {
      final u = 0.05 + 0.92 * ((i * 0.173) % 1.0);
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final x = l.dx + (rr.dx - l.dx) * (0.14 + 0.72 * ((i * 0.311) % 1.0));
      final tw = 0.5 + 0.5 * math.sin(ph * _tau * (3 + i % 5) + i);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, l.dy), width: 2.5 + tw * 4.5, height: 1.1),
        Paint()
          ..color = (i % 3 == 0 ? const Color(0xFFFFE9A8) : Colors.white)
              .withValues(alpha: 0.14 + 0.42 * tw),
      );
    }

    // 4 Glowing floating lotus lanterns (hoa đăng hoa sen) drifting gently down the stream
    for (var i = 0; i < 4; i++) {
      final u = 0.28 + ((ph + i * 0.25) % 1.0) * 0.68;
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final lane = 0.32 + 0.36 * math.sin(u * 5 + i * 1.7) * 0.5 + 0.18;
      final pos = Offset(l.dx + (rr.dx - l.dx) * lane.clamp(0.22, 0.78), l.dy);
      final sc = 0.55 + 0.65 * u;
      final fade = math.sin(((u - 0.28) / 0.68).clamp(0.0, 1.0) * math.pi);
      _drawLotusLantern(canvas, pos, sc, fade);
    }
  }

  void _drawLotusLantern(Canvas c, Offset p, double sc, double alpha) {
    if (alpha <= 0.03) return;
    // Water reflection beneath the lotus
    c.drawOval(
      Rect.fromCenter(center: p.translate(0, 3.2 * sc), width: 14 * sc, height: 4.2 * sc),
      Paint()
        ..shader = ui.Gradient.radial(p.translate(0, 3.2 * sc), 7 * sc, [
          const Color(0xFFFFB8D2).withValues(alpha: 0.45 * alpha),
          const Color(0xFFFFD97D).withValues(alpha: 0.18 * alpha),
          Colors.transparent,
        ], const [0.0, 0.55, 1.0]),
    );
    // Expanding water ripple ring
    c.drawOval(
      Rect.fromCenter(center: p.translate(0, 1.2 * sc), width: 15 * sc, height: 3.6 * sc),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = const Color(0xFFD6EAFF).withValues(alpha: 0.38 * alpha),
    );
    // Lotus petals
    final petalPaint = Paint()..color = const Color(0xFFFF9EC4).withValues(alpha: 0.90 * alpha);
    for (final dx in [-3.4, -1.7, 0.0, 1.7, 3.4]) {
      c.drawOval(
        Rect.fromCenter(
          center: p.translate(dx * sc, -0.8 * sc),
          width: 2.8 * sc,
          height: 4.2 * sc,
        ),
        petalPaint,
      );
    }
    // Warm golden candle heart
    c.drawCircle(
      p.translate(0, -1.6 * sc),
      4.5 * sc,
      Paint()
        ..shader = ui.Gradient.radial(p.translate(0, -1.6 * sc), 4.5 * sc, [
          const Color(0xFFFFF6C8).withValues(alpha: 0.95 * alpha),
          const Color(0xFFFFB347).withValues(alpha: 0.45 * alpha),
          Colors.transparent,
        ], const [0.0, 0.55, 1.0]),
    );
    c.drawCircle(
      p.translate(0, -1.5 * sc),
      1.3 * sc,
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
  }

  /// Miniature cổ trang arched moon-bridge spanning the upper-mid stream.
  void _bridge(Canvas canvas, Size size) {
    const u = 0.21;
    final l = _edgeL(size, u).translate(-5, 0);
    final r = _edgeR(size, u).translate(6, 0);
    final mid = Offset((l.dx + r.dx) / 2, l.dy - 7.5);
    // Reflection arch under bridge
    final refl = Path()
      ..moveTo(l.dx + 2, l.dy + 1)
      ..quadraticBezierTo(mid.dx, l.dy + 5.5, r.dx - 2, r.dy + 1);
    canvas.drawPath(
      refl,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFF0A1430).withValues(alpha: 0.65),
    );
    // Bridge deck arch
    final deck = Path()
      ..moveTo(l.dx, l.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, r.dx, r.dy)
      ..lineTo(r.dx, r.dy + 2.4)
      ..quadraticBezierTo(mid.dx, mid.dy + 2.6, l.dx, l.dy + 2.4)
      ..close();
    canvas.drawPath(deck, Paint()..color = const Color(0xFF392B4C));
    // Railings & posts
    final rail = Path()
      ..moveTo(l.dx + 1, l.dy - 3.2)
      ..quadraticBezierTo(mid.dx, mid.dy - 3.6, r.dx - 1, r.dy - 3.2);
    canvas.drawPath(
      rail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFFE3D0FF).withValues(alpha: 0.55),
    );
    for (var i = 0; i <= 4; i++) {
      final f = i / 4.0;
      final a = 1 - f;
      final bx = a * a * l.dx + 2 * a * f * mid.dx + f * f * r.dx;
      final by = a * a * l.dy + 2 * a * f * mid.dy + f * f * r.dy;
      canvas.drawLine(
        Offset(bx, by),
        Offset(bx, by - 3.4),
        Paint()
          ..strokeWidth = 0.8
          ..color = const Color(0xFF9C86C2).withValues(alpha: 0.65),
      );
    }
  }

  // ------------------------------------------------------------------ blossoming canopy & hanging silk lanterns
  void _canopyAndLanterns(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final cx = w * 0.78, cy = h * 0.27;
    final rx = w * 0.31, ry = h * 0.145;
    const colors = [Color(0xFF15193C), Color(0xFF1E2D50), Color(0xFF284264)];
    final p = Paint();

    // Soft leaf clusters
    for (final b in _blobs) {
      final sway = math.sin(s / _loop * _tau * 5 + b.phase) * (1.4 + b.layer * 0.5);
      final sy = math.cos(s / _loop * _tau * 4 + b.phase) * 0.9;
      final c = Offset(cx + b.x * rx + sway, cy + b.y * ry + sy + b.layer * 4);
      final rad = (0.062 * w) * b.r * (1.0 - b.layer * 0.09);
      p.color = colors[b.layer];
      canvas.drawCircle(c, rad, p);
      if (b.layer == 2 && b.y < 0.05) {
        p.color = const Color(0xFFC2CEFF).withValues(alpha: 0.16);
        canvas.drawCircle(c.translate(-rad * 0.26, -rad * 0.28), rad * 0.44, p);
      }
    }

    // 115 Glowing peach/cherry blossoms (hoa đào cổ trang phát sáng) across the canopy
    for (final bl in _blossoms) {
      final sway = math.sin(s / _loop * _tau * 5 + bl.phase) * 1.8;
      final pos = Offset(cx + bl.x * rx * 0.96 + sway, cy + bl.y * ry * 0.95);
      final tw = 0.65 + 0.35 * math.sin(s / _loop * _tau * 7 + bl.phase);
      final col = Color.lerp(const Color(0xFFFFB5D0), const Color(0xFFFFF0F6), bl.hue)!;
      canvas.drawCircle(
        pos,
        bl.size * 2.1,
        Paint()..color = const Color(0xFFFF8DB8).withValues(alpha: 0.12 * tw),
      );
      canvas.drawCircle(pos, bl.size, Paint()..color = col.withValues(alpha: 0.82 * tw));
    }

    // Delicate weeping blossom vines
    final vine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF365968).withValues(alpha: 0.85);
    final r = math.Random(33);
    for (var i = 0; i < 11; i++) {
      final x = cx - rx * 0.88 + rx * 1.65 * (i / 10) + r.nextDouble() * 4;
      final y0 = cy + ry * (0.52 + r.nextDouble() * 0.35);
      final len = 20 + r.nextDouble() * 30;
      final sw = math.sin(s / _loop * _tau * 5 + i * 0.9) * 3.5;
      final path = Path()
        ..moveTo(x, y0)
        ..quadraticBezierTo(x + sw * 0.4, y0 + len * 0.5, x + sw, y0 + len);
      canvas.drawPath(path, vine);
      for (var k = 1; k <= 4; k++) {
        final f = k / 4.3;
        final bp = Offset(x + sw * f * f, y0 + len * f);
        canvas.drawCircle(
          bp,
          1.6,
          Paint()..color = (k.isEven ? const Color(0xFFFFB7D2) : const Color(0xFF568B82)).withValues(alpha: 0.88),
        );
      }
    }

    // 2 Swaying cổ trang silk palace lanterns hanging from branches
    _drawHangingPalaceLantern(canvas, Offset(w * 0.675, h * 0.432), s, 0.0, 0.92);
    _drawHangingPalaceLantern(canvas, Offset(w * 0.885, h * 0.405), s, 1.8, 0.78);
  }

  void _drawHangingPalaceLantern(Canvas c, Offset anchor, double s, double phaseOff, double sc) {
    final sw = math.sin(s / _loop * _tau * 6 + phaseOff) * 0.10;
    c.save();
    c.translate(anchor.dx, anchor.dy);
    c.rotate(sw);
    // Cord
    c.drawLine(
      Offset.zero,
      Offset(0, 11 * sc),
      Paint()
        ..strokeWidth = 0.85
        ..color = const Color(0xFFD6B98C),
    );
    final bodyCenter = Offset(0, 18 * sc);
    // Warm golden halo
    c.drawCircle(
      bodyCenter,
      18 * sc,
      Paint()
        ..shader = ui.Gradient.radial(bodyCenter, 18 * sc, [
          const Color(0xFFFFD27D).withValues(alpha: 0.36),
          const Color(0xFFFF9852).withValues(alpha: 0.10),
          Colors.transparent,
        ], const [0.0, 0.45, 1.0]),
    );
    // Silk lantern body
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: bodyCenter, width: 10.5 * sc, height: 13 * sc),
      Radius.circular(4.8 * sc),
    );
    c.drawRRect(
      body,
      Paint()
        ..shader = ui.Gradient.radial(bodyCenter, 7 * sc, [
          const Color(0xFFFFF6D6),
          const Color(0xFFFFB36B),
          const Color(0xFFD95B43),
        ], const [0.0, 0.62, 1.0]),
    );
    // Wooden/gold caps
    final cap = Paint()..color = const Color(0xFF5C3428);
    c.drawRect(Rect.fromCenter(center: Offset(0, 11.5 * sc), width: 6.5 * sc, height: 1.8 * sc), cap);
    c.drawRect(Rect.fromCenter(center: Offset(0, 24.5 * sc), width: 6.5 * sc, height: 1.8 * sc), cap);
    // Swaying crimson silk tassel
    final tasselSway = math.sin(s / _loop * _tau * 6 + phaseOff - 0.8) * 2.2 * sc;
    c.drawLine(
      Offset(0, 25.4 * sc),
      Offset(tasselSway, 33 * sc),
      Paint()
        ..strokeWidth = 1.1 * sc
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFE84A5F),
    );
    c.restore();
  }

  // ------------------------------------------------------------------ foreground glowing flora & reeds
  void _foregroundFlora(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop * _tau;
    final rd = math.Random(21);
    final stem = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.0
      ..color = const Color(0xFF2E4F5E);

    // Swaying bank reeds & glowing spirit blossoms
    for (var i = 0; i < 24; i++) {
      final u = 0.08 + rd.nextDouble() * 0.78;
      final onRight = i % 3 != 0;
      final base = (onRight ? _edgeR(size, u) : _edgeL(size, u))
          .translate(onRight ? 3 + rd.nextDouble() * 14 : -(3 + rd.nextDouble() * 8), 2);
      final hh = 9 + rd.nextDouble() * 14;
      final sway = math.sin(ph * 4 + i * 0.7) * 2.4 + (rd.nextDouble() - 0.4) * 4;
      final tip = base.translate(sway, -hh);
      canvas.drawLine(base, tip, stem);
      if (i % 3 == 0) {
        // Glowing blue/gold spirit flower bud
        final col = i.isEven ? const Color(0xFF7CE8FF) : const Color(0xFFFFDF8E);
        canvas.drawCircle(tip, 4.2, Paint()..color = col.withValues(alpha: 0.18));
        canvas.drawCircle(tip, 1.5, Paint()..color = col.withValues(alpha: 0.90));
      }
    }

    // Tiny glowing wildflowers under the swing meadow
    for (var i = 0; i < 16; i++) {
      final fx = w * (0.44 + 0.48 * rd.nextDouble());
      final fy = h * (0.70 + 0.18 * rd.nextDouble());
      final sw = math.sin(ph * 5 + i) * 1.5;
      canvas.drawLine(
        Offset(fx, fy + 5),
        Offset(fx + sw, fy),
        Paint()
          ..strokeWidth = 0.8
          ..color = const Color(0xFF2B5450),
      );
      final col = i.isEven ? const Color(0xFFFFB2D0) : const Color(0xFFFFE599);
      canvas.drawCircle(Offset(fx + sw, fy), 3.4, Paint()..color = col.withValues(alpha: 0.16));
      canvas.drawCircle(Offset(fx + sw, fy), 1.2, Paint()..color = col.withValues(alpha: 0.85));
    }
  }

  // ------------------------------------------------------------------ swing & cổ trang mỹ nhân
  void _swingAndFairy(Canvas canvas, Size size, double s) {
    final h = size.height;
    // 6 velvety slow-motion pendulum cycles per 36 s loop (6.0 s per full swing)
    // with gentle hang-time easing at both apices so motion feels dreamy & fluid.
    final phase = s / 6.0 * _tau;
    final theta = 0.225 * math.sin(phase) + 0.018 * math.sin(phase * 3);
    final omega = 0.225 * math.cos(phase) + 0.054 * math.cos(phase * 3);
    final pivot = _p(size, _pivotX, _pivotY);
    final len = fullScreen ? math.min(h * 0.165, 118.0) : h * _ropeLen;
    final fScale = fullScreen ? (size.width / 395.0).clamp(0.76, 1.05) * 0.84 : 0.78;
    const ropeLocalX = 11.2;
    final ropeX = ropeLocalX * fScale;

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(theta);
    final seat = Offset(0, len);

    // Radiant golden aura (hào quang màu vàng) breathing softly with her swing
    final auraPulse = 0.5 + 0.5 * math.sin(phase * 2);
    final auraCenter = seat.translate(0, -10 * fScale);
    canvas.drawCircle(
      auraCenter,
      78 * fScale,
      Paint()
        ..shader = ui.Gradient.radial(auraCenter, 78 * fScale, [
          const Color(0xFFFFE57F).withValues(alpha: 0.34 + 0.16 * auraPulse),
          const Color(0xFFFFC14D).withValues(alpha: 0.18 + 0.10 * auraPulse),
          const Color(0xFFFF7DB8).withValues(alpha: 0.10 + 0.06 * auraPulse),
          Colors.transparent,
        ], const [0.0, 0.34, 0.64, 1.0]),
    );
    // Soft diffused golden outer glow breathing gently around her silhouette
    canvas.drawOval(
      Rect.fromCenter(center: auraCenter.translate(0, 8 * fScale), width: 92 * fScale, height: 104 * fScale),
      Paint()
        ..shader = ui.Gradient.radial(auraCenter.translate(0, 8 * fScale), 52 * fScale, [
          const Color(0xFFFFEE96).withValues(alpha: 0.16 + 0.12 * auraPulse),
          const Color(0xFFFFC95E).withValues(alpha: 0.10 + 0.08 * auraPulse),
          Colors.transparent,
        ], const [0.0, 0.55, 1.0]),
    );

    // Slender silk-gold swing ropes + delicate blossom vines aligned to her hands
    final rope = Paint()
      ..strokeWidth = 1.25 * fScale
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFE0C496);
    // Far (right) rope
    canvas.drawLine(Offset(ropeX, 0), seat.translate(ropeX, 0), rope);
    for (var i = 1; i <= 5; i++) {
      final ry = len * (i / 6.5);
      final side = (i + 1).isEven ? 1.8 * fScale : -1.8 * fScale;
      canvas.drawCircle(
        Offset(ropeX + side, ry),
        1.25 * fScale,
        Paint()..color = i.isEven ? const Color(0xFFFFB2CE) : const Color(0xFF63AD99),
      );
    }

    // Carved rosewood swing board drawn right beneath her hips & flowing skirt
    final board = RRect.fromRectAndRadius(
      Rect.fromCenter(center: seat.translate(0, 1.6 * fScale), width: 32 * fScale, height: 3.8 * fScale),
      Radius.circular(2 * fScale),
    );
    canvas.drawRRect(board, Paint()..color = const Color(0xFF5C3828));
    canvas.drawLine(
      seat.translate(-14.5 * fScale, 0.3 * fScale),
      seat.translate(14.5 * fScale, 0.3 * fScale),
      Paint()
        ..strokeWidth = 0.75 * fScale
        ..color = const Color(0xFFFFE5B0).withValues(alpha: 0.75),
    );

    // Near (left) rope drawn BEFORE her near hand so her fingers clearly grip it!
    canvas.drawLine(Offset(-ropeX, 0), seat.translate(-ropeX, 0), rope);
    for (var i = 1; i <= 5; i++) {
      final ry = len * (i / 6.5);
      final side = i.isEven ? 1.8 * fScale : -1.8 * fScale;
      canvas.drawCircle(
        Offset(-ropeX + side, ry),
        1.25 * fScale,
        Paint()..color = i.isEven ? const Color(0xFFFFB2CE) : const Color(0xFF63AD99),
      );
    }

    // Draw the graceful cổ trang mỹ nhân sitting ON the swing with both hands
    // mathematically locked onto the ropes at (-ropeLocalX, ...) & (+ropeLocalX, ...).
    canvas.save();
    canvas.translate(seat.dx, seat.dy);
    canvas.scale(fScale);
    _drawCelestialFairy(canvas, s, phase, theta, omega, ropeLocalX);
    canvas.restore();

    canvas.restore();
  }

  /// Graceful cổ trang mỹ nhân (no wings, no sideways tentacles):
  /// both porcelain arms & hands clearly gripping the two swing ropes, natural
  /// downward-draped silk sleeves, refined porcelain features, long glossy dark
  /// hair over one front shoulder, and a wide luminous rose-pink glowing skirt
  /// bathed in a warm golden aura.
  void _drawCelestialFairy(
    Canvas c,
    double s,
    double phase,
    double theta,
    double omega,
    double ropeX,
  ) {
    const porcelain = Color(0xFFFFEEE2);
    const porcelainShade = Color(0xFFE5BEB8);
    const hairDark = Color(0xFF130D24);
    const hairMid = Color(0xFF342454);

    final lag1 = math.sin(phase - 0.85);
    final lag2 = math.sin(phase - 1.55);
    final lag3 = math.sin(phase - 2.20);
    final breeze = math.sin(s / _loop * _tau * 14);
    final windX = lag1 * 8.8 + lag2 * 4.8 + breeze * 1.2;
    final windTip = lag2 * 12.2 + lag3 * 5.8 + breeze * 2.0;
    final lean = -theta * 0.16;

    // Transform a fixed rope grip point (seat-space) into the gently leaned
    // upper-body frame so her hands NEVER drift off the ropes!
    Offset toBodySpace(Offset seatPt) {
      final dx = seatPt.dx;
      final dy = seatPt.dy + 18.0;
      final cs = math.cos(-lean);
      final sn = math.sin(-lean);
      return Offset(dx * cs - dy * sn, -18.0 + dx * sn + dy * cs);
    }

    final rightGrip = toBodySpace(Offset(ropeX, -30.5));
    final leftGrip = toBodySpace(Offset(-ropeX, -28.0));

    // 1. Long flowing back ink-silk hair (graceful S-curve trailing the swing)
    final backHair = Path()
      ..moveTo(-5.8, -54)
      ..cubicTo(-1.5, -62, 6.8, -61, 8.5, -51.5)
      ..cubicTo(11.2 + windX * 0.28, -39, 12.2 + windTip * 0.42, -24, 15.2 + windTip * 0.56, -10)
      ..cubicTo(10.0 + windTip * 0.44, -9, 6.2 + windX * 0.30, -20, 3.0, -35)
      ..close();
    final hairShader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [hairMid, hairDark],
    ).createShader(const Rect.fromLTWH(-12, -64, 42, 60));
    c.drawPath(backHair, Paint()..shader = hairShader);

    // 2. Dainty cổ trang embroidered silk slippers peeking under the moving hem
    final hemSlipX = -10.5 + windTip * 0.78;
    for (final (ox, oy, shade) in [
      (hemSlipX + 4.8, 32.5, const Color(0xFFE0A7C2)),
      (hemSlipX - 1.2, 33.8, const Color(0xFFFFEAF4)),
    ]) {
      final shoe = Path()
        ..moveTo(ox + 4.0, oy - 1.8)
        ..quadraticBezierTo(ox - 1.5, oy + 2.1, ox - 5.6, oy - 0.3)
        ..quadraticBezierTo(ox - 6.6, oy - 2.4, ox - 4.0, oy - 2.3)
        ..lineTo(ox + 3.6, oy - 2.2)
        ..close();
      c.drawPath(shoe, Paint()..color = shade);
    }

    // 3. WIDE LUMINOUS ROSE-PINK BILLOWING HANFU SKIRT + GOLDEN AURA
    final glowPulse = 0.5 + 0.5 * math.sin(phase * 2);
    // Golden sunlit halo hugging her billowing rose-pink skirt
    c.drawOval(
      Rect.fromCenter(center: Offset(windX * 0.38 - 2, 10), width: 122, height: 90),
      Paint()
        ..shader = ui.Gradient.radial(Offset(windX * 0.38 - 2, 10), 61, [
          const Color(0xFFFFEA85).withValues(alpha: 0.44 + 0.18 * glowPulse),
          const Color(0xFFFFC252).withValues(alpha: 0.24 + 0.10 * glowPulse),
          const Color(0xFFFF82B8).withValues(alpha: 0.14 + 0.08 * glowPulse),
          Colors.transparent,
        ], const [0.0, 0.36, 0.68, 1.0]),
    );
    c.save();
    c.translate(0, -18);
    c.scale(1.36, 1.12);
    c.translate(0, 18);
    const hemY = 29.0;

    // Layer A — Deep rose-lotus inner underskirt
    final innerSkirt = Path()
      ..moveTo(-6, -18)
      ..cubicTo(-14.5, -6, -24.5 + windX * 0.5, 12, -27 + windTip * 0.75, hemY + 2.5)
      ..cubicTo(
        -12 + windTip * 0.9,
        hemY + 7.5 + breeze * 1.2,
        8 + windTip * 1.05,
        hemY + 5.5 - breeze,
        23 + windTip * 1.12,
        hemY - 1.5,
      )
      ..cubicTo(17.5 + windX * 0.62, 10, 11, -6, 6, -18)
      ..close();
    c.drawPath(
      innerSkirt,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFA8D0), Color(0xFFE04894)],
        ).createShader(const Rect.fromLTWH(-34, -20, 72, 58)),
    );

    // Layer B — Luminous lotus-pink pleated silk ruqun (middle flowing skirt)
    final midSkirt = Path()
      ..moveTo(-6.5, -19)
      ..cubicTo(-15.5, -7, -26 + windX * 0.45, 9, -29 + windX * 0.85, hemY - 0.5)
      ..cubicTo(
        -16 + windTip * 0.8,
        hemY + 5.5 - breeze,
        2 + windTip * 0.9,
        hemY + 6.5 + breeze * 1.1,
        19 + windTip * 0.95,
        hemY - 2.5,
      )
      ..cubicTo(15.5 + windX * 0.5, 8, 10, -7, 6.5, -19)
      ..close();
    c.drawPath(
      midSkirt,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFD8EA), Color(0xFFFF7CB9), Color(0xFFD64591)],
        ).createShader(const Rect.fromLTWH(-34, -20, 68, 56)),
    );

    // Flowing vertical silk pleats
    final pleatPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0xFFB33875).withValues(alpha: 0.30);
    for (var i = -4; i <= 4; i++) {
      final f = i / 4.0;
      final topX = f * 5.4;
      final botX = f * 19.5 + windTip * 0.82 - 3.8;
      final botY = hemY + 2.5 - f.abs() * 2.4;
      c.drawPath(
        Path()
          ..moveTo(topX, -18)
          ..quadraticBezierTo(topX * 1.85 + windX * 0.35, 4, botX, botY),
        pleatPaint,
      );
    }

    // Layer C — Glowing pearl-gold sheer overskirt catching the golden aura
    final sheerSkirt = Path()
      ..moveTo(-7, -19)
      ..cubicTo(-17.5, -9, -29 + windX * 0.55, 5, -32 + windX * 0.95, hemY - 5.5)
      ..cubicTo(
        -18 + windTip * 0.7,
        hemY + 1.5 + breeze,
        0 + windTip * 0.85,
        hemY + 2.5 - breeze,
        17 + windTip * 1.0,
        hemY - 6.5,
      )
      ..cubicTo(14.5 + windX * 0.45, 4, 9, -9, 7, -19)
      ..close();
    c.drawPath(
      sheerSkirt,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFFDF9).withValues(alpha: 0.76),
            const Color(0xFFFFCCE4).withValues(alpha: 0.52),
            const Color(0xFFFFE59A).withValues(alpha: 0.34),
          ],
        ).createShader(const Rect.fromLTWH(-36, -20, 70, 50)),
    );
    // Glowing golden embroidered hem trim
    c.drawPath(
      Path()
        ..moveTo(-32 + windX * 0.95, hemY - 5.5)
        ..cubicTo(
          -18 + windTip * 0.7,
          hemY + 1.5 + breeze,
          0 + windTip * 0.85,
          hemY + 2.5 - breeze,
          17 + windTip * 1.0,
          hemY - 6.5,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = Color.lerp(const Color(0xFFFFE28A), const Color(0xFFFFF7D6), glowPulse)!
            .withValues(alpha: 0.88),
    );
    c.restore();

    // Subtle golden sparkle motes glowing gently near her flowing pink skirt hem
    for (var i = 0; i < 6; i++) {
      final u = i / 5.0;
      final sx = (-26 + 52 * u) + windTip * 0.85 + math.sin(s * 2.2 + i * 1.9) * 3.0;
      final sy = 20.0 + (i.isEven ? 6.0 : -3.0) + math.cos(s * 1.9 + i) * 2.5;
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(s * 4.0 + i * 2.1));
      c.drawCircle(
        Offset(sx, sy),
        3.2,
        Paint()..color = const Color(0xFFFFE07D).withValues(alpha: 0.24 * tw),
      );
      c.drawCircle(
        Offset(sx, sy),
        1.0,
        Paint()..color = const Color(0xFFFFFBE6).withValues(alpha: 0.85 * tw),
      );
    }

    // 4. Upper body (leans subtly into the swing arc)
    c.save();
    c.translate(0, -18);
    c.rotate(lean);
    c.translate(0, 18);

    // 4a. FAR (RIGHT) ARM + NATURAL DRAPING SILK SLEEVE + HAND GRIPPING RIGHT ROPE
    final rShoulder = const Offset(4.8, -35.0);
    final rElbow = Offset((rShoulder.dx + rightGrip.dx) * 0.52, -29.0);
    // Soft silk bell-sleeve draping cleanly DOWNWARD from her forearm (never sideways!)
    final farSleeve = Path()
      ..moveTo(rShoulder.dx, rShoulder.dy - 1.5)
      ..quadraticBezierTo(rElbow.dx, rElbow.dy - 1.5, rightGrip.dx - 1.2, rightGrip.dy + 1.0)
      ..cubicTo(
        rightGrip.dx - 0.5 + windX * 0.14,
        rightGrip.dy + 10.5,
        rElbow.dx + 1.5 + windX * 0.20,
        rElbow.dy + 11.0,
        rShoulder.dx + 0.5,
        -22.5,
      )
      ..close();
    c.drawPath(
      farSleeve,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFEBF4), Color(0xFFF3B3D2)],
        ).createShader(Rect.fromPoints(rShoulder, rightGrip.translate(4, 14))),
    );
    // Slender porcelain right forearm reaching cleanly to grip the right rope
    final armPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.35
      ..color = porcelain;
    c.drawPath(
      Path()
        ..moveTo(rShoulder.dx, rShoulder.dy)
        ..quadraticBezierTo(rElbow.dx, rElbow.dy, rightGrip.dx, rightGrip.dy),
      armPaint,
    );
    // Delicate right hand & fingers visibly wrapping around the right rope
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: rightGrip, width: 3.4, height: 3.8),
        const Radius.circular(1.6),
      ),
      Paint()..color = porcelain,
    );
    c.drawLine(
      rightGrip.translate(-1.2, -0.7),
      rightGrip.translate(1.2, -0.7),
      Paint()
        ..strokeWidth = 0.45
        ..color = porcelainShade,
    );
    c.drawLine(
      rightGrip.translate(-1.2, 0.7),
      rightGrip.translate(1.2, 0.7),
      Paint()
        ..strokeWidth = 0.45
        ..color = porcelainShade,
    );

    // 4b. Crossed cổ trang *jiaoling* (giao lĩnh) silk bodice
    final bodice = Path()
      ..moveTo(-5.8, -36.0)
      ..cubicTo(-2.0, -38.4, 2.5, -38.4, 5.6, -36.0)
      ..lineTo(5.3, -19.0)
      ..lineTo(-5.3, -19.0)
      ..close();
    c.drawPath(
      bodice,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF7FA), Color(0xFFF6C8DF)],
        ).createShader(const Rect.fromLTWH(-7, -39, 14, 20)),
    );
    final collar = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = const Color(0xFFE05E92);
    c.drawLine(const Offset(-4.0, -37), const Offset(2.0, -24), collar);
    c.drawLine(const Offset(3.6, -37), const Offset(-0.4, -29), collar);

    // High Empire rose-gold waist sash + tiny jade pendant + soft vertical waist ribbons
    final sash = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(0, -19.8), width: 12.0, height: 3.6),
      const Radius.circular(1.8),
    );
    c.drawRRect(
      sash,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFEC5B8A), Color(0xFFC43466)],
        ).createShader(sash.outerRect),
    );
    // Gold sash trim line
    c.drawLine(
      const Offset(-5.4, -19.8),
      const Offset(5.4, -19.8),
      Paint()
        ..strokeWidth = 0.55
        ..color = const Color(0xFFFFE6A0).withValues(alpha: 0.75),
    );
    // Soft vertical waist ribbons draping down the skirt front (never sticking out)
    for (final d in [-1.4, 1.8]) {
      c.drawPath(
        Path()
          ..moveTo(d, -18.2)
          ..quadraticBezierTo(d + windX * 0.35, -3, d + windTip * 0.72, 14),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.1
          ..color = const Color(0xFFFF88B5).withValues(alpha: 0.82),
      );
    }
    c.drawCircle(Offset(windX * 0.18, -12.2), 1.5, Paint()..color = const Color(0xFF88F0D2));

    // 4c. Slender porcelain neck
    c.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-2.6, -44.2, 4.0, 8.0), const Radius.circular(2)),
      Paint()..color = porcelain,
    );

    // 4d. EXQUISITE MỸ NHÂN FACE (delicate tapered chin, gentle eyes, soft blush)
    // Soft warm moonlight halo ring behind her head
    c.drawCircle(
      const Offset(-0.6, -51.8),
      13.5,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(-0.6, -51.8), 13.5, [
          const Color(0xFFFFE9A8).withValues(alpha: 0.24),
          Colors.transparent,
        ]),
    );
    final face = Path()
      ..moveTo(-1.4, -59.0)
      ..cubicTo(4.6, -59.0, 5.2, -52.5, 4.2, -48.0)
      ..cubicTo(3.2, -44.6, 0.2, -43.5, -1.6, -43.5)
      ..cubicTo(-3.8, -43.6, -6.5, -45.2, -7.2, -48.6)
      ..cubicTo(-8.0, -53.0, -6.8, -59.0, -1.4, -59.0)
      ..close();
    c.drawPath(
      face,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF8F2), porcelain, porcelainShade],
        ).createShader(const Rect.fromLTWH(-8, -60, 14, 17)),
    );

    // Sculpted silky crown hair & soft parted bangs
    final crownHair = Path()
      ..moveTo(-7.8, -50.8)
      ..cubicTo(-8.5, -60.8, 5.4, -61.8, 6.4, -50.2)
      ..cubicTo(6.6, -47.2, 3.6, -53.2, 0.4, -55.0)
      ..cubicTo(-2.8, -55.8, -5.8, -54.0, -7.8, -50.8)
      ..close();
    c.drawPath(crownHair, Paint()..shader = hairShader);
    // Elegant double-loop cổ trang chignon
    c.drawOval(
      Rect.fromCenter(center: const Offset(2.2, -60.4), width: 7.8, height: 5.2),
      Paint()..shader = hairShader,
    );
    c.drawOval(
      Rect.fromCenter(center: const Offset(-1.2, -59.8), width: 5.2, height: 3.8),
      Paint()..shader = hairShader,
    );

    // Refined willow brows, soft expressive eyes with moonlight sparkle, peach blush & cherry smile
    final brow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.55
      ..color = const Color(0xFF3A2438);
    c.drawArc(const Rect.fromLTWH(-6.4, -54.0, 3.2, 1.4), math.pi + 0.3, math.pi - 0.6, false, brow);
    c.drawArc(const Rect.fromLTWH(-1.6, -53.9, 2.8, 1.3), math.pi + 0.3, math.pi - 0.6, false, brow);

    // Expressive dark-velvet almond eyes with tiny starlight catchlights
    final eyePaint = Paint()..color = const Color(0xFF28172E);
    c.drawOval(const Rect.fromLTWH(-6.0, -52.2, 2.5, 1.7), eyePaint);
    c.drawOval(const Rect.fromLTWH(-1.3, -52.1, 2.2, 1.6), eyePaint);
    // Soft upper lash curve
    final lash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.65
      ..color = const Color(0xFF1F1024);
    c.drawArc(const Rect.fromLTWH(-6.4, -52.5, 3.2, 1.6), math.pi + 0.15, math.pi - 0.3, false, lash);
    c.drawArc(const Rect.fromLTWH(-1.6, -52.4, 2.8, 1.5), math.pi + 0.15, math.pi - 0.3, false, lash);
    // Tiny white sparkle in eyes
    c.drawCircle(const Offset(-5.1, -51.6), 0.45, Paint()..color = Colors.white);
    c.drawCircle(const Offset(-0.5, -51.5), 0.42, Paint()..color = Colors.white);

    // Soft rose cheek blush & cherry-blossom lips
    c.drawOval(
      Rect.fromCenter(center: const Offset(-5.2, -49.2), width: 2.8, height: 1.7),
      Paint()..color = const Color(0xFFFF88A8).withValues(alpha: 0.34),
    );
    c.drawOval(
      Rect.fromCenter(center: const Offset(0.6, -49.0), width: 2.2, height: 1.4),
      Paint()..color = const Color(0xFFFF88A8).withValues(alpha: 0.28),
    );
    c.drawPath(
      Path()
        ..moveTo(-3.9, -46.8)
        ..quadraticBezierTo(-2.6, -45.6, -1.2, -46.7)
        ..quadraticBezierTo(-2.6, -47.3, -3.9, -46.8)
        ..close(),
      Paint()..color = const Color(0xFFE05A7E),
    );

    // Golden lotus hairpin + swaying pearl *buyao* (trâm cài tóc đính ngọc)
    const pinPos = Offset(4.0, -58.6);
    c.drawCircle(pinPos, 2.3, Paint()..color = const Color(0xFFFFE188));
    c.drawCircle(pinPos, 0.95, Paint()..color = const Color(0xFFFF78A4));
    final pearlX = pinPos.dx + windX * 0.16;
    c.drawLine(
      pinPos,
      Offset(pearlX, pinPos.dy + 6.4),
      Paint()
        ..strokeWidth = 0.55
        ..color = const Color(0xFFFFE6A3),
    );
    c.drawCircle(Offset(pearlX, pinPos.dy + 7.2), 1.15, Paint()..color = const Color(0xFFFFFBF0));

    // 4e. NEAR (LEFT) ARM + NATURAL DOWNWARD BELL SLEEVE + HAND GRIPPING LEFT ROPE
    final lShoulder = const Offset(-4.8, -34.8);
    final lElbow = Offset((lShoulder.dx + leftGrip.dx) * 0.54, -27.2);
    // Soft luminous silk bell sleeve hanging cleanly DOWNWARD from her left forearm
    final nearSleeve = Path()
      ..moveTo(lShoulder.dx, lShoulder.dy - 1.4)
      ..quadraticBezierTo(lElbow.dx, lElbow.dy - 1.5, leftGrip.dx + 1.4, leftGrip.dy + 1.0)
      ..cubicTo(
        leftGrip.dx + 1.2 + windX * 0.16,
        leftGrip.dy + 11.5,
        lElbow.dx + 1.0 + windX * 0.24,
        lElbow.dy + 13.0,
        lShoulder.dx + 0.8,
        -21.0,
      )
      ..close();
    c.drawPath(
      nearSleeve,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFFAFC).withValues(alpha: 0.95),
            const Color(0xFFFFC5DF).withValues(alpha: 0.86),
          ],
        ).createShader(Rect.fromPoints(lShoulder, leftGrip.translate(-4, 15))),
    );
    c.drawPath(
      nearSleeve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = const Color(0xFFFFE4A4).withValues(alpha: 0.72),
    );
    // Slender porcelain left forearm clearly connecting shoulder -> elbow -> left rope!
    c.drawPath(
      Path()
        ..moveTo(lShoulder.dx, lShoulder.dy)
        ..quadraticBezierTo(lElbow.dx, lElbow.dy, leftGrip.dx, leftGrip.dy),
      armPaint,
    );
    // Delicate left hand & curled fingers painted OVER the left rope!
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: leftGrip, width: 3.6, height: 4.0),
        const Radius.circular(1.7),
      ),
      Paint()..color = porcelain,
    );
    c.drawLine(
      leftGrip.translate(-1.3, -0.8),
      leftGrip.translate(1.3, -0.8),
      Paint()
        ..strokeWidth = 0.45
        ..color = porcelainShade,
    );
    c.drawLine(
      leftGrip.translate(-1.3, 0.7),
      leftGrip.translate(1.3, 0.7),
      Paint()
        ..strokeWidth = 0.45
        ..color = porcelainShade,
    );

    // 4f. SIGNATURE DETAIL: Glossy dark silk hair draped forward over ONE shoulder
    final frontHair = Path()
      ..moveTo(0.8, -56.2)
      ..cubicTo(4.8, -53.8, 5.4, -46.8, 4.2, -39.8)
      ..cubicTo(5.0 + windX * 0.20, -31, 4.0 + windX * 0.36, -21, 5.0 + windTip * 0.42, -9.5)
      ..cubicTo(2.5 + windTip * 0.36, -11.5, 0.8 + windX * 0.26, -16.5, -0.5 + windX * 0.18, -24.0)
      ..cubicTo(-0.9 + windX * 0.10, -33.0, -1.4, -41.0, -0.6, -48.0)
      ..cubicTo(-0.1, -52.0, 0.1, -54.8, 0.8, -56.2)
      ..close();
    c.drawPath(frontHair, Paint()..shader = hairShader);
    // Glossy moonlight & golden aura hair highlights
    c.drawPath(
      Path()
        ..moveTo(1.5, -51.5)
        ..cubicTo(2.8, -43.5, 2.8 + windX * 0.20, -31.5, 3.6 + windTip * 0.36, -13.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.65
        ..color = const Color(0xFFD6C8FF).withValues(alpha: 0.56),
    );
    c.drawPath(
      Path()
        ..moveTo(-0.3, -41.5)
        ..cubicTo(-0.5, -33.5, 0.4 + windX * 0.20, -23.5, 1.1 + windX * 0.28, -16.0),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.6
        ..color = const Color(0xFFFFDC96).withValues(alpha: 0.72),
    );

    c.restore();
  }

  // ------------------------------------------------------------------ restrained poetic fireflies & drifting petals
  void _fireflies(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop * _tau;
    final p = Paint();
    for (final f in _flies) {
      final x = w * f.bx +
          w * f.ax * math.sin(ph * f.kx + f.phase) +
          w * f.ax * 0.32 * math.sin(ph * (f.kx + 2) + f.phase * 2);
      final y = h * f.by + h * f.ay * math.cos(ph * f.ky + f.phase * 1.3);
      final pulse = math.pow(0.5 + 0.5 * math.sin(ph * f.kp + f.phase), 1.8).toDouble();
      final a = 0.18 + 0.70 * pulse;
      final col = Color.lerp(const Color(0xFFFFEA99), const Color(0xFFFFD180), f.hue)!;
      final o = Offset(x, y);
      p.color = col.withValues(alpha: 0.045 * a);
      canvas.drawCircle(o, 7.5 * f.size, p);
      p.color = col.withValues(alpha: 0.16 * a);
      canvas.drawCircle(o, 3.6 * f.size, p);
      p.color = const Color(0xFFFFFCE8).withValues(alpha: 0.48 + 0.42 * pulse);
      canvas.drawCircle(o, 1.15 * f.size, p);

      // Soft reflection when drifting above the stream
      if (y > h * 0.60 && y < h * 0.96) {
        final u = ((y - h * 0.60) / (h * 0.37)).clamp(0.0, 1.0);
        if (x > _edgeL(size, u).dx && x < _edgeR(size, u).dx) {
          p.color = col.withValues(alpha: 0.22 * a);
          canvas.drawOval(Rect.fromCenter(center: o.translate(0, 5.5), width: 5.0 * f.size, height: 1.5), p);
        }
      }
    }
  }

  void _petals(Canvas canvas, Size size, double s) {
    final ph = s / _loop;
    final p = Paint();
    for (var i = 0; i < 18; i++) {
      final k = (ph * (2 + i % 3) + i / 18) % 1.0;
      final x = size.width * (0.94 - 0.68 * k + 0.04 * math.sin(k * 10 + i));
      final y = size.height * (0.20 + 0.62 * k + 0.02 * math.cos(k * 8 + i));
      final alpha = 0.68 * math.sin(k * math.pi);
      p.color = (i.isEven ? const Color(0xFFFFBDD6) : const Color(0xFFFFE6F0))
          .withValues(alpha: alpha.clamp(0.0, 1.0));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(k * 11 + i);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 4.6, height: 2.3), p);
      canvas.restore();
    }
  }
}
