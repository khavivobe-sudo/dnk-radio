import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// The **3D portal entry** scene: an antique arched window whose two leaves swing
/// open to reveal warm light pouring out of the DNK Radio house.
///
/// Extracted from the splash page so it can be driven deterministically by an
/// external animation (and captured as golden images for visual QA).
///
/// * [open]  0 → closed, 1 → fully open.
/// * [bloom] 0 → dim interior, 1 → the light floods out.
class PortalScene extends StatelessWidget {
  const PortalScene({
    super.key,
    required this.width,
    required this.height,
    required this.open,
    required this.bloom,
    this.showThreshold = true,
  });

  final double width;
  final double height;

  /// 0..1 leaf opening progress.
  final double open;

  /// 0..1 interior light intensity.
  final double bloom;

  final bool showThreshold;

  @override
  Widget build(BuildContext context) {
    final half = width / 2;
    final archRadius = Radius.circular(half);
    final o = open.clamp(0.0, 1.0);

    // Leaves swing away from the viewer: in projection each leaf compresses
    // toward its outer hinge, so the centre opens first — the classic reveal of
    // a pair of French doors. A perspective tilt adds depth without the
    // projection blow-ups of a full 3D rotation.
    final leafScale = (1.0 - o * 0.93).clamp(0.04, 1.0);
    final tilt = o * 0.10;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ---------------- warm interior
          Positioned.fill(
            child: _Interior(width: width, height: height, reveal: o, bloom: bloom),
          ),

          // ---------------- left leaf (hinged on the outer frame)
          Positioned(
            left: 0,
            top: 0,
            width: half,
            height: height,
            child: Transform(
              alignment: Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0009)
                ..rotateY(-tilt)
                ..scaleByDouble(leafScale, 1.0, 1.0, 1.0),
              child: _DoorLeaf(
                isLeft: true,
                archRadius: archRadius,
                shade: o,
              ),
            ),
          ),

          // ---------------- right leaf
          Positioned(
            right: 0,
            top: 0,
            width: half,
            height: height,
            child: Transform(
              alignment: Alignment.centerRight,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0009)
                ..rotateY(tilt)
                ..scaleByDouble(leafScale, 1.0, 1.0, 1.0),
              child: _DoorLeaf(
                isLeft: false,
                archRadius: archRadius,
                shade: o,
              ),
            ),
          ),

          // ---------------- threshold glow spilling onto the floor
          if (showThreshold)
            Positioned(
              left: -width * 0.08,
              right: -width * 0.08,
              bottom: -2,
              child: IgnorePointer(
                child: Opacity(
                  opacity: (0.25 + 0.75 * o).clamp(0.0, 1.0),
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          DnkColors.goldGlow.withValues(alpha: 0.35 + 0.55 * bloom),
                          Colors.transparent,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: DnkColors.gold.withValues(alpha: 0.20 + 0.45 * bloom),
                          blurRadius: 20 + 18 * bloom,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One leaf of the arched double door with engraved panelling + gold inlay.
class _DoorLeaf extends StatelessWidget {
  const _DoorLeaf({required this.isLeft, required this.archRadius, required this.shade});

  final bool isLeft;
  final Radius archRadius;

  /// 0 = facing the viewer, 1 = fully turned away (falls into shadow).
  final double shade;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.only(
      topLeft: isLeft ? archRadius : Radius.zero,
      topRight: isLeft ? Radius.zero : archRadius,
      bottomLeft: Radius.circular(isLeft ? 8 : 0),
      bottomRight: Radius.circular(isLeft ? 0 : 8),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2136), Color(0xFF1A1423), Color(0xFF120D18)],
        ),
        border: Border.all(color: DnkColors.goldDeep.withValues(alpha: 0.9), width: 1.6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _DoorPanelPainter(isLeft: isLeft)),
            // depth cue: the leaf darkens as it turns away from the light
            IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.30 * shade.clamp(0.0, 1.0)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoorPanelPainter extends CustomPainter {
  _DoorPanelPainter({required this.isLeft});

  final bool isLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // ---- recessed panel following the arch
    final panel = Path()
      ..moveTo(w * 0.16, h * 0.94)
      ..lineTo(w * 0.16, h * 0.42)
      ..arcToPoint(
        Offset(w * 0.84, h * 0.42),
        radius: Radius.circular(w * 0.34),
        clockwise: true,
      )
      ..lineTo(w * 0.84, h * 0.94)
      ..close();
    canvas.drawPath(
      panel,
      Paint()..color = const Color(0xFF0D0912).withValues(alpha: 0.5),
    );
    canvas.drawPath(
      panel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = DnkColors.gold.withValues(alpha: 0.30),
    );

    // ---- gold inlay strip with diamond studs (near the meeting edge)
    final inlayX = isLeft ? w * 0.86 : w * 0.14;
    canvas.drawLine(
      Offset(inlayX, h * 0.30),
      Offset(inlayX, h * 0.92),
      Paint()
        ..strokeWidth = 1.5
        ..color = DnkColors.gold.withValues(alpha: 0.5),
    );
    for (var i = 0; i < 3; i++) {
      final y = h * (0.38 + i * 0.19);
      final d = Path()
        ..moveTo(inlayX, y - 3.2)
        ..lineTo(inlayX + 3.2, y)
        ..lineTo(inlayX, y + 3.2)
        ..lineTo(inlayX - 3.2, y)
        ..close();
      canvas.drawPath(d, Paint()..color = DnkColors.goldBright.withValues(alpha: 0.66));
    }

    // ---- hinge plates on the outer edge
    final hingeX = isLeft ? w * 0.05 : w * 0.95;
    for (var i = 0; i < 2; i++) {
      final y = h * (0.36 + i * 0.28);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(hingeX, y), width: w * 0.07, height: h * 0.05),
          const Radius.circular(2),
        ),
        Paint()..color = DnkColors.goldDeep.withValues(alpha: 0.7),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DoorPanelPainter old) => old.isLeft != isLeft;
}

