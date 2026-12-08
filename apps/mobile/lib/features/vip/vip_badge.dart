import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/theme/app_colors.dart';
import 'vip_models.dart';

/// Single shared shimmer clock for ALL [VipBadge], [VipChatBadge],
/// [VipAvatarRing], and live fairy-dust chat highlights across the app.
///
/// Replaces per-row `AnimationController`s with ONE shared ticker that
/// auto-starts on first listener and auto-stops when zero widgets are visible.
class SharedVipShimmerClock extends ChangeNotifier {
  SharedVipShimmerClock._();

  static final SharedVipShimmerClock instance = SharedVipShimmerClock._();

  Ticker? _ticker;
  double _value = 0.0;

  double get value => _value;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _ensureRunning();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _ticker?.stop();
      _ticker?.dispose();
      _ticker = null;
    }
  }

  void _ensureRunning() {
    if (_ticker != null) return;
    _ticker = Ticker((elapsed) {
      _value = (elapsed.inMilliseconds % 3200) / 3200.0;
      notifyListeners();
    })
      ..start();
  }
}

/// Iridescent VIP pill badge with distinct signature colors across VIP 1..10.
/// VIP 10 receives an animated holographic imperial crown crest with golden
/// sheen, ruby-gold core, and diamond star accents.
class VipBadge extends StatelessWidget {
  const VipBadge({
    super.key,
    required this.level,
    this.compact = false,
    this.showMember = false,
  });

  final int level;
  final bool compact;
  final bool showMember;

