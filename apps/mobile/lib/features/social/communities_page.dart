import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import 'social_v390_api.dart';
import 'social_v390_models.dart';

/// The "Nhóm" (communities) hub — a list of groups plus the one-tap join flow.
///
/// This is the screen the client's "ở mục cộng đồng nên làm thêm gì đó đi"
/// request maps to: a *destination*, not another row on Discover. Every action is
/// real: search hits the backend, join/leave mutates membership, tapping a group
/// opens its own feed.
class CommunitiesPage extends StatefulWidget {
  const CommunitiesPage({super.key, this.embedded = false});

  /// When true the page is rendered inside another page's scroll view (the
  /// Community tab) instead of as a pushed route: no Scaffold chrome, no back
  /// button, and no bottom padding for the nav bar, which the host already
  /// accounts for.
  final bool embedded;

  @override
  State<CommunitiesPage> createState() => _CommunitiesPageState();
}

class _CommunitiesPageState extends State<CommunitiesPage> {
  final TextEditingController _search = TextEditingController();
  List<Community> _items = const [];
  bool _loading = true;
  Object? _error;
  String? _cursor;
  bool _hasMore = false;
  bool _loadingMore = false;

  /// v7.0 — the hub's sort tab. `hot` (nổi bật) is the server default.
  String _sort = 'hot';

  /// Debounce handle for the search box: typing must not fire a request per key.
  Timer? _searchDebounce;

