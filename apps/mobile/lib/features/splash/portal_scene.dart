import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// The **3D Palace Portal Entry** scene: an intricately carved Vietnamese-inspired
/// golden arched gateway flanked by glowing crystal lanterns, whose ornate
/// double doors swing smoothly open to spill volumetric warm-gold & cyan
/// god-rays out from the DNK Radio sanctuary.
///
/// Extracted from the splash page so it can be driven deterministically by an
/// external animation (and captured as golden images for visual QA).
///
/// * [open]  0 → closed, 1 → fully open.
/// * [bloom] 0 → dim interior, 1 → the light floods out.
/// * [phase] optional ambient clock `[0..1]` for lantern sway & shimmer sweep.
class PortalScene extends StatelessWidget {
  const PortalScene({
    super.key,
    required this.width,
    required this.height,
    required this.open,
    required this.bloom,
    this.showThreshold = true,
    this.phase = 0.0,
  });

  final double width;
  final double height;

  /// 0..1 leaf opening progress.
  final double open;

  /// 0..1 interior light intensity.
  final double bloom;

  final bool showThreshold;

  /// 0..1 optional continuous phase for lantern sway & metallic sheen.
  final double phase;

  @override
  Widget build(BuildContext context) {
    final half = width / 2;
    final archRadius = Radius.circular(half);
    final o = open.clamp(0.0, 1.0);
    final b = bloom.clamp(0.0, 1.0);

    // Leaves swing away from the viewer: in projection each leaf compresses
    // toward its outer hinge, so the centre opens first — the classic reveal of
    // a pair of palace doors. A perspective tilt adds depth without projection
    // blow-ups.
    final leafScale = (1.0 - o * 0.93).clamp(0.04, 1.0);
    final tilt = o * 0.14;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ---------------- carved Vietnamese-inspired outer gateway halo & eaves
          Positioned(
            left: -width * 0.16,
            right: -width * 0.16,
            top: -height * 0.10,
            bottom: -height * 0.05,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PalaceGatewayFramePainter(
                  portalWidth: width,
                  portalHeight: height,
                  open: o,
                  bloom: b,
                  phase: phase,
                ),
              ),
            ),
          ),

          // ---------------- warm-gold & cyan interior sanctuary
          Positioned.fill(
            child: _Interior(
              width: width,
              height: height,
              reveal: o,
              bloom: b,
              phase: phase,
            ),
          ),

          // ---------------- left ornate door leaf (hinged on the outer frame)
          Positioned(
            left: 0,
            top: 0,
            width: half,
            height: height,
            child: Transform(
              alignment: Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0010)
                ..rotateY(-tilt)
                ..scaleByDouble(leafScale, 1.0, 1.0, 1.0),
              child: _DoorLeaf(
                isLeft: true,
                archRadius: archRadius,
                shade: o,
                bloom: b,
              ),
            ),
          ),

          // ---------------- right ornate door leaf
          Positioned(
            right: 0,
            top: 0,
            width: half,
            height: height,
            child: Transform(
              alignment: Alignment.centerRight,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0010)
                ..rotateY(tilt)
                ..scaleByDouble(leafScale, 1.0, 1.0, 1.0),
              child: _DoorLeaf(
                isLeft: false,
                archRadius: archRadius,
                shade: o,
                bloom: b,
              ),
            ),
          ),

          // ---------------- volumetric outward god-rays spilling through opening
          if (o > 0.02 || b > 0.02)
            Positioned(
              left: -width * 0.35,
              right: -width * 0.35,
              top: -height * 0.12,
              bottom: -height * 0.24,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _VolumetricSpillPainter(
                    open: o,
                    bloom: b,
                    phase: phase,
                  ),
                ),
              ),
            ),

          // ---------------- glowing crystal lanterns on left & right eaves
          Positioned(
            left: -width * 0.11,
            right: -width * 0.11,
            top: height * 0.22,
            height: height * 0.42,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _CrystalLanternsPainter(
                  bloom: b,
                  phase: phase,
                ),
              ),
            ),
          ),

          // ---------------- threshold glow spilling onto the palace floor
          if (showThreshold)
            Positioned(
              left: -width * 0.14,
              right: -width * 0.14,
              bottom: -4,
              child: IgnorePointer(
                child: Opacity(
                  opacity: (0.28 + 0.72 * o).clamp(0.0, 1.0),
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          const Color(0xFF7BE8FF).withValues(alpha: 0.22 + 0.32 * b),
                          DnkColors.goldGlow.withValues(alpha: 0.45 + 0.50 * b),
                          const Color(0xFF7BE8FF).withValues(alpha: 0.22 + 0.32 * b),
                          Colors.transparent,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: DnkColors.gold.withValues(alpha: 0.26 + 0.48 * b),
                          blurRadius: 22 + 20 * b,
                        ),
                        BoxShadow(
                          color: const Color(0xFF63E6FF).withValues(alpha: 0.14 * b),
                          blurRadius: 28,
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

/// Intricately carved Vietnamese-inspired golden arched gateway frame with
/// stepped eaves, lotus-crest apex, brocade corner filigree, and carved bases.
class _PalaceGatewayFramePainter extends CustomPainter {
  const _PalaceGatewayFramePainter({
    required this.portalWidth,
    required this.portalHeight,
    required this.open,
    required this.bloom,
    required this.phase,
  });

  final double portalWidth;
  final double portalHeight;
  final double open;
  final double bloom;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final dx = (size.width - portalWidth) / 2;
    final dy = (size.height - portalHeight) * (0.10 / 0.15);
    final portalRect = Rect.fromLTWH(dx, dy, portalWidth, portalHeight);
    final r = portalWidth / 2;
    final cx = portalRect.center.dx;

    // 1. Ambient aura behind the gateway
    canvas.drawCircle(
      Offset(cx, portalRect.top + r * 0.9),
      portalWidth * 0.85,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(cx, portalRect.top + r * 0.9),
          portalWidth * 0.85,
          [
            DnkColors.goldGlow.withValues(alpha: 0.10 + 0.18 * bloom),
            const Color(0xFF56D8F2).withValues(alpha: 0.05 + 0.08 * bloom),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    // 2. Stepped outer palace pillars flanking the doorway
    final pillarW = portalWidth * 0.058;
    for (final isLeft in [true, false]) {
      final px = isLeft ? portalRect.left - pillarW - 3 : portalRect.right + 3;
      final pillarRect = Rect.fromLTWH(
        px,
        portalRect.top + r * 0.72,
        pillarW,
        portalHeight - r * 0.72 + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(pillarRect, const Radius.circular(3)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color(0xFF422C18),
              Color(0xFF9C7032),
              Color(0xFFEBD096),
              Color(0xFF7A5222),
            ],
          ).createShader(pillarRect),
      );
      // Carved lotus pedestal base
      final baseRect = Rect.fromLTWH(
        px - 3,
        portalRect.bottom - 8,
        pillarW + 6,
        12,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(baseRect, const Radius.circular(3)),
        Paint()
          ..shader = DnkColors.goldGradient.createShader(baseRect),
      );
      // Curved Vietnamese roof eaves bracket holding the lantern
      final bracketStartX = isLeft ? px + pillarW * 0.2 : px + pillarW * 0.8;
      final bracketTipX =
          isLeft ? portalRect.left - portalWidth * 0.10 : portalRect.right + portalWidth * 0.10;
      final bracketY = portalRect.top + portalHeight * 0.22;
      final eave = Path()
        ..moveTo(bracketStartX, bracketY + 12)
        ..quadraticBezierTo(
          (bracketStartX + bracketTipX) * 0.5,
          bracketY + 4,
          bracketTipX,
          bracketY - 4,
        );
      canvas.drawPath(
        eave,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = DnkColors.goldBright.withValues(alpha: 0.85),
      );
    }

    // 3. Double carved golden architrave around the semicircular crown
    Path archOf(double expand) {
      final rr = r + expand;
      final left = cx - rr;
      final right = cx + rr;
      final springY = portalRect.top + r;
      return Path()
        ..moveTo(left, portalRect.bottom + 2)
        ..lineTo(left, springY)
        ..arcToPoint(
          Offset(right, springY),
          radius: Radius.circular(rr),
          clockwise: true,
        )
        ..lineTo(right, portalRect.bottom + 2);
    }

    final outerArch = archOf(7);
    final midArch = archOf(3);
    final shimmerShift = -0.7 + ((phase * 1.4) % 1.4);

    canvas.drawPath(
      outerArch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..shader = LinearGradient(
          begin: Alignment(shimmerShift - 0.6, -1),
          end: Alignment(shimmerShift + 0.6, 1),
          colors: const [
            Color(0xFF9A6B2C),
            Color(0xFFFFF6D6),
            Color(0xFFD4A24C),
            Color(0xFF8C5D24),
          ],
        ).createShader(portalRect.inflate(12)),
    );

    canvas.drawPath(
      midArch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = DnkColors.goldGlow.withValues(alpha: 0.55),
    );

    // Engraved pearl-bead rivets along the arch crown
    final rivetPaint = Paint()..color = const Color(0xFFFFF2CA).withValues(alpha: 0.80);
    const beadCount = 13;
    for (var i = 0; i < beadCount; i++) {
      final a = math.pi + (i / (beadCount - 1)) * math.pi;
      final bx = cx + math.cos(a) * (r + 5.0);
      final by = (portalRect.top + r) + math.sin(a) * (r + 5.0);
      canvas.drawCircle(Offset(bx, by), 1.35, rivetPaint);
    }

    // 4. Vietnamese lotus-crest keystone crown at the apex
    final apex = Offset(cx, portalRect.top - 7);
    final crestGlow = Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
        apex,
        24,
        [
          DnkColors.goldGlow.withValues(alpha: 0.35 + 0.30 * bloom),
          Colors.transparent,
        ],
      );
    canvas.drawCircle(apex, 24, crestGlow);

    final crestPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFF9E2), DnkColors.gold, Color(0xFF9A6B2C)],
      ).createShader(Rect.fromCenter(center: apex, width: 32, height: 22));

    // Three-petal carved lotus crown
    for (final angle in [-0.42, 0.0, 0.42]) {
      canvas.save();
      canvas.translate(apex.dx, apex.dy + 4);
      canvas.rotate(angle);
      final h = angle == 0.0 ? 15.0 : 11.0;
      final w = angle == 0.0 ? 5.2 : 4.2;
      final petal = Path()
        ..moveTo(0, -h)
        ..quadraticBezierTo(w, -h * 0.45, 0, 2)
        ..quadraticBezierTo(-w, -h * 0.45, 0, -h)
        ..close();
      canvas.drawPath(petal, crestPaint);
      canvas.restore();
    }
    // Center cyan-jade gem inlaid inside the lotus crest
    canvas.drawCircle(
      apex.translate(0, -1),
      2.4,
      Paint()..color = const Color(0xFF8EF4FF),
    );
  }

  @override
  bool shouldRepaint(covariant _PalaceGatewayFramePainter old) =>
      old.portalWidth != portalWidth ||
      old.portalHeight != portalHeight ||
      old.open != open ||
      old.bloom != bloom ||
      old.phase != phase;
}

