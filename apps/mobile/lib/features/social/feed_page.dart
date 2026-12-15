import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../chat/dm_entry.dart';
import '../chat/dm_inbox_state.dart';
import '../profile/user_profile_page.dart';
import '../search/search_page.dart';
import '../settings/report_page.dart';
import 'activity_page.dart';
import 'community_api.dart';
import 'community_models.dart';
import 'create_post_page.dart';
import 'decree147_gate.dart';
import 'discover_page.dart';
import 'feed_super_widgets.dart';
import 'ig_caption.dart';
import 'ig_post_menu.dart';
import 'locked_post_card.dart';
import 'ig_routes.dart';
import 'post_detail_page.dart';
import 'poll_widget.dart';
import 'reaction_bar.dart';
import 'repost_sheet.dart';
import 'social_v390_api.dart';
import 'social_v390_models.dart';
import 'share_sheet.dart';
import 'stories_rail.dart';
import 'stream_scene.dart';
import 'suggested_user_card.dart';
import 'v6_social_retention_widgets.dart';

/// The four inner tabs of the feed.
enum FeedTab {
  forYou('Dành cho bạn', Icons.auto_awesome_rounded),
  following('Đang theo dõi', Icons.nights_stay_outlined),
  audio('Giọng nói', Icons.graphic_eq_rounded),
  trending('Thịnh hành', Icons.local_fire_department_rounded);

  const FeedTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// “Dòng trôi” — the drifting stream, now with a full social toolkit.
///
/// Three sub-tabs (**Dành cho bạn / Đang theo dõi / Thịnh hành**), and every
/// card carries a six-emoji reaction bar, a bookmark that flips instantly, a
/// share sheet, a live "X người đang xem" presence line and a comment shortcut.
///
/// Data flow stays real: `api.feed(filter:)` for the two personal tabs,
/// `/social/trending-posts` for the trending tab, and one batched
/// `/social/reactions` call hydrates every visible card's reaction state.
class FeedPage extends StatefulWidget {
  const FeedPage({super.key, this.scrollToTopSignal});

  final Listenable? scrollToTopSignal;

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _parallax = ValueNotifier<double>(0);

  FeedTab _tab = FeedTab.forYou;
  bool _loading = true;
  Object? _error;
  List<Post> _posts = const [];
  Map<String, ReactionState> _reactions = const {};
  final Set<String> _saved = <String>{};
  Map<String, int> _shares = const {};
  String? _cursor;
  bool _hasMore = true;
  bool _loadingMore = false;

  /// Viewer counts per post, from presence ("X người đang xem").
  Map<String, int> _viewers = const {};
  Map<String, String> _liveRoomByUser = const {};
  List<LiveFollowedDjItem> _followingLiveDjs = const [];
  List<Moment24hItem> _moments24h = const [];
  int _clockNowMs = DateTime.now().millisecondsSinceEpoch;
  DmInboxState? _dmInbox;
  Timer? _presenceTimer;

  void _onDmChanged() {
    if (mounted) setState(() {});
  }

