import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../chat/dm_entry.dart';
import '../../core/widgets/premium_motion.dart';
import '../common/dnk_ui.dart';
import '../settings/report_page.dart';
import '../social/decree147_gate.dart';
import '../social/ig_api.dart';
import '../social/post_detail_page.dart';
import '../social/v6_social_retention_widgets.dart';
import '../vip/vip_badge.dart';
import 'edit_profile_page.dart';

/// Another user's profile: follow, report/block, and admin moderation actions.
class _UserProfileSkeleton extends StatelessWidget {
  const _UserProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: const [
        Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: ShimmerBox(height: 178, radius: DnkRadius.lg),
        ),
        SizedBox(height: 42),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerBox(width: 170, height: 20),
              SizedBox(height: 8),
              ShimmerBox(width: 110, height: 12),
              SizedBox(height: 14),
              ShimmerBox(width: double.infinity, height: 12),
              SizedBox(height: 6),
              ShimmerBox(width: 220, height: 12),
              SizedBox(height: 22),
              SkeletonPhotoGrid(count: 9),
            ],
          ),
        ),
      ],
    );
  }
}

class UserProfilePage extends StatefulWidget {
  const UserProfilePage({super.key, required this.userId});

  final String userId;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late final TabController _tabs = TabController(length: 2, vsync: this);

  User? _user;
  bool _following = false;
  bool _blocked = false;
  int _followerCount = 0;
  int _followingCount = 0;
  int _postsCount = 0;
  List<Post> _posts = const [];
  List<Post> _taggedPosts = const [];
  bool _taggedLoaded = false;
  bool _loadingTagged = false;
  Map<String, int> _voiceTallies = const {};
  List<Map<String, dynamic>> _fanboard = const [];
  bool _voiceExpanded = false;
  List<Map<String, dynamic>> _casts = const [];
  bool _poking = false;
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  Timer? _activityTick;
  bool _watchingPresence = false;