/// Warm, lamp-lit interior glimpsed beyond the threshold.
class _Interior extends StatelessWidget {
  const _Interior({
    required this.width,
    required this.height,
    required this.reveal,
    required this.bloom,
  });

  final double width;
  final double height;
  final double reveal;
  final double bloom;

  @override
  Widget build(BuildContext context) {
    final arch = BorderRadius.only(
      topLeft: Radius.circular(width / 2),
      topRight: Radius.circular(width / 2),
      bottomLeft: const Radius.circular(8),
      bottomRight: const Radius.circular(8),
    );
    return ClipRRect(
      borderRadius: arch,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // deep warm depth gradient (dark at the top, warm light below)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF2A1A12),
                  Color(0xFF5C3A1E),
                  Color(0xFFB37A3B),
                  Color(0xFFF0C88C),
                ],
                stops: [0.0, 0.32, 0.72, 1.0],
              ),
            ),
          ),
          // the lamp glow
          Positioned(
            top: height * 0.34,
            left: width * 0.14,
            right: width * 0.14,
            child: Container(
              height: width * 0.52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFFFFF7E2).withValues(alpha: 0.95),
                    const Color(0xFFFFDFA4).withValues(alpha: 0.34),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          // suggested interior: columns + a distant arch
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: height * 0.46,
            child: CustomPaint(painter: _InteriorSilhouettePainter(reveal: reveal)),
          ),
          // edge vignette so the opening reads as a deep doorway, not a flat fill
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, 0.25),
                radius: 0.95,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.42 * (1 - reveal * 0.4)),
                ],
                stops: const [0.45, 1.0],
              ),
            ),
          ),
          // brightness follows the light bloom
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFFFFF3D4).withValues(alpha: 0.04 + 0.26 * bloom),
            ),
          ),
        ],
      ),
    );
  }
}

class _InteriorSilhouettePainter extends CustomPainter {
  _InteriorSilhouettePainter({required this.reveal});

  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final shade = 0.26 + 0.20 * (1 - reveal);
    final paint = Paint()..color = const Color(0xFF1A0F08).withValues(alpha: shade.clamp(0.0, 0.6));

    // two softly lit columns
    final colW = w * 0.12;
    canvas.drawRect(Rect.fromLTWH(w * 0.11, h * 0.06, colW, h), paint);
    canvas.drawRect(Rect.fromLTWH(w * 0.77, h * 0.06, colW, h), paint);

    // a distant arched doorway
    final archRect = Rect.fromLTWH(w * 0.36, h * 0.34, w * 0.28, h * 0.66);
    final archPath = Path()
      ..moveTo(archRect.left, archRect.bottom)
      ..lineTo(archRect.left, archRect.top + archRect.width / 2)
      ..arcToPoint(
        Offset(archRect.right, archRect.top + archRect.width / 2),
        radius: Radius.circular(archRect.width / 2),
        clockwise: true,
      )
      ..lineTo(archRect.right, archRect.bottom)
      ..close();
    canvas.drawPath(
      archPath,
      Paint()..color = const Color(0xFF120A05).withValues(alpha: 0.18),
    );

    // floor line
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.94, w, h * 0.06),
      Paint()..color = const Color(0xFF120A05).withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant _InteriorSilhouettePainter old) => old.reveal != reveal;
}

/// Convenience: a full-screen portal scene scaled to the viewport.
class FullBleedPortal extends StatelessWidget {
  const FullBleedPortal({
    super.key,
    required this.open,
    required this.bloom,
    this.maxWidth = 330,
    this.aspect = 1.38,
  });

  final double open;
  final double bloom;
  final double maxWidth;
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(size.width * 0.66, maxWidth);
    return Center(
      child: PortalScene(
        width: w,
        height: w * aspect,
        open: open,
        bloom: bloom,
      ),
    );
  }
}
