import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../profile/user_profile_page.dart';
import '../search/search_page.dart';

/// Followers / following list for any user.
///
/// Reached from the follower / following counters on both profile screens
/// (`/user/followers`, `/user/following`). Every row shows the real account and
/// a working follow pill; following someone here immediately refreshes the Home
/// “Đang phát sóng” rail through [SocialEvents].
class ConnectionsPage extends StatefulWidget {
  const ConnectionsPage({
    super.key,
    required this.userId,
    required this.followers,
  });

  /// The profile whose connections are listed.
  final String userId;

  /// `true` → followers of [userId]; `false` → accounts [userId] follows.
  final bool followers;

  @override
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  List<User> _users = const [];
  final Map<String, bool> _following = {};
  final Set<String> _busy = {};

  bool _loading = true;
  Object? _error;
  String? _meId;

  bool get _isMe => _meId != null && _meId == widget.userId;

  @override
  void initState() {
    super.initState();
    _meId = context.read<AuthState>().user?.id;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final users = widget.followers
          ? await context.api.followers(widget.userId)
          : await context.api.following(widget.userId);
      if (!mounted) return;
      setState(() {
        _users = users;
        _following.clear();
        for (final user in users) {
          // On my own “following” list every row is followed by definition;
          // otherwise trust the server flag when it is present.
          _following[user.id] =
              user.isFollowing || (!widget.followers && _isMe);
        }
        _loading = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _toggleFollow(User user) async {
    if (_busy.contains(user.id)) return;
    final next = !(_following[user.id] ?? false);
    Haptics.tap();
    setState(() {
      _following[user.id] = next;
      _busy.add(user.id);
    });
    try {
      if (next) {
        await context.api.follow(user.id);
      } else {
        await context.api.unfollow(user.id);
      }
      if (!mounted) return;
      SocialEvents.instance.followChanged();
      showSnack(
        context,
        next
            ? 'Đã theo dõi ${user.displayName}'
            : 'Đã bỏ theo dõi ${user.displayName}',
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _following[user.id] = !next);
      showSnack(context, error.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _busy.remove(user.id));
    }
  }

  Future<void> _openUser(User user) async {
    Haptics.tap();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => UserProfilePage(userId: user.id)),
    );
    if (!mounted) return;
    await _load(silent: true);
  }

  void _openExplore() {
    Haptics.tap();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: Text(widget.followers ? 'Người theo dõi' : 'Đang theo dõi'),
        actions: [
          if (!_loading && _error == null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.people_alt_outlined,
                      size: 15,
                      color: DnkColors.textTertiary,
                    ),
                    const SizedBox(width: 5),
                    CountUpText(
                      value: _users.length,
                      animate: false,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const SkeletonList(rows: 9, leadingSize: 46)
          : _error != null
          ? ErrorPane(error: _error!, onRetry: _load)
          : ArchRefresh(
              onRefresh: () => _load(silent: true),
              child: _users.isEmpty ? _emptyList() : _list(),
            ),
    );
  }

  Widget _emptyList() {
    final forFollowers = widget.followers;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      children: [
        const SizedBox(height: 48),
        EmptyState(
          icon: forFollowers
              ? Icons.people_outline_rounded
              : Icons.person_add_alt_1_outlined,
          title: forFollowers ? 'Chưa có người theo dõi' : 'Chưa theo dõi ai',
          message: forFollowers
              ? (_isMe
                    ? 'Khi ai đó theo dõi bạn, họ sẽ xuất hiện tại đây.'
                    : 'Người dùng này chưa có người theo dõi nào.')
              : (_isMe
                    ? 'Hãy khám phá và theo dõi những giọng ca bạn yêu thích — '
                          'họ sẽ xuất hiện trong mục “Đang phát sóng” ở Trang chủ khi mở phòng.'
                    : 'Người dùng này chưa theo dõi ai.'),
          actionLabel: forFollowers ? null : 'Khám phá',
          onAction: forFollowers ? null : _openExplore,
        ),
        const SizedBox(height: 12),
        const Center(child: AnimatedGoldHairline(width: 90)),
      ],
    );
  }

  Widget _list() {
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.only(top: 4, bottom: 28),
      itemCount: _users.length,
      separatorBuilder: (_, _) => const PremiumDivider(indent: 75),
      itemBuilder: (context, index) {
        final user = _users[index];
        final isSelf = user.id == _meId;
        return FadeSlideIn(
          index: index % 10,
          child: UserRow(
            user: user,
            subtitle: [
              '@${user.username}',
              if ((user.bio ?? '').trim().isNotEmpty) user.bio!.trim(),
            ].join(' · '),
            onTap: () => _openUser(user),
            trailing: isSelf
                ? const _SelfTag()
                : _FollowPill(
                    following: _following[user.id] ?? false,
                    busy: _busy.contains(user.id),
                    onTap: () => _toggleFollow(user),
                  ),
          ),
        );
      },
    );
  }
}

class _SelfTag extends StatelessWidget {
  const _SelfTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: DnkColors.surface3,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: const Text(
        'Bạn',
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: DnkColors.textTertiary,
        ),
      ),
    );
  }
}

/// Compact follow / unfollow pill with a busy state.
class _FollowPill extends StatelessWidget {
  const _FollowPill({
    required this.following,
    required this.busy,
    required this.onTap,
  });

  final bool following;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: busy ? null : onTap,
      haptic: false,
      scale: 0.95,
      child: AnimatedContainer(
        duration: DnkDurations.fast,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          gradient: following ? null : DnkColors.goldGradient,
          color: following ? DnkColors.surface2 : null,
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(
            color: following ? DnkColors.border : DnkColors.goldBright,
          ),
        ),
        child: Center(
          child: busy
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      following ? DnkColors.gold : DnkColors.textOnGold,
                    ),
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      following ? Icons.check_rounded : Icons.add_rounded,
                      size: 14,
                      color: following
                          ? DnkColors.textSecondary
                          : DnkColors.textOnGold,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      following ? 'Đang theo dõi' : 'Theo dõi',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: following
                            ? DnkColors.textSecondary
                            : DnkColors.textOnGold,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