  @override
  Widget build(BuildContext context) {
    if (level <= 0 && !showMember) return const SizedBox.shrink();
    final tier = VipStyles.of(level);
    final color = tier.color;
    final accent = tier.accentColor;
    final isSupreme = level >= 10;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    Widget buildSupremeBadge(double phase) {
      final slide = -1.3 + phase * 2.6;
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7.5 : 11,
          vertical: compact ? 2.4 : 4,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: LinearGradient(
            begin: Alignment(slide - 0.8, -1.0),
            end: Alignment(slide + 0.8, 1.0),
            colors: const [
              Color(0xFF421528),
              Color(0xFFB36812),
              Color(0xFFFFE78B),
              Color(0xFFFF5A92),
              Color(0xFF53162D),
            ],
            stops: const [0.0, 0.30, 0.50, 0.72, 1.0],
          ),
          border: Border.all(
            color: const Color(0xFFFFF3C2),
            width: compact ? 1.1 : 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFFCA3A).withValues(alpha: 0.52),
              blurRadius: compact ? 10 : 14,
              spreadRadius: 0.4,
            ),
            BoxShadow(
              color: const Color(0xFFFF4D8D).withValues(alpha: 0.32),
              blurRadius: 8,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.workspace_premium_rounded,
              size: compact ? 11.5 : 14,
              color: const Color(0xFFFFF8D6),
            ),
            const SizedBox(width: 3),
            Text(
              'VIP 10',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 9.0 : 10.8,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.45,
                color: const Color(0xFFFFFBE8),
                shadows: const [
                  Shadow(color: Color(0xCC5A1900), blurRadius: 4),
                  Shadow(color: Color(0xAAFFCA3A), blurRadius: 8),
                ],
              ),
            ),
            const SizedBox(width: 2.5),
            Icon(
              Icons.auto_awesome_rounded,
              size: compact ? 8.5 : 10.5,
              color: const Color(0xFFFFE585),
            ),
          ],
        ),
      );
    }

    if (isSupreme) {
      if (disableAnim) return buildSupremeBadge(0.35);
      return RepaintBoundary(
        child: AnimatedBuilder(
          animation: SharedVipShimmerClock.instance,
          builder: (_, _) => buildSupremeBadge(SharedVipShimmerClock.instance.value),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6.5 : 10,
        vertical: compact ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.36),
            accent.withValues(alpha: 0.22),
            color.withValues(alpha: 0.14),
          ],
        ),
        border: Border.all(
          color: accent.withValues(alpha: 0.78),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            level >= 8
                ? Icons.auto_awesome_rounded
                : (level > 0
                    ? Icons.local_florist_rounded
                    : Icons.workspace_premium_rounded),
            size: compact ? 10.5 : 13,
            color: accent,
          ),
          const SizedBox(width: 3),
          Text(
            level <= 0 ? tier.name : 'VIP $level',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 8.8 : 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
              color: level <= 0 ? color : Colors.white,
              shadows: level > 0
                  ? [Shadow(color: color.withValues(alpha: 0.9), blurRadius: 6)]
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shimmering VIP crest badge designed specifically for Live Radio chat lines.
/// Driven by [SharedVipShimmerClock] so even 100 visible VIP chat lines share
/// ONE lightweight ticker (zero per-row `AnimationController` jank!).
class VipChatBadge extends StatelessWidget {
  const VipChatBadge({
    super.key,
    required this.level,
  });

  final int level;

  @override
  Widget build(BuildContext context) {
    if (level <= 0) return const SizedBox.shrink();
    final tier = VipStyles.of(level);
    final base = tier.color;
    final light = tier.accentColor;
    final isSupreme = level >= 10;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final labelRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isSupreme
              ? Icons.workspace_premium_rounded
              : (level >= 8 ? Icons.auto_awesome_rounded : Icons.local_florist_rounded),
          size: isSupreme ? 11.5 : 10.5,
          color: isSupreme ? const Color(0xFFFFFCE6) : const Color(0xFF1A1208),
        ),
        const SizedBox(width: 2.5),
        Text(
          'VIP $level',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: isSupreme ? 9.4 : 9.2,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
            color: isSupreme ? const Color(0xFFFFFBE8) : const Color(0xFF1A1208),
            height: 1.1,
            shadows: isSupreme
                ? const [Shadow(color: Color(0xBB3E0E1E), blurRadius: 4)]
                : null,
          ),
        ),
        if (isSupreme) ...[
          const SizedBox(width: 2),
          const Icon(
            Icons.auto_awesome_rounded,
            size: 8.5,
            color: Color(0xFFFFE585),
          ),
        ],
      ],
    );

    Widget buildPill(double slide) => Container(
      padding: EdgeInsets.symmetric(
        horizontal: isSupreme ? 7.5 : 6.5,
        vertical: 2.0,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment(slide - 0.7, -0.9),
          end: Alignment(slide + 0.7, 0.9),
          colors: isSupreme
              ? const [
                  Color(0xFF5A1632),
                  Color(0xFFD98718),
                  Color(0xFFFFF6C4),
                  Color(0xFFFF5A92),
                  Color(0xFF5A1632),
                ]
              : [
                  base.withValues(alpha: 0.88),
                  light.withValues(alpha: 0.96),
                  base.withValues(alpha: 0.85),
                ],
        ),
        border: Border.all(
          color: isSupreme
              ? const Color(0xFFFFF4C2)
              : Colors.white.withValues(alpha: level >= 7 ? 0.72 : 0.48),
          width: isSupreme ? 1.15 : 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: (isSupreme ? const Color(0xFFFFCA3A) : base)
                .withValues(alpha: isSupreme ? 0.70 : 0.45),
            blurRadius: isSupreme ? 12 : (level >= 7 ? 9 : 6),
            spreadRadius: isSupreme ? 0.6 : 0.2,
          ),
        ],
      ),
      child: labelRow,
    );

    if (disableAnim) return buildPill(0.0);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: SharedVipShimmerClock.instance,
        builder: (context, _) {
          final t = SharedVipShimmerClock.instance.value;
          return buildPill(-1.2 + t * 2.4);
        },
      ),
    );
  }
}

/// Tier-coloured avatar frame used across Community feed, seats, comments,
/// and leaderboards. VIP 10 receives an animated imperial golden-diamond
/// crowned frame with orbiting fairy-dust starlets driven by [SharedVipShimmerClock].
class VipAvatarRing extends StatelessWidget {
  const VipAvatarRing({super.key, required this.level, required this.child});

