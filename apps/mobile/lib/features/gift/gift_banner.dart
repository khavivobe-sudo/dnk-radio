import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'gift_icons.dart';

/// The compact in-room celebration line:
/// `⟨avatar⟩  Lân Ngọc → Thuỳ Duy   ·   đã tặng Hằng Nga ×2   ⟨100 💎⟩`
///
/// Slim, gold-rimmed and lit by a slow sheen sweep — used inside the chat
/// overlay so spectators keep the receipt of every legendary gift.
class GiftBanner extends StatelessWidget {
  const GiftBanner({
    super.key,
    required this.senderName,
    required this.receiverName,
    required this.giftName,
    this.giftCode = '',
    this.count = 1,
    this.diamonds,
    this.avatarInitial,
    this.compact = false,
    this.onTap,
  });

  GiftBanner.fromEvent(GiftEvent event, {super.key, this.compact = false, this.onTap})
      : senderName = event.sender.displayName,
        receiverName = event.receiver.displayName,
        giftName = event.gift.name,
        giftCode = event.gift.code,
        count = event.count,
        diamonds = event.gift.diamonds * event.count,
        avatarInitial = event.sender.initials;

  final String senderName;
  final String receiverName;
  final String giftName;
  final String giftCode;
  final int count;
  final int? diamonds;
  final String? avatarInitial;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(compact ? 14 : 18);
    final initial = _initial(avatarInitial, senderName);
    final height = compact ? 42.0 : 54.0;
    return Semantics(
      label: '$senderName đã tặng $giftName cho $receiverName',
      container: true,
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.32), width: 1),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xF2181526), Color(0xF20F0C1A)],
            ),
            boxShadow: [
              BoxShadow(
                color: DnkColors.gold.withValues(alpha: 0.10),
                blurRadius: 18,
                spreadRadius: -4,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const _GiftSheen(),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
                  child: Row(
                    children: [
                      _Avatar(initial: initial, compact: compact, giftCode: giftCode),
                      const SizedBox(width: 9),
                      Expanded(child: _Lines(compact: compact, banner: this)),
                      if (diamonds != null) ...[
                        const SizedBox(width: 6),
                        _DiamondChip(amount: diamonds!),
                      ],
                      if (onTap != null)
                        const Padding(
                          padding: EdgeInsets.only(left: 2),
                          child: Icon(Icons.chevron_right_rounded, size: 16, color: DnkColors.textTertiary),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _initial(String? explicit, String fallback) {
    final src = (explicit ?? '').trim().isNotEmpty ? explicit!.trim() : fallback.trim();
    if (src.isEmpty) return '?';
    final parts = src.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }
}

// ---------------------------------------------------------------------------- inner pieces
class _Lines extends StatelessWidget {
  const _Lines({required this.compact, required this.banner});

  final bool compact;
  final GiftBanner banner;

  @override
  Widget build(BuildContext context) {
    final sender = Text(
      banner.senderName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: compact ? 11.5 : 12.5,
        fontWeight: FontWeight.w700,
        color: DnkColors.goldBright,
        height: 1.15,
      ),
    );
    if (compact) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11.5,
            height: 1.2,
            color: DnkColors.textSecondary,
          ),
          children: [
            TextSpan(
              text: banner.senderName,
              style: const TextStyle(color: DnkColors.goldBright, fontWeight: FontWeight.w700),
            ),
            const TextSpan(text: ' tặng '),
            TextSpan(
              text: banner.giftName,
              style: const TextStyle(color: DnkColors.textPrimary, fontWeight: FontWeight.w600),
            ),
            if (banner.count > 1)
              TextSpan(
                text: ' ×${banner.count}',
                style: const TextStyle(color: DnkColors.gold, fontWeight: FontWeight.w700),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Flexible(child: sender),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.arrow_forward_rounded, size: 11, color: DnkColors.textTertiary),
            ),
            Flexible(
              child: Text(
                banner.receiverName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Text.rich(
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          TextSpan(
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10.5,
              color: DnkColors.textSecondary,
              height: 1.2,
            ),
            children: [
              const TextSpan(text: 'đã tặng '),
              TextSpan(
                text: banner.giftName,
                style: const TextStyle(color: DnkColors.gold, fontWeight: FontWeight.w600),
              ),
              if (banner.count > 1)
                TextSpan(
                  text: ' ×${banner.count}',
                  style: const TextStyle(color: DnkColors.goldBright, fontWeight: FontWeight.w800),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.initial, required this.compact, required this.giftCode});

  final String initial;
  final bool compact;
  final String giftCode;

  @override
  Widget build(BuildContext context) {
    final side = compact ? 28.0 : 36.0;
    return SizedBox(
      width: side,
      height: side,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: side,
            height: side,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3A2A52), Color(0xFF221833)],
              ),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.65), width: 1.2),
            ),
            child: Text(
              initial,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 11 : 13.5,
                fontWeight: FontWeight.w700,
                color: DnkColors.goldBright,
                height: 1,
              ),
            ),
          ),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(
                color: DnkColors.surface,
                shape: BoxShape.circle,
              ),
              child: GiftIcon(code: giftCode, size: compact ? 11 : 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiamondChip extends StatelessWidget {
  const _DiamondChip({required this.amount});

  final int amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        color: DnkColors.gold.withValues(alpha: 0.12),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GiftIcon(code: 'diamond', size: 11),
          const SizedBox(width: 3),
          Text(
            '$amount',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: DnkColors.goldBright,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Slow diagonal sheen — the gold sweep that makes the banner feel alive.
class _GiftSheen extends StatefulWidget {
  const _GiftSheen();

  @override
  State<_GiftSheen> createState() => _GiftSheenState();
}

class _GiftSheenState extends State<_GiftSheen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(painter: _SheenPainter(_c)),
    );
  }
}

class _SheenPainter extends CustomPainter {
  _SheenPainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    // Hold off-screen most of the cycle, sweep quickly through.
    final phase = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    if (phase <= 0 || phase >= 1) return;
    final travel = size.width * 1.6;
    final dx = -size.width * 0.6 + travel * Curves.easeInOut.transform(phase);
    final rect = Rect.fromLTWH(dx, -size.height, size.width * 0.38, size.height * 3);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          DnkColors.goldBright.withValues(alpha: 0),
          DnkColors.goldBright.withValues(alpha: 0.16),
          DnkColors.goldGlow.withValues(alpha: 0.06),
          DnkColors.goldBright.withValues(alpha: 0),
        ],
        stops: const [0.0, 0.42, 0.6, 1.0],
      ).createShader(rect);
    canvas.save();
    canvas.translate(rect.center.dx, 0);
    canvas.rotate(-0.35);
    canvas.translate(-rect.center.dx, 0);
    canvas.drawRect(rect, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SheenPainter old) => old.animation != animation;
}

