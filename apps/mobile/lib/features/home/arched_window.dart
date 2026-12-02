import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../common/motion.dart';
import '../common/room_card.dart';

/// The ambient arched window that lives behind the Home lobby.
///
/// One giant antique window — straight jambs, semicircular crown, warm light
/// spilling out of the glass — painted as a single static [ui.Picture] (recorded
/// once per viewport size) with a separate, cheap layer of drifting dust motes
/// on top. The whole composition parallaxes very slightly against the scroll
/// view ([scroll], factor 0.06) so the lobby feels like it is moving through a
/// lit room rather than over a flat colour.
///
/// * Non-interactive ([IgnorePointer] at the call site or just place it behind).
/// * ~40 motes, one `AnimationController`, one `RepaintBoundary`.
/// * Respects the OS "reduce motion" flag (motes freeze, parallax is disabled).
/// * Works on a 360 dp phone and on a wide desktop window: the window stays
///   centred and the crown halo bleeds to the edges.
class ArchedWindowBackdrop extends StatefulWidget {
  const ArchedWindowBackdrop({
    super.key,
    this.scroll,
    this.intensity = 1.0,
    this.animate = true,
  });

  /// Scroll position used for the slow parallax drift.
  final ScrollController? scroll;

  /// 0..1.4 — how strongly the warm interior light reads.
  final double intensity;

  final bool animate;

  @override
  State<ArchedWindowBackdrop> createState() => _ArchedWindowBackdropState();
}

class _ArchedWindowBackdropState extends State<ArchedWindowBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dust = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 52),
  );

  final ValueNotifier<double> _parallax = ValueNotifier<double>(0);
  final Map<Size, ui.Picture> _pictures = <Size, ui.Picture>{};
  final Map<Size, List<_Mote>> _motesBySize = <Size, List<_Mote>>{};
  double _paintedIntensity = -1;

  @override
  void initState() {
    super.initState();
    widget.scroll?.addListener(_onScroll);
    if (widget.animate) _dust.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ArchedWindowBackdrop old) {
    super.didUpdateWidget(old);
    if (old.scroll != widget.scroll) {
      old.scroll?.removeListener(_onScroll);
      widget.scroll?.addListener(_onScroll);
    }
    _sync();
  }

  void _sync() {
    final reduced = !widget.animate || reduceMotion(context);
    if (reduced) {
      if (_dust.isAnimating) _dust.stop();
      if (_parallax.value != 0) {
        // Never notify mid-build: the parallax builder may be about to rebuild.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _parallax.value = 0;
        });
      }
    } else if (!_dust.isAnimating) {
      _dust.repeat();
    }
  }

  void _onScroll() {
    final scroll = widget.scroll;
    if (scroll == null || !scroll.hasClients) return;
    _parallax.value = (scroll.offset * 0.06).clamp(-6.0, 22.0);
  }

  @override
  void dispose() {
    widget.scroll?.removeListener(_onScroll);
    _dust.dispose();
    _parallax.dispose();
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    super.dispose();
  }

  ui.Picture _pictureFor(Size size) {
    if (_paintedIntensity != widget.intensity) {
      for (final picture in _pictures.values) {
        picture.dispose();
      }
      _pictures.clear();
      _motesBySize.clear();
      _paintedIntensity = widget.intensity;
    }
    final existing = _pictures[size];
    if (existing != null) return existing;
    final picture = _recordScene(size, widget.intensity);
    _pictures[size] = picture;
    _motesBySize[size] = _buildMotes(size);
    return picture;
  }

  @override
  Widget build(BuildContext context) {
    final animate = widget.animate && !reduceMotion(context);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (size.isEmpty) return const SizedBox.shrink();
          final picture = _pictureFor(size);
          final motes = _motesBySize[size] ?? const <_Mote>[];

          final scene = Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: CustomPaint(painter: _PicturePainter(picture)),
              ),
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _MotesPainter(
                      motes: motes,
                      progress: animate ? _dust : null,
                    ),
                  ),
                ),
              ),
            ],
          );

          if (!animate) return scene;
          return AnimatedBuilder(
            animation: _parallax,
            child: scene,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, _parallax.value),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class _PicturePainter extends CustomPainter {
  const _PicturePainter(this.picture);

  final ui.Picture picture;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPicture(picture);

  @override
  bool shouldRepaint(covariant _PicturePainter old) =>
      !identical(old.picture, picture);
}

