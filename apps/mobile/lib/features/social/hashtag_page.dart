import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import 'ig_api.dart';
import 'ig_grid.dart';
import 'ig_models.dart';
import 'post_detail_page.dart';

/// A full hashtag page: `#tag` header, live stats, two ranked tabs.
///
/// Reached by tapping any `#tag` chip or a hashtag inside a caption
/// (`openHashtag` in `ig_routes.dart`). Two tabs, matching how people read a
/// tag:
///
///  * **Mới nhất** — chronological, cursor-paged through the existing
///    `/hashtags/:tag/posts` endpoint (identical paging to Explore).
///  * **Hàng đầu** — the best-performing posts of the last 30 days, from
///    `/social/hashtags/:tag` (`topPosts`), so a veteran tag does not only show
///    whatever was posted in the last hour.
///
/// The header also surfaces the *true* post count (all time) and the tags that
/// co-occur with this one, which is how a reader discovers the next tag to
/// browse. Both degrade cleanly: an older backend returns no stats and the page
/// still works as a plain chronological grid.
class HashtagPage extends StatefulWidget {
  const HashtagPage({super.key, required this.tag});

  final String tag;

  @override
  State<HashtagPage> createState() => _HashtagPageState();
}

class _HashtagPageState extends State<HashtagPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);

  List<({String tag, int postCount})> _trending = const [];
  HashtagPageData? _page;
  bool _loadingStats = true;
  int _gridRevision = 0;
  String _tag = '';

  @override
  void initState() {
    super.initState();
    _tag = _clean(widget.tag);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant HashtagPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _clean(widget.tag);
    if (next != _tag) {
      _tag = next;
      _gridRevision++;
      _load();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  static String _clean(String raw) =>
      raw.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();

  Future<void> _load() async {
    setState(() => _loadingStats = true);
    final api = IgApi(context.api);
    // Two independent requests: the page payload is the important one, the
    // trending rail is a nice-to-have. Neither failure may blank the grid.
    HashtagPageData? page;
    try {
      page = await api.hashtagPage(_tag);
    } catch (_) {
      page = null;
    }
    List<({String tag, int postCount})> trending = const [];
    try {
      trending = await api.trendingHashtags(limit: 12);
    } catch (_) {
      trending = const [];
    }
    if (!mounted) return;
    setState(() {
      _page = page;
      _trending = trending;
      _loadingStats = false;
    });
  }

  void _selectTag(String raw) {
    final cleaned = _clean(raw);
    if (cleaned.isEmpty || cleaned == _tag) return;
    Haptics.tap();
    setState(() {
      _tag = cleaned;
      _gridRevision++;
      _page = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final api = context.api;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final page = _page;

    return Scaffold(
      backgroundColor: palette.ink,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _HashtagHeader(
              tag: _tag,
              postCount: page?.postCount,
              loading: _loadingStats,
              onBack: () => Navigator.of(context).maybePop(),
            ),
            if (_trending.isNotEmpty)
              _TrendingRail(
                trending: _trending,
                selected: _tag,
                onSelect: _selectTag,
              ),
            _TabStrip(controller: _tabs),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                physics: reduceMotion ? const NeverScrollableScrollPhysics() : null,
                children: [
                  // ---- Mới nhất: the existing chronological grid --------------
                  IgPostGrid(
                    key: ValueKey<String>('hashtag-latest-$_tag-$_gridRevision'),
                    // Bumped so switching tags rebuilds the grid from scratch.
                    refreshTick: _gridRevision,
                    fetch: (cursor) async {
                      final page = await IgApi(api).hashtagPosts(
                        _tag,
                        cursor: cursor,
                      );
                      return (items: page.items, nextCursor: page.nextCursor);
                    },
                    emptyTitle: 'Chưa có tờ giấy nào cho #$_tag',
                    emptyMessage:
                        'Thử một hashtag đang thịnh hành ở trên, hoặc viết #$_tag trong bài mới.',
                  ),
                  // ---- Hàng đầu: the 30-day top posts ------------------------
                  _TopPostsTab(
                    key: ValueKey<String>('hashtag-top-$_tag-$_gridRevision'),
                    tag: _tag,
                    posts: page?.topPosts ?? const [],
                    loading: _loadingStats,
                    relatedTags: page?.relatedTags ?? const [],
                    onSelectTag: _selectTag,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// HEADER — big `#tag`, total count, quiet brand gradient
// ===========================================================================
class _HashtagHeader extends StatelessWidget {
  const _HashtagHeader({
    required this.tag,
    required this.postCount,
    required this.loading,
    required this.onBack,
  });

  final String tag;
  final int? postCount;
  final bool loading;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onBack,
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Icon(
                Icons.arrow_back_rounded,
                size: 21,
                color: DnkColors.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '#',
                      style: TextStyle(
                        fontFamily: 'Playfair',
                        fontSize: 34,
                        height: 1,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.gold.withValues(alpha: 0.85),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        tag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 26,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                _StatsLine(
                  postCount: postCount,
                  loading: loading,
                  ink: palette.ink,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "1.2K tờ giấy · đang được nhắc tới" — count + a live dot.
class _StatsLine extends StatelessWidget {
  const _StatsLine({
    required this.postCount,
    required this.loading,
    required this.ink,
  });

  final int? postCount;
  final bool loading;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (loading)
          SizedBox(
            width: 11,
            height: 11,
            child: CircularProgressIndicator(
              strokeWidth: 1.6,
              color: DnkColors.gold.withValues(alpha: 0.7),
            ),
          )
        else
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DnkColors.gold.withValues(alpha: 0.9),
              boxShadow: [
                BoxShadow(
                  color: DnkColors.gold.withValues(alpha: 0.5),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            loading
                ? 'Đang đếm tờ giấy…'
                : '${formatCompactCount(postCount ?? 0)} tờ giấy cùng nhịp',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              height: 1.3,
              letterSpacing: 0.1,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
      ],
    );
  }
}

/// `1234` → `1.2K`, `2400000` → `2.4M` (Vietnamese-friendly compaction).
String formatCompactCount(int value) {
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final k = value / 1000;
    return '${k >= 100 ? k.round() : k.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}K';
  }
  final m = value / 1000000;
  return '${m.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}M';
}

// ===========================================================================
// TRENDING RAIL — chips to hop to a neighbouring tag
// ===========================================================================
class _TrendingRail extends StatelessWidget {
  const _TrendingRail({
    required this.trending,
    required this.selected,
    required this.onSelect,
  });

  final List<({String tag, int postCount})> trending;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: trending.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = trending[index];
          final isSelected = item.tag == selected;
          return GestureDetector(
            onTap: () => onSelect(item.tag),
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: isSelected
                    ? DnkColors.gold.withValues(alpha: 0.16)
                    : DnkColors.surface2,
                border: Border.all(
                  color: isSelected
                      ? DnkColors.gold.withValues(alpha: 0.7)
                      : DnkColors.borderSoft,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSelected) ...[
                    const Icon(
                      Icons.local_fire_department_rounded,
                      size: 12,
                      color: DnkColors.gold,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    '#${item.tag}',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? DnkColors.goldBright
                          : DnkColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    formatCompactCount(item.postCount),
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      color: DnkColors.textTertiary.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ===========================================================================
// TAB STRIP
// ===========================================================================
class _TabStrip extends StatelessWidget {
  const _TabStrip({required this.controller});

  final TabController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 0),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: DnkColors.borderSoft)),
      ),
      child: TabBar(
        controller: controller,
        isScrollable: false,
        labelColor: DnkColors.goldBright,
        unselectedLabelColor: DnkColors.textTertiary,
        indicatorColor: DnkColors.gold,
        indicatorSize: TabBarIndicatorSize.label,
        indicatorWeight: 2,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
        tabs: const [
          Tab(height: 42, text: 'Mới nhất'),
          Tab(height: 42, text: 'Hàng đầu'),
        ],
      ),
    );
  }
}

// ===========================================================================
// HÀNG ĐẦU — the 30-day top posts + related tags
// ===========================================================================
class _TopPostsTab extends StatelessWidget {
  const _TopPostsTab({
    super.key,
    required this.tag,
    required this.posts,
    required this.loading,
    required this.relatedTags,
    required this.onSelectTag,
  });

  final String tag;
  final List<Post> posts;
  final bool loading;
  final List<({String tag, int postCount})> relatedTags;
  final ValueChanged<String> onSelectTag;

  @override
  Widget build(BuildContext context) {
    if (loading && posts.isEmpty) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: DnkColors.gold,
          ),
        ),
      );
    }
    if (posts.isEmpty) {
      return _EmptyTop(tag: tag, relatedTags: relatedTags, onSelectTag: onSelectTag);
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      itemCount: posts.length + 1,
      itemBuilder: (context, index) {
        if (index == posts.length) {
          return relatedTags.isEmpty
              ? const SizedBox.shrink()
              : _RelatedTags(relatedTags: relatedTags, onSelectTag: onSelectTag);
        }
        final post = posts[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _TopPostRow(post: post, rank: index + 1),
        );
      },
    );
  }
}

/// One ranked row: rank badge, one-line excerpt, author, engagement.
class _TopPostRow extends StatelessWidget {
  const _TopPostRow({required this.post, required this.rank});

  final Post post;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final isTop3 = rank <= 3;
    return InkWell(
      onTap: () => _openPost(context, post.id),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: DnkColors.surface2.withValues(alpha: 0.55),
          border: Border.all(
            color: isTop3
                ? DnkColors.gold.withValues(alpha: 0.22)
                : DnkColors.borderSoft,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Playfair',
                  fontSize: isTop3 ? 20 : 16,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: isTop3
                      ? DnkColors.goldBright
                      : DnkColors.textTertiary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    post.content.trim().isEmpty ? '(ảnh)' : post.content.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      height: 1.4,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Text(
                        post.author.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.favorite_rounded,
                        size: 11,
                        color: DnkColors.heart,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        formatCompactCount(post.likeCount),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                      const SizedBox(width: 9),
                      const Icon(
                        Icons.mode_comment_outlined,
                        size: 11,
                        color: DnkColors.textTertiary,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        formatCompactCount(post.commentCount),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _openPost(BuildContext context, String postId) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => PostDetailPage(postId: postId)),
  );
}

class _RelatedTags extends StatelessWidget {
  const _RelatedTags({required this.relatedTags, required this.onSelectTag});

  final List<({String tag, int postCount})> relatedTags;
  final ValueChanged<String> onSelectTag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'LIÊN QUAN',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
              color: DnkColors.textTertiary,
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in relatedTags)
                GestureDetector(
                  onTap: () => onSelectTag(item.tag),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: DnkColors.surface2,
                      border: Border.all(color: DnkColors.borderSoft),
                    ),
                    child: Text(
                      '#${item.tag} · ${formatCompactCount(item.postCount)}',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyTop extends StatelessWidget {
  const _EmptyTop({
    required this.tag,
    required this.relatedTags,
    required this.onSelectTag,
  });

  final String tag;
  final List<({String tag, int postCount})> relatedTags;
  final ValueChanged<String> onSelectTag;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(30, 42, 30, 30),
      children: [
        Center(
          child: Icon(
            Icons.local_fire_department_outlined,
            size: 38,
            color: DnkColors.gold.withValues(alpha: 0.45),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Chưa có bài nào nổi bật cho #$tag',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: DnkColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Hashtag này còn mới — những tờ giấy đầu tiên đang ở tab “Mới nhất”.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11.5,
            height: 1.55,
            color: DnkColors.textTertiary,
          ),
        ),
        if (relatedTags.isNotEmpty) ...[
          const SizedBox(height: 20),
          _RelatedTags(relatedTags: relatedTags, onSelectTag: onSelectTag),
        ],
      ],
    );
  }
}
