import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/app_services.dart' show Haptics;
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/dnk_ui.dart' show RemoteImage;
import '../common/motion.dart';

/// “Dòng trôi” visual language — a night river with paper-light posts.
///
/// Everything here is local to `features/social` so the feed and the post
/// detail page share the exact same palette and painters: deep indigo water,
/// warm giấy-dó paper, ink, and firefly gold.
abstract final class StreamPalette {
  static const Color night0 = Color(0xFF05060D);
  static const Color night1 = Color(0xFF0A0D1A);
  static const Color night2 = Color(0xFF141A2E);
  static const Color water = Color(0xFF0B1020);
  static const Color paper = Color(0xFFF5E9D2);
  static const Color paperWarm = Color(0xFFEAD7B4);
  static const Color paperDeep = Color(0xFFD9C09A);
  static const Color paperEdge = Color(0xFFC4A87B);
  static const Color ink = Color(0xFF2B2419);
  static const Color inkSoft = Color(0xFF6C5B45);
  static const Color inkFaint = Color(0xFF9E8A6C);
  static const Color firefly = Color(0xFFFFE49C);
  static const Color moon = Color(0xFFF4EDDC);
}

/// True when the OS asks apps to reduce motion.
bool streamReduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

// ============================================================================
// background
// ============================================================================

/// Deep night river: moon bloom, slow star drift and a parallax mote field.
///
/// [scroll] is any `Listenable` (usually a `ValueNotifier<double>` fed by the
/// list position), painted into the parallax offset without rebuilding widgets.
class NightRiverBackground extends StatefulWidget {
  const NightRiverBackground({
    super.key,
    required this.scroll,
    this.intensity = 1,
    this.starCount = 90,
    this.moteCount = 26,
  });

  final Listenable scroll;
  final double intensity;
  final int starCount;
  final int moteCount;

  @override
  State<NightRiverBackground> createState() => _NightRiverBackgroundState();
}

