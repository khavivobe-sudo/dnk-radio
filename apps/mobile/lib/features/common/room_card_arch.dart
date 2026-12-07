// The arched-window geometry + paint kit for the DNK Radio card system.
//
// Extracted from `room_card.dart` (2026-11 refactor). The brand motif is an
// antebellum arched window with warm copper light spilling through it; this file
// owns the *shape and light* primitives only:
//
//   ArchWindow          — the crown/side geometry, with per-size path caching
//   ArchWindowClipper   — clips any child to the silhouette
//   ArchGlowPainter     — the warm light behind the arch
//   ArchFramePainter    — the copper frame strokes
//   ArchLightSweep      — the travelling highlight across the frame
//
// The cards themselves (`ArchedWindowCard`, `RoomListRow`, `PodiumCard`, …) stay
// in `room_card.dart` and import this file, so the public API is unchanged.
//
// Everything here is pure `CustomPainter` code: no packages, no `saveLayer` in a
// hot path, arch `Path`s cached per size so a scrolling list never allocates a
// path per rebuild, and every animated layer sits in its own `RepaintBoundary`.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'motion.dart';

abstract final class ArchWindow {
  const ArchWindow._();

  static const double _minHead = 84;
  static const double _maxHead = 116;

  /// Nominal crown height for a window [width] wide (≈ 96–116 px on phones).
  static double headFor(double width) =>
      (width * 0.30).clamp(_minHead, _maxHead);

  static final Map<(double, double, double, double), Path> _paths = {};
  static final Map<(double, double, double, double), Path> _crowns = {};

  /// The full window silhouette (crown + jambs + soft bottom corners).
  static Path path(Size size, {double? head, double bottom = 16}) {
    final hd = _head(size, head);
    final r = math.min(bottom, size.height * 0.24);
    final key = (size.width, size.height, hd, r);
    final cached = _paths[key];
    if (cached != null) return cached;
    final Path built;
    if (r <= 0) {
      // A square sill (the lobby backdrop window uses this).
      built = Path()
        ..moveTo(0, size.height)
        ..lineTo(0, hd)
        ..arcTo(
          Rect.fromLTWH(0, 0, size.width, hd * 2),
          math.pi,
          math.pi,
          false,
        )
        ..lineTo(size.width, size.height)
        ..close();
    } else {
      built = Path()
        ..moveTo(0, size.height - r)
        ..lineTo(0, hd)
        ..arcTo(
          Rect.fromLTWH(0, 0, size.width, hd * 2),
          math.pi,
          math.pi,
          false,
        )
        ..lineTo(size.width, size.height - r)
        ..arcToPoint(
          Offset(size.width - r, size.height),
          radius: Radius.circular(r),
          clockwise: true,
        )
        ..lineTo(r, size.height)
        ..arcToPoint(
          Offset(0, size.height - r),
          radius: Radius.circular(r),
          clockwise: true,
        )
        ..close();
    }
    _put(_paths, key, built);
    return built;
  }

  /// Just the crown arc, from the left jamb (y = head) over the apex to the
  /// right jamb. Used by the travelling light sweep.
  static Path crown(Size size, {double? head}) {
    final hd = _head(size, head);
    final key = (size.width, size.height, hd, 0.0);
    final cached = _crowns[key];
    if (cached != null) return cached;
    final built = Path()
      ..moveTo(0, hd)
      ..arcTo(Rect.fromLTWH(0, 0, size.width, hd * 2), math.pi, math.pi, false);
    _put(_crowns, key, built);
    return built;
  }

  /// Vertical position of the arch edge at [x]: `0` at the apex, [head] at the
  /// jambs. Used to inset content that must clear the curve.
  static double edgeY(double width, double x, {double? head}) {
    final hd = head ?? headFor(width);
    final rx = width / 2;
    if (rx <= 0 || width <= 0) return 0;
    final dx = ((x - rx) / rx).clamp(-1.0, 1.0);
    return hd * (1 - math.sqrt(math.max(0.0, 1 - dx * dx)));
  }

  static double _head(Size size, double? head) {
    final wanted = head ?? headFor(size.width);
    return math.min(wanted, size.height * 0.46);
  }

