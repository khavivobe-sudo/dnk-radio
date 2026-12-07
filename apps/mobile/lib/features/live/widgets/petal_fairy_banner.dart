/// Luxury elongated rectangular announcement banner with falling 3D-fluttering
/// flower petals (`cánh hoa rơi xuống`) and cascading golden fairy dust
/// spawning directly from the text line (`bụi tiên rơi xuống từ dòng chữ`).
///
/// Used across DNK Radio for:
///  1. Admin-only 15-second global server-wide live announcements
///  2. Cross-room exclusive VIP gift notifications (sender -> gift -> receiver + room)
///  3. High-tier VIP (VIP 6..VIP 10) Grand Room Entrance announcements
///
/// 60 FPS Performance Contract:
/// - ZERO `MaskFilter.blur` per frame.
/// - Isolated inside a single `RepaintBoundary`.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

enum PetalBannerTheme {
  imperialGold,
  celestialSakura,
  royalCrimson,
  vipEntrance,
}

/// Immutable banner payload shown inside [PetalFairyBanner].
class GlobalBannerItem {
  const GlobalBannerItem({
    required this.id,
    required this.kind,
    required this.message,
    this.badgeLabel = 'THÔNG BÁO',
    this.senderName,
    this.senderVipTier = 0,
    this.receiverName,
    this.roomId,
    this.roomTitle,
    this.giftName,
    this.giftEmoji,
    this.durationMs = 15000,
    this.theme = PetalBannerTheme.imperialGold,
    this.accentOverride,
  });

  final String id;
  final String kind; // 'admin_broadcast' | 'vip_gift' | 'vip_entrance'
  final String message;
  final String badgeLabel;
  final String? senderName;
  final int senderVipTier;
  final String? receiverName;
  final String? roomId;
  final String? roomTitle;
  final String? giftName;
  final String? giftEmoji;
  final int durationMs;
  final PetalBannerTheme theme;
  final Color? accentOverride;

  bool get isJumpableRoom =>
      kind == 'vip_gift' && roomId != null && roomId!.isNotEmpty;

  factory GlobalBannerItem.fromServerPayload(Map<String, dynamic> raw) {
    final kind = (raw['kind'] ?? 'admin_broadcast').toString();
    final styleStr = (raw['style'] ?? '').toString();
    final theme = switch (styleStr) {
      'royal_crimson' => PetalBannerTheme.royalCrimson,
      'celestial_sakura' => PetalBannerTheme.celestialSakura,
      _ => kind == 'vip_gift'
          ? PetalBannerTheme.celestialSakura
          : PetalBannerTheme.imperialGold,
    };
    final remaining = (raw['remainingMs'] as num?)?.toInt();
    final duration = (raw['durationMs'] as num?)?.toInt() ?? 15000;
    final effectiveMs = (remaining ?? duration).clamp(3500, 30000);
    final sender = (raw['senderName'] ?? '').toString().trim();
    final receiver = (raw['receiverName'] ?? '').toString().trim();
    final roomTitle = (raw['roomTitle'] ?? '').toString().trim();
    final giftName = (raw['giftName'] ?? '').toString().trim();
    final rawMsg = (raw['message'] ?? raw['text'] ?? '').toString().trim();
    final fallbackMsg = kind == 'vip_gift'
        ? '🌠 $sender vừa tặng quà VIP $giftName đến $receiver${roomTitle.isNotEmpty ? ' tại phòng 「$roomTitle」' : ''}!'
        : rawMsg;

    return GlobalBannerItem(
      id: (raw['id'] ?? '${DateTime.now().microsecondsSinceEpoch}').toString(),
      kind: kind,
      message: rawMsg.isNotEmpty ? rawMsg : fallbackMsg,
      badgeLabel: kind == 'vip_gift'
          ? 'QUÀ VIP ĐỘC QUYỀN'
          : (sender.isNotEmpty ? 'THÔNG BÁO · $sender' : 'THÔNG BÁO TOÀN PHÒNG'),
      senderName: sender.isNotEmpty ? sender : null,
      senderVipTier: (raw['senderVipTier'] as num?)?.toInt() ?? 0,
      receiverName: receiver.isNotEmpty ? receiver : null,
      roomId: raw['roomId']?.toString(),
      roomTitle: roomTitle.isNotEmpty ? roomTitle : null,
      giftName: giftName.isNotEmpty ? giftName : null,
      giftEmoji: raw['giftEmoji']?.toString(),
      durationMs: effectiveMs,
      theme: theme,
    );
  }
}