class _NightRiverBackgroundState extends State<NightRiverBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 90),
  );
  late final List<_Star> _stars = _makeStars(widget.starCount, seed: 7);
  late final List<_Star> _motes = _makeStars(widget.moteCount, seed: 23);

  @override
  void initState() {
    super.initState();
    _drift.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (streamReduceMotion(context)) {
      if (_drift.isAnimating) _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _RiverPainter(
          drift: _drift,
          scroll: widget.scroll,
          stars: _stars,
          motes: _motes,
          intensity: widget.intensity,
          animate: !streamReduceMotion(context),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _Star {
  const _Star({
    required this.x,
    required this.y,
    required this.radius,
    required this.phase,
    required this.speed,
    required this.tint,
  });

  final double x;
  final double y;
  final double radius;
  final double phase;
  final double speed;
  final Color tint;
}

List<_Star> _makeStars(int count, {required int seed}) {
  final random = math.Random(seed);
  const tints = [StreamPalette.moon, StreamPalette.firefly, Color(0xFFBFD3F2)];
  return List<_Star>.generate(count, (index) {
    return _Star(
      x: random.nextDouble(),
      y: random.nextDouble(),
      radius: 0.6 + random.nextDouble() * 1.5,
      phase: random.nextDouble() * math.pi * 2,
      speed: 0.35 + random.nextDouble() * 0.9,
      tint: tints[index % tints.length],
    );
  }, growable: false);
}

class _RiverPainter extends CustomPainter {
  _RiverPainter({
    required this.drift,
    required this.scroll,
    required this.stars,
    required this.motes,
    required this.intensity,
    required this.animate,
  }) : super(repaint: Listenable.merge([drift, scroll]));

  final Animation<double> drift;
  final Listenable scroll;
  final List<_Star> stars;
  final List<_Star> motes;
  final double intensity;
  final bool animate;

  double get _parallaxValue {
    final value = scroll;
    if (value is ValueListenable<double>) return value.value;
    return 0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final t = animate ? drift.value : 0.12;
    final parallax = _parallaxValue.clamp(0.0, 2.0);

    // ---- night water
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            StreamPalette.night0,
            StreamPalette.night1,
            StreamPalette.night2,
            StreamPalette.water,
          ],
          stops: [0.0, 0.36, 0.7, 1.0],
        ).createShader(rect),
    );

    // ---- moon bloom (upper right, below the app bar veil)
    final moonCenter = Offset(size.width * 0.78, size.height * 0.17);
    final moonRadius = size.width * 0.56;
    canvas.drawCircle(
      moonCenter,
      moonRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            StreamPalette.moon.withValues(alpha: 0.30 * intensity),
            StreamPalette.firefly.withValues(alpha: 0.12 * intensity),
            Colors.transparent,
          ],
          stops: const [0.0, 0.30, 1.0],
        ).createShader(Rect.fromCircle(center: moonCenter, radius: moonRadius)),
    );
    final discCenter = moonCenter.translate(
      -size.width * 0.03,
      size.height * 0.01,
    );
    final discRadius = size.width * 0.075;
    canvas.drawCircle(
      discCenter.translate(discRadius * 0.32, -discRadius * 0.16),
      discRadius * 0.9,
      Paint()..color = StreamPalette.moon.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      discCenter,
      discRadius,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFEFAF0), Color(0xFFEFE2C4)],
        ).createShader(Rect.fromCircle(center: discCenter, radius: discRadius)),
    );
    canvas.drawCircle(
      discCenter.translate(-discRadius * 0.22, discRadius * 0.18),
      discRadius * 0.13,
      Paint()..color = const Color(0x2E211812),
    );

    // ---- stars (upper 2/3, slow drift downward with parallax)
    for (final star in stars) {
      final x = star.x * size.width;
      final baseY = star.y * size.height * 0.72;
      final y =
          (baseY + (t * 40 * star.speed) + parallax * 18 * star.speed) %
          (size.height * 0.8);
      final twinkle = animate
          ? 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 2 + star.phase))
          : 0.6;
      canvas.drawCircle(
        Offset(x, y),
        star.radius,
        Paint()
          ..color = star.tint.withValues(alpha: 0.45 * twinkle * intensity),
      );
    }

    // ---- river shimmer bands in the lower third
    final waterTop = size.height * 0.62;
    for (var i = 0; i < 9; i++) {
      final bandY = waterTop + (size.height - waterTop) * (i / 9);
      final wave = math.sin((t * math.pi * 2) + i * 0.9) * 0.5 + 0.5;
      final alpha = (0.02 + 0.05 * wave) * intensity;
      final left = size.width * (0.18 - 0.1 * wave);
      final right = size.width * (0.52 + 0.28 * wave);
      canvas.drawLine(
        Offset(left, bandY),
        Offset(right, bandY),
        Paint()
          ..strokeWidth = 0.8 + 1.8 * wave
          ..strokeCap = StrokeCap.round
          ..color = StreamPalette.moon.withValues(alpha: alpha),
      );
      canvas.drawLine(
        Offset(size.width - right, bandY + 3),
        Offset(size.width - left * 0.6, bandY + 3),
        Paint()
          ..strokeWidth = 0.7 + 1.1 * wave
          ..strokeCap = StrokeCap.round
          ..color = StreamPalette.firefly.withValues(alpha: alpha * 0.8),
      );
    }

    // ---- drifting motes / fireflies over the water
    for (final mote in motes) {
      final angle = t * math.pi * 2 * mote.speed + mote.phase;
      final x = (mote.x + 0.035 * math.sin(angle)) * size.width;
      final y =
          (mote.y + 0.06 * math.cos(angle * 0.7)) * size.height -
          parallax * 26 * mote.speed;
      final glow = animate ? 0.35 + 0.65 * (0.5 + 0.5 * math.cos(angle)) : 0.5;
      final r = 1.2 + mote.radius;
      canvas.drawCircle(
        Offset(x, y % size.height),
        r * 4,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  StreamPalette.firefly.withValues(
                    alpha: 0.10 * glow * intensity,
                  ),
                  Colors.transparent,
                ],
              ).createShader(
                Rect.fromCircle(
                  center: Offset(x, y % size.height),
                  radius: r * 4,
                ),
              ),
      );
      canvas.drawCircle(
        Offset(x, y % size.height),
        r * 0.7,
        Paint()
          ..color = StreamPalette.firefly.withValues(
            alpha: 0.55 * glow * intensity,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RiverPainter oldDelegate) =>
      oldDelegate.animate != animate || oldDelegate.intensity != intensity;
}