  /// One label per sort tab, in the order they are drawn.
  static const List<({String value, String label, IconData icon})> _sorts = [
    (value: 'hot', label: 'Nổi bật', icon: Icons.local_fire_department_rounded),
    (value: 'new', label: 'Mới', icon: Icons.auto_awesome_rounded),
    (value: 'active', label: 'Sôi nổi', icon: Icons.bolt_rounded),
    (value: 'members', label: 'Đông nhất', icon: Icons.groups_2_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.removeListener(_onSearchChanged);
    _search.dispose();
    super.dispose();
  }

  /// Coalesces keystrokes into one request 350 ms after the user stops typing.
  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _load();
    });
  }

  void _setSort(String sort) {
    if (_sort == sort) return;
    Haptics.tap();
    setState(() {
      _sort = sort;
      // The cursor belongs to the previous sort order; keeping it would ask the
      // server for a page that does not exist under the new order.
      _cursor = null;
      _hasMore = false;
    });
    unawaited(_load());
  }

  SocialV390Api get _api => SocialV390Api(context.api);

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await _api.browseCommunities(
        query: _search.text,
        sort: _sort,
        limit: 20,
      );
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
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
      final page = await _api.browseCommunities(
        query: _search.text,
        sort: _sort,
        cursor: _cursor,
        limit: 20,
      );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _toggleMembership(Community community) async {
    Haptics.tap();
    final joining = !community.isMember;
    final optimistic = community.copyWith(
      isMember: joining,
      memberCount: (community.memberCount + (joining ? 1 : -1)).clamp(0, 1 << 30),
      myRole: joining ? 'member' : null,
    );
    _replace(optimistic);
    try {
      final fresh = await _api.setMembership(community.slug, join: joining);
      if (!mounted) return;
      if (fresh != null) _replace(fresh);
    } catch (error) {
      if (!mounted) return;
      _replace(community);
      showSnack(
        context,
        error is ApiException ? error.friendly : 'Không thay đổi được tư cách thành viên',
        isError: true,
      );
    }
  }

  void _replace(Community next) {
    if (!mounted) return;
    setState(() {
      _items = [
        for (final item in _items) item.id == next.id ? next : item,
      ];
    });
  }

  Future<void> _openCreate() async {
    final created = await showModalBottomSheet<Community?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CreateCommunitySheet(),
    );
    if (created != null && mounted) {
      setState(() => _items = [created, ..._items]);
    }
  }

  void _open(Community community) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => CommunityPage(community: community)),
    );
  }

  /// The search field, shared by the pushed route and the embedded tab.
  Widget _searchField() {
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _load(),
      style: const TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: 13.5,
        color: DnkColors.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: 'Tìm nhóm theo tên…',
        hintStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 13.5,
          color: DnkColors.textTertiary,
        ),
        prefixIcon: const Icon(Icons.search_rounded, size: 19, color: DnkColors.textTertiary),
        isDense: true,
        filled: true,
        fillColor: DnkColors.surface2,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          borderSide: const BorderSide(color: DnkColors.borderSoft),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          borderSide: const BorderSide(color: DnkColors.borderSoft),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          borderSide: const BorderSide(color: DnkColors.gold),
        ),
      ),
    );
  }

  /// Sort pills + the list + the "load more" footer.
  ///
  /// [bottomInset] pads the footer when this renders as a pushed route (under the
  /// nav bar); the embedded tab passes 0 because its host already stops above the
  /// bar.
  Widget _list(double bottomInset) {
    return Column(
      children: [
        // v7.0 — sort tabs. A plain `SegmentedButton` would be too heavy in the
        // brand's dark palette, so these are custom pills: one tap switches the
        // server sort, resets the cursor and refetches.
        SizedBox(
          height: 34,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
            itemCount: _sorts.length,
            separatorBuilder: (_, _) => const SizedBox(width: DnkSpacing.sm),
            itemBuilder: (context, index) {
              final tab = _sorts[index];
              final selected = tab.value == _sort;
              return Semantics(
                button: true,
                selected: selected,
                label: 'Sắp xếp theo ${tab.label}',
                child: GestureDetector(
                  onTap: () => _setSort(tab.value),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected
                          ? DnkColors.gold.withValues(alpha: 0.16)
                          : DnkColors.surface2,
                      borderRadius: BorderRadius.circular(DnkRadius.pill),
                      border: Border.all(
                        color: selected ? DnkColors.gold : DnkColors.borderSoft,
                        width: selected ? 1.2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tab.icon,
                          size: 14,
                          color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          tab.label,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? DnkColors.goldBright : DnkColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: DnkSpacing.sm),
        Expanded(child: _body()),
        if (_hasMore)
          Padding(
            padding: EdgeInsets.only(bottom: bottomInset + DnkSpacing.md),
            child: TextButton(
              onPressed: _loadingMore ? null : _loadMore,
              child: Text(_loadingMore ? 'Đang tải…' : 'Xem thêm nhóm'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.maybeOf(context)?.padding.bottom ?? 0;
    // Embedded inside the Community tab: the host page already provides the
    // Scaffold, the app bar row and the nav-bar padding, so adding a second
    // Scaffold here would double the chrome and push the list under the bar.
    if (widget.embedded) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DnkSpacing.lg,
              DnkSpacing.xs,
              DnkSpacing.sm,
              DnkSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(child: _searchField()),
                IconButton(
                  tooltip: 'Tạo nhóm',
                  onPressed: _openCreate,
                  icon: const Icon(Icons.add_circle_outline_rounded, color: DnkColors.gold),
                ),
              ],
            ),
          ),
          Expanded(child: _list(0)),
        ],
      );
    }
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        backgroundColor: DnkColors.ink.withValues(alpha: 0.92),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Nhóm cộng đồng',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: DnkColors.textPrimary,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Tạo nhóm',
            onPressed: _openCreate,
            icon: const Icon(Icons.add_circle_outline_rounded, color: DnkColors.gold),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DnkSpacing.lg,
              DnkSpacing.sm,
              DnkSpacing.lg,
              DnkSpacing.md,
            ),
            child: _searchField(),
          ),
          Expanded(child: _list(bottomInset)),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) return const _CommunitiesSkeleton();
    if (_error != null) return ErrorPane(error: _error!, onRetry: () => _load());
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.groups_2_outlined,
        title: 'Chưa có nhóm nào',
        message: _search.text.trim().isEmpty
            ? 'Tạo nhóm đầu tiên để mọi người cùng nhau trò chuyện.'
            : 'Không tìm thấy nhóm khớp "${_search.text.trim()}".',
      );
    }
    return RefreshIndicator(
      color: DnkColors.gold,
      backgroundColor: DnkColors.surface2,
      onRefresh: () => _load(silent: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.lg, DnkSpacing.xxl),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: DnkSpacing.md),
        itemBuilder: (context, index) {
          final community = _items[index];
          return FadeSlideIn(
            key: ValueKey<String>('community-${community.id}'),
            index: index % 8,
            offset: 0.02,
            child: _CommunityCard(
              community: community,
              onOpen: () => _open(community),
              onToggle: () => _toggleMembership(community),
            ),
          );
        },
      ),
    );
  }
}

