import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/day_phase.dart';

/// Gold-gradient filled text (brand wordmark, prices, “∞” balances).
class GoldText extends StatelessWidget {
  const GoldText(this.text, {super.key, this.style, this.gradient = DnkColors.goldGradient});

  final String text;
  final TextStyle? style;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) {
    final base = style ?? const TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) => gradient.createShader(
        Rect.fromLTWH(0, 0, rect.width, rect.height),
      ),
      child: Text(text, style: base.copyWith(color: Colors.white)),
    );
  }
}

/// The DNK Radio mark: an antique arched window with light spilling through it.
///
/// Pure `CustomPainter`, so it stays razor sharp from 16 px to 400 px and can be
/// reused by the splash, app bar, login and empty states.
class ArchLogo extends StatelessWidget {
  const ArchLogo({
    super.key,
    this.size = 96,
    this.glow = true,
    this.wordmark = false,
    this.lightIntensity = 1.0,
    this.strokeWidth,
  });

  final double size;
  final bool glow;
  final bool wordmark;
  final double lightIntensity;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final logo = SizedBox(
      width: size,
      height: size * 1.18,
      child: CustomPaint(
        painter: _ArchLogoPainter(
          glow: glow,
          light: lightIntensity,
          strokeWidth: strokeWidth ?? size * 0.062,
          accent: palette.accent,
        ),
      ),
    );
    if (!wordmark) return logo;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        SizedBox(height: size * 0.16),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => DnkColors.goldGradient.createShader(r),
          child: Text(
            'DNK RADIO',
            style: AppTheme.brandDisplay(size * 0.155, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

class _ArchLogoPainter extends CustomPainter {
  _ArchLogoPainter({
    required this.glow,
    required this.light,
    required this.strokeWidth,
    required this.accent,
  });

  final bool glow;
  final double light;
  final double strokeWidth;

  /// Time-of-day accent: the halo around the window drifts with the sky.
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final r = w * 0.5;
    final baseY = h * 0.985;
    final topY = h * 0.06;

    // --- arched frame path (semicircular head + straight jambs)
    Path arch(double inset) {
      final rr = r - inset;
      final left = cx - rr;
      final right = cx + rr;
      final spring = topY + inset + rr;
      final bottom = baseY - inset;
      return Path()
        ..moveTo(left, bottom)
        ..lineTo(left, spring)
        ..arcToPoint(Offset(right, spring), radius: Radius.circular(rr), clockwise: true)
        ..lineTo(right, bottom)
        ..close();
    }

    final outer = arch(0);
    final inner = arch(strokeWidth * 1.15);

    // --- light spilling out of the portal
    canvas.save();
    canvas.clipPath(inner);
    final portalRect = Rect.fromLTWH(cx - r, topY, w, baseY - topY);
    final portalPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, 0.34),
        radius: 0.95,
        colors: [
          Color.lerp(const Color(0xFFFFF6DE), const Color(0xFFF4D79A), 0.25)!,
          const Color(0xFFE0B066),
          const Color(0x33C08A3E),
          const Color(0x0A000000),
        ],
        stops: const [0.0, 0.34, 0.68, 1.0],
      ).createShader(portalRect)
      ..color = Colors.white.withValues(alpha: (0.92 * light).clamp(0.0, 1.0));
    canvas.drawRect(portalRect, portalPaint);

    // warm inner vignette
    canvas.drawRect(
      portalRect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, 0.2),
          radius: 1.15,
          colors: [Color(0x00000000), Color(0x55000000)],
          stops: [0.55, 1.0],
        ).createShader(portalRect),
    );

    // window mullions (cross bars)
    final barPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xCCF7E6BC), Color(0x99502E12)],
      ).createShader(portalRect)
      ..style = PaintingStyle.fill;

    final barW = w * 0.052;
    canvas.drawRect(
      Rect.fromLTWH(cx - barW / 2, topY + r * 0.62, barW, baseY - topY),
      barPaint,
    );

    canvas.restore();

    // --- gold frame
    if (glow) {
      // Default (midnight) keeps the exact brand halo; other phases drift it.
      final isDefault = accent == DnkColors.gold;
      final halo = isDefault ? DnkColors.gold : Color.lerp(DnkColors.gold, accent, 0.5)!;
      final haloBright =
          isDefault ? DnkColors.goldBright : Color.lerp(DnkColors.goldBright, accent, 0.35)!;
      canvas.drawPath(
        outer,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 2.6
          ..color = halo.withValues(alpha: 0.16)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
      );
      canvas.drawPath(
        outer,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 1.5
          ..color = haloBright.withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }

    final frameRect = Rect.fromLTWH(0, 0, w, h);
    final framePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFF0CB), DnkColors.gold, DnkColors.copper, Color(0xFF7A5222)],
        stops: [0.0, 0.3, 0.68, 1.0],
      ).createShader(frameRect);
    canvas.drawPath(outer, framePaint);

    // inner hairline + arch spring line
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, strokeWidth * 0.22)
        ..color = const Color(0x66FFE9BE),
    );
    final springY = topY + r;
    canvas.drawLine(
      Offset(cx - r + strokeWidth, springY),
      Offset(cx + r - strokeWidth, springY),
      Paint()
        ..strokeWidth = math.max(0.8, strokeWidth * 0.18)
        ..color = const Color(0x40FFE9BE),
    );

    // keystone
    final keyW = w * 0.1;
    final keyPath = Path()
      ..moveTo(cx - keyW / 2, topY - strokeWidth * 0.15)
      ..lineTo(cx + keyW / 2, topY - strokeWidth * 0.15)
      ..lineTo(cx + keyW / 2.6, topY + strokeWidth * 1.5)
      ..lineTo(cx - keyW / 2.6, topY + strokeWidth * 1.5)
      ..close();
    canvas.drawPath(
      keyPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF3D2), DnkColors.gold],
        ).createShader(Rect.fromLTWH(cx - keyW, topY, keyW * 2, strokeWidth * 2)),
    );

    // floor threshold
    canvas.drawLine(
      Offset(cx - r - strokeWidth * 0.4, baseY),
      Offset(cx + r + strokeWidth * 0.4, baseY),
      Paint()
        ..strokeWidth = math.max(1.0, strokeWidth * 0.26)
        ..color = const Color(0x88D4A24C),
    );
  }

  @override
  bool shouldRepaint(covariant _ArchLogoPainter old) =>
      old.glow != glow ||
      old.light != light ||
      old.strokeWidth != strokeWidth ||
      old.accent != accent;
}

