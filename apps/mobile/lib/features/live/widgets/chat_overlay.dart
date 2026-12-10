import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/app_services.dart';
import '../../../core/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/premium_motion.dart';
import '../../vip/vip_badge.dart';
import '../../vip/vip_models.dart';
import 'chat_voice_bubble.dart';

/// The semi-transparent conversation overlay at the bottom-left of the room.
///
/// It listens **only** to the messages notifier, so an incoming chat line never
/// rebuilds the DJ stage, seats or hearts. `reverse: true` keeps the newest line
/// pinned to the bottom without a ScrollController — the list is already at the
/// live edge by construction.
class ChatOverlay extends StatelessWidget {
  const ChatOverlay({
    super.key,
    required this.messages,
    this.onTapUser,
    this.onLongPressUser,
    this.playback,
    this.myId,
    this.maxHeight = 208,
    this.padding = const EdgeInsets.only(left: 14, right: 56),
  });

  final ValueListenable<List<ChatMessage>> messages;
  final void Function(User user)? onTapUser;
  final void Function(User user)? onLongPressUser;

  /// Shared voice playback (one clip at a time). When null, voice bubbles are
  /// rendered but cannot be played (defensive for tests).
  final LiveVoicePlayback? playback;

  /// Current user id — used to tint own voice bubbles.
  final String? myId;

