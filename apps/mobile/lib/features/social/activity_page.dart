import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/skeletons.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import '../profile/user_profile_page.dart';
import 'community_api.dart';
import 'community_models.dart';
import 'post_detail_page.dart';

/// “Hoạt động” — everything the community did *to me*, newest first.
///
/// Backed by `GET /social/activity`: new followers, six-emoji reactions on my
/// posts, comments and replies, gifts I received, and mentions. Each row taps
/// through to the right destination (profile / post / live room), and the list
/// pages with the server cursor.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  final ScrollController _scroll = ScrollController();
  final List<ActivityItem> _items = [];
  final Map<String, bool> _followOverrides = <String, bool>{};
  final Set<String> _followBusy = <String>{};

  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels > pos.maxScrollExtent - 380 && _hasMore && !_loadingMore) {
      _loadMore();
    }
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
      final page = await CommunityApi(context.api).activity(limit: 20);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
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

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await CommunityApi(
        context.api,
      ).activity(cursor: _cursor, limit: 20);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _toggleFollowBack(String userId, bool currentlyFollowing) async {
    if (userId.isEmpty || _followBusy.contains(userId)) return;
    Haptics.tap();
    final next = !currentlyFollowing;
    setState(() {
      _followBusy.add(userId);
      _followOverrides[userId] = next;
    });
    try {
      if (next) {
        await context.api.follow(userId);
      } else {
        await context.api.unfollow(userId);
      }
      SocialEvents.instance.followChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _followOverrides[userId] = currentlyFollowing);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _followOverrides[userId] = currentlyFollowing);
    } finally {
      if (mounted) setState(() => _followBusy.remove(userId));
    }
  }

  void _open(ActivityItem item) {
    Haptics.tap();
    final actor = item.actor;
    if (item.hasPost) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PostDetailPage(postId: item.postId!),
        ),
      );
      return;
    }
    if (item.hasRoom) {
      Navigator.of(context).pushNamed(
        Routes.liveRoom,
        arguments: LiveRoomArgs(roomId: item.roomId!),
      );
      return;
    }
    if (actor != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UserProfilePage(userId: actor.id),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final signedIn = context.watch<AuthState>().user != null;

    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        backgroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
            color: DnkColors.textSecondary,
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text(
              'Hoạt động',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            Text(
              'những gì cộng đồng dành cho bạn',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.5,
                letterSpacing: 0.4,
                color: DnkColors.textTertiary,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: () {
              Haptics.tap();
              _load(silent: true);
            },
            icon: const Icon(
              Icons.refresh_rounded,
              size: 20,
              color: DnkColors.textTertiary,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: !signedIn
          ? const EmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'Cần đăng nhập',
              message: 'Đăng nhập để xem ai vừa tương tác với bạn.',
            )
          : RefreshIndicator(
              color: palette.accent,
              backgroundColor: palette.surface2,
              onRefresh: () => _load(silent: true),
              child: _loading
                  ? const SkeletonList(rows: 8, leadingSize: 40)
                  : _error != null && _items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * 0.6,
                          child: ErrorPane(error: _error!, onRetry: _load),
                        ),
                      ],
                    )
                  : _items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * 0.32,
                        ),
                        const EmptyState(
                          icon: Icons.favorite_border_rounded,
                          title: 'Chưa có hoạt động nào',
                          message:
                              'Khi ai đó theo dõi, thả cảm xúc hay bình luận về bài của bạn, câu chuyện sẽ xuất hiện ở đây.',
                          compact: true,
                        ),
                      ],
                    )
                  : ListView.builder(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
                      itemCount: _items.length + (_hasMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= _items.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Center(
                              child: _loadingMore
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: DnkColors.gold,
                                      ),
                                    )
                                  : TextButton(
                                      onPressed: _loadMore,
                                      child: const Text(
                                        'Xem thêm hoạt động',
                                        style: TextStyle(
                                          color: DnkColors.gold,
                                        ),
                                      ),
                                    ),
                            ),
                          );
                        }
                        final item = _items[index];
                        final actor = item.actor;
                        final myId = context.read<AuthState>().user?.id;
                        final showFollowBack =
                            item.kind == 'follow' &&
                            actor != null &&
                            actor.id.isNotEmpty &&
                            actor.id != myId &&
                            (!actor.isFollowing ||
                                _followOverrides.containsKey(actor.id));
                        final isFollowingActor = actor == null
                            ? false
                            : (_followOverrides[actor.id] ?? actor.isFollowing);
                        return FadeSlideIn(
                          key: ValueKey<String>('activity-${item.id}'),
                          index: index % 10,
                          offset: 0.02,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _ActivityTile(
                              item: item,
                              onTap: () => _open(item),
                              showFollowBack: showFollowBack,
                              followingActor: isFollowingActor,
                              followBusy:
                                  actor != null &&
                                  _followBusy.contains(actor.id),
                              onToggleFollow: actor == null
                                  ? null
                                  : () => _toggleFollowBack(
                                      actor.id,
                                      isFollowingActor,
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({
    required this.item,
    required this.onTap,
    this.showFollowBack = false,
    this.followingActor = false,
    this.followBusy = false,
    this.onToggleFollow,
  });

  final ActivityItem item;
  final VoidCallback onTap;
  final bool showFollowBack;
  final bool followingActor;
  final bool followBusy;
  final VoidCallback? onToggleFollow;

  Color get _accent {
    switch (item.kind) {
      case 'reaction':
        return DnkColors.heart;
      case 'comment':
      case 'reply':
        return DnkColors.jade;
      case 'gift':
        return DnkColors.gold;
      case 'mention':
        return DnkColors.lotus;
      default:
        return DnkColors.moon;
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = item.actor;
    return PressableScale(
      onTap: onTap,
      scale: 0.985,
      haptic: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          color: DnkColors.surface2,
          border: Border.all(
            color: item.read
                ? DnkColors.borderSoft
                : _accent.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                DnkAvatar(
                  imageUrl: context.api.absoluteUrl(actor?.avatarUrl),
                  initials: actor?.initials ?? '?',
                  size: 38,
                  live: actor?.isLive ?? false,
                ),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: DnkColors.ink,
                      border: Border.all(
                        color: _accent.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      item.glyph,
                      style: const TextStyle(fontSize: 9, height: 1),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: actor?.displayName ?? 'Ai đó',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        TextSpan(
                          text: ' ${item.action}',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12,
                            height: 1.45,
                            color: DnkColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (item.excerpt.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        color: DnkColors.surface3.withValues(alpha: 0.6),
                      ),
                      child: Text(
                        item.excerpt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Icon(
                        item.hasPost
                            ? Icons.article_outlined
                            : (item.hasRoom
                                  ? Icons.graphic_eq_rounded
                                  : Icons.person_outline_rounded),
                        size: 10,
                        color: DnkColors.textTertiary,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        item.hasPost
                            ? 'xem bài viết'
                            : (item.hasRoom
                                  ? 'vào phòng'
                                  : 'xem hồ sơ'),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        timeAgo(item.createdAt),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (showFollowBack && onToggleFollow != null) ...[
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: GestureDetector(
                  onTap: followBusy ? null : onToggleFollow,
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: followingActor
                          ? DnkColors.surface3
                          : DnkColors.gold.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: followingActor
                            ? DnkColors.border
                            : DnkColors.gold.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Text(
                      followingActor ? 'Đang theo dõi' : 'Theo dõi lại',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: followingActor
                            ? DnkColors.textSecondary
                            : DnkColors.goldBright,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
