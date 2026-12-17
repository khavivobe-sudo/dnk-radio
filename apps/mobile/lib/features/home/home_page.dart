import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/api_client.dart' show RankingUserEntry;
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/state/notifications_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_motion.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../chat/dm_entry.dart';
import '../chat/dm_inbox_state.dart';
import '../live/live_pro_api.dart';
import '../settings/dnk_drawer.dart';
import 'arched_window.dart';
import 'courtyard_presence.dart';
import 'daily_ritual.dart';
import 'lobby_facade.dart';
import 'lobby_refresh.dart';

/// The lobby: a calm, arched live-room list in front of one big lit window.
///
/// The list itself is deliberately simple (the dunukha.store “hakuna” mood):
/// thumbnail, title, DJ, listeners/likes, LIVE + timer, a gold hairline. Behind
/// it the arched-window backdrop breathes slowly; the far top has the followed
/// DJs, one slim “đèn của tôi” ritual strip and the list header with the real
/// presence count.
///
/// The moonlit courtyard that used to be the front door is no longer part of
/// this screen. It was a second, decorative way to read the same room list, and
/// having two entry surfaces made it ambiguous which one a listener had opened
/// — the list is now the only door. `courtyard_scene.dart` is left on disk, and
/// still covered by `test/lobby_courtyard_test.dart`, but nothing here builds it.
///
/// Data flow is unchanged: `api.rooms()` cursor pagination, pull-to-refresh,
/// shared realtime notification inbox, socket-driven rail refreshes, empty and
/// error states.
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.resumeSignal});

  /// Fires when the shell comes back to the Home tab.
  ///
  /// The tab lives in an `IndexedStack`, so its state — and therefore its room
  /// list — survives the whole session. Without this, a room that started while
  /// the listener was reading the feed would still be missing when they came
  /// back, and only a pull-to-refresh would surface it. Optional so the page can
  /// still be built on its own (tests, previews).
  final Listenable? resumeSignal;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const double _maxContentWidth = 560;

  final ScrollController _scroll = ScrollController();
  final GlobalKey _headerKey = GlobalKey();

  /// 0 at the top, 1 once the list has scrolled under the app bar.
  final ValueNotifier<double> _scrollFade = ValueNotifier<double>(0);
  final ValueNotifier<double> _headerFade = ValueNotifier<double>(1);

  final bool _showUpperFacade = false;
  bool _loading = true;
  Object? _error;
  List<LiveFollow> _following = const [];
  List<Room> _rooms = const [];
  List<ScheduledRoom> _upcoming = const [];
  final Set<String> _remindingIds = <String>{};
  List<RankingUserEntry> _djs = const [];
  String? _selectedTopic; // null = Tất cả; otherwise LiveCategory.code slug
  String _selectedSort = 'popular'; // popular | new | listeners
  String? _cursor;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _gridMode = false;

  static const List<({String code, String label})> _sortOptions = [
    (code: 'popular', label: 'Phổ biến'),
    (code: 'new', label: 'Mới lên sóng'),
    (code: 'listeners', label: 'Đông người nghe'),
  ];

  List<Room> get _visibleRooms {
    // Hide a room the shared registry has just announced as ended, even if this
    // widget's last fetch still lists it. Topic & sort filtering happens
    // server-side via `GET /api/v1/rooms?topic=<slug>&sort=<mode>`.
    return _rooms
        .where((r) => LivePresence.instance.isRoomLive(r))
        .toList(growable: false);
  }

  /// The follow rail, minus anyone the registry no longer considers live.
  List<LiveFollow> get _visibleFollowing {
    final out = <LiveFollow>[];
    for (final follow in _following) {
      final userId = follow.user.id;
      if (!LivePresence.instance.isUserLive(userId, hintRoomId: follow.roomId)) continue;
      if (LivePresence.instance.isRoomEnded(follow.roomId)) continue;
      out.add(follow);
    }
    return out;
  }

  DailyStreak _streak = const DailyStreak.cold();
  bool _lighting = false;

  /// Real server presence (`presence:update` socket, REST fallback). The lobby
  /// header shows it as “N người trong sân”.
  CourtyardPresence _presence = const CourtyardPresence.empty();
  bool _presenceFromSocket = false;

  /// Shared realtime inbox — drives the bell dot and is reused by the inbox
  /// screen so both always agree on the unread count.
  late final NotificationsState _notifications;
  DmInboxState? _dmInbox;
  final List<StreamSubscription<Map<String, dynamic>>> _socketSubs = [];
  Timer? _railRefreshTimer;

  /// Repaints the lobby the moment the registry learns a room ended, instead of
  /// waiting for this page's own 450 ms refresh debounce. Cheap: the listener is
  /// a single `setState` and the getters do the filtering.
  void _onLivePresenceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    LivePresence.instance.addListener(_onLivePresenceChanged);
    _notifications = NotificationsState.ensure(
      api: context.api,
      socket: context.sock,
    );
    _notifications.addListener(_onNotificationsChanged);
    _dmInbox = DmInboxState.ensure(
      api: context.api,
      socket: context.sock,
      myId: context.read<AuthState>().user?.id,
    );
    _dmInbox!.addListener(_onNotificationsChanged);
    SocialEvents.instance.addListener(_onSocialChanged);
    widget.resumeSignal?.addListener(_onResume);
    _socketSubs.add(
      context.sock.onMap('notification:new').listen(_onNotificationEvent),
    );
    _socketSubs.add(
      context.sock.onMap('follow:new').listen((_) => _scheduleRoomRefresh()),
    );
    _socketSubs.add(
      context.sock.onMap('room:started').listen((_) => _scheduleRoomRefresh()),
    );
    _socketSubs.add(
      context.sock.onMap('room:ended').listen((_) => _scheduleRoomRefresh()),
    );
    // The global "the lobby changed" nudge. `room:started` / `room:ended` only
    // reach followers and the room channel; this one reaches every device, which
    // is what makes a room appear or disappear without a manual refresh.
    _socketSubs.add(
      context.sock.onMap('rooms:changed').listen((_) => _scheduleRoomRefresh()),
    );
    _socketSubs.add(
      context.sock.onMap('presence:update').listen(_onPresenceEvent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _loadStreak();
      _refreshPresence();
    });
  }

  @override
  void dispose() {
    _railRefreshTimer?.cancel();
    LivePresence.instance.removeListener(_onLivePresenceChanged);
    for (final subscription in _socketSubs) {
      unawaited(subscription.cancel());
    }
    _socketSubs.clear();
    SocialEvents.instance.removeListener(_onSocialChanged);
    widget.resumeSignal?.removeListener(_onResume);
    _notifications.removeListener(_onNotificationsChanged);
    _dmInbox?.removeListener(_onNotificationsChanged);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _scrollFade.dispose();
    _headerFade.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    _scrollFade.value = (pos.pixels / 80).clamp(0.0, 1.0);

    final headerContext = _headerKey.currentContext;
    if (headerContext != null) {
      final box = headerContext.findRenderObject();
      if (box is RenderBox && box.attached) {
        final top = box.localToGlobal(Offset.zero).dy;
        final fade = ((top - 48) / 84).clamp(0.0, 1.0);
        if ((_headerFade.value - fade).abs() > 0.02) _headerFade.value = fade;
      }
    }

    if (pos.pixels > pos.maxScrollExtent - 420 && !_loadingMore && _hasMore) {
      _loadMore();
    }
  }

  void _onNotificationsChanged() {
    if (mounted) setState(() {});
  }

  void _onSocialChanged() => _scheduleRoomRefresh();

  /// The shell handed the tab back: refresh what a listener would expect to be
  /// current — the room list and the live rail — without blanking the screen.
  void _onResume() {
    if (!mounted) return;
    if (_scroll.hasClients && _scroll.offset > 36) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    unawaited(_load(silent: true));
    unawaited(_refreshRail());
    unawaited(_refreshPresence());
  }

  void _onPresenceEvent(Map<String, dynamic> payload) {
    final presence = CourtyardPresence.fromJson(payload);
    if (!mounted) return;
    setState(() {
      _presence = presence;
      _presenceFromSocket = true;
    });
  }

  Future<void> _refreshPresence() async {
    if (!mounted) return;
    final feed = await loadCourtyardFeed(context);
    if (!mounted) return;
    setState(() {
      if (!_presenceFromSocket) _presence = feed.presence;
    });
  }

  void _onNotificationEvent(Map<String, dynamic> payload) {
    final raw = payload['notification'];
    final source = raw is Map ? raw : payload;
    final type = '${source['type'] ?? source['event'] ?? ''}'.toLowerCase();
    if (type.isEmpty ||
        type.contains('live') ||
        type.contains('room') ||
        type.contains('follow')) {
      _scheduleRoomRefresh();
    }
  }

  /// Anything that can change the lobby: a room starting, ending, being reaped,
  /// or the people you follow going live. Both surfaces are refreshed — the
  /// room list is the one people actually stare at, and it used to be left
  /// untouched here, which is why an ended room stayed on screen and a newly
  /// started one never appeared until a manual refresh.
  void _scheduleRoomRefresh() {
    _railRefreshTimer?.cancel();
    _railRefreshTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      unawaited(_refreshRooms());
      unawaited(_refreshRail());
    });
  }

  /// Refetches the first page of the live list without touching the loading
  /// state, so a socket nudge cannot flash a skeleton over a list already shown.
  Future<void> _refreshRooms() async {
    try {
      final page = await context.api.rooms(
        limit: 20,
        topic: _selectedTopic,
        sort: _selectedSort,
      );
      if (!mounted) return;
      // Only reconcile the global ended-room registry on an unfiltered feed so
      // topic-filtered pages never mark rooms in other topics as ended.
      if (_selectedTopic == null) {
        LivePresence.instance.reconcile(page.items);
      }
      setState(() {
        _rooms = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      // A failed refresh keeps the previous list; the next nudge retries.
      debugPrint('lobby room refresh failed: $error');
    }
  }

  Future<void> _selectTopic(String? topicCode) async {
    if (_selectedTopic == topicCode) return;
    Haptics.tap();
    setState(() {
      _selectedTopic = topicCode;
      _cursor = null;
      _hasMore = true;
    });
    await _refreshRooms();
  }

  Future<void> _selectSort(String sortCode) async {
    if (_selectedSort == sortCode) return;
    Haptics.tap();
    setState(() {
      _selectedSort = sortCode;
      _cursor = null;
      _hasMore = true;
    });
    await _refreshRooms();
  }

  void _toggleGridMode() {
    Haptics.tap();
    setState(() => _gridMode = !_gridMode);
  }

  Future<void> _toggleUpcomingReminder(ScheduledRoom item) async {
    if (_remindingIds.contains(item.id)) return;
    Haptics.tap();
    setState(() => _remindingIds.add(item.id));
    try {
      final result = await context.api.toggleScheduleReminder(item.id);
      if (!mounted) return;
      setState(() {
        _upcoming = _upcoming
            .map(
              (s) => s.id == item.id
                  ? s.copyWith(
                      subscribedByMe: result.subscribed,
                      subscriberCount: result.subscriberCount,
                    )
                  : s,
            )
            .toList(growable: false);
      });
      showSnack(
        context,
        result.subscribed
            ? 'Đã bật nhắc lịch cho "${item.title}".'
            : 'Đã huỷ nhắc lịch cho "${item.title}".',
      );
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (mounted) showSnack(context, 'Không cập nhật được nhắc lịch.', isError: true);
    } finally {
      if (mounted) setState(() => _remindingIds.remove(item.id));
    }
  }

  Future<void> _refreshRail() async {
    try {
      final following = await context.api.followingLive();
      if (!mounted) return;
      setState(() => _following = following);
    } catch (error) {
      debugPrint('follow rail refresh failed: $error');
    }
  }

  Future<void> _loadDjs() async {
    try {
      final djs = await context.api.djRankings(limit: 10);
      if (!mounted) return;
      setState(() => _djs = djs);
    } catch (error) {
      debugPrint('lobby dj rail failed: $error');
    }
  }

  Future<void> _loadStreak() async {
    final streak = await DailyRitual.load();
    if (!mounted) return;
    setState(() => _streak = streak);
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) setState(() => _loading = true);
    if (!silent) setState(() => _error = null);
    unawaited(_notifications.refresh(silent: true));
    try {
      final roomsFuture = context.api.rooms(
        limit: 20,
        topic: _selectedTopic,
        sort: _selectedSort,
      );
      final followingFuture = context.api.hasSession
          ? context.api
              .followingLive()
              .catchError((_) => const <LiveFollow>[])
          : Future<List<LiveFollow>>.value(const <LiveFollow>[]);
      final upcomingFuture = context.api
          .upcomingSchedules(limit: 12)
          .catchError((_) => const <Map<String, dynamic>>[]);

      final page = await roomsFuture;
      final following = await followingFuture;
      final rawUpcoming = await upcomingFuture;
      if (!mounted) return;
      if (_selectedTopic == null) {
        LivePresence.instance.reconcile(page.items);
      }
      final upcoming = rawUpcoming
          .map(ScheduledRoom.fromJson)
          .where((s) => s.status == 'scheduled')
          .toList(growable: false);
      setState(() {
        _following = following;
        _rooms = page.items;
        _upcoming = upcoming;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
      unawaited(_loadDjs());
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
    if (_loadingMore || !_hasMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.api.rooms(
        cursor: _cursor,
        limit: 20,
        topic: _selectedTopic,
        sort: _selectedSort,
      );
      if (!mounted) return;
      setState(() {
        _rooms = [..._rooms, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(
        context,
        e is ApiException ? e.friendly : 'Không tải thêm được phòng.',
        isError: true,
      );
    }
  }

  void _openRoom(Room room) {
    // Guarded: tapping a card whose room just ended stays on the lobby instead of
    // pushing a dead route (see AppNav.openLiveRoom).
    unawaited(AppNav.openLiveRoom(room.id, room: room));
  }

  /// Opens the followed DJ's live room, or their profile when the room summary
  /// is missing (defensive: the backend may omit `roomId`).
  void _openFollow(LiveFollow follow) {
    Haptics.tap();
    if (follow.roomId.isEmpty) {
      AppNav.push(Routes.userProfile, args: follow.user.id);
      return;
    }
    unawaited(AppNav.openLiveRoom(follow.roomId));
  }

  void _openCreateRoom() {
    Haptics.tap();
    AppNav.push(Routes.createRoom);
  }

  void _openSearch() {
    Haptics.tap();
    AppNav.push(Routes.search);
  }

  Future<void> _openNotifications() async {
    Haptics.tap();
    await AppNav.push<void>(Routes.notifications);
    unawaited(_notifications.refresh(silent: true));
  }

  /// The follow rail's trailing chip: everyone I follow, live or not.
  void _openFollowingList() {
    final user = context.read<AuthState>().user;
    Haptics.tap();
    if (user == null) {
      _openSearch();
      return;
    }
    AppNav.push(Routes.userFollowing, args: user.id);
  }

  Future<void> _lightOwnLantern() async {
    if (_streak.litToday) {
      Haptics.tap();
      showSnack(context, 'Đêm nay đèn đã thắp rồi. Ngồi yên nghe nhạc nhé.');
      return;
    }
    Haptics.impact();
    setState(() => _lighting = true);
    final next = await DailyRitual.lightToday();
    if (!mounted) return;
    setState(() => _streak = next);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    setState(() => _lighting = false);
    showSnack(
      context,
      next.streak > 1
          ? 'Đêm thứ ${next.streak} bạn vẫn ở đây. Trăng đã nhớ tên bạn.'
          : 'Đèn đã thắp. Chào mừng bạn quay lại nghe nhạc.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DnkColors.ink,
      // The arched window owns the whole viewport, so the app bar must be able
      // to draw over it; body only, no appBar slot.
      body: _listSurface(context),
    );
  }

  // ---------------------------------------------------------------- list
  Widget _listSurface(BuildContext context) {
    final user = context.watch<AuthState>().user;
    return ColoredBox(
      key: const ValueKey<String>('lobby-list'),
      color: DnkColors.ink,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ---- the lit arched window behind the whole list
          Positioned.fill(child: ArchedWindowBackdrop(scroll: _scroll)),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: ArchPullRefresh(
                onRefresh: () => _load(silent: true),
                child: CustomScrollView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    _appBar(user),
                    if (_loading && _rooms.isEmpty) ...[
                      if (_showUpperFacade) const SliverToBoxAdapter(child: LobbyFacadeSkeleton()),
                      ..._skeletonSlivers(),
                    ]
                    else if (_error != null && _rooms.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: ErrorPane(error: _error!, onRetry: _load),
                      )
                    else ...[
                      if (_showUpperFacade) ...[
                        const SliverToBoxAdapter(child: SizedBox(height: 4)),
                        _heroSliver(),
                        _followRail(),
                        _ritualStrip(),
                        ..._liveNowSlivers(),
                        _categoryTilesSliver(),
                        ..._djRailSlivers(),
                        if (_upcoming.isNotEmpty) _upcomingStrip(),
                      ],
                      if (_visibleFollowing.isNotEmpty && !_showUpperFacade)
                        _compactFollowStrip(),
                      if (_visibleRooms.isNotEmpty)
                        SliverToBoxAdapter(
                          child: LobbyFeaturedLiveStrip(
                            rooms: _visibleRooms,
                            onOpenRoom: _openRoom,
                          ),
                        ),
                      SliverToBoxAdapter(child: KeyedSubtree(key: _headerKey, child: const SizedBox(height: 2))),
                      _filterBarSliver(),
                      _roomList(),
                      SliverToBoxAdapter(child: _footer()),
                    ],
                    SliverToBoxAdapter(
                      child: SizedBox(height: shellNavSafeBottom(context)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _appBar(User? user) {
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 66,
      leadingWidth: 44,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      // Frosted obsidian-glass header wash that deepens smoothly as content scrolls under it.
      flexibleSpace: IgnorePointer(
        child: AnimatedBuilder(
          animation: _scrollFade,
          builder: (context, _) {
            final fade = _scrollFade.value;
            return ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: 8 + 10 * fade,
                  sigmaY: 8 + 10 * fade,
                ),
                child: SizedBox.expand(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.lerp(
                        const Color(0xFF0A0712).withValues(alpha: 0.42),
                        const Color(0xFF100B1B).withValues(alpha: 0.90),
                        fade,
                      ),
                      border: Border(
                        bottom: BorderSide(
                          color: DnkColors.gold.withValues(alpha: 0.08 + 0.24 * fade),
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            DnkColors.ink.withValues(alpha: 0.48 * (1 - fade)),
                            DnkColors.ink.withValues(alpha: 0.10 * (1 - fade)),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.62, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      leading: const _NavMenuButton(),
      title: Row(
        children: [
          const ArchLogo(size: 24, glow: false),
          const SizedBox(width: 9),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'DNK Radio',
                    maxLines: 1,
                    style: AppTheme.brandDisplay(
                      14.5,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                // Live pulse radar & frosted online counter
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_presence.totalOnline > 0) ...[
                      const _LivePulseRadar(size: 13),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: DnkColors.success.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: DnkColors.success.withValues(alpha: 0.28),
                              width: 0.65,
                            ),
                          ),
                          child: Text(
                            _presence.totalOnline >= 1000
                                ? '${(_presence.totalOnline / 1000).toStringAsFixed(1)}K online'
                                : '${_presence.totalOnline} online',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 9.2,
                              height: 1.05,
                              letterSpacing: 0.2,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                              color: Color(0xFF9AF2BE),
                            ),
                          ),
                        ),
                      ),
                    ] else
                      const Flexible(
                        child: Text(
                          'ngôi nhà âm nhạc',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 9.5,
                            height: 1,
                            letterSpacing: 0.6,
                            color: DnkColors.textTertiary,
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
      actions: [
        _TopIconButton(
          icon: Icons.search_rounded,
          tooltip: 'Tìm kiếm',
          onTap: _openSearch,
        ),
        _TopIconButton(
          icon: Icons.chat_bubble_outline_rounded,
          tooltip: 'Tin nhắn',
          badgeCount: _dmInbox?.unreadTotal ?? 0,
          onTap: () => openDmInbox(context),
        ),
        _TopIconButton(
          icon: Icons.notifications_none_rounded,
          tooltip: 'Thông báo',
          badgeCount: _notifications.unread,
          onTap: _openNotifications,
        ),
        Padding(
          padding: const EdgeInsets.only(left: 2, right: 12),
          child: Center(
            child: DiamondChip(
              amount: user?.diamonds ?? 0,
              unlimited: user?.isUnlimitedDiamonds ?? false,
              onTap: () {
                Haptics.tap();
                AppNav.push(Routes.wallet);
              },
            ),
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- upcoming
  Widget _upcomingStrip() {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Sắp lên sóng',
            padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
          ),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _upcoming.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final show = _upcoming[index];
                final busy = _remindingIds.contains(show.id);
                return _UpcomingShowCard(
                  schedule: show,
                  busy: busy,
                  onToggleRemind: () => _toggleUpcomingReminder(show),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- ritual
  Widget _ritualStrip() {
    final lit = _streak.litToday || _lighting;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
        child: PressableScale(
          onTap: _lightOwnLantern,
          scale: 0.985,
          child: Container(
            padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
            decoration: BoxDecoration(
              color: DnkColors.surface2.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: lit
                    ? DnkColors.gold.withValues(alpha: 0.32)
                    : DnkColors.borderSoft,
              ),
            ),
            child: Row(
              children: [
                _MiniLamp(lit: lit),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Đèn của tôi',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                          if (_streak.streak > 0) ...[
                            const SizedBox(width: 6),
                            _StreakPips(streak: _streak.streak, lit: lit),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _streak.litToday
                            ? 'Đã thắp hôm nay · chuỗi ${_streak.streak} đêm'
                            : 'Thắp đèn hôm nay để giữ chuỗi ngày',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    gradient: _streak.litToday ? null : DnkColors.goldGradient,
                    color: _streak.litToday ? DnkColors.surface3 : null,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    _streak.litToday ? 'Đã thắp' : 'Thắp đèn',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: _streak.litToday
                          ? DnkColors.textTertiary
                          : DnkColors.textOnGold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ follow
  Widget _followRail() {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Đang phát sóng',
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            // The rail only shows the followed DJs who are live right now. The
            // trailing action is the way to everyone you follow, live or not —
            // it used to live on the courtyard's follow chip.
            trailing: _following.isNotEmpty
                ? TextButton(
                    onPressed: _openFollowingList,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'Tất cả',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  )
                : null,
          ),
          const Padding(
            padding: EdgeInsets.only(left: 16, bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AnimatedGoldHairline(width: 46, thickness: 1.1),
            ),
          ),
          if (_visibleFollowing.isEmpty)
            _followEmpty()
          else
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _visibleFollowing.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final follow = _visibleFollowing[index];
                  return FadeSlideIn(
                    index: index,
                    child: ArchRingAvatar(
                      name: follow.user.displayName,
                      imageUrl: context.api.absoluteUrl(follow.user.avatarUrl),
                      initials: follow.user.initials,
                      size: 50,
                      onTap: () => _openFollow(follow),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _followEmpty() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: DnkColors.surface2.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Row(
          children: [
            Icon(
              Icons.nights_stay_outlined,
              size: 15,
              color: DnkColors.gold.withValues(alpha: 0.8),
            ),
            const SizedBox(width: 9),
            const Expanded(
              child: Text(
                'Theo dõi ai đó để thấy họ phát sóng tại đây.',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
            TextButton(
              onPressed: _openSearch,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: const Text('Khám phá', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- rooms
  void _showRoomAiPreview(Room room) {
    Haptics.impact();
    final topic = (room.topic ?? '').trim().isEmpty ? 'Giao lưu âm nhạc đêm khuya' : room.topic!.trim();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DnkColors.surface,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded, size: 18, color: DnkColors.goldBright),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      room.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Tóm tắt AI 1 dòng: Phòng đang trò chuyện chủ đề "$topic" cùng DJ ${room.dj?.displayName ?? 'DNK'} (${room.listenerCount} thính giả).',
                style: const TextStyle(fontSize: 12.5, color: DnkColors.textSecondary, height: 1.45),
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: 'Vào phòng nghe ngay',
                icon: Icons.headphones_rounded,
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _openRoom(room);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ facade slivers
  Room? get _heroRoom {
    final live = _visibleRooms.where((r) => r.isOnAir).toList();
    if (live.isEmpty) return null;
    live.sort((a, b) => b.listenerCount.compareTo(a.listenerCount));
    return live.first;
  }

  Widget _heroSliver() {
    final show = _upcoming.isEmpty ? null : _upcoming.first;
    return SliverToBoxAdapter(
      child: LobbyHeroCarousel(
        topRoom: _selectedTopic == null ? _heroRoom : null,
        nextShow: show,
        topDj: _djs.isEmpty ? null : _djs.first,
        remindBusy: show != null && _remindingIds.contains(show.id),
        onOpenRoom: _openRoom,
        onToggleRemind: _toggleUpcomingReminder,
        onOpenProfile: (u) {
          Haptics.tap();
          AppNav.push(Routes.userProfile, args: u.id);
        },
        onCreateRoom: _openCreateRoom,
        onOpenSearch: _openSearch,
      ),
    );
  }

  List<Widget> _liveNowSlivers() {
    if (_selectedTopic != null) return const [];
    final hero = _heroRoom;
    final list = _visibleRooms.where((r) => r.isOnAir && r.id != hero?.id).toList()
      ..sort((a, b) => b.listenerCount.compareTo(a.listenerCount));
    if (list.isEmpty) return const [];
    return [
      const SliverToBoxAdapter(
        child: LobbySectionTitle(title: 'Đang sôi động', subtitle: 'Phòng đang có nhiều người nghe', icon: Icons.local_fire_department_rounded),
      ),
      SliverToBoxAdapter(child: LobbyLiveNowRail(rooms: list.take(8).toList(growable: false), onOpen: _openRoom)),
    ];
  }

  Widget _categoryTilesSliver() {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LobbySectionTitle(title: 'Khám phá theo chủ đề', icon: Icons.explore_rounded),
          LobbyCategoryTiles(
            selected: _selectedTopic,
            onSelect: (code) {
              unawaited(_selectTopic(code));
              _revealList();
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _djRailSlivers() {
    if (_djs.isEmpty) return const [];
    return [
      const SliverToBoxAdapter(
        child: LobbySectionTitle(title: 'DJ nổi bật tuần này', icon: Icons.emoji_events_rounded),
      ),
      SliverToBoxAdapter(
        child: LobbyDjRail(
          entries: _djs,
          onOpen: (u) {
            Haptics.tap();
            AppNav.push(Routes.userProfile, args: u.id);
          },
        ),
      ),
    ];
  }

  Widget _filterBarSliver() {
    return SliverPersistentHeader(
      pinned: true,
      delegate: LobbyFilterBarDelegate(
        topPadding: 0,
        selectedTopic: _selectedTopic,
        selectedSort: _selectedSort,
        sortOptions: _sortOptions,
        onTopic: _selectTopic,
        onSort: _selectSort,
        liveCount: _visibleRooms.length,
        onlineCount: _presence.totalOnline,
        isGrid: _gridMode,
        onToggleGrid: _toggleGridMode,
        onRefresh: () {
          Haptics.tap();
          _load();
        },
      ),
    );
  }

  void _revealList() {
    final ctx = _headerKey.currentContext;
    if (ctx == null) return;
    unawaited(
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        alignment: 0.0,
      ),
    );
  }

  void _openUpcomingSheet() {
    Haptics.tap();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DnkColors.surface,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Sắp lên sóng', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              if (_upcoming.isEmpty) ...[
                const Text(
                  'Chưa có chương trình nào được lên lịch. Hãy là người đầu tiên đặt lịch cho cả nhà chờ nghe.',
                  style: TextStyle(fontSize: 12.5, color: DnkColors.textSecondary, height: 1.45),
                ),
                const SizedBox(height: 14),
                PrimaryButton(
                  label: 'Tạo phòng / đặt lịch',
                  icon: Icons.event_rounded,
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _openCreateRoom();
                  },
                ),
              ] else
                for (final show in _upcoming.take(6))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(show.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '${show.scheduledAt.day.toString().padLeft(2, '0')}/${show.scheduledAt.month.toString().padLeft(2, '0')} · '
                      '${show.scheduledAt.hour.toString().padLeft(2, '0')}:${show.scheduledAt.minute.toString().padLeft(2, '0')} · ${show.categoryLabel}',
                    ),
                    trailing: Icon(
                      show.subscribedByMe ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                      color: DnkColors.goldBright,
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _toggleUpcomingReminder(show);
                    },
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compactFollowStrip() {
    final following = _visibleFollowing;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: following.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final follow = following[index];
              return ArchRingAvatar(
                name: follow.user.displayName,
                imageUrl: context.api.absoluteUrl(follow.user.avatarUrl),
                initials: follow.user.initials,
                size: 46,
                onTap: () => _openFollow(follow),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _roomList() {
    final visible = _visibleRooms;
    if (visible.isEmpty) {
      final topicLabel = _selectedTopic == null
          ? null
          : LiveCategories.labelOf(_selectedTopic);
      return SliverToBoxAdapter(
        child: LobbyEmptyState(
          title: topicLabel == null ? 'Chưa có phòng Live nào' : 'Chưa có phòng thuộc chủ đề này',
          message: topicLabel == null
              ? 'Hãy là người mở sóng đầu tiên hôm nay và mời cả nhà cùng nghe.'
              : 'Thử chọn danh mục khác hoặc tự mở phòng mới cho chủ đề $topicLabel.',
          onCreate: _openCreateRoom,
          onSchedule: _openUpcomingSheet,
        ),
      );
    }
    if (_gridMode) {
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 11,
            crossAxisSpacing: 10,
            childAspectRatio: 0.68,
          ),
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final room = visible[index];
            return GestureDetector(
              onLongPress: () => _showRoomAiPreview(room),
              child: LobbyRoomCard(
                room: room,
                rank: index + 1,
                grid: true,
                onTap: () => _openRoom(room),
              ),
            );
          },
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      sliver: SliverList.builder(
        itemCount: visible.length,
        itemBuilder: (context, index) {
          final room = visible[index];
          return Padding(
            padding: EdgeInsets.only(
              bottom: index == visible.length - 1 ? 0 : 12,
            ),
            child: DnkRise(
              delay: Duration(milliseconds: 38 * (index % 6)),
              offset: 16,
              scaleFrom: 0.985,
              child: GestureDetector(
                onLongPress: () => _showRoomAiPreview(room),
                child: LobbyRoomCard(
                  room: room,
                  rank: index + 1,
                  onTap: () => _openRoom(room),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
  List<Widget> _skeletonSlivers() {
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 14)),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: 6,
          itemBuilder: (_, index) => Padding(
            padding: EdgeInsets.only(bottom: index == 5 ? 0 : 10),
            child: const _RoomSkeleton(),
          ),
        ),
      ),
    ];
  }

  Widget _footer() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          // Skeleton bar rather than a bare spinner: the list footer is a
          // continuation of the list, so it should shimmer like one.
          child: ShimmerBox(width: 92, height: 10, radius: 5),
        ),
      );
    }
    if (!_hasMore && _visibleRooms.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          children: [
            const OrnamentDivider(width: 90, opacity: 0.4),
            const SizedBox(height: 8),
            Text(
              'Bạn đã xem hết phòng Live đang mở',
              style: TextStyle(
                fontSize: 10.5,
                color: DnkColors.textTertiary.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      );
    }
    return const SizedBox(height: 8);
  }
}

class _UpcomingShowCard extends StatelessWidget {
  const _UpcomingShowCard({
    required this.schedule,
    required this.busy,
    required this.onToggleRemind,
  });

  final ScheduledRoom schedule;
  final bool busy;
  final VoidCallback onToggleRemind;

  String _timeLabel(DateTime at) {
    final now = DateTime.now();
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
    if (sameDay) return '$hh:$mm · Hôm nay';
    return '$hh:$mm · ${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final dj = schedule.dj;
    final subscribed = schedule.subscribedByMe;
    return Container(
      width: 236,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: DnkColors.surface2.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(
          color: subscribed
              ? DnkColors.gold.withValues(alpha: 0.48)
              : DnkColors.borderSoft,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 12, color: DnkColors.goldBright),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _timeLabel(schedule.scheduledAt),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
              if (schedule.subscriberCount > 0)
                Text(
                  '${schedule.subscriberCount} 🔔',
                  style: const TextStyle(fontSize: 10, color: DnkColors.textTertiary),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            schedule.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: DnkColors.textPrimary,
            ),
          ),
          const Spacer(),
          Row(
            children: [
              if (dj != null) ...[
                DnkAvatar(imageUrl: dj.avatarUrl, initials: dj.initials, size: 22),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  dj?.displayName ?? schedule.categoryLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: DnkColors.textSecondary),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: busy ? null : onToggleRemind,
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                  decoration: BoxDecoration(
                    gradient: subscribed ? null : DnkColors.goldGradient,
                    color: subscribed ? DnkColors.surface3 : null,
                    borderRadius: BorderRadius.circular(DnkRadius.pill),
                    border: Border.all(
                      color: subscribed
                          ? DnkColors.gold.withValues(alpha: 0.45)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        subscribed
                            ? Icons.notifications_active_rounded
                            : Icons.notifications_none_rounded,
                        size: 12,
                        color: subscribed ? DnkColors.goldBright : DnkColors.textOnGold,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        subscribed ? 'Đã nhắc' : 'Nhắc tôi',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: subscribed ? DnkColors.goldBright : DnkColors.textOnGold,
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
    );
  }
}

/// Tiny glowing lamp used by the slim ritual strip.
class _MiniLamp extends StatelessWidget {
  const _MiniLamp({required this.lit});

  final bool lit;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 26,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 20,
            height: 26,
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(9),
                bottom: Radius.circular(6),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: lit
                    ? const [Color(0xFFFFECB8), Color(0xFFE2A95F)]
                    : const [Color(0xFF4E4256), Color(0xFF2E2735)],
              ),
              border: Border.all(
                color: DnkColors.gold.withValues(alpha: lit ? 0.55 : 0.25),
              ),
              boxShadow: lit
                  ? [
                      BoxShadow(
                        color: DnkColors.gold.withValues(alpha: 0.35),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
          ),
          // brass caps: a tiny, recognisable lantern silhouette
          Positioned(
            top: 2,
            child: Container(
              width: 10,
              height: 1.6,
              decoration: BoxDecoration(
                color: const Color(0xFF2A2019),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          Positioned(
            bottom: 2,
            child: Container(
              width: 10,
              height: 1.6,
              decoration: BoxDecoration(
                color: const Color(0xFF2A2019),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          if (lit)
            Container(
              width: 5,
              height: 9,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: const Color(0xFFFFF6DA),
              ),
            ),
        ],
      ),
    );
  }
}

class _StreakPips extends StatelessWidget {
  const _StreakPips({required this.streak, required this.lit});

  final int streak;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final count = streak.clamp(1, 5);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          Container(
            width: 3.5,
            height: 3.5,
            margin: EdgeInsets.only(right: i == count - 1 ? 0 : 1.6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i == count - 1
                  ? (lit ? DnkColors.goldBright : DnkColors.goldDeep)
                  : DnkColors.gold.withValues(alpha: 0.55),
            ),
          ),
      ],
    );
  }
}

/// Loading skeleton shaped like the flagship luxury live-room card.
class _RoomSkeleton extends StatelessWidget {
  const _RoomSkeleton();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        height: 142,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DnkColors.surface2.withValues(alpha: 0.86),
              DnkColors.surface.withValues(alpha: 0.90),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.16)),
        ),
        child: const Padding(
          padding: EdgeInsets.fromLTRB(12, 11, 12, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      ShimmerBox(width: 56, height: 18, radius: 9),
                      SizedBox(width: 6),
                      ShimmerBox(width: 72, height: 18, radius: 9),
                    ],
                  ),
                  ShimmerBox(width: 52, height: 18, radius: 9),
                ],
              ),
              Row(
                children: [
                  ShimmerBox(width: 54, height: 54, radius: 27),
                  SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(width: 185, height: 14, radius: 6),
                        SizedBox(height: 8),
                        ShimmerBox(width: 112, height: 11, radius: 5),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ShimmerBox(width: 120, height: 18, radius: 9),
                  ShimmerBox(width: 82, height: 24, radius: 12),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// MD3 leading menu affordance for the lobby's top app bar.
///
/// Opens the shell drawer. Kept as a plain [DrawerButton]-lookalike so it reads
/// as navigation (three lines) rather than as an action, which is what the spec
/// asks for at the leading edge of a top app bar.
class _NavMenuButton extends StatelessWidget {
  const _NavMenuButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Menu',
      onPressed: () {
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
      },
      icon: const Icon(
        Icons.menu_rounded,
        size: 23,
        color: DnkColors.textPrimary,
      ),
    );
  }
}

/// MD3 icon button with a state layered badge slot.
///
/// Replaces the v4 version: the icon now sits inside the spec's 48 dp target
/// with a circular state layer on press, and the unread signal is a real MD3
/// badge (a count, not just a dot) so "3 thông báo" reads without opening it.
class _TopIconButton extends StatelessWidget {
  const _TopIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.badgeCount = 0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  /// Unread count painted into the MD3 badge; 0 hides it.
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        Haptics.tap();
        onTap();
      },
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
      style: IconButton.styleFrom(
        foregroundColor: Md3.onSurface,
        highlightColor: Md3.onSurface.withValues(alpha: Md3.statePressed),
      ),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF171124).withValues(alpha: 0.72),
              border: Border.all(
                color: DnkColors.gold.withValues(alpha: 0.22),
                width: 0.75,
              ),
            ),
            child: Icon(icon, size: 18.5, color: DnkColors.textPrimary),
          ),
          if (badgeCount > 0)
            Positioned(
              right: -3,
              top: -3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: DnkColors.heart,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: DnkColors.ink, width: 1.2),
                ),
                alignment: Alignment.center,
                child: Text(
                  badgeCount > 99 ? '99+' : '$badgeCount',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Animated live pulse radar rings used beside the online counter in the lobby header.
class _LivePulseRadar extends StatefulWidget {
  const _LivePulseRadar({this.size = 13});

  final double size;

  @override
  State<_LivePulseRadar> createState() => _LivePulseRadarState();
}

class _LivePulseRadarState extends State<_LivePulseRadar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      if (_c.isAnimating) _c.stop();
      _c.value = 0.45;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _RadarPulsePainter(progress: _c),
        ),
      ),
    );
  }
}

class _RadarPulsePainter extends CustomPainter {
  _RadarPulsePainter({required this.progress}) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = size.shortestSide / 2;
    final p = progress.value;

    for (final offset in [0.0, 0.5]) {
      final t = (p + offset) % 1.0;
      final r = 2.0 + (maxR - 2.0) * t;
      final alpha = (1.0 - t) * 0.65;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = DnkColors.success.withValues(alpha: alpha),
      );
    }

    canvas.drawCircle(
      c,
      2.3,
      Paint()..color = DnkColors.success,
    );
  }

  @override
  bool shouldRepaint(covariant _RadarPulsePainter old) => false;
}
