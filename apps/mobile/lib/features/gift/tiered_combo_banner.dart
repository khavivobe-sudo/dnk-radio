import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'gift_icons.dart';
import 'gift_safe_zone.dart';

/// TikTok LIVE / Bigo Live horizontal sliding Combo Banner stack for Small-Tier gifts.
///
/// Positioned strictly inside the upper Safe Zone (`top: 13%`, `left: 4%`, `right: 14%`)
/// so it NEVER obscures the DJ header (`0..12%`), live chat (`66..100%`), or right
/// floating hearts column (`88..100%`).
class TieredComboBannerStack extends StatelessWidget {
  const TieredComboBannerStack({
    super.key,
    required this.entries,
  });

  final List<SmallComboBannerEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final size = MediaQuery.sizeOf(context);
    final safe = LivestreamSafeZone.rectFor(size);

    return Positioned(
      top: safe.top + 8,
      left: safe.left,
      right: size.width - safe.right,
      child: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ComboBannerPill(
                  key: ValueKey<String>('combo-${entry.comboKey}'),
                  entry: entry,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ComboBannerPill extends StatelessWidget {
  const _ComboBannerPill({super.key, required this.entry});

  final SmallComboBannerEntry entry;

  @override
  Widget build(BuildContext context) {
    final sender = entry.event.sender;
    final gift = entry.event.gift;
    final initials = sender.displayName.trim().isEmpty
        ? '?'
        : sender.displayName.trim().characters.first.toUpperCase();

    return AnimatedSlide(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      offset: Offset.zero,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(
                  colors: [
                    const Color(0xDD271447),
                    const Color(0xCC4A1E6B),
                    const Color(0xAA160C28),
                  ],
                ),
                border: Border.all(
                  color: DnkColors.goldBright.withValues(alpha: 0.65),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF4D9E).withValues(alpha: 0.28),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: const Color(0xFF5D2D96),
                    backgroundImage: (sender.avatarUrl != null && sender.avatarUrl!.isNotEmpty)
                        ? NetworkImage(sender.avatarUrl!)
                        : null,
                    child: (sender.avatarUrl == null || sender.avatarUrl!.isEmpty)
                        ? Text(
                            initials,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sender.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          'tặng ${gift.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFFFE5A8),
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GiftIcon(code: gift.code, emoji: gift.emoji, size: 28, glow: true),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          TweenAnimationBuilder<double>(
            key: ValueKey<int>(entry.pulseGeneration),
            tween: Tween<double>(begin: 1.42, end: 1.0),
            duration: const Duration(milliseconds: 260),
            curve: Curves.elasticOut,
            builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFF8D6), Color(0xFFFFD048), Color(0xFFFF6E40)],
              ).createShader(rect),
              child: Text(
                '×${entry.count}',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  letterSpacing: 0.4,
                  color: Colors.white,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
