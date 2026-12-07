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
    if (widget.fixedSeconds == null) {
      _sway.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant GardenScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixedSeconds != widget.fixedSeconds) {
      _sync();
    }
  }

  void _sync() {
    final shouldRun = widget.fixedSeconds == null && !streamReduceMotion(context);
    if (!shouldRun) {
      if (_sway.isAnimating) _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    _cache.dispose();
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
    if (size.width <= 0 || size.height <= 0) return;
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
          Paint()
            ..color = StreamPalette.firefly.withValues(alpha: 0.8 * twinkle),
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
// Living Moonlit Cổ Trang Garden (v8 Painterly Redraw — 60 FPS, zero blur):
//   • Deep starlit Milky Way, radiant crescent moon & drifting moonlit clouds
//   • Luminous imperial crimson-gold Kongming sky lanterns & palace lanterns
//   • Layered misty ink-wash mountains, lakeside 2-tier moon pavilion, distant
//     pagoda, organic pines/bamboo & cascading silvery mountain waterfall
//   • Realistic winding S-curved valley river glittering with twinkling 4-point
//     starlight reflections, lotus lanterns, arched wooden moon-bridge & lush
//     multi-petal blooming colorful flowers lining both riverbanks
//   • Gnarled ancient blossom tree, flowering night-bush & 3 adorable glowing
//     spirit rabbits periodically hopping out to frolic & returning inside
//   • Refined cổ trang mỹ nhân swinging in velvety slow-motion with expressive
//     porcelain face, pearl hairpin, layered flowing hair, both hands locked on
//     both ropes, billowing multi-tiered rose-pink & champagne-gold hanfu skirt
//     & radiant golden aura
// =============================================================================

const double _loop = 36.0;
const double _tau = math.pi * 2;

const List<double> _shootStarts = [1.0, 6.2, 12.0, 17.8, 24.0, 30.2];
const double _shootDur = 1.65;

class _LivingCache {
  Size? size;
  ui.Picture? sky;
  ui.Picture? land;

  void dispose() {
    sky?.dispose();
    land?.dispose();
    sky = null;
    land = null;
    size = null;
  }
}

class _CanopyPuff {
  const _CanopyPuff(this.x, this.y, this.rx, this.ry, this.layer, this.phase);
  final double x, y, rx, ry, phase;
  final int layer;
}

final List<_CanopyPuff> _canopyPuffs = () {
  final r = math.Random(47);
  final out = <_CanopyPuff>[];
  // Organic wide sweeping silhouette heavier over the right crown and extending
  // gracefully over the swing bough on the left.
  for (var layer = 0; layer < 3; layer++) {
    final count = layer == 0 ? 22 : (layer == 1 ? 26 : 24);
    for (var i = 0; i < count; i++) {
      final a = r.nextDouble() * _tau;
      final d = math.pow(r.nextDouble(), 0.62).toDouble() * (1.02 - layer * 0.09);
      final x = math.cos(a) * d;
      final y = math.sin(a) * d * (math.sin(a) > 0 ? 0.68 : 0.92);
      out.add(
        _CanopyPuff(
          x,
          y,
          0.14 + r.nextDouble() * 0.14,
          0.11 + r.nextDouble() * 0.10,
          layer,
          r.nextDouble() * _tau,
        ),
      );
    }
  }
  return out;
}();

class _TreeBlossom {
  const _TreeBlossom(this.x, this.y, this.size, this.hue, this.phase);
  final double x, y, size, hue, phase;
}

final List<_TreeBlossom> _treeBlossoms = () {
  final r = math.Random(83);
  final out = <_TreeBlossom>[];
  for (var i = 0; i < 88; i++) {
    final a = r.nextDouble() * _tau;
    final d = math.pow(r.nextDouble(), 0.58).toDouble();
    out.add(
      _TreeBlossom(
        math.cos(a) * d,
        math.sin(a) * d * 0.78,
        1.5 + r.nextDouble() * 2.1,
        r.nextDouble(),
        r.nextDouble() * _tau,
      ),
    );
  }
  return out;
}();

class _RiverFlower {
  const _RiverFlower(
    this.u,
    this.onRight,
    this.bankOffset,
    this.stemH,
    this.paletteIdx,
    this.sizeFactor,
    this.phase,
  );
  final double u, bankOffset, stemH, sizeFactor, phase;
  final bool onRight;
  final int paletteIdx;
}

final List<_RiverFlower> _riverFlowers = () {
  final r = math.Random(109);
  final out = <_RiverFlower>[];
  // Organic botanical clusters of 2-3 blooms nestled along BOTH curving banks
  const clusterUs = [
    0.10, 0.16, 0.24, 0.31, 0.39, 0.46, 0.54, 0.61, 0.69, 0.77, 0.84, 0.91,
  ];
  var colorIdx = 0;
  for (var c = 0; c < clusterUs.length; c++) {
    final baseU = clusterUs[c];
    final onRight = c.isEven;
    final count = c >= 3 ? 3 : 2;
    for (var j = 0; j < count; j++) {
      final du = (r.nextDouble() - 0.5) * 0.045;
      out.add(
        _RiverFlower(
          (baseU + du).clamp(0.08, 0.95),
          onRight,
          3.0 + j * 4.2 + r.nextDouble() * 5.0,
          4.2 + r.nextDouble() * 6.8,
          (colorIdx++) % 5,
          0.66 + r.nextDouble() * 0.42,
          r.nextDouble() * _tau,
        ),
      );
    }
  }
  return out;
}();

class _WaterStarSpec {
  const _WaterStarSpec(this.baseU, this.lane, this.freq, this.phase, this.hue, this.sizeMul);
  final double baseU, lane, phase, sizeMul;
  final int freq, hue;
}

/// Seeded organic starlight scatter across the winding river (zero diagonal lines!).
final List<_WaterStarSpec> _waterStars = () {
  final r = math.Random(89);
  final out = <_WaterStarSpec>[];
  for (var i = 0; i < 34; i++) {
    out.add(
      _WaterStarSpec(
        0.07 + r.nextDouble() * 0.88,
        0.16 + r.nextDouble() * 0.68,
        3 + r.nextInt(5),
        r.nextDouble() * _tau,
        i % 3,
        0.72 + r.nextDouble() * 0.52,
      ),
    );
  }
  return out;
}();

class _SkyLanternSpec {
  const _SkyLanternSpec(
    this.baseX,
    this.phaseOffset,
    this.speedMul,
    this.scale,
    this.swayAmp,
    this.seed,
  );
  final double baseX, phaseOffset, speedMul, scale, swayAmp;
  final int seed;
}

const List<_SkyLanternSpec> _skyLanterns = [
  _SkyLanternSpec(0.07, 0.12, 1.0, 0.78, 0.014, 1),
  _SkyLanternSpec(0.24, 0.44, 1.0, 1.08, 0.018, 2),
  _SkyLanternSpec(0.32, 0.76, 2.0, 0.68, 0.013, 3),
  _SkyLanternSpec(0.41, 0.25, 1.0, 1.15, 0.020, 4),
  _SkyLanternSpec(0.49, 0.62, 1.0, 0.86, 0.015, 5),
  _SkyLanternSpec(0.18, 0.88, 1.0, 0.95, 0.016, 6),
  _SkyLanternSpec(0.57, 0.05, 1.0, 0.74, 0.012, 7),
  _SkyLanternSpec(0.37, 0.52, 2.0, 0.58, 0.011, 8),
  _SkyLanternSpec(0.65, 0.36, 1.0, 0.66, 0.012, 9),
  _SkyLanternSpec(0.91, 0.70, 1.0, 0.72, 0.014, 10),
];

class _RabbitSpec {
  const _RabbitSpec({
    required this.tEnter,
    required this.tPlayStart,
    required this.tPlayEnd,
    required this.tExit,
    required this.playAx,
    required this.playAy,
    required this.playBx,
    required this.playBy,
    required this.scale,
    required this.glowColor,
    required this.bodyTint,
    required this.hopPhase,
  });

  final double tEnter, tPlayStart, tPlayEnd, tExit;
  final double playAx, playAy, playBx, playBy;
  final double scale, hopPhase;
  final Color glowColor;
  final Color bodyTint;
}

/// Three glowing spirit rabbits emerging periodically from the flowering bush
/// beside the ancient tree, frolicking joyfully across the open moonlit meadow
/// cleanly below the swinging fairy, and hopping back behind the foliage.
const List<_RabbitSpec> _rabbits = [
  _RabbitSpec(
    tEnter: 6.8,
    tPlayStart: 10.6,
    tPlayEnd: 20.8,
    tExit: 24.6,
    playAx: 0.548,
    playAy: 0.778,
    playBx: 0.612,
    playBy: 0.768,
    scale: 1.04,
    glowColor: Color(0xFFFFE588),
    bodyTint: Color(0xFFFFF8E6),
    hopPhase: 0.0,
  ),
  _RabbitSpec(
    tEnter: 8.4,
    tPlayStart: 11.8,
    tPlayEnd: 21.8,
    tExit: 25.4,
    playAx: 0.744,
    playAy: 0.752,
    playBx: 0.684,
    playBy: 0.760,
    scale: 0.96,
    glowColor: Color(0xFFFFF0B8),
    bodyTint: Color(0xFFFFFCF5),
    hopPhase: 1.9,
  ),
  _RabbitSpec(
    tEnter: 10.0,
    tPlayStart: 13.0,
    tPlayEnd: 20.0,
    tExit: 23.2,
    playAx: 0.662,
    playAy: 0.816,
    playBx: 0.732,
    playBy: 0.808,
    scale: 0.86,
    glowColor: Color(0xFFFFD494),
    bodyTint: Color(0xFFFFF3E0),
    hopPhase: 3.4,
  ),
];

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

/// 14 restrained poetic fireflies drifting softly along the winding river and
/// outer tree canopy.
final List<_Fly> _flies = () {
  final r = math.Random(29);
  final out = <_Fly>[];
  for (var i = 0; i < 14; i++) {
    double bx, by, ax, ay, sz;
    if (i < 6) {
      bx = 0.08 + r.nextDouble() * 0.34;
      by = 0.60 + r.nextDouble() * 0.28;
      ax = 0.022 + r.nextDouble() * 0.024;
      ay = 0.012 + r.nextDouble() * 0.015;
      sz = 0.56 + r.nextDouble() * 0.36;
    } else if (i < 11) {
      bx = 0.74 + r.nextDouble() * 0.22;
      by = 0.24 + r.nextDouble() * 0.42;
      ax = 0.020 + r.nextDouble() * 0.022;
      ay = 0.014 + r.nextDouble() * 0.018;
      sz = 0.50 + r.nextDouble() * 0.34;
    } else {
      bx = 0.14 + r.nextDouble() * 0.26;
      by = 0.45 + r.nextDouble() * 0.14;
      ax = 0.022 + r.nextDouble() * 0.020;
      ay = 0.011 + r.nextDouble() * 0.013;
      sz = 0.44 + r.nextDouble() * 0.28;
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

  // Swing pivot anchored naturally on the sweeping gnarled left bough.
  static const double _pivotX = 0.578, _pivotY = 0.372, _ropeLen = 0.194;

  Offset _p(Size s, double fx, double fy) => Offset(s.width * fx, s.height * fy);

  // Realistic foreshortened S-curved valley river from waterfall pool (u=0)
  // curving gracefully left beneath the moon-bridge, sweeping gently right in
  // the mid valley, and opening lushly toward the lower-left foreground (u=1).
  double _riverY(Size s, double u) =>
      s.height * (0.548 + 0.472 * math.pow(u.clamp(0.0, 1.0), 1.16));

  double _riverCenterX(Size s, double u) {
    final uc = u.clamp(0.0, 1.0);
    final base = 0.354 - 0.162 * uc;
    final meander = -0.112 * math.sin(uc * math.pi * 2.02);
    return s.width * (base + meander);
  }

  double _riverHalfW(Size s, double u) {
    final uc = u.clamp(0.0, 1.0);
    return s.width * (0.015 + 0.172 * math.pow(uc, 1.52));
  }

  Offset _edgeL(Size s, double u) =>
      Offset(_riverCenterX(s, u) - _riverHalfW(s, u), _riverY(s, u));

  Offset _edgeR(Size s, double u) =>
      Offset(_riverCenterX(s, u) + _riverHalfW(s, u), _riverY(s, u));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if (cache.size != size) {
      cache.sky?.dispose();
      cache.land?.dispose();
      cache.size = size;
      cache.sky = _recordSky(size);
      cache.land = _recordLand(size);
    }
    final s = fixed ?? (animate ? time.value * _loop : 15.8);

    canvas.drawPicture(cache.sky!);
    _stars(canvas, size, s);
    _moonlitClouds(canvas, size, s);
    if (animate || fixed != null) _shooting(canvas, size, s);
    _risingSkyLanterns(canvas, size, s);
    canvas.drawPicture(cache.land!);
    _valleyMistAndWaterfall(canvas, size, s);
    _waterAndStarlight(canvas, size, s);
    _bridge(canvas, size);
    _riversideFlowers(canvas, size, s);
    _bushBack(canvas, size);
    _spiritRabbits(canvas, size, s);
    _bushFront(canvas, size, s);
    _canopyAndLanterns(canvas, size, s);
    _swingAndFairy(canvas, size, s);
    _fireflies(canvas, size, s);
    _petals(canvas, size, s);
  }

  @override
  bool shouldRepaint(covariant _LivingPainter old) =>
      old.animate != animate ||
      old.fixed != fixed ||
      old.fullScreen != fullScreen;

  // ------------------------------------------------------------------ 4-point starlight helper
  void _drawFourPointStar(
    Canvas c,
    Offset center,
    double rx,
    double ry,
    Color color,
    double alpha,
  ) {
    if (alpha <= 0.01) return;
    final k = 0.105;
    final p = Path()
      ..moveTo(center.dx, center.dy - ry)
      ..quadraticBezierTo(
        center.dx + rx * k,
        center.dy - ry * k,
        center.dx + rx,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + rx * k,
        center.dy + ry * k,
        center.dx,
        center.dy + ry,
      )
      ..quadraticBezierTo(
        center.dx - rx * k,
        center.dy + ry * k,
        center.dx - rx,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - rx * k,
        center.dy - ry * k,
        center.dx,
        center.dy - ry,
      )
      ..close();
    c.drawPath(p, Paint()..color = color.withValues(alpha: alpha.clamp(0.0, 1.0)));
  }

  // ------------------------------------------------------------------ sky (cached ui.Picture, zero MaskFilter.blur)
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
            Color(0xFF05060F),
            Color(0xFF0C1132),
            Color(0xFF1A1E50),
            Color(0xFF2D2762),
            Color(0xFF473778),
            Color(0xFF121830),
          ],
          stops: [0.0, 0.22, 0.42, 0.56, 0.68, 0.85],
        ).createShader(rect),
    );

    // Gossamer Milky Way (Ngân Hà) via soft radial puffs + micro stardust (zero blur pass!)
    final dustRng = math.Random(71);
    for (var i = 0; i < 28; i++) {
      final t = i / 27.0;
      final bx = w * (0.02 + 0.96 * t);
      final by = h * (0.44 - 0.37 * t - 0.045 * math.sin(t * math.pi));
      final rad = w * (0.11 + 0.05 * math.sin(t * math.pi));
      final col = i.isEven
          ? const Color(0xFF93A8FF)
          : (i % 3 == 0 ? const Color(0xFFE7C8FF) : const Color(0xFFB5A4FF));
      c.drawCircle(
        Offset(bx, by),
        rad,
        Paint()
          ..shader = ui.Gradient.radial(Offset(bx, by), rad, [
            col.withValues(alpha: 0.048),
            col.withValues(alpha: 0.016),
            Colors.transparent,
          ], const [0.0, 0.48, 1.0]),
      );
    }
    final dustPaint = Paint();
    for (var i = 0; i < 120; i++) {
      final t = dustRng.nextDouble();
      final spread = (dustRng.nextDouble() - 0.5) + (dustRng.nextDouble() - 0.5);
      final x = w * (0.02 + 0.96 * t) + spread * w * 0.055;
      final y = h * (0.44 - 0.37 * t - 0.045 * math.sin(t * math.pi)) +
          spread * h * 0.055;
      if (y < 2 || y > h * 0.52) continue;
      dustPaint.color = (i % 3 == 0
              ? const Color(0xFFFFECCE)
              : const Color(0xFFDCE6FF))
          .withValues(alpha: 0.16 + dustRng.nextDouble() * 0.38);
      c.drawCircle(Offset(x, y), 0.35 + dustRng.nextDouble() * 0.65, dustPaint);
    }

    // Soft rose-gold & lavender moonlight horizon atmospheric veil
    c.drawRect(
      Rect.fromLTWH(0, h * 0.36, w, h * 0.26),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFF8C72C9).withValues(alpha: 0.16),
            const Color(0xFFEABCA8).withValues(alpha: 0.12),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 0.78, 1.0],
        ).createShader(Rect.fromLTWH(0, h * 0.36, w, h * 0.26)),
    );

    // Radiant silver-gold crescent moon neatly framed in upper-left sky
    final mc = Offset(w * 0.148, h * 0.205);
    final mr = math.min(w * 0.049, 19.5);
    c.drawCircle(
      mc,
      mr * 6.4,
      Paint()
        ..shader = ui.Gradient.radial(mc, mr * 6.4, [
          const Color(0xFFFFF4D2).withValues(alpha: 0.22),
          const Color(0xFFAEBFFF).withValues(alpha: 0.11),
          const Color(0xFF6B7CE0).withValues(alpha: 0.04),
          Colors.transparent,
        ], const [0.0, 0.26, 0.58, 1.0]),
    );
    c.drawCircle(
      mc,
      mr * 2.2,
      Paint()
        ..shader = ui.Gradient.radial(mc, mr * 2.2, [
          const Color(0xFFFFF9E3).withValues(alpha: 0.34),
          const Color(0xFFFFE09E).withValues(alpha: 0.10),
          Colors.transparent,
        ], const [0.0, 0.52, 1.0]),
    );
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: mc, radius: mr)),
      Path()
        ..addOval(
          Rect.fromCircle(
            center: mc.translate(mr * 0.42, -mr * 0.16),
            radius: mr * 0.87,
          ),
        ),
    );
    c.drawPath(
      crescent,
      Paint()
        ..shader = ui.Gradient.radial(
          mc.translate(-mr * 0.25, mr * 0.1),
          mr * 1.35,
          const [Color(0xFFFFFFF7), Color(0xFFFFEEB8), Color(0xFFF2C872)],
          const [0.0, 0.55, 1.0],
        ),
    );
    return rec.endRecording();
  }

  // ------------------------------------------------------------------ animated moonlit clouds
  void _moonlitClouds(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop;
    const specs = [
      (0.18, 0.235, 0.26, 0.036, 0.045, 0.085),
      (0.42, 0.175, 0.22, 0.028, 0.035, 0.055),
      (0.28, 0.355, 0.32, 0.032, 0.050, 0.075),
      (0.08, 0.315, 0.24, 0.026, 0.040, 0.065),
    ];
    for (var i = 0; i < specs.length; i++) {
      final (bx, by, rw, rh, drift, alpha) = specs[i];
      final dx = math.sin(ph * _tau + i * 1.6) * w * drift;
      final cx = w * bx + dx;
      final cy = h * by;
      final cw = w * rw;
      final ch = h * rh;
      for (final (ox, oy, sw, sh, mul) in const [
        (-0.26, 0.12, 0.62, 0.80, 0.72),
        (0.0, -0.05, 0.85, 1.0, 1.0),
        (0.28, 0.14, 0.58, 0.76, 0.68),
      ]) {
        final center = Offset(cx + cw * ox, cy + ch * oy);
        final rect = Rect.fromCenter(center: center, width: cw * sw, height: ch * sh);
        canvas.drawOval(
          rect,
          Paint()
            ..shader = RadialGradient(
              colors: [
                const Color(0xFFDDE4FF).withValues(alpha: alpha * mul),
                const Color(0xFF9EA8E8).withValues(alpha: alpha * mul * 0.35),
                Colors.transparent,
              ],
              stops: const [0.0, 0.52, 1.0],
            ).createShader(rect),
        );
      }
    }
  }

  // ------------------------------------------------------------------ twinkling stars & meteors
  void _stars(Canvas canvas, Size size, double s) {
    final r = math.Random(17);
    final p = Paint();
    for (var i = 0; i < 88; i++) {
      final x = r.nextDouble() * size.width;
      final y = r.nextDouble() * size.height * 0.49;
      final rad = 0.42 + r.nextDouble() * 1.10;
      final base = 0.26 + r.nextDouble() * 0.46;
      final k = 2 + r.nextInt(6);
      final ph = r.nextDouble() * _tau;
      final tw = 0.5 + 0.5 * math.sin(s / _loop * _tau * k + ph);
      final a = (base * (0.38 + 0.62 * tw)).clamp(0.0, 1.0);
      final col = Color.lerp(
        const Color(0xFFDCE7FF),
        const Color(0xFFFFEAC2),
        (i % 5) / 4,
      )!;
      p.color = col.withValues(alpha: a);
      canvas.drawCircle(Offset(x, y), rad, p);
      if (rad > 1.18 && tw > 0.60) {
        final sp = 3.2 + tw * 2.2;
        _drawFourPointStar(canvas, Offset(x, y), sp, sp, col, a * 0.92);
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
        size.width * (0.50 + 0.38 * r.nextDouble()),
        size.height * (0.12 + 0.14 * r.nextDouble()),
      );
      final ang = math.pi * (0.83 + 0.05 * r.nextDouble());
      final u = base / _shootDur;
      if (u < 0 || u > 1.35) continue;
      final dir = Offset(math.cos(ang), math.sin(ang));
      final travel = size.width * 0.50;
      final uc = u.clamp(0.0, 1.0);
      final ease = 1 - math.pow(1 - uc, 1.85).toDouble();
      final head = start + dir * (travel * ease);
      final a = (u < 0.14
              ? u / 0.14
              : (u > 1 ? (1.35 - u) / 0.35 : 1.0 - 0.25 * u))
          .clamp(0.0, 1.0);
      final tailLen = 135.0 * (0.32 + 0.68 * math.min(1.0, uc * 3));
      final tail = head - dir * tailLen;
      for (final spec in const [
        [5.5, 0.20],
        [2.4, 0.55],
        [1.1, 1.0],
      ]) {
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = spec[0]
            ..shader = ui.Gradient.linear(
              tail,
              head,
              [
                Colors.transparent,
                const Color(0xFF96B2FF).withValues(alpha: a * spec[1] * 0.26),
                const Color(0xFFFFD8EC).withValues(alpha: a * spec[1] * 0.60),
                Colors.white.withValues(alpha: a * spec[1]),
              ],
              const [0.0, 0.45, 0.82, 1.0],
            ),
        );
      }
      canvas.drawCircle(
        head,
        10.5,
        Paint()
          ..shader = ui.Gradient.radial(head, 10.5, [
            const Color(0xFFFFEAB0).withValues(alpha: 0.72 * a),
            Colors.white.withValues(alpha: 0.18 * a),
            Colors.transparent,
          ], const [0.0, 0.36, 1.0]),
      );
      _drawFourPointStar(canvas, head, 4.8, 4.8, Colors.white, a);
    }
  }

  // ------------------------------------------------------------------ luminous Kongming sky lanterns
  void _risingSkyLanterns(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final scBase = (w / 390.0).clamp(0.84, 1.18);
    for (final spec in _skyLanterns) {
      final u = (s / _loop * spec.speedMul + spec.phaseOffset) % 1.0;
      final x = w * spec.baseX +
          math.sin(u * _tau + spec.seed * 1.3) * w * spec.swayAmp;
      final y = h * (0.48 - 0.35 * u);
      // Keep lanterns clear of the crescent moon core
      final moonDx = (x - w * 0.148) / w;
      final moonDy = (y - h * 0.205) / h;
      if (moonDx * moonDx + moonDy * moonDy < 0.0045) continue;

      final fade = math.sin(u * math.pi).clamp(0.0, 1.0);
      if (fade < 0.04) continue;
      final depthScale = spec.scale * scBase * (0.72 + 0.38 * (1 - u * 0.55));
      final flicker = 0.88 + 0.12 * math.sin(s * 2.4 + spec.seed * 2.1);
      final tilt = math.cos(u * _tau + spec.seed) * 0.065;
      _drawKongmingLantern(canvas, Offset(x, y), depthScale, fade, flicker, tilt);
    }
  }

  /// Exquisite jewel-toned translucent silk Kongming sky lantern:
  /// imperial ruby-crimson crown → luminous amber-vermilion silk → warm golden
  /// candle heart, bamboo ribs, wood base hoop & warm atmospheric bloom.
  void _drawKongmingLantern(
    Canvas c,
    Offset center,
    double sc,
    double fade,
    double flicker,
    double tilt,
  ) {
    final bw = 11.2 * sc;
    final bh = 14.5 * sc;
    final hw = bw * 0.5;
    final hh = bh * 0.5;
    final baseW = hw * 0.56;

    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(tilt);

    // Wide warm coral-gold atmospheric halo
    c.drawCircle(
      Offset(0, hh * 0.16),
      bw * 2.55,
      Paint()
        ..shader = ui.Gradient.radial(Offset(0, hh * 0.16), bw * 2.55, [
          const Color(0xFFFFC560).withValues(alpha: 0.38 * fade * flicker),
          const Color(0xFFFF5C48).withValues(alpha: 0.19 * fade * flicker),
          const Color(0xFFB81C44).withValues(alpha: 0.06 * fade),
          Colors.transparent,
        ], const [0.0, 0.36, 0.68, 1.0]),
    );

    // Tapered classic Kongming paper-lantern dome path
    final dome = Path()
      ..moveTo(-baseW, hh)
      ..cubicTo(-hw * 1.08, hh * 0.18, -hw * 1.06, -hh * 0.72, 0, -hh)
      ..cubicTo(hw * 1.06, -hh * 0.72, hw * 1.08, hh * 0.18, baseW, hh)
      ..close();

    // Rich jewel-toned silk gradient: warm candle heart -> honey gold -> vermilion coral -> imperial ruby crown
    final flameCenter = Offset(0, hh * 0.42);
    c.drawPath(
      dome,
      Paint()
        ..shader = ui.Gradient.radial(flameCenter, bh * 0.96, [
          const Color(0xFFFFFFEC).withValues(alpha: 0.99 * fade),
          const Color(0xFFFFCA52).withValues(alpha: 0.97 * fade),
          const Color(0xFFEF4B38).withValues(alpha: 0.95 * fade),
          const Color(0xFF96133A).withValues(alpha: 0.94 * fade),
        ], const [0.0, 0.23, 0.56, 1.0]),
    );

    // Subtle internal curved bamboo ribs for authentic craftsmanship
    final ribPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55 * sc
      ..color = const Color(0xFF7D142E).withValues(alpha: 0.38 * fade);
    for (final sgn in const [-1.0, 1.0]) {
      c.drawPath(
        Path()
          ..moveTo(sgn * baseW * 0.55, hh)
          ..cubicTo(
            sgn * hw * 0.56,
            hh * 0.12,
            sgn * hw * 0.50,
            -hh * 0.66,
            0,
            -hh * 0.98,
          ),
        ribPaint,
      );
    }

    // Soft gold highlight rim on top crown
    c.drawPath(
      dome,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.55 * sc
        ..color = const Color(0xFFFFD488).withValues(alpha: 0.42 * fade),
    );

    // Crisp dark mahogany open base hoop & glowing golden candle ember
    final baseRect = Rect.fromCenter(
      center: Offset(0, hh),
      width: baseW * 2.04,
      height: 2.1 * sc,
    );
    c.drawOval(
      baseRect,
      Paint()..color = const Color(0xFF42181B).withValues(alpha: 0.92 * fade),
    );
    c.drawOval(
      baseRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6 * sc
        ..color = const Color(0xFFFFC974).withValues(alpha: 0.68 * fade),
    );
    c.drawCircle(
      Offset(0, hh - 0.8 * sc),
      1.7 * sc * flicker,
      Paint()..color = const Color(0xFFFFFBE0).withValues(alpha: 0.95 * fade),
    );
    c.restore();
  }

  // ------------------------------------------------------------------ land + mountains + pavilions + river bed + ancient tree (cached)
  ui.Picture _recordLand(Size size) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final w = size.width, h = size.height;
    final sc = (w / 390.0).clamp(0.82, 1.25);

    // 1. Far misty ink-wash shan shui mountain range
    final farMtn = Path()
      ..moveTo(0, h * 0.54)
      ..cubicTo(w * 0.05, h * 0.42, w * 0.09, h * 0.375, w * 0.145, h * 0.415)
      ..cubicTo(w * 0.21, h * 0.46, w * 0.25, h * 0.415, w * 0.31, h * 0.445)
      ..cubicTo(w * 0.38, h * 0.478, w * 0.43, h * 0.382, w * 0.505, h * 0.412)
      ..cubicTo(w * 0.58, h * 0.445, w * 0.66, h * 0.40, w * 0.76, h * 0.435)
      ..cubicTo(w * 0.85, h * 0.465, w * 0.93, h * 0.395, w, h * 0.425)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      farMtn,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF342A66), Color(0xFF211C4A), Color(0xFF141336)],
        ).createShader(Rect.fromLTWH(0, h * 0.37, w, h * 0.26)),
    );
    // Soft moonlit ridge highlight on the moon-facing (left) peak slopes
    final peakGlow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFFB5BEFF).withValues(alpha: 0.20),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, h * 0.37, w * 0.56, h * 0.16));
    c.drawPath(
      Path()
        ..moveTo(0, h * 0.54)
        ..cubicTo(w * 0.05, h * 0.42, w * 0.09, h * 0.375, w * 0.145, h * 0.415)
        ..lineTo(w * 0.11, h * 0.50)
        ..lineTo(0, h * 0.55)
        ..close(),
      peakGlow,
    );
    c.drawPath(
      Path()
        ..moveTo(w * 0.38, h * 0.47)
        ..cubicTo(w * 0.43, h * 0.382, w * 0.47, h * 0.395, w * 0.505, h * 0.412)
        ..lineTo(w * 0.46, h * 0.50)
        ..close(),
      peakGlow,
    );

    // Distant tiny 3-tier mist-veiled pagoda silhouette on far-left hill
    _drawDistantPagoda(c, Offset(w * 0.088, h * 0.464), sc * 0.62);

    // 2. Mid mountain cliffs & rocky promontory with cleft for waterfall
    final midMtn = Path()
      ..moveTo(0, h * 0.555)
      ..cubicTo(w * 0.06, h * 0.505, w * 0.13, h * 0.515, w * 0.20, h * 0.495)
      ..cubicTo(w * 0.25, h * 0.482, w * 0.305, h * 0.486, w * 0.342, h * 0.500)
      // waterfall notch
      ..lineTo(w * 0.360, h * 0.502)
      ..cubicTo(w * 0.415, h * 0.482, w * 0.48, h * 0.535, w * 0.56, h * 0.548)
      ..cubicTo(w * 0.68, h * 0.565, w * 0.80, h * 0.515, w * 0.92, h * 0.532)
      ..lineTo(w, h * 0.525)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      midMtn,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF211E4B), Color(0xFF131535), Color(0xFF0C1026)],
        ).createShader(Rect.fromLTWH(0, h * 0.48, w, h * 0.28)),
    );

    // Sculpted organic cliff pines & delicate bamboo silhouettes framing the ridge
    _drawOrganicRidgeTrees(c, size, sc);

    // Detailed 2-tier classical cổ trang moon pavilion on the lakeside cliff
    _drawPavilion(c, Offset(w * 0.252, h * 0.490), sc);

    // 3. Layered enchanted rolling meadows (mid terrace + foreground meadow)
    final midHill = Path()
      ..moveTo(0, h * 0.578)
      ..cubicTo(w * 0.15, h * 0.545, w * 0.28, h * 0.556, w * 0.42, h * 0.566)
      ..cubicTo(w * 0.58, h * 0.578, w * 0.76, h * 0.558, w, h * 0.575)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      midHill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF17273C), Color(0xFF0E1A2E), Color(0xFF070D19)],
        ).createShader(Rect.fromLTWH(0, h * 0.54, w, h * 0.46)),
    );

    final fgMeadow = Path()
      ..moveTo(0, h * 0.642)
      ..cubicTo(w * 0.16, h * 0.618, w * 0.34, h * 0.635, w * 0.52, h * 0.640)
      ..cubicTo(w * 0.70, h * 0.646, w * 0.84, h * 0.625, w, h * 0.638)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    c.drawPath(
      fgMeadow,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF15293A),
            Color(0xFF0D1B2A),
            Color(0xFF070C17),
            Color(0xFF05060D),
          ],
          stops: [0.0, 0.34, 0.74, 1.0],
        ).createShader(Rect.fromLTWH(0, h * 0.61, w, h * 0.39)),
    );

    // Subtle moonlit contour sheen on the right meadow clearing where the rabbits play
    c.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.68, h * 0.785),
        width: w * 0.46,
        height: h * 0.13,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.68, h * 0.785),
          w * 0.24,
          [
            const Color(0xFF2D5668).withValues(alpha: 0.34),
            const Color(0xFF1A3648).withValues(alpha: 0.13),
            Colors.transparent,
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // 4. Realistic winding S-curved valley river bed with recessed mossy banks
    final bed = Path()..moveTo(_edgeL(size, 0).dx, _edgeL(size, 0).dy);
    const steps = 36;
    for (var i = 1; i <= steps; i++) {
      final p = _edgeL(size, i / steps);
      bed.lineTo(p.dx, p.dy);
    }
    for (var i = steps; i >= 0; i--) {
      final p = _edgeR(size, i / steps);
      bed.lineTo(p.dx, p.dy);
    }
    bed.close();

    // Recessed earthy mossy bank shadow framing the water
    final bankShadow = Path()..moveTo(_edgeL(size, 0).dx - 2, _edgeL(size, 0).dy - 1);
    for (var i = 1; i <= steps; i++) {
      final u = i / steps;
      final p = _edgeL(size, u);
      bankShadow.lineTo(p.dx - (2.2 + 4.5 * u), p.dy - 1.2);
    }
    for (var i = steps; i >= 0; i--) {
      final u = i / steps;
      final p = _edgeR(size, u);
      bankShadow.lineTo(p.dx + (2.2 + 4.5 * u), p.dy - 1.2);
    }
    bankShadow.close();
    c.drawPath(bankShadow, Paint()..color = const Color(0xFF060E1B));

    // Deep twilight-sapphire river water fill
    c.drawPath(
      bed,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF335B96),
            Color(0xFF1C4177),
            Color(0xFF102A55),
            Color(0xFF091834),
          ],
          stops: [0.0, 0.30, 0.68, 1.0],
        ).createShader(Rect.fromLTWH(0, h * 0.54, w * 0.52, h * 0.48)),
    );

    // Inner moonlit center-current sheen (gives realistic depth vs darker banks)
    final centerChannel = Path()..moveTo(_riverCenterX(size, 0) - 1, _riverY(size, 0));
    for (var i = 1; i <= steps; i++) {
      final u = i / steps;
      centerChannel.lineTo(
        _riverCenterX(size, u) - _riverHalfW(size, u) * 0.56,
        _riverY(size, u),
      );
    }
    for (var i = steps; i >= 0; i--) {
      final u = i / steps;
      centerChannel.lineTo(
        _riverCenterX(size, u) + _riverHalfW(size, u) * 0.56,
        _riverY(size, u),
      );
    }
    centerChannel.close();
    c.drawPath(
      centerChannel,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF7CAEE8).withValues(alpha: 0.36),
            const Color(0xFF4780BE).withValues(alpha: 0.28),
            const Color(0xFF2B5B96).withValues(alpha: 0.24),
            const Color(0xFF163563).withValues(alpha: 0.14),
          ],
          stops: const [0.0, 0.32, 0.72, 1.0],
        ).createShader(Rect.fromLTWH(0, h * 0.54, w * 0.50, h * 0.48)),
    );

    // Subtle silvery waterline edge highlight
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0xFFA8CEFF).withValues(alpha: 0.28);
    final rimL = Path()..moveTo(_edgeL(size, 0).dx, _edgeL(size, 0).dy);
    final rimR = Path()..moveTo(_edgeR(size, 0).dx, _edgeR(size, 0).dy);
    for (var i = 1; i <= steps; i++) {
      final u = i / steps;
      rimL.lineTo(_edgeL(size, u).dx, _edgeL(size, u).dy);
      rimR.lineTo(_edgeR(size, u).dx, _edgeR(size, u).dy);
    }
    c.drawPath(rimL, rimPaint);
    c.drawPath(rimR, rimPaint);

    // Understated smooth dark mossy river pebbles nestled softly at the waterline
    final st = math.Random(19);
    for (var i = 0; i < 12; i++) {
      final u = 0.12 + st.nextDouble() * 0.76;
      final onRight = i.isEven;
      final e = onRight ? _edgeR(size, u) : _edgeL(size, u);
      final off = onRight ? 2.5 + st.nextDouble() * 4.5 : -(2.5 + st.nextDouble() * 4.5);
      final pSc = 0.55 + 0.65 * u;
      final rc = Rect.fromCenter(
        center: e.translate(off, 1.0),
        width: (6.0 + st.nextDouble() * 6.5) * pSc,
        height: (2.8 + st.nextDouble() * 2.6) * pSc,
      );
      c.drawOval(
        rc,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3E4D6B), Color(0xFF141B2D)],
          ).createShader(rc),
      );
      c.drawArc(
        rc.deflate(0.4),
        math.pi * 1.05,
        math.pi * 0.75,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.55
          ..color = const Color(0xFFC2D8FF).withValues(alpha: 0.25),
      );
    }

    // 5. Gnarled ancient blossom tree trunk & sweeping boughs on the right
    _tree(c, size);
    return rec.endRecording();
  }

  /// Tiny distant 3-tier pagoda silhouette emerging from the left mountain mist.
  void _drawDistantPagoda(Canvas c, Offset base, double sc) {
    final sil = Paint()..color = const Color(0xFF1D1846);
    c.drawCircle(
      base.translate(0, -10 * sc),
      10 * sc,
      Paint()
        ..shader = ui.Gradient.radial(base.translate(0, -10 * sc), 10 * sc, [
          const Color(0xFFFFD885).withValues(alpha: 0.24),
          Colors.transparent,
        ]),
    );
    for (var tier = 0; tier < 3; tier++) {
      final ty = base.dy - tier * 6.2 * sc;
      final tw = (13.0 - tier * 2.6) * sc;
      c.drawRect(
        Rect.fromCenter(center: Offset(base.dx, ty - 2.4 * sc), width: tw * 0.56, height: 4.8 * sc),
        sil,
      );
      final roof = Path()
        ..moveTo(base.dx - tw * 0.65, ty - 4.4 * sc)
        ..quadraticBezierTo(base.dx, ty - 7.8 * sc, base.dx + tw * 0.65, ty - 4.4 * sc)
        ..lineTo(base.dx + tw * 0.35, ty - 4.8 * sc)
        ..lineTo(base.dx - tw * 0.35, ty - 4.8 * sc)
        ..close();
      c.drawPath(roof, sil);
      if (tier < 2) {
        c.drawCircle(
          Offset(base.dx, ty - 2.5 * sc),
          0.95 * sc,
          Paint()..color = const Color(0xFFFFE19C).withValues(alpha: 0.72),
        );
      }
    }
    c.drawLine(
      Offset(base.dx, base.dy - 19 * sc),
      Offset(base.dx, base.dy - 23.5 * sc),
      Paint()
        ..strokeWidth = 0.75 * sc
        ..color = const Color(0xFF9E94D8).withValues(alpha: 0.5),
    );
  }

  /// Layered organic gnarled cliff pines and delicate misty bamboo groves.
  void _drawOrganicRidgeTrees(Canvas c, Size size, double sc) {
    final w = size.width, h = size.height;
    final darkPine = Paint()..color = const Color(0xFF111532);
    final midPine = Paint()..color = const Color(0xFF1A2245);
    final rimLeaf = Paint()..color = const Color(0xFF566B9E).withValues(alpha: 0.25);

    // Organic sculpted cliff pines (layered irregular canopies, zero rigid triangles!)
    const pines = [
      (0.045, 0.538, 1.05),
      (0.105, 0.520, 0.92),
      (0.165, 0.512, 1.12),
      (0.205, 0.502, 0.78),
      (0.305, 0.496, 0.84),
      (0.422, 0.504, 0.95),
      (0.468, 0.525, 0.78),
    ];
    for (final (px, py, ps) in pines) {
      final bx = w * px, by = h * py;
      final s = sc * ps;
      // Gently curved trunk
      c.drawPath(
        Path()
          ..moveTo(bx, by + 2 * s)
          ..quadraticBezierTo(bx + 1.4 * s, by - 7 * s, bx - 0.5 * s, by - 15 * s),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 * s
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF0E1029),
      );
      // 3 tiered organic pine bough clouds
      for (final (ox, oy, rw, rh) in const [
        (-1.2, -7.0, 11.5, 4.2),
        (1.6, -11.2, 9.6, 3.8),
        (-0.4, -15.2, 7.2, 3.3),
      ]) {
        final r = Rect.fromCenter(
          center: Offset(bx + ox * s, by + oy * s),
          width: rw * s,
          height: rh * s,
        );
        c.drawOval(r, darkPine);
        c.drawOval(r.translate(0.5 * s, -0.5 * s).deflate(0.8 * s), midPine);
        c.drawOval(
          Rect.fromCenter(
            center: Offset(bx + (ox - 1.2) * s, by + (oy - 0.9) * s),
            width: rw * 0.48 * s,
            height: rh * 0.36 * s,
          ),
          rimLeaf,
        );
      }
    }

    // Slender bamboo stalks curving gracefully beside the pavilion & left cliff
    final bambooStalk = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * sc
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF1F3854).withValues(alpha: 0.78);
    final bambooLeaf = Paint()..color = const Color(0xFF284C64).withValues(alpha: 0.72);
    for (final (fx, fy, lean, len) in const [
      (0.292, 0.500, 4.5, 16.0),
      (0.299, 0.502, 7.0, 19.5),
      (0.212, 0.502, -5.0, 15.5),
      (0.025, 0.552, 5.5, 22.0),
      (0.036, 0.556, 8.5, 18.0),
    ]) {
      final base = Offset(w * fx, h * fy);
      final tip = base.translate(lean * sc, -len * sc);
      c.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..quadraticBezierTo(base.dx + lean * 0.35 * sc, base.dy - len * 0.55 * sc, tip.dx, tip.dy),
        bambooStalk,
      );
      for (final (dx, dy, ang) in const [(-2.2, 2.0, -0.6), (2.4, 3.0, 0.5), (0.2, -0.6, 0.1)]) {
        c.save();
        c.translate(tip.dx + dx * sc, tip.dy + dy * sc);
        c.rotate(ang);
        c.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 4.5 * sc, height: 1.4 * sc),
          bambooLeaf,
        );
        c.restore();
      }
    }
  }

  /// Detailed 2-tier upturned-eave cổ trang Moon Pavilion with glowing interior
  /// lantern, carved pillars, stone terrace & silver-moonlit curved roof eaves.
  void _drawPavilion(Canvas c, Offset base, double sc) {
    final sil = Paint()..color = const Color(0xFF120F2B);
    final lacquer = Paint()..color = const Color(0xFF3A1C35);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * sc
      ..color = const Color(0xFFD8D0FF).withValues(alpha: 0.55);

    // Warm golden ambient lantern glow pouring out of the pavilion
    c.drawCircle(
      base.translate(0, -7 * sc),
      15.5 * sc,
      Paint()
        ..shader = ui.Gradient.radial(base.translate(0, -7 * sc), 15.5 * sc, [
          const Color(0xFFFFDA80).withValues(alpha: 0.54),
          const Color(0xFFFF9A4D).withValues(alpha: 0.22),
          Colors.transparent,
        ], const [0.0, 0.45, 1.0]),
    );

    // Two-stepped stone cliff terrace foundation
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: base.translate(0, 1.4 * sc), width: 27 * sc, height: 3.4 * sc),
        Radius.circular(1.0 * sc),
      ),
      Paint()..color = const Color(0xFF1D1B3F),
    );
    c.drawRect(
      Rect.fromCenter(center: base.translate(0, -0.6 * sc), width: 22 * sc, height: 2.0 * sc),
      Paint()..color = const Color(0xFF282652),
    );
    c.drawLine(
      base.translate(-11 * sc, -1.6 * sc),
      base.translate(11 * sc, -1.6 * sc),
      Paint()
        ..strokeWidth = 0.7 * sc
        ..color = const Color(0xFFC8CEFF).withValues(alpha: 0.40),
    );

    // Glowing interior chamber window
    c.drawRect(
      Rect.fromCenter(center: base.translate(0, -6.2 * sc), width: 9.5 * sc, height: 7.5 * sc),
      Paint()
        ..shader = ui.Gradient.radial(base.translate(0, -6.2 * sc), 6.5 * sc, [
          const Color(0xFFFFF4C8).withValues(alpha: 0.86),
          const Color(0xFFFFB45C).withValues(alpha: 0.36),
          Colors.transparent,
        ], const [0.0, 0.55, 1.0]),
    );

    // 4 slender red-lacquer pillars + carved balustrade railing
    for (final dx in const [-8.0, -3.0, 3.0, 8.0]) {
      c.drawLine(
        base.translate(dx * sc, -1.2 * sc),
        base.translate(dx * sc, -10.8 * sc),
        Paint()
          ..strokeWidth = 1.25 * sc
          ..color = const Color(0xFF2C1736),
      );
    }
    // Railing bar
    c.drawLine(
      base.translate(-8.2 * sc, -3.4 * sc),
      base.translate(8.2 * sc, -3.4 * sc),
      Paint()
        ..strokeWidth = 0.85 * sc
        ..color = const Color(0xFF502A4B),
    );
    // Tiny hanging palace lantern inside central archway
    c.drawOval(
      Rect.fromCenter(center: base.translate(0, -7.2 * sc), width: 2.4 * sc, height: 3.1 * sc),
      Paint()..color = const Color(0xFFFFF2B6),
    );

    // Lower upturned flying-eave roof (mái đao cong)
    final roof1 = Path()
      ..moveTo(base.dx - 17.5 * sc, base.dy - 9.8 * sc)
      ..quadraticBezierTo(base.dx - 8.5 * sc, base.dy - 11.4 * sc, base.dx, base.dy - 16.4 * sc)
      ..quadraticBezierTo(base.dx + 8.5 * sc, base.dy - 11.4 * sc, base.dx + 17.5 * sc, base.dy - 9.8 * sc)
      ..quadraticBezierTo(base.dx + 10.5 * sc, base.dy - 9.4 * sc, base.dx + 9.5 * sc, base.dy - 10.9 * sc)
      ..lineTo(base.dx - 9.5 * sc, base.dy - 10.9 * sc)
      ..quadraticBezierTo(base.dx - 10.5 * sc, base.dy - 9.4 * sc, base.dx - 17.5 * sc, base.dy - 9.8 * sc)
      ..close();
    c.drawPath(roof1, sil);
    c.drawPath(roof1, rim);

    // Upper drum wall
    c.drawRect(
      Rect.fromCenter(center: base.translate(0, -16.8 * sc), width: 9.2 * sc, height: 2.6 * sc),
      lacquer,
    );

    // Upper tier flying-eave finial roof
    final roof2 = Path()
      ..moveTo(base.dx - 11.5 * sc, base.dy - 16.5 * sc)
      ..quadraticBezierTo(base.dx - 5.0 * sc, base.dy - 18.2 * sc, base.dx, base.dy - 23.0 * sc)
      ..quadraticBezierTo(base.dx + 5.0 * sc, base.dy - 18.2 * sc, base.dx + 11.5 * sc, base.dy - 16.5 * sc)
      ..quadraticBezierTo(base.dx + 6.5 * sc, base.dy - 16.0 * sc, base.dx + 5.5 * sc, base.dy - 17.2 * sc)
      ..lineTo(base.dx - 5.5 * sc, base.dy - 17.2 * sc)
      ..quadraticBezierTo(base.dx - 6.5 * sc, base.dy - 16.0 * sc, base.dx - 11.5 * sc, base.dy - 16.5 * sc)
      ..close();
    c.drawPath(roof2, sil);
    c.drawPath(roof2, rim);
    // Golden pearl finial spire
    c.drawLine(base.translate(0, -23.0 * sc), base.translate(0, -26.2 * sc), rim);
    c.drawCircle(
      base.translate(0, -24.5 * sc),
      1.0 * sc,
      Paint()..color = const Color(0xFFFFE5A0),
    );
  }

  /// Sculpted, organically gnarled ancient blossom tree trunk & boughs.
  void _tree(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final bark = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF3E2D52), Color(0xFF211834), Color(0xFF0E0B1A)],
      ).createShader(Rect.fromLTWH(w * 0.72, h * 0.30, w * 0.25, h * 0.48));

    // Sculpted sinuous trunk with organic spreading buttress roots (base y ≈ 0.788)
    final trunk = Path()
      ..moveTo(w * 0.725, h * 0.790)
      ..cubicTo(w * 0.762, h * 0.760, w * 0.785, h * 0.715, w * 0.790, h * 0.650)
      ..cubicTo(w * 0.798, h * 0.555, w * 0.778, h * 0.470, w * 0.794, h * 0.380)
      ..lineTo(w * 0.858, h * 0.374)
      ..cubicTo(w * 0.866, h * 0.468, w * 0.850, h * 0.562, w * 0.862, h * 0.658)
      ..cubicTo(w * 0.872, h * 0.720, w * 0.896, h * 0.762, w * 0.945, h * 0.794)
      ..cubicTo(w * 0.898, h * 0.788, w * 0.864, h * 0.776, w * 0.832, h * 0.784)
      ..cubicTo(w * 0.796, h * 0.792, w * 0.756, h * 0.796, w * 0.725, h * 0.790)
      ..close();
    c.drawPath(trunk, bark);

    // Sweeping organically curved left swing bough (swing hangs cleanly at x=0.578, y=0.372)
    final boughL = Path()
      ..moveTo(w * 0.802, h * 0.394)
      ..cubicTo(w * 0.735, h * 0.362, w * 0.655, h * 0.358, w * 0.575, h * 0.365)
      ..cubicTo(w * 0.530, h * 0.370, w * 0.502, h * 0.362, w * 0.478, h * 0.350)
      ..lineTo(w * 0.480, h * 0.361)
      ..cubicTo(w * 0.506, h * 0.374, w * 0.536, h * 0.382, w * 0.578, h * 0.380)
      ..cubicTo(w * 0.655, h * 0.376, w * 0.735, h * 0.394, w * 0.802, h * 0.436)
      ..close();
    c.drawPath(boughL, bark);

    // Secondary upper-left & upper-right gnarled limbs into canopy
    final boughU = Path()
      ..moveTo(w * 0.806, h * 0.390)
      ..cubicTo(w * 0.750, h * 0.335, w * 0.680, h * 0.305, w * 0.595, h * 0.295)
      ..lineTo(w * 0.597, h * 0.307)
      ..cubicTo(w * 0.680, h * 0.320, w * 0.750, h * 0.354, w * 0.806, h * 0.410)
      ..close();
    c.drawPath(boughU, bark);

    final boughR = Path()
      ..moveTo(w * 0.854, h * 0.422)
      ..cubicTo(w * 0.902, h * 0.390, w * 0.946, h * 0.348, w * 0.996, h * 0.305)
      ..lineTo(w * 1.002, h * 0.320)
      ..cubicTo(w * 0.955, h * 0.365, w * 0.910, h * 0.412, w * 0.854, h * 0.460)
      ..close();
    c.drawPath(boughR, bark);

    // Subtle organic bark grain ridges
    final grain = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.85
      ..color = const Color(0xFF564370).withValues(alpha: 0.42);
    c.drawPath(
      Path()
        ..moveTo(w * 0.806, h * 0.738)
        ..cubicTo(w * 0.810, h * 0.650, w * 0.802, h * 0.560, w * 0.814, h * 0.468),
      grain,
    );
    c.drawPath(
      Path()
        ..moveTo(w * 0.834, h * 0.730)
        ..cubicTo(w * 0.830, h * 0.642, w * 0.838, h * 0.545, w * 0.830, h * 0.445),
      grain,
    );

    // Moonlit rim along left trunk & upper bough + warm lantern bounce underneath
    final moonRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.05
      ..color = const Color(0xFFCDC4FA).withValues(alpha: 0.40);
    c.drawPath(
      Path()
        ..moveTo(w * 0.734, h * 0.784)
        ..cubicTo(w * 0.766, h * 0.754, w * 0.785, h * 0.712, w * 0.790, h * 0.650)
        ..cubicTo(w * 0.798, h * 0.555, w * 0.779, h * 0.470, w * 0.794, h * 0.398),
      moonRim,
    );
    c.drawPath(
      Path()
        ..moveTo(w * 0.795, h * 0.392)
        ..cubicTo(w * 0.735, h * 0.362, w * 0.655, h * 0.358, w * 0.484, h * 0.354),
      moonRim,
    );
    // Warm golden bounce light on underside of swing bough from the fairy & palace lantern
    c.drawPath(
      Path()
        ..moveTo(w * 0.780, h * 0.422)
        ..cubicTo(w * 0.720, h * 0.388, w * 0.650, h * 0.378, w * 0.560, h * 0.380),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.0
        ..color = const Color(0xFFFFD88E).withValues(alpha: 0.35),
    );

    // Soft mossy root cushions
    for (final (mx, my, mw, mh) in const [
      (0.752, 0.790, 26.0, 6.2),
      (0.818, 0.792, 22.0, 5.2),
    ]) {
      c.drawOval(
        Rect.fromCenter(center: Offset(w * mx, h * my), width: mw, height: mh),
        Paint()..color = const Color(0xFF1F4B4A).withValues(alpha: 0.52),
      );
    }
  }

  // ------------------------------------------------------------------ mountain waterfall & drifting valley mist
  void _valleyMistAndWaterfall(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final ph = s / _loop;

    // Delicate multi-strand silvery mountain waterfall cascading from rocky cleft
    final wfTop = Offset(w * 0.350, h * 0.500);
    final wfBot = Offset(w * 0.354, h * 0.553);
    for (final (oxTop, oxBot, halfW, alpha) in const [
      (-1.3, -2.5, 1.5, 0.56),
      (0.2, 0.2, 2.1, 0.72),
      (1.5, 2.7, 1.3, 0.48),
    ]) {
      final p0 = wfTop.translate(oxTop, 0);
      final p1 = wfBot.translate(oxBot, 0);
      final strand = Path()
        ..moveTo(p0.dx - halfW * 0.45, p0.dy)
        ..cubicTo(p0.dx - halfW * 0.55, (p0.dy + p1.dy) * 0.5, p1.dx - halfW, p1.dy - 4, p1.dx - halfW * 1.15, p1.dy)
        ..lineTo(p1.dx + halfW * 1.15, p1.dy)
        ..cubicTo(p1.dx + halfW, p1.dy - 4, p0.dx + halfW * 0.55, (p0.dy + p1.dy) * 0.5, p0.dx + halfW * 0.45, p0.dy)
        ..close();
      canvas.drawPath(
        strand,
        Paint()
          ..shader = ui.Gradient.linear(p0, p1, [
            const Color(0xFFEAF4FF).withValues(alpha: alpha),
            const Color(0xFF8CB9F2).withValues(alpha: alpha * 0.58),
            const Color(0xFFF4FAFF).withValues(alpha: alpha * 0.95),
          ], const [0.0, 0.52, 1.0]),
      );
    }
    // Framing dark cliff boulders at waterfall lip
    final rockP = Paint()..color = const Color(0xFF141436);
    canvas.drawOval(Rect.fromCenter(center: wfTop.translate(-3.4, 1.4), width: 5.0, height: 3.4), rockP);
    canvas.drawOval(Rect.fromCenter(center: wfTop.translate(3.6, 1.6), width: 4.8, height: 3.2), rockP);

    // Animated falling foam glints
    for (var i = 0; i < 6; i++) {
      final wy = (ph * 10 + i / 6) % 1.0;
      final p = Offset.lerp(wfTop, wfBot, wy)!.translate((i % 3 - 1) * 1.3 * wy, 0);
      canvas.drawCircle(
        p,
        0.85 + wy * 0.45,
        Paint()..color = Colors.white.withValues(alpha: 0.68 * math.sin(wy * math.pi)),
      );
    }

    // Glowing silvery mist cloud at waterfall plunge pool
    final pulse = 0.88 + 0.12 * math.sin(ph * _tau * 6);
    canvas.drawOval(
      Rect.fromCenter(center: wfBot, width: 26 * pulse, height: 8.5 * pulse),
      Paint()
        ..shader = ui.Gradient.radial(wfBot, 14 * pulse, [
          const Color(0xFFE6F2FF).withValues(alpha: 0.42),
          const Color(0xFFA2CAFF).withValues(alpha: 0.14),
          Colors.transparent,
        ], const [0.0, 0.52, 1.0]),
    );

    // Soft drifting cổ trang valley mist bands along mountain feet
    for (var i = 0; i < 3; i++) {
      final drift = math.sin(ph * _tau * (1 + i) + i * 1.4) * w * 0.045;
      final cy = h * (0.505 + i * 0.028);
      final cx = w * (0.24 + i * 0.26) + drift;
      final rc = Rect.fromCenter(center: Offset(cx, cy), width: w * 0.58, height: 17.0 + i * 4);
      canvas.drawOval(
        rc,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFD2CBFF).withValues(alpha: 0.095 - i * 0.018),
              Colors.transparent,
            ],
          ).createShader(rc),
      );
    }
  }

  // ------------------------------------------------------------------ starlit river surface, ripples, 4-point stars & lotus lanterns
  void _waterAndStarlight(Canvas canvas, Size size, double s) {
    final ph = s / _loop;

    // 1. Soft moonlight & golden pavilion reflection sheen dancing on the upper-mid current
    for (var i = 0; i < 10; i++) {
      final u = 0.06 + i * 0.045;
      final cx = _riverCenterX(size, u);
      final hw = _riverHalfW(size, u);
      final y = _riverY(size, u);
      final shift = math.sin(ph * _tau * 4 + i * 1.1) * hw * 0.16;
      final col = i < 4 ? const Color(0xFFFFE5A6) : const Color(0xFFCFE4FF);
      canvas.drawLine(
        Offset(cx - hw * 0.42 + shift, y),
        Offset(cx + hw * 0.42 + shift, y),
        Paint()
          ..strokeWidth = 0.85 + u * 0.7
          ..strokeCap = StrokeCap.round
          ..color = col.withValues(alpha: 0.14 + 0.08 * math.sin(ph * _tau * 6 + i)),
      );
    }

    // 2. Silky flowing horizontal current ripples (delicate curved strokes, never clunky ovals!)
    for (var i = 0; i < 22; i++) {
      final u = (ph * 2.5 + i / 22.0) % 1.0;
      if (u < 0.03 || u > 0.98) continue;
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final width = (rr.dx - l.dx).abs();
      final lane = 0.18 + 0.64 * ((i * 0.371) % 1.0);
      final cx = l.dx + width * lane;
      final cy = l.dy;
      final span = math.min(width * 0.30, 8.0 + u * 24.0);
      final a = math.sin(u * math.pi) * (0.18 + 0.16 * (i % 2));
      final ripple = Path()
        ..moveTo(cx - span * 0.5, cy)
        ..quadraticBezierTo(cx, cy + (i.isEven ? 1.1 : -0.9), cx + span * 0.5, cy);
      canvas.drawPath(
        ripple,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.65 + u * 0.55
          ..color = const Color(0xFFBEDBFF).withValues(alpha: a),
      );
    }

    // 3. TWINKLING 4-POINT STARLIGHT SPARKLES organically scattered across the water
    //    ("dòng nước lấp lánh hình ngôi sao")
    for (final st in _waterStars) {
      final rawU = (st.baseU + ph * 0.42) % 0.94;
      final u = rawU < 0.06 ? rawU + 0.06 : rawU;
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final pos = Offset(l.dx + (rr.dx - l.dx) * st.lane, l.dy);
      final tw = 0.5 + 0.5 * math.sin(ph * _tau * st.freq + st.phase);
      final sc = (0.48 + 0.58 * u) * st.sizeMul;
      final starCol = st.hue == 0
          ? const Color(0xFFFFF3C2)
          : (st.hue == 1 ? Colors.white : const Color(0xFFC4F2FF));
      final edgeFade = math.sin(u * math.pi).clamp(0.0, 1.0);

      // Soft starlight shimmer halo on water
      final haloR = (3.4 + tw * 3.0) * sc;
      canvas.drawCircle(
        pos,
        haloR,
        Paint()
          ..shader = ui.Gradient.radial(pos, haloR, [
            starCol.withValues(alpha: (0.24 + 0.28 * tw) * edgeFade),
            Colors.transparent,
          ]),
      );
      // Delicate jewel-like 4-point twinkling star reflection
      final arm = (1.6 + tw * 2.8) * sc;
      _drawFourPointStar(
        canvas,
        pos,
        arm,
        arm * 0.95,
        starCol,
        (0.42 + 0.56 * tw) * edgeFade,
      );
      if (tw > 0.44) {
        canvas.drawCircle(
          pos,
          0.78 * sc,
          Paint()..color = Colors.white.withValues(alpha: 0.92 * tw * edgeFade),
        );
      }
    }

    // Extra delicate pinpoint water glints
    for (var i = 0; i < 20; i++) {
      final u = 0.10 + 0.86 * ((i * 0.237 + 0.19) % 1.0);
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final x = l.dx + (rr.dx - l.dx) * (0.14 + 0.72 * ((i * 0.413) % 1.0));
      final tw = 0.5 + 0.5 * math.sin(ph * _tau * (6 + i % 4) + i * 2.3);
      canvas.drawCircle(
        Offset(x, l.dy),
        0.75 + u * 0.65,
        Paint()..color = const Color(0xFFE8F6FF).withValues(alpha: 0.22 + 0.58 * tw),
      );
    }

    // 4. Three glowing floating lotus lanterns drifting gently along the S-curve
    for (var i = 0; i < 3; i++) {
      final u = 0.30 + ((ph + i / 3.0) % 1.0) * 0.62;
      final l = _edgeL(size, u), rr = _edgeR(size, u);
      final lane = 0.42 + 0.20 * math.sin(u * 5.2 + i * 2.1);
      final pos = Offset(l.dx + (rr.dx - l.dx) * lane.clamp(0.26, 0.74), l.dy);
      final sc = 0.52 + 0.62 * u;
      final fade = math.sin(((u - 0.30) / 0.62).clamp(0.0, 1.0) * math.pi);
      _drawLotusLantern(canvas, pos, sc, fade);
    }
  }

  void _drawLotusLantern(Canvas c, Offset p, double sc, double alpha) {
    if (alpha <= 0.03) return;
    // Shimmering water reflection beneath the lotus
    c.drawOval(
      Rect.fromCenter(center: p.translate(0, 3.2 * sc), width: 16 * sc, height: 4.5 * sc),
      Paint()
        ..shader = ui.Gradient.radial(p.translate(0, 3.2 * sc), 8.2 * sc, [
          const Color(0xFFFFB2CF).withValues(alpha: 0.46 * alpha),
          const Color(0xFFFFD87A).withValues(alpha: 0.20 * alpha),
          Colors.transparent,
        ], const [0.0, 0.52, 1.0]),
    );
    // Expanding delicate water ripple
    c.drawOval(
      Rect.fromCenter(center: p.translate(0, 1.1 * sc), width: 16 * sc, height: 3.6 * sc),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = const Color(0xFFD2EBFF).withValues(alpha: 0.36 * alpha),
    );
    // Outer rose-pink petals
    final outerPetal = Paint()..color = const Color(0xFFFF88BA).withValues(alpha: 0.90 * alpha);
    for (final (dx, dy, ang) in const [
      (-3.8, -0.5, -0.55),
      (-1.9, -1.1, -0.25),
      (0.0, -1.4, 0.0),
      (1.9, -1.1, 0.25),
      (3.8, -0.5, 0.55),
    ]) {
      c.save();
      c.translate(p.dx + dx * sc, p.dy + dy * sc);
      c.rotate(ang);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 2.5 * sc, height: 4.3 * sc),
        outerPetal,
      );
      c.restore();
    }
    // Inner pearl-blush petals
    final innerPetal = Paint()..color = const Color(0xFFFFD8EA).withValues(alpha: 0.92 * alpha);
    for (final dx in const [-1.6, 0.0, 1.6]) {
      c.drawOval(
        Rect.fromCenter(
          center: p.translate(dx * sc, -1.2 * sc),
          width: 2.0 * sc,
          height: 3.3 * sc,
        ),
        innerPetal,
      );
    }
    // Incandescent candle core
    c.drawCircle(
      p.translate(0, -1.8 * sc),
      4.8 * sc,
      Paint()
        ..shader = ui.Gradient.radial(p.translate(0, -1.8 * sc), 4.8 * sc, [
          const Color(0xFFFFFAD6).withValues(alpha: 0.96 * alpha),
          const Color(0xFFFFB54C).withValues(alpha: 0.44 * alpha),
          Colors.transparent,
        ], const [0.0, 0.52, 1.0]),
    );
    c.drawCircle(
      p.translate(0, -1.7 * sc),
      1.25 * sc,
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
  }

  /// Refined arched wooden moon-bridge spanning the upper-left river curve.
  void _bridge(Canvas canvas, Size size) {
    const u = 0.235;
    final l = _edgeL(size, u).translate(-5.5, 0);
    final r = _edgeR(size, u).translate(5.5, 0);
    final mid = Offset((l.dx + r.dx) / 2, l.dy - 8.5);

    // Dark reflection arch on the water below
    canvas.drawPath(
      Path()
        ..moveTo(l.dx + 3, l.dy + 1.5)
        ..quadraticBezierTo(mid.dx, l.dy + 6.5, r.dx - 3, r.dy + 1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF071128).withValues(alpha: 0.65),
    );

    // Carved mahogany-crimson arched bridge deck
    final deck = Path()
      ..moveTo(l.dx, l.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, r.dx, r.dy)
      ..lineTo(r.dx, r.dy + 2.8)
      ..quadraticBezierTo(mid.dx, mid.dy + 2.8, l.dx, l.dy + 2.8)
      ..close();
    canvas.drawPath(
      deck,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0xFF6B3242), Color(0xFF33192A)],
        ).createShader(Rect.fromPoints(l.translate(0, -10), r.translate(0, 4))),
    );

    // Graceful curved upper rail & posts
    final rail = Path()
      ..moveTo(l.dx + 1, l.dy - 3.6)
      ..quadraticBezierTo(mid.dx, mid.dy - 4.0, r.dx - 1, r.dy - 3.6);
    canvas.drawPath(
      rail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFFE6C8D6).withValues(alpha: 0.62),
    );
    for (var i = 0; i <= 4; i++) {
      final f = i / 4.0;
      final a = 1 - f;
      final bx = a * a * l.dx + 2 * a * f * mid.dx + f * f * r.dx;
      final by = a * a * l.dy + 2 * a * f * mid.dy + f * f * r.dy;
      canvas.drawLine(
        Offset(bx, by + 0.5),
        Offset(bx, by - 4.2),
        Paint()
          ..strokeWidth = 0.9
          ..color = const Color(0xFF9C6074),
      );
      if (i == 0 || i == 4) {
        // Tiny warm glowing post lantern at each end of the bridge
        final lp = Offset(bx, by - 4.8);
        canvas.drawCircle(
          lp,
          4.2,
          Paint()
            ..shader = ui.Gradient.radial(lp, 4.2, [
              const Color(0xFFFFDA82).withValues(alpha: 0.65),
              Colors.transparent,
            ]),
        );
        canvas.drawCircle(lp, 1.05, Paint()..color = const Color(0xFFFFF5CE));
      }
    }
  }

  // ------------------------------------------------------------------ blooming riverside flowers & reeds ("cạnh dòng sông chảy có những đóa hoa")
  void _riversideFlowers(Canvas canvas, Size size, double s) {
    final ph = s / _loop * _tau;
    final stemPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.05
      ..color = const Color(0xFF235252);
    final reedPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.9
      ..color = const Color(0xFF1D444A).withValues(alpha: 0.85);

    // Subtle swaying riverside reeds & grass blades tucked along both curving banks
    final rd = math.Random(53);
    for (var i = 0; i < 26; i++) {
      final u = 0.10 + 0.84 * (i / 25.0);
      final onRight = i % 2 == 0;
      final edge = onRight ? _edgeR(size, u) : _edgeL(size, u);
      final off = onRight ? 2.0 + rd.nextDouble() * 11 : -(2.0 + rd.nextDouble() * 11);
      final base = edge.translate(off, 1.5);
      final hBlade = (7.0 + rd.nextDouble() * 10.0) * (0.55 + 0.65 * u);
      final sway = math.sin(ph * 3 + i * 0.8) * 1.8 + (onRight ? 1.8 : -1.8);
      canvas.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..quadraticBezierTo(base.dx + sway * 0.4, base.dy - hBlade * 0.55, base.dx + sway, base.dy - hBlade),
        reedPaint,
      );
    }

    // Botanical foliage tufts cushioning the clustered riverside blossoms
    const clusterUs = [
      0.10, 0.16, 0.24, 0.31, 0.39, 0.46, 0.54, 0.61, 0.69, 0.77, 0.84, 0.91,
    ];
    for (var c = 0; c < clusterUs.length; c++) {
      final u = clusterUs[c];
      final onRight = c.isEven;
      final edge = onRight ? _edgeR(size, u) : _edgeL(size, u);
      final pSc = 0.46 + 0.72 * u;
      final tuftCenter = edge.translate(onRight ? 8.0 * pSc : -8.0 * pSc, 1.5);
      canvas.drawOval(
        Rect.fromCenter(center: tuftCenter, width: 17.5 * pSc, height: 7.2 * pSc),
        Paint()..color = const Color(0xFF102A32).withValues(alpha: 0.86),
      );
    }

    // 33 clustered multi-petal blooming glowing riverside flowers along BOTH banks!
    const palettes = [
      (Color(0xFFFF88BC), Color(0xFFFFD8EC), Color(0xFFFFE588)), // Lotus pink
      (Color(0xFFFFB296), Color(0xFFFFE8D8), Color(0xFFFFF0A6)), // Peach blossom
      (Color(0xFFC29BFF), Color(0xFFECE0FF), Color(0xFFFFE9A3)), // Moon lavender
      (Color(0xFF7ADCF8), Color(0xFFD8F6FF), Color(0xFFFFF6C2)), // Starlight aqua
      (Color(0xFFFFDC7A), Color(0xFFFFF4C4), Color(0xFFFFFFFF)), // Golden moonflower
    ];

    for (final fl in _riverFlowers) {
      final edge = fl.onRight ? _edgeR(size, fl.u) : _edgeL(size, fl.u);
      final pSc = (0.44 + 0.70 * fl.u) * fl.sizeFactor;
      final base = edge.translate(
        fl.onRight ? fl.bankOffset * pSc : -fl.bankOffset * pSc,
        1.2,
      );
      if (base.dx < -8 || base.dx > size.width + 8 || base.dy > size.height + 6) {
        continue;
      }
      final sway = math.sin(ph * 3 + fl.phase) * 1.5 * pSc;
      final head = Offset(base.dx + sway, base.dy - fl.stemH * pSc);

      // Curved stem + tiny leaves
      canvas.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..quadraticBezierTo(base.dx + sway * 0.35, (base.dy + head.dy) * 0.5, head.dx, head.dy),
        stemPaint,
      );
      final leafCol = Paint()..color = const Color(0xFF21524E).withValues(alpha: 0.82);
      final midStem = Offset.lerp(base, head, 0.48)!;
      canvas.drawOval(
        Rect.fromCenter(center: midStem.translate(-2.0 * pSc, 0.5), width: 3.8 * pSc, height: 1.5 * pSc),
        leafCol,
      );
      canvas.drawOval(
        Rect.fromCenter(center: midStem.translate(2.0 * pSc, 0.2), width: 3.5 * pSc, height: 1.4 * pSc),
        leafCol,
      );

      final (petalOuter, petalInner, coreCol) = palettes[fl.paletteIdx];
      final glow = 0.65 + 0.35 * math.sin(ph * 4 + fl.phase);
      _drawBlossomFlower(canvas, head, 3.0 * pSc, petalOuter, petalInner, coreCol, glow, fl.phase);
    }
  }

  /// Sculpted 5-petal luminous riverside blossom with soft glow & golden pollen core.
  void _drawBlossomFlower(
    Canvas c,
    Offset center,
    double r,
    Color outer,
    Color inner,
    Color core,
    double glow,
    double rotOffset,
  ) {
    // Soft moonlight flower aura
    c.drawCircle(
      center,
      r * 2.5,
      Paint()
        ..shader = ui.Gradient.radial(center, r * 2.5, [
          outer.withValues(alpha: 0.26 * glow),
          Colors.transparent,
        ]),
    );
    final pOuter = Paint()..color = outer.withValues(alpha: 0.92);
    final pInner = Paint()..color = inner.withValues(alpha: 0.82);
    for (var i = 0; i < 5; i++) {
      final ang = rotOffset + i * (_tau / 5);
      c.save();
      c.translate(center.dx + math.cos(ang) * r * 0.62, center.dy + math.sin(ang) * r * 0.62);
      c.rotate(ang);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 1.18, height: r * 0.78),
        pOuter,
      );
      c.drawOval(
        Rect.fromCenter(center: Offset(-r * 0.14, 0), width: r * 0.68, height: r * 0.44),
        pInner,
      );
      c.restore();
    }
    c.drawCircle(center, r * 0.36, Paint()..color = core.withValues(alpha: 0.96));
  }

  // ------------------------------------------------------------------ flowering night-bush beside the ancient tree
  void _bushBack(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final sc = (w / 390.0).clamp(0.84, 1.20);
    // Deep forest back mound tucked snugly around the right roots of the ancient tree
    for (final (fx, fy, rx, ry) in const [
      (0.862, 0.768, 24.0, 16.0),
      (0.918, 0.752, 30.0, 21.0),
      (0.968, 0.770, 26.0, 18.0),
    ]) {
      final center = Offset(w * fx, h * fy);
      canvas.drawOval(
        Rect.fromCenter(center: center, width: rx * 2 * sc, height: ry * 2 * sc),
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.25, -0.35),
            colors: const [Color(0xFF17363E), Color(0xFF0A1B24)],
          ).createShader(Rect.fromCenter(center: center, width: rx * 2 * sc, height: ry * 2 * sc)),
      );
    }
  }

  void _bushFront(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final sc = (w / 390.0).clamp(0.84, 1.20);
    final ph = s / _loop * _tau;

    // Subtle warm golden magical glow breathing from inside the bush right before
    // or as the spirit rabbits hop in/out!
    final magicPeek = (0.35 + 0.35 * math.sin(ph * 3)).clamp(0.0, 1.0);
    final portal = Offset(w * 0.878, h * 0.778);
    canvas.drawCircle(
      portal,
      24 * sc,
      Paint()
        ..shader = ui.Gradient.radial(portal, 24 * sc, [
          const Color(0xFFFFE694).withValues(alpha: 0.16 * magicPeek),
          Colors.transparent,
        ]),
    );

    // Rich sculpted overlapping front foliage clumps (occluding the rabbit den entrance!)
    const clumps = [
      (0.848, 0.786, 16.5, 11.5, Color(0xFF1A4046), Color(0xFF0D232C)),
      (0.892, 0.768, 21.0, 14.5, Color(0xFF214D52), Color(0xFF102A33)),
      (0.946, 0.780, 22.0, 15.0, Color(0xFF1D454B), Color(0xFF0C2029)),
      (0.880, 0.798, 19.0, 10.5, Color(0xFF173940), Color(0xFF0A1B24)),
      (0.935, 0.802, 21.0, 11.0, Color(0xFF143139), Color(0xFF091720)),
    ];
    for (var i = 0; i < clumps.length; i++) {
      final (fx, fy, rx, ry, cTop, cBot) = clumps[i];
      final sw = math.sin(ph * 4 + i * 1.1) * 0.9 * sc;
      final center = Offset(w * fx + sw, h * fy);
      final rc = Rect.fromCenter(center: center, width: rx * 2 * sc, height: ry * 2 * sc);
      canvas.drawOval(
        rc,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.45),
            colors: [cTop, cBot],
          ).createShader(rc),
      );
      // Moonlit emerald rim leaf highlight
      canvas.drawArc(
        rc.deflate(1.2 * sc),
        math.pi * 1.10,
        math.pi * 0.65,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0 * sc
          ..color = const Color(0xFF72B8B2).withValues(alpha: 0.34),
      );
    }

    // 9 glowing night-blossoms nestled across the flowering bush
    const bushBlooms = [
      (0.846, 0.778, Color(0xFFFFB2D2), Color(0xFFFFE9F2)),
      (0.874, 0.759, Color(0xFFFFE088), Color(0xFFFFF8D6)),
      (0.902, 0.772, Color(0xFFD2B0FF), Color(0xFFF2E6FF)),
      (0.928, 0.754, Color(0xFFFF9CC4), Color(0xFFFFE4F0)),
      (0.955, 0.774, Color(0xFFFFE290), Color(0xFFFFFBE0)),
      (0.868, 0.792, Color(0xFF8BE8FF), Color(0xFFE0FAFF)),
      (0.916, 0.792, Color(0xFFFFB6CE), Color(0xFFFFECF4)),
      (0.945, 0.798, Color(0xFFD6B4FF), Color(0xFFF4ECFF)),
      (0.892, 0.749, Color(0xFFFFA8C8), Color(0xFFFFE8F2)),
    ];
    for (var i = 0; i < bushBlooms.length; i++) {
      final (fx, fy, outer, inner) = bushBlooms[i];
      final sw = math.sin(ph * 4 + i * 0.9) * 0.9 * sc;
      final tw = 0.68 + 0.32 * math.sin(ph * 5 + i * 1.5);
      _drawBlossomFlower(
        canvas,
        Offset(w * fx + sw, h * fy),
        2.6 * sc,
        outer,
        inner,
        const Color(0xFFFFF4BE),
        tw,
        i * 0.7,
      );
    }
  }

  // ------------------------------------------------------------------ 3 adorable glowing spirit rabbits
  void _spiritRabbits(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final baseSc = (w / 390.0).clamp(0.84, 1.20);
    const denX = 0.885, denY = 0.778;

    for (final r in _rabbits) {
      if (s < r.tEnter || s > r.tExit) continue;

      double fx, fy, hopLift = 0.0, alpha = 1.0;
      bool facingLeft = true;

      if (s < r.tPlayStart) {
        // Emerging from behind the flowering bush in 3 graceful parabolic hops!
        final u = ((s - r.tEnter) / (r.tPlayStart - r.tEnter)).clamp(0.0, 1.0);
        final easeU = Curves.easeOutCubic.transform(u);
        fx = ui.lerpDouble(denX, r.playAx, easeU)!;
        fy = ui.lerpDouble(denY, r.playAy, easeU)!;
        const hops = 3.0;
        final hopU = (u * hops) % 1.0;
        hopLift = math.sin(hopU * math.pi);
        alpha = (u / 0.24).clamp(0.0, 1.0);
        facingLeft = true;
      } else if (s <= r.tPlayEnd) {
        // Joyful frolicking & playing near each other on the moonlit grass!
        final playDur = r.tPlayEnd - r.tPlayStart;
        final u = ((s - r.tPlayStart) / playDur).clamp(0.0, 1.0);
        // Staggered playful cycles so companions take turns leaping joyfully!
        final cyc = (u * 3.0 + r.hopPhase * 0.14);
        final idx = cyc.floor();
        final local = cyc - idx;
        final goingToB = idx.isEven;
        final move = local < 0.56 ? (local / 0.56) : 1.0;
        final easeM = Curves.easeInOutSine.transform(move);
        final startX = goingToB ? r.playAx : r.playBx;
        final endX = goingToB ? r.playBx : r.playAx;
        final startY = goingToB ? r.playAy : r.playBy;
        final endY = goingToB ? r.playBy : r.playAy;
        fx = ui.lerpDouble(startX, endX, easeM)!;
        fy = ui.lerpDouble(startY, endY, easeM)!;
        facingLeft = endX < startX;
        if (local < 0.56) {
          hopLift = math.sin((local / 0.56) * math.pi) * 0.96;
        } else {
          final playPause = (local - 0.56) / 0.44;
          hopLift = playPause < 0.48
              ? math.sin((playPause / 0.48) * math.pi) * 0.45
              : 0.0;
        }
      } else {
        // Hopping cleanly back into the flowering bush!
        final u = ((s - r.tPlayEnd) / (r.tExit - r.tPlayEnd)).clamp(0.0, 1.0);
        final easeU = Curves.easeInOutQuad.transform(u);
        fx = ui.lerpDouble(r.playBx, denX, easeU)!;
        fy = ui.lerpDouble(r.playBy, denY, easeU)!;
        const hops = 3.0;
        final hopU = (u * hops) % 1.0;
        hopLift = math.sin(hopU * math.pi);
        alpha = ((1.0 - u) / 0.24).clamp(0.0, 1.0);
        facingLeft = false;
      }

      final groundPos = Offset(w * fx, h * fy);
      final sc = baseSc * r.scale;
      _drawSpiritRabbit(
        canvas,
        groundPos,
        sc,
        hopLift,
        facingLeft,
        alpha,
        r.glowColor,
        r.bodyTint,
        s + r.hopPhase,
      );
    }
  }

  /// Sculpted luminous spirit rabbit with long graceful ears, fluffy cotton tail,
  /// animated leap arc, golden aura & stardust footprints.
  void _drawSpiritRabbit(
    Canvas c,
    Offset groundPos,
    double sc,
    double hopLift,
    bool facingLeft,
    double alpha,
    Color glowColor,
    Color bodyTint,
    double animT,
  ) {
    if (alpha <= 0.02) return;
    final liftPx = hopLift * 14.5 * sc;
    final dirSign = facingLeft ? -1.0 : 1.0;

    // Soft glowing meadow reflection / shadow directly under bunny on the grass
    final shadowScale = 1.0 - 0.34 * hopLift;
    c.drawOval(
      Rect.fromCenter(
        center: groundPos.translate(0, 1.2 * sc),
        width: 17.5 * sc * shadowScale,
        height: 4.8 * sc * shadowScale,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          groundPos.translate(0, 1.2 * sc),
          9.5 * sc * shadowScale,
          [
            glowColor.withValues(alpha: 0.36 * alpha * shadowScale),
            Colors.transparent,
          ],
        ),
    );

    // Trailing golden stardust sparkles when mid-hop
    if (hopLift > 0.15) {
      for (var i = 0; i < 3; i++) {
        final sp = groundPos.translate(
          -dirSign * (7.0 + i * 5.2) * sc,
          -(liftPx * (0.65 - i * 0.18)) - 2.0 * sc,
        );
        final a = alpha * hopLift * (0.85 - i * 0.24);
        _drawFourPointStar(c, sp, 2.5 * sc, 2.5 * sc, glowColor, a);
      }
    }

    c.save();
    c.translate(groundPos.dx, groundPos.dy - liftPx);
    if (facingLeft) c.scale(-1.0, 1.0);
    c.scale(sc);
    // Natural graceful leap pitch when arcing in air
    c.rotate(-0.18 * hopLift);

    // Warm radiant spirit bunny aura
    final pulse = 0.88 + 0.12 * math.sin(animT * 3.8);
    c.drawCircle(
      const Offset(0.5, -7.2),
      21.5,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(0.5, -7.2), 21.5, [
          glowColor.withValues(alpha: 0.44 * alpha * pulse),
          glowColor.withValues(alpha: 0.16 * alpha * pulse),
          Colors.transparent,
        ], const [0.0, 0.45, 1.0]),
    );

    final bodyShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: 0.98 * alpha),
        bodyTint.withValues(alpha: 0.96 * alpha),
        glowColor.withValues(alpha: 0.90 * alpha),
      ],
    ).createShader(const Rect.fromLTWH(-12, -22, 26, 24));
    final bodyPaint = Paint()..shader = bodyShader;

    // Back ear (clearly V-angled behind front ear so both long rabbit ears shine!)
    final earTilt = -0.18 * hopLift;
    c.save();
    c.translate(5.0, -11.8);
    c.rotate(-0.56 + earTilt);
    c.drawOval(
      const Rect.fromLTWH(-1.6, -10.2, 3.2, 10.6),
      Paint()..color = bodyTint.withValues(alpha: 0.92 * alpha),
    );
    c.restore();

    // Extended hind leg when leaping, cozy tucked haunch when crouched
    if (hopLift > 0.22) {
      c.drawPath(
        Path()
          ..moveTo(-4.8, -4.6)
          ..quadraticBezierTo(-9.5, -2.5, -11.8, 0.8)
          ..quadraticBezierTo(-8.8, 1.6, -5.8, -1.6)
          ..close(),
        bodyPaint,
      );
    } else {
      c.drawOval(
        Rect.fromCenter(center: const Offset(-4.5, -1.2), width: 6.2, height: 2.6),
        bodyPaint,
      );
    }

    // Fluffy bright glowing cotton tail
    c.drawCircle(
      const Offset(-8.6, -5.0),
      3.1,
      Paint()..color = const Color(0xFFFFFFFA).withValues(alpha: 0.98 * alpha),
    );

    // Sculpted plump rabbit torso (stretches gracefully mid-hop)
    final stretch = 1.0 + 0.16 * hopLift;
    final bodyPath = Path()
      ..moveTo(-7.8 * stretch, -4.4)
      ..cubicTo(-7.6 * stretch, -10.8, -0.8, -12.0, 5.4 * stretch, -8.8)
      ..cubicTo(7.4 * stretch, -7.2, 7.2 * stretch, -2.2, 4.2 * stretch, -1.2)
      ..cubicTo(0.2, -0.5, -5.4 * stretch, -0.6, -7.8 * stretch, -4.4)
      ..close();
    c.drawPath(bodyPath, bodyPaint);

    // Reaching front paws
    c.drawOval(
      Rect.fromCenter(
        center: Offset(6.8 + hopLift * 2.2, -1.5 - hopLift * 0.8),
        width: 4.4,
        height: 2.2,
      ),
      bodyPaint,
    );

    // Adorable rounded rabbit head + dainty snout
    final headCenter = Offset(6.6 + hopLift * 1.1, -9.8 - hopLift * 0.5);
    c.drawOval(
      Rect.fromCenter(center: headCenter, width: 8.8, height: 7.4),
      bodyPaint,
    );
    // Cute rounded cheek/snout
    c.drawCircle(
      headCenter.translate(3.5, 0.9),
      2.2,
      Paint()..color = Colors.white.withValues(alpha: 0.96 * alpha),
    );
    // Tiny soft rose nose
    c.drawCircle(
      headCenter.translate(4.9, 0.5),
      0.7,
      Paint()..color = const Color(0xFFFF8EAD).withValues(alpha: 0.92 * alpha),
    );

    // Front long graceful rabbit ear with warm pink inner-ear blush
    c.save();
    c.translate(headCenter.dx - 0.2, headCenter.dy - 2.5);
    c.rotate(-0.08 + earTilt);
    c.drawOval(const Rect.fromLTWH(-1.85, -10.8, 3.7, 11.2), bodyPaint);
    c.drawOval(
      const Rect.fromLTWH(-0.85, -9.0, 1.7, 7.8),
      Paint()..color = const Color(0xFFFFAEC7).withValues(alpha: 0.56 * alpha),
    );
    c.restore();

    // Expressive warm dark-amber eye + starlight catchlight
    final eyePos = headCenter.translate(1.8, -0.6);
    c.drawCircle(eyePos, 1.12, Paint()..color = const Color(0xFF3A1F2D).withValues(alpha: alpha));
    c.drawCircle(eyePos.translate(-0.35, -0.35), 0.42, Paint()..color = Colors.white.withValues(alpha: alpha));

    // Soft glowing moonlight contour along bunny back
    c.drawPath(
      Path()
        ..moveTo(-6.4 * stretch, -7.8)
        ..cubicTo(-3.2, -11.4, 1.8, -11.2, 4.4, -9.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.72 * alpha),
    );

    c.restore();
  }

  // ------------------------------------------------------------------ painterly blossoming canopy & ornate palace lanterns
  void _canopyAndLanterns(Canvas canvas, Size size, double s) {
    final w = size.width, h = size.height;
    final cx = w * 0.785, cy = h * 0.242;
    final rx = w * 0.315, ry = h * 0.145;
    final ph = s / _loop * _tau;
    final sc = (w / 390.0).clamp(0.84, 1.20);

    // Layered organic foliage clouds (deep midnight-plum -> twilight jade -> luminous moonlit crown)
    const layerGradients = [
      (Color(0xFF1A1940), Color(0xFF0E102B)),
      (Color(0xFF282B59), Color(0xFF15193B)),
      (Color(0xFF3E3B72), Color(0xFF1F274F)),
    ];

    for (final b in _canopyPuffs) {
      final sway = math.sin(ph * 4 + b.phase) * (1.2 + b.layer * 0.45);
      final sy = math.cos(ph * 3 + b.phase) * 0.7;
      final center = Offset(cx + b.x * rx + sway, cy + b.y * ry + sy + b.layer * 3.5);
      final pw = w * b.rx * (1.0 - b.layer * 0.08);
      final phh = w * b.ry * (1.0 - b.layer * 0.08);
      final rc = Rect.fromCenter(center: center, width: pw, height: phh);
      final (cTop, cBot) = layerGradients[b.layer];
      canvas.drawOval(
        rc,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.28, -0.40),
            colors: [cTop, cBot],
          ).createShader(rc),
      );
      if (b.layer == 2 && b.y < 0.15) {
        // Soft moonlit blossom haze along upper-left crown leaves
        canvas.drawOval(
          Rect.fromCenter(
            center: center.translate(-pw * 0.14, -phh * 0.18),
            width: pw * 0.56,
            height: phh * 0.48,
          ),
          Paint()..color = const Color(0xFFD8D0FF).withValues(alpha: 0.14),
        );
      }
    }

    // 88 Delicate multi-petal glowing peach/sakura blossom clusters across canopy
    for (final bl in _treeBlossoms) {
      final sway = math.sin(ph * 4 + bl.phase) * 1.5;
      final pos = Offset(cx + bl.x * rx * 0.94 + sway, cy + bl.y * ry * 0.92);
      final tw = 0.68 + 0.32 * math.sin(ph * 5 + bl.phase);
      final col = Color.lerp(const Color(0xFFFFA8CC), const Color(0xFFFFEDF5), bl.hue)!;
      final r = bl.size * sc;
      // Soft floral cluster glow
      canvas.drawCircle(
        pos,
        r * 2.2,
        Paint()..color = const Color(0xFFFF88B8).withValues(alpha: 0.11 * tw),
      );
      // Tiny 3-petal sakura cluster (much richer than plain dots!)
      final pPaint = Paint()..color = col.withValues(alpha: 0.86 * tw);
      for (var k = 0; k < 3; k++) {
        final a = bl.phase + k * (_tau / 3);
        canvas.drawCircle(
          pos.translate(math.cos(a) * r * 0.48, math.sin(a) * r * 0.48),
          r * 0.56,
          pPaint,
        );
      }
      canvas.drawCircle(pos, r * 0.30, Paint()..color = const Color(0xFFFFF5CC).withValues(alpha: 0.85 * tw));
    }

    // Soft curving weeping blossom twigs (delicate translucent curves, never stiff bead strings!)
    final vine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.72
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF475B82).withValues(alpha: 0.45);
    final r = math.Random(41);
    for (var i = 0; i < 6; i++) {
      final x = cx - rx * 0.78 + rx * 1.48 * (i / 5.0) + r.nextDouble() * 6;
      final y0 = cy + ry * (0.45 + r.nextDouble() * 0.30);
      final len = (16 + r.nextDouble() * 20) * sc;
      final sw = math.sin(ph * 4 + i * 1.1) * 4.2 + (i.isEven ? 3.0 : -3.0);
      final path = Path()
        ..moveTo(x, y0)
        ..cubicTo(x + sw * 0.32, y0 + len * 0.36, x - sw * 0.14, y0 + len * 0.72, x + sw, y0 + len);
      canvas.drawPath(path, vine);
      for (var k = 1; k <= 3; k++) {
        final f = k / 3.3;
        final bp = Offset(x + sw * f * f, y0 + len * f);
        canvas.drawOval(
          Rect.fromCenter(center: bp, width: 2.6 * sc, height: 1.5 * sc),
          Paint()
            ..color = (k.isEven ? const Color(0xFFFFC0DA) : const Color(0xFF6B8CB0))
                .withValues(alpha: 0.72),
        );
      }
    }

    // 2 Ornate swaying imperial silk palace lanterns hanging from the tree boughs
    _drawHangingPalaceLantern(canvas, Offset(w * 0.702, h * 0.376), s, 0.0, 1.02 * sc);
    _drawHangingPalaceLantern(canvas, Offset(w * 0.916, h * 0.362), s, 1.9, 0.86 * sc);
  }

  /// Ornate swaying imperial palace silk lantern with rich crimson-amber-gold
  /// glow, curved gold wire ribs, carved dark-lacquer crowns & swaying tassel.
  void _drawHangingPalaceLantern(Canvas c, Offset anchor, double s, double phaseOff, double sc) {
    final sw = math.sin(s / _loop * _tau * 5 + phaseOff) * 0.085;
    final flicker = 0.90 + 0.10 * math.sin(s * 3.1 + phaseOff);
    c.save();
    c.translate(anchor.dx, anchor.dy);
    c.rotate(sw);

    // Golden silk hanging cord
    c.drawLine(
      Offset.zero,
      Offset(0, 10.5 * sc),
      Paint()
        ..strokeWidth = 0.85 * sc
        ..color = const Color(0xFFE0C088),
    );
    final bodyCenter = Offset(0, 18.5 * sc);

    // Warm golden-rose radiance casting light on nearby branches
    c.drawCircle(
      bodyCenter,
      24 * sc,
      Paint()
        ..shader = ui.Gradient.radial(bodyCenter, 24 * sc, [
          const Color(0xFFFFD478).withValues(alpha: 0.40 * flicker),
          const Color(0xFFFF7A4A).withValues(alpha: 0.16 * flicker),
          const Color(0xFFBD2244).withValues(alpha: 0.05),
          Colors.transparent,
        ], const [0.0, 0.38, 0.70, 1.0]),
    );

    // Sculpted scalloped silk lantern body
    final bodyRect = Rect.fromCenter(center: bodyCenter, width: 13.0 * sc, height: 14.5 * sc);
    final body = RRect.fromRectAndRadius(bodyRect, Radius.circular(6.2 * sc));
    c.drawRRect(
      body,
      Paint()
        ..shader = ui.Gradient.radial(
          bodyCenter.translate(0, 0.8 * sc),
          8.5 * sc,
          const [
            Color(0xFFFFFFEC),
            Color(0xFFFFDC76),
            Color(0xFFF2633D),
            Color(0xFFA61A3A),
          ],
          const [0.0, 0.34, 0.72, 1.0],
        ),
    );

    // Delicate vertical curved gold-wire lantern ribs
    final rib = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55 * sc
      ..color = const Color(0xFF7D162E).withValues(alpha: 0.45);
    for (final factor in const [-0.46, 0.46]) {
      c.drawPath(
        Path()
          ..moveTo(0, 11.4 * sc)
          ..quadraticBezierTo(factor * 14.0 * sc, 18.5 * sc, 0, 25.6 * sc),
        rib,
      );
    }
    // Soft gold outer outline highlight
    c.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.55 * sc
        ..color = const Color(0xFFFFDB94).withValues(alpha: 0.55),
    );

    // Carved dark-ebony & brushed-gold top/bottom ornate crowns
    final woodCap = Paint()..color = const Color(0xFF3E1822);
    final goldTrim = Paint()..color = const Color(0xFFFFD885);
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, 11.2 * sc), width: 7.4 * sc, height: 2.0 * sc),
        Radius.circular(0.8 * sc),
      ),
      woodCap,
    );
    c.drawRect(Rect.fromCenter(center: Offset(0, 12.1 * sc), width: 6.2 * sc, height: 0.65 * sc), goldTrim);
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, 25.8 * sc), width: 7.4 * sc, height: 2.0 * sc),
        Radius.circular(0.8 * sc),
      ),
      woodCap,
    );
    c.drawRect(Rect.fromCenter(center: Offset(0, 24.9 * sc), width: 6.2 * sc, height: 0.65 * sc), goldTrim);

    // Golden silk knot bead + graceful multi-strand swaying crimson-gold tassel
    c.drawCircle(Offset(0, 27.6 * sc), 1.25 * sc, goldTrim);
    final tasselSway = math.sin(s / _loop * _tau * 5 + phaseOff - 0.85) * 2.5 * sc;
    for (final (ox, col) in const [
      (-0.7, Color(0xFFE03052)),
      (0.0, Color(0xFFFFC96E)),
      (0.7, Color(0xFFC82246)),
    ]) {
      c.drawPath(
        Path()
          ..moveTo(ox * sc, 28.4 * sc)
          ..quadraticBezierTo(tasselSway * 0.45 + ox * sc, 32.8 * sc, tasselSway + ox * 1.4 * sc, 37.5 * sc),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85 * sc
          ..strokeCap = StrokeCap.round
          ..color = col,
      );
    }
    c.restore();
  }

  // ------------------------------------------------------------------ swing & exquisite cổ trang mỹ nhân
  void _swingAndFairy(Canvas canvas, Size size, double s) {
    final h = size.height;
    // Velvety slow-motion 6.0 s pendulum cycle (6 seamless swings per 36 s loop)
    final phase = s / 6.0 * _tau;
    final theta = 0.205 * math.sin(phase) + 0.015 * math.sin(phase * 3);
    final omega = 0.205 * math.cos(phase) + 0.045 * math.cos(phase * 3);
    final pivot = _p(size, _pivotX, _pivotY);
    final len = fullScreen ? math.min(h * 0.165, 118.0) : h * _ropeLen;
    final fScale = fullScreen
        ? (size.width / 390.0).clamp(0.80, 1.10) * 0.90
        : (size.width / 390.0).clamp(0.80, 1.12) * 0.88;
    const ropeLocalX = 11.4;
    final ropeX = ropeLocalX * fScale;

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(theta);
    final seat = Offset(0, len);

    // Radiant golden aura (hào quang màu vàng) breathing softly with her swing
    final auraPulse = 0.5 + 0.5 * math.sin(phase * 2);
    final auraCenter = seat.translate(0, -14 * fScale);
    canvas.drawCircle(
      auraCenter,
      80 * fScale,
      Paint()
        ..shader = ui.Gradient.radial(auraCenter, 80 * fScale, [
          const Color(0xFFFFEC8E).withValues(alpha: 0.34 + 0.14 * auraPulse),
          const Color(0xFFFFC558).withValues(alpha: 0.18 + 0.08 * auraPulse),
          const Color(0xFFFF88BE).withValues(alpha: 0.09 + 0.05 * auraPulse),
          Colors.transparent,
        ], const [0.0, 0.36, 0.66, 1.0]),
    );

    // Slender braided silk-gold swing ropes anchored cleanly below the bough
    final rope = Paint()
      ..strokeWidth = 1.15 * fScale
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFE6CA98);
    final ropeTopY = 3.2 * fScale;
    // Far (right) rope
    canvas.drawLine(Offset(ropeX, ropeTopY), seat.translate(ropeX, 0), rope);
    for (var i = 1; i <= 4; i++) {
      final ry = ropeTopY + (len - ropeTopY) * (i / 5.4);
      final side = i.isEven ? 1.7 * fScale : -1.7 * fScale;
      canvas.drawCircle(
        Offset(ropeX + side, ry),
        1.15 * fScale,
        Paint()..color = i.isEven ? const Color(0xFFFFB2CE) : const Color(0xFF5FA896),
      );
    }

    // Carved rosewood swing board with gold trim directly beneath her hips
    final board = RRect.fromRectAndRadius(
      Rect.fromCenter(center: seat.translate(0, 1.8 * fScale), width: 32 * fScale, height: 3.6 * fScale),
      Radius.circular(1.8 * fScale),
    );
    canvas.drawRRect(board, Paint()..color = const Color(0xFF522D24));
    canvas.drawLine(
      seat.translate(-14.2 * fScale, 0.6 * fScale),
      seat.translate(14.2 * fScale, 0.6 * fScale),
      Paint()
        ..strokeWidth = 0.7 * fScale
        ..color = const Color(0xFFFFE4A8).withValues(alpha: 0.78),
    );

    // Near (left) rope drawn BEFORE her near hand so her fingers cleanly wrap it!
    canvas.drawLine(Offset(-ropeX, ropeTopY), seat.translate(-ropeX, 0), rope);
    for (var i = 1; i <= 4; i++) {
      final ry = ropeTopY + (len - ropeTopY) * (i / 5.4);
      final side = (i + 1).isEven ? 1.7 * fScale : -1.7 * fScale;
      canvas.drawCircle(
        Offset(-ropeX + side, ry),
        1.15 * fScale,
        Paint()..color = i.isEven ? const Color(0xFFFFB2CE) : const Color(0xFF5FA896),
      );
    }

    // Refined cổ trang mỹ nhân sitting on the swing with both hands locked on ropes
    canvas.save();
    canvas.translate(seat.dx, seat.dy);
    canvas.scale(fScale);
    _drawCelestialFairy(canvas, s, phase, theta, omega, ropeLocalX);
    canvas.restore();

    canvas.restore();
  }

  /// Exquisite cổ trang mỹ nhân:
  ///   • Refined porcelain oval face, willow brows, expressive almond eyes with
  ///     lashes & dual catchlights, dainty nose, blush & rose-petal lips
  ///   • Ornate double-loop chignon, golden lotus-pearl hairpin & flowing silk
  ///     hair ribbon + rich layered midnight-silk hair drifting with the swing
  ///   • Slender arms & curled porcelain hands locked cleanly on BOTH ropes
  ///   • Downward-draping translucent silk sleeves (zero wings/protrusions)
  ///   • Multi-tiered billowing rose-pink & champagne-ivory silk hanfu skirt
  ///     with embroidered gold hem bands & warm breathing golden aura
  void _drawCelestialFairy(
    Canvas c,
    double s,
    double phase,
    double theta,
    double omega,
    double ropeX,
  ) {
    const porcelainLight = Color(0xFFFFF8F2);
    const porcelain = Color(0xFFFFECE0);
    const porcelainShade = Color(0xFFE4B9B2);
    const hairDeep = Color(0xFF100A20);
    const hairMid = Color(0xFF2B1D4A);
    const hairSheen = Color(0xFF47346E);

    final lag1 = math.sin(phase - 0.85);
    final lag2 = math.sin(phase - 1.55);
    final lag3 = math.sin(phase - 2.20);
    final breeze = math.sin(s / _loop * _tau * 12);
    final windX = lag1 * 8.2 + lag2 * 4.4 + breeze * 1.1;
    final windTip = lag2 * 11.4 + lag3 * 5.2 + breeze * 1.8;
    final lean = -theta * 0.15;

    // Exact coordinate lock from seat-space rope points into leaned upper-body frame
    Offset toBodySpace(Offset seatPt) {
      final dx = seatPt.dx;
      final dy = seatPt.dy + 18.0;
      final cs = math.cos(-lean);
      final sn = math.sin(-lean);
      return Offset(dx * cs - dy * sn, -18.0 + dx * sn + dy * cs);
    }

    final rightGrip = toBodySpace(Offset(ropeX, -29.8));
    final leftGrip = toBodySpace(Offset(-ropeX, -28.0));

    final hairShader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [hairSheen, hairMid, hairDeep],
      stops: [0.0, 0.36, 1.0],
    ).createShader(const Rect.fromLTWH(-14, -66, 46, 66));

    // 1. Delicate slender S-curved silk hair ribbons undulating softly behind her hair
    for (final (dy, lenMul, sw, col) in const [
      (-54.2, 1.0, 1.35, Color(0xFFFF7BA8)),
      (-52.6, 0.82, 0.95, Color(0xFFFFDE96)),
    ]) {
      final rPath = Path()
        ..moveTo(4.0, dy)
        ..cubicTo(
          10.5 + windX * 0.28,
          dy + 3.0 + breeze * 0.8,
          14.0 + windTip * 0.45,
          dy + 13.5 * lenMul,
          19.5 + windTip * 0.68,
          dy + 23.0 * lenMul - breeze * 1.4,
        );
      c.drawPath(
        rPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = sw
          ..color = col.withValues(alpha: 0.78),
      );
    }

    // 2. Rich multi-layered long back midnight-silk hair cascading gracefully behind her
    final backHairMain = Path()
      ..moveTo(-5.5, -50.8)
      ..cubicTo(-1.0, -58.8, 6.8, -57.8, 8.6, -47.8)
      ..cubicTo(11.0 + windX * 0.26, -35.5, 13.0 + windTip * 0.42, -20.5, 16.0 + windTip * 0.58, -5.5)
      ..cubicTo(11.0 + windTip * 0.45, -7.8, 7.2 + windX * 0.30, -18.5, 4.4, -33.5)
      ..close();
    c.drawPath(backHairMain, Paint()..shader = hairShader);

    // Secondary soft trailing hair lock for lush volume & graceful taper
    final backHairWisp = Path()
      ..moveTo(5.8, -48.5)
      ..cubicTo(12.2 + windX * 0.32, -37.0, 15.6 + windTip * 0.48, -23.0, 19.2 + windTip * 0.65, -10.5)
      ..cubicTo(14.0 + windTip * 0.50, -16.8, 10.6 + windX * 0.34, -30.5, 4.8, -43.0)
      ..close();
    c.drawPath(backHairWisp, Paint()..color = hairMid.withValues(alpha: 0.86));

    // Soft moonlit hair sheen ribbons on back hair
    c.drawPath(
      Path()
        ..moveTo(6.4, -48.0)
        ..cubicTo(9.2 + windX * 0.22, -35.0, 11.0 + windTip * 0.38, -21.0, 13.6 + windTip * 0.52, -9.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.62
        ..color = const Color(0xFFCBBFFF).withValues(alpha: 0.42),
    );

    // 3. Dainty embroidered silk slippers peeking playfully beneath moving hem
    final slipX = -8.5 + windTip * 0.68;
    for (final (ox, oy, col) in [
      (slipX + 4.2, 29.0, const Color(0xFFE3A2C0)),
      (slipX - 1.2, 30.2, const Color(0xFFFFEBF4)),
    ]) {
      final shoe = Path()
        ..moveTo(ox + 3.6, oy - 1.6)
        ..quadraticBezierTo(ox - 1.4, oy + 1.9, ox - 5.0, oy - 0.3)
        ..quadraticBezierTo(ox - 5.9, oy - 2.2, ox - 3.5, oy - 2.1)
        ..lineTo(ox + 3.2, oy - 2.0)
        ..close();
      c.drawPath(shoe, Paint()..color = col);
      c.drawCircle(Offset(ox - 3.8, oy - 0.8), 0.52, Paint()..color = const Color(0xFFFFE28A));
    }

    // 4. LUXURIOUS MULTI-TIERED BILLOWING ROSE-PINK & CHAMPAGNE-IVORY HANFU SKIRT
    final glowPulse = 0.5 + 0.5 * math.sin(phase * 2);
    c.drawOval(
      Rect.fromCenter(center: Offset(windX * 0.34 - 1.5, 7), width: 108, height: 80),
      Paint()
        ..shader = ui.Gradient.radial(Offset(windX * 0.34 - 1.5, 7), 54, [
          const Color(0xFFFFEE96).withValues(alpha: 0.38 + 0.14 * glowPulse),
          const Color(0xFFFFC558).withValues(alpha: 0.20 + 0.08 * glowPulse),
          const Color(0xFFFF86BC).withValues(alpha: 0.11 + 0.05 * glowPulse),
          Colors.transparent,
        ], const [0.0, 0.38, 0.70, 1.0]),
    );

    c.save();
    c.translate(0, -18);
    c.scale(1.22, 1.04);
    c.translate(0, 18);
    const hemY = 26.5;

    // Tier A — Deep rose-magenta inner silk underskirt with organic billowing bell curve
    final innerSkirt = Path()
      ..moveTo(-5.2, -18)
      ..cubicTo(-10.5, -6, -21.5 + windX * 0.45, 9, -25.8 + windTip * 0.72, hemY + 1.5)
      ..cubicTo(
        -15 + windTip * 0.82,
        hemY + 6.8 + breeze * 1.1,
        -2 + windTip * 0.88,
        hemY + 4.0 - breeze * 0.7,
        9 + windTip * 0.96,
        hemY + 5.8 + breeze * 0.8,
      )
      ..quadraticBezierTo(17 + windTip * 1.04, hemY + 3.2, 22.0 + windTip * 1.08, hemY - 1.5)
      ..cubicTo(16.5 + windX * 0.55, 8, 9.5, -6, 5.2, -18)
      ..close();
    c.drawPath(
      innerSkirt,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE86EA8), Color(0xFFB52B6E), Color(0xFF7D184B)],
        ).createShader(const Rect.fromLTWH(-34, -20, 72, 56)),
    );

    // Tier B — Luminous sakura-rose pleated main silk ruqun skirt with scalloped wave hem
    final midSkirt = Path()
      ..moveTo(-5.6, -19)
      ..cubicTo(-11.2, -7.5, -23.0 + windX * 0.42, 7.5, -27.4 + windX * 0.80, hemY - 1.0)
      ..cubicTo(
        -19 + windTip * 0.74,
        hemY + 4.4 - breeze,
        -8 + windTip * 0.80,
        hemY + 1.8 + breeze * 0.6,
        2 + windTip * 0.86,
        hemY + 5.0 + breeze,
      )
      ..cubicTo(
        10 + windTip * 0.90,
        hemY + 3.2 - breeze * 0.6,
        15 + windTip * 0.92,
        hemY + 0.8,
        19.2 + windTip * 0.94,
        hemY - 2.6,
      )
      ..cubicTo(14.5 + windX * 0.46, 6.5, 8.8, -7.5, 5.6, -19)
      ..close();
    c.drawPath(
      midSkirt,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFE4F1), Color(0xFFFF8EC2), Color(0xFFD1408A)],
          stops: [0.0, 0.54, 1.0],
        ).createShader(const Rect.fromLTWH(-34, -20, 68, 54)),
    );

    // Delicate curved silk pleats + soft moonlight fold highlights
    final pleatDark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.52
      ..color = const Color(0xFFA62966).withValues(alpha: 0.26);
    final pleatLight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.48
      ..color = const Color(0xFFFFF4FA).withValues(alpha: 0.36);
    for (var i = -4; i <= 4; i++) {
      final f = i / 4.0;
      final topX = f * 4.8;
      final botX = f * 18.0 + windTip * 0.78 - 3.0;
      final botY = hemY + 1.8 - f.abs() * 2.2;
      final p = Path()
        ..moveTo(topX, -18)
        ..quadraticBezierTo(topX * 1.65 + windX * 0.32, 3, botX, botY);
      c.drawPath(p, i.isEven ? pleatDark : pleatLight);
    }

    // Tier C — Champagne-ivory translucent outer silk gauze layer with scalloped gold hem
    final sheerSkirt = Path()
      ..moveTo(-6.0, -19)
      ..cubicTo(-12.5, -9, -25.0 + windX * 0.48, 3.5, -29.2 + windX * 0.88, hemY - 5.8)
      ..cubicTo(
        -20 + windTip * 0.66,
        hemY + 0.5 + breeze,
        -9 + windTip * 0.74,
        hemY - 1.4 - breeze * 0.5,
        0 + windTip * 0.80,
        hemY + 1.4 + breeze * 0.8,
      )
      ..cubicTo(
        8 + windTip * 0.88,
        hemY - 0.5 - breeze * 0.5,
        13 + windTip * 0.92,
        hemY - 2.6,
        16.6 + windTip * 0.95,
        hemY - 6.4,
      )
      ..cubicTo(13.2 + windX * 0.42, 3.0, 8.0, -9.0, 6.0, -19)
      ..close();
    c.drawPath(
      sheerSkirt,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFFEFA).withValues(alpha: 0.84),
            const Color(0xFFFFE5CA).withValues(alpha: 0.46),
            const Color(0xFFFFC5DF).withValues(alpha: 0.28),
          ],
        ).createShader(const Rect.fromLTWH(-34, -20, 68, 46)),
    );
    // Scalloped golden embroidered trim tracing the sheer silk hem
    final hemCurve = Path()
      ..moveTo(-29.2 + windX * 0.88, hemY - 5.8)
      ..cubicTo(
        -20 + windTip * 0.66,
        hemY + 0.5 + breeze,
        -9 + windTip * 0.74,
        hemY - 1.4 - breeze * 0.5,
        0 + windTip * 0.80,
        hemY + 1.4 + breeze * 0.8,
      )
      ..cubicTo(
        8 + windTip * 0.88,
        hemY - 0.5 - breeze * 0.5,
        13 + windTip * 0.92,
        hemY - 2.6,
        16.6 + windTip * 0.95,
        hemY - 6.4,
      );
    c.drawPath(
      hemCurve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05
        ..color = Color.lerp(const Color(0xFFFFDF82), const Color(0xFFFFF8D8), glowPulse)!
            .withValues(alpha: 0.90),
    );
    c.restore();

    // Delicate 4-point golden stardust motes orbiting around her billowing skirt
    for (var i = 0; i < 6; i++) {
      final u = i / 5.0;
      final sx = (-22 + 44 * u) + windTip * 0.76 + math.sin(s * 2.0 + i * 1.9) * 2.6;
      final sy = 17.0 + (i.isEven ? 5.0 : -3.5) + math.cos(s * 1.8 + i) * 2.2;
      final tw = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(s * 3.6 + i * 2.1));
      _drawFourPointStar(c, Offset(sx, sy), 2.3, 2.3, const Color(0xFFFFEEA0), 0.86 * tw);
    }

    // 5. Upper body (leans gently into the swing arc)
    c.save();
    c.translate(0, -18);
    c.rotate(lean);
    c.translate(0, 18);

    // 5a. FAR (RIGHT) ARM + NATURAL DRAPING SILK SLEEVE + HAND GRIPPING RIGHT ROPE
    final rShoulder = const Offset(5.2, -34.2);
    final rElbow = Offset((rShoulder.dx + rightGrip.dx) * 0.54, -28.4);
    final farSleeve = Path()
      ..moveTo(rShoulder.dx - 0.6, rShoulder.dy - 1.4)
      ..quadraticBezierTo(rElbow.dx, rElbow.dy - 1.4, rightGrip.dx - 1.2, rightGrip.dy + 1.0)
      ..cubicTo(
        rightGrip.dx - 0.6 + windX * 0.14,
        rightGrip.dy + 9.8,
        rElbow.dx + 1.2 + windX * 0.18,
        rElbow.dy + 10.6,
        rShoulder.dx - 0.2,
        -22.0,
      )
      ..close();
    c.drawPath(
      farSleeve,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF5F9), Color(0xFFF6B7D4)],
        ).createShader(Rect.fromPoints(rShoulder, rightGrip.translate(4, 14))),
    );
    final armPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.15
      ..color = porcelain;
    c.drawPath(
      Path()
        ..moveTo(rShoulder.dx, rShoulder.dy)
        ..quadraticBezierTo(rElbow.dx, rElbow.dy, rightGrip.dx, rightGrip.dy),
      armPaint,
    );
    _drawGrippingHand(c, rightGrip, porcelain, porcelainShade);

    // 5b. Crossed cổ trang jiaoling (giao lĩnh) embroidered bodice
    final bodice = Path()
      ..moveTo(-5.8, -35.2)
      ..cubicTo(-2.0, -37.8, 2.6, -37.8, 5.8, -35.2)
      ..lineTo(4.9, -19.0)
      ..lineTo(-4.9, -19.0)
      ..close();
    c.drawPath(
      bodice,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFCFA), Color(0xFFFAD2E5)],
        ).createShader(const Rect.fromLTWH(-7, -38, 14, 19)),
    );
    final collarRose = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFD9447A);
    final collarGold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.50
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFFFDF8A);
    c.drawLine(const Offset(-3.8, -36.5), const Offset(2.0, -23.8), collarRose);
    c.drawLine(const Offset(-3.0, -36.5), const Offset(2.5, -24.3), collarGold);
    c.drawLine(const Offset(3.4, -36.5), const Offset(-0.5, -28.6), collarRose);

    // High Empire rose-crimson & gold waist sash + jade pendant + flowing waist ribbons
    final sash = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(0, -19.8), width: 11.2, height: 3.4),
      const Radius.circular(1.7),
    );
    c.drawRRect(
      sash,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFEC4E82), Color(0xFFB8265A)],
        ).createShader(sash.outerRect),
    );
    c.drawLine(
      const Offset(-4.8, -19.8),
      const Offset(4.8, -19.8),
      Paint()
        ..strokeWidth = 0.55
        ..color = const Color(0xFFFFE59E).withValues(alpha: 0.85),
    );
    for (final d in const [-1.4, 1.6]) {
      c.drawPath(
        Path()
          ..moveTo(d, -18.0)
          ..quadraticBezierTo(d + windX * 0.32, -3.0, d + windTip * 0.66, 13.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.05
          ..color = const Color(0xFFFF86B6).withValues(alpha: 0.86),
      );
    }
    c.drawCircle(Offset(windX * 0.14, -12.2), 1.45, Paint()..color = const Color(0xFF7CF2D2));
    c.drawCircle(Offset(windX * 0.14, -12.2), 0.70, Paint()..color = const Color(0xFFD8FFF4));

    // 5c. Graceful natural porcelain neck (proportioned delicately to her shoulders)
    c.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-2.1, -41.4, 3.5, 6.2), const Radius.circular(1.7)),
      Paint()..color = porcelain,
    );
    c.drawArc(
      const Rect.fromLTWH(-2.2, -41.6, 3.8, 2.2),
      0.15,
      math.pi - 0.3,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = porcelainShade.withValues(alpha: 0.50),
    );

    // 5d. ANGELIC REFINED MỸ NHÂN FACE (nestled naturally on her graceful neck!)
    c.save();
    c.translate(0, 3.0);
    c.drawCircle(
      const Offset(-0.6, -51.4),
      14.0,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(-0.6, -51.4), 14.0, [
          const Color(0xFFFFEDA8).withValues(alpha: 0.24),
          Colors.transparent,
        ]),
    );

    // Soft youthful heart-oval porcelain face
    final face = Path()
      ..moveTo(-1.0, -58.2)
      ..cubicTo(4.4, -58.2, 5.2, -52.8, 4.2, -48.2)
      ..cubicTo(3.2, -45.2, 0.5, -43.9, -1.6, -43.9)
      ..cubicTo(-3.9, -44.0, -6.4, -45.4, -7.1, -48.6)
      ..cubicTo(-7.8, -52.8, -6.5, -58.2, -1.0, -58.2)
      ..close();
    c.drawPath(
      face,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [porcelainLight, porcelain, porcelainShade],
          stops: [0.0, 0.68, 1.0],
        ).createShader(const Rect.fromLTWH(-8, -59, 14, 16)),
    );

    // Soft feathered peach-rose cheek blush
    for (final (bx, by, br) in const [(-4.9, -48.6, 2.3), (0.5, -48.5, 1.9)]) {
      c.drawCircle(
        Offset(bx, by),
        br,
        Paint()
          ..shader = ui.Gradient.radial(Offset(bx, by), br, [
            const Color(0xFFFF8BA8).withValues(alpha: 0.34),
            Colors.transparent,
          ]),
      );
    }

    // Soft slender willow eyebrows (delicate & gentle — never harsh black!)
    final brow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.44
      ..color = const Color(0xFF4C304D).withValues(alpha: 0.78);
    c.drawPath(
      Path()
        ..moveTo(-6.1, -53.2)
        ..quadraticBezierTo(-4.6, -54.0, -3.1, -53.4),
      brow,
    );
    c.drawPath(
      Path()
        ..moveTo(-1.2, -53.4)
        ..quadraticBezierTo(0.3, -53.9, 1.6, -53.0),
      brow,
    );

    // Soft dreamy cổ trang almond eyes (delicate upper lash + warm plum iris + starry glint)
    void drawSoftEye(double cx, double cy, double wEye, double hEye, bool leftEye) {
      // Subtle warm iris oval (no stark cartoon white rings!)
      c.drawOval(
        Rect.fromCenter(center: Offset(cx, cy + 0.08), width: wEye * 0.76, height: hEye * 0.92),
        Paint()..color = const Color(0xFF2B1838),
      );
      // Warm soft violet-gold lower iris reflection
      c.drawArc(
        Rect.fromCenter(center: Offset(cx, cy + 0.16), width: wEye * 0.54, height: hEye * 0.60),
        0.25,
        math.pi - 0.5,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.42
          ..color = const Color(0xFF966BB8).withValues(alpha: 0.75),
      );
      // Delicate curved upper lash line with soft upturned outer wing
      final wingX = leftEye ? cx - wEye * 0.62 : cx + wEye * 0.62;
      c.drawPath(
        Path()
          ..moveTo(cx - wEye * 0.52, cy + 0.08)
          ..quadraticBezierTo(cx, cy - hEye * 0.66, cx + wEye * 0.52, cy + 0.08),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.58
          ..color = const Color(0xFF22122C),
      );
      c.drawLine(
        Offset(leftEye ? cx - wEye * 0.46 : cx + wEye * 0.46, cy),
        Offset(wingX, cy - 0.36),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.42
          ..color = const Color(0xFF22122C),
      );
      // Luminous pearlescent starlight catchlight
      c.drawCircle(Offset(cx - wEye * 0.15, cy - hEye * 0.15), 0.42, Paint()..color = Colors.white);
      c.drawCircle(
        Offset(cx + wEye * 0.16, cy + hEye * 0.18),
        0.22,
        Paint()..color = const Color(0xFFFFF4DC).withValues(alpha: 0.85),
      );
    }

    drawSoftEye(-4.6, -51.3, 2.55, 1.75, true);
    drawSoftEye(0.1, -51.2, 2.40, 1.68, false);

    // Subtle dainty nose shadow tint
    c.drawCircle(
      const Offset(-2.4, -49.1),
      0.34,
      Paint()..color = const Color(0xFFD6A49E).withValues(alpha: 0.55),
    );

    // Gentle rose-petal Cupid's-bow smile
    c.drawPath(
      Path()
        ..moveTo(-3.6, -46.6)
        ..quadraticBezierTo(-2.9, -47.2, -2.3, -46.8)
        ..quadraticBezierTo(-1.7, -47.2, -1.0, -46.6)
        ..quadraticBezierTo(-2.3, -45.5, -3.6, -46.6)
        ..close(),
      Paint()..color = const Color(0xFFE25D82),
    );
    c.drawLine(
      const Offset(-2.8, -46.2),
      const Offset(-1.8, -46.2),
      Paint()
        ..strokeWidth = 0.40
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFBACD).withValues(alpha: 0.85),
    );

    // Soft sculpted crown hair + feathery parted forehead bangs
    final crownHair = Path()
      ..moveTo(-7.6, -50.6)
      ..cubicTo(-8.5, -60.6, 5.6, -61.4, 6.6, -50.2)
      ..cubicTo(6.5, -47.4, 4.2, -52.8, 1.2, -55.2)
      ..cubicTo(-0.8, -56.4, -2.6, -56.0, -4.4, -54.6)
      ..cubicTo(-5.8, -53.4, -6.8, -52.0, -7.6, -50.6)
      ..close();
    c.drawPath(crownHair, Paint()..shader = hairShader);

    // Wispy parted forehead tendrils & soft cheek-hugging locks (tóc mai)
    final wispPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = hairDeep;
    c.drawPath(
      Path()
        ..moveTo(-2.2, -56.4)
        ..quadraticBezierTo(-3.4, -54.8, -4.4, -53.6),
      wispPaint..strokeWidth = 0.65,
    );
    c.drawPath(
      Path()
        ..moveTo(-0.4, -56.2)
        ..quadraticBezierTo(0.8, -54.8, 1.6, -53.4),
      wispPaint..strokeWidth = 0.65,
    );
    c.drawPath(
      Path()
        ..moveTo(-7.0, -52.4)
        ..quadraticBezierTo(-7.9, -47.2, -6.5 + windX * 0.06, -41.5),
      wispPaint..strokeWidth = 1.05,
    );
    c.drawPath(
      Path()
        ..moveTo(4.4, -51.8)
        ..quadraticBezierTo(5.6, -46.8, 4.8 + windX * 0.08, -40.8),
      wispPaint..strokeWidth = 1.15,
    );

    // Ornate double-loop cổ trang chignon + luminous pearl arc + golden lotus hairpin
    c.drawOval(
      Rect.fromCenter(center: const Offset(2.2, -59.8), width: 7.8, height: 5.0),
      Paint()..shader = hairShader,
    );
    c.drawOval(
      Rect.fromCenter(center: const Offset(-1.2, -59.2), width: 5.2, height: 3.8),
      Paint()..shader = hairShader,
    );
    for (final (px, py) in const [(-2.4, -57.9), (-0.7, -58.4), (1.0, -58.3), (2.7, -57.8)]) {
      c.drawCircle(Offset(px, py), 0.68, Paint()..color = const Color(0xFFFFFAF0));
    }
    const pinPos = Offset(4.2, -57.8);
    c.drawLine(
      const Offset(1.8, -57.0),
      const Offset(8.2, -60.2),
      Paint()
        ..strokeWidth = 0.85
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFDE7D),
    );
    c.drawCircle(pinPos, 2.2, Paint()..color = const Color(0xFFFFE188));
    c.drawCircle(pinPos, 0.98, Paint()..color = const Color(0xFFFF6E9E));
    final pearlX = pinPos.dx + windX * 0.14;
    c.drawLine(
      pinPos,
      Offset(pearlX, pinPos.dy + 6.2),
      Paint()
        ..strokeWidth = 0.52
        ..color = const Color(0xFFFFE6A3),
    );
    c.drawCircle(Offset(pearlX, pinPos.dy + 7.0), 1.1, Paint()..color = const Color(0xFFFFFCF2));
    c.restore();

    // 5e. NEAR (LEFT) ARM + NATURAL DOWNWARD SILK BELL SLEEVE + HAND GRIPPING LEFT ROPE
    final lShoulder = const Offset(-5.0, -34.2);
    final lElbow = Offset((lShoulder.dx + leftGrip.dx) * 0.54, -27.2);
    final nearSleeve = Path()
      ..moveTo(lShoulder.dx, lShoulder.dy - 1.4)
      ..quadraticBezierTo(lElbow.dx, lElbow.dy - 1.4, leftGrip.dx + 1.4, leftGrip.dy + 1.0)
      ..cubicTo(
        leftGrip.dx + 1.2 + windX * 0.16,
        leftGrip.dy + 10.6,
        lElbow.dx + 1.0 + windX * 0.22,
        lElbow.dy + 11.8,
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
            const Color(0xFFFFFBFC).withValues(alpha: 0.96),
            const Color(0xFFFFC5DF).withValues(alpha: 0.88),
          ],
        ).createShader(Rect.fromPoints(lShoulder, leftGrip.translate(-4, 15))),
    );
    c.drawPath(
      nearSleeve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.60
        ..color = const Color(0xFFFFE4A0).withValues(alpha: 0.78),
    );
    c.drawPath(
      Path()
        ..moveTo(lShoulder.dx, lShoulder.dy)
        ..quadraticBezierTo(lElbow.dx, lElbow.dy, leftGrip.dx, leftGrip.dy),
      armPaint,
    );
    _drawGrippingHand(c, leftGrip, porcelain, porcelainShade);

    // 5f. Soft slender silky shoulder lock curving gracefully along her right shoulder edge
    //     (never blocking her face, bodice collar, or waist sash!)
    final shoulderLock = Path()
      ..moveTo(4.0, -52.2)
      ..cubicTo(6.4, -47.5, 6.2, -41.5, 5.4, -35.0)
      ..cubicTo(6.2 + windX * 0.18, -28.0, 5.4 + windX * 0.28, -20.5, 6.4 + windTip * 0.36, -12.5)
      ..cubicTo(4.4 + windTip * 0.30, -15.5, 3.6 + windX * 0.20, -22.5, 3.6 + windX * 0.10, -31.0)
      ..cubicTo(3.8, -38.5, 4.0, -45.5, 4.0, -52.2)
      ..close();
    c.drawPath(shoulderLock, Paint()..shader = hairShader);
    c.drawPath(
      Path()
        ..moveTo(4.8, -46.0)
        ..cubicTo(5.4, -38.0, 5.0 + windX * 0.16, -28.0, 5.4 + windTip * 0.28, -16.0),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.55
        ..color = const Color(0xFFFFDF98).withValues(alpha: 0.65),
    );

    c.restore();
  }

  void _drawGrippingHand(Canvas c, Offset grip, Color skin, Color shade) {
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: grip, width: 3.6, height: 4.1),
        const Radius.circular(1.7),
      ),
      Paint()..color = skin,
    );
    final crease = Paint()
      ..strokeWidth = 0.45
      ..color = shade;
    c.drawLine(grip.translate(-1.3, -0.8), grip.translate(1.3, -0.8), crease);
    c.drawLine(grip.translate(-1.3, 0.6), grip.translate(1.3, 0.6), crease);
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
      final a = 0.20 + 0.72 * pulse;
      final col = Color.lerp(const Color(0xFFFFEC9C), const Color(0xFFFFD180), f.hue)!;
      final o = Offset(x, y);
      p.color = col.withValues(alpha: 0.055 * a);
      canvas.drawCircle(o, 7.6 * f.size, p);
      p.color = col.withValues(alpha: 0.18 * a);
      canvas.drawCircle(o, 3.6 * f.size, p);
      p.color = const Color(0xFFFFFDE8).withValues(alpha: 0.52 + 0.42 * pulse);
      canvas.drawCircle(o, 1.15 * f.size, p);

      // Soft golden reflection when drifting above the starlit river
      if (y > h * 0.55 && y < h * 0.98) {
        final u = ((y - h * 0.548) / (h * 0.472)).clamp(0.0, 1.0);
        if (x > _edgeL(size, u).dx && x < _edgeR(size, u).dx) {
          p.color = col.withValues(alpha: 0.24 * a);
          canvas.drawOval(
            Rect.fromCenter(center: o.translate(0, 5.2), width: 4.8 * f.size, height: 1.5),
            p,
          );
        }
      }
    }
  }

  void _petals(Canvas canvas, Size size, double s) {
    final ph = s / _loop;
    final p = Paint();
    for (var i = 0; i < 16; i++) {
      final k = (ph * (2 + i % 3) + i / 16) % 1.0;
      final x = size.width * (0.94 - 0.68 * k + 0.04 * math.sin(k * 10 + i));
      final y = size.height * (0.18 + 0.64 * k + 0.02 * math.cos(k * 8 + i));
      final alpha = 0.68 * math.sin(k * math.pi);
      p.color = (i.isEven ? const Color(0xFFFFBDD6) : const Color(0xFFFFE6F0))
          .withValues(alpha: alpha.clamp(0.0, 1.0));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(k * 11 + i);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 4.4, height: 2.2), p);
      canvas.restore();
    }
  }
}
