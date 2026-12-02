import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';

/// Follow button with three visual states (follow / following / busy).
///
/// Every consumer of the suggestion surfaces (rail card, compact row, empty
/// feed state) shares this one button so the follow affordance never drifts.
/// It is optimistic: the label flips instantly and reverts on failure.
class FollowPill extends StatefulWidget {
  const FollowPill({
    super.key,
    required this.user,
    this.onChanged,
    this.onError,
    this.compact = false,
    this.initialFollowing = false,
  });

  final User user;

  /// Fired with the *new* following state after the server confirms.
  final ValueChanged<bool>? onChanged;
  final ValueChanged<Object>? onError;
  final bool compact;
  final bool initialFollowing;

  @override
  State<FollowPill> createState() => _FollowPillState();
}

class _FollowPillState extends State<FollowPill> {
  late bool _following = widget.initialFollowing || widget.user.isFollowing;
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    Haptics.tap();
    final next = !_following;
    setState(() {
      _following = next;
      _busy = true;
    });
    try {
      if (next) {
        await context.api.follow(widget.user.id);
      } else {
        await context.api.unfollow(widget.user.id);
      }
      if (!mounted) return;
      SocialEvents.instance.followChanged();
      widget.onChanged?.call(next);
    } catch (error) {
      if (!mounted) return;
      setState(() => _following = !next);
      widget.onError?.call(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.compact ? 28.0 : 32.0;
    final radius = BorderRadius.circular(DnkRadius.pill);
    return PressableScale(
      onTap: _busy ? null : _toggle,
      scale: 0.94,
      haptic: false,
      child: Semantics(
        button: true,
        selected: _following,
        label: _following ? 'Bỏ theo dõi' : 'Theo dõi',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          height: height,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 14),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: _following ? null : DnkColors.goldSheen,
            color: _following ? Colors.transparent : null,
            border: Border.all(
              color: _following
                  ? DnkColors.gold.withValues(alpha: 0.55)
                  : DnkColors.goldDeep,
            ),
          ),
          child: Center(
            child: _busy
                ? SizedBox(
                    width: height * 0.42,
                    height: height * 0.42,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _following ? DnkColors.gold : DnkColors.textOnGold,
                      ),
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _following
                            ? Icons.check_rounded
                            : Icons.person_add_alt_1_rounded,
                        size: widget.compact ? 12 : 13,
                        color: _following
                            ? DnkColors.gold
                            : DnkColors.textOnGold,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _following ? 'Đang theo dõi' : 'Theo dõi',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: widget.compact ? 10 : 11,
                          fontWeight: FontWeight.w700,
                          color: _following
                              ? DnkColors.gold
                              : DnkColors.textOnGold,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Portrait card for the horizontal suggestion rail.
///
/// Avatar ring, name, `@username`, a one-line bio and the follow pill — plus a
/// tiny "đang live" dot when the person is broadcasting right now.
class SuggestedUserCard extends StatefulWidget {
  const SuggestedUserCard({
    super.key,
    required this.user,
    this.onOpen,
    this.onFollowed,
    this.onFollowFailed,
  });

  static const double height = 208;

  final User user;
  final VoidCallback? onOpen;
  final VoidCallback? onFollowed;
  final ValueChanged<Object>? onFollowFailed;

  @override
  State<SuggestedUserCard> createState() => _SuggestedUserCardState();
}

class _SuggestedUserCardState extends State<SuggestedUserCard> {
  bool _following = false;

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    return PressableScale(
      onTap: widget.onOpen,
      scale: 0.975,
      haptic: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x14FFFFFF), Color(0x00FFFFFF)],
          ),
          color: DnkColors.surface2,
          border: Border.all(
            color: user.isLive
                ? DnkColors.live.withValues(alpha: 0.42)
                : DnkColors.borderSoft,
          ),
          boxShadow: user.isLive
              ? [
                  BoxShadow(
                    color: DnkColors.live.withValues(alpha: 0.12),
                    blurRadius: 16,
                    spreadRadius: 0.5,
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                DnkAvatar(
                  imageUrl: context.api.absoluteUrl(user.avatarUrl),
                  initials: user.initials,
                  size: 54,
                  ring: true,
                  live: user.isLive,
                ),
                if (user.vipTier > 0)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: DnkColors.goldGradient,
                      ),
                      child: Text(
                        'VIP${user.vipTier}',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 7.5,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                if (user.isAdmin) ...[
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.verified_rounded,
                    size: 12,
                    color: DnkColors.gold,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '@${user.username}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.5,
                color: DnkColors.textTertiary,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              child: Text(
                (user.bio ?? '').trim().isEmpty
                    ? '${formatFollowers(user.followerCount)} người theo dõi'
                    : user.bio!.trim(),
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  height: 1.35,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FollowPill(
              user: user,
              compact: true,
              initialFollowing: _following,
              onChanged: (nowFollowing) {
                setState(() => _following = nowFollowing);
                if (nowFollowing) widget.onFollowed?.call();
              },
              onError: widget.onFollowFailed,
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-width row variant (empty feed state, "gợi ý" sheet).
class SuggestedUserRow extends StatelessWidget {
  const SuggestedUserRow({
    super.key,
    required this.user,
    this.onFollowed,
    this.onOpen,
  });

  final User user;
  final ValueChanged<User>? onFollowed;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        color: DnkColors.surface2,
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          DnkAvatar(
            imageUrl: context.api.absoluteUrl(user.avatarUrl),
            initials: user.initials,
            size: 38,
            live: user.isLive,
            onTap: onOpen,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: onOpen,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@${user.username} · ${formatFollowers(user.followerCount)} theo dõi',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          FollowPill(
            user: user,
            compact: true,
            onChanged: (following) {
              if (following) onFollowed?.call(user);
            },
            onError: (error) => showSnack(
              context,
              error is ApiException
                  ? error.friendly
                  : 'Không theo dõi được, thử lại nhé.',
              isError: true,
            ),
          ),
        ],
      ),
    );
  }
}

String formatFollowers(int count) {
  if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
  if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
  return '$count';
}

/// Skeleton twin of [SuggestedUserCard].
class SuggestedUserCardSkeleton extends StatelessWidget {
  const SuggestedUserCardSkeleton({super.key, this.width = 148});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        color: DnkColors.surface2,
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ShimmerBox(width: 54, height: 54, radius: 27),
          SizedBox(height: 10),
          ShimmerBox(width: 84, height: 10),
          SizedBox(height: 6),
          ShimmerBox(width: 60, height: 8),
          SizedBox(height: 10),
          ShimmerBox(width: 100, height: 22, radius: 999),
        ],
      ),
    );
  }
}
