import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../app_services.dart' show Haptics;
import '../theme/app_colors.dart';
import '../theme/day_phase.dart';

// ============================================================================
// DNK Radio — premium list kit
//
// One shared rhythm for every list in the app: arched leading thumbnails,
// 12 px rows, one-line title + one-line subtitle, right-aligned meta column,
// draw-in gold hairlines, breathing unread pills, a gold swipe reveal and the
// signature arch medallion pull-to-refresh.
//
// Everything is palette-aware (time-of-day light), reduce-motion aware and
// cheap: transforms/opacity only, painters wrapped in RepaintBoundary.
// ============================================================================

/// Standard row padding used by every premium list.
const EdgeInsets kListRowPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

/// The signature arched leading thumbnail.
///
/// A calm 46×49 arch window: gilded top edge, soft inner light, optional LIVE
/// badge / icon overlay. Falls back to initials, never to a broken image.
class ArchThumb extends StatelessWidget {
  const ArchThumb({
    super.key,
    this.imageUrl,
    this.initials = '?',
    this.size = 46,
    this.icon,
    this.accent,
    this.badge,
    this.child,
    this.dimmed = false,
  });

  final String? imageUrl;
  final String initials;
  final double size;
  final IconData? icon;
  final Color? accent;
  final Widget? badge;
  final Widget? child;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final color = accent ?? palette.accent;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(size * 0.5),
      topRight: Radius.circular(size * 0.5),
      bottomLeft: Radius.circular(size * 0.2),
      bottomRight: Radius.circular(size * 0.2),
    );
    final width = size;
    final height = size * 1.07;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border(
                  top: BorderSide(color: color.withValues(alpha: 0.55)),
                  left: BorderSide(color: palette.borderSoft),
                  right: BorderSide(color: palette.borderSoft),
                  bottom: BorderSide(color: palette.borderSoft),
                ),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(borderRadius: radius, child: _content(context, palette)),
            ),
          ),
          // gilded arch hint: a thin highlight tracing the curved head
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _ArchHintPainter(color: color.withValues(alpha: 0.55)),
              ),
            ),
          ),
          if (badge != null) Positioned(right: -3, bottom: -2, child: badge!),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, DayPalette palette) {
    if (child != null) return child!;
    final url = (imageUrl ?? '').trim();
    final fallback = _fallback(palette);
    if (url.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, _) => ColoredBox(color: palette.surface3),
      errorWidget: (_, _, _) => fallback,
    );
  }

  Widget _fallback(DayPalette palette) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.surface3, palette.surface2],
        ),
      ),
      child: Center(
        child: icon != null
            ? Icon(icon, size: size * 0.42, color: palette.accent)
            : Text(
                initials,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: size * 0.32,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.goldBright,
                  height: 1,
                ),
              ),
      ),
    );
  }
}

class _ArchHintPainter extends CustomPainter {
  const _ArchHintPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width * 0.5;
    final path = Path()
      ..moveTo(0.7, size.height * 0.995)
      ..lineTo(0.7, radius)
      ..arcToPoint(
        Offset(size.width - 0.7, radius),
        radius: Radius.circular(radius),
        clockwise: true,
      )
      ..lineTo(size.width - 0.7, size.height * 0.995);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
    );
  }

  @override
  bool shouldRepaint(covariant _ArchHintPainter old) => old.color != color;
}

/// A gold hairline separator that draws itself in, indented under the text
/// column so the arch thumbnails stay visually continuous down the list.
class PremiumDivider extends StatelessWidget {
  const PremiumDivider({
    super.key,
    this.indent = 74,
    this.opacity = 0.16,
    this.duration = const Duration(milliseconds: 600),
  });

  final double indent;
  final double opacity;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final line = _line(palette.accent);
    if (reduced) return Padding(padding: EdgeInsets.only(left: indent), child: line);
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (_, t, _) => FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: t,
          child: line,
        ),
      ),
    );
  }

  Widget _line(Color accent) {
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0),
            accent.withValues(alpha: opacity),
            accent.withValues(alpha: opacity * 0.5),
            accent.withValues(alpha: 0),
          ],
        ),
      ),
    );
  }
}