// ---------------------------------------------------------------------------- ornament
/// A hairline gold divider with a diamond at its centre — reused by the effect
/// finale, the catalog header and the QA page.
class GiftDivider extends StatelessWidget {
  const GiftDivider({super.key, this.width = 160, this.opacity = 1});

  final double width;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: SizedBox(
        width: width,
        height: 10,
        child: CustomPaint(painter: _DividerPainter()),
      ),
    );
  }
}

class _DividerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final mid = size.width / 2;
    final line = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    final gap = math.min(18.0, size.width * 0.12);
    line.color = DnkColors.gold.withValues(alpha: 0.35);
    canvas.drawLine(Offset(0, cy), Offset(mid - gap, cy), line);
    canvas.drawLine(Offset(mid + gap, cy), Offset(size.width, cy), line);
    line.color = DnkColors.gold.withValues(alpha: 0.75);
    canvas.drawLine(Offset(mid - gap + 6, cy), Offset(mid - 7, cy), line);
    canvas.drawLine(Offset(mid + 7, cy), Offset(mid + gap - 6, cy), line);
    final gem = Path()
      ..moveTo(mid, cy - 3.4)
      ..lineTo(mid + 3.4, cy)
      ..lineTo(mid, cy + 3.4)
      ..lineTo(mid - 3.4, cy)
      ..close();
    canvas.drawPath(gem, Paint()..color = DnkColors.goldBright);
    canvas.drawCircle(Offset(mid - gap + 3, cy), 1.2, Paint()..color = DnkColors.gold);
    canvas.drawCircle(Offset(mid + gap - 3, cy), 1.2, Paint()..color = DnkColors.gold);
  }

  @override
  bool shouldRepaint(covariant _DividerPainter old) => false;
}