  static void _put(
    Map<(double, double, double, double), Path> cache,
    (double, double, double, double) key,
    Path path,
  ) {
    if (cache.length > 24) cache.clear();
    cache[key] = path;
  }
}

/// Clips a child to the signature [ArchWindow] silhouette.
class ArchWindowClipper extends CustomClipper<Path> {
  const ArchWindowClipper({this.head, this.bottom = 16});

  final double? head;
  final double bottom;

  @override
  Path getClip(Size size) => ArchWindow.path(size, head: head, bottom: bottom);

  @override
  bool shouldReclip(covariant ArchWindowClipper old) =>
      old.head != head || old.bottom != bottom;
}

// ============================================================================
// Painters
// ============================================================================

/// The light that lives *inside* the window: a warm crown bloom plus a faint
/// pane sheen. Meant to be painted under a [ClipPath] (or on top of cover art).
class ArchGlowPainter extends CustomPainter {
  const ArchGlowPainter({this.head, this.intensity = 1.0, this.sheen = true});

  final double? head;
  final double intensity;
  final bool sheen;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final hd = math.min(head ?? ArchWindow.headFor(w), h * 0.46);
    final rect = Offset.zero & size;

    // Warm bloom behind the crown — the "light from inside".
    final bloom = Rect.fromCenter(
      center: Offset(w / 2, hd * 0.62),
      width: w * 1.45,
      height: math.max(hd * 2.1, 40),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(alpha: 0.16 * intensity),
            DnkColors.copper.withValues(alpha: 0.06 * intensity),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(bloom),
    );

    // A soft pane sheen along the top-left of the glass.
    if (sheen) {
      canvas.save();
      canvas.translate(w / 2, h / 2);
      canvas.rotate(-0.42);
      canvas.translate(-w / 2, -h / 2);
      final streak = Rect.fromLTWH(-w * 0.15, -h, w * 0.46, h * 3);
      canvas.drawRect(
        streak,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              const Color(0x00FFFFFF),
              Colors.white.withValues(alpha: 0.055 * intensity),
              const Color(0x00FFFFFF),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(streak),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ArchGlowPainter old) =>
      old.head != head || old.intensity != intensity || old.sheen != sheen;
}

/// The gold hairline window frame, painted as an [ArchWindow] path so the crown
/// is exact. Painted *above* the clipped content so it stays crisp.
///
/// One static painter = one frame per card, no per-frame work: the travelling
/// highlight is a separate layer ([ArchLightSweep]).
class ArchFramePainter extends CustomPainter {
  const ArchFramePainter({
    this.head,
    this.bottom = 16,
    this.frameColor = DnkColors.gold,
    this.crownColor = DnkColors.goldGlow,
    this.frameOpacity = 0.45,
    this.crownOpacity = 0.55,
    this.shadow = true,
    this.transom = true,
  });

  final double? head;
  final double bottom;
  final Color frameColor;

  /// Colour of the inner crown highlight — tinted for silver/bronze podiums.
  final Color crownColor;
  final double frameOpacity;
  final double crownOpacity;
  final bool shadow;
  final bool transom;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final hd = math.min(head ?? ArchWindow.headFor(w), h * 0.46);
    final r = math.min(bottom, h * 0.24);
    final path = ArchWindow.path(size, head: head, bottom: bottom);

    // Soft layered inner/outer edge shadow (zero MaskFilter.blur per card)
    if (shadow) {
      final shadowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..color = Colors.black.withValues(alpha: 0.11);
      canvas.drawPath(path, shadowPaint);
      shadowPaint
        ..strokeWidth = 4.5
        ..color = Colors.black.withValues(alpha: 0.22);
      canvas.drawPath(path, shadowPaint);
    }

    // Gold hairline around the whole silhouette.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = frameColor.withValues(alpha: frameOpacity),
    );

    // Brighter inner highlight following the crown (2 px, tapering at spring).
    final innerCrown = Path()
      ..moveTo(2.4, hd)
      ..arcTo(
        Rect.fromLTWH(0, 0, w, hd * 2).deflate(2.4),
        math.pi,
        math.pi,
        false,
      );
    final crownRect = Rect.fromLTWH(0, 0, w, hd * 2);
    canvas.drawPath(
      innerCrown,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            crownColor.withValues(alpha: 0.02),
            crownColor.withValues(alpha: crownOpacity),
            crownColor.withValues(alpha: 0.02),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(crownRect),
    );

