import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/skeletons.dart';
import '../common/ui.dart';
import 'community_api.dart';
import 'community_models.dart';
import 'post_detail_page.dart';

/// **Khám phá cộng đồng** — the public discovery grid.
///
/// A `CustomScrollView` over `SliverGrid`: two columns on a phone, three from
/// 600 dp, four from 900 dp. Data comes from `GET /feed/community`, which is a
/// separate ranked surface from the personal feeds (see
/// `backend/src/services/communityGrid.ts`): media-only, `public`-only, ranked
/// by engagement with a time decay.
///
/// Everything the requirements ask for lives here and nowhere else: pull to
/// refresh, prefetch at 80 % of the list, a skeleton for the first paint, an
/// error state with retry, and an optimistic like that rolls back on failure.
class CommunityFeedPage extends StatefulWidget {
  const CommunityFeedPage({super.key});

  @override
  State<CommunityFeedPage> createState() => _CommunityFeedPageState();
}

class _CommunityFeedPageState extends State<CommunityFeedPage> {
  final ScrollController _scroll = ScrollController();

  List<Post> _items = const [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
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
    if (pos.maxScrollExtent <= 0) return;
    // Prefetch once the reader is inside the last 20 % of what is loaded, so a
    // fast scroll never hits the bottom and waits.
    if (pos.pixels >= pos.maxScrollExtent * 0.8) _loadMore();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await context.api.communityFeed();
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || !_hasMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.api.communityFeed(cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _refresh() async {
    _cursor = null;
    _hasMore = true;
    await _load();
  }

  /// Optimistic like: the icon flips now, the rollback is silent (the card is
  /// the feedback — a toast on a failed like in a grid is noise).
  Future<void> _toggleLike(Post post) async {
    final wasLiked = post.likedByMe;
    final next = post.copyWith(
      likedByMe: !wasLiked,
      likeCount: (post.likeCount + (wasLiked ? -1 : 1)).clamp(0, 1 << 30),
    );
    setState(() => _replace(next));
    if (!wasLiked) Haptics.tap();
    try {
      final state = wasLiked
          ? await CommunityApi(context.api).unreact(post.id)
          : await CommunityApi(context.api).react(post.id, ReactionKind.like);
      if (!mounted) return;
      setState(
        () => _replace(
          next.copyWith(
            likedByMe: state.mine != null,
            likeCount: state.total,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _replace(post));
    }
  }

  void _replace(Post post) {
    _items = [
      for (final item in _items) item.id == post.id ? post : item,
    ];
  }

  void _open(Post post) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(postId: post.id),
      ),
    );
  }

  int get _columns {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 900) return 4;
    if (width >= 600) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Khám phá'),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: palette.accent,
        backgroundColor: palette.surface2,
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            if (_loading)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                sliver: SliverToBoxAdapter(
                  child: SkeletonPhotoGrid(
                    count: _columns * 3,
                    crossAxisCount: _columns,
                    spacing: 10,
                  ),
                ),
              )
            else if (_error != null && _items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorPane(error: _error!, onRetry: _load),
              )
            else if (_items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.explore_outlined,
                  title: 'Chưa có gì để khám phá',
                  message: 'Khi mọi người đăng ảnh công khai, chúng sẽ hiện ở đây.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: _columns,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.78,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final post = _items[index];
                      return _GridTile(
                        key: ValueKey<String>('community-${post.id}'),
                        post: post,
                        onTap: () => _open(post),
                        onLike: () => _toggleLike(post),
                      );
                    },
                    childCount: _items.length,
                  ),
                ),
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
              )
            else if (!_hasMore && _items.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 16, 0, 26),
                  child: Center(
                    child: Text(
                      '— bạn đã xem hết —',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: DnkColors.textTertiary.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 26)),
          ],
        ),
      ),
    );
  }
}

/// One square tile: cover image, author, like affordance and media count.
class _GridTile extends StatelessWidget {
  const _GridTile({
    super.key,
    required this.post,
    required this.onTap,
    required this.onLike,
  });

  final Post post;
  final VoidCallback onTap;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final cover = post.imageUrls.isEmpty ? null : post.imageUrls.first;
    return Semantics(
      button: true,
      label:
          'Ảnh của ${post.author.displayName}, '
          '${post.likeCount} lượt thích, ${post.commentCount} bình luận',
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  color: DnkColors.surface2,
                  child: cover == null
                      ? const _TextTile()
                      : RemoteImage(
                          url: cover,
                          fallbackIcon: Icons.auto_awesome_rounded,
                        ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0x33000000),
                        Color(0xC6000000),
                      ],
                      stops: [0.42, 0.66, 1.0],
                    ),
                  ),
                ),
                if (post.imageUrls.length > 1)
                  Positioned(
                    top: 7,
                    right: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.collections_rounded,
                            size: 10,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${post.imageUrls.length}',
                            style: const TextStyle(
                              fontSize: 9,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (post.isFollowersOnly)
                  const Positioned(
                    top: 7,
                    left: 7,
                    child: Icon(
                      Icons.lock_rounded,
                      size: 12,
                      color: DnkColors.goldBright,
                    ),
                  ),
                // ---- author + engagement
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 7,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (post.content.trim().isNotEmpty)
                        Text(
                          post.content.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10.5,
                            height: 1.32,
                            color: Colors.white,
                          ),
                        ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          DnkAvatar(
                            imageUrl: context.api.absoluteUrl(
                              post.author.avatarUrl,
                            ),
                            initials: post.author.initials,
                            size: 18,
                            borderColor: DnkColors.gold.withValues(alpha: 0.5),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              post.author.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: onLike,
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    post.likedByMe
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 12,
                                    color: post.likedByMe
                                        ? DnkColors.heart
                                        : Colors.white.withValues(alpha: 0.8),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    formatCount(post.likeCount),
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: Colors.white.withValues(
                                        alpha: 0.85,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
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
        ),
      ),
    );
  }
}

/// Cover-less tile: the caption is the picture.
class _TextTile extends StatelessWidget {
  const _TextTile();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [DnkColors.surface3, DnkColors.surface2, DnkColors.ink2],
        ),
      ),
    );
  }
}
