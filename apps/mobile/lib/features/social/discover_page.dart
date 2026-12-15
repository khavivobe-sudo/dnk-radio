import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_motion.dart';
import '../../core/widgets/skeletons.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import '../profile/user_profile_page.dart';
import '../search/search_page.dart';
import 'activity_page.dart';
import 'communities_page.dart';
import 'community_feed_page.dart';
import 'trending_topics_rail.dart';
import 'community_api.dart';
import 'community_models.dart';
import 'ig_routes.dart';
import 'live_room_tile.dart';
import 'post_detail_page.dart';
import 'stream_scene.dart';
import 'suggested_user_card.dart';
import 'trending_hashtag_chip.dart';

/// The **Cộng đồng** tab — the app's front page of social life.
///
/// One pull-to-refresh scroll, top to bottom:
///  1. a live stat header (đang live · online · bài hôm nay);
///  2. activity shortcut (badge = unread notifications);
///  3. trending hashtags (horizontal chips with a delta arrow);
///  4. suggested people (horizontal portrait cards + follow inline);
///  5. live rooms right now (horizontal cards);
///  6. the most-loved posts of the week, as a 3-column photo grid;
///  7. a leaderboard strip + "xem tất cả".
///
/// Everything is real: one `/social/discover` call fills 1–6, the leaderboard
/// makes a second call, and a failure on either degrades gracefully (the page
/// still paints whatever it did get).
class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _parallax = ValueNotifier<double>(0);

  DiscoverPayload _payload = DiscoverPayload.empty;
  List<LovedUser> _loved = const [];
  bool _loading = true;
  Object? _error;
  int _seenFollowNonce = SocialEvents.instance.followNonce;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    SocialEvents.instance.addListener(_onSocialEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    SocialEvents.instance.removeListener(_onSocialEvent);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _parallax.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _parallax.value = (_scroll.position.pixels / 560).clamp(0.0, 2.2);
  }

  void _onSocialEvent() {
    if (SocialEvents.instance.followNonce == _seenFollowNonce) return;
    _seenFollowNonce = SocialEvents.instance.followNonce;
    if (mounted) _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final api = context.api;
    try {
      final payloadFuture = CommunityApi(api).discover(limit: 12);
      final lovedFuture = CommunityApi(api)
          .leaderboard(period: 'week', limit: 5)
          .catchError((_) => const <LovedUser>[]);
      final payload = await payloadFuture;
      final loved = await lovedFuture;
      if (!mounted) return;
      setState(() {
        _payload = payload;
        _loved = loved;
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

  void _openPost(Post post) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PostDetailPage(postId: post.id)),
    );
  }

  void _openUser(String userId) {
    if (userId.isEmpty) return;
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => UserProfilePage(userId: userId)),
    );
  }

  void _openActivity() {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ActivityPage()),
    );
  }

  void _openSearch() {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SearchPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final palette = DayPhaseScope.paletteOf(context);
    final me = context.watch<AuthState>().user;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: palette.ink,
      body: Stack(
        children: [
          Positioned.fill(child: NightRiverBackground(scroll: _parallax)),
          RefreshIndicator(
            color: palette.accent,
            backgroundColor: palette.surface2,
            strokeWidth: 2.2,
            displacement: 58,
            onRefresh: () => _load(silent: true),
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  toolbarHeight: 66,
                  backgroundColor: palette.ink.withValues(alpha: 0.62),
                  surfaceTintColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  elevation: 0,
                  titleSpacing: 18,
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Cộng đồng',
                        style: InkType.serif(21, color: StreamPalette.paper),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'nơi ngôi nhà đang sống',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9.5,
                          letterSpacing: 1.6,
                          color: StreamPalette.paperEdge.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    _DiscoverIconButton(
                      icon: Icons.search_rounded,
                      tooltip: 'Tìm người',
                      onTap: _openSearch,
                    ),
                    _DiscoverIconButton(
                      icon: Icons.notifications_none_rounded,
                      tooltip: 'Hoạt động',
                      badge: _payload.unreadNotifications,
                      onTap: _openActivity,
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
                if (me != null)
                  SliverToBoxAdapter(child: _ActivityShortcut(
                    unread: _payload.unreadNotifications,
                    onTap: _openActivity,
                  )),
                if (_loading)
                  const SliverToBoxAdapter(child: _DiscoverSkeleton())
                else if (_error != null && _payload == DiscoverPayload.empty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ErrorPane(error: _error!, onRetry: _load),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: _StatsHeader(stats: _payload.stats, me: me),
                  ),
                  // v3.9.0: the communities hub is a real destination, so it gets
                  // a prominent card *above* the hashtag rail rather than another
                  // chip in a list.
                  SliverToBoxAdapter(
                    child: _CommunitiesEntry(onTap: () => openCommunities(context)),
                  ),
                  // v3.9.0: trending topics — ranked tags with momentum and one
                  // sample post each. Additive: hidden when the backend has no
                  // data yet.
                  const SliverToBoxAdapter(child: TrendingTopicsRail()),
                  if (_payload.trendingHashtags.isNotEmpty)
                    SliverToBoxAdapter(child: _HashtagSection(items: _payload.trendingHashtags)),
                  if (me != null)
                    SliverToBoxAdapter(
                      child: _SuggestedSection(
                        users: _payload.suggestedUsers,
                        onOpen: _openUser,
                      ),
                    ),
                  if (_payload.activeRooms.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _LiveRoomsSection(rooms: _payload.activeRooms),
                    ),
                  if (_payload.topPosts.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _TopPostsSection(
                        posts: _payload.topPosts,
                        onOpen: _openPost,
                      ),
                    ),
                  if (_loved.isNotEmpty)
                    SliverToBoxAdapter(child: _LovedSection(entries: _loved)),
                  if (_payload.topPosts.isEmpty &&
                      _payload.activeRooms.isEmpty &&
                      _payload.trendingHashtags.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 20, 0, 0),
                        child: EmptyState(
                          icon: Icons.explore_outlined,
                          title: 'Cộng đồng đang ngủ',
                          message:
                              'Chưa có bài viết hay phòng live nào. Hãy là người thắp đèn đầu tiên.',
                          actionLabel: 'Tìm người để theo dõi',
                          onAction: _openSearch,
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: _FooterMark(posts: _payload.topPosts.length),
                  ),
                ],
                SliverToBoxAdapter(child: SizedBox(height: 34 + bottomInset)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// header / stats
// ===========================================================================

class _StatsHeader extends StatelessWidget {
  const _StatsHeader({required this.stats, this.me});

  final DiscoverStats stats;
  final User? me;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 5
        ? 'Đêm khuya'
        : hour < 11
        ? 'Chào buổi sáng'
        : hour < 14
        ? 'Chào buổi trưa'
        : hour < 18
        ? 'Chào buổi chiều'
        : 'Chào buổi tối';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (me != null)
            DnkRise(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  '$greeting, ${me!.displayName}',
                  style: InkType.serif(17, color: StreamPalette.paper),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DnkRadius.lg),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  StreamPalette.paper.withValues(alpha: 0.10),
                  StreamPalette.paper.withValues(alpha: 0.03),
                ],
              ),
              border: Border.all(
                color: StreamPalette.paperEdge.withValues(alpha: 0.32),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _StatCell(
                    value: stats.liveNow,
                    label: 'đang live',
                    icon: Icons.graphic_eq_rounded,
                    color: DnkColors.live,
                  ),
                ),
                _StatDivider(),
                Expanded(
                  child: _StatCell(
                    value: stats.onlineNow,
                    label: 'đang nghe',
                    icon: Icons.headphones_rounded,
                    color: DnkColors.jade,
                  ),
                ),
                _StatDivider(),
                Expanded(
                  child: _StatCell(
                    value: stats.postsToday,
                    label: 'bài hôm nay',
                    icon: Icons.edit_note_rounded,
                    color: DnkColors.gold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      color: StreamPalette.paperEdge.withValues(alpha: 0.28),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });

  final int value;
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DnkCounter(
              value: value,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: StreamPalette.paper,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9,
                letterSpacing: 0.2,
                color: StreamPalette.paperEdge.withValues(alpha: 0.92),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Entry card for the communities hub ("Nhóm cộng đồng").
///
/// Shown above the hashtag rail on Discover. It is a destination card, not a
/// chip: the icon cluster on the left and the surface itself make it read as a
/// place to go rather than a filter to apply.
class _CommunitiesEntry extends StatelessWidget {
  const _CommunitiesEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: PressableScale(
        onTap: onTap,
        scale: 0.985,
        haptic: false,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.94, end: 1),
          duration: reduce ? Duration.zero : DnkDurations.slow,
          curve: Curves.easeOutCubic,
          builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DnkRadius.md),
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  DnkColors.copper.withValues(alpha: 0.16),
                  DnkColors.surface.withValues(alpha: 0.72),
                ],
              ),
              border: Border.all(color: DnkColors.copper.withValues(alpha: 0.30)),
            ),
            child: Row(
              children: [
                // Three overlapping monogram circles: a group, drawn in code.
                SizedBox(
                  width: 46,
                  height: 30,
                  child: Stack(
                    children: [
                      for (var i = 0; i < 3; i += 1)
                        Positioned(
                          left: i * 9.0,
                          child: Container(
                            width: 27,
                            height: 27,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: [
                                DnkColors.gold,
                                DnkColors.jade,
                                DnkColors.lotus,
                              ][i].withValues(alpha: 0.72),
                              border: Border.all(
                                color: DnkColors.surface.withValues(alpha: 0.9),
                                width: 1.6,
                              ),
                            ),
                            child: Icon(
                              [
                                Icons.music_note_rounded,
                                Icons.forum_outlined,
                                Icons.mic_none_rounded,
                              ][i],
                              size: 12,
                              color: DnkColors.ink.withValues(alpha: 0.82),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Nhóm cộng đồng',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tham gia nhóm theo sở thích và xem bài viết riêng của nhóm',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: StreamPalette.paperEdge.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: DnkColors.gold.withValues(alpha: 0.9),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityShortcut extends StatelessWidget {
  const _ActivityShortcut({required this.unread, required this.onTap});
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 3, 16, 6),
      child: PressableScale(
        onTap: onTap,
        scale: 0.985,
        haptic: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            color: StreamPalette.ink.withValues(alpha: 0.72),
            border: Border.all(
              color: StreamPalette.firefly.withValues(alpha: 0.24),
            ),
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    Icons.favorite_border_rounded,
                    size: 17,
                    color: StreamPalette.firefly.withValues(alpha: 0.9),
                  ),
                  if (unread > 0)
                    Positioned(
                      right: -5,
                      top: -3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: DnkColors.heart,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          unread > 99 ? '99+' : '$unread',
                          style: const TextStyle(
                            fontSize: 7.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  unread > 0
                      ? 'Bạn có $unread hoạt động mới — xem ai vừa tương tác'
                      : 'Xem hoạt động của cộng đồng với bạn',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: StreamPalette.paper.withValues(alpha: 0.94),
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: StreamPalette.paperEdge.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// sections
// ===========================================================================

class _SectionTitle extends StatelessWidget {  const _SectionTitle({
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 12, 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: DnkColors.gold),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: InkType.serif(16, color: StreamPalette.paper),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10,
                        color: StreamPalette.paperEdge.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _HashtagSection extends StatelessWidget {
  const _HashtagSection({required this.items});

  final List<TrendingHashtag> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'Đang thịnh hành',
          subtitle: '24 giờ qua, theo từng con sóng',
          icon: Icons.local_fire_department_rounded,
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final tag = items[index];
              return FadeSlideIn(
                key: ValueKey<String>('tag-${tag.tag}'),
                index: index % 8,
                offset: 0.02,
                child: TrendingHashtagChip(
                  hashtag: tag,
                  rank: index + 1,
                  onTap: () => openHashtag(context, tag.tag),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SuggestedSection extends StatefulWidget {
  const _SuggestedSection({required this.users, required this.onOpen});

  final List<User> users;
  final ValueChanged<String> onOpen;

  @override
  State<_SuggestedSection> createState() => _SuggestedSectionState();
}

class _SuggestedSectionState extends State<_SuggestedSection> {
  late List<User> _users = widget.users;

  @override
  void didUpdateWidget(covariant _SuggestedSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.users != widget.users) _users = widget.users;
  }

  @override
  Widget build(BuildContext context) {
    if (_users.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle(
          title: 'Có thể bạn sẽ thích',
          subtitle: 'Những người đang giữ lửa cho ngôi nhà',
          icon: Icons.auto_awesome_rounded,
        ),
        SizedBox(
          height: SuggestedUserCard.height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _users.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final user = _users[index];
              return SizedBox(
                width: 148,
                child: SuggestedUserCard(
                  user: user,
                  onOpen: () => widget.onOpen(user.id),
                  onFollowed: () {
                    setState(
                      () => _users = _users
                          .where((item) => item.id != user.id)
                          .toList(),
                    );
                    showSnack(context, 'Đang theo dõi ${user.displayName}');
                  },
                  onFollowFailed: (error) => showSnack(
                    context,
                    error is ApiException
                        ? error.friendly
                        : 'Không theo dõi được, thử lại nhé.',
                    isError: true,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LiveRoomsSection extends StatelessWidget {
  const _LiveRoomsSection({required this.rooms});

  final List<Room> rooms;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'Phòng đang mở',
          subtitle: '${rooms.length} phòng đang phát sóng',
          icon: Icons.graphic_eq_rounded,
        ),
        SizedBox(
          height: LiveRoomTile.height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: rooms.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) => FadeSlideIn(
              key: ValueKey<String>('room-${rooms[index].id}'),
              index: index % 6,
              offset: 0.02,
              child: LiveRoomTile(room: rooms[index]),
            ),
          ),
        ),
      ],
    );
  }
}

class _TopPostsSection extends StatelessWidget {
  const _TopPostsSection({required this.posts, required this.onOpen});

  final List<Post> posts;
  final ValueChanged<Post> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'Bài được yêu nhất',
          subtitle: 'Tuần này, do cộng đồng chọn',
          icon: Icons.favorite_rounded,
          // v5.1.0 — opens the full ranked discovery grid, which pages through
          // every public media post rather than the top few this section shows.
          trailing: TextButton(
            onPressed: () {
              Haptics.tap();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CommunityFeedPage(),
                ),
              );
            },
            style: TextButton.styleFrom(
              foregroundColor: DnkColors.gold,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Xem tất cả'),
                SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 15),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 5,
              crossAxisSpacing: 5,
              childAspectRatio: 1,
            ),
            itemCount: posts.length,
            itemBuilder: (context, index) => _TopPostTile(
              post: posts[index],
              onTap: () => onOpen(posts[index]),
            ),
          ),
        ),
      ],
    );
  }
}

class _TopPostTile extends StatelessWidget {
  const _TopPostTile({required this.post, required this.onTap});

  final Post post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = post.imageUrls.isNotEmpty;
    return PressableScale(
      onTap: onTap,
      scale: 0.96,
      haptic: false,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DnkRadius.sm),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasImage)
              RemoteImage(url: post.imageUrls.first)
            else
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF2B2035), Color(0xFF140E1D)],
                  ),
                ),
                child: Text(
                  post.content.isEmpty ? '…' : post.content,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Playfair',
                    fontSize: 10,
                    height: 1.4,
                    color: Color(0xFFF1E4CB),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0x99000000)],
                  stops: [0.55, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 5,
              right: 5,
              bottom: 4,
              child: Row(
                children: [
                  const Icon(
                    Icons.favorite_rounded,
                    size: 9,
                    color: DnkColors.heart,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    formatCount(post.likeCount),
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  if (post.commentCount > 0) ...[
                    const Icon(
                      Icons.mode_comment_outlined,
                      size: 8,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      formatCount(post.commentCount),
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 8,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LovedSection extends StatelessWidget {
  const _LovedSection({required this.entries});

  final List<LovedUser> entries;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle(
          title: 'Được yêu nhiều nhất',
          subtitle: 'Bảng xếp hạng cảm xúc tuần này',
          icon: Icons.emoji_events_rounded,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (var i = 0; i < entries.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _LovedRow(entry: entries[i]),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LovedRow extends StatelessWidget {
  const _LovedRow({required this.entry});

  final LovedUser entry;

  @override
  Widget build(BuildContext context) {
    final medal = switch (entry.rank) {
      1 => const Color(0xFFF0CE8E),
      2 => const Color(0xFFCFE3F5),
      3 => const Color(0xFFC98A5A),
      _ => DnkColors.textTertiary,
    };
    return PressableScale(
      onTap: () {
        Haptics.tap();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => UserProfilePage(userId: entry.user.id),
          ),
        );
      },
      scale: 0.98,
      haptic: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          color: Colors.white.withValues(alpha: entry.rank <= 3 ? 0.07 : 0.04),
          border: Border.all(
            color: entry.rank <= 3
                ? medal.withValues(alpha: 0.38)
                : DnkColors.borderSoft,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: Text(
                '${entry.rank}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: medal,
                ),
              ),
            ),
            const SizedBox(width: 6),
            DnkAvatar(
              imageUrl: context.api.absoluteUrl(entry.user.avatarUrl),
              initials: entry.user.initials,
              size: 30,
              ring: entry.rank == 1,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                entry.user.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textPrimary,
                ),
              ),
            ),
            const Icon(
              Icons.favorite_rounded,
              size: 10,
              color: DnkColors.heart,
            ),
            const SizedBox(width: 3),
            Text(
              formatCount(entry.reactions),
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: DnkColors.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${entry.score}',
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: DnkColors.gold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FooterMark extends StatelessWidget {
  const _FooterMark({required this.posts});

  final int posts;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 26),
        const OrnamentDivider(width: 84, opacity: 0.26),
        const SizedBox(height: 10),
        Text(
          posts > 0 ? '— cộng đồng vẫn đang hát —' : '— sân khấu còn trống —',
          style: InkType.caption.copyWith(
            fontStyle: FontStyle.italic,
            color: StreamPalette.paperEdge.withValues(alpha: 0.75),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'D N K   R A D I O',
          style: InkType.caption.copyWith(
            fontSize: 8,
            letterSpacing: 2.4,
            color: StreamPalette.paperEdge.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// chrome
// ===========================================================================

class _DiscoverIconButton extends StatelessWidget {
  const _DiscoverIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.88,
      haptic: false,
      child: Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(icon, size: 21, color: StreamPalette.paper),
              if (badge > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: const BoxDecoration(
                      color: DnkColors.live,
                      borderRadius: BorderRadius.all(Radius.circular(6)),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: const TextStyle(
                        fontSize: 7.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscoverSkeleton extends StatelessWidget {
  const _DiscoverSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShimmerBox(height: 66, radius: DnkRadius.lg),
          const SizedBox(height: 20),
          const ShimmerBox(width: 120, height: 12),
          const SizedBox(height: 10),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, _) => const TrendingHashtagChipSkeleton(),
            ),
          ),
          const SizedBox(height: 22),
          const ShimmerBox(width: 150, height: 12),
          const SizedBox(height: 10),
          SizedBox(
            height: 188,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, _) => const SuggestedUserCardSkeleton(),
            ),
          ),
          const SizedBox(height: 22),
          const ShimmerBox(width: 130, height: 12),
          const SizedBox(height: 10),
          const SkeletonPhotoGrid(count: 6, spacing: 5),
        ],
      ),
    );
  }
}