  final int level;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = level > 0 ? VipStyles.colorOf(level) : DnkColors.border;
    final isSupreme = level >= 10;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (isSupreme) {
      return RepaintBoundary(
        child: CustomPaint(
          foregroundPainter: _Vip10CompactFramePainter(
            clock: disableAnim ? null : SharedVipShimmerClock.instance,
          ),
          child: Container(
            padding: const EdgeInsets.all(3.2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFFFFCE2),
                  Color(0xFFFFC83C),
                  Color(0xFFFF528E),
                  Color(0xFF9DF2FF),
                  Color(0xFFFFD868),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFCA3A).withValues(alpha: 0.62),
                  blurRadius: 14,
                  spreadRadius: 0.8,
                ),
                BoxShadow(
                  color: const Color(0xFFFF4F8C).withValues(alpha: 0.34),
                  blurRadius: 10,
                ),
              ],
            ),
            child: child,
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(level >= 7 ? 2.4 : 2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: level >= 7
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  VipStyles.accentOf(level),
                  color,
                  VipStyles.accentOf(level),
                ],
              )
            : null,
        border: level >= 7
            ? null
            : Border.all(
                color: color.withValues(alpha: level > 0 ? 0.9 : 0.4),
                width: 1.4,
              ),
        boxShadow: level > 0
            ? [
                BoxShadow(
                  color: color.withValues(alpha: level >= 7 ? 0.42 : 0.30),
                  blurRadius: level >= 7 ? 11 : 7,
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

class _Vip10CompactFramePainter extends CustomPainter {
  _Vip10CompactFramePainter({required this.clock}) : super(repaint: clock);

  final SharedVipShimmerClock? clock;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock?.value ?? 0.25;
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.5;

    // Rotating luminous metallic bezel
    canvas.drawCircle(
      c,
      r - 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..shader = SweepGradient(
          transform: GradientRotation(t * math.pi * 2.0),
          colors: const [
            Color(0xFFFFFBE2),
            Color(0xFFFFCA3A),
            Color(0xFFFF5A92),
            Color(0xFF9DF2FF),
            Color(0xFFFFE57F),
            Color(0xFFFFFBE2),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Delicate miniature crown finial at top (12 o'clock)
    final cw = (r * 0.34).clamp(5.2, 10.5);
    final ch = cw * 0.65;
    final crownY = c.dy - r + 0.8;
    final crown = Path()
      ..moveTo(c.dx - cw * 0.85, crownY + ch * 0.25)
      ..lineTo(c.dx - cw, crownY - ch * 0.55)
      ..lineTo(c.dx - cw * 0.4, crownY - ch * 0.1)
      ..lineTo(c.dx, crownY - ch * 0.9)
      ..lineTo(c.dx + cw * 0.4, crownY - ch * 0.1)
      ..lineTo(c.dx + cw, crownY - ch * 0.55)
      ..lineTo(c.dx + cw * 0.85, crownY + ch * 0.25)
      ..close();
    canvas.drawPath(
      crown,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFCE6), Color(0xFFFFC83C), Color(0xFFD67C16)],
        ).createShader(Rect.fromLTWH(c.dx - cw, crownY - ch, cw * 2, ch * 1.4)),
    );
    canvas.drawCircle(
      Offset(c.dx, crownY - ch * 0.15),
      (cw * 0.16).clamp(1.0, 1.8),
      Paint()..color = const Color(0xFFFF3B78),
    );

    // 3 orbiting fairy-dust sparkles
    final sparkleP = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 3; i++) {
      final a = t * math.pi * 2.0 + i * (math.pi * 2.0 / 3.0);
      final pt = Offset(c.dx + math.cos(a) * (r + 1.0), c.dy + math.sin(a) * (r + 1.0));
      final tw = 0.5 + 0.5 * math.sin(t * math.pi * 4.0 + i * 2.0);
      final sr = 2.0 + 1.3 * tw;
      sparkleP.color = (i.isEven ? const Color(0xFFFFFAE0) : const Color(0xFFFFA8CC))
          .withValues(alpha: 0.92);
      final p = Path()
        ..moveTo(pt.dx, pt.dy - sr)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx + sr, pt.dy)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx, pt.dy + sr)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx - sr, pt.dy)
        ..quadraticBezierTo(pt.dx, pt.dy, pt.dx, pt.dy - sr)
        ..close();
      canvas.drawPath(p, sparkleP);
    }
  }

  @override
  bool shouldRepaint(covariant _Vip10CompactFramePainter old) => old.clock != clock;
}