/// Hanging glowing crystal lanterns on the left & right palace eaves.
class _CrystalLanternsPainter extends CustomPainter {
  const _CrystalLanternsPainter({
    required this.bloom,
    required this.phase,
  });

  final double bloom;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final sway = math.sin(phase * math.pi * 2) * 0.045;
    final leftAnchor = Offset(size.width * 0.03, 0);
    final rightAnchor = Offset(size.width * 0.97, 0);
    _drawCrystalLantern(canvas, leftAnchor, sway, bloom, isCyanAccent: false);
    _drawCrystalLantern(canvas, rightAnchor, -sway, bloom, isCyanAccent: true);
  }

  void _drawCrystalLantern(
    Canvas canvas,
    Offset anchor,
    double sway,
    double bloom, {
    required bool isCyanAccent,
  }) {
    canvas.save();
    canvas.translate(anchor.dx, anchor.dy);
    canvas.rotate(sway);

    // Golden silk cord
    canvas.drawLine(
      Offset.zero,
      const Offset(0, 14),
      Paint()
        ..strokeWidth = 1.1
        ..color = DnkColors.goldBright.withValues(alpha: 0.8),
    );

    const bodyCenter = Offset(0, 28);
    // Volumetric halo around lantern (zero MaskFilter.blur)
    canvas.drawCircle(
      bodyCenter,
      30,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          bodyCenter,
          30,
          [
            (isCyanAccent ? const Color(0xFF8CEEFF) : const Color(0xFFFFE59E))
                .withValues(alpha: 0.34 + 0.28 * bloom),
            DnkColors.gold.withValues(alpha: 0.14 + 0.10 * bloom),
            Colors.transparent,
          ],
          const [0.0, 0.45, 1.0],
        ),
    );

    // Hexagonal / faceted crystal lantern body
    final hex = Path()
      ..moveTo(0, 14)
      ..lineTo(8.5, 20)
      ..lineTo(9.5, 34)
      ..lineTo(0, 41)
      ..lineTo(-9.5, 34)
      ..lineTo(-8.5, 20)
      ..close();
    canvas.drawPath(
      hex,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isCyanAccent
              ? const [Color(0xFFE8FDFF), Color(0xFF7BE8FF), Color(0xFFF3BF6A)]
              : const [Color(0xFFFFF8DC), Color(0xFFFFCF72), Color(0xFFD97240)],
        ).createShader(const Rect.fromLTWH(-10, 14, 20, 28)),
    );
    canvas.drawPath(
      hex,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = DnkColors.goldBright.withValues(alpha: 0.9),
    );
    // Inner crystal facet ribs
    final rib = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..color = Colors.white.withValues(alpha: 0.55);
    canvas.drawLine(const Offset(0, 14), const Offset(0, 41), rib);
    canvas.drawLine(const Offset(-8.5, 20), const Offset(8.5, 20), rib);
    canvas.drawLine(const Offset(-9.5, 34), const Offset(9.5, 34), rib);

    // Brass caps & silk tassel
    final capPaint = Paint()..color = const Color(0xFF3E2414);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-5.5, 12.5, 11, 2.5), const Radius.circular(1.5)),
      capPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-5, 40, 10, 2.4), const Radius.circular(1.5)),
      capPaint,
    );
    canvas.drawLine(
      const Offset(0, 42.5),
      const Offset(0, 56),
      Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = DnkColors.goldBright.withValues(alpha: 0.78),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CrystalLanternsPainter old) =>
      old.bloom != bloom || old.phase != phase;
}