/// A tactile list row: press-scale, faint gold press wash and haptic feedback.
class PressableListRow extends StatefulWidget {
  const PressableListRow({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = kListRowPadding,
    this.pressedColor,
    this.radius = DnkRadius.md,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final Color? pressedColor;
  final double radius;
  final bool enabled;

  @override
  State<PressableListRow> createState() => _PressableListRowState();
}

class _PressableListRowState extends State<PressableListRow> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !widget.enabled) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final interactive = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: interactive ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
      onTapDown: interactive ? (_) => _setPressed(true) : null,
      onTapUp: interactive ? (_) => _setPressed(false) : null,
      onTapCancel: interactive ? () => _setPressed(false) : null,
      onTap: widget.onTap == null
          ? null
          : () {
              Haptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              Haptics.impact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: widget.padding,
          decoration: BoxDecoration(
            color: _pressed
                ? (widget.pressedColor ?? palette.haze.withValues(alpha: 0.06))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Gold reveal behind a swipe-to-mark-read row.
class GoldSwipeReveal extends StatelessWidget {
  const GoldSwipeReveal({
    super.key,
    this.alignment = Alignment.centerLeft,
    this.icon = Icons.mark_email_read_rounded,
    this.label = 'Đã đọc',
  });

  final Alignment alignment;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
          end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
          colors: [
            DnkColors.goldDeep.withValues(alpha: 0.55),
            DnkColors.gold.withValues(alpha: 0.18),
            Colors.transparent,
          ],
          stops: const [0.0, 0.35, 1.0],
        ),
      ),
      padding: EdgeInsets.only(left: isLeft ? 22 : 0, right: isLeft ? 0 : 22),
      child: Row(
        mainAxisAlignment: isLeft ? MainAxisAlignment.start : MainAxisAlignment.end,
        children: [
          Icon(icon, size: 19, color: palette.moon),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: palette.moon,
            ),
          ),
        ],
      ),
    );
  }
}

/// Swipe a row to trigger a quiet gold action (mark read) — the row springs
/// back afterwards, so the list never loses its place.
class SwipeReadAction extends StatelessWidget {
  const SwipeReadAction({
    super.key,
    required this.itemKey,
    required this.onSwipe,
    required this.child,
    this.label = 'Đã đọc',
    this.icon = Icons.mark_email_read_rounded,
    this.enabled = true,
  });

  final String itemKey;
  final Future<void> Function() onSwipe;
  final Widget child;
  final String label;
  final IconData icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Dismissible(
      key: ValueKey<String>('swipe-$itemKey'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.28},
      background: GoldSwipeReveal(icon: icon, label: label),
      confirmDismiss: (_) async {
        Haptics.tap();
        await onSwipe();
        return false;
      },
      child: child,
    );
  }
}

/// The breathing gold unread pill.
class UnreadPill extends StatefulWidget {
  const UnreadPill({super.key, required this.count, this.animate = true});

  final int count;
  final bool animate;

  @override
  State<UnreadPill> createState() => _UnreadPillState();
}

class _UnreadPillState extends State<UnreadPill> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  void _sync() {
    if (!widget.animate || _reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.count > 99 ? '99+' : '${widget.count}';
    if (!widget.animate || _reduced) return _pill(label, 1);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => _pill(label, _c.value),
    );
  }

  Widget _pill(String label, double t) {
    return Transform.scale(
      scale: 1 + 0.045 * t,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2.5),
        decoration: BoxDecoration(
          gradient: DnkColors.goldGradient,
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          boxShadow: [
            BoxShadow(
              color: DnkColors.gold.withValues(alpha: 0.22 + 0.18 * t),
              blurRadius: 8 + 5 * t,
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            height: 1.1,
            color: DnkColors.textOnGold,
          ),
        ),
      ),
    );
  }
}