// ============================================================================
// paper
// ============================================================================

/// Warm paper surface with fibre grain and a soft candle glow.
///
/// Used by stream cards, the empty scroll and the reading sheet.
class PaperSurface extends StatelessWidget {
  const PaperSurface({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(20)),
    this.glow = 0.25,
    this.padding = const EdgeInsets.all(14),
    this.margin = EdgeInsets.zero,
    this.onTap,
    this.seed = 3,
  });

  final Widget child;
  final BorderRadius radius;
  final double glow;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final surface = Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            StreamPalette.paper,
            StreamPalette.paperWarm,
            StreamPalette.paperDeep,
          ],
          stops: [0.0, 0.6, 1.0],
        ),
        border: Border.all(
          color: StreamPalette.paperEdge.withValues(alpha: 0.85),
        ),
        boxShadow: [
          BoxShadow(
            color: StreamPalette.firefly.withValues(alpha: 0.09 + 0.16 * glow),
            blurRadius: 22 + 18 * glow,
            spreadRadius: 1 + 2 * glow,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        foregroundPainter: _PaperGrainPainter(seed),
        child: Padding(padding: padding, child: child),
      ),
    );
    if (onTap == null) return surface;
    return PressableScale(onTap: onTap, scale: 0.985, child: surface);
  }
}

class _PaperGrainPainter extends CustomPainter {
  _PaperGrainPainter(this.seed);

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final fibre = Paint()..strokeWidth = 0.6;
    for (var i = 0; i < 46; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final length = 3 + random.nextDouble() * 9;
      fibre.color = StreamPalette.inkFaint.withValues(
        alpha: 0.05 + random.nextDouble() * 0.05,
      );
      canvas.drawLine(Offset(x, y), Offset(x + length, y + 1), fibre);
    }
    // faint edge stain, like tea on the rim
    final stain = Paint()
      ..shader = RadialGradient(
        center: Alignment.topRight,
        radius: 1.15,
        colors: [
          Colors.transparent,
          StreamPalette.paperEdge.withValues(alpha: 0.18),
        ],
        stops: const [0.7, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, stain);
  }

  @override
  bool shouldRepaint(covariant _PaperGrainPainter oldDelegate) =>
      oldDelegate.seed != seed;
}

/// Paper-toned ink text styles, so every stream screen stays consistent.
abstract final class InkType {
  static const TextStyle body = TextStyle(
    fontFamily: 'BeVietnamPro',
    fontSize: 14.5,
    height: 1.62,
    color: StreamPalette.ink,
  );

  static const TextStyle title = TextStyle(
    fontFamily: 'BeVietnamPro',
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 1.2,
    color: StreamPalette.ink,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: 'BeVietnamPro',
    fontSize: 11,
    color: StreamPalette.inkFaint,
  );

  static TextStyle serif(double size, {Color color = StreamPalette.ink}) =>
      TextStyle(
        fontFamily: 'Playfair',
        fontSize: size,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: color,
      );
}

/// Avatar in a tiny paper lantern: warm halo, brass rim, a flame spark.
class LanternAvatar extends StatelessWidget {
  const LanternAvatar({
    super.key,
    this.imageUrl,
    this.initials = '?',
    this.size = 44,
    this.onTap,
    this.live = false,
  });

  final String? imageUrl;
  final String initials;
  final double size;
  final VoidCallback? onTap;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final avatar = SizedBox(
      width: size + 8,
      height: size + 8,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size + 8,
            height: size + 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  StreamPalette.firefly.withValues(alpha: 0.30),
                  Colors.transparent,
                ],
                stops: const [0.55, 1.0],
              ),
            ),
          ),
          DnkAvatar(
            imageUrl: imageUrl,
            initials: initials,
            size: size,
            borderColor: StreamPalette.paperEdge,
          ),
          Positioned(
            top: -1,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: live ? DnkColors.live : StreamPalette.firefly,
                boxShadow: [
                  BoxShadow(
                    color: (live ? DnkColors.live : StreamPalette.firefly)
                        .withValues(alpha: 0.8),
                    blurRadius: 7,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return avatar;
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap!();
      },
      behavior: HitTestBehavior.opaque,
      child: avatar,
    );
  }
}

