import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/day_phase.dart';

/// The house's signature page transition: the new screen opens like a lit
/// arched window — a gilded arch curtain that grows from the floor, the page
/// drifting up into place, while the outgoing page recedes and fades.
///
/// * 300 ms forward / 220 ms back, transform + clip only (no blur, no saveLayer);
/// * skips the clip entirely once the transition is done (zero cost at rest);
/// * collapses to an instant swap when the OS asks to reduce motion.
class ArchCurtainPageTransitionsBuilder extends PageTransitionsBuilder {
  const ArchCurtainPageTransitionsBuilder();

  /// HarmonyOS-style silky spring deceleration: instant response on frame 1,
  /// long velvety glide to rest with zero abrupt snap.
  static const Curve harmonyCurve = Cubic(0.20, 0.90, 0.15, 1.0);
  static const Curve harmonyReverseCurve = Cubic(0.32, 0.72, 0.0, 1.0);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 440);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return buildArchCurtainTransition(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

/// Shared implementation, also used by named `PageRouteBuilder` routes so every
/// screen in the app enters through the same arch.
Widget buildArchCurtainTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  if (reduced) return child;
  return _ArchCurtainTransition(
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    palette: DayPhaseScope.paletteOf(context),
    child: child,
  );
}

class _ArchCurtainTransition extends StatefulWidget {
  const _ArchCurtainTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.palette,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final DayPalette palette;
  final Widget child;

  @override
  State<_ArchCurtainTransition> createState() => _ArchCurtainTransitionState();
}

class _ArchCurtainTransitionState extends State<_ArchCurtainTransition> {
  late final Animation<double> _enter = CurvedAnimation(
    parent: widget.animation,
    curve: ArchCurtainPageTransitionsBuilder.harmonyCurve,
    reverseCurve: ArchCurtainPageTransitionsBuilder.harmonyReverseCurve,
  );
  late final Animation<double> _exit = CurvedAnimation(
    parent: widget.secondaryAnimation,
    curve: ArchCurtainPageTransitionsBuilder.harmonyCurve,
    reverseCurve: ArchCurtainPageTransitionsBuilder.harmonyReverseCurve,
  );

  @override
  void dispose() {
    (_enter as CurvedAnimation).dispose();
    (_exit as CurvedAnimation).dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _exit]),
      builder: (context, child) {
        final p = _enter.value;
        final covered = _exit.value;

        // This page is being covered by another screen: recede with silky depth.
        if (covered > 0.001) {
          return Opacity(
            opacity: (1.0 - 0.45 * covered).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, -10.0 * covered),
              child: Transform.scale(
                scale: 1.0 - 0.052 * covered,
                child: child,
              ),
            ),
          );
        }

        // Fully revealed: no clip, no extra layers.
        if (p >= 0.999) return child!;

        final size = MediaQuery.sizeOf(context);
        final rrect = _archCurtainRRect(size, p);
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _ArchCurtainClipper(rrect),
              child: Opacity(
                opacity: (0.12 + 0.88 * p).clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1.0 - p) * 32),
                  child: Transform.scale(
                    scale: 0.945 + 0.055 * p,
                    child: child,
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: CustomPaint(
                painter: _ArchCurtainRimPainter(
                  rrect: rrect,
                  palette: widget.palette,
                  strength: (1.0 - p) * 0.85,
                ),
              ),
            ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

/// The expanding arch window (screen-space rounded rect).
RRect _archCurtainRRect(Size size, double progress) {
  final p = progress.clamp(0.0, 1.0);
  final w = size.width * (0.62 + 0.38 * p);
  final h = size.height * (0.52 + 0.48 * p);
  final topRadius = Radius.circular((1.0 - p) * 150);
  final bottomRadius = Radius.circular((1.0 - p) * 26);
  return RRect.fromRectAndCorners(
    Rect.fromLTWH((size.width - w) / 2, size.height - h, w, h),
    topLeft: topRadius,
    topRight: topRadius,
    bottomLeft: bottomRadius,
    bottomRight: bottomRadius,
  );
}

class _ArchCurtainClipper extends CustomClipper<Path> {
  const _ArchCurtainClipper(this.rrect);

  final RRect rrect;

  @override
  Path getClip(Size size) => Path()..addRRect(rrect);

  @override
  bool shouldReclip(covariant _ArchCurtainClipper oldClipper) =>
      oldClipper.rrect != rrect;
}

/// Gilded hairline tracing the curtain edge while it opens.
class _ArchCurtainRimPainter extends CustomPainter {
  const _ArchCurtainRimPainter({
    required this.rrect,
    required this.palette,
    required this.strength,
  });

  final RRect rrect;
  final DayPalette palette;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;
    final a = strength.clamp(0.0, 1.0);
    // warm halo
    canvas.drawRRect(
      rrect.deflate(1.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = palette.accent.withValues(alpha: 0.10 * a)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    // crisp gold hairline
    canvas.drawRRect(
      rrect.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Color.lerp(DnkColors.goldBright, palette.accent, 0.4)!
            .withValues(alpha: 0.55 * a),
    );
  }

  @override
  bool shouldRepaint(covariant _ArchCurtainRimPainter old) =>
      old.rrect != rrect ||
      old.strength != strength ||
      old.palette != palette;
}
