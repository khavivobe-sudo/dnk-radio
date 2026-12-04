import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart';
import '../chat/dm_entry.dart';
import '../common/ui.dart';
import '../search/search_page.dart';
import 'activity_page.dart';
import 'communities_page.dart';
import 'create_post_page.dart';
import 'feed_super_widgets.dart';
import 'ig_api.dart';
import 'ig_grid.dart';
import 'ig_post_card.dart';
import 'ig_routes.dart';
import 'locked_post_card.dart';
import 'stories_rail.dart';

/// The **Cộng đồng** tab, built with an authentic Instagram home architecture:
///
///  1. **Top bar**: "Cộng đồng", `+` (create post), Heart (Activity), DM.
///  2. **Story rail**: directly below the top bar, scrolling naturally with the
///     feed so the tab owns **EXACTLY ONE vertical Scrollable** at all times.
///  3. **4 clean segment pills**:
///     * **Bảng tin** (default) — vertical Instagram [IgPostCard] feed.
///     * **Đang theo dõi** — vertical [IgPostCard] feed of followed accounts.
///     * **Khám phá** — search bar tapping into [SearchPage] + 2/3-col [IgPostGrid].
///     * **Nhóm** — embedded [CommunitiesPage] directory.
class CommunityTabPage extends StatefulWidget {
  const CommunityTabPage({super.key});

  @override
  State<CommunityTabPage> createState() => _CommunityTabPageState();
}

enum _Segment { feed, following, explore, groups }

class _CommunityTabPageState extends State<CommunityTabPage> {
  _Segment _segment = _Segment.feed;
  int _refreshTick = 0;

  void _select(_Segment segment) {
    if (segment == _segment) {
      setState(() => _refreshTick++);
      Haptics.tap();
      return;
    }
    Haptics.tap();
    setState(() => _segment = segment);
  }

