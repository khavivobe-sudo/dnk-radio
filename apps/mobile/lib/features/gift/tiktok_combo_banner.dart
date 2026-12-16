/// TikTokComboBanner — left-side stack of frosted pills (max 2 slots).
library;

import 'package:flutter/material.dart';

import '../../core/widgets/common.dart';
import 'auto_alpha_icon.dart';
import 'gift_combo.dart';
import 'gift_config.dart';
import 'gift_coordinator.dart';

Color giftGlowColor(String giftId) => switch (giftId) {
      kGiftFlower => const Color(0xFFFF7EB6),
      kGiftBicycle => const Color(0xFF4FD8C4),
      kGiftForeverTogether => const Color(0xFFFFA8CC),
      kGiftFireworks => const Color(0xFFFFA24A),
      kGiftRaindrop => const Color(0xFF66D8FF),
      kGiftPhinCoffee => const Color(0xFFFFB45C),
      kGiftDewRose => const Color(0xFFFF5C94),
      kGiftFireflyLamp => const Color(0xFFC4FF66),
      kGiftMusicBox => const Color(0xFFFFCA74),
      kGiftRainUmbrella => const Color(0xFF8CD6FF),
      kGiftPaperCrane => const Color(0xFFFFA4D0),
      kGiftHoianLantern => const Color(0xFFFF865C),
      kGiftDalatFireflies => const Color(0xFF84FFCC),
      kGiftDongsonDrum => const Color(0xFFFFCC58),
      kGiftBiolumCamp => const Color(0xFF56ECFF),
      kGiftCloudTrain => const Color(0xFFD69BFF),
      kGiftCountryside => const Color(0xFF8FD460),
      kGiftAuroraSymphony => const Color(0xFF68FFCE),
      kGiftGalaxyWedding => const Color(0xFFFFA8E4),
      kGiftMeteorVip => const Color(0xFFFFD34E),
      _ => const Color(0xFFFFD27A),
    };

class TikTokComboBanner extends StatelessWidget {
  const TikTokComboBanner({super.key, required this.coordinator});

  final GiftCoordinator coordinator;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<List<GiftBannerSlot>>(
        valueListenable: coordinator.slots,
        builder: (context, slots, _) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < kMaxConcurrentToastSlots; i++)
                _SlotCell(slot: i < slots.length ? slots[i] : null),
            ],
          );
        },
      ),
    );
  }
}

class _SlotCell extends StatelessWidget {
  const _SlotCell({required this.slot});
  final GiftBannerSlot? slot;

  @override
  Widget build(BuildContext context) {
    final s = slot;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(-1.1, 0), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      child: s == null
          ? const SizedBox(key: ValueKey('empty'), height: 46, width: 1)
          : ComboPill(key: ValueKey(s.comboKey), slot: s),
    );
  }
}

/// One frosted pill: [avatar] name · "Tặng receiver" · icon · x{n}.
class ComboPill extends StatelessWidget {
  const ComboPill({super.key, required this.slot});
  final GiftBannerSlot slot;

  @override
  Widget build(BuildContext context) {
    final e = slot.event;
    final glow = giftGlowColor(e.gift.code);
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9999),
            boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.38), blurRadius: 14, spreadRadius: 0.4)],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9999),
            child: Container(
              height: 46,
              padding: const EdgeInsets.fromLTRB(4, 3, 12, 3),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    const Color(0xEB151226),
                    Color.lerp(const Color(0xEB151226), glow, 0.16)!,
                    const Color(0xDE10121E),
                  ],
                ),
                borderRadius: BorderRadius.circular(9999),
                border: Border.all(color: glow.withValues(alpha: 0.62)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DnkAvatar(imageUrl: e.sender.avatarUrl, initials: e.sender.initials, size: 38),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.sender.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.1),
                        ),
                        Text(
                          slot.count >= 520
                              ? '✨ TIẾN HÓA x520 · ${e.receiver.displayName}'
                              : slot.count >= 99
                                  ? '🌸 BÃO QUÀ x99 · ${e.receiver.displayName}'
                                  : slot.count >= 9
                                      ? '⚡ COMBO · Tặng ${e.receiver.displayName}'
                                      : 'Tặng ${e.receiver.displayName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: slot.count >= 99
                                ? glow
                                : Colors.white.withValues(alpha: 0.78),
                            fontSize: 10.5,
                            fontWeight: slot.count >= 9 ? FontWeight.w700 : FontWeight.w400,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AutoAlphaIcon(giftId: e.gift.code, size: 30),
                  const SizedBox(width: 6),
                  BounceCount(count: slot.count, version: slot.version, color: glow),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated `x{n}` that bounces (elastic) whenever it changes.
class BounceCount extends StatefulWidget {
  const BounceCount({super.key, required this.count, this.version = 0, this.color = const Color(0xFFFFD27A)});
  final int count;
  final int version;
  final Color color;

  @override
  State<BounceCount> createState() => _BounceCountState();
}

class _BounceCountState extends State<BounceCount> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520))..forward();

  @override
  void didUpdateWidget(BounceCount old) {
    super.didUpdateWidget(old);
    if (old.count != widget.count || old.version != widget.version) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        child: Text(
          'x${widget.count}',
          style: TextStyle(
            color: widget.color,
            fontSize: 22,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            height: 1,
            shadows: [Shadow(color: widget.color.withValues(alpha: 0.7), blurRadius: 10)],
          ),
        ),
        builder: (_, textChild) {
          final s = 0.55 + 0.45 * Curves.elasticOut.transform(_c.value);
          return Transform.scale(
            scale: s,
            child: textChild,
          );
        },
      ),
    );
  }
}