/// The pulsing red “LIVE” dot.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, this.size = 8, this.color = DnkColors.live});

  final double size;
  final Color color;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: widget.color.withValues(alpha: 0.25 + 0.5 * _c.value),
              blurRadius: widget.size * (1.2 + _c.value),
              spreadRadius: widget.size * 0.18,
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-bleed night backdrop used behind auth / splash / empty screens.
class NightBackdrop extends StatelessWidget {
  const NightBackdrop({super.key, this.child, this.intensity = 1.0, this.archGlow = true});

  final Widget? child;
  final double intensity;
  final bool archGlow;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: palette.sky),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (archGlow)
            Positioned(
              top: -MediaQuery.sizeOf(context).height * 0.22,
              left: -MediaQuery.sizeOf(context).width * 0.3,
              right: -MediaQuery.sizeOf(context).width * 0.3,
              child: IgnorePointer(
                child: Container(
                  height: MediaQuery.sizeOf(context).height * 0.85,
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        palette.haze.withValues(alpha: 0.20 * intensity),
                        palette.haze.withValues(alpha: 0.06 * intensity),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          if (archGlow)
            Positioned(
              bottom: -40,
              right: -60,
              child: IgnorePointer(
                child: Container(
                  width: 280,
                  height: 280,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        palette.moon.withValues(alpha: 0.10 * intensity),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ?child,
        ],
      ),
    );
  }
}

/// A dotted gold hairline separator with a diamond in the middle — used under
/// section titles and in empty states.
class OrnamentDivider extends StatelessWidget {
  const OrnamentDivider({super.key, this.width = 120, this.opacity = 0.55});

  final double width;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return SizedBox(
      width: width,
      height: 12,
      child: CustomPaint(
        painter: _OrnamentPainter(
          opacity,
          Color.lerp(DnkColors.gold, palette.accent, 0.45)!,
        ),
      ),
    );
  }
}

class _OrnamentPainter extends CustomPainter {
  _OrnamentPainter(this.opacity, this.color);

  final double opacity;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y), Offset(size.width * 0.42, y), paint);
    canvas.drawLine(Offset(size.width * 0.58, y), Offset(size.width, y), paint);
    final d = Path()
      ..moveTo(size.width / 2, y - 3.4)
      ..lineTo(size.width / 2 + 3.4, y)
      ..lineTo(size.width / 2, y + 3.4)
      ..lineTo(size.width / 2 - 3.4, y)
      ..close();
    canvas.drawPath(d, Paint()..color = color.withValues(alpha: opacity));
  }

  @override
  bool shouldRepaint(covariant _OrnamentPainter old) =>
      old.opacity != opacity || old.color != color;
}
