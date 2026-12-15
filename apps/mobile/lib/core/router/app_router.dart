import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../features/auth/login_page.dart';
import '../../features/splash/splash_page.dart';
import '../app_services.dart';
import '../config/remote_config.dart';
import '../state/auth_state.dart';
import '../theme/app_colors.dart';
import '../theme/arch_page_transitions.dart';
import '../widgets/deferred_loader.dart';
import 'deferred_pillars.dart';
import 'routes.dart';

/// Central route table with true coarse-grained Dart `deferred as` code splitting.
///
/// Only [SplashPage] and [LoginPage] ship in the initial Web bundle (`main.dart.js`).
/// All 6 heavy application pillars (`shell`, `live`, `community`, `family`, `dm`,
/// `wallet_vip`) compile into separate cacheable `.part.js` chunks fetched lazily.
abstract final class AppRouter {
  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    // A deep-link may carry a query string (`/#/path?key=value`).
    // The route table is keyed by path only, so strip the query first.
    var name = settings.name ?? Routes.splash;
    final qIndex = name.indexOf('?');
    if (qIndex >= 0) {
      name = name.substring(0, qIndex);
    }
    final args = settings.arguments;

    // Deep-links such as `/rooms/<id>` or `/live/<id>` open the live room directly.
    if (name.startsWith('/rooms/') || name.startsWith('/live/')) {
      final rest =
          name.startsWith('/rooms/') ? name.substring(7) : name.substring(6);
      if (rest.isNotEmpty &&
          rest != 'room' &&
          rest != 'create' &&
          !rest.contains('/')) {
        return liveRoomRoute(LiveRoomArgs(roomId: rest));
      }
    }

    Widget page;
    switch (name) {
      case Routes.splash:
        page = const SplashPage();
        break;
      case Routes.login:
        page = const LoginPage();
        break;
      case Routes.shell:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.shellId,
          label: 'Đang mở DNK Radio…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadShell,
          builder: (_) => DeferredPillars.buildMainShell(),
        );
        break;