/// One floating dust mote. The palette is antique gold so the specks read as
/// lit dust, not noise.
class _Mote {
  const _Mote({
    required this.x,
    required this.y,
    required this.radius,
    required this.alpha,
    required this.speedX,
    required this.speedY,
    required this.ampX,
    required this.ampY,
    required this.phaseX,
    required this.phaseY,
    required this.twinkle,
  });

  final double x;
  final double y;
  final double radius;
  final double alpha;
  final int speedX;
  final int speedY;
  final double ampX;
  final double ampY;
  final double phaseX;
  final double phaseY;
  final int twinkle;
}

const int _moteCount = 40;

List<_Mote> _buildMotes(Size size) {
  final rnd = math.Random(0x5EED);
  return List<_Mote>.generate(_moteCount, (i) {
    // Concentrate the motes in the window third of the screen.
    final inWindow = i % 4 != 0;
    final x = inWindow
        ? size.width * (0.14 + rnd.nextDouble() * 0.72)
        : size.width * rnd.nextDouble();
    final y = inWindow
        ? size.height * (0.06 + rnd.nextDouble() * 0.74)
        : size.height * rnd.nextDouble();
    return _Mote(
      x: x,
      y: y,
      radius: 0.55 + rnd.nextDouble() * 1.35,
      alpha: 0.12 + rnd.nextDouble() * 0.3,
      speedX: 1 + rnd.nextInt(2),
      speedY: 1 + rnd.nextInt(2),
      ampX: 3 + rnd.nextDouble() * 12,
      ampY: 4 + rnd.nextDouble() * 14,
      phaseX: rnd.nextDouble() * math.pi * 2,
      phaseY: rnd.nextDouble() * math.pi * 2,
      twinkle: 1 + rnd.nextInt(3),
    );
  });
}

class _MotesPainter extends CustomPainter {
  _MotesPainter({required this.motes, required this.progress})
    : super(repaint: progress);

  final List<_Mote> motes;
  final Animation<double>? progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (motes.isEmpty) return;
    final time = (progress?.value ?? 0.0) * math.pi * 2;
    final paint = Paint()..blendMode = BlendMode.plus;
    for (final mote in motes) {
      final x = mote.x + math.sin(time * mote.speedX + mote.phaseX) * mote.ampX;
      final y = mote.y + math.cos(time * mote.speedY + mote.phaseY) * mote.ampY;
      final twinkle = 0.6 + 0.4 * math.sin(time * mote.twinkle + mote.phaseX);
      final alpha = (mote.alpha * twinkle).clamp(0.0, 1.0);
      paint.color = DnkColors.goldGlow.withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), mote.radius, paint);
      if (mote.radius > 1.4) {
        paint.color = DnkColors.goldGlow.withValues(alpha: alpha * 0.22);
        canvas.drawCircle(Offset(x, y), mote.radius * 3.2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MotesPainter old) =>
      old.motes != motes || old.progress != progress;
}

// ============================================================================
// Static scene
// ============================================================================

