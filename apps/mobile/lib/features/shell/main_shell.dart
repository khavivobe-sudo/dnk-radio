import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/audio/ambient_sound.dart';
import '../../core/platform/app_links.dart';
import '../../core/router/deferred_pillars.dart';
import '../../core/router/routes.dart';
import '../../core/services/realtime_notification_service.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/mini_player.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/deferred_loader.dart';
import '../../core/widgets/offline_banner.dart';
import '../chat/dm_e2ee.dart';
import '../chat/dm_inbox_state.dart';
import '../common/welcome_treasure_scroll.dart';
import '../home/home_page.dart';
import '../live/live_room_controller.dart';
import '../live/widgets/mini_player_bar.dart';
import '../live/widgets/petal_fairy_banner.dart';
import 'app_nav_bar.dart';

/// The persistent app shell.
///
/// v5.0.0 — the shell is now a Material Design 3 navigation system: five
/// destinations (Home · Feed · Community · Ranking · Profile) around a docked
/// FAB for going live, with MD3 active indicators, state layers and badges.
/// The old glass "gate bar" is gone; `AppNavBar` owns the bar geometry and the
/// shell only decides which page is showing.
class MainShell extends StatefulWidget {
  const MainShell({super.key, this.initialIndex = Routes.tabHome});

  final int initialIndex;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin {
  late int _index = _normalise(widget.initialIndex);
  late final Set<int> _activatedTabs = <int>{_index};
  int _tabDirection = 1;
  int _goLiveNonce = 0;

  /// True for a short window after a tab switch: the MD3 active indicator
  /// shimmers so the tap reads as acknowledged while the page lays out.
  bool _activating = false;
  Timer? _activatingTimer;

  /// Tab-switch choreography. An [IndexedStack] keeps every page alive (scroll
  /// positions, audio, sockets), and swapping its index plays a silky HarmonyOS-
  /// style directional glide + subtle zoom settle (380 ms, zero input lag).
  late final AnimationController _switchFx = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  );
  late final Animation<double> _switchEase = CurvedAnimation(
    parent: _switchFx,
    curve: const Cubic(0.20, 0.90, 0.15, 1.0),
  );

  /// Shared DM inbox — feeds the message badge on the Community destination.
  DmInboxState? _dmInbox;

  /// Bumped every time Home becomes the visible tab, so the lobby can refresh
  /// the room list it kept alive in the stack. See `HomePage.resumeSignal`.
  final ValueNotifier<int> _homeResume = ValueNotifier<int>(0);
  final ValueNotifier<int> _feedScrollTop = ValueNotifier<int>(0);

  StreamSubscription<String>? _linkSub;
  StreamSubscription<String>? _dmLinkSub;
  StreamSubscription<void>? _inboxLinkSub;
  StreamSubscription<Map<String, dynamic>>? _globalAnnSub;
  StreamSubscription<Map<String, dynamic>>? _globalVipSub;
  final ValueNotifier<GlobalBannerItem?> _shellBanner = ValueNotifier<GlobalBannerItem?>(null);
  final List<GlobalBannerItem> _shellBannerQueue = <GlobalBannerItem>[];
  final Set<String> _seenShellBannerIds = <String>{};

  static int _shellBannerPriority(String kind) =>
      kind == 'admin_broadcast' ? 3 : (kind == 'vip_gift' ? 2 : 1);

  void _enqueueShellBanner(Map<String, dynamic> payload) {
    if (!mounted) return;
    // LiveRoomPage renders its own top-level PetalFairyBanner when open.
    if (LiveRoomController.routeOpenOrOpening) return;
    final item = GlobalBannerItem.fromServerPayload(payload);
    if (item.id.isNotEmpty && !_seenShellBannerIds.add(item.id)) return;
    if (_seenShellBannerIds.length > 100) {
      _seenShellBannerIds.clear();
      _seenShellBannerIds.add(item.id);
    }
    final incomingPrio = _shellBannerPriority(item.kind);
    final current = _shellBanner.value;
    if (current == null) {
      _shellBanner.value = item;
      return;
    }
    if (incomingPrio > _shellBannerPriority(current.kind)) {
      _shellBannerQueue.insert(0, current);
      _shellBanner.value = item;
      return;
    }
    var insertIdx = _shellBannerQueue.length;
    for (var i = 0; i < _shellBannerQueue.length; i++) {
      if (incomingPrio > _shellBannerPriority(_shellBannerQueue[i].kind)) {
        insertIdx = i;
        break;
      }
    }
    _shellBannerQueue.insert(insertIdx, item);
    if (_shellBannerQueue.length > 6) _shellBannerQueue.removeLast();
  }