/// Elongated luxury rectangular notification bar with falling flower petals and
/// cascading golden fairy dust drifting down directly from the text.
class PetalFairyBanner extends StatefulWidget {
  const PetalFairyBanner({
    super.key,
    required this.item,
    this.onExpired,
    this.onTapRoom,
    this.currentRoomId,
    this.showCountdownBar = true,
  });

  final GlobalBannerItem item;
  final VoidCallback? onExpired;
  final void Function(String roomId, String? roomTitle)? onTapRoom;
  final String? currentRoomId;
  final bool showCountdownBar;

  @override
  State<PetalFairyBanner> createState() => _PetalFairyBannerState();
}

class _PetalFairyBannerState extends State<PetalFairyBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.item.durationMs.clamp(2500, 35000)),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onExpired?.call();
        }
      });
    _ctrl.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant PetalFairyBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _ctrl.duration = Duration(
        milliseconds: widget.item.durationMs.clamp(2500, 35000),
      );
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  _BannerPalette _paletteFor(GlobalBannerItem item) {
    switch (item.theme) {
      case PetalBannerTheme.royalCrimson:
        return const _BannerPalette(
          bgStart: Color(0xEC2E0814),
          bgMid: Color(0xF2541022),
          bgEnd: Color(0xEC260712),
          borderPrimary: Color(0xFFFFD873),
          borderGlow: Color(0xFFFF6E6E),
          textColor: Color(0xFFFFF4D6),
          badgeBg: Color(0xFFD92638),
          badgeText: Color(0xFFFFF4DA),
          petalA: Color(0xFFFF98AE),
          petalB: Color(0xFFFFE29A),
          dustA: Color(0xFFFFF4C2),
          dustB: Color(0xFFFFB26E),
        );
      case PetalBannerTheme.celestialSakura:
        return const _BannerPalette(
          bgStart: Color(0xEC1B0E34),
          bgMid: Color(0xF23A164B),
          bgEnd: Color(0xEC230C34),
          borderPrimary: Color(0xFFFFDC88),
          borderGlow: Color(0xFFFF94CC),
          textColor: Color(0xFFFFF6E4),
          badgeBg: Color(0xFFD8438A),
          badgeText: Color(0xFFFFF8EC),
          petalA: Color(0xFFFFB4D8),
          petalB: Color(0xFFFFDFEC),
          dustA: Color(0xFFFFF0B8),
          dustB: Color(0xFFFFB6E6),
        );
      case PetalBannerTheme.vipEntrance:
        final accent = item.accentOverride ?? const Color(0xFFFFD670);
        return _BannerPalette(
          bgStart: const Color(0xEA120D24),
          bgMid: Color.lerp(const Color(0xF0221638), accent, 0.24)!,
          bgEnd: const Color(0xEA120D24),
          borderPrimary: accent,
          borderGlow: const Color(0xFFFFF0C4),
          textColor: const Color(0xFFFFF6E0),
          badgeBg: accent,
          badgeText: const Color(0xFF1A1008),
          petalA: Color.lerp(const Color(0xFFFFB8D4), accent, 0.35)!,
          petalB: const Color(0xFFFFEAB8),
          dustA: const Color(0xFFFFF6CC),
          dustB: accent,
        );
      case PetalBannerTheme.imperialGold:
        return const _BannerPalette(
          bgStart: Color(0xEE1A120A),
          bgMid: Color(0xF4382410),
          bgEnd: Color(0xEE18100A),
          borderPrimary: Color(0xFFFFDC76),
          borderGlow: Color(0xFFFFA83E),
          textColor: Color(0xFFFFF5D8),
          badgeBg: Color(0xFFE5A932),
          badgeText: Color(0xFF1C1104),
          petalA: Color(0xFFFFC2D6),
          petalB: Color(0xFFFFE598),
          dustA: Color(0xFFFFF8D2),
          dustB: Color(0xFFFFC95C),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final palette = _paletteFor(item);
    final totalSec = item.durationMs / 1000.0;
    final canJump = item.isJumpableRoom &&
        widget.onTapRoom != null &&
        item.roomId != widget.currentRoomId;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final progress = _ctrl.value;
          final elapsedSec = progress * totalSec;
          final inT = (elapsedSec / 0.55).clamp(0.0, 1.0);
          final outT = ((totalSec - elapsedSec) / 0.55).clamp(0.0, 1.0);
          final slideX = (1.0 - Curves.easeOutCubic.transform(inT)) * 0.22 -
              (1.0 - Curves.easeInCubic.transform(outT)) * 0.16;
          final opacity = math.min(inT, outT).clamp(0.0, 1.0);

          return FractionalTranslation(
            translation: Offset(slideX, 0),
            child: Opacity(
              opacity: opacity,
              child: IgnorePointer(
                ignoring: !canJump,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: canJump
                      ? () => widget.onTapRoom!(item.roomId!, item.roomTitle)
                      : null,
                  child: Padding(
                    // Breathing room below bar so falling petals & fairy dust spill out cleanly!
                    padding: const EdgeInsets.only(bottom: 14),
                    child: CustomPaint(
                      foregroundPainter: _PetalAndFairyDustPainter(
                        sec: elapsedSec,
                        progress: progress,
                        palette: palette,
                        showCountdownBar: widget.showCountdownBar,
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: _BannerBody(item: item, palette: palette, showJumpButton: canJump),
      ),
    );
  }
}

class _BannerBody extends StatelessWidget {
  const _BannerBody({
    required this.item,
    required this.palette,
    required this.showJumpButton,
  });

  final GlobalBannerItem item;
  final _BannerPalette palette;
  final bool showJumpButton;

  @override
  Widget build(BuildContext context) {
    final icon = item.kind == 'vip_gift'
        ? Icons.auto_awesome_rounded
        : (item.kind == 'vip_entrance'
            ? Icons.workspace_premium_rounded
            : Icons.campaign_rounded);

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [palette.bgStart, palette.bgMid, palette.bgEnd],
        ),
        border: Border.all(
          color: palette.borderPrimary.withValues(alpha: 0.92),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.borderGlow.withValues(alpha: 0.34),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
          const BoxShadow(
            color: Color(0x88000000),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Luminous crest medallion
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.borderPrimary,
                  palette.borderGlow,
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.65), width: 1),
            ),
            child: Center(
              child: Icon(icon, size: 18, color: const Color(0xFF1D1206)),
            ),
          ),
          const SizedBox(width: 10),
          // Elongated text column with badge header + crisp announcement line
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: palette.badgeBg,
                      ),
                      child: Text(
                        item.badgeLabel,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.35,
                          color: palette.badgeText,
                          height: 1.1,
                        ),
                      ),
                    ),
                    if (item.roomTitle != null && item.roomTitle!.isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Phòng: ${item.roomTitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10.2,
                            fontWeight: FontWeight.w700,
                            color: palette.borderPrimary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  item.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.2,
                    fontWeight: FontWeight.w700,
                    height: 1.28,
                    color: palette.textColor,
                    shadows: [
                      Shadow(
                        color: palette.borderGlow.withValues(alpha: 0.65),
                        blurRadius: 8,
                      ),
                      const Shadow(
                        color: Color(0xCC000000),
                        offset: Offset(0, 1),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showJumpButton) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(
                  colors: [palette.borderPrimary, palette.borderGlow],
                ),
              ),
              child: const Text(
                'Vào phòng',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.0,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF1B1004),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BannerPalette {
  const _BannerPalette({
    required this.bgStart,
    required this.bgMid,
    required this.bgEnd,
    required this.borderPrimary,
    required this.borderGlow,
    required this.textColor,
    required this.badgeBg,
    required this.badgeText,
    required this.petalA,
    required this.petalB,
    required this.dustA,
    required this.dustB,
  });

  final Color bgStart;
  final Color bgMid;
  final Color bgEnd;
  final Color borderPrimary;
  final Color borderGlow;
  final Color textColor;
  final Color badgeBg;
  final Color badgeText;
  final Color petalA;
  final Color petalB;
  final Color dustA;
  final Color dustB;
}

/// Zero-blur GPU painter rendering:
/// 1. Molten-gold light sweep & filigree diamond corner ornaments along the rectangle
/// 2. Slim 15-second countdown golden progress hairline along the bottom rim
/// 3. 20 3D-fluttering flower petals drifting down across & gently below the banner
/// 4. 38 sparkling fairy-dust motes & 4-point starlets cascading directly down
///    from the text baseline (`bụi tiên rơi xuống từ dòng chữ`)!
class _PetalAndFairyDustPainter extends CustomPainter {
  _PetalAndFairyDustPainter({
    required this.sec,
    required this.progress,
    required this.palette,
    required this.showCountdownBar,
  });

  final double sec;
  final double progress;
  final _BannerPalette palette;
  final bool showCountdownBar;

  static final Paint _edgePaint = Paint()
    ..blendMode = BlendMode.plus
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6;
  static final Paint _cornerPaint = Paint()..blendMode = BlendMode.plus;
  static final Paint _barPaint = Paint()
    ..blendMode = BlendMode.plus
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2.0;
  static final Paint _petalPaint = Paint();
  static final Paint _dustPaint = Paint()..blendMode = BlendMode.plus;

  static final Path _petalPath = Path()
    ..moveTo(0, -1)
    ..cubicTo(0.86, -0.52, 0.74, 0.56, 0, 1)
    ..cubicTo(-0.74, 0.56, -0.86, -0.52, 0, -1)
    ..close();

  static double _h(int n) {
    final x = math.sin(n * 12.9898 + 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 4 || h <= 4) return;

    // 1. Shimmering golden sweep gliding along top & bottom edges of the rectangle
    final sweepU = (sec * 0.42) % 1.0;
    final sweepX = -w * 0.25 + w * 1.50 * sweepU;
    _edgePaint.shader = ui.Gradient.linear(
      Offset(sweepX - 58, 0),
      Offset(sweepX + 58, 0),
      [
        palette.borderPrimary.withValues(alpha: 0.0),
        Colors.white.withValues(alpha: 0.85),
        palette.borderPrimary.withValues(alpha: 0.0),
      ],
      const [0.0, 0.5, 1.0],
    );
    canvas.drawLine(Offset(14, 0.8), Offset(w - 14, 0.8), _edgePaint);
    canvas.drawLine(Offset(14, h - 0.8), Offset(w - 14, h - 0.8), _edgePaint);

    // Corner filigree micro-diamonds
    _cornerPaint.color = palette.borderPrimary.withValues(alpha: 0.85);
    _drawStar4(canvas, const Offset(8, 8), 3.2, _cornerPaint);
    _drawStar4(canvas, Offset(w - 8, 8), 3.2, _cornerPaint);
    _drawStar4(canvas, Offset(8, h - 8), 3.2, _cornerPaint);
    _drawStar4(canvas, Offset(w - 8, h - 8), 3.2, _cornerPaint);

    // 2. Slim countdown progress hairline along bottom inner edge
    if (showCountdownBar) {
      final rem = (1.0 - progress).clamp(0.0, 1.0);
      const barStart = 12.0;
      final barEnd = barStart + (w - 24.0) * rem;
      if (barEnd > barStart + 1) {
        _barPaint.shader = ui.Gradient.linear(
          Offset(barStart, h),
          Offset(barEnd, h),
          [palette.borderGlow, Colors.white, palette.borderPrimary],
          const [0.0, 0.5, 1.0],
        );
        canvas.drawLine(
          Offset(barStart, h - 1.6),
          Offset(barEnd, h - 1.6),
          _barPaint,
        );
      }
    }

    // 3. Falling 3D-fluttering flower petals (cánh hoa rơi xuống)
    for (var i = 0; i < 18; i++) {
      final speed = 0.24 + 0.14 * _h(i + 11);
      final ph = (sec * speed + _h(i + 37)) % 1.0;
      final fade = (ph < 0.14 ? ph / 0.14 : (ph > 0.74 ? (1.0 - ph) / 0.26 : 1.0)).clamp(0.0, 1.0);
      if (fade <= 0.02) continue;

      final px = w * (0.04 + 0.92 * _h(i + 53)) + math.sin(ph * 5.2 + sec * 1.4 + i) * 10.5;
      final py = -5.0 + ph * (h + 18.0);
      final flip = 0.36 + 0.64 * math.sin(sec * (2.6 + _h(i + 71)) + i * 1.7).abs();
      final col = i.isEven ? palette.petalA : palette.petalB;
      _petalPaint.color = col.withValues(alpha: 0.84 * fade);

      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(sec * (0.9 + 0.8 * _h(i + 89)) + i);
      canvas.scale(3.1 * flip, 4.6);
      canvas.drawPath(_petalPath, _petalPaint);
      canvas.restore();
    }

    // 4. Cascading fairy dust falling directly from the text line (bụi tiên rơi xuống từ dòng chữ)
    for (var i = 0; i < 36; i++) {
      final speed = 0.40 + 0.26 * _h(i + 113);
      final ph = (sec * speed + _h(i + 149)) % 1.0;
      final fade = (ph < 0.16 ? ph / 0.16 : (1.0 - ph) / 0.84).clamp(0.0, 1.0);
      if (fade <= 0.02) continue;

      // Spawn directly across the text area (x = 50 .. w - 20, y = text center ~ 48% h)
      // and cascade gently downward past the bottom edge!
      final textLeft = math.min(52.0, w * 0.16);
      final textRight = math.max(textLeft + 24.0, w - 20.0);
      final spawnX = textLeft + (textRight - textLeft) * _h(i + 173);
      final dx = spawnX + math.sin(ph * 6.5 + i * 1.3) * 5.5;
      final dy = h * (0.44 + 0.14 * _h(i + 197)) + ph * (h * 0.62 + 15.0);
      final twinkle = 0.45 + 0.55 * math.sin(sec * 8.4 + i * 2.3);
      final col = i % 3 == 0 ? Colors.white : (i.isEven ? palette.dustA : palette.dustB);
      _dustPaint.color = col.withValues(alpha: (fade * twinkle * 0.94).clamp(0.0, 1.0));

      if (i % 4 == 0) {
        _drawStar4(canvas, Offset(dx, dy), 2.1 + 1.8 * twinkle, _dustPaint);
      } else {
        canvas.drawCircle(Offset(dx, dy), 0.9 + 1.1 * twinkle, _dustPaint);
      }
    }
  }

  static final Path _unitStar4Path = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(0, 0, 1, 0)
    ..quadraticBezierTo(0, 0, 0, 1)
    ..quadraticBezierTo(0, 0, -1, 0)
    ..quadraticBezierTo(0, 0, 0, -1)
    ..close();

  static void _drawStar4(Canvas c, Offset center, double r, Paint p) {
    c.save();
    c.translate(center.dx, center.dy);
    c.scale(r);
    c.drawPath(_unitStar4Path, p);
    c.restore();
  }

  @override
  bool shouldRepaint(_PetalAndFairyDustPainter old) =>
      old.sec != sec || old.progress != progress;
}