/// Image slot with a slow Ken-Burns drift while the card is on screen.
///
/// Falls back to a static frame when [active] is false or motion is reduced.
class KenBurnsImage extends StatefulWidget {
  const KenBurnsImage({
    super.key,
    required this.url,
    this.height = 200,
    this.radius = const BorderRadius.all(Radius.circular(12)),
  });

  final String? url;
  final double height;
  final BorderRadius radius;

  @override
  State<KenBurnsImage> createState() => _KenBurnsImageState();
}

class _KenBurnsImageState extends State<KenBurnsImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _zoom = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = streamReduceMotion(context);
    if (_reduced) {
      _zoom.value = 0.4;
    } else if (!_zoom.isAnimating) {
      _zoom.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.radius,
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _zoom,
              builder: (context, child) {
                final t = Curves.easeInOut.transform(_zoom.value);
                return Transform.scale(
                  scale: 1.02 + 0.09 * t,
                  alignment: Alignment(-0.65 + 1.3 * t, -0.4 + 0.8 * (1 - t)),
                  child: child,
                );
              },
              child: RemoteImage(url: widget.url),
            ),
            // paper border + warm grade so photos sit inside the sheet
            const DecoratedBox(
              decoration: BoxDecoration(
                border: Border.fromBorderSide(
                  BorderSide(color: StreamPalette.paperEdge, width: 0.8),
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x33F5E9D2), Color(0x00000000)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal strip of glowing fireflies that run during a like.
class FireflyFlight extends StatelessWidget {
  const FireflyFlight({
    super.key,
    required this.progress,
    required this.width,
    required this.height,
    this.flip = false,
  });

  final Animation<double> progress;
  final double width;
  final double height;
  final bool flip;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, _) {
          final t = progress.value;
          if (t <= 0 || t >= 1) return const SizedBox.shrink();
          final start = Offset(flip ? width - 34 : 34, height - 34);
          final end = Offset(width * (flip ? 0.42 : 0.62), height * 0.28);
          final control = Offset(
            (start.dx + end.dx) / 2 + (flip ? -46 : 46),
            (start.dy + end.dy) / 2 - 58,
          );
          final position = _quadratic(
            start,
            control,
            end,
            Curves.easeOut.transform(t),
          );
          final fade = t < 0.12 ? t / 0.12 : (1 - t) / 0.55;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < 5; i++)
                Positioned(
                  left: position.dx - i * 7 - 3,
                  top: position.dy + i * i * 1.6 - 3,
                  child: Opacity(
                    opacity: (fade * (1 - i * 0.16)).clamp(0.0, 1),
                    child: Container(
                      width: 6.0 - i * 0.7,
                      height: 6.0 - i * 0.7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: StreamPalette.firefly,
                        boxShadow: [
                          BoxShadow(
                            color: StreamPalette.firefly.withValues(alpha: 0.9),
                            blurRadius: 10,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static Offset _quadratic(Offset a, Offset b, Offset c, double t) {
    final mt = 1 - t;
    return a * (mt * mt) + b * (2 * mt * t) + c * (t * t);
  }
}

/// Rebuilds [builder] with whether this widget is currently inside the viewport.
///
/// Used to pause Ken-Burns/firefly controllers for off-screen cards.
class InViewport extends StatefulWidget {
  const InViewport({super.key, required this.builder, this.margin = 80});

  final Widget Function(BuildContext context, bool visible) builder;
  final double margin;

  @override
  State<InViewport> createState() => _InViewportState();
}

class _InViewportState extends State<InViewport> {
  ScrollPosition? _position;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = Scrollable.maybeOf(context)?.position;
    if (!identical(next, _position)) {
      _position?.removeListener(_check);
      _position = next;
      _position?.addListener(_check);
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  void _check() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final screen = MediaQuery.maybeOf(context)?.size.height ?? 800;
    final visible =
        top < screen + widget.margin && top + box.size.height > -widget.margin;
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    _position?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _visible);
}

/// Small gold “ink seal” used on paper cards and the reading page.
class InkSeal extends StatelessWidget {
  const InkSeal({super.key, required this.label, this.color = DnkColors.gold});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.045,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.withValues(alpha: 0.75), width: 1.1),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: color.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}
