import 'package:flutter/material.dart';

import '../../features/auth/login_page.dart';
import '../../features/splash/splash_page.dart';
import '../theme/app_colors.dart';
import '../theme/arch_page_transitions.dart';
import '../widgets/deferred_loader.dart';
import 'pillars/pillar_community.dart' deferred as deferred_community;
import 'pillars/pillar_family.dart' deferred as deferred_family;
import 'pillars/pillar_live.dart' deferred as deferred_live;
import 'pillars/pillar_shell.dart' deferred as deferred_shell;
import 'pillars/pillar_wallet_vip.dart' deferred as deferred_wallet_vip;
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
          moduleId: 'shell',
          label: 'Đang mở DNK Radio…',
          loadLibrary: deferred_shell.loadLibrary,
          builder: (_) => deferred_shell.MainShell(),
        );
        break;

      // ---- Pillar 1: Live Room + Gift VFX + Cover Editor
      case Routes.liveRoom:
        final liveArgs =
            args is LiveRoomArgs ? args : const LiveRoomArgs(roomId: '');
        page = DeferredModuleLoader(
          moduleId: 'live',
          label: 'Đang mở phòng Live…',
          loadLibrary: deferred_live.loadLibrary,
          builder: (_) => deferred_live.LiveRoomPage(args: liveArgs),
        );
        break;
      case Routes.createRoom:
        page = DeferredModuleLoader(
          moduleId: 'live',
          label: 'Đang mở phòng phát sóng…',
          loadLibrary: deferred_live.loadLibrary,
          builder: (_) => deferred_live.CreateRoomPage(),
        );
        break;

      // ---- Pillar 2: Social Feed, Community, Search & Notifications
      case Routes.userFollowers:
        final userId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: 'community',
          label: 'Đang tải danh sách…',
          loadLibrary: deferred_community.loadLibrary,
          builder: (_) => deferred_community.ConnectionsPage(
            userId: userId,
            followers: true,
          ),
        );
        break;
      case Routes.userFollowing:
        final userId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: 'community',
          label: 'Đang tải danh sách…',
          loadLibrary: deferred_community.loadLibrary,
          builder: (_) => deferred_community.ConnectionsPage(
            userId: userId,
            followers: false,
          ),
        );
        break;
      case Routes.postDetail:
        final postId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: 'community',
          label: 'Đang mở bài viết…',
          loadLibrary: deferred_community.loadLibrary,
          builder: (_) => deferred_community.PostDetailPage(postId: postId),
        );
        break;
      case Routes.createPost:
        page = DeferredModuleLoader(
          moduleId: 'community',
          label: 'Đang mở trình đăng bài…',
          loadLibrary: deferred_community.loadLibrary,
          builder: (_) => deferred_community.CreatePostPage(),
        );
        break;
      case Routes.search:
        final initialQuery = args is String ? args : null;
        page = DeferredModuleLoader(
          moduleId: 'community',
          label: 'Đang mở tìm kiếm…',
          loadLibrary: deferred_community.loadLibrary,
          builder: (_) =>
              deferred_community.SearchPage(initialQuery: initialQuery),
        );
        break;
      case Routes.notifications:
        page = DeferredModuleLoader(
          moduleId: 'community',
          label: 'Đang mở thông báo…',
          loadLibrary: deferred_community.loadLibrary,
          builder: (_) => deferred_community.NotificationsPage(),
        );
        break;

      // ---- Pillar 3: Gia tộc + Family Hub + 30 Vector Emblems
      case Routes.teams:
        page = DeferredModuleLoader(
          moduleId: 'family',
          label: 'Đang mở Gia tộc…',
          loadLibrary: deferred_family.loadLibrary,
          builder: (_) => deferred_family.TeamsPage(),
        );
        break;

      // ---- Pillar 5: Wallet, VIP, Profile, Ranking & Settings
      case Routes.userProfile:
        final userId = args is String ? args : '';
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở hồ sơ…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.UserProfilePage(userId: userId),
        );
        break;
      case Routes.editProfile:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở chỉnh sửa hồ sơ…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.EditProfilePage(),
        );
        break;
      case Routes.vip:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở Đặc quyền VIP…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.VipPage(),
        );
        break;
      case Routes.realtimeDiagnostics:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở chẩn đoán…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.RealtimeDiagnosticsPage(),
        );
        break;
      case Routes.wallet:
      case Routes.transactions:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở Ví xu…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.WalletPage(),
        );
        break;
      case Routes.topup:
        final packageId = args is String ? args : null;
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở Nạp xu…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.TopupPage(packageId: packageId),
        );
        break;
      case Routes.settings:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở Cài đặt…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.SettingsPage(),
        );
        break;
      case Routes.blockedUsers:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang tải danh sách chặn…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.BlockedUsersPage(),
        );
        break;
      case Routes.report:
        final reportArgs = args is ReportArgs
            ? args
            : const ReportArgs(targetType: 'user', targetId: '');
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở báo cáo…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.ReportPage(args: reportArgs),
        );
        break;
      case Routes.feedback:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở góp ý…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.FeedbackPage(),
        );
        break;
      case Routes.disclaimer:
        page = DeferredModuleLoader(
          moduleId: 'wallet_vip',
          label: 'Đang mở điều khoản…',
          loadLibrary: deferred_wallet_vip.loadLibrary,
          builder: (_) => deferred_wallet_vip.DisclaimerPage(),
        );
        break;

      default:
        page = const SplashPage();
        break;
    }

    return _build(page, settings);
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
    pageBuilder: (_, _, _) => DeferredModuleLoader(
      moduleId: 'live',
      label: 'Đang mở phòng Live…',
      loadLibrary: deferred_live.loadLibrary,
      builder: (_) => deferred_live.LiveRoomPage(args: args),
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