  final double maxHeight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: maxHeight,
      child: ShaderMask(
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
          stops: [0.0, 0.22, 1.0],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: ValueListenableBuilder<List<ChatMessage>>(
          valueListenable: messages,
          builder: (context, list, _) {
            if (list.isEmpty) return const SizedBox.shrink();
            return ListView.builder(
              reverse: true,
              padding: EdgeInsets.only(left: padding.left, right: padding.right, bottom: 6),
              itemCount: list.length,
              itemBuilder: (context, index) {
                final message = list[list.length - 1 - index];
                return _ChatRow(
                  key: ValueKey<String>(message.id),
                  message: message,
                  onTapUser: onTapUser,
                  onLongPressUser: onLongPressUser,
                  playback: playback,
                  myId: myId,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({
    super.key,
    required this.message,
    this.onTapUser,
    this.onLongPressUser,
    this.playback,
    this.myId,
  });

  final ChatMessage message;
  final void Function(User user)? onTapUser;
  final void Function(User user)? onLongPressUser;
  final LiveVoicePlayback? playback;
  final String? myId;

  @override
  Widget build(BuildContext context) {
    if (message.type == 'join') return _joinRow();
    if (message.isSystem) return _systemRow(context);
    if (message.type == 'gift') return _giftRow(context);
    if (message.type == 'voice') return _voiceRow(context);
    if (message.type == 'image') return _imageRow(context);
    return _textRow(context);
  }

  Widget _nameButton(String label, {Color? color}) {
    final user = message.user;
    final name = Text(
      label,
      style: TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: color ?? DnkColors.moon,
        height: 1.35,
      ),
    );
    if (user == null || (onTapUser == null && onLongPressUser == null)) return name;
    return GestureDetector(
      onTap: onTapUser == null ? null : () => onTapUser!(user),
      onLongPress: onLongPressUser == null ? null : () => onLongPressUser!(user),
      child: name,
    );
  }

  Widget _wrap(
    BuildContext context,
    Widget child, {
    double opacity = 1,
    int vipLevel = 0,
    bool fairyHighlight = true,
  }) {
    final isSupreme = vipLevel >= 10;
    final isHighVip = vipLevel >= 6;
    final isVip = vipLevel > 0;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tierAccent = isSupreme
        ? const Color(0xFFFFE585)
        : (isVip ? VipStyles.accentOf(vipLevel) : DnkColors.goldBright);
    final tierBase = isSupreme
        ? const Color(0xFFFFCA3A)
        : (isVip ? VipStyles.colorOf(vipLevel) : DnkColors.gold);

    return Opacity(
      opacity: opacity,
      child: RepaintBoundary(
        child: Container(
          margin: const EdgeInsets.only(bottom: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: isSupreme
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF47182B).withValues(alpha: 0.82),
                      const Color(0xFF3E2208).withValues(alpha: 0.78),
                      const Color(0xFF28122E).withValues(alpha: 0.80),
                    ],
                  )
                : isHighVip
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          tierBase.withValues(alpha: 0.28),
                          const Color(0xFF151024).withValues(alpha: 0.72),
                        ],
                      )
                    : LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          const Color(0xFF161124).withValues(alpha: 0.62),
                          const Color(0xFF0C0915).withValues(alpha: 0.56),
                        ],
                      ),
            border: Border.all(
              color: isSupreme
                  ? const Color(0xFFFFDF7A).withValues(alpha: 0.88)
                  : (isVip
                      ? tierAccent.withValues(alpha: 0.52)
                      : DnkColors.gold.withValues(alpha: 0.24)),
              width: isSupreme ? 1.25 : 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: (isSupreme
                        ? const Color(0xFFFFC83C)
                        : (isVip ? tierBase : DnkColors.gold))
                    .withValues(alpha: isSupreme ? 0.34 : (isVip ? 0.18 : 0.08)),
                blurRadius: isSupreme ? 12 : 7,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: CustomPaint(
            // Animate shimmer ONLY on high-VIP user bubbles (VIP >= 6) so
            // rapid gift bursts never spawn dozens of 60 FPS shader repaints.
            foregroundPainter: fairyHighlight
                ? _FairyDustChatPainter(
                    clock: (!disableAnim && isHighVip)
                        ? SharedVipShimmerClock.instance
                        : null,
                    seed: message.id.hashCode,
                    vipLevel: vipLevel,
                    accent: tierAccent,
                  )
                : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Subtle luminous left accent bar ("điểm nhấn")
                Container(
                  width: isSupreme ? 3.2 : (isVip ? 2.4 : 1.8),
                  constraints: const BoxConstraints(minHeight: 22),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: isSupreme
                          ? const [Color(0xFFFFF8D0), Color(0xFFFFCA3A), Color(0xFFFF5A92)]
                          : [tierAccent, tierBase.withValues(alpha: 0.45)],
                    ),
                  ),
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _textRow(BuildContext context) {
    final text = message.text ?? '';
    final vipLevel = message.user?.vipTier ?? 0;
    final isSupreme = vipLevel >= 10;
    final nameColor = isSupreme
        ? const Color(0xFFFFEE9C)
        : (vipLevel > 0 ? VipStyles.accentOf(vipLevel) : DnkColors.goldBright);
    final row = _wrap(
      context,
      Text.rich(
        TextSpan(
          children: [
            if (vipLevel > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: VipChatBadge(level: vipLevel),
                ),
              )
            else
              const WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 11,
                    color: Color(0xCCFFD984),
                  ),
                ),
              ),
            TextSpan(
              text: '${message.user?.displayName ?? ''}: ',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: nameColor,
                shadows: [
                  Shadow(
                    color: (isSupreme ? const Color(0xFFFFC83C) : Colors.black)
                        .withValues(alpha: isSupreme ? 0.55 : 0.6),
                    blurRadius: isSupreme ? 6 : 3,
                  ),
                ],
              ),
            ),
            TextSpan(
              text: text,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                fontWeight: isSupreme ? FontWeight.w600 : FontWeight.w400,
                color: isSupreme ? const Color(0xFFFFFBF0) : DnkColors.textPrimary,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
      opacity: message.pending ? 0.55 : 1,
      vipLevel: vipLevel,
    );
    final user = message.user;
    if (user == null || (onTapUser == null && onLongPressUser == null)) return row;
    return GestureDetector(
      onTap: onTapUser == null ? null : () => onTapUser!(user),
      onLongPress: onLongPressUser == null ? null : () => onLongPressUser!(user),
      child: row,
    );
  }

  Widget _joinRow() {
    final vipLevel = message.user?.vipTier ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (vipLevel > 0) ...[
            VipChatBadge(level: vipLevel),
            const SizedBox(width: 5),
          ] else ...[
            const Icon(Icons.auto_awesome_rounded, size: 12, color: DnkColors.gold),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: _nameButton(
              '${message.user?.displayName ?? message.text ?? 'Một người'} đã vào phòng',
              color: vipLevel > 0 ? VipStyles.accentOf(vipLevel) : DnkColors.gold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _systemRow(BuildContext context) {
    return _wrap(
      context,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.warning_amber_rounded, size: 13, color: DnkColors.danger),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              message.text ?? '',
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: DnkColors.danger,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
      fairyHighlight: false,
    );
  }

  Widget _giftRow(BuildContext context) {
    final gift = message.gift;
    return _wrap(
      context,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(giftEmoji(gift?.code ?? ''), style: const TextStyle(fontSize: 16)),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: message.user?.displayName ?? 'Ai đó',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  const TextSpan(
                    text: ' đã tặng ',
                    style: TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                  ),
                  TextSpan(
                    text: gift?.receiver?.displayName ?? 'phòng',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.moon,
                    ),
                  ),
                  TextSpan(
                    text: ' ${gift?.name ?? 'món quà'}${(gift?.count ?? 1) > 1 ? ' ×${gift!.count}' : ''}',
                    style: const TextStyle(fontSize: 12, color: DnkColors.textPrimary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      vipLevel: 8,
      fairyHighlight: false,
    );
  }

  Widget _voiceRow(BuildContext context) {
    final payload = VoicePayload.parse(message);
    if (payload == null) return _textRow(context);
    final playback = this.playback;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _nameButton(message.user?.displayName ?? ''),
          const SizedBox(height: 3),
          Opacity(
            opacity: message.pending ? 0.6 : 1,
            child: playback == null
                ? _wrap(
                    context,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.mic_rounded, size: 14, color: DnkColors.gold),
                        const SizedBox(width: 5),
                        Text(
                          'Tin nhắn thoại · ${(payload.durationMs / 1000).round()}s',
                          style: const TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                : LiveVoiceBubble(
                    message: message,
                    payload: payload,
                    playback: playback,
                    mine: myId != null && message.user?.id == myId,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _imageRow(BuildContext context) {
    final url = context.api.absoluteUrl(message.imageUrl);
    final heroTag = 'dnk-chat-photo-${message.id}';
    return _wrap(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _nameButton(message.user?.displayName ?? ''),
          const SizedBox(height: 4),
          DnkPress(
            scale: 0.94,
            onTap: url.isEmpty ? null : () => _preview(context, url, heroTag),
            child: Semantics(
              button: true,
              label: 'Xem ảnh trong phòng',
              child: Hero(
                tag: heroTag,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.35),
                    ),
                    boxShadow: DnkColors.softShadow,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Stack(
                      children: [
                        CachedNetworkImage(
                          imageUrl: url,
                          width: 140,
                          height: 140,
                          fit: BoxFit.cover,
                          memCacheWidth: 420,
                          fadeInDuration: const Duration(milliseconds: 220),
                          placeholder: (_, _) => const DnkShimmer(
                            height: 140,
                            width: 140,
                            radius: 13,
                          ),
                          errorWidget: (_, _, _) => Container(
                            width: 140,
                            height: 140,
                            color: DnkColors.surface3,
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.broken_image_rounded,
                                    color: DnkColors.textTertiary, size: 22),
                                SizedBox(height: 4),
                                Text(
                                  'ảnh không tải được',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    color: DnkColors.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Corner hint that the thumbnail opens full screen.
                        Positioned(
                          right: 5,
                          bottom: 5,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Icon(
                              Icons.open_in_full_rounded,
                              size: 10,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      opacity: message.pending ? 0.6 : 1,
    );
  }

  void _preview(BuildContext context, String url, String heroTag) {
    if (url.isEmpty) return;
    Haptics.tap();
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Đóng ảnh',
      barrierColor: Colors.black.withValues(alpha: 0.94),
      transitionDuration: DnkMotion.base,
      pageBuilder: (ctx, anim, sec) {
        return SafeArea(
          child: Stack(
            children: [
              // Pinch to zoom + double-tap to zoom, like every gallery app.
              Center(
                child: Hero(
                  tag: heroTag,
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4,
                    child: CachedNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.contain,
                      placeholder: (_, _) => const Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: DnkColors.gold,
                        ),
                      ),
                      errorWidget: (_, _, _) => const Icon(
                        Icons.broken_image_rounded,
                        color: DnkColors.textTertiary,
                        size: 42,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                bottom: 18,
                right: 16,
                child: Text(
                  message.user?.displayName ?? '',
                  style: const TextStyle(
                    fontSize: 12,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (ctx, anim, sec, child) {
        final t = Curves.easeOutCubic.transform(anim.value);
        return FadeTransition(
          opacity: anim,
          child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
        );
      },
    );
  }
}

/// Best-effort emoji for a gift code (the catalog is configurable server-side).
String giftEmoji(String code) {
  switch (code) {
    case 'hangnga':
      return '🌙';
    case 'mooncake':
      return '🥮';
    case 'lantern':
      return '🏮';
    case 'lotus':
      return '🪷';
    case 'peach':
      return '🍑';
    case 'star':
      return '⭐';
    default:
      return '🎁';
  }
}

/// Small helper the page wires to the quick-profile sheet.
void openUserFromChat(BuildContext context, User user, void Function(User) handler) => handler(user);

/// Lightweight animated fairy-dust ("bụi tiên") & soft sheen painter overlaid on
/// Live Radio chat bubbles. All visible chat rows share [SharedVipShimmerClock]
/// (one ticker for the entire room, zero per-row allocations).
class _FairyDustChatPainter extends CustomPainter {
  _FairyDustChatPainter({
    required this.clock,
    required this.seed,
    required this.vipLevel,
    required this.accent,
  }) : super(repaint: clock);

  final SharedVipShimmerClock? clock;
  final int seed;
  final int vipLevel;
  final Color accent;

  void _drawFourPointStar(Canvas canvas, Offset p, double r, Paint paint) {
    final path = Path()
      ..moveTo(p.dx, p.dy - r)
      ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
      ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 8 || size.height <= 6) return;
    final t = clock?.value ?? 0.3;
    final isSupreme = vipLevel >= 10;
    final isHighVip = vipLevel >= 6;
    final s = (seed.abs() % 97) / 97.0;

    // 1. Soft metallic sweeping light sheen across high-VIP & VIP 10 bubbles
    if (isSupreme || isHighVip) {
      final sweepX = ((t + s) % 1.0) * (size.width + 90) - 45;
      final sheenRect = Rect.fromLTWH(sweepX - 28, 0, 56, size.height);
      canvas.drawRect(
        sheenRect,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.transparent,
              accent.withValues(alpha: isSupreme ? 0.17 : 0.09),
              Colors.transparent,
            ],
          ).createShader(sheenRect),
      );
    }

    // 2. Drifting fairy-dust motes ("bụi tiên") + sparkling star glints
    final moteCount = isSupreme ? 9 : (isHighVip ? 6 : 4);
    final dustPaint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < moteCount; i++) {
      final phase = (t * (isSupreme ? 1.0 : 0.7) + s + i * 0.19) % 1.0;
      final xFrac = ((s * 0.7 + i * 0.27 + phase * 0.28) % 0.92) + 0.04;
      final yWave = math.sin(phase * math.pi * 2.0 + i * 1.4) * 0.28;
      final yFrac = (0.5 + yWave + ((i % 3) - 1) * 0.22).clamp(0.14, 0.86);
      final pt = Offset(size.width * xFrac, size.height * yFrac);
      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * math.pi * 4.0 + i));

      final Color moteColor;
      if (isSupreme) {
        moteColor = i % 3 == 0
            ? const Color(0xFFFFF8CC)
            : (i % 3 == 1 ? const Color(0xFFFFA0C8) : const Color(0xFF9DF2FF));
      } else if (isHighVip) {
        moteColor = i.isEven ? accent : const Color(0xFFFFF5CC);
      } else {
        moteColor = i.isEven ? const Color(0xFFFFE79B) : const Color(0xFFFFC7DE);
      }

      if (i % 3 == 0) {
        dustPaint.color = moteColor.withValues(alpha: (isSupreme ? 0.85 : 0.55) * twinkle);
        _drawFourPointStar(canvas, pt, isSupreme ? 2.8 : 2.1, dustPaint);
      } else {
        dustPaint.color = moteColor.withValues(alpha: (isSupreme ? 0.75 : 0.45) * twinkle);
        canvas.drawCircle(pt, isSupreme ? 1.35 : 1.0, dustPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FairyDustChatPainter old) =>
      old.vipLevel != vipLevel || old.seed != seed || old.clock != clock;
}