    // Faint transom at the spring line + a lit sill — window carpentry.
    if (transom) {
      canvas.drawLine(
        Offset(6, hd),
        Offset(w - 6, hd),
        Paint()
          ..strokeWidth = 1
          ..color = frameColor.withValues(alpha: 0.10),
      );
    }
    canvas.drawLine(
      Offset(r + 2, h - 0.6),
      Offset(w - r - 2, h - 0.6),
      Paint()
        ..strokeWidth = 1
        ..color = frameColor.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant ArchFramePainter old) =>
      old.head != head ||
      old.bottom != bottom ||
      old.frameColor != frameColor ||
      old.crownColor != crownColor ||
      old.frameOpacity != frameOpacity ||
      old.crownOpacity != crownOpacity ||
      old.shadow != shadow ||
      old.transom != transom;
}

/// A thin band of warm light that travels across the arch crown every [period].
///
/// One controller per visible card only (off-screen list children are disposed),
/// and the painter short-circuits outside its ~22 % active window, so idle
/// frames cost one comparison.
class ArchLightSweep extends StatefulWidget {
  const ArchLightSweep({
    super.key,
    this.head,
    this.period = const Duration(milliseconds: 7600),
    this.phase = 0,
    this.intensity = 1.0,
    this.animate = true,
  });

  final double? head;
  final Duration period;

  /// 0..1 offset into the period — desynchronises neighbouring cards.
  final double phase;
  final double intensity;
  final bool animate;

  @override
  State<ArchLightSweep> createState() => _ArchLightSweepState();
}

class _ArchLightSweepState extends State<ArchLightSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ArchLightSweep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _sync();
    }
  }

  void _sync() {
    final reduced = !widget.animate || reduceMotion(context);
    if (reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate || reduceMotion(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SweepPainter(
            progress: _c,
            head: widget.head,
            phase: widget.phase,
            intensity: widget.intensity,
          ),
        ),
      ),
    );
  }
}

class _SweepPainter extends CustomPainter {
  _SweepPainter({
    required this.progress,
    required this.head,
    required this.phase,
    required this.intensity,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final double? head;
  final double phase;
  final double intensity;

  static const double _window = 0.22;

  @override
  void paint(Canvas canvas, Size size) {
    final t = (progress.value + phase) % 1.0;
    if (t > _window) return;
    final local = Curves.easeInOutCubic.transform(
      (t / _window).clamp(0.0, 1.0),
    );
    final w = size.width;
    final h = size.height;
    final hd = math.min(head ?? ArchWindow.headFor(w), h * 0.46);

    // Highlight travelling along the crown.
    final sweepCentre = w * local;
    final band = Rect.fromCenter(
      center: Offset(sweepCentre, hd * 0.35),
      width: math.max(w * 0.42, 70),
      height: 10,
    );
    final crown = ArchWindow.crown(size, head: head);
    final shader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        DnkColors.goldGlow.withValues(alpha: 0),
        DnkColors.goldGlow.withValues(alpha: 0.72 * intensity),
        DnkColors.goldGlow.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.5, 1.0],
    ).createShader(band);
    canvas.drawPath(
      crown,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );

    // The little lamp flare that walks the arch.
    final theta = math.pi + local * math.pi;
    final flare = Offset(
      w / 2 + (w / 2) * math.cos(theta),
      hd + hd * math.sin(theta),
    );
    final flareRect = Rect.fromCircle(
      center: flare,
      radius: math.max(hd * 0.30, 14),
    );
    canvas.drawCircle(
      flare,
      math.max(hd * 0.30, 14),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(alpha: 0.30 * intensity),
            const Color(0x00FFE7B0),
          ],
        ).createShader(flareRect),
    );
  }

  @override
  bool shouldRepaint(covariant _SweepPainter old) =>
      old.head != head || old.phase != phase || old.intensity != intensity;
}