  Future<void> _openCreatePost() async {
    Haptics.tap();
    final created = await Navigator.of(context).push<Post>(
      MaterialPageRoute<Post>(builder: (_) => const CreatePostPage()),
    );
    if (created != null && mounted) {
      setState(() {
        _segment = _Segment.feed;
        _refreshTick++;
      });
      showSnack(context, 'Đã đăng bài viết mới');
    }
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
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: DnkColors.ink,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(palette),
            Expanded(
              child: switch (_segment) {
                _Segment.feed => _IgVerticalFeed(
                  key: ValueKey('feed-$_refreshTick'),
                  filter: 'all',
                  refreshTick: _refreshTick,
                  header: _feedHeader(),
                  emptyTitle: 'Chưa có bài viết nào',
                  emptyMessage:
                      'Hãy chia sẻ khoảnh khắc đầu tiên hoặc khám phá thêm nhiều giọng ca mới.',
                  emptyActionLabel: 'Tạo bài viết',
                  onEmptyAction: _openCreatePost,
                ),
                _Segment.following => _IgVerticalFeed(
                  key: ValueKey('following-$_refreshTick'),
                  filter: 'following',
                  refreshTick: _refreshTick,
                  header: _feedHeader(),
                  emptyTitle: 'Bạn chưa theo dõi ai',
                  emptyMessage:
                      'Theo dõi mọi người để xem bài viết mới nhất của họ ngay tại đây.',
                  emptyActionLabel: 'Khám phá ngay',
                  onEmptyAction: () => _select(_Segment.explore),
                ),
                _Segment.explore => _explore(),
                _Segment.groups => Column(
                  children: [
                    _segments(),
                    const Expanded(child: CommunitiesPage(embedded: true)),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ header
  Widget _header(DayPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Cộng đồng',
              style: TextStyle(
                color: DnkColors.textPrimary,
                fontSize: 25,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          _iconButton(
            palette,
            Icons.add_box_outlined,
            'Tạo bài viết',
            _openCreatePost,
          ),
          _iconButton(
            palette,
            Icons.favorite_border_rounded,
            'Hoạt động',
            _openActivity,
          ),
          _iconButton(
            palette,
            Icons.send_outlined,
            'Tin nhắn',
            () => openDmInbox(context),
          ),
        ],
      ),
    );
  }

  Widget _iconButton(
    DayPalette palette,
    IconData icon,
    String tooltip,
    VoidCallback onTap,
  ) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: DnkColors.textPrimary, size: 25),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- content
  Widget _feedHeader() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const StoriesRail(),
        _segments(),
        const Divider(height: 1, color: DnkColors.borderSoft),
      ],
    );
  }

  Widget _explore() {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 600 ? 3 : 2;
    return IgPostGrid(
      key: ValueKey('explore-$_refreshTick'),
      refreshTick: _refreshTick,
      columns: columns,
      fetch: (cursor) => IgApi(context.dnk.api).explore(cursor: cursor),
      emptyTitle: 'Chưa có bài nào',
      emptyMessage:
          'Theo dõi vài người hoặc đăng bài đầu tiên để lấp đầy bảng khám phá.',
      header: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StoriesRail(),
          _segments(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: GestureDetector(
              onTap: _openSearch,
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 19,
                      color: DnkColors.textTertiary,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tìm kiếm người dùng, phòng Live, tin nhắn…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          TrendingVibeStrip(onSelectHashtag: (tag) => openHashtag(context, tag)),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _segments() {
    final palette = DayPhaseScope.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            _segmentPill('Bảng tin', _Segment.feed, palette),
            const SizedBox(width: 8),
            _segmentPill('Đang theo dõi', _Segment.following, palette),
            const SizedBox(width: 8),
            _segmentPill('Khám phá', _Segment.explore, palette),
            const SizedBox(width: 8),
            _segmentPill('Nhóm', _Segment.groups, palette),
          ],
        ),
      ),
    );
  }

  Widget _segmentPill(String label, _Segment value, DayPalette palette) {
    final selected = _segment == value;
    return GestureDetector(
      onTap: () => _select(value),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? DnkColors.gold.withValues(alpha: 0.18)
              : DnkColors.surface2.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected
                ? DnkColors.gold.withValues(alpha: 0.6)
                : DnkColors.borderSoft.withValues(alpha: 0.6),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            color: selected ? DnkColors.goldBright : DnkColors.textSecondary,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Single-scrollable Instagram vertical feed used by both **Bảng tin** and
/// **Đang theo dõi** segments inside [CommunityTabPage].
class _IgVerticalFeed extends StatefulWidget {
  const _IgVerticalFeed({
    super.key,
    required this.filter,
    required this.refreshTick,
    required this.header,
    required this.emptyTitle,
    required this.emptyMessage,
    this.emptyActionLabel,
    this.onEmptyAction,
  });

  final String filter;
  final int refreshTick;
  final Widget header;
  final String emptyTitle;
  final String emptyMessage;
  final String? emptyActionLabel;
  final VoidCallback? onEmptyAction;

  @override
  State<_IgVerticalFeed> createState() => _IgVerticalFeedState();
}

class _IgVerticalFeedState extends State<_IgVerticalFeed> {
  final ScrollController _scroll = ScrollController();

  List<Post> _posts = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant _IgVerticalFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick ||
        oldWidget.filter != widget.filter) {
      _cursor = null;
      unawaited(_load(silent: true));
    }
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
    if (pos.pixels > pos.maxScrollExtent - 460 && !_loadingMore && _hasMore) {
      unawaited(_loadMore());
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
      final page = await context.dnk.api.feed(
        limit: 20,
        filter: widget.filter,
      );
      if (!mounted) return;
      setState(() {
        _posts = page.items;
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
    if (_loadingMore || !_hasMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.dnk.api.feed(
        cursor: _cursor,
        limit: 20,
        filter: widget.filter,
      );
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  void _updatePost(Post updated) {
    setState(() {
      _posts = [
        for (final p in _posts) p.id == updated.id ? updated : p,
      ];
    });
  }

  void _removePost(String postId) {
    setState(() {
      _posts = _posts.where((p) => p.id != postId).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return RefreshIndicator(
      color: palette.accent,
      backgroundColor: palette.surface2,
      onRefresh: () => _load(silent: true),
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(child: widget.header),
          if (_loading)
            const SliverToBoxAdapter(child: _FeedSkeleton())
          else if (_error != null && _posts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorPane(error: _error!, onRetry: _load),
            )
          else if (_posts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.photo_camera_outlined,
                title: widget.emptyTitle,
                message: widget.emptyMessage,
                actionLabel: widget.emptyActionLabel,
                onAction: widget.onEmptyAction,
              ),
            )
          else
            SliverList.builder(
              itemCount: _posts.length,
              itemBuilder: (context, index) {
                final post = _posts[index];
                if (post.isLocked) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: LockedPostCard(
                      key: ValueKey<String>('ig-locked-${post.id}'),
                      post: post,
                      onAuthorTap: () => AppNav.push(
                        Routes.userProfile,
                        args: post.author.id,
                      ),
                      onUnlocked: _updatePost,
                    ),
                  );
                }
                return IgPostCard(
                  key: ValueKey<String>('ig-post-${post.id}'),
                  post: post,
                  onChanged: _updatePost,
                  onDeleted: _removePost,
                );
              },
            ),
          if (_loadingMore)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DnkColors.gold,
                    ),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 84)),
        ],
      ),
    );
  }
}

class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 2; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: const [
                Padding(
                  padding: EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Row(
                    children: [
                      ShimmerBox(width: 36, height: 36, radius: 18),
                      SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ShimmerBox(width: 118, height: 11),
                          SizedBox(height: 5),
                          ShimmerBox(width: 78, height: 9),
                        ],
                      ),
                    ],
                  ),
                ),
                ShimmerBox(width: double.infinity, height: 320, radius: 0),
                Padding(
                  padding: EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: ShimmerBox(width: 180, height: 11),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