      // ---- Pillar 1: Live Room + Gift VFX + Cover Editor
      case Routes.liveRoom:
        final liveArgs =
            args is LiveRoomArgs ? args : const LiveRoomArgs(roomId: '');
        if (liveArgs.roomId.trim().isEmpty) {
          page = const _EmptyRoomRedirect();
          break;
        }
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.liveId,
          label: 'Đang mở phòng Live…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadLive,
          builder: (_) => DeferredPillars.buildLiveRoomPage(liveArgs),
        );
        break;
      case Routes.createRoom:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.liveId,
          label: 'Đang mở phòng phát sóng…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadLive,
          builder: (_) => DeferredPillars.buildCreateRoomPage(),
        );
        break;

      // ---- Pillar 2: Social Feed, Community, Search & Notifications
      case Routes.userFollowers:
        final userId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.communityId,
          label: 'Đang tải danh sách…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadCommunity,
          builder: (_) => DeferredPillars.buildConnectionsPage(
            userId: userId,
            followers: true,
          ),
        );
        break;
      case Routes.userFollowing:
        final userId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.communityId,
          label: 'Đang tải danh sách…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadCommunity,
          builder: (_) => DeferredPillars.buildConnectionsPage(
            userId: userId,
            followers: false,
          ),
        );
        break;
      case Routes.postDetail:
        final postId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.communityId,
          label: 'Đang mở bài viết…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadCommunity,
          builder: (_) => DeferredPillars.buildPostDetailPage(postId),
        );
        break;
      case Routes.createPost:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.communityId,
          label: 'Đang mở trình đăng bài…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadCommunity,
          builder: (_) => DeferredPillars.buildCreatePostPage(),
        );
        break;
      case Routes.search:
        final initialQuery = args is String ? args : null;
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.communityId,
          label: 'Đang mở tìm kiếm…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadCommunity,
          builder: (_) =>
              DeferredPillars.buildSearchPage(initialQuery: initialQuery),
        );
        break;
      case Routes.notifications:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.communityId,
          label: 'Đang mở thông báo…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadCommunity,
          builder: (_) => DeferredPillars.buildNotificationsPage(),
        );
        break;

      // ---- Pillar 3: Gia tộc + Family Hub + 30 Vector Emblems
      case Routes.teams:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.familyId,
          label: 'Đang mở Gia tộc…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadFamily,
          builder: (_) => DeferredPillars.buildTeamsPage(),
        );
        break;

      // ---- Pillar 5: Wallet, VIP, Profile, Ranking & Settings
      case Routes.userProfile:
        final userId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở hồ sơ…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildUserProfilePage(userId),
        );
        break;
      case Routes.editProfile:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở chỉnh sửa hồ sơ…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildEditProfilePage(),
        );
        break;
      case Routes.vip:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở Đặc quyền VIP…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildVipPage(),
        );
        break;
      case Routes.realtimeDiagnostics:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở chẩn đoán…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildRealtimeDiagnosticsPage(),
        );
        break;
      case Routes.wallet:
      case Routes.transactions:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở Ví xu…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildWalletPage(),
        );
        break;
      case Routes.topup:
        final packageId = args is String ? args : null;
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở Nạp xu…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildTopupPage(packageId: packageId),
        );
        break;
      case Routes.settings:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở Cài đặt…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildSettingsPage(),
        );
        break;
      case Routes.blockedUsers:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang tải danh sách chặn…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildBlockedUsersPage(),
        );
        break;
      case Routes.report:
        final reportArgs = args is ReportArgs
            ? args
            : const ReportArgs(targetType: 'user', targetId: '');
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở báo cáo…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildReportPage(reportArgs),
        );
        break;
      case Routes.feedback:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở góp ý…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildFeedbackPage(),
        );
        break;
      case Routes.disclaimer:
        page = DeferredModuleLoader(
          moduleId: DeferredPillars.walletVipId,
          label: 'Đang mở điều khoản…',
          eager: DeferredPillars.isEager,
          loadLibrary: DeferredPillars.loadWalletVip,
          builder: (_) => DeferredPillars.buildDisclaimerPage(),
        );
        break;

      default:
        page = const SplashPage();
        break;
    }

    final requiresAuth = name != Routes.splash &&
        name != Routes.login &&
        name != Routes.disclaimer;
    return _build(requiresAuth ? _AuthGate(child: page) : page, settings);
  }

  /// Named routes enter through the same gilded arch curtain as everything
  /// else, so the whole app shares one transition language.
  static PageRoute<T> _build<T>(Widget page, RouteSettings settings) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: const Duration(milliseconds: 440),
      reverseTransitionDuration: const Duration(milliseconds: 360),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          buildArchCurtainTransition(
            context,
            animation,
            secondaryAnimation,
            child,
          ),
    );
  }

  /// A silky fluid zoom-fade route for the immersive live room (0 ms audio start).
  static Route<dynamic> liveRoomRoute(LiveRoomArgs args) => PageRouteBuilder(
    settings: const RouteSettings(name: Routes.liveRoom),
    transitionDuration: const Duration(milliseconds: 400),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, _, _) => _AuthGate(
      child: args.roomId.trim().isEmpty
          ? const _EmptyRoomRedirect()
          : DeferredModuleLoader(
              moduleId: DeferredPillars.liveId,
              label: 'Đang mở phòng Live…',
              eager: DeferredPillars.isEager,
              loadLibrary: DeferredPillars.loadLive,
              builder: (_) => DeferredPillars.buildLiveRoomPage(args),
            ),
    ),
    transitionsBuilder: (context, animation, _, child) {
      final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (reduced) return ColoredBox(color: DnkColors.ink, child: child);
      final eased = CurvedAnimation(
        parent: animation,
        curve: ArchCurtainPageTransitionsBuilder.harmonyCurve,
        reverseCurve: ArchCurtainPageTransitionsBuilder.harmonyReverseCurve,
      );
      return AnimatedBuilder(
        animation: eased,
        child: ColoredBox(color: DnkColors.ink, child: child),
        builder: (_, c) {
          final p = eased.value;
          return Opacity(
            opacity: p.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1.0 - p) * 24),
              child: Transform.scale(scale: 0.955 + 0.045 * p, child: c),
            ),
          );
        },
      );
    },
  );
}

/// Ensures direct deep-links or reloads (such as `/#/shell` or `/#/live/<id>`)
/// hydrate auth + remote config first and bounce unauthenticated visitors to
/// [Routes.login] before any protected tab fires authenticated API calls.
class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.child});

  final Widget child;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _bootTriggered = false;
  bool _redirecting = false;

  void _ensureBoot(AuthState auth) {
    if (_bootTriggered || auth.initialized) return;
    _bootTriggered = true;
    unawaited(auth.bootstrap());
    final api = context.api;
    final flags = context.flags;
    unawaited(
      api.appConfig().then((cfg) => applyRemoteConfig(cfg, flags)).catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    if (!auth.initialized) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureBoot(auth);
      });
      return const _AuthGatePlaceholder();
    }
    if (!auth.isLoggedIn) {
      if (!_redirecting) {
        _redirecting = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          AppNav.root(Routes.login);
        });
      }
      return const _AuthGatePlaceholder();
    }
    _redirecting = false;
    return widget.child;
  }
}

class _AuthGatePlaceholder extends StatelessWidget {
  const _AuthGatePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: DnkColors.ink,
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: DnkColors.gold,
          ),
        ),
      ),
    );
  }
}

class _EmptyRoomRedirect extends StatefulWidget {
  const _EmptyRoomRedirect();

  @override
  State<_EmptyRoomRedirect> createState() => _EmptyRoomRedirectState();
}

class _EmptyRoomRedirectState extends State<_EmptyRoomRedirect> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppNav.root(Routes.shell);
    });
  }

  @override
  Widget build(BuildContext context) => const _AuthGatePlaceholder();
}
