import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import 'motion.dart';
import 'ui.dart';

/// Shared arched cover + overlapping avatar header for profile screens.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.user,
    this.trailing,
    this.showLiveRing = true,
  });

  final User user;
  final Widget? trailing;
  final bool showLiveRing;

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
    return SizedBox(
      height: 216,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 4,
            left: 12,
            right: 12,
            height: 178,
            child: AnimatedGradientBorder(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(104),
                topRight: Radius.circular(104),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              strokeWidth: 1.2,
              child: ArchedPanel(
                archRadius: 104,
                bottomRadius: 16,
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.22),
                ),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [DnkColors.surface3, DnkColors.surface2],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRect(
                      child: ScrollParallax(
                        factor: 0.22,
                        maxOffset: 22,
                        child: Transform.scale(
                          scale: 1.12,
                          child: RemoteImage(url: user.coverUrl),
                        ),
                      ),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x33000000), Color(0xCC08060A)],
                          stops: [0.35, 1.0],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: Row(
                        children: [
                          if (_live) ...[
                            const LiveDot(size: 6),
                            const SizedBox(width: 6),
                            const Text(
                              'ĐANG LIVE',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                color: DnkColors.live,
                              ),
                            ),
                          ],
                          const Spacer(),
                          Text(
                            'THÀNH VIÊN DNK',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.8,
                              color: DnkColors.textTertiary.withValues(
                                alpha: 0.8,
                              ),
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
            left: 24,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.all(3.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: DnkColors.goldGradient,
                boxShadow: [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.3),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: DnkAvatar(
                imageUrl: context.api.absoluteUrl(user.avatarUrl),
                initials: user.initials,
                size: 84,
                live: _live && showLiveRing,
                borderColor: DnkColors.ink,
              ),
            ),
          ),
          Positioned(
            right: 18,
            bottom: 16,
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
