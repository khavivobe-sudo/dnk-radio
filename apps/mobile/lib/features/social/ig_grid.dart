import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/ui.dart';
import 'ig_post_menu.dart';
import 'post_detail_page.dart';

typedef IgPostPageFetcher =
    Future<({List<Post> items, String? nextCursor})> Function(String? cursor);

/// Reusable “lantern grid” of posts used by Explore, Hashtags, Saved, Archive.
///
/// A two-column staggered layout (deterministic heights) with graceful empty /
/// error states and cursor paging loaded when the user nears the bottom.
class IgPostGrid extends StatefulWidget {
  const IgPostGrid({
    super.key,
    required this.fetch,
    this.header,
    this.emptyTitle = 'Chưa có gì ở đây',
    this.emptyMessage = 'Hãy quay lại sau nhé.',
    this.archivedContext = false,
    this.refreshTick = 0,
    this.columns = 2,
  });

  final IgPostPageFetcher fetch;
  final Widget? header;
  final String emptyTitle;
  final String emptyMessage;
  final bool archivedContext;

  /// Bump to force a reload (used by the Explore refresh button / collection
  /// event bus); the widget compares the value in [IgPostGridState].
  final int refreshTick;

  /// Number of staggered columns (2 on phones, 3 on wider screens).
  final int columns;

  @override
  State<IgPostGrid> createState() => _IgPostGridState();
}

class _IgPostGridState extends State<IgPostGrid> {
  final ScrollController _scroll = ScrollController();
  List<Post> _posts = const [];
  String? _cursor;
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
  void didUpdateWidget(covariant IgPostGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick ||
        oldWidget.fetch != widget.fetch) {
      _cursor = null;
      _load(silent: true);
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
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 420) {
      _loadMore();
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final page = await widget.fetch(null);
      if (!mounted) return;
      setState(() {
        _posts = page.items.where((p) => !p.isLocked).toList(growable: false);
        _cursor = page.nextCursor;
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

  Future<void> _loadMore() async {
    if (_loadingMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.fetch(_cursor);
      if (!mounted) return;
      final seen = <String>{for (final p in _posts) p.id};
      setState(() {
        _posts = [
          ..._posts,
          for (final p in page.items)
            if (!p.isLocked && seen.add(p.id)) p,
        ];
        _cursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _refresh() async {
    _cursor = null;
    await _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return RefreshIndicator(
      color: palette.accent,
      backgroundColor: palette.surface2,
      onRefresh: _refresh,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          if (widget.header != null) SliverToBoxAdapter(child: widget.header),
          if (_loading)
            const SliverToBoxAdapter(child: _GridSkeleton())
          else if (_error != null && _posts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorPane(error: _error!, onRetry: _load),
            )
          else if (_posts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.photo_library_outlined,
                title: widget.emptyTitle,
                message: widget.emptyMessage,
              ),
            )
          else
            SliverToBoxAdapter(child: _masonry(context)),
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
          const SliverToBoxAdapter(child: SizedBox(height: 30)),
        ],
      ),
    );
  }

  Widget _masonry(BuildContext context) {
    const heights = [232.0, 168.0, 204.0, 146.0, 188.0, 220.0];
    final colCount = widget.columns.clamp(2, 4);
    final columns = List<List<Widget>>.generate(colCount, (_) => <Widget>[]);
    final visible = _posts.where((p) => !p.isLocked).toList(growable: false);
    for (var i = 0; i < visible.length; i++) {
      final tile = Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: IgPostTile(
          post: visible[i],
          height: heights[i % heights.length],
          archivedContext: widget.archivedContext,
        ),
      );
      columns[i % colCount].add(tile);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var c = 0; c < colCount; c++) ...[
            if (c > 0) const SizedBox(width: 10),
            Expanded(child: Column(children: columns[c])),
          ],
        ],
      ),
    );
  }
}

/// One lantern tile in the staggered grid.
class IgPostTile extends StatelessWidget {
  const IgPostTile({
    super.key,
    required this.post,
    required this.height,
    this.archivedContext = false,
  });

  final Post post;
  final double height;
  final bool archivedContext;

  @override
  Widget build(BuildContext context) {
    if (post.isLocked) return const SizedBox.shrink();
    final hasImage = post.imageUrls.isNotEmpty;
    final radius = BorderRadius.circular(16);
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PostDetailPage(postId: post.id),
          ),
        );
      },
      onLongPress: () => showIgPostMenu(
        context,
        post: post,
        archivedContext: archivedContext,
      ),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: DnkColors.borderSoft),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasImage)
              RemoteImage(
                url: post.imageUrls.first,
                fallbackIcon: Icons.auto_awesome_rounded,
              )
            else
              _QuoteTile(post: post),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x00000000),
                    Color(0x22000000),
                    Color(0xC9000000),
                  ],
                  stops: [0.45, 0.68, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 9,
              right: 9,
              bottom: 8,
              child: Row(
                children: [
                  DnkAvatar(
                    imageUrl: context.api.absoluteUrl(post.author.avatarUrl),
                    initials: post.author.initials,
                    size: 22,
                    borderColor: DnkColors.gold.withValues(alpha: 0.5),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      post.author.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Icon(
                    post.likedByMe
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 11,
                    color: post.likedByMe
                        ? DnkColors.heart
                        : Colors.white.withValues(alpha: 0.75),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    formatCount(post.likeCount),
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
            if (post.imageUrls.length > 1)
              Positioned(
                right: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.filter_none_rounded,
                    size: 11,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuoteTile extends StatelessWidget {
  const _QuoteTile({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 34),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2035), Color(0xFF1A1424), Color(0xFF120E1B)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.format_quote_rounded,
            size: 18,
            color: DnkColors.gold,
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              post.content.isEmpty ? 'Một khoảng lặng.' : post.content,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Playfair',
                fontSize: 13,
                height: 1.55,
                color: Color(0xFFF1E4CB),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _column([232, 168, 204])),
          const SizedBox(width: 10),
          Expanded(child: _column([188, 232, 146])),
        ],
      ),
    );
  }

  Widget _column(List<double> heights) {
    return Column(
      children: [
        for (final height in heights)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: DnkColors.surface2,
                border: Border.all(color: DnkColors.borderSoft),
              ),
            ),
          ),
      ],
    );
  }
}