/// Volumetric warm-gold & cyan god-rays spilling outward from the opened doors.
class _VolumetricSpillPainter extends CustomPainter {
  const _VolumetricSpillPainter({
    required this.open,
    required this.bloom,
    required this.phase,
  });

  final double open;
  final double bloom;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final intensity = (open * 0.65 + bloom * 0.35).clamp(0.0, 1.0);
    if (intensity <= 0.01) return;

    final origin = Offset(size.width * 0.5, size.height * 0.48);
    final rays = <({double angleDeg, double spreadDeg, bool cyan, double alpha})>[
      (angleDeg: -58, spreadDeg: 14, cyan: true, alpha: 0.14),
      (angleDeg: -34, spreadDeg: 18, cyan: false, alpha: 0.22),
      (angleDeg: -10, spreadDeg: 22, cyan: false, alpha: 0.26),
      (angleDeg: 14, spreadDeg: 20, cyan: true, alpha: 0.16),
      (angleDeg: 38, spreadDeg: 18, cyan: false, alpha: 0.22),
      (angleDeg: 62, spreadDeg: 13, cyan: true, alpha: 0.12),
      (angleDeg: 162, spreadDeg: 16, cyan: false, alpha: 0.14),
      (angleDeg: 198, spreadDeg: 16, cyan: true, alpha: 0.11),
    ];