/// Records the whole static room — wall, giant window, glass, mullions, frame,
/// floor light and vignette — into one picture. Called once per viewport size.
ui.Picture _recordScene(Size size, double intensity) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final w = size.width;
  final h = size.height;
  // Overscan so the 0.06 parallax never reveals an empty edge.
  final rect = Rect.fromLTWH(-32, -32, w + 64, h + 64);
  final i = intensity.clamp(0.0, 1.6);

  // ---- 1. the dark plum room
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF08060A),
          Color(0xFF120D19),
          Color(0xFF1A1322),
          Color(0xFF0B0811),
        ],
        stops: [0.0, 0.30, 0.64, 1.0],
      ).createShader(rect),
  );

  // ---- 2. window geometry (the reference silhouette: semicircular crown)
  final windowWidth = math.min(w * 0.92, 620.0);
  final windowHeight = h * 0.955;
  final left = (w - windowWidth) / 2;
  final top = h * 0.045;
  final radius = windowWidth / 2;
  final bottom = top + windowHeight;
  final windowRect = Rect.fromLTWH(left, top, windowWidth, windowHeight);
  final arch = Path()
    ..addPath(
      ArchWindow.path(windowRect.size, head: radius, bottom: 0),
      windowRect.topLeft,
    );

  // ---- 3. crown halo — warm light bleeding out into the room / off-screen
  final halo = Rect.fromCenter(
    center: Offset(w / 2, top + radius * 1.05),
    width: math.max(w, h) * 1.45,
    height: math.max(w, h) * 1.30,
  );
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        colors: [
          DnkColors.copper.withValues(alpha: 0.22 * i),
          DnkColors.goldDeep.withValues(alpha: 0.06 * i),
          const Color(0x00000000),
        ],
        stops: const [0.0, 0.42, 1.0],
      ).createShader(halo),
  );

  // ---- 4. the glass
  canvas.save();
  canvas.clipPath(arch);

  // deep warm glass: brightest at the crown, falling away towards the sill
  canvas.drawRect(
    windowRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF2E2018), Color(0xFF1B1219), Color(0xFF100B14)],
        stops: [0.0, 0.46, 1.0],
      ).createShader(windowRect),
  );

  // crown bloom behind the light
  final bloom = Rect.fromCenter(
    center: Offset(w / 2, top + radius * 0.58),
    width: windowWidth * 1.30,
    height: windowWidth * 1.15,
  );
  canvas.drawRect(
    rect,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFEBC8).withValues(alpha: 0.20 * i),
          DnkColors.copper.withValues(alpha: 0.07 * i),
          const Color(0x00000000),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(bloom),
  );

  // faint window carpentry: one centre mullion + two transoms
  final mullion = Paint()
    ..color = const Color(0xFF6F5641).withValues(alpha: 0.07 * i)
    ..strokeWidth = math.max(1.2, windowWidth * 0.005);
  canvas.drawLine(
    Offset(w / 2, top + radius * 0.12),
    Offset(w / 2, bottom),
    mullion,
  );
  final transom = Paint()
    ..color = const Color(0xFF6F5641).withValues(alpha: 0.05 * i)
    ..strokeWidth = math.max(0.9, windowWidth * 0.0035);
  canvas.drawLine(
    Offset(left + 3, top + radius),
    Offset(left + windowWidth - 3, top + radius),
    transom,
  );
  canvas.drawLine(
    Offset(left + 3, top + radius + windowHeight * 0.24),
    Offset(left + windowWidth - 3, top + radius + windowHeight * 0.24),
    transom,
  );

  // faint warm light pooled on the glass, low
  canvas.drawRect(
    rect,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader =
          RadialGradient(
            colors: [
              DnkColors.gold.withValues(alpha: 0.06 * i),
              const Color(0x00000000),
            ],
          ).createShader(
            Rect.fromCenter(
              center: Offset(w / 2, bottom),
              width: windowWidth,
              height: h * 0.26,
            ),
          ),
  );
  canvas.restore();

  // ---- 5. the frame
  canvas.drawPath(
    arch,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..color = const Color(0xFF4C3D34).withValues(alpha: 0.40),
  );
  canvas.drawPath(
    arch,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = DnkColors.gold.withValues(alpha: 0.10 * i),
  );
  final crown = Path()
    ..moveTo(left, top + radius)
    ..arcToPoint(
      Offset(left + windowWidth, top + radius),
      radius: Radius.circular(radius),
      clockwise: true,
    );
  canvas.drawPath(
    crown,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..shader = LinearGradient(
        colors: [
          const Color(0x00FFE7B0),
          DnkColors.goldGlow.withValues(alpha: 0.26 * i),
          const Color(0x00FFE7B0),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect),
  );

  // ---- 6. light on the floor, spilling out of the sill
  final floor = Rect.fromCenter(
    center: Offset(w / 2, bottom),
    width: windowWidth * 1.45,
    height: math.max(h * 0.20, 52),
  );
  canvas.drawRect(
    rect,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          DnkColors.gold.withValues(alpha: 0.10 * i),
          const Color(0x00000000),
        ],
        stops: const [0.0, 1.0],
      ).createShader(floor),
  );
  canvas.drawLine(
    Offset(left - 22, bottom),
    Offset(left + windowWidth + 22, bottom),
    Paint()
      ..strokeWidth = 1.1
      ..color = const Color(0xFF765D46).withValues(alpha: 0.20),
  );

  // ---- 7. vignette, so the centre always wins
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.05),
        radius: 1.02,
        colors: [Color(0x00000000), Color(0x73000000)],
        stops: [0.42, 1.0],
      ).createShader(rect),
  );

  return recorder.endRecording();
}