/// One group row: coloured monogram cover, name, description, member count and a
/// join/leave pill.
class _CommunityCard extends StatelessWidget {
  const _CommunityCard({
    required this.community,
    required this.onOpen,
    required this.onToggle,
  });

  final Community community;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final accent = community.accent;
    return PressableScale(
      onTap: onOpen,
      scale: 0.985,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          color: DnkColors.surface,
          border: Border.all(color: accent.withValues(alpha: 0.26)),
          boxShadow: DnkColors.softShadow,
        ),
        padding: const EdgeInsets.all(DnkSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CommunityMonogram(community: community, size: 52),
            const SizedBox(width: DnkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          community.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      if (!community.isPublic) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.lock_outline_rounded, size: 12, color: DnkColors.textTertiary),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    community.description.isEmpty
                        ? '${community.memberLabel} · ${formatCount(community.postCount)} bài viết'
                        : community.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      height: 1.4,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    community.description.isEmpty
                        ? '${formatCount(community.postCount)} bài viết'
                        : '${community.memberLabel} · ${formatCount(community.postCount)} bài viết',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: accent.withValues(alpha: 0.95),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: DnkSpacing.sm),
            _JoinPill(community: community, onTap: onToggle),
          ],
        ),
      ),
    );
  }
}

class _JoinPill extends StatelessWidget {
  const _JoinPill({required this.community, required this.onTap});

  final Community community;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final joined = community.isMember;
    return PressableScale(
      onTap: community.isOwner ? null : onTap,
      scale: 0.94,
      haptic: false,
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : DnkDurations.fast,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          gradient: joined ? null : DnkColors.goldGradient,
          color: joined ? DnkColors.surface3 : null,
          border: Border.all(color: joined ? DnkColors.border : DnkColors.goldBright),
        ),
        child: Text(
          community.isOwner
              ? 'Chủ nhóm'
              : joined
                  ? 'Đã tham gia'
                  : 'Tham gia',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: joined ? DnkColors.textSecondary : DnkColors.textOnGold,
          ),
        ),
      ),
    );
  }
}

class _CommunityMonogram extends StatelessWidget {
  const _CommunityMonogram({required this.community, required this.size});

  final Community community;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = community.accent;
    final cover = community.coverUrl;
    final trimmed = community.name.trim();
    final initial = trimmed.isEmpty ? '?' : trimmed.substring(0, 1).toUpperCase();
    return ClipRRect(
      borderRadius: BorderRadius.circular(DnkRadius.md),
      child: SizedBox(
        width: size,
        height: size,
        child: cover != null && cover.isNotEmpty
            ? RemoteImage(url: cover, fit: BoxFit.cover)
            : DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: 0.85),
                      accent.withValues(alpha: 0.34),
                    ],
                  ),
                ),
                child: Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: size * 0.42,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.ink.withValues(alpha: 0.82),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// One group's page: cover header, stats, join button and its own post feed.
class CommunityPage extends StatefulWidget {
  const CommunityPage({super.key, required this.community});

  final Community community;

  @override
  State<CommunityPage> createState() => _CommunityPageState();
}

