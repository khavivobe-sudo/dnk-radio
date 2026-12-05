import 'package:flutter/material.dart';

import '../../features/auth/login_page.dart';
import '../../features/home/create_room_page.dart';
import '../../features/legal/disclaimer_page.dart';
import '../../features/live/live_room_page.dart';
import '../../features/notifications/notifications_page.dart';
import '../../features/profile/edit_profile_page.dart';
import '../../features/profile/user_profile_page.dart';
import '../../features/search/search_page.dart';
import '../../features/settings/blocked_users_page.dart';
import '../../features/settings/feedback_page.dart';
import '../../features/settings/report_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/settings/realtime_diagnostics_page.dart';
import '../../features/vip/vip_page.dart';
import '../../features/social/create_post_page.dart';
import '../../features/social/connections_page.dart';
import '../../features/social/post_detail_page.dart';
import '../../features/social/teams_page.dart';
import '../../features/splash/splash_page.dart';
import '../../features/wallet/topup_page.dart';
import '../../features/wallet/wallet_page.dart';
import '../theme/app_colors.dart';
import '../theme/arch_page_transitions.dart';
import 'routes.dart';
import '../../features/shell/main_shell.dart';

/// Central route table. Keeps transitions consistent and gives non-widget code a
/// single place to reason about navigation.
abstract final class AppRouter {
  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    // A QA deep-link carries a query string (`/#/path?key=value`).
    // The route table is keyed by path only, so strip the query and hand it to
    // the page as its argument.
    var name = settings.name ?? Routes.splash;
    final qIndex = name.indexOf('?');
    if (qIndex >= 0) {
      name = name.substring(0, qIndex);
    }
    final args = settings.arguments;

    // Deep-links such as `/rooms/<id>` or `/live/<id>` open the live room directly.
    if (name.startsWith('/rooms/') || name.startsWith('/live/')) {
      final rest = name.startsWith('/rooms/') ? name.substring(7) : name.substring(6);
      if (rest.isNotEmpty && rest != 'room' && rest != 'create' && !rest.contains('/')) {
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
        page = const MainShell();
        break;


      // ---- live
      case Routes.liveRoom:
        page = LiveRoomPage(
          args: args is LiveRoomArgs ? args : const LiveRoomArgs(roomId: ''),
        );
        break;
      case Routes.createRoom:
        page = const CreateRoomPage();
        break;

      // ---- social / people
      case Routes.userProfile:
        page = UserProfilePage(userId: args is String ? args : '');
        break;
      case Routes.userFollowers:
        page = ConnectionsPage(
          userId: args is String ? args : '',
          followers: true,
        );
        break;
      case Routes.userFollowing:
        page = ConnectionsPage(
          userId: args is String ? args : '',
          followers: false,
        );
        break;
      case Routes.postDetail:
        page = PostDetailPage(postId: args is String ? args : '');
        break;
      case Routes.createPost:
        page = const CreatePostPage();
        break;
      case Routes.teams:
        page = const TeamsPage();
        break;
      case Routes.search:
        page = SearchPage(initialQuery: args is String ? args : null);
        break;
      case Routes.notifications:
        page = const NotificationsPage();
        break;

      // ---- profile / wallet
      case Routes.editProfile:
        page = const EditProfilePage();
        break;
      case Routes.vip:
        page = const VipPage();
        break;
      case Routes.realtimeDiagnostics:
        page = const RealtimeDiagnosticsPage();
        break;
      case Routes.wallet:
      case Routes.transactions:
        page = const WalletPage();
        break;
      case Routes.topup:
        page = TopupPage(packageId: args is String ? args : null);
        break;

      // ---- settings / legal
      case Routes.settings:
        page = const SettingsPage();
        break;
      case Routes.blockedUsers:
        page = const BlockedUsersPage();
        break;
      case Routes.report:
        page = ReportPage(
          args: args is ReportArgs
              ? args
              : const ReportArgs(targetType: 'user', targetId: ''),
        );
        break;
      case Routes.feedback:
        page = const FeedbackPage();
        break;
      case Routes.disclaimer:
        page = const DisclaimerPage();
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
          buildArchCurtainTransition(context, animation, secondaryAnimation, child),
    );
  }

  /// A silky fluid zoom-fade route for the immersive live room (0 ms audio start).
  static Route<dynamic> liveRoomRoute(LiveRoomArgs args) => PageRouteBuilder(
    settings: const RouteSettings(name: Routes.liveRoom),
    transitionDuration: const Duration(milliseconds: 400),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, _, _) => LiveRoomPage(args: args),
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
