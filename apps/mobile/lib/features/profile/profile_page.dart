import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/skeletons.dart';
import '../chat/dm_entry.dart';
import '../chat/dm_inbox_state.dart';
import '../social/family_emblems.dart';
import '../social/ig_api.dart';
import '../social/ig_collection_page.dart';
import '../social/ig_events.dart';
import '../social/ig_routes.dart';
import '../../core/widgets/premium_motion.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../settings/dnk_drawer.dart';
import '../settings/settings_page.dart';
import '../social/create_post_page.dart';
import '../social/post_detail_page.dart';
import '../social/stream_scene.dart';
import '../vip/vip_badge.dart';
import '../vip/vip_models.dart';
import '../wallet/topup_page.dart';
import '../wallet/wallet_page.dart';
import 'edit_profile_page.dart';
import 'streak_store.dart';
import 'profile_garden_header.dart';

/// "Vườn của tôi" — my profile as a moonlit garden.
///
/// The scene is painted entirely from real data: followers glow as flowers,
/// posts become stepping stones, diamonds hang as lanterns and the local visit
/// streak lights the path. A brand-new account sees a quiet empty plot with a
/// clear CTA — never fake decoration. All actions stay real: tappable
/// follower/following counters, edit, share, wallet, settings, drawer and the
/// real posts grid (now "viên đá" tiles) below.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late final TabController _tabs = TabController(length: 3, vsync: this);
  DmInboxState? _dm;

  User? _user;
  int _postsCount = 0;
  int _followerCount = 0;
  int _followingCount = 0;
  int _streak = 0;
  List<Post> _posts = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  // Tab 1: Tagged posts ("Được gắn thẻ")
  List<Post> _taggedPosts = const [];
  bool _taggedLoaded = false;
  bool _loadingTagged = false;

  // Tab 2: Saved posts ("Đã lưu" — own profile only)
  List<Post> _savedPosts = const [];
  bool _savedLoaded = false;
  bool _loadingSaved = false;
  int _seenSavesRev = IgEvents.instance.savesRevision;

  // Artistic atmosphere & Clan crest
  static const String _atmospherePrefsKey = 'dnk_profile_atmosphere';
  ProfileAtmosphere _atmosphere = ProfileAtmosphere.goldenMoon;
  String? _clanName;
  String? _clanEmblemId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _tabs.addListener(_onTabChanged);
    SocialEvents.instance.addListener(_onSocialChanged);
    IgEvents.instance.addListener(_onIgEvents);
    _dm = DmInboxState.ensure(
      api: context.api,
      socket: context.sock,
      myId: context.read<AuthState>().user?.id,
    );
    _dm!.addListener(_onDmChanged);
    unawaited(_loadAtmosphere());
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    unawaited(_loadStreak());
  }

  Future<void> _loadAtmosphere() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_atmospherePrefsKey);
      if (!mounted || saved == null) return;
      final parsed = ProfileAtmosphere.fromId(saved);
      if (parsed != _atmosphere) {
        setState(() => _atmosphere = parsed);
      }
    } catch (_) {}
  }

  Future<void> _setAtmosphere(ProfileAtmosphere next) async {
    Haptics.tap();
    setState(() => _atmosphere = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_atmospherePrefsKey, next.id);
    } catch (_) {}
  }

  Future<void> _pickAtmosphere() async {
    Haptics.tap();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.paddingOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: DnkColors.borderSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Không gian nghệ thuật hồ sơ',
              style: TextStyle(
                fontFamily: 'Playfair',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Chọn bầu trời cực quang & sắc thái cho khu vườn cá nhân của bạn.',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.5,
                color: DnkColors.textTertiary,
              ),
            ),
            const SizedBox(height: 14),
            for (final item in ProfileAtmosphere.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(_setAtmosphere(item));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          item.skyTint.withValues(alpha: 0.9),
                          item.auroraSecondary.withValues(
                            alpha: item == _atmosphere ? 0.25 : 0.10,
                          ),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: item == _atmosphere
                            ? item.accent
                            : DnkColors.borderSoft,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [item.auroraPrimary, item.auroraSecondary],
                            ),
                          ),
                          child: Icon(item.icon, size: 17, color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            item.label,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                        ),
                        if (item == _atmosphere)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: item.accent,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _onTabChanged() {
    if (!mounted) return;
    setState(() {});
    if (_tabs.index == 1 && !_taggedLoaded && !_loadingTagged) {
      unawaited(_loadTagged());
    } else if (_tabs.index == 2 && !_savedLoaded && !_loadingSaved) {
      unawaited(_loadSaved());
    }
  }

  void _onIgEvents() {
    if (!mounted) return;
    if (IgEvents.instance.savesRevision != _seenSavesRev) {
      _seenSavesRev = IgEvents.instance.savesRevision;
      if (_savedLoaded) unawaited(_loadSaved(silent: true));
    }
  }

  void _onDmChanged() {
    if (mounted) setState(() {});
  }

  /// The garden path is lit from a real local streak (consecutive app days).
  Future<void> _loadStreak() async {
    final streak = await StreakStore.touchToday();
    if (!mounted) return;
    setState(() => _streak = streak);
  }

  void _onSocialChanged() {
    if (mounted) _load(silent: true);
  }

  @override
  void dispose() {
    SocialEvents.instance.removeListener(_onSocialChanged);
    IgEvents.instance.removeListener(_onIgEvents);
    _tabs
      ..removeListener(_onTabChanged)
      ..dispose();
    _dm?.removeListener(_onDmChanged);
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

  Future<void> _loadTagged({bool silent = false}) async {
    final uid = _user?.id ?? context.read<AuthState>().user?.id;
    if (uid == null || uid.isEmpty) return;
    if (!silent) setState(() => _loadingTagged = true);
    try {
      final page = await IgApi(context.api).taggedPosts(uid, limit: 24);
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

  Future<void> _loadSaved({bool silent = false}) async {
    if (!silent) setState(() => _loadingSaved = true);
    try {
      final page = await IgApi(context.api).savedPosts(limit: 24);
      if (!mounted) return;
      setState(() {
        _savedPosts = page.items;
        _savedLoaded = true;
        _loadingSaved = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savedLoaded = true;
        _loadingSaved = false;
      });
    }
  }

  Future<void> _load({bool silent = false}) async {
    final authUser = context.read<AuthState>().user;
    if (authUser == null) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final (view, page) = await (
        context.api.userProfile(authUser.id),
        context.api.userPosts(authUser.id, limit: 24),
      ).wait;
      if (!mounted) return;
      setState(() {
        _user = view.user;
        _postsCount = view.postsCount;
        _followerCount = view.followerCount;
        _followingCount = view.followingCount;
        _posts = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
      unawaited(_loadMyClan());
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

  Future<void> _loadMyClan() async {
    try {
      final raw = await context.api.raw('GET', '/api/v1/v6/teams');
      final myTeam = raw['myTeam'];
      if (!mounted) return;
      if (myTeam is Map) {
        final name = '${myTeam['name'] ?? ''}'.trim();
        final emblemId = '${myTeam['emblemId'] ?? 'phoenix_gold'}'.trim();
        setState(() {
          _clanName = name.isEmpty ? null : name;
          _clanEmblemId = emblemId.isEmpty ? null : emblemId;
        });
      } else {
        setState(() {
          _clanName = null;
          _clanEmblemId = null;
        });
      }
    } catch (_) {
      // Clan showcase is optional if offline.
    }
  }

  Future<void> _loadMorePosts() async {
    final user = _user;
    if (user == null || _loadingMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.api.userPosts(user.id, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(
        context,
        error is ApiException
            ? error.friendly
            : 'Không tải thêm được bài viết.',
        isError: true,
      );
    }
  }

  Future<void> _composePost() async {
    Haptics.tap();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CreatePostPage()));
    if (!mounted) return;
    await _load(silent: true);
  }

  void _openMenu() {
    Haptics.tap();
    final scaffold = Scaffold.maybeOf(context);
    if (scaffold != null && scaffold.hasDrawer) {
      scaffold.openDrawer();
      return;
    }
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'menu',
      barrierColor: Colors.black54,
      transitionDuration: DnkDurations.normal,
      pageBuilder: (ctx, _, _) => Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: 306,
          height: MediaQuery.sizeOf(ctx).height,
          child: const DnkDrawer(),
        ),
      ),
      transitionBuilder: (ctx, anim, _, child) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  }

  Future<void> _openConnections({required bool followers}) async {
    final user = _user ?? context.read<AuthState>().user;
    if (user == null) return;
    Haptics.tap();
    await AppNav.push(
      followers ? Routes.userFollowers : Routes.userFollowing,
      args: user.id,
    );
    if (!mounted) return;
    await _load(silent: true);
  }

  Future<void> _openEdit() async {
    Haptics.tap();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const EditProfilePage()));
    if (!mounted) return;
    await _load(silent: true);
  }

  Future<void> _shareProfile() async {
    final user = _user ?? context.read<AuthState>().user;
    final handle = user?.username ?? '';
    Haptics.tap();
    await Clipboard.setData(
      ClipboardData(text: 'https://dnkradio.app/u/$handle'),
    );
    if (!mounted) return;
    showSnack(context, 'Đã sao chép liên kết hồ sơ');
  }

  void _openWallet() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const WalletPage()));
  }

  void _openTopup() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TopupPage()));
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  Widget _floatingTopBar(BuildContext context) {
    const iconShadows = <Shadow>[
      Shadow(color: Color(0xC805060D), blurRadius: 8, offset: Offset(0, 1)),
    ];
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: 46,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              IconButton(
                onPressed: _openMenu,
                tooltip: 'Menu',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.menu_rounded,
                  size: 22,
                  color: StreamPalette.paper,
                  shadows: iconShadows,
                ),
              ),
              const SizedBox(width: 2),
              Flexible(
                child: Text(
                  'Vườn của tôi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: InkType.serif(17.5, color: StreamPalette.paper)
                      .copyWith(shadows: iconShadows),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => openDmInbox(context),
                tooltip: 'Tin nhắn',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 19,
                      color: StreamPalette.paper,
                      shadows: iconShadows,
                    ),
                    if ((_dm?.unreadTotal ?? 0) > 0)
                      Positioned(
                        right: 0,
                        top: 0,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: DnkColors.live,
                            border: Border.all(
                              color: StreamPalette.night0,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _openEdit,
                tooltip: 'Sửa ảnh đại diện / ảnh bìa / tiểu sử',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: const Icon(
                  Icons.manage_accounts_rounded,
                  size: 20,
                  color: DnkColors.goldBright,
                  shadows: iconShadows,
                ),
              ),
              IconButton(
                onPressed: _shareProfile,
                tooltip: 'Chia sẻ hồ sơ',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: const Icon(
                  Icons.ios_share_rounded,
                  size: 19,
                  color: StreamPalette.paper,
                  shadows: iconShadows,
                ),
              ),
              IconButton(
                onPressed: _openSettings,
                tooltip: 'Cài đặt',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: const Icon(
                  Icons.tune_rounded,
                  size: 20,
                  color: StreamPalette.paper,
                  shadows: iconShadows,
                ),
              ),
              const SizedBox(width: 2),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final user = _user ?? auth.user;
    final palette = DayPhaseScope.paletteOf(context);
    final mq = MediaQuery.of(context);
    final topInset = mq.padding.top;
    // Unified edge-to-edge square-ish top hero canvas (floating app-bar icons +
    // full moonlit living garden + seamless bottom-left identity & edit pill):
    // stays 100% PINNED & uncovered when scrolling stats, VIP, wallet & posts!
    final pinnedHeroH = topInset +
        math.min(mq.size.width * 0.90, mq.size.height * 0.44).clamp(312.0, 388.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: StreamPalette.night0,
        body: user == null
            ? const _ProfileShellSkeleton()
            : Column(
                children: [
                  // PINNED UNIFIED EDGE-TO-EDGE MOONLIT GARDEN HERO (TOP):
                  // Merges top chrome, living painting & user identity into 1 canvas!
                  ProfileGardenHeader(
                    user: user,
                    height: pinnedHeroH,
                    disableParallax: true,
                    topBar: _floatingTopBar(context),
                    followers: _followerCount,
                    posts: _postsCount,
                    diamonds: user.diamonds ?? 0,
                    unlimitedDiamonds: user.isUnlimitedDiamonds,
                    streak: _streak,
                    atmosphere: _atmosphere,
                    onSelectAtmosphere: _pickAtmosphere,
                    clanName: _clanName,
                    clanEmblemId: _clanEmblemId,
                    isOnline: true,
                    onCompose: _composePost,
                    onEdit: _openEdit,
                    editPill: _EditProfilePill(onTap: _openEdit),
                    avatarUrlBuilder: context.api.absoluteUrl,
                    pinnedScene: false,
                  ),
                  // SCROLLABLE PROFILE BODY DIRECTLY BELOW THE PINNED HERO:
                  Expanded(
                    child: RefreshIndicator(
                      color: palette.accent,
                      backgroundColor: palette.surface2,
                      strokeWidth: 2.2,
                      displacement: 32,
                      onRefresh: () async {
                        await auth.refreshUser();
                        await _load(silent: true);
                        unawaited(_loadStreak());
                      },
                      child: CustomScrollView(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        slivers: [
                          SliverToBoxAdapter(child: _gardenStats(user, auth)),
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _StickyGlassTabBarDelegate(
                              atmosphere: _atmosphere,
                              child: _profileTabBar(),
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
                            child: SizedBox(height: shellNavSafeBottom(context)),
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

  Widget _profileTabBar() {
    return TabBar(
      controller: _tabs,
      indicatorColor: _atmosphere.accent,
      indicatorWeight: 2.4,
      indicatorSize: TabBarIndicatorSize.label,
      labelColor: _atmosphere.accent,
      unselectedLabelColor: DnkColors.textTertiary,
      dividerColor: Colors.transparent,
      labelStyle: const TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
      ),
      tabs: const [
        Tab(icon: Icon(Icons.auto_awesome_mosaic_rounded, size: 17), text: 'Tác phẩm'),
        Tab(
          icon: Icon(Icons.person_pin_outlined, size: 17),
          text: 'Được gắn thẻ',
        ),
        Tab(
          icon: Icon(Icons.bookmark_rounded, size: 17),
          text: 'Đã lưu',
        ),
      ],
    );
  }

  List<Widget> _activeTabSlivers() {
    if (_tabs.index == 0) {
      if (_loading) {
        return const [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(DnkSpacing.lg, 10, DnkSpacing.lg, 24),
              child: SkeletonPhotoGrid(count: 9),
            ),
          ),
        ];
      }
      if (_error != null && _posts.isEmpty) {
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 30),
              child: ErrorPane(error: _error!, onRetry: _load),
            ),
          ),
        ];
      }
      if (_posts.isEmpty) {
        return [
          SliverToBoxAdapter(
            child: ProfileEmptyStones(onCompose: _composePost),
          ),
        ];
      }
      return [_squarePostGrid(_posts)];
    }

    if (_tabs.index == 1) {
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
                message: 'Khi ai đó nhắc tên (@username) bạn trong bài viết, chúng sẽ xuất hiện tại đây.',
                compact: true,
              ),
            ),
          ),
        ];
      }
      return [_squarePostGrid(_taggedPosts)];
    }

    // Tab 2: Đã lưu (own profile only) + shortcuts to Collections & Archive
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: _SavedCollectionsEntry(
                  onTap: () => openSavedCollections(context),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: _CollectionEntry(
                  mode: IgCollectionMode.archived,
                  icon: Icons.inventory_2_outlined,
                  label: 'Lưu trữ',
                  subtitle: 'bài viết đã ẩn',
                ),
              ),
            ],
          ),
        ),
      ),
      if (_loadingSaved)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(DnkSpacing.lg, 6, DnkSpacing.lg, 24),
            child: SkeletonPhotoGrid(count: 6),
          ),
        )
      else if (_savedPosts.isEmpty)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 26, horizontal: 20),
            child: EmptyState(
              icon: Icons.bookmark_border_rounded,
              title: 'Chưa lưu bài viết nào',
              message: 'Nhấn biểu tượng dấu trang trên bài viết bất kỳ để lưu lại xem sau.',
              compact: true,
            ),
          ),
        )
      else
        _squarePostGrid(_savedPosts),
    ];
  }

  Widget _squarePostGrid(List<Post> posts) {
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
            onTap: () {
              Haptics.tap();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PostDetailPage(postId: post.id),
                ),
              );
            },
          );
        }, childCount: posts.length),
      ),
    );
  }

  Widget _gardenStats(User user, AuthState auth) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      // Each block (glass stats ribbon → badge showcase → VIP → wallet → actions)
      // rises into place 55 ms after the previous one.
      child: DnkStagger(
        step: const Duration(milliseconds: 55),
        initialDelay: const Duration(milliseconds: 120),
        children: [
          _glassStatsRibbon(user),
          const SizedBox(height: 10),
          _badgeShowcaseRow(user),
          const SizedBox(height: 12),
          _vipCard(user),
          const SizedBox(height: 10),
          _walletCard(user),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ActionTile(
                  icon: Icons.manage_accounts_outlined,
                  label: 'Sửa hồ sơ',
                  onTap: _openEdit,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionTile(
                  icon: Icons.ios_share_rounded,
                  label: 'Chia sẻ',
                  onTap: _shareProfile,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionTile(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Ví',
                  onTap: _openWallet,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionTile(
                  icon: Icons.settings_outlined,
                  label: 'Cài đặt',
                  onTap: _openSettings,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _ActionTile(
                  icon: Icons.shield_moon_rounded,
                  label: 'Gia tộc',
                  onTap: () {
                    Haptics.tap();
                    AppNav.push(Routes.teams);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionTile(
                  icon: Icons.stars_rounded,
                  label: 'Sao DJ & Rút tiền',
                  onTap: _openWallet,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _glassStatsRibbon(User user) {
    final unlimited = user.isUnlimitedDiamonds;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _atmosphere.skyTint.withValues(alpha: 0.85),
                StreamPalette.night0.withValues(alpha: 0.78),
              ],
            ),
            border: Border.all(
              color: _atmosphere.accent.withValues(alpha: 0.34),
            ),
            boxShadow: [
              BoxShadow(
                color: _atmosphere.auroraPrimary.withValues(alpha: 0.12),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              _ribbonCell(
                value: formatCount(_followerCount),
                label: 'Người theo dõi',
                onTap: () => _openConnections(followers: true),
              ),
              _ribbonDivider(),
              _ribbonCell(
                value: formatCount(_followingCount),
                label: 'Đang theo dõi',
                onTap: () => _openConnections(followers: false),
              ),
              _ribbonDivider(),
              _ribbonCell(
                value: formatCount(_postsCount),
                label: 'Bài viết',
                onTap: () => _tabs.animateTo(0),
              ),
              _ribbonDivider(),
              _ribbonCell(
                value: '$_streak',
                label: 'Chuỗi ngày',
                accent: _streak > 0 ? _atmosphere.accent : null,
              ),
              _ribbonDivider(),
              _ribbonCell(
                value: unlimited ? '∞' : formatCount(user.diamonds ?? 0),
                label: 'Kim cương',
                accent: DnkColors.goldBright,
                onTap: _openWallet,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ribbonDivider() => Container(
        width: 1,
        height: 26,
        color: _atmosphere.accent.withValues(alpha: 0.18),
      );

  Widget _ribbonCell({
    required String value,
    required String label,
    Color? accent,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: accent ?? StreamPalette.paper,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.2,
                    fontWeight: FontWeight.w600,
                    color: StreamPalette.paperEdge.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badgeShowcaseRow(User user) {
    final vipStyle = VipStyles.of(user.vipTier);
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        children: [
          _showcaseBadgePill(
            onTap: () => AppNav.push(Routes.vip),
            borderColor: vipStyle.color.withValues(alpha: 0.55),
            leading: VipBadge(level: user.vipTier, compact: true, showMember: true),
            label: vipStyle.name,
            textColor: vipStyle.color,
          ),
          const SizedBox(width: 8),
          _showcaseBadgePill(
            onTap: () {
              Haptics.tap();
              AppNav.push(Routes.teams);
            },
            borderColor: _atmosphere.accent.withValues(alpha: 0.45),
            leading: (_clanEmblemId ?? '').isNotEmpty
                ? FamilyEmblemBadge(
                    emblemId: _clanEmblemId!,
                    size: 20,
                    showGlow: false,
                  )
                : Icon(
                    Icons.shield_moon_rounded,
                    size: 15,
                    color: _atmosphere.accent,
                  ),
            label: (_clanName ?? '').isNotEmpty ? _clanName! : 'Gia nhập Gia tộc',
            textColor: StreamPalette.paper,
          ),
          const SizedBox(width: 8),
          _showcaseBadgePill(
            borderColor: DnkColors.gold.withValues(alpha: 0.35),
            leading: const Icon(
              Icons.military_tech_rounded,
              size: 15,
              color: DnkColors.goldBright,
            ),
            label: 'Cấp ${user.level}',
            textColor: DnkColors.goldBright,
          ),
          if (_streak > 0) ...[
            const SizedBox(width: 8),
            _showcaseBadgePill(
              borderColor: DnkColors.warning.withValues(alpha: 0.45),
              leading: const Icon(
                Icons.local_fire_department_rounded,
                size: 15,
                color: DnkColors.warning,
              ),
              label: 'Bền bỉ $_streak ngày',
              textColor: DnkColors.warning,
            ),
          ],
          if (_postsCount >= 5) ...[
            const SizedBox(width: 8),
            _showcaseBadgePill(
              borderColor: DnkColors.jade.withValues(alpha: 0.45),
              leading: const Icon(
                Icons.auto_stories_rounded,
                size: 14,
                color: DnkColors.jade,
              ),
              label: 'Tác giả tích cực',
              textColor: DnkColors.jade,
            ),
          ],
        ],
      ),
    );
  }

  Widget _showcaseBadgePill({
    required Widget leading,
    required String label,
    required Color borderColor,
    required Color textColor,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: StreamPalette.night0.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            leading,
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vipCard(User user) {
    final tier = VipStyles.of(user.vipTier);
    final isSupreme = user.vipTier >= 10;
    final next = VipTier.fallback.firstWhere(
      (item) => item.level == user.vipTier + 1,
      orElse: () => tier,
    );
    final progress = (user.vipTier.clamp(0, 10) / 10.0);
    Widget card = Container(
      padding: const EdgeInsets.fromLTRB(15, 13, 14, 13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isSupreme
              ? [
                  const Color(0xFF442214).withValues(alpha: 0.90),
                  const Color(0xFF34142E).withValues(alpha: 0.92),
                  const Color(0xFF1A1026).withValues(alpha: 0.94),
                ]
              : [
                  tier.color.withValues(alpha: 0.24),
                  StreamPalette.night0.withValues(alpha: 0.72),
                  DnkColors.ink2.withValues(alpha: 0.74),
                ],
        ),
        border: isSupreme
            ? null
            : Border.all(color: tier.color.withValues(alpha: 0.38)),
        boxShadow: isSupreme
            ? [
                BoxShadow(
                  color: const Color(0xFFFFC846).withValues(alpha: 0.26),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: isSupreme
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFFE58A), Color(0xFFFF689C)],
                    )
                  : null,
              color: isSupreme ? null : tier.color.withValues(alpha: 0.14),
              border: Border.all(
                color: isSupreme
                    ? const Color(0xFFFFF4C8)
                    : tier.color.withValues(alpha: 0.55),
              ),
            ),
            child: Icon(
              isSupreme
                  ? Icons.workspace_premium_rounded
                  : (user.vipTier >= 5
                      ? Icons.diamond_rounded
                      : Icons.workspace_premium_rounded),
              size: 21,
              color: isSupreme ? const Color(0xFF2B1206) : tier.color,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'DNK VIP · ${tier.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: isSupreme ? const Color(0xFFFFEEAA) : tier.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    VipBadge(level: user.vipTier, compact: true, showMember: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  isSupreme
                      ? 'Đặc quyền chí tôn đỉnh cao DNK Radio'
                      : (tier.perk.isNotEmpty
                          ? tier.perk
                          : 'Chạm để khám phá đặc quyền ${next.name}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.5,
                    color: isSupreme
                        ? const Color(0xFFFFE2C4).withValues(alpha: 0.88)
                        : DnkColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: DnkColors.surface3,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isSupreme ? const Color(0xFFFFD868) : tier.color,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.chevron_right_rounded,
            size: 19,
            color: isSupreme ? const Color(0xFFFFE29A) : DnkColors.textTertiary,
          ),
        ],
      ),
    );
    if (isSupreme) {
      card = AnimatedGradientBorder(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        strokeWidth: 1.35,
        child: GoldShimmer(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          opacity: 0.28,
          child: card,
        ),
      );
    }
    return PressableScale(
      onTap: () => AppNav.push(Routes.vip),
      scale: 0.985,
      child: card,
    );
  }

  Widget _walletCard(User user) {
    final unlimited = user.isUnlimitedDiamonds;
    return GoldShimmer(
      borderRadius: BorderRadius.circular(DnkRadius.lg),
      opacity: 0.22,
      child: PressableScale(
        onTap: _openWallet,
        scale: 0.985,
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 12, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.lg),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xC02A1F13),
                Color(0xB8191320),
                Color(0xB4120F1C),
              ],
            ),
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
            boxShadow: [
              BoxShadow(
                color: DnkColors.gold.withValues(alpha: 0.08),
                blurRadius: 18,
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DnkColors.gold.withValues(alpha: 0.12),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.4),
                  ),
                ),
                child: const Icon(
                  Icons.local_fire_department_rounded,
                  size: 21,
                  color: DnkColors.goldBright,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Đèn treo trong vườn',
                      style: InkType.caption.copyWith(
                        color: StreamPalette.paperEdge,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (unlimited)
                          const PulseScale(
                            child: Text(
                              '∞',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                height: 1.1,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          )
                        else
                          CountUpText(
                            value: user.diamonds ?? 0,
                            formatter: formatThousands,
                            duration: const Duration(milliseconds: 800),
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            unlimited ? 'kim cương · ∞' : 'kim cương',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: StreamPalette.paperEdge.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PressableScale(
                onTap: _openTopup,
                scale: 0.94,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(DnkRadius.pill),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.6),
                    ),
                    color: DnkColors.gold.withValues(alpha: 0.08),
                  ),
                  child: const Text(
                    'Thêm thắt',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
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


/// Own-profile entry to the "Đã lưu" / "Lưu trữ" collections.
class _CollectionEntry extends StatelessWidget {
  const _CollectionEntry({
    required this.mode,
    required this.icon,
    required this.label,
    required this.subtitle,
  });

  final IgCollectionMode mode;
  final IconData icon;
  final String label;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        onTap: () {
          Haptics.tap();
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => IgCollectionPage(mode: mode),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            color: DnkColors.surface2,
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: DnkColors.goldBright),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: DnkColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width row opening the named saved-post collections (v3.6.0).
///
/// Sits directly under the flat "Đã lưu" / "Lưu trữ" pair: those two are the
/// automatic buckets, this is the filing layer where the reader creates their
/// own shelves ("Nhạc hay", "Công thức"…).
class _SavedCollectionsEntry extends StatelessWidget {
  const _SavedCollectionsEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            color: DnkColors.surface2,
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.collections_bookmark_outlined,
                size: 17,
                color: DnkColors.goldBright,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bộ sưu tập',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 1),
                    Text(
                      'tự chia ngăn cho tờ giấy đã lưu',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: DnkColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;


  @override
  Widget build(BuildContext context) {
    return Material(
      color: StreamPalette.night0.withValues(alpha: 0.66),
      borderRadius: BorderRadius.circular(DnkRadius.md),
      child: InkWell(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        borderRadius: BorderRadius.circular(DnkRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.18)),
          ),
          child: Column(
            children: [
              Icon(icon, size: 19, color: DnkColors.gold),
              const SizedBox(height: 5),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: DnkColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Prominent, labelled entry to the profile editor (avatar · cover · bio).
///
/// The old entry was a tiny "Chỉnh sửa" tile buried in the action grid, which
/// made avatar/cover editing effectively undiscoverable. This pill sits right
/// under the name, and the app-bar also has an account-edit action.
class _EditProfilePill extends StatelessWidget {
  const _EditProfilePill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: StreamPalette.night0.withValues(alpha: 0.58),
            border: Border.all(
              color: DnkColors.gold.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.edit_rounded,
                size: 12,
                color: DnkColors.goldBright,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Sửa ảnh đại diện · ảnh bìa · tiểu sử',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: InkType.caption.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: StreamPalette.paper.withValues(alpha: 0.94),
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

class _StickyGlassTabBarDelegate extends SliverPersistentHeaderDelegate {
  const _StickyGlassTabBarDelegate({
    required this.atmosphere,
    required this.child,
  });

  final ProfileAtmosphere atmosphere;
  final Widget child;

  @override
  double get minExtent => 64;

  @override
  double get maxExtent => 64;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          decoration: BoxDecoration(
            color: atmosphere.skyTint.withValues(alpha: 0.78),
            border: Border(
              top: BorderSide(color: atmosphere.accent.withValues(alpha: 0.22)),
              bottom: BorderSide(color: atmosphere.accent.withValues(alpha: 0.16)),
            ),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyGlassTabBarDelegate oldDelegate) =>
      oldDelegate.atmosphere != atmosphere || oldDelegate.child != child;
}

class _ProfileShellSkeleton extends StatelessWidget {
  const _ProfileShellSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: const [
        Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ShimmerBox(height: 300, radius: DnkRadius.lg),
        ),
        SizedBox(height: 14),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: ShimmerBox(height: 62, radius: 14)),
                  SizedBox(width: 8),
                  Expanded(child: ShimmerBox(height: 62, radius: 14)),
                  SizedBox(width: 8),
                  Expanded(child: ShimmerBox(height: 62, radius: 14)),
                ],
              ),
              SizedBox(height: 14),
              ShimmerBox(height: 74, radius: DnkRadius.md),
              SizedBox(height: 22),
              ShimmerBox(width: 150, height: 13),
              SizedBox(height: 12),
              SkeletonPhotoGrid(count: 9),
            ],
          ),
        ),
      ],
    );
  }
}