/// A small breathing gold dot for “unread / new” markers.
class BreathingGoldDot extends StatefulWidget {
  const BreathingGoldDot({super.key, this.size = 7, this.color, this.animate = true});

  final double size;
  final Color? color;
  final bool animate;

  @override
  State<BreathingGoldDot> createState() => _BreathingGoldDotState();
}

class _BreathingGoldDotState extends State<BreathingGoldDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!widget.animate || reduced) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? DnkColors.goldBright;
    if (!widget.animate) return _dot(color, 1);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => _dot(color, _c.value),
    );
  }

  Widget _dot(Color color, double t) {
    final size = widget.size * (1 + 0.22 * t);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.18 + 0.4 * t), blurRadius: 4 + 6 * t),
        ],
      ),
    );
  }
}

/// Three soft dots — “đang nhập…” in compact rows.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, this.color, this.animate = true});

  final Color? color;
  final bool animate;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!widget.animate || reduced) {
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
    final color = widget.color ?? DnkColors.goldBright;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = widget.animate ? _c.value : 0.0;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.4),
                child: Transform.translate(
                  offset: Offset(0, -2.2 * math.sin((t * math.pi * 2) - i * 0.9)),
                  child: Container(
                    width: 4.5,
                    height: 4.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.55 + 0.45 * (0.5 + 0.5 * math.sin((t * math.pi * 2) - i * 0.9))),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A soft gold flash over the whole screen when a DM / notification arrives.
///
/// Art-directed, not a strobe: a warm top wash and a gilded edge for ~850 ms.
/// Respects reduce-motion (no flash at all).
class GoldArrivalFlash extends StatefulWidget {
  const GoldArrivalFlash({
    super.key,
    required this.trigger,
    required this.child,
    this.color,
    this.duration = const Duration(milliseconds: 850),
  });

  /// Increment this value to play a flash.
  final int trigger;
  final Widget child;
  final Color? color;
  final Duration duration;

  @override
  State<GoldArrivalFlash> createState() => _GoldArrivalFlashState();
}

class _GoldArrivalFlashState extends State<GoldArrivalFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  }

  @override
  void didUpdateWidget(covariant GoldArrivalFlash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trigger != oldWidget.trigger && !_reduced) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduced) return widget.child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _ArrivalFlashPainter(
                  progress: _c,
                  color: widget.color ?? DnkColors.goldBright,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ArrivalFlashPainter extends CustomPainter {
  _ArrivalFlashPainter({required this.progress, required this.color}) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0.0 || t >= 1.0) return;
    final fade = (1.0 - t).clamp(0.0, 1.0);
    // warm wash falling from the top edge
    canvas.drawRect(
      Rect.fromLTWH(-40, -40, size.width + 80, size.height * 0.55),
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -1.05),
          radius: 1.25,
          colors: [
            color.withValues(alpha: 0.16 * fade),
            color.withValues(alpha: 0.04 * fade),
            Colors.transparent,
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.55)),
    );
    // gilded edge light
    canvas.drawLine(
      Offset(0, 0.6),
      Offset(size.width, 0.6),
      Paint()
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 0.35 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
  }

  @override
  bool shouldRepaint(covariant _ArrivalFlashPainter old) => old.color != color;
}

/// Pull-to-refresh wrapped in the signature arch medallion.
///
/// The stock spinner is made invisible; a gilded arch window breathes in its
/// place while the future runs. Bodies and physics stay untouched.
class ArchRefresh extends StatefulWidget {
  const ArchRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.displacement = 46,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double displacement;

  @override
  State<ArchRefresh> createState() => _ArchRefreshState();
}

class _ArchRefreshState extends State<ArchRefresh> {
  bool _refreshing = false;

  Future<void> _run() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _run,
          displacement: widget.displacement,
          color: Colors.transparent,
          backgroundColor: Colors.transparent,
          strokeWidth: 0.1,
          child: widget.child,
        ),
        if (_refreshing)
          Positioned(
            top: (widget.displacement - 26).clamp(6.0, 80.0),
            left: 0,
            right: 0,
            child: const IgnorePointer(
              child: Center(child: ArchRefreshMedallion()),
            ),
          ),
      ],
    );
  }
}