class _CommunityPageState extends State<CommunityPage> {
  late Community _community = widget.community;
  List<Post> _posts = const [];
  bool _loading = true;
  Object? _error;
  String? _cursor;
  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  SocialV390Api get _api => SocialV390Api(context.api);

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _api.communityFeed(_community.slug, limit: 20);
      if (!mounted) return;
      setState(() {
        _community = page.community;
        _posts = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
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
    if (!_hasMore) return;
    try {
      final page = await _api.communityFeed(_community.slug, cursor: _cursor, limit: 20);
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
      });
    } catch (_) {
      // Pull-to-refresh recovers.
    }
  }

  Future<void> _toggle() async {
    Haptics.tap();
    final previous = _community;
    final joining = !_community.isMember;
    setState(() {
      _community = _community.copyWith(
        isMember: joining,
        memberCount: (_community.memberCount + (joining ? 1 : -1)).clamp(0, 1 << 30),
        myRole: joining ? 'member' : null,
      );
    });
    try {
      final fresh = await _api.setMembership(previous.slug, join: joining);
      if (!mounted) return;
      if (fresh != null) setState(() => _community = fresh);
    } catch (error) {
      if (!mounted) return;
      setState(() => _community = previous);
      showSnack(
        context,
        error is ApiException ? error.friendly : 'Không thay đổi được tư cách thành viên',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _community.accent;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 190,
            backgroundColor: DnkColors.ink.withValues(alpha: 0.94),
            surfaceTintColor: Colors.transparent,
            flexibleSpace: FlexibleSpaceBar(
              background: _Cover(community: _community, accent: accent),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, DnkSpacing.md, DnkSpacing.lg, DnkSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _community.name,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  if (_community.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      _community.description,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12.5,
                        height: 1.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: DnkSpacing.md),
                  Row(
                    children: [
                      _Stat(label: 'thành viên', value: formatCount(_community.memberCount)),
                      const SizedBox(width: DnkSpacing.xl),
                      _Stat(label: 'bài viết', value: formatCount(_community.postCount)),
                      const Spacer(),
                      SecondaryButton(
                        label: _community.isMember ? 'Rời nhóm' : 'Tham gia',
                        icon: _community.isMember ? Icons.logout_rounded : Icons.add_rounded,
                        onPressed: _community.isOwner ? null : _toggle,
                      ),
                    ],
                  ),
                  const SizedBox(height: DnkSpacing.md),
                  const GoldHairline(opacity: 0.22),
                ],
              ),
            ),
          ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(DnkSpacing.xl),
                child: Center(child: CircularProgressIndicator(color: DnkColors.gold)),
              ),
            )
          else if (_error != null)
            SliverToBoxAdapter(child: ErrorPane(error: _error!, onRetry: _load))
          else if (_posts.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(DnkSpacing.xl),
                child: EmptyState(
                  icon: Icons.article_outlined,
                  title: 'Nhóm chưa có bài viết',
                  message: 'Hãy là người đầu tiên đăng bài trong nhóm này.',
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: _posts.length,
              itemBuilder: (context, index) {
                final post = _posts[index];
                return FadeSlideIn(
                  key: ValueKey<String>('community-post-${post.id}'),
                  index: index % 8,
                  offset: 0.02,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg, vertical: DnkSpacing.sm),
                    child: _CommunityPostTile(post: post),
                  ),
                );
              },
            ),
          if (_hasMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(DnkSpacing.md),
                child: Center(
                  child: TextButton(onPressed: _loadMore, child: const Text('Xem thêm bài viết')),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: DnkSpacing.xxxl)),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.community, required this.accent});

  final Community community;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final cover = community.coverUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null && cover.isNotEmpty)
          RemoteImage(url: cover, fit: BoxFit.cover)
        else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [accent.withValues(alpha: 0.55), DnkColors.ink],
              ),
            ),
          ),
        // Bottom scrim so the pinned title stays readable over any cover.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, DnkColors.ink.withValues(alpha: 0.92)],
              stops: const [0.45, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: DnkColors.textPrimary,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            color: DnkColors.textTertiary,
          ),
        ),
      ],
    );
  }
}