  void _onScrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 36) return;
    unawaited(
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    widget.scrollToTopSignal?.addListener(_onScrollToTop);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _dmInbox = DmInboxState.ensure(
        api: context.api,
        socket: context.sock,
        myId: context.read<AuthState>().user?.id,
      );
      _dmInbox!.addListener(_onDmChanged);
      _load();
      _refreshPresence();
      _loadV6Rails();
    });
    // Presence is cheap but not free: one poll every 25 s while the page lives.
    // Also evicts expired 24h moments locally on every tick even when offline.
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) {
        _evictExpiredMoments();
        if (!mounted || !context.api.hasSession) return;
        _refreshPresence();
        _loadV6Rails();
      },
    );
  }

  void _evictExpiredMoments() {
    if (!mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_moments24h.isEmpty) {
      _clockNowMs = now;
      return;
    }
    final stillActive = _moments24h
        .where((m) => !m.isExpired(now))
        .toList(growable: false);
    // Always tick `_clockNowMs` while moments are displayed so countdown pills
    // ("5h 12p") and 24h progress bars update smoothly and evict right at 24h.
    setState(() {
      _clockNowMs = now;
      _moments24h = stillActive;
    });
  }

  Future<void> _loadV6Rails() async {
    if (!mounted || !context.api.hasSession) return;
    final api = context.api;
    try {
      final liveRaw = await api.fetchFollowingLiveRooms();
      final momentsRaw = await api.fetchMoments24hFeed();
      if (!mounted) return;
      setState(() {
        _followingLiveDjs = [
          for (final item in liveRaw)
            if ('${item['roomId'] ?? item['id'] ?? ''}'.isNotEmpty)
              (() {
                final dj = item['dj'] is Map ? item['dj'] as Map : null;
                return LiveFollowedDjItem(
                  roomId: '${item['roomId'] ?? item['id']}',
                  userId: '${dj?['id'] ?? item['userId'] ?? ''}',
                  displayName:
                      '${dj?['displayName'] ?? item['displayName'] ?? 'DJ'}',
                  avatarUrl: (dj?['avatarUrl'] ?? item['avatarUrl'])
                      ?.toString(),
                  roomTitle: '${item['title'] ?? item['roomTitle'] ?? ''}',
                  aiTopicSummary:
                      '${item['aiSummary'] ?? item['aiTopicSummary'] ?? ''}',
                );
              })(),
        ];
        final now = DateTime.now().millisecondsSinceEpoch;
        _clockNowMs = now;
        _moments24h = [
          for (final m in momentsRaw)
            (() {
              final author = m['author'] is Map ? m['author'] as Map : null;
              return Moment24hItem(
                id: '${m['id'] ?? ''}',
                authorId: '${author?['id'] ?? m['userId'] ?? ''}',
                authorName:
                    '${author?['displayName'] ?? author?['username'] ?? m['authorName'] ?? m['displayName'] ?? 'Bạn bè'}',
                authorAvatarUrl: (author?['avatarUrl'] ?? m['avatarUrl'])?.toString(),
                caption: '${m['caption'] ?? ''}',
                mediaUrl: '${m['mediaUrl'] ?? ''}',
                mediaType: '${m['mediaType'] ?? 'webp'}',
                expiresAtMs: (m['expiresAt'] as num?)?.toInt() ?? 0,
                createdAtMs: (m['createdAt'] as num?)?.toInt(),
              );
            })(),
        ].where((m) => !m.isExpired(now)).toList(growable: false);
      });
    } catch (_) {
      // Best-effort rail hydration (graceful offline/test fallback)
    }
  }

  Future<void> _openCreateMoment24h() async {
    Haptics.tap();
    final captionCtrl = TextEditingController();
    Uint8List? pickedBytes;
    String pickedMime = 'image/jpeg';
    bool dialogOpen = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: DnkColors.surface2,
          title: const Text('Thả trôi khoảnh khắc 24 giờ'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Chỉ hiển thị riêng tư cho bạn bè đã Follow 2 chiều với bạn và tự động tan biến sau 24 giờ.',
                  style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () async {
                    try {
                      final file = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        maxWidth: 1280,
                        imageQuality: 85,
                        requestFullMetadata: false,
                      );
                      if (file == null) return;
                      final rawBytes = Uint8List.fromList(await file.readAsBytes());
                      final normalized = await normalizePickedImageBytes(
                        rawBytes,
                        name: file.name,
                        hintedMime: file.mimeType,
                        maxDimension: 1280,
                      );
                      if (!dialogOpen || !ctx.mounted) return;
                      setDialogState(() {
                        pickedBytes = normalized.bytes;
                        pickedMime = normalized.mimeType;
                      });
                    } catch (_) {
                      if (mounted) {
                        showSnack(
                          context,
                          'Không đọc được ảnh vừa chọn, hãy thử ảnh khác.',
                          isError: true,
                        );
                      }
                    }
                  },
                  child: Container(
                    height: 132,
                    decoration: BoxDecoration(
                      color: DnkColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: DnkColors.borderSoft),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: pickedBytes != null
                        ? Image.memory(pickedBytes!, fit: BoxFit.cover)
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_outlined,
                                color: DnkColors.gold,
                                size: 28,
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Chọn ảnh khoảnh khắc',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: DnkColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: captionCtrl,
                  maxLength: 160,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'Viết đôi dòng gửi bạn thân đêm nay...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Huỷ'),
            ),
            ElevatedButton(
              onPressed: pickedBytes == null
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: const Text('Thả trôi'),
            ),
          ],
        ),
      ),
    );
    dialogOpen = false;
    final text = captionCtrl.text.trim();
    captionCtrl.dispose();
    if (confirmed != true || pickedBytes == null || !mounted) return;

    try {
      final uploaded = await context.api.uploadImage(
        bytes: pickedBytes!,
        mimeType: pickedMime,
        purpose: 'post',
      );
      if (!mounted) return;
      await context.api.createMoment24h(
        mediaUrl: uploaded.url,
        mediaType: pickedMime == 'image/webp' ? 'webp' : 'image',
        durationMs: 0,
        caption: text.isEmpty ? 'Khoảnh khắc đêm khuya ✨' : text,
      );
      if (!mounted) return;
      showSnack(context, 'Đã thả khoảnh khắc 24h cho bạn bè Follow 2 chiều!');
      unawaited(_loadV6Rails());
    } on ApiException catch (e) {
      if (!mounted) return;
      if (await handleDecree147Error(context, e)) return;
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Không tải được khoảnh khắc 24h.', isError: true);
    }
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    widget.scrollToTopSignal?.removeListener(_onScrollToTop);
    _dmInbox?.removeListener(_onDmChanged);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _parallax.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    _parallax.value = (pos.pixels / 520).clamp(0.0, 2.4);
    if (pos.pixels > pos.maxScrollExtent - 460 && !_loadingMore && _hasMore) {
      _loadMore();
    }
  }

  /// "Ai đang xem" — the live rooms' viewer counts, keyed by room id. Posts do
  /// not have a per-post presence channel, so the card shows the room count
  /// when the author is broadcasting and the post belongs to that live session.
  Future<void> _refreshPresence() async {
    if (!mounted || !context.api.hasSession) return;
    try {
      final nearby = await CommunityApi(context.api).peopleNearby(limit: 20);
      if (!mounted) return;
      final map = <String, int>{};
      final liveRooms = <String, String>{};
      for (final room in nearby.rooms) {
        final djId = room.dj?.id;
        if (djId == null || djId.isEmpty) continue;
        map[djId] = room.listenerCount;
        liveRooms[djId] = room.id;
      }
      setState(() {
        _viewers = map;
        _liveRoomByUser = {
          ...liveRooms,
          for (final d in _followingLiveDjs)
            if (d.userId.isNotEmpty && d.roomId.isNotEmpty) d.userId: d.roomId,
        };
      });
    } catch (_) {
      // Presence is a nice-to-have; never surface an error for it.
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
      final page = _tab == FeedTab.trending
          ? await CommunityApi(context.api).trendingPosts(limit: 20)
          : await context.api.feed(
              limit: 20,
              filter: _tab == FeedTab.following ? 'following' : 'all',
            );
      if (!mounted) return;
      final rawItems = page.items;
      final items = _tab == FeedTab.audio
          ? rawItems.where((p) => PostVoiceNote.hasVoice(p.content)).toList(growable: false)
          : rawItems;
      setState(() {
        _posts = items;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
        _saved.clear();
      });
      await _hydrateReactions(items);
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

  /// One batched request fills the reaction bar *and* the bookmark state of
  /// every card on screen, so a page of 20 posts costs exactly one request.
  Future<void> _hydrateReactions(List<Post> posts) async {
    if (posts.isEmpty) return;
    try {
      final states = await CommunityApi(
        context.api,
      ).reactionSummaries(posts.map((post) => post.id).toList());
      if (!mounted) return;
      final shares = <String, int>{};
      final saved = <String>{};
      for (final entry in states.entries) {
        shares[entry.key] = entry.value.shareCount;
        if (entry.value.savedByMe) saved.add(entry.key);
      }
      setState(() {
        _reactions = {..._reactions, ...states};
        _shares = {..._shares, ...shares};
        _saved.addAll(saved);
      });
    } catch (_) {
      // The bar simply starts empty; a tap still works (optimistic + server).
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = _tab == FeedTab.trending
          ? await CommunityApi(
              context.api,
            ).trendingPosts(cursor: _cursor, limit: 20)
          : await context.api.feed(
              cursor: _cursor,
              limit: 20,
              filter: _tab == FeedTab.following ? 'following' : 'all',
            );
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
      await _hydrateReactions(page.items);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(
        context,
        error is ApiException ? error.friendly : 'Không tải thêm được bài viết.',
        isError: true,
      );
    }
  }

  void _selectTab(FeedTab tab) {
    if (tab == _tab) return;
    Haptics.tap();
    setState(() {
      _tab = tab;
      _posts = const [];
      _reactions = const {};
      _saved.clear();
      _shares = const {};
      _cursor = null;
      _hasMore = true;
    });
    _load();
  }

  Future<void> _compose() async {
    Haptics.tap();
    final created = await Navigator.of(context).push<Post>(
      MaterialPageRoute<Post>(builder: (_) => const CreatePostPage()),
    );
    if (created == null || !mounted) return;
    setState(() => _posts = [created, ..._posts]);
    showSnack(context, 'Đã thả một tờ giấy xuống dòng');
  }

  void _update(Post post) {
    final index = _posts.indexWhere((item) => item.id == post.id);
    if (index < 0) return;
    setState(() {
      final next = List<Post>.of(_posts);
      next[index] = post;
      _posts = next;
    });
  }

  void _remove(String id) {
    setState(() => _posts = _posts.where((item) => item.id != id).toList());
  }

  Future<void> _toggleSave(Post post) async {
    Haptics.tap();
    final saved = _saved.contains(post.id);
    final api = CommunityApi(context.api);
    // Optimistic: the icon flips before the round-trip.
    setState(() {
      if (saved) {
        _saved.remove(post.id);
      } else {
        _saved.add(post.id);
      }
    });
    try {
      await api.toggleSaved(post.id, currentlySaved: saved);
      if (!mounted) return;
      showSnack(context, saved ? 'Đã bỏ lưu bài viết' : 'Đã lưu bài viết');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (saved) {
          _saved.add(post.id);
        } else {
          _saved.remove(post.id);
        }
      });
      showSnack(
        context,
        error is ApiException ? error.friendly : 'Không lưu được bài viết.',
        isError: true,
      );
    }
  }

  Future<void> _share(Post post) async {
    final count = await showShareSheet(context, post: post);
    if (count == null || !mounted) return;
    setState(() => _shares = {..._shares, post.id: count});
  }

  void _openPost(Post post) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PostDetailPage(postId: post.id)),
    );
  }

  void _openAuthor(Post post) {
    if (post.author.id.isEmpty) return;
    Haptics.tap();
    // 1-Tap Direct Room Jump: when an author is currently broadcasting Live,
    // jump straight into their live room without an intermediate profile detour!
    if (post.author.isLive && (post.author.liveRoomId ?? '').isNotEmpty) {
      AppNav.push(
        Routes.liveRoom,
        args: LiveRoomArgs(roomId: post.author.liveRoomId!),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfilePage(userId: post.author.id),
      ),
    );
  }

  void _openSearch() {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SearchPage()),
    );
  }

  void _openDiscover() {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const DiscoverPage()),
    );
  }

  void _openActivity() {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ActivityPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final palette = DayPhaseScope.paletteOf(context);
    final composerLift = viewInsets > 0
        ? viewInsets + 10
        : kShellNavHeight + bottomInset + 12;

    return Scaffold(
      backgroundColor: palette.ink,
      body: Stack(
        children: [
          Positioned.fill(child: NightRiverBackground(scroll: _parallax)),
          RefreshIndicator(
            color: palette.accent,
            backgroundColor: palette.surface2,
            strokeWidth: 2.2,
            displacement: 52,
            onRefresh: () => _load(silent: true),
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                _streamAppBar(),
                if (_tab != FeedTab.trending && _followingLiveDjs.isNotEmpty)
                  SliverToBoxAdapter(
                    child: FollowingLiveDotBar(
                      items: _followingLiveDjs,
                      onJumpDirectlyToRoom: (roomId) {
                        Haptics.tap();
                        AppNav.push(
                          Routes.liveRoom,
                          args: LiveRoomArgs(roomId: roomId),
                        );
                      },
                    ),
                  ),
                if (_tab == FeedTab.forYou || _tab == FeedTab.following)
                  const SliverToBoxAdapter(child: StoriesRail()),
                if (_tab == FeedTab.forYou || _tab == FeedTab.following)
                  SliverToBoxAdapter(
                    child: Moments24hMutualRail(
                      moments: _moments24h,
                      nowMs: _clockNowMs,
                      onCreateTap: _openCreateMoment24h,
                      resolveUrl: context.api.absoluteUrl,
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 8),
                    child: TrendingVibeStrip(
                      onSelectHashtag: (tag) => openHashtag(context, tag),
                    ),
                  ),
                ),
                if (_loading)
                  const SliverToBoxAdapter(child: _StreamSkeleton())
                else if (_error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ErrorPane(error: _error!, onRetry: _load),
                  )
                else if (_posts.isEmpty)
                  SliverToBoxAdapter(
                    child: _EmptyStream(
                      tab: _tab,
                      onCompose: _compose,
                      onDiscover: _openDiscover,
                      onSearch: _openSearch,
                      onChanged: () => _load(silent: true),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    sliver: SliverList.builder(
                      itemCount: _posts.length,
                      itemBuilder: (context, index) {
                        final post = _posts[index];
                        // v5.1.0 — a followers-only post the viewer may not read
                        // renders as a locked card. The body is already absent
                        // from the payload, so there is nothing to leak here.
                        final Widget card = post.isLocked
                            ? LockedPostCard(
                                key: ValueKey<String>('locked-${post.id}'),
                                post: post,
                                onAuthorTap: () => _openAuthor(post),
                                onUnlocked: (unlocked) => setState(() {
                                  _posts = [
                                    for (final p in _posts)
                                      p.id == unlocked.id ? unlocked : p,
                                  ];
                                }),
                              )
                            : _DriftPostCard(
                                key: ValueKey<String>(post.id),
                                post: post,
                                reaction:
                                    _reactions[post.id] ?? ReactionState.empty,
                                saved: _saved.contains(post.id),
                                shareCount: _shares[post.id] ?? 0,
                                viewers: _viewers[post.author.id] ?? 0,
                                liveRoomId: _liveRoomByUser[post.author.id],
                                onOpen: () => _openPost(post),
                                onAuthorTap: () => _openAuthor(post),
                                onChanged: _update,
                                onDeleted: _remove,
                                onToggleSave: () => _toggleSave(post),
                                onShare: () => _share(post),
                                onReactionChanged: (state) => setState(
                                  () => _reactions = {
                                    ..._reactions,
                                    post.id: state,
                                  },
                                ),
                              );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: FadeSlideIn(
                            key: ValueKey<String>('drift-${post.id}'),
                            index: index % 8,
                            offset: 0.03,
                            child: InViewport(
                              builder: (context, visible) => TickerMode(
                                enabled: visible,
                                child: card,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (_loadingMore)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Center(child: _InkSpinner()),
                    ),
                  )
                else if (!_hasMore && _posts.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
                      child: Column(
                        children: [
                          const OrnamentDivider(width: 80, opacity: 0.28),
                          const SizedBox(height: 8),
                          Text(
                            _tab == FeedTab.trending
                                ? '— hết những tờ giấy được yêu nhất —'
                                : '— hết đoạn sông này —',
                            style: InkType.caption.copyWith(
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                SliverToBoxAdapter(child: SizedBox(height: composerLift + 86)),
              ],
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: 16,
            right: 16,
            bottom: composerLift,
            child: _ComposerBar(onTap: _compose),
          ),
        ],
      ),
    );
  }

  Widget _streamAppBar() {
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 66,
      backgroundColor: StreamPalette.night0.withValues(alpha: 0.55),
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      titleSpacing: 18,
      flexibleSpace: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                StreamPalette.night0.withValues(alpha: 0.92),
                StreamPalette.night0.withValues(alpha: 0.35),
                Colors.transparent,
              ],
              stops: const [0.0, 0.6, 1.0],
            ),
          ),
        ),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Dòng trôi',
            style: InkType.serif(21, color: StreamPalette.paper),
          ),
          const SizedBox(height: 1),
          Text(
            'giấy đèn trên sông đêm',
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
        _StreamIconButton(
          icon: Icons.explore_outlined,
          tooltip: 'Khám phá',
          onTap: _openDiscover,
        ),
        _StreamIconButton(
          icon: Icons.search_rounded,
          tooltip: 'Tìm kiếm',
          onTap: _openSearch,
        ),
        _StreamIconButton(
          icon: Icons.favorite_border_rounded,
          tooltip: 'Hoạt động',
          onTap: _openActivity,
        ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            _StreamIconButton(
              icon: Icons.chat_bubble_outline_rounded,
              tooltip: 'Tin nhắn',
              onTap: () => openDmInbox(context),
            ),
            if ((_dmInbox?.unreadTotal ?? 0) > 0)
              Positioned(
                right: 6,
                top: 6,
                child: IgnorePointer(
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: DnkColors.live,
                    ),
                  ),
                ),
              ),
          ],
        ),
        _StreamIconButton(
          icon: Icons.edit_note_rounded,
          tooltip: 'Thả chữ',
          onTap: _compose,
        ),
        const SizedBox(width: 8),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(
            children: [
              for (final tab in FeedTab.values) ...[
                _StreamFilter(
                  label: tab.label,
                  icon: tab.icon,
                  selected: _tab == tab,
                  onTap: () => _selectTab(tab),
                ),
                if (tab != FeedTab.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// post card
// ============================================================================

class _DriftPostCard extends StatefulWidget {
  const _DriftPostCard({
    super.key,
    required this.post,
    required this.reaction,
    required this.saved,
    required this.shareCount,
    required this.viewers,
    this.liveRoomId,
    required this.onOpen,
    required this.onAuthorTap,
    required this.onChanged,
    required this.onDeleted,
    required this.onToggleSave,
    required this.onShare,
    required this.onReactionChanged,
  });

  final Post post;
  final ReactionState reaction;
  final bool saved;
  final int shareCount;

  /// Live viewer count for the author's room (0 = not broadcasting).
  final int viewers;
  final String? liveRoomId;

  final VoidCallback onOpen;
  final VoidCallback onAuthorTap;
  final ValueChanged<Post> onChanged;
  final ValueChanged<String> onDeleted;
  final VoidCallback onToggleSave;
  final VoidCallback onShare;
  final ValueChanged<ReactionState> onReactionChanged;

  @override
  State<_DriftPostCard> createState() => _DriftPostCardState();
}

class _DriftPostCardState extends State<_DriftPostCard>
    with TickerProviderStateMixin {
  late Post _post = widget.post;
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 940),
  );
  late final AnimationController _heartBurst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 680),
  );
  final PageController _pages = PageController();
  final TextEditingController _quickCommentCtrl = TextEditingController();
  int _page = 0;
  bool _showQuickComment = false;
  bool _sendingQuickComment = false;

  /// v3.9.0: the poll attached to this post (null = no poll).
  PostPoll? _poll;

  /// v3.9.0: how many times this post has been reposted/quoted.
  int _repostCount = 0;

  @override
  void initState() {
    super.initState();
    // One extra round-trip per card is too expensive for a scrolling feed, so the
    // poll/repost hydration is deferred until the first build after layout and
    // only for cards that are actually mounted.
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadExtras());
  }

  /// Hydrate the additive v3.9.0 fields (poll + repost count).
  ///
  /// Both are optional: a backend without them returns no `poll` key and simply
  /// leaves the section out, so the card behaves exactly as it did before.
  Future<void> _loadExtras() async {
    if (!mounted) return;
    try {
      final api = SocialV390Api(context.api);
      final poll = await api.pollOf(_post.id);
      if (!mounted) return;
      if (poll != null) setState(() => _poll = poll);
    } catch (_) {
      // Additive feature; never surface an error for a missing poll.
    }
  }

  Future<void> _openRepost() async {
    final reposted = await showRepostSheet(
      context,
      postId: _post.id,
      authorName: _post.author.displayName,
    );
    if (!reposted || !mounted) return;
    setState(() => _repostCount += 1);
  }

  @override
  void didUpdateWidget(covariant _DriftPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.post;
    final next = widget.post;
    if (previous.id != next.id ||
        previous.likedByMe != next.likedByMe ||
        previous.likeCount != next.likeCount ||
        previous.commentCount != next.commentCount) {
      setState(() => _post = next);
    }
  }

  @override
  void dispose() {
    _flight.dispose();
    _heartBurst.dispose();
    _pages.dispose();
    _quickCommentCtrl.dispose();
    super.dispose();
  }

  Future<void> _doubleTapHeart() async {
    Haptics.heavy();
    _heartBurst.forward(from: 0);
    _flight.forward(from: 0);
    if (widget.reaction.mine == ReactionKind.love) return;
    final optimistic = widget.reaction.withReaction(ReactionKind.love);
    widget.onReactionChanged(optimistic);
    try {
      final server = await CommunityApi(context.api).react(_post.id, ReactionKind.love);
      if (mounted) widget.onReactionChanged(server);
    } catch (_) {
      // Best-effort — keep optimistic state or next refresh corrects.
    }
  }

  Future<void> _submitQuickComment() async {
    final text = _quickCommentCtrl.text.trim();
    if (text.isEmpty || _sendingQuickComment) return;
    Haptics.tap();
    setState(() => _sendingQuickComment = true);
    try {
      await context.api.addComment(_post.id, text);
      if (!mounted) return;
      _quickCommentCtrl.clear();
      final updated = _post.copyWith(commentCount: _post.commentCount + 1);
      setState(() {
        _post = updated;
        _showQuickComment = false;
      });
      widget.onChanged(updated);
      showSnack(context, 'Đã gửi bình luận nhanh!');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _sendingQuickComment = false);
    }
  }

  User? get _me => context.read<AuthState>().user;

  bool get _isMine => _me?.id == _post.author.id;

  void _onReaction(ReactionState state) {
    if (state.mine != null) _flight.forward(from: 0);
    widget.onReactionChanged(state);
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(
      ClipboardData(text: 'https://dnkradio.app/post/${_post.id}'),
    );
    if (!mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép liên kết bài viết');
  }

  Future<void> _openMenu() async {
    Haptics.tap();
    final actions = <SheetAction>[
      if (_isMine)
        SheetAction(
          label: 'Chỉnh sửa bài viết',
          icon: Icons.edit_outlined,
          onTap: _editPost,
        ),
      if (_isMine)
        SheetAction(
          label: 'Gỡ tờ giấy này',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onTap: _deletePost,
        ),
      SheetAction(
        label: widget.saved ? 'Bỏ lưu bài viết' : 'Lưu bài viết',
        icon: widget.saved
            ? Icons.bookmark_remove_outlined
            : Icons.bookmark_add_outlined,
        onTap: widget.onToggleSave,
      ),
      SheetAction(
        label: 'Báo cáo bài viết',
        icon: Icons.flag_outlined,
        onTap: _reportPost,
      ),
      SheetAction(
        label: 'Sao chép liên kết',
        icon: Icons.link_rounded,
        onTap: _copyLink,
      ),
    ];
    await DnkBottomSheet.actions(
      context,
      title: 'Tuỳ chọn tờ giấy',
      actions: actions,
    );
  }

  Future<void> _editPost() async {
    final updated = await showEditPostDialog(
      context,
      postId: _post.id,
      initialText: _post.content,
    );
    if (updated != null && mounted) {
      setState(() => _post = updated);
      widget.onChanged(updated);
    }
  }

  Future<void> _deletePost() async {
    final ok = await confirmDialog(
      context,
      title: 'Gỡ tờ giấy này?',
      message: 'Bài viết sẽ trôi khỏi dòng và không thể khôi phục.',
      confirmLabel: 'Gỡ',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.api.deletePost(_post.id);
      if (!mounted) return;
      widget.onDeleted(_post.id);
      showSnack(context, 'Đã gỡ bài viết');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  void _reportPost() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportPage(
          args: ReportArgs(
            targetType: 'post',
            targetId: _post.id,
            targetLabel: 'Bài viết của ${_post.author.displayName}',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final author = _post.author;
    final voiceNote = PostVoiceNote.parse(_post.content);
    final displayText = voiceNote?.cleanText ?? _post.content;
    final hasContent = displayText.trim().isNotEmpty;
    final reacted = widget.reaction.mine != null;
    final liveRoomId = widget.liveRoomId;

    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          clipBehavior: Clip.none,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: reacted ? 0.95 : 0.22),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (context, glow, _) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: _doubleTapHeart,
                onLongPress: () => showIgPostMenu(
                  context,
                  post: _post,
                  savedByMe: widget.saved,
                  onEdited: (updated) {
                    if (!mounted) return;
                    setState(() => _post = updated);
                    widget.onChanged(updated);
                  },
                  onDeleted: () => widget.onDeleted(_post.id),
                ),
                child: PaperSurface(
                  seed: _post.id.hashCode,
                  glow: glow,
                  onTap: widget.onOpen,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  radius: BorderRadius.circular(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ---- header
                      Row(
                        children: [
                          LanternAvatar(
                            imageUrl: context.api.absoluteUrl(author.avatarUrl),
                            initials: author.initials,
                            size: 42,
                            live: author.isLive,
                            onTap: widget.onAuthorTap,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GestureDetector(
                              onTap: widget.onAuthorTap,
                              behavior: HitTestBehavior.opaque,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          author.displayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: InkType.title,
                                        ),
                                      ),
                                      if (author.isAdmin) ...[
                                        const SizedBox(width: 6),
                                        RoleBadge(
                                          role: author.role,
                                          fontSize: 8,
                                        ),
                                      ],
                                      if (author.vipTier > 0) ...[
                                        const SizedBox(width: 4),
                                        InkSeal(
                                          label: 'VIP${author.vipTier}',
                                          color: DnkColors.copper,
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          '@${author.username} · ${timeAgo(_post.createdAt)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: InkType.caption,
                                        ),
                                      ),
                                      if (widget.viewers > 0) ...[
                                        const SizedBox(width: 6),
                                        _ViewersBadge(count: widget.viewers),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (liveRoomId != null && liveRoomId.isNotEmpty) ...[
                            GestureDetector(
                              onTap: () {
                                Haptics.impact();
                                AppNav.push(
                                  Routes.liveRoom,
                                  args: LiveRoomArgs(roomId: liveRoomId),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: DnkColors.live,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.podcasts_rounded, size: 11, color: Colors.white),
                                    SizedBox(width: 4),
                                    Text(
                                      'LIVE · Nghe',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ] else if (_post.mood != 'neutral') ...[
                            InkSeal(label: _moodSeal(_post.mood)),
                            const SizedBox(width: 6),
                          ],
                          GestureDetector(
                            onTap: _openMenu,
                            behavior: HitTestBehavior.opaque,
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                Icons.more_horiz_rounded,
                                size: 20,
                                color: StreamPalette.inkFaint,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (hasContent) ...[
                        const SizedBox(height: 10),
                        IgCaption(
                          text: displayText,
                          style: InkType.body,
                          hashtagStyle: InkType.body.copyWith(
                            color: DnkColors.copper,
                            fontWeight: FontWeight.w700,
                          ),
                          onHashtag: (tag) => openHashtag(context, tag),
                        ),
                      ],
                      if (voiceNote != null) ...[
                        const SizedBox(height: 10),
                        PostVoicePlayerCard(
                          voice: voiceNote,
                          resolvedUrl: context.api.absoluteUrl(voiceNote.url),
                        ),
                      ],
                      if (_post.imageUrls.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _images(context, caption: displayText),
                      ],
                      // v3.9.0: the poll, when this post carries one.
                      if (_poll != null) ...[
                        const SizedBox(height: 12),
                        PollWidget(
                          poll: _poll!,
                          compact: true,
                          onChanged: (next) => setState(() => _poll = next),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Container(
                        height: 1,
                        margin: const EdgeInsets.only(top: 8, bottom: 2),
                        color: StreamPalette.paperEdge.withValues(alpha: 0.55),
                      ),
                      // ---- reaction + action row
                      Row(
                        children: [
                          ReactionBar(
                            postId: _post.id,
                            state: widget.reaction,
                            onChanged: _onReaction,
                            compact: true,
                            onOpenReactions: () => showReactionSheet(
                              context,
                              postId: _post.id,
                              total: widget.reaction.total,
                            ),
                          ),
                          const Spacer(),
                          _InkAction(
                            icon: _showQuickComment
                                ? Icons.mode_comment_rounded
                                : Icons.mode_comment_outlined,
                            label: formatCount(_post.commentCount),
                            onTap: () {
                              Haptics.tap();
                              setState(() => _showQuickComment = !_showQuickComment);
                            },
                          ),
                          const SizedBox(width: 14),
                          _InkAction(
                            icon: widget.saved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            label: widget.saved ? 'Đã lưu' : 'Lưu',
                            color: widget.saved
                                ? DnkColors.copper
                                : StreamPalette.inkSoft,
                            onTap: widget.onToggleSave,
                          ),
                          const SizedBox(width: 14),
                          _InkAction(
                            icon: Icons.ios_share_rounded,
                            label: widget.shareCount > 0
                                ? formatCount(widget.shareCount)
                                : 'Chia sẻ',
                            onTap: widget.onShare,
                          ),
                          const SizedBox(width: 14),
                          // v3.9.0: repost / quote. Tapping opens the sheet; a
                          // successful repost is reflected immediately in the
                          // local counter so the tap feels instant.
                          _InkAction(
                            icon: Icons.repeat_rounded,
                            label: _repostCount > 0 ? formatCount(_repostCount) : 'Đăng lại',
                            onTap: _openRepost,
                          ),
                        ],
                      ),
                      if (_showQuickComment) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _quickCommentCtrl,
                                maxLength: 500,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => _submitQuickComment(),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: StreamPalette.ink,
                                ),
                                decoration: InputDecoration(
                                  counterText: '',
                                  isDense: true,
                                  hintText: 'Viết bình luận nhanh…',
                                  hintStyle: const TextStyle(
                                    fontSize: 12,
                                    color: StreamPalette.inkFaint,
                                  ),
                                  filled: true,
                                  fillColor: StreamPalette.paperEdge.withValues(alpha: 0.35),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(999),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: _sendingQuickComment ? null : _submitQuickComment,
                              icon: _sendingQuickComment
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: DnkColors.copper,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.send_rounded,
                                      size: 18,
                                      color: DnkColors.copper,
                                    ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                              ),
                              onPressed: widget.onOpen,
                              child: const Text(
                                'Xem tất cả',
                                style: TextStyle(fontSize: 11, color: DnkColors.copper),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: FireflyFlight(
                  progress: _flight,
                  width: constraints.maxWidth,
                  height: 260,
                ),
              ),
            ),
            Positioned.fill(
              child: DoubleTapHeartBurst(animation: _heartBurst),
            ),
          ],
        );
      },
    );
  }

  Widget _images(BuildContext context, {String? caption}) {
    final urls = _post.imageUrls;
    if (urls.length == 1) {
      return GestureDetector(
        onTap: () => showPostImageLightbox(
          context,
          urls: urls,
          initialIndex: 0,
          authorName: _post.author.displayName,
          caption: caption,
        ),
        onDoubleTap: _doubleTapHeart,
        child: KenBurnsImage(
          url: context.api.absoluteUrl(urls.first),
          height: 218,
          radius: BorderRadius.circular(12),
        ),
      );
    }
    return SizedBox(
      height: 216,
      child: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: urls.length,
            onPageChanged: (index) => setState(() => _page = index),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => showPostImageLightbox(
                  context,
                  urls: urls,
                  initialIndex: index,
                  authorName: _post.author.displayName,
                  caption: caption,
                ),
                onDoubleTap: _doubleTapHeart,
                child: KenBurnsImage(
                  url: context.api.absoluteUrl(urls[index]),
                  height: 216,
                  radius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 8,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < urls.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    width: i == _page ? 14 : 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: i == _page
                          ? StreamPalette.ink
                          : StreamPalette.inkFaint,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _moodSeal(String mood) {
    switch (mood) {
      case 'happy':
        return 'VUI';
      case 'sad':
        return 'BUỒN';
      case 'chill':
        return 'CHILL';
      case 'love':
        return 'THƯƠNG';
      case 'angry':
        return 'GIẬN';
      default:
        return 'AN';
    }
  }
}

/// “X người đang xem” — a soft jade pill with a breathing dot.
class _ViewersBadge extends StatelessWidget {
  const _ViewersBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: DnkColors.jade.withValues(alpha: 0.14),
        border: Border.all(color: DnkColors.jade.withValues(alpha: 0.34)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PulsingLiveDot(size: 4, color: DnkColors.jade),
          const SizedBox(width: 4),
          Text(
            '$count đang xem',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              color: DnkColors.jade,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// small pieces
// ============================================================================

class _InkAction extends StatelessWidget {
  const _InkAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = StreamPalette.inkSoft,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.9,
      haptic: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _StreamIconButton extends StatelessWidget {
  const _StreamIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      scale: 0.88,
      haptic: false,
      child: Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
          child: Icon(icon, size: 21, color: StreamPalette.paper),
        ),
      ),
    );
  }
}

class _StreamFilter extends StatelessWidget {
  const _StreamFilter({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.95,
      haptic: false,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected
              ? const LinearGradient(
                  colors: [StreamPalette.paper, StreamPalette.paperDeep],
                )
              : null,
          color: selected ? null : StreamPalette.night2.withValues(alpha: 0.8),
          border: Border.all(
            color: selected
                ? StreamPalette.paperEdge
                : StreamPalette.paperEdge.withValues(alpha: 0.28),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: StreamPalette.firefly.withValues(alpha: 0.18),
                    blurRadius: 14,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? StreamPalette.ink : StreamPalette.inkFaint,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? StreamPalette.ink : StreamPalette.paperEdge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerBar extends StatelessWidget {
  const _ComposerBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      scale: 0.985,
      haptic: false,
      child: Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              StreamPalette.paper,
              StreamPalette.paperWarm,
              StreamPalette.paperDeep,
            ],
          ),
          border: Border.all(
            color: StreamPalette.paperEdge.withValues(alpha: 0.9),
          ),
          boxShadow: [
            BoxShadow(
              color: StreamPalette.firefly.withValues(alpha: 0.22),
              blurRadius: 22,
              spreadRadius: 1,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(
              Icons.gesture_rounded,
              size: 19,
              color: StreamPalette.inkSoft.withValues(alpha: 0.9),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Thả chữ xuống dòng…',
                style: InkType.body.copyWith(
                  fontSize: 13.5,
                  color: StreamPalette.inkSoft,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
            Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: DnkColors.goldGradient,
              ),
              child: const Icon(
                Icons.edit_rounded,
                size: 16,
                color: DnkColors.textOnGold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty state per tab: an explanation, three people worth following, and a
/// "Khám phá" door out of the dead end.
class _EmptyStream extends StatefulWidget {
  const _EmptyStream({
    required this.tab,
    required this.onCompose,
    required this.onDiscover,
    required this.onSearch,
    required this.onChanged,
  });

  final FeedTab tab;
  final VoidCallback onCompose;
  final VoidCallback onDiscover;
  final VoidCallback onSearch;
  final VoidCallback onChanged;

  @override
  State<_EmptyStream> createState() => _EmptyStreamState();
}

class _EmptyStreamState extends State<_EmptyStream> {
  List<User> _suggested = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final signedIn = context.read<AuthState>().user != null;
    if (!signedIn) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final users = await CommunityApi(
        context.api,
      ).suggestedUsers(limit: 3);
      if (!mounted) return;
      setState(() {
        _suggested = users;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String get _title {
    switch (widget.tab) {
      case FeedTab.following:
        return 'Khúc sông này còn vắng';
      case FeedTab.trending:
        return 'Tuần này chưa có sóng';
      case FeedTab.audio:
        return 'Chưa có bản thu âm nào';
      case FeedTab.forYou:
        return 'Dòng sông đang lặng';
    }
  }

  String get _message {
    switch (widget.tab) {
      case FeedTab.following:
        return 'Theo dõi thêm vài giọng ca để thấy tờ giấy của họ trôi qua đây.';
      case FeedTab.trending:
        return 'Khi mọi người thả cảm xúc, những tờ giấy được yêu nhất sẽ tụ lại ở đây.';
      case FeedTab.audio:
        return 'Hãy nhấn + và thu một đoạn tâm sự giọng nói ngắn để mở màn góc Radio Clip nhé.';
      case FeedTab.forYou:
        return 'Chưa có ai thả chữ xuống dòng đêm nay. Hãy là người đầu tiên.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 120),
        child: PaperSurface(
          glow: 0.35,
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
          radius: BorderRadius.circular(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _LanternFlame(size: 44),
              const SizedBox(height: 14),
              Text(
                _title,
                textAlign: TextAlign.center,
                style: InkType.serif(20, color: StreamPalette.ink),
              ),
              const SizedBox(height: 8),
              Text(
                _message,
                textAlign: TextAlign.center,
                style: InkType.body.copyWith(
                  fontSize: 13,
                  color: StreamPalette.inkSoft,
                ),
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: StreamPalette.inkFaint,
                    ),
                  ),
                )
              else if (_suggested.isNotEmpty) ...[
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 1,
                        color: StreamPalette.ink.withValues(alpha: 0.16),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        'gợi ý để bắt đầu',
                        style: InkType.caption.copyWith(fontSize: 9.5),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 1,
                        color: StreamPalette.ink.withValues(alpha: 0.16),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final user in _suggested)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _PaperSuggestRow(
                      user: user,
                      onFollowed: () {
                        setState(
                          () => _suggested = _suggested
                              .where((item) => item.id != user.id)
                              .toList(),
                        );
                        widget.onChanged();
                      },
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.tab != FeedTab.following)
                    _InkPill(
                      label: 'Thả chữ đầu tiên',
                      icon: Icons.edit_rounded,
                      onTap: widget.onCompose,
                      primary: true,
                    )
                  else
                    _InkPill(
                      label: 'Tìm người',
                      icon: Icons.search_rounded,
                      onTap: widget.onSearch,
                    ),
                  const SizedBox(width: 8),
                  _InkPill(
                    label: 'Khám phá',
                    icon: Icons.explore_outlined,
                    onTap: widget.onDiscover,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A follow row rendered on the paper surface (so it keeps the feed's ink look).
class _PaperSuggestRow extends StatelessWidget {
  const _PaperSuggestRow({required this.user, required this.onFollowed});

  final User user;
  final VoidCallback onFollowed;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        LanternAvatar(
          imageUrl: context.api.absoluteUrl(user.avatarUrl),
          initials: user.initials,
          size: 30,
          live: user.isLive,
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => UserProfilePage(userId: user.id),
              ),
            );
          },
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: InkType.title.copyWith(fontSize: 13),
              ),
              Text(
                '@${user.username}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: InkType.caption.copyWith(fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FollowPill(
          user: user,
          compact: true,
          onChanged: (following) {
            if (following) onFollowed();
          },
          onError: (error) => showSnack(
            context,
            error is ApiException
                ? error.friendly
                : 'Không theo dõi được, thử lại nhé.',
            isError: true,
          ),
        ),
      ],
    );
  }
}

class _LanternFlame extends StatefulWidget {
  const _LanternFlame({required this.size});
  final double size;

  @override
  State<_LanternFlame> createState() => _LanternFlameState();
}

class _LanternFlameState extends State<_LanternFlame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    _pulse.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = streamReduceMotion(context);
    if (reduced) {
      if (_pulse.isAnimating) _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                StreamPalette.firefly.withValues(alpha: 0.85 - 0.2 * t),
                StreamPalette.paper.withValues(alpha: 0.12),
                Colors.transparent,
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
          child: Center(
            child: Icon(
              Icons.local_fire_department_rounded,
              size: widget.size * 0.42,
              color: const Color(0xFFC76B2A),
            ),
          ),
        );
      },
    );
  }
}

class _InkPill extends StatelessWidget {
  const _InkPill({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      scale: 0.95,
      haptic: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: primary ? DnkColors.goldSheen : null,
          color: primary ? null : Colors.transparent,
          border: Border.all(
            color: primary
                ? DnkColors.goldDeep
                : StreamPalette.ink.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: primary ? DnkColors.textOnGold : StreamPalette.ink,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: primary ? DnkColors.textOnGold : StreamPalette.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InkSpinner extends StatelessWidget {
  const _InkSpinner();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        valueColor: AlwaysStoppedAnimation<Color>(StreamPalette.firefly),
      ),
    );
  }
}

class _StreamSkeleton extends StatelessWidget {
  const _StreamSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: StreamPalette.paper.withValues(alpha: 0.08),
                  border: Border.all(
                    color: StreamPalette.paperEdge.withValues(alpha: 0.25),
                  ),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ShimmerBox(width: 50, height: 50, radius: 25),
                        SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerBox(width: 120, height: 11),
                            SizedBox(height: 6),
                            ShimmerBox(width: 76, height: 8),
                          ],
                        ),
                      ],
                    ),
                    SizedBox(height: 14),
                    ShimmerBox(width: double.infinity, height: 10),
                    SizedBox(height: 6),
                    ShimmerBox(width: 220, height: 10),
                    SizedBox(height: 14),
                    ShimmerBox(width: double.infinity, height: 150, radius: 12),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