/// The tiny gilded arch window shown during a pull-to-refresh.
class ArchRefreshMedallion extends StatefulWidget {  const ArchRefreshMedallion({super.key, this.size = 42});

  final double size;

  @override
  State<ArchRefreshMedallion> createState() => _ArchRefreshMedallionState();
}

class _ArchRefreshMedallionState extends State<ArchRefreshMedallion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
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
    final palette = DayPhaseScope.paletteOf(context);
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _MedallionPainter(progress: _c, palette: palette),
        ),
      ),
    );
  }
}

class _MedallionPainter extends CustomPainter {
  _MedallionPainter({required this.progress, required this.palette})
      : super(repaint: progress);

  final Animation<double> progress;
  final DayPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // halo
    canvas.drawCircle(
      Offset(w / 2, h / 2),
      w * 0.52,
      Paint()
        ..shader = RadialGradient(
          colors: [palette.haze.withValues(alpha: 0.26), Colors.transparent],
        ).createShader(Offset.zero & size),
    );

    final radius = w * 0.5;
    final arch = Path()
      ..moveTo(w * 0.16, h * 0.92)
      ..lineTo(w * 0.16, h * 0.16 + radius * 0.34)
      ..arcToPoint(
        Offset(w * 0.84, h * 0.16 + radius * 0.34),
        radius: Radius.circular(radius * 0.34),
        clockwise: true,
      )
      ..lineTo(w * 0.84, h * 0.92);
    final rect = Offset.zero & size;

    canvas.drawPath(
      arch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          transform: GradientRotation(progress.value * math.pi * 2),
          colors: [
            Color.lerp(DnkColors.goldBright, palette.accent, 0.35)!.withValues(alpha: 0.35),
            DnkColors.goldBright,
            palette.accent.withValues(alpha: 0.35),
          ],
        ).createShader(rect),
    );
    // inner light that breathes with the sweep
    final t = progress.value;
    canvas.drawCircle(
      Offset(w / 2, h * 0.56),
      2.4 + 0.8 * math.sin(t * math.pi * 2),
      Paint()..color = DnkColors.goldGlow.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _MedallionPainter old) => old.palette != palette;
}

/// A soft gold sweep over a media thumbnail while it uploads / sends.
///
/// Drop it in a `Positioned.fill` over an image bubble: it adds a warm tint,
/// a travelling sheen and a faint arch glow. Frozen to a still tint when the OS
/// asks to reduce motion.
class GoldSendingShimmer extends StatefulWidget {
  const GoldSendingShimmer({super.key, this.borderRadius = 16, this.animate = true});

  final double borderRadius;
  final bool animate;

  @override
  State<GoldSendingShimmer> createState() => _GoldSendingShimmerState();
}

class _GoldSendingShimmerState extends State<GoldSendingShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!widget.animate || reduced) {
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
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _SendingShimmerPainter(
              progress: _c,
              tint: DnkColors.goldBright,
            ),
          ),
        ),
      ),
    );
  }
}

class _SendingShimmerPainter extends CustomPainter {
  _SendingShimmerPainter({required this.progress, required this.tint})
      : super(repaint: progress);

  final Animation<double> progress;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // warm sending tint
    canvas.drawRect(rect, Paint()..color = const Color(0x14000000));
    final band = size.width * 0.55;
    final travel = size.width + size.height + band;
    final dx = -band + progress.value * travel * 1.2;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.32);
    canvas.translate(-size.width / 2, -size.height / 2);
    final bandRect = Rect.fromLTWH(dx, -size.height, band, size.height * 3);
    canvas.drawRect(
      bandRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            tint.withValues(alpha: 0),
            tint.withValues(alpha: 0.30),
            tint.withValues(alpha: 0),
          ],
        ).createShader(bandRect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SendingShimmerPainter old) => old.tint != tint;
}
