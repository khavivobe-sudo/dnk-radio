import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../profile/user_profile_page.dart';
import 'community_api.dart';
import 'suggested_user_card.dart';

/// Horizontal rail of people worth following.
///
/// Loads on first paint (only when signed in — the endpoint is auth-gated),
/// follows inline without leaving the page, and drops a followed user out of
/// the rail immediately so the list keeps moving. [SocialEvents.followNonce] is
/// bumped on every follow/unfollow so the Home + Discover rails stay in sync.
class SuggestedUsersRail extends StatefulWidget {
  const SuggestedUsersRail({
    super.key,
    this.title = 'Có thể bạn sẽ thích',
    this.subtitle,
    this.limit = 10,
    this.cardWidth = 148,
    this.showHeader = true,
    this.onSeeAll,
    this.onFollowStateChanged,
    this.padding = const EdgeInsets.fromLTRB(0, 0, 0, 0),
  });

  final String title;
  final String? subtitle;
  final int limit;
  final double cardWidth;
  final bool showHeader;

  /// Rendered as a "Xem tất cả" text button when provided.
  final VoidCallback? onSeeAll;

  /// Fired whenever a follow succeeds (parent lists can refresh counters).
  final ValueChanged<User>? onFollowStateChanged;

  final EdgeInsetsGeometry padding;

  @override
  State<SuggestedUsersRail> createState() => _SuggestedUsersRailState();
}

class _SuggestedUsersRailState extends State<SuggestedUsersRail> {
  List<User> _users = const [];
  bool _loading = true;
  Object? _error;
  int _seenNonce = SocialEvents.instance.followNonce;

  @override
  void initState() {
    super.initState();
    SocialEvents.instance.addListener(_onSocialEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    SocialEvents.instance.removeListener(_onSocialEvent);
    super.dispose();
  }

  void _onSocialEvent() {
    // Someone followed/unfollowed elsewhere: our cached list may be stale.
    if (SocialEvents.instance.followNonce == _seenNonce) return;
    _seenNonce = SocialEvents.instance.followNonce;
    if (!mounted) return;
    _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    final signedIn = context.read<AuthState>().user != null;
    if (!signedIn) {
      setState(() {
        _loading = false;
        _users = const [];
        _error = null;
      });
      return;
    }
    if (!silent) setState(() => _loading = true);
    try {
      final users = await CommunityApi(context.api).suggestedUsers(
        limit: widget.limit,
      );
      if (!mounted) return;
      setState(() {
        _users = users;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _remove(User user) {
    setState(() => _users = _users.where((item) => item.id != user.id).toList());
  }

  void _open(User user) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfilePage(userId: user.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = context.watch<AuthState>().user != null;
    if (!signedIn) return const SizedBox.shrink();
    if (!_loading && _error == null && _users.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.md, DnkSpacing.sm),
              child: Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 15,
                    color: DnkColors.gold,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        if (widget.subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              widget.subtitle!,
                              style: const TextStyle(
                                fontSize: 11,
                                color: DnkColors.textTertiary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.onSeeAll != null)
                    PressableScale(
                      onTap: widget.onSeeAll,
                      scale: 0.94,
                      haptic: false,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Text(
                          'Xem tất cả',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.gold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(
            height: SuggestedUserCard.height,
            child: _loading
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
                    itemCount: 3,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, _) => const SuggestedUserCardSkeleton(),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
                    itemCount: _users.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final user = _users[index];
                      return FadeSlideIn(
                        key: ValueKey<String>('suggested-${user.id}'),
                        index: index % 8,
                        offset: 0.02,
                        child: SizedBox(
                          width: widget.cardWidth,
                          child: SuggestedUserCard(
                            user: user,
                            onOpen: () => _open(user),
                            onFollowed: () {
                              _remove(user);
                              widget.onFollowStateChanged?.call(user);
                              showSnack(
                                context,
                                'Đang theo dõi ${user.displayName}',
                              );
                            },
                            onFollowFailed: (error) => showSnack(
                              context,
                              error is ApiException
                                  ? error.friendly
                                  : 'Không theo dõi được, thử lại nhé.',
                              isError: true,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Compact vertical list of suggestions, used by the "Khám phá" page and the
/// empty feed state (where a rail would be awkward).
class SuggestedUsersList extends StatelessWidget {
  const SuggestedUsersList({
    super.key,
    required this.users,
    this.onFollowed,
    this.dense = false,
  });

  final List<User> users;
  final ValueChanged<User>? onFollowed;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final user in users)
          Padding(
            padding: EdgeInsets.only(bottom: dense ? 6 : 10),
            child: SuggestedUserRow(
              user: user,
              onFollowed: onFollowed,
            ),
          ),
      ],
    );
  }
}
