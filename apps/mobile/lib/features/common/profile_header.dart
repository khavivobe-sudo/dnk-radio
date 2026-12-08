import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../profile/reading_girl_scene.dart';
import 'motion.dart';
import 'ui.dart';

/// Shared framed cover + overlapping avatar header for other users' profile screens.
/// When a user has not uploaded a custom cover photo, displays the living
/// [ReadingGirlScene] (Vietnamese beauty reading under an ancient tree in a
/// golden wildflower meadow with fluttering butterflies & wind-swept hair).
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.user,
    this.trailing,
    this.showLiveRing = true,
    this.pinned = false,
  });

  final User user;
  final Widget? trailing;
  final bool showLiveRing;
  final bool pinned;

  /// True when the badge should be drawn.
  ///
  /// The DTO that built this header may be minutes old (a profile opened from a
  /// cached list, a DM header), so the shared registry has the final say: a user
  /// whose stream just ended loses the badge immediately instead of keeping a
  /// stale "ĐANG LIVE" until the screen is reopened.
  bool get _live => LivePresence.instance.isUserLive(user.id, hintRoomId: user.liveRoomId);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LivePresence.instance,
      builder: (context, _) => _buildHeader(context),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final hasCover = (user.coverUrl ?? '').trim().isNotEmpty;
    const coverHeight = 224.0;
    return SizedBox(
      height: 256,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 4,
            left: 12,
            right: 12,
            height: coverHeight,
            child: AnimatedGradientBorder(
              borderRadius: BorderRadius.circular(24),
              strokeWidth: 1.15,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(23),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasCover)
                      pinned
                          ? RemoteImage(url: context.api.absoluteUrl(user.coverUrl))
                          : ClipRect(
                              child: ScrollParallax(
                                factor: 0.22,
                                maxOffset: 22,
                                child: Transform.scale(
                                  scale: 1.12,
                                  child: RemoteImage(
                                    url: context.api.absoluteUrl(user.coverUrl),
                                  ),
                                ),
                              ),
                            )
                    else
                      const ReadingGirlScene(height: coverHeight),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x0A000000), Color(0x9E08060A)],
                          stops: [0.58, 1.0],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      top: 10,
                      child: Row(
                        children: [
                          if (_live) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.46),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: DnkColors.live.withValues(alpha: 0.55)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  LiveDot(size: 6),
                                  SizedBox(width: 6),
                                  Text(
                                    'ĐANG LIVE',
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.1,
                                      color: DnkColors.live,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
                            decoration: BoxDecoration(
                              gradient: user.vipTier >= 10
                                  ? const LinearGradient(
                                      colors: [Color(0xE83C1826), Color(0xE824112B)],
                                    )
                                  : null,
                              color: user.vipTier >= 10 ? null : Colors.black.withValues(alpha: 0.34),
                              borderRadius: BorderRadius.circular(999),
                              border: user.vipTier >= 10
                                  ? Border.all(
                                      color: const Color(0xFFFFE492).withValues(alpha: 0.85),
                                      width: 0.9,
                                    )
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (user.vipTier >= 10) ...[
                                  const Icon(
                                    Icons.workspace_premium_rounded,
                                    size: 11,
                                    color: Color(0xFFFFEB9E),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  user.vipTier >= 10
                                      ? 'VIP 10 CHÍ TÔN'
                                      : (user.vipTier > 0
                                          ? 'DNK VIP ${user.vipTier}'
                                          : 'THÀNH VIÊN DNK'),
                                  style: TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.2,
                                    color: user.vipTier >= 10
                                        ? const Color(0xFFFFF1BA)
                                        : DnkColors.goldBright.withValues(alpha: 0.88),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: user.vipTier >= 7 ? 14 : 22,
            bottom: user.vipTier >= 7 ? -2 : 4,
            child: Semantics(
              button: true,
              label: 'Xem ảnh đại diện của ${user.displayName}',
              child: GestureDetector(
                key: ValueKey<String>('profile-avatar-tap-${user.id}'),
                onTap: () => showAvatarViewer(
                  context,
                  imageUrl: context.api.absoluteUrl(user.avatarUrl),
                  displayName: user.displayName,
                  initials: user.initials,
                ),
                child: VipSupremeAura(
                  vipTier: user.vipTier,
                  size: 82,
                  child: Container(
                    padding: const EdgeInsets.all(3.0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: user.vipTier >= 10
                          ? const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFFFFF4BD),
                                Color(0xFFFFBE38),
                                Color(0xFFFF6698),
                                Color(0xFFFFE580),
                              ],
                            )
                          : DnkColors.goldGradient,
                      boxShadow: [
                        BoxShadow(
                          color: (user.vipTier >= 10
                                  ? const Color(0xFFFFC846)
                                  : DnkColors.gold)
                              .withValues(alpha: user.vipTier >= 10 ? 0.48 : 0.32),
                          blurRadius: user.vipTier >= 10 ? 18 : 16,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: DnkAvatar(
                      imageUrl: context.api.absoluteUrl(user.avatarUrl),
                      initials: user.initials,
                      size: 76,
                      live: _live && showLiveRing,
                      borderColor: DnkColors.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 20,
            bottom: 8,
            child: trailing ?? const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Compact gold outline pill used as a header action.
class HeaderActionPill extends StatelessWidget {
  const HeaderActionPill({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: DnkColors.surface2.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(DnkRadius.pill),
      child: InkWell(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.pill),
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: DnkColors.goldBright),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.goldBright,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