  void _dismissShellBanner() {
    if (!mounted) return;
    if (_shellBannerQueue.isNotEmpty) {
      _shellBanner.value = _shellBannerQueue.removeAt(0);
    } else {
      _shellBanner.value = null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final user = context.read<AuthState>().user;
      _dmInbox = DmInboxState.ensure(
        api: context.api,
        socket: context.sock,
        myId: user?.id,
      );
      _dmInbox!.addListener(_onInboxChanged);
      if (user != null && user.id.isNotEmpty) {
        // Publish local X25519 E2EE public key automatically so 1:1 DM peers can
        // encrypt immediately on first message.
        unawaited(
          DmE2eeVault.instance.publishPublicKeyIfNeeded(
            userId: user.id,
            api: context.api,
            store: context.dnk.store,
          ),
        );
        unawaited(
          RealtimeNotificationService.instance
              .attach(api: context.api, socket: context.sock, myId: user.id)
              .then((_) {
            if (mounted) {
              unawaited(RealtimeNotificationService.instance.maybePromptPermission(context));
            }
          }),
        );
        // v8.0.0 — Unfurl the antique treasure-map welcome scroll once for brand-new accounts.
        Future<void>.delayed(const Duration(milliseconds: 550), () {
          if (!mounted) return;
          unawaited(showWelcomeTreasureScrollIfFirstTime(context, userId: user.id));
        });
      }
      _globalAnnSub = context.sock.onMap('app:global_announcement').listen(_enqueueShellBanner);
      _globalVipSub = context.sock.onMap('app:global_vip_gift').listen(_enqueueShellBanner);
    });
    _openPendingDeepLink();
    _linkSub = AppLinks.instance.linkStream.listen((roomId) {
      AppLinks.instance.consume();
      _openRoom(roomId);
    });
    _dmLinkSub = AppLinks.instance.dmLinkStream.listen((conversationId) {
      AppLinks.instance.consumeDm();
      unawaited(RealtimeNotificationService.instance.openDmByConversationId(conversationId));
    });
    _inboxLinkSub = AppLinks.instance.inboxLinkStream.listen((_) {
      AppLinks.instance.consumeInbox();
      if (mounted) unawaited(_openDmInboxDeferred());
    });
  }

  Future<void> _openDmInboxDeferred() async {
    try {
      await DeferredModuleRegistry.ensureLoaded(
        DeferredPillars.dmId,
        DeferredPillars.loadDm,
      );
      if (!mounted) return;
      await DeferredPillars.openDmInbox(context);
    } catch (_) {}
  }

  @override
  void dispose() {
    _activatingTimer?.cancel();
    (_switchEase as CurvedAnimation).dispose();
    _switchFx.dispose();
    _dmInbox?.removeListener(_onInboxChanged);
    RealtimeNotificationService.instance.detach();
    unawaited(_linkSub?.cancel());
    unawaited(_dmLinkSub?.cancel());
    unawaited(_inboxLinkSub?.cancel());
    unawaited(_globalAnnSub?.cancel());
    unawaited(_globalVipSub?.cancel());
    _shellBanner.dispose();
    _homeResume.dispose();
    _feedScrollTop.dispose();
    super.dispose();
  }

  /// A link that arrived before this widget existed — a cold start from a
  /// shared room or outside-app DM/Live notification.
  void _openPendingDeepLink() {
    final roomId = AppLinks.instance.pendingRoom.value;
    final dmId = AppLinks.instance.pendingDmConversation.value;
    final inbox = AppLinks.instance.pendingOpenInbox.value;
    if (roomId == null && dmId == null && !inbox) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (roomId != null) {
        AppLinks.instance.consume();
        _openRoom(roomId);
      } else if (dmId != null) {
        AppLinks.instance.consumeDm();
        unawaited(RealtimeNotificationService.instance.openDmByConversationId(dmId));
      } else if (inbox) {
        AppLinks.instance.consumeInbox();
        unawaited(_openDmInboxDeferred());
      }
    });
  }

  /// `dnkradio://live/<roomId>` → the live room, from wherever the shell is.
  ///
  /// Under 5.1.0 this is the only deep link target; an unknown id still routes
  /// and lets the room screen render its own "room not found" state.
  void _openRoom(String roomId) {
    if (roomId.isEmpty || !mounted) return;
    Haptics.tap();
    // Guarded: a deep link can point at a room that has already ended.
    unawaited(AppNav.openLiveRoom(roomId));
  }

  void _onInboxChanged() {
    if (mounted) setState(() {});
  }

  void _flashActivating() {
    _activatingTimer?.cancel();
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return;
    setState(() => _activating = true);
    _activatingTimer = Timer(const Duration(milliseconds: 420), () {
      if (mounted) setState(() => _activating = false);
    });
  }

  /// The five page tabs, in the order they are stacked in the [IndexedStack].
  static const _tabs = <int>[
    Routes.tabHome,
    Routes.tabFeed,
    Routes.tabCommunity,
    Routes.tabRanking,
    Routes.tabProfile,
  ];

  /// The FAB (`tabGoLive`) is not a page — it must never become `_index`.
  static int _normalise(int value) {
    if (_tabs.contains(value)) return value;
    return Routes.tabHome;
  }

  void _onTap(int i) {
    Haptics.tap();
    AmbientSound.instance.wake();
    if (i == Routes.tabGoLive) {
      Haptics.impact();
      _goLiveNonce++;
      Navigator.of(context).pushNamed(Routes.createRoom);
      return;
    }
    if (i == _index) {
      // tapping the active destination scrolls its page to the top
      setState(() => _goLiveNonce++);
      if (i == Routes.tabHome) _homeResume.value++;
      if (i == Routes.tabFeed) _feedScrollTop.value++;
      return;
    }
    // No chime here on purpose: tab switching is a high-frequency, purely
    // navigational action, and a sound on every tab press gets tiring fast. The
    // haptic tap above is the feedback; the ambient bed is kept alive by wake().
    _flashActivating();
    final prevSlot = _tabs.indexOf(_index);
    final nextSlot = _tabs.indexOf(i);
    _tabDirection = nextSlot >= prevSlot ? 1 : -1;
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!reduced) _switchFx.forward(from: 0);
    setState(() {
      _index = i;
      _activatedTabs.add(i);
    });
    if (i == Routes.tabHome) _homeResume.value++;
  }

  @override
  Widget build(BuildContext context) {
    final mini = context.watch<MiniPlayerState>();
    final showMini = mini.hasSession && !mini.isExpanded;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final palette = DayPhaseScope.paletteOf(context);

    // The Community destination carries the DM unread badge: it is the front
    // door to the social half, and the inbox otherwise hides behind the drawer.
    final badges = <int, int>{};
    final unread = _dmInbox?.unreadTotal ?? 0;
    if (unread > 0) badges[Routes.tabCommunity] = unread;

    return Scaffold(
      backgroundColor: palette.ink,
      extendBody: true,
      drawer: DeferredModuleLoader(
        moduleId: DeferredPillars.walletVipId,
        label: 'Đang mở trình đơn…',
        compact: true,
        eager: DeferredPillars.isEager,
        loadLibrary: DeferredPillars.loadWalletVip,
        builder: (_) => DeferredPillars.buildDnkDrawer(),
      ),
      body: Stack(
        children: [
          // ---- tab pages (kept alive so scroll positions + audio survive)
          //
          // Offscreen tabs sit inside `TickerMode(enabled: false)` so ambient
          // scenes (Home arched window, Profile moonlit garden) NEVER burn CPU/GPU
          // while another tab is active. Each tab also gets its own `RepaintBoundary`.
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _switchEase,
              builder: (context, child) {
                final t = _switchEase.value;
                if (t >= 0.999) return child!;
                return Transform.translate(
                  offset: Offset(20.0 * _tabDirection * (1 - t), 5.0 * (1 - t)),
                  child: Transform.scale(
                    scale: 0.978 + 0.022 * t,
                    child: child,
                  ),
                );
              },
              child: FadeTransition(
                opacity: Tween<double>(begin: 0.24, end: 1.0).animate(_switchEase),
                child: IndexedStack(
                  index: _tabs.indexOf(_index),
                  children: [
                    TickerMode(
                      enabled: _index == Routes.tabHome,
                      child: RepaintBoundary(
                        child: _activatedTabs.contains(Routes.tabHome)
                            ? HomePage(resumeSignal: _homeResume)
                            : const SizedBox.shrink(),
                      ),
                    ),
                    TickerMode(
                      enabled: _index == Routes.tabFeed,
                      child: RepaintBoundary(
                        child: _activatedTabs.contains(Routes.tabFeed)
                            ? DeferredModuleLoader(
                                moduleId: DeferredPillars.communityId,
                                label: 'Đang tải Bảng tin…',
                                compact: true,
                                eager: DeferredPillars.isEager,
                                loadLibrary: DeferredPillars.loadCommunity,
                                builder: (_) => DeferredPillars.buildFeedPage(
                                  scrollToTopSignal: _feedScrollTop,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    TickerMode(
                      enabled: _index == Routes.tabCommunity,
                      child: RepaintBoundary(
                        child: _activatedTabs.contains(Routes.tabCommunity)
                            ? DeferredModuleLoader(
                                moduleId: DeferredPillars.communityId,
                                label: 'Đang tải Cộng đồng…',
                                compact: true,
                                eager: DeferredPillars.isEager,
                                loadLibrary: DeferredPillars.loadCommunity,
                                builder: (_) =>
                                    DeferredPillars.buildCommunityTabPage(),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    TickerMode(
                      enabled: _index == Routes.tabRanking,
                      child: RepaintBoundary(
                        child: _activatedTabs.contains(Routes.tabRanking)
                            ? DeferredModuleLoader(
                                moduleId: DeferredPillars.walletVipId,
                                label: 'Đang tải Bảng xếp hạng…',
                                compact: true,
                                eager: DeferredPillars.isEager,
                                loadLibrary: DeferredPillars.loadWalletVip,
                                builder: (_) =>
                                    DeferredPillars.buildRankingPage(),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    TickerMode(
                      enabled: _index == Routes.tabProfile,
                      child: RepaintBoundary(
                        child: _activatedTabs.contains(Routes.tabProfile)
                            ? DeferredModuleLoader(
                                moduleId: DeferredPillars.walletVipId,
                                label: 'Đang tải Hồ sơ…',
                                compact: true,
                                eager: DeferredPillars.isEager,
                                loadLibrary: DeferredPillars.loadWalletVip,
                                builder: (_) =>
                                    DeferredPillars.buildProfilePage(),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ---- global offline / network-recovery slim banner
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: OfflineBanner(connectivity: context.dnk.connectivity),
          ),

          // ---- v8.1 global Admin 15s & Cross-Room VIP Gift petal/fairy banner
          Positioned(
            top: MediaQuery.viewPaddingOf(context).top + 8,
            left: 12,
            right: 12,
            child: ValueListenableBuilder<GlobalBannerItem?>(
              valueListenable: _shellBanner,
              builder: (context, bannerItem, _) {
                if (bannerItem == null) return const SizedBox.shrink();
                return PetalFairyBanner(
                  key: ValueKey('shell-banner-${bannerItem.id}'),
                  item: bannerItem,
                  onExpired: _dismissShellBanner,
                  onTapRoom: (roomId, _) => _openRoom(roomId),
                );
              },
            ),
          ),

          // ---- mini player floats above the nav bar
          Positioned(
            left: 10,
            right: 10,
            bottom: kBottomBarHeight + bottomInset + 10,
            child: AnimatedSlide(
              offset: showMini ? Offset.zero : const Offset(0, 1.2),
              duration: Md3.standard,
              curve: Md3.standardCurve,
              child: AnimatedOpacity(
                opacity: showMini ? 1 : 0,
                duration: Md3.standard,
                child: const MiniPlayerBar(),
              ),
            ),
          ),

          // ---- MD3 navigation bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AppNavBar(
              key: const Key('dnk-app-nav-bar'),
              index: _index,
              onTap: _onTap,
              bottomInset: bottomInset,
              badges: badges,
              // A tab switch opens a "first paint" window: the indicator
              // shimmers for a beat so the tap reads as acknowledged even
              // before the new page has laid out.
              loading: _activating,
            ),
          ),
        ],
      ),
    );
  }
}

/// Height of the persistent navigation bar (mirrors [kAppNavBarHeight]).
const double kBottomBarHeight = kAppNavBarHeight;