  bool get _isMe => context.read<AuthState>().user?.id == widget.userId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _tabs.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_isMe && widget.userId.isNotEmpty) {
        _watchingPresence = true;
        LivePresence.instance.watchUsers([widget.userId]);
        _activityTick = Timer.periodic(const Duration(seconds: 30), (_) {
          if (mounted) setState(() {});
        });
      }
      _load();
    });
  }

  void _onTabChanged() {
    if (!mounted) return;
    setState(() {});
    if (_tabs.index == 1 && !_taggedLoaded && !_loadingTagged) {
      unawaited(_loadTagged());
    }
  }

  @override
  void dispose() {
    _activityTick?.cancel();
    if (_watchingPresence) {
      LivePresence.instance.unwatchUsers([widget.userId]);
    }
    _tabs
      ..removeListener(_onTabChanged)
      ..dispose();
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (_tabs.index == 0 &&
        pos.pixels > pos.maxScrollExtent - 420 &&
        !_loadingMore &&
        _hasMore) {
      _loadMorePosts();
    }
  }

  Future<void> _loadTagged() async {
    setState(() => _loadingTagged = true);
    try {
      final page = await IgApi(context.api).taggedPosts(widget.userId, limit: 24);
      if (!mounted) return;
      setState(() {
        _taggedPosts = page.items;
        _taggedLoaded = true;
        _loadingTagged = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _taggedLoaded = true;
        _loadingTagged = false;
      });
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
      final (view, page) = await (
        context.api.userProfile(widget.userId),
        context.api.userPosts(widget.userId, limit: 24),
      ).wait;
      if (!mounted) return;
      setState(() {
        _user = view.user;
        _following = view.isFollowing;
        _followerCount = view.followerCount;
        _followingCount = view.followingCount;
        _postsCount = view.postsCount;
        _posts = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
      unawaited(_loadV6ProfileExtras());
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

  Future<void> _loadMorePosts() async {
    if (_loadingMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.api.userPosts(widget.userId, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(
        context,
        e is ApiException ? e.friendly : 'Không tải thêm được bài viết.',
        isError: true,
      );
    }
  }

  Future<void> _toggleFollow() async {
    if (_user == null) return;
    Haptics.impact();
    final next = !_following;
    setState(() {
      _following = next;
      _followerCount += next ? 1 : -1;
      if (_followerCount < 0) _followerCount = 0;
    });
    try {
      if (next) {
        await context.api.follow(widget.userId);
      } else {
        await context.api.unfollow(widget.userId);
      }
      if (!mounted) return;
      SocialEvents.instance.followChanged();
      showSnack(
        context,
        next
            ? 'Đã theo dõi ${_user?.displayName ?? 'người dùng'}'
            : 'Đã bỏ theo dõi ${_user?.displayName ?? 'người dùng'}',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _following = !next;
        _followerCount += next ? -1 : 1;
        if (_followerCount < 0) _followerCount = 0;
      });
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _openConnections({required bool followers}) async {
    Haptics.tap();
    await AppNav.push(
      followers ? Routes.userFollowers : Routes.userFollowing,
      args: widget.userId,
    );
    if (!mounted) return;
    await _load(silent: true);
  }

  Future<void> _openMenu() async {
    Haptics.tap();
    final actions = <SheetAction>[];
    if (_isMe) {
      actions.add(
        SheetAction(
          label: 'Chỉnh sửa hồ sơ',
          icon: Icons.edit_outlined,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const EditProfilePage()),
          ),
        ),
      );
    } else {
      actions.add(
        SheetAction(
          label: _blocked ? 'Bỏ chặn người dùng' : 'Chặn người dùng',
          icon: _blocked
              ? Icons.person_add_alt_1_outlined
              : Icons.person_off_outlined,
          danger: !_blocked,
          onTap: _toggleBlock,
        ),
      );
      actions.add(
        SheetAction(
          label: 'Báo cáo người dùng',
          icon: Icons.flag_outlined,
          onTap: _reportUser,
        ),
      );
    }
    await DnkBottomSheet.actions(
      context,
      title: _user?.displayName,
      actions: actions,
    );
  }

  Future<void> _toggleBlock() async {
    final block = !_blocked;
    try {
      if (block) {
        await context.api.block(widget.userId);
      } else {
        await context.api.unblock(widget.userId);
      }
      if (!mounted) return;
      setState(() => _blocked = block);
      showSnack(
        context,
        block ? 'Đã chặn người dùng' : 'Đã bỏ chặn người dùng',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  void _reportUser() {
    final user = _user;
    if (user == null) return;
    unawaited(
      showQuickReportSheet(
        context,
        targetType: 'user',
        targetId: user.id,
        targetLabel: user.displayName,
      ),
    );
  }

  Future<void> _loadV6ProfileExtras() async {
    if (!mounted) return;
    final api = context.api;
    try {
      final tags = await api.fetchVoiceTags(widget.userId);
      final board = await api.fetchFanboard(widget.userId);
      final casts = await api.fetchUserCasts(widget.userId);
      if (!mounted) return;
      setState(() {
        _voiceTallies = tags;
        _fanboard = board;
        _casts = casts;
      });
    } catch (_) {
      // Best-effort hydration
    }
  }

  Future<void> _pokeDj() async {
    if (_poking) return;
    Haptics.impact();
    setState(() => _poking = true);
    try {
      await context.api.pokeOfflineDj(widget.userId);
      if (!mounted) return;
      showSnack(context, 'Đã gửi lời nhắc mở sóng tới ${_user?.displayName ?? 'DJ'}!');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _poking = false);
    }
  }

  Future<void> _voteVoiceTag(String code) async {
    Haptics.tap();
    try {
      await context.api.voteVoiceTag(widget.userId, code);
      if (!mounted) return;
      showSnack(context, 'Đã bình chọn chất giọng cho ${_user?.displayName ?? 'DJ'}!');
      unawaited(_loadV6ProfileExtras());
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _openPostFanboard() async {
    Haptics.tap();
    final ctrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        title: Text('Gửi lưu bút Fanboard · ${_user?.displayName ?? ''}'),
        content: TextField(
          controller: ctrl,
          maxLength: 300,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Nhắn đôi lời yêu thương tới DJ...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Gửi lưu bút'),
          ),
        ],
      ),
    );
    final text = ctrl.text.trim();
    ctrl.dispose();
    if (confirmed != true || text.isEmpty || !mounted) return;
    try {
      await context.api.postFanboard(widget.userId, text);
      if (!mounted) return;
      showSnack(context, 'Đã ghim lưu bút lên Fanboard!');
      unawaited(_loadV6ProfileExtras());
    } on ApiException catch (e) {
      if (!mounted) return;
      if (await handleDecree147Error(context, e)) return;
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  void _openPost(Post post) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PostDetailPage(postId: post.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: Text(user?.displayName ?? 'Hồ sơ'),
        actions: [
          if (user != null && !_isMe)
            IconButton(
              onPressed: _reportUser,
              tooltip: 'Báo cáo người dùng',
              icon: const Icon(
                Icons.flag_outlined,
                size: 20,
                color: DnkColors.textSecondary,
              ),
            ),
          if (user != null)
            IconButton(
              onPressed: _openMenu,
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 21,
                color: DnkColors.textSecondary,
              ),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: _loading
          ? const _UserProfileSkeleton()
          : _error != null && user == null
          ? ErrorPane(error: _error!, onRetry: _load)
          : user == null
          ? const EmptyState(
              icon: Icons.person_off_outlined,
              title: 'Không tìm thấy người dùng',
            )
          : Column(
              children: [
                // Pinned top visual showcase: shows the user's cover photo, or
                // the living ReadingGirlScene (reading under a tree + wildflowers
                // + golden butterflies + breeze-swept hair) when no cover is set.
                ProfileHeader(
                  user: user,
                  pinned: true,
                  trailing: _isMe
                      ? null
                      : HeaderActionPill(
                          label: _following ? 'Đang theo dõi' : 'Theo dõi',
                          icon: _following
                              ? Icons.check_rounded
                              : Icons.person_add_alt_1_rounded,
                          onTap: _toggleFollow,
                        ),
                ),
                Expanded(
                  child: ArchRefresh(
                    onRefresh: () => _load(silent: true),
                    child: CustomScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      slivers: [
                        SliverToBoxAdapter(child: _identity(user)),
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _UserStickyGlassTabDelegate(
                            child: _userTabBar(),
                          ),
                        ),
                        ..._activeTabSlivers(),
                        if (_tabs.index == 0 && _loadingMore)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 18),
                              child: Center(
                                child: DnkShimmer(width: 96, height: 10, radius: 5),
                              ),
                            ),
                          ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 26 + MediaQuery.paddingOf(context).bottom,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _userTabBar() {
    return TabBar(
      controller: _tabs,
      indicatorColor: DnkColors.goldBright,
      indicatorWeight: 2.2,
      indicatorSize: TabBarIndicatorSize.label,
      labelColor: DnkColors.goldBright,
      unselectedLabelColor: DnkColors.textTertiary,
      dividerColor: Colors.transparent,
      labelStyle: const TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: 12,
        fontWeight: FontWeight.w800,
      ),
      tabs: const [
        Tab(icon: Icon(Icons.auto_awesome_mosaic_rounded, size: 17), text: 'Tác phẩm'),
        Tab(
          icon: Icon(Icons.person_pin_outlined, size: 17),
          text: 'Được gắn thẻ',
        ),
      ],
    );
  }

  List<Widget> _activeTabSlivers() {
    if (_tabs.index == 0) {
      if (_posts.isEmpty) {
        return [
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.photo_library_outlined,
              title: 'Chưa có bài viết nào',
              message: _isMe
                  ? 'Bạn chưa chia sẻ khoảnh khắc nào.'
                  : (_following
                        ? 'Người dùng này chưa chia sẻ khoảnh khắc nào.'
                        : 'Người dùng này chưa chia sẻ khoảnh khắc nào. '
                              'Theo dõi để nhận thông báo khi họ đăng bài mới.'),
              actionLabel: _isMe || _following ? null : 'Theo dõi',
              onAction: _isMe || _following ? null : _toggleFollow,
              compact: true,
            ),
          ),
        ];
      }
      return [_squareGrid(_posts)];
    }

    if (_loadingTagged) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(DnkSpacing.lg, 10, DnkSpacing.lg, 24),
            child: SkeletonPhotoGrid(count: 6),
          ),
        ),
      ];
    }
    if (_taggedPosts.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            child: EmptyState(
              icon: Icons.person_pin_outlined,
              title: 'Chưa có bài viết được gắn thẻ',
              message: 'Chưa có bài viết nào nhắc tên người dùng này.',
              compact: true,
            ),
          ),
        ),
      ];
    }
    return [_squareGrid(_taggedPosts)];
  }

  Widget _squareGrid(List<Post> posts) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          childAspectRatio: 1,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final post = posts[index];
          return PostTile(
            post: post,
            onTap: () => _openPost(post),
          );
        }, childCount: posts.length),
      ),
    );
  }

  Widget _identity(User user) {
    return DnkRise(
      offset: 16,
      duration: const Duration(milliseconds: 420),
      delay: const Duration(milliseconds: 90),
      child: Padding(
      padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 6, DnkSpacing.lg, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  user.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Playfair',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ),
              if (user.vipTier > 0) ...[
                const SizedBox(width: 8),
                VipBadge(level: user.vipTier, compact: true),
              ],
              if (user.isAdmin) ...[
                const SizedBox(width: 8),
                RoleBadge(role: user.role),
              ],
              const SizedBox(width: 8),
              LevelBadge(level: user.level),
            ],
          ),
          const SizedBox(height: 3),
          AnimatedBuilder(
            animation: LivePresence.instance,
            builder: (context, _) {
              final hasLivePresence = LivePresence.instance.hasPeerPresence(user.id);
              final isOnline = hasLivePresence
                  ? LivePresence.instance.isUserOnline(user.id)
                  : user.isOnline;
              final lastSeen = hasLivePresence
                  ? (LivePresence.instance.userLastSeenAt(user.id) ??
                      (isOnline ? DateTime.now() : user.lastSeenAt))
                  : user.lastSeenAt;
              // Preserve privacy: if the server hid `lastSeenAt` & user is offline, show nothing.
              final activityLabel = (!_isMe && !user.isLive)
                  ? formatExactLastActive(lastSeen, isOnline: isOnline)
                  : '';

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '@${user.username}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                      if (user.isLive) ...[
                        const SizedBox(width: 8),
                        const LiveDot(size: 6),
                        const SizedBox(width: 4),
                        const Text(
                          'Đang live',
                          style: TextStyle(fontSize: 10.5, color: DnkColors.live),
                        ),
                      ],
                    ],
                  ),
                  if (activityLabel.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Container(
                      key: ValueKey<String>('profile-activity-status-${user.id}'),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: isOnline
                            ? DnkColors.jade.withValues(alpha: 0.14)
                            : DnkColors.surface2.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isOnline
                              ? DnkColors.jade.withValues(alpha: 0.45)
                              : DnkColors.borderSoft,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isOnline)
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: DnkColors.jade,
                              ),
                            )
                          else
                            const Icon(
                              Icons.schedule_rounded,
                              size: 12,
                              color: DnkColors.textTertiary,
                            ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              activityLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11,
                                fontWeight: isOnline ? FontWeight.w700 : FontWeight.w600,
                                color: isOnline
                                    ? DnkColors.jade
                                    : DnkColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          if ((user.bio ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 9),
            Text(
              user.bio!.trim(),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13,
                height: 1.55,
                color: DnkColors.textSecondary,
              ),
            ),
          ],
          if (user.isBanned) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: DnkColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(DnkRadius.sm),
                border: Border.all(
                  color: DnkColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.block_rounded,
                    size: 16,
                    color: DnkColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tài khoản đang bị khoá${(user.banReason ?? '').isEmpty ? '' : ': ${user.banReason}'}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: DnkColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                decoration: BoxDecoration(
                  color: DnkColors.surface2.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  children: [
                    DnkStatTile(value: _postsCount, label: 'Tác phẩm', compact: true),
                    const Flexible(child: StatDivider()),
                    DnkStatTile(
                      value: _followerCount,
                      label: 'Người theo dõi',
                      compact: true,
                      onTap: () => _openConnections(followers: true),
                    ),
                    const Flexible(child: StatDivider()),
                    DnkStatTile(
                      value: _followingCount,
                      label: 'Đang theo dõi',
                      compact: true,
                      onTap: () => _openConnections(followers: false),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!_isMe) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _following
                      ? SecondaryButton(
                          label: 'Đang theo dõi',
                          icon: Icons.check_rounded,
                          onPressed: _toggleFollow,
                        )
                      : PrimaryButton(
                          label: 'Theo dõi',
                          icon: Icons.person_add_alt_1_rounded,
                          onPressed: _toggleFollow,
                        ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => openDmWithUser(
                    context,
                    userId: user.id,
                    displayName: user.displayName,
                  ),
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: DnkColors.surface2,
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 19,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _circleAction(
                  Icons.ios_share_rounded,
                  'Chia sẻ hồ sơ',
                  () => _shareProfile(user),
                ),
                if (user.isLive && (user.liveRoomId ?? '').isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: SecondaryButton(
                      label: 'Vào phòng',
                      icon: Icons.headphones_rounded,
                      onPressed: () => AppNav.push(
                        Routes.liveRoom,
                        args: LiveRoomArgs(roomId: user.liveRoomId!),
                      ),
                    ),
                  ),
                ] else ...[
                  const SizedBox(width: 8),
                  _circleAction(
                    Icons.notifications_active_outlined,
                    'Nhắc mở mic (Poke DJ)',
                    _pokeDj,
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 12),
          _compactCard(
            title: 'Hồ sơ chất giọng',
            trailing: TextButton(
              onPressed: () => setState(() => _voiceExpanded = !_voiceExpanded),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
              child: Text(_voiceExpanded ? 'Thu gọn' : 'Xem tất cả', style: const TextStyle(fontSize: 11.5)),
            ),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 380),
              curve: const Cubic(0.20, 0.90, 0.15, 1.0),
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _voiceExpanded ? 600 : 74),
                child: ClipRect(
                  child: VoiceProfileTagsWrap(
                    tallies: _voiceTallies,
                    onVote: _isMe ? null : _voteVoiceTag,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _compactCard(
            title: 'Lưu bút Fanboard',
            trailing: TextButton.icon(
              onPressed: _openPostFanboard,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
              icon: const Icon(Icons.edit_note_rounded, size: 15),
              label: const Text('Gửi', style: TextStyle(fontSize: 11.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_fanboard.isEmpty)
                  const Text(
                    'Chưa có lưu bút nào. Hãy gửi lời nhắn đầu tiên!',
                    style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
                  )
                else
                  for (final msg in _fanboard.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${msg['authorName'] ?? 'Thính giả'}: ${msg['content'] ?? ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                      ),
                    ),
              ],
            ),
          ),
          if (_casts.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Cast phát lại đã lưu',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final cast in _casts.take(3))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.podcasts_rounded, color: DnkColors.goldBright),
                title: Text('${cast['title'] ?? 'Bản thu Radio'}', style: const TextStyle(fontSize: 12.5)),
                subtitle: Text('${cast['summaryAi'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
        ],
      ),
      ),
    );
  }

  /// Uniform glass card used for the secondary profile blocks.
  Widget _compactCard({required String title, required Widget child, Widget? trailing}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 10),
      decoration: BoxDecoration(
        color: DnkColors.surface2.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            ?trailing,
          ]),
          child,
        ],
      ),
    );
  }

  /// Copies a deep link to this member and confirms it with a snackbar.
  /// Deliberately clipboard-only: no external share plugin, so the action works
  /// identically on Android, iOS and web.
  Future<void> _shareProfile(User user) async {
    // The router takes the member id as an argument, not a URL segment, so a
    // hand-written deep link would land on an empty profile after a cold start.
    // Sharing the app link plus the @handle is accurate and works everywhere.
    final link =
        'Cùng nghe nhạc với ${user.displayName} (@${user.username}) trên DNK Radio: '
        'https://app.dnkradio.workers.dev';
    await Clipboard.setData(ClipboardData(text: link));
    Haptics.tap();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép liên kết hồ sơ của ${user.displayName}'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Round glass icon button for the secondary actions that sit next to the
  /// main follow / join buttons.
  Widget _circleAction(IconData icon, String tooltip, VoidCallback onTap) {
    // Kept small and bordered so three buttons in the action row never crowd
    // the primary CTA on a 360 dp phone.
    return Tooltip(
      message: tooltip,
      child: DnkPress(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: DnkColors.surface2,
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Icon(icon, size: 19, color: DnkColors.textSecondary),
        ),
      ),
    );
  }
}

class _UserStickyGlassTabDelegate extends SliverPersistentHeaderDelegate {
  const _UserStickyGlassTabDelegate({required this.child});

  final Widget child;

  @override
  double get minExtent => 60;

  @override
  double get maxExtent => 60;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          decoration: BoxDecoration(
            color: DnkColors.ink.withValues(alpha: 0.82),
            border: Border(
              top: BorderSide(color: DnkColors.gold.withValues(alpha: 0.22)),
              bottom: BorderSide(color: DnkColors.borderSoft),
            ),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _UserStickyGlassTabDelegate oldDelegate) =>
      oldDelegate.child != child;
}