    final len = size.height * 0.72;
    for (final ray in rays) {
      final baseAngle =
          (ray.angleDeg - 90) * math.pi / 180 + math.sin(phase * math.pi * 2) * 0.03;
      final halfSpread = (ray.spreadDeg * 0.5) * math.pi / 180;
      final p1 = origin + Offset(math.cos(baseAngle - halfSpread) * len, math.sin(baseAngle - halfSpread) * len);
      final p2 = origin + Offset(math.cos(baseAngle + halfSpread) * len, math.sin(baseAngle + halfSpread) * len);
      final tip = origin + Offset(math.cos(baseAngle) * len, math.sin(baseAngle) * len);

      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();

      final col = ray.cyan ? const Color(0xFF7AE8FF) : const Color(0xFFFFE5A6);
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              col.withValues(alpha: ray.alpha * intensity),
              col.withValues(alpha: ray.alpha * 0.35 * intensity),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(Rect.fromPoints(origin, tip)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VolumetricSpillPainter old) =>
      old.open != open || old.bloom != bloom || old.phase != phase;
}

/// One ornate leaf of the arched double door with carved lotus medallion,
/// recessed molding, brass ring pull & gold inlay.
class _DoorLeaf extends StatelessWidget {
  const _DoorLeaf({
    required this.isLeft,
    required this.archRadius,
    required this.shade,
    required this.bloom,
  });

  final bool isLeft;
  final Radius archRadius;