/// Compact post row for the group feed (the full card lives in the main feed and
/// pulls in a lot of controller state this page does not need).
class _CommunityPostTile extends StatelessWidget {
  const _CommunityPostTile({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final author = post.author;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        color: DnkColors.surface,
        border: Border.all(color: DnkColors.borderSoft),
      ),
      padding: const EdgeInsets.all(DnkSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DnkAvatar(imageUrl: author.avatarUrl, size: 30, initials: author.initials),
              const SizedBox(width: DnkSpacing.sm),
              Expanded(
                child: Text(
                  author.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ),
              Text(
                timeAgo(post.createdAt),
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ),
          if (post.content.isNotEmpty) ...[
            const SizedBox(height: DnkSpacing.sm),
            Text(
              post.content,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                height: 1.5,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
          const SizedBox(height: DnkSpacing.sm),
          Row(
            children: [
              const Icon(Icons.favorite_border_rounded, size: 13, color: DnkColors.textTertiary),
              const SizedBox(width: 4),
              Text(
                formatCount(post.likeCount),
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  color: DnkColors.textTertiary,
                ),
              ),
              const SizedBox(width: DnkSpacing.md),
              const Icon(Icons.mode_comment_outlined, size: 13, color: DnkColors.textTertiary),
              const SizedBox(width: 4),
              Text(
                formatCount(post.commentCount),
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Create-group sheet. Pops the created [Community] on success.
class _CreateCommunitySheet extends StatefulWidget {
  const _CreateCommunitySheet();

  @override
  State<_CreateCommunitySheet> createState() => _CreateCommunitySheetState();
}

class _CreateCommunitySheetState extends State<_CreateCommunitySheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  final TextEditingController _slug = TextEditingController();
  bool _isPublic = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _slug.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Tên nhóm phải có ít nhất 2 ký tự');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await SocialV390Api(context.api).createCommunity(
        name: name,
        description: _description.text,
        slug: _slug.text,
        isPublic: _isPublic,
      );
      if (!mounted) return;
      if (created == null) {
        setState(() {
          _saving = false;
          _error = 'Không tạo được nhóm';
        });
        return;
      }
      Navigator.of(context).pop(created);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is ApiException ? error.friendly : 'Không tạo được nhóm';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.maybeOf(context)?.viewInsets.bottom ?? 0;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        padding: const EdgeInsets.all(DnkSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tạo nhóm mới',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: DnkSpacing.md),
            DnkTextField(controller: _name, label: 'Tên nhóm', hint: 'VD: Nhạc trữ tình Việt'),
            const SizedBox(height: DnkSpacing.md),
            DnkTextField(
              controller: _description,
              label: 'Mô tả',
              hint: 'Nhóm này nói về điều gì?',
              maxLines: 3,
            ),
            const SizedBox(height: DnkSpacing.md),
            DnkTextField(
              controller: _slug,
              label: 'Đường dẫn (không bắt buộc)',
              hint: 'vd: nhac-tru-tinh',
            ),
            const SizedBox(height: DnkSpacing.sm),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _isPublic,
              onChanged: (value) => setState(() => _isPublic = value),
              activeThumbColor: DnkColors.gold,
              title: const Text(
                'Nhóm công khai',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textPrimary,
                ),
              ),
              subtitle: const Text(
                'Mọi người có thể tìm và tham gia nhóm.',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: DnkSpacing.sm),
              Text(
                _error!,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  color: DnkColors.danger,
                ),
              ),
            ],
            const SizedBox(height: DnkSpacing.md),
            SizedBox(
              width: double.infinity,
              child: PrimaryButton(
                label: _saving ? 'Đang tạo…' : 'Tạo nhóm',
                onPressed: _saving ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommunitiesSkeleton extends StatelessWidget {
  const _CommunitiesSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.lg, DnkSpacing.xxl),
      itemCount: 5,
      separatorBuilder: (_, _) => const SizedBox(height: DnkSpacing.md),
      itemBuilder: (_, _) => Container(
        height: 92,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          color: DnkColors.surface,
          border: Border.all(color: DnkColors.borderSoft),
        ),
        padding: const EdgeInsets.all(DnkSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ShimmerBox(width: 52, height: 52, radius: 16),
            const SizedBox(width: DnkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ShimmerBox(width: 150, height: 13),
                  const SizedBox(height: 8),
                  const ShimmerBox(width: double.infinity, height: 10),
                  const SizedBox(height: 6),
                  const ShimmerBox(width: 120, height: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Route helper so a rail/tab can navigate without knowing the constructor.
void openCommunities(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const CommunitiesPage()),
  );
}

/// Where the communities hub should be reachable from in the app shell.
const String communitiesRoute = Routes.tabCommunity == 2 ? '/social/discover' : Routes.discover;
