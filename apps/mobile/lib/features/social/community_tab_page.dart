import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../chat/dm_entry.dart';
import '../common/ui.dart';
import '../search/search_page.dart';
import '../vip/vip_badge.dart';
import 'activity_page.dart';
import 'communities_page.dart';
import 'create_post_page.dart';
import 'feed_super_widgets.dart';
import 'ig_api.dart';
import 'ig_grid.dart';
import 'ig_post_card.dart';
import 'ig_routes.dart';
import 'locked_post_card.dart';
import 'social_v390_models.dart';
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

enum _FeedFilter {
  all('Tất cả', Icons.apps_rounded),
  featured('Nổi bật', Icons.local_fire_department_rounded),
  photos('Ảnh đẹp', Icons.photo_library_rounded),
  audio('Âm thanh', Icons.graphic_eq_rounded),
  polls('Bình chọn', Icons.poll_rounded);

  const _FeedFilter(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _CommunityTabPageState extends State<CommunityTabPage> {
  _Segment _segment = _Segment.feed;
  _FeedFilter _feedFilter = _FeedFilter.all;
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

  void _selectFeedFilter(_FeedFilter filter) {
    if (_feedFilter == filter) return;
    Haptics.tap();
    setState(() => _feedFilter = filter);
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
                  key: const ValueKey('feed'),
                  filter: 'all',
                  kindFilter: _feedFilter,
                  onResetKindFilter: () => _selectFeedFilter(_FeedFilter.all),
                  refreshTick: _refreshTick,
                  header: _feedHeader(),
                  emptyTitle: 'Chưa có bài viết nào',
                  emptyMessage:
                      'Hãy chia sẻ khoảnh khắc đầu tiên hoặc khám phá thêm nhiều giọng ca mới.',
                  emptyActionLabel: 'Tạo bài viết',
                  onEmptyAction: _openCreatePost,
                ),
                _Segment.following => _IgVerticalFeed(
                  key: const ValueKey('following'),
                  filter: 'following',
                  kindFilter: _feedFilter,
                  onResetKindFilter: () => _selectFeedFilter(_FeedFilter.all),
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
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            DnkColors.surface.withValues(alpha: 0.94),
            DnkColors.ink,
          ],
        ),
        border: Border(
          bottom: BorderSide(color: DnkColors.borderSoft.withValues(alpha: 0.42), width: 0.6),
        ),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Cộng đồng',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: DnkColors.textPrimary,
                fontSize: 19.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                height: 1.15,
              ),
            ),
          ),
          GestureDetector(
            onTap: _openCreatePost,
            behavior: HitTestBehavior.opaque,
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                gradient: DnkColors.goldGradient,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 15, color: DnkColors.textOnGold),
                  SizedBox(width: 2.5),
                  Text(
                    'Đăng bài',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textOnGold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          _iconButton(
            palette,
            Icons.search_rounded,
            'Tìm kiếm',
            _openSearch,
          ),
          _iconButton(
            palette,
            Icons.favorite_border_rounded,
            'Hoạt động',
            _openActivity,
          ),
          _iconButton(
            palette,
            Icons.send_rounded,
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
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Material(
          color: DnkColors.surface2.withValues(alpha: 0.85),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: DnkColors.borderSoft.withValues(alpha: 0.65)),
              ),
              child: Icon(icon, color: DnkColors.textPrimary, size: 16),
            ),
          ),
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
        _QuickComposerCard(onCompose: _openCreatePost),
        const _LiveSpotlightStrip(),
        _segments(),
        _quickFilterStrip(),
        _TrendingDiscoveryBar(
          refreshTick: _refreshTick,
          onSelectHashtag: (tag) => openHashtag(context, tag),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _quickFilterStrip() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 2, 0, 6),
      child: SizedBox(
        height: 30,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: _FeedFilter.values.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final item = _FeedFilter.values[index];
            final selected = _feedFilter == item;
            return GestureDetector(
              onTap: () => _selectFeedFilter(item),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 170),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? DnkColors.gold.withValues(alpha: 0.22)
                      : DnkColors.surface2.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: selected
                        ? DnkColors.goldBright
                        : DnkColors.borderSoft.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item.icon,
                      size: 13,
                      color: selected
                          ? DnkColors.goldBright
                          : DnkColors.textTertiary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.2,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected
                            ? DnkColors.goldBright
                            : DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<({List<Post> items, String? nextCursor})> _fetchExplore(
    String? cursor,
  ) => IgApi(context.dnk.api).explore(cursor: cursor);

  Widget _explore() {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 600 ? 3 : 2;
    return IgPostGrid(
      key: const ValueKey('explore'),
      refreshTick: _refreshTick,
      columns: columns,
      fetch: _fetchExplore,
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
          _TrendingDiscoveryBar(
            refreshTick: _refreshTick,
            onSelectHashtag: (tag) => openHashtag(context, tag),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _segments() {
    final palette = DayPhaseScope.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 5),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            _segmentPill('Bảng tin', Icons.dynamic_feed_rounded, _Segment.feed, palette),
            const SizedBox(width: 6),
            _segmentPill('Đang theo dõi', Icons.favorite_rounded, _Segment.following, palette),
            const SizedBox(width: 6),
            _segmentPill('Khám phá', Icons.explore_rounded, _Segment.explore, palette),
            const SizedBox(width: 6),
            _segmentPill('Nhóm', Icons.groups_rounded, _Segment.groups, palette),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () {
                Haptics.tap();
                AppNav.push(Routes.teams);
              },
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 31,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: DnkColors.gold.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_rounded, size: 13.5, color: DnkColors.goldBright),
                    SizedBox(width: 4.5),
                    Text(
                      'Gia tộc',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        color: DnkColors.goldBright,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _segmentPill(String label, IconData icon, _Segment value, DayPalette palette) {
    final selected = _segment == value;
    return GestureDetector(
      onTap: () => _select(value),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        height: 31,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: selected ? DnkColors.goldGradient : null,
          color: selected ? null : DnkColors.surface2.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? DnkColors.goldBright.withValues(alpha: 0.85)
                : DnkColors.borderSoft.withValues(alpha: 0.65),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.24),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: selected ? DnkColors.textOnGold : DnkColors.textSecondary,
            ),
            const SizedBox(width: 4.5),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                color: selected ? DnkColors.textOnGold : DnkColors.textSecondary,
                fontSize: 11.8,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact horizontal live-radio spotlight strip shown inside the Community feed
/// whenever rooms are actively on-air (uses horizontal scroll only — preserves
/// the single-vertical-scrollable invariant!).
class _LiveSpotlightStrip extends StatelessWidget {
  const _LiveSpotlightStrip();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LivePresence.instance,
      builder: (context, _) {
        final liveCount = LivePresence.instance.liveRoomCount;
        final users = LivePresence.instance.liveUserIds.toList(growable: false);
        if (liveCount <= 0 && users.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                colors: [
                  DnkColors.live.withValues(alpha: 0.18),
                  DnkColors.gold.withValues(alpha: 0.12),
                ],
              ),
              border: Border.all(color: DnkColors.live.withValues(alpha: 0.38)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: DnkColors.live,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Đang có ${liveCount > 0 ? liveCount : users.length} phòng Radio phát sóng trực tiếp!',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                if (users.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      final roomId = LivePresence.instance.roomForUser(users.first);
                      if (roomId != null && roomId.isNotEmpty) {
                        Haptics.tap();
                        AppNav.push(
                          Routes.liveRoom,
                          args: LiveRoomArgs(roomId: roomId, isHost: false),
                        );
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: DnkColors.live,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Nghe ngay',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.8,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Single-scrollable Instagram vertical feed used by both **Bảng tin** and
/// **Đang theo dõi** segments inside [CommunityTabPage].
class _IgVerticalFeed extends StatefulWidget {
  const _IgVerticalFeed({
    super.key,
    required this.filter,
    required this.kindFilter,
    required this.onResetKindFilter,
    required this.refreshTick,
    required this.header,
    required this.emptyTitle,
    required this.emptyMessage,
    this.emptyActionLabel,
    this.onEmptyAction,
  });

  final String filter;
  final _FeedFilter kindFilter;
  final VoidCallback onResetKindFilter;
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
  final Map<String, PostPoll> _polls = <String, PostPoll>{};
  final Map<String, int> _repostCounts = <String, int>{};
  final Map<String, int> _saveCounts = <String, int>{};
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

  List<Post> _parseRawFeedPage(Map<String, dynamic> rawJson, {bool reset = false}) {
    if (reset) {
      _polls.clear();
      _repostCounts.clear();
      _saveCounts.clear();
    }
    final rawItems = rawJson['items'];
    if (rawItems is! List) return const [];
    final parsed = <Post>[];
    for (final entry in rawItems) {
      if (entry is! Map) continue;
      final map = entry.map((k, v) => MapEntry('$k', v));
      final post = Post.fromJson(map);
      parsed.add(post);
      final poll = PostPoll.tryParse(map['poll'], fallbackPostId: post.id);
      if (poll != null) _polls[post.id] = poll;
      final reposts = (map['repostCount'] as num?)?.toInt();
      if (reposts != null) _repostCounts[post.id] = reposts;
      final saves = (map['saveCount'] as num?)?.toInt();
      if (saves != null) _saveCounts[post.id] = saves;
    }
    return parsed;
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
      final rawJson = await context.dnk.api.raw(
        'GET',
        '/api/v1/feed',
        query: {'limit': 20, 'filter': widget.filter},
      );
      if (!mounted) return;
      var items = _parseRawFeedPage(rawJson, reset: true);
      var nextCursor = rawJson['nextCursor'] is String &&
              (rawJson['nextCursor'] as String).isNotEmpty
          ? rawJson['nextCursor'] as String
          : null;
      if (items.isEmpty) {
        final fallback = await context.dnk.api.feed(
          limit: 20,
          filter: widget.filter,
        );
        if (!mounted) return;
        if (fallback.items.isNotEmpty) {
          items = fallback.items;
          nextCursor = fallback.nextCursor;
        }
      }
      setState(() {
        _posts = items;
        _cursor = nextCursor;
        _hasMore = nextCursor != null;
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
      final rawJson = await context.dnk.api.raw(
        'GET',
        '/api/v1/feed',
        query: {'cursor': _cursor, 'limit': 20, 'filter': widget.filter},
      );
      if (!mounted) return;
      final items = _parseRawFeedPage(rawJson);
      final nextCursor = rawJson['nextCursor'] is String &&
              (rawJson['nextCursor'] as String).isNotEmpty
          ? rawJson['nextCursor'] as String
          : null;
      final seen = <String>{for (final p in _posts) p.id};
      final unique = [
        for (final p in items)
          if (seen.add(p.id)) p,
      ];
      setState(() {
        _posts = [..._posts, ...unique];
        _cursor = nextCursor;
        _hasMore = nextCursor != null;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  int _engagementScore(Post p) =>
      p.likeCount * 2 +
      p.commentCount * 3 +
      p.bouquetCount * 5 +
      (_repostCounts[p.id] ?? 0) * 4;

  List<Post> _visiblePosts() {
    switch (widget.kindFilter) {
      case _FeedFilter.all:
        return _posts;
      case _FeedFilter.featured:
        final hot = _posts.where((p) => _engagementScore(p) > 0).toList();
        final list = hot.isNotEmpty ? hot : List<Post>.from(_posts);
        list.sort((a, b) => _engagementScore(b).compareTo(_engagementScore(a)));
        return list;
      case _FeedFilter.photos:
        return _posts.where((p) => p.imageUrls.isNotEmpty).toList();
      case _FeedFilter.audio:
        return _posts.where((p) => PostVoiceNote.hasVoice(p.content)).toList();
      case _FeedFilter.polls:
        return _posts.where((p) => _polls.containsKey(p.id)).toList();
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
    final visible = _visiblePosts();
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
          else if (visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: widget.kindFilter.icon,
                title: 'Chưa có bài viết "${widget.kindFilter.label}"',
                message:
                    'Chưa có bài viết phù hợp bộ lọc này trong luồng vừa tải.',
                actionLabel: 'Xem tất cả',
                onAction: widget.onResetKindFilter,
              ),
            )
          else
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final post = visible[index];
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
                  poll: _polls[post.id],
                  initialRepostCount: _repostCounts[post.id] ?? 0,
                  initialSaveCount: _saveCounts[post.id] ?? 0,
                  onPollChanged: (nextPoll) => setState(() {
                    _polls[post.id] = nextPoll;
                  }),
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

/// Trending hashtag & topic discovery bar: merges live trending hashtags from
/// `GET /api/v1/hashtags/trending` with signature DNK Radio topics.
class _TrendingDiscoveryBar extends StatefulWidget {
  const _TrendingDiscoveryBar({
    required this.refreshTick,
    required this.onSelectHashtag,
  });

  final int refreshTick;
  final ValueChanged<String> onSelectHashtag;

  @override
  State<_TrendingDiscoveryBar> createState() => _TrendingDiscoveryBarState();
}

class _TrendingDiscoveryBarState extends State<_TrendingDiscoveryBar> {
  static const List<(String tag, String emoji)> _fallbackVibes =
      <(String, String)>[
    ('TamSuDem', '🌙'),
    ('HatLive', '🎤'),
    ('RadioChill', '🎧'),
    ('ChuaLanh', '✨'),
    ('GocNho', '☕'),
    ('KetBan', '💫'),
  ];

  List<({String tag, int count, String emoji})> _topics = [
    for (final (tag, emoji) in _fallbackVibes)
      (tag: tag, count: 0, emoji: emoji),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant _TrendingDiscoveryBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final live = await IgApi(context.dnk.api).trendingHashtags(limit: 8);
      if (!mounted || live.isEmpty) return;
      final merged = <({String tag, int count, String emoji})>[];
      final seen = <String>{};
      for (final item in live) {
        final clean = item.tag.replaceFirst(RegExp(r'^#+'), '').trim();
        if (clean.isEmpty || !seen.add(clean.toLowerCase())) continue;
        merged.add((tag: clean, count: item.postCount, emoji: '🔥'));
      }
      for (final (tag, emoji) in _fallbackVibes) {
        if (seen.add(tag.toLowerCase())) {
          merged.add((tag: tag, count: 0, emoji: emoji));
        }
      }
      setState(() => _topics = merged);
    } catch (_) {
      // Keep signature Radio vibe chips silently when offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: _topics.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final topic = _topics[index];
          return GestureDetector(
            onTap: () {
              Haptics.tap();
              widget.onSelectHashtag(topic.tag);
            },
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: DnkColors.surface2.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(DnkRadius.pill),
                border: Border.all(
                  color: topic.count > 0
                      ? DnkColors.gold.withValues(alpha: 0.38)
                      : DnkColors.borderSoft.withValues(alpha: 0.65),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${topic.emoji} #${topic.tag}',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                  if (topic.count > 0) ...[
                    const SizedBox(width: 4),
                    Text(
                      formatCount(topic.count),
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _QuickComposerCard extends StatelessWidget {
  const _QuickComposerCard({required this.onCompose});

  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    final slice = context.select<AuthState, ({String? avatarUrl, String initials, int vipTier})>(
      (auth) => (
        avatarUrl: auth.user?.avatarUrl,
        initials: auth.user?.initials ?? 'DN',
        vipTier: auth.user?.vipTier ?? 0,
      ),
    );
    final avatarUrl = slice.avatarUrl != null
        ? context.dnk.api.absoluteUrl(slice.avatarUrl)
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DnkColors.surface2.withValues(alpha: 0.90),
              DnkColors.surface.withValues(alpha: 0.95),
            ],
          ),
          border: Border.all(
            color: DnkColors.gold.withValues(alpha: 0.20),
            width: 0.85,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: onCompose,
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  VipAvatarRing(
                    level: slice.vipTier,
                    child: DnkAvatar(
                      imageUrl: avatarUrl,
                      initials: slice.initials,
                      size: 32,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: DnkColors.ink.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: DnkColors.borderSoft.withValues(alpha: 0.65),
                        ),
                      ),
                      child: const Text(
                        'Bạn muốn chia sẻ cảm xúc gì hôm nay?',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                _composerActionChip(
                  icon: Icons.photo_library_rounded,
                  label: 'Ảnh đẹp',
                  color: const Color(0xFF56E2B8),
                  onTap: onCompose,
                ),
                const SizedBox(width: 6),
                _composerActionChip(
                  icon: Icons.mic_rounded,
                  label: 'Ghi âm',
                  color: const Color(0xFFFF86B4),
                  onTap: onCompose,
                ),
                const SizedBox(width: 6),
                _composerActionChip(
                  icon: Icons.poll_rounded,
                  label: 'Bình chọn',
                  color: const Color(0xFF7AC2FF),
                  onTap: onCompose,
                ),
                const SizedBox(width: 6),
                _composerActionChip(
                  icon: Icons.auto_awesome_rounded,
                  label: 'Tâm sự',
                  color: DnkColors.gold,
                  onTap: onCompose,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _composerActionChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 29,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: color.withValues(alpha: 0.24)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13.5, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.8,
                    fontWeight: FontWeight.w700,
                    color: color,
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