  /// 0 = facing the viewer, 1 = fully turned away (falls into shadow).
  final double shade;
  final double bloom;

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
          colors: [Color(0xFF2B1E38), Color(0xFF181124), Color(0xFF0E0916)],
        ),
        border: Border.all(
          color: DnkColors.goldBright.withValues(alpha: 0.88),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.62),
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
            CustomPaint(
              painter: _DoorPanelPainter(isLeft: isLeft, bloom: bloom),
            ),
            // Depth cue: leaf darkens as it turns away, while its inner edge catches rim light
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: isLeft ? Alignment.centerRight : Alignment.centerLeft,
                    end: isLeft ? Alignment.centerLeft : Alignment.centerRight,
                    colors: [
                      DnkColors.goldGlow.withValues(alpha: 0.22 * shade * bloom),
                      Colors.black.withValues(alpha: 0.34 * shade.clamp(0.0, 1.0)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoorPanelPainter extends CustomPainter {
  _DoorPanelPainter({required this.isLeft, required this.bloom});

  final bool isLeft;
  final double bloom;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // ---- outer & inner recessed arched panels
    final panel = Path()
      ..moveTo(w * 0.14, h * 0.94)
      ..lineTo(w * 0.14, h * 0.41)
      ..arcToPoint(
        Offset(w * 0.86, h * 0.41),
        radius: Radius.circular(w * 0.36),
        clockwise: true,
      )
      ..lineTo(w * 0.86, h * 0.94)
      ..close();
    canvas.drawPath(
      panel,
      Paint()..color = const Color(0xFF0A0710).withValues(alpha: 0.58),
    );
    canvas.drawPath(
      panel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = DnkColors.gold.withValues(alpha: 0.36),
    );

    // ---- lower carved brocade square coffer
    final lowerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.24, h * 0.72, w * 0.52, h * 0.17),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      lowerRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = DnkColors.gold.withValues(alpha: 0.28),
    );

    // ---- split golden lotus seal at the meeting edge (joins into a full seal when closed!)
    final seamX = isLeft ? w : 0.0;
    final sealCenter = Offset(seamX, h * 0.50);
    final sealRadius = w * 0.30;
    canvas.drawCircle(
      sealCenter,
      sealRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..color = DnkColors.goldBright.withValues(alpha: 0.58 + 0.25 * bloom),
    );
    canvas.drawCircle(
      sealCenter,
      sealRadius * 0.65,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFF7BE8FF).withValues(alpha: 0.30 + 0.25 * bloom),
    );

    // ---- gold inlay strip with diamond studs (near the meeting edge)
    final inlayX = isLeft ? w * 0.87 : w * 0.13;
    canvas.drawLine(
      Offset(inlayX, h * 0.26),
      Offset(inlayX, h * 0.93),
      Paint()
        ..strokeWidth = 1.4
        ..color = DnkColors.gold.withValues(alpha: 0.55),
    );
    for (var i = 0; i < 4; i++) {
      final y = h * (0.31 + i * 0.17);
      final d = Path()
        ..moveTo(inlayX, y - 3.0)
        ..lineTo(inlayX + 3.0, y)
        ..lineTo(inlayX, y + 3.0)
        ..lineTo(inlayX - 3.0, y)
        ..close();
      canvas.drawPath(d, Paint()..color = DnkColors.goldBright.withValues(alpha: 0.72));
    }

    // ---- carved brass ring knocker near center stile
    final knockerX = isLeft ? w * 0.74 : w * 0.26;
    final knockerY = h * 0.58;
    canvas.drawCircle(
      Offset(knockerX, knockerY),
      w * 0.085,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = DnkColors.goldBright.withValues(alpha: 0.82),
    );
    canvas.drawCircle(
      Offset(knockerX, knockerY - w * 0.06),
      2.6,
      Paint()..color = DnkColors.goldGlow,
    );

    // ---- hinge plates on the outer edge
    final hingeX = isLeft ? w * 0.05 : w * 0.95;
    for (var i = 0; i < 3; i++) {
      final y = h * (0.30 + i * 0.25);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(hingeX, y), width: w * 0.075, height: h * 0.045),
          const Radius.circular(2),
        ),
        Paint()..color = DnkColors.goldDeep.withValues(alpha: 0.78),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DoorPanelPainter old) =>
      old.isLeft != isLeft || old.bloom != bloom;
}

/// Luminous warm-gold & celestial-cyan palace sanctuary glimpsed beyond the threshold.
class _Interior extends StatelessWidget {
  const _Interior({
    required this.width,
    required this.height,
    required this.reveal,
    required this.bloom,
    required this.phase,
  });

  final double width;
  final double height;
  final double reveal;
  final double bloom;
  final double phase;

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
          // Deep royal-sanctuary depth gradient (indigo-obsidian crown -> amber-gold -> luminous horizon)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF19122B),
                  Color(0xFF472C1E),
                  Color(0xFFC2833E),
                  Color(0xFFFBE0AA),
                ],
                stops: [0.0, 0.30, 0.70, 1.0],
              ),
            ),
          ),

          // Celestial cyan + warm-gold sanctuary radiance
          Positioned(
            top: height * 0.24,
            left: width * 0.06,
            right: width * 0.06,
            child: Container(
              height: width * 0.72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFFFFFBE8).withValues(alpha: 0.96),
                    const Color(0xFF8BEFFF).withValues(alpha: 0.24 + 0.16 * bloom),
                    const Color(0xFFFFD88E).withValues(alpha: 0.30),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.36, 0.65, 1.0],
                ),
              ),
            ),
          ),

          // Interior colonnade + distant palace pavilion + glowing floor reflection
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: height * 0.54,
            child: CustomPaint(
              painter: _InteriorSilhouettePainter(reveal: reveal, bloom: bloom),
            ),
          ),

          // Edge vignette so the opening reads as a deep vaulted hall
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, 0.24),
                radius: 0.95,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.45 * (1 - reveal * 0.45)),
                ],
                stops: const [0.44, 1.0],
              ),
            ),
          ),

          // Brightness follows the light bloom
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFFFFF5D8).withValues(alpha: 0.04 + 0.30 * bloom),
            ),
          ),
        ],
      ),
    );
  }
}

class _InteriorSilhouettePainter extends CustomPainter {
  _InteriorSilhouettePainter({required this.reveal, required this.bloom});

  final double reveal;
  final double bloom;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final shade = 0.24 + 0.22 * (1 - reveal);
    final paint = Paint()
      ..color = const Color(0xFF170D0A).withValues(alpha: shade.clamp(0.0, 0.6));

    // Twin carved interior columns with golden capital highlights
    final colW = w * 0.11;
    for (final x in [w * 0.10, w * 0.79]) {
      canvas.drawRect(Rect.fromLTWH(x, h * 0.04, colW, h), paint);
      canvas.drawLine(
        Offset(x + colW * 0.5, h * 0.06),
        Offset(x + colW * 0.5, h * 0.92),
        Paint()
          ..strokeWidth = 0.8
          ..color = DnkColors.goldBright.withValues(alpha: 0.22 + 0.16 * bloom),
      );
    }

    // Distant layered lotus pavilion archway
    final archRect = Rect.fromLTWH(w * 0.34, h * 0.26, w * 0.32, h * 0.74);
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
      Paint()..color = const Color(0xFF120A05).withValues(alpha: 0.16),
    );
    canvas.drawPath(
      archPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = DnkColors.goldGlow.withValues(alpha: 0.28 + 0.20 * bloom),
    );

    // Reflective palace marble floor + light corridor
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.92, w, h * 0.08),
      Paint()..color = const Color(0xFF120A05).withValues(alpha: 0.22),
    );
    final lightPath = Path()
      ..moveTo(w * 0.36, h * 0.92)
      ..lineTo(w * 0.64, h * 0.92)
      ..lineTo(w * 0.88, h)
      ..lineTo(w * 0.12, h)
      ..close();
    canvas.drawPath(
      lightPath,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFF4D4).withValues(alpha: 0.30 + 0.25 * bloom),
            const Color(0xFF7BE8FF).withValues(alpha: 0.10 * bloom),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.92, w, h * 0.08)),
    );
  }

  @override
  bool shouldRepaint(covariant _InteriorSilhouettePainter old) =>
      old.reveal != reveal || old.bloom != bloom;
}

/// Convenience: a full-screen portal scene scaled to the viewport.
class FullBleedPortal extends StatelessWidget {
  const FullBleedPortal({
    super.key,
    required this.open,
    required this.bloom,
    this.phase = 0.0,
    this.maxWidth = 330,
    this.aspect = 1.38,
  });

  final double open;
  final double bloom;
  final double phase;
  final double maxWidth;
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(size.width * 0.64, maxWidth);
    return Center(
      child: PortalScene(
        width: w,
        height: w * aspect,
        open: open,
        bloom: bloom,
        phase: phase,
      ),
    );
  }
}
