import 'package:flutter/material.dart';

import '../../features/auth/login_page.dart';
import '../../features/home/create_room_page.dart';
import '../../features/gift/gift_preview_page.dart';
import '../../features/gift/painted/painted_preview_page.dart';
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
    // A QA deep-link carries a query string (`/#/dev/painted?code=phaohoa`).
    // The route table is keyed by path only, so strip the query and hand it to
    // the page as its argument.
    var name = settings.name ?? Routes.splash;
    Map<String, String> deepLinkQuery = const <String, String>{};
    final qIndex = name.indexOf('?');
    if (qIndex >= 0) {
      deepLinkQuery = Uri.splitQueryString(name.substring(qIndex + 1));
      name = name.substring(0, qIndex);
    }
    final args = settings.arguments;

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

      // ---- developer / QA: watch the gift effect without a live room
      case Routes.giftPreview:
        page = const GiftPreviewPage();
        break;
      case Routes.paintedPreview:
        page = PaintedPreviewPage(
          code: args is String ? args : deepLinkQuery['code'],
        );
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
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          buildArchCurtainTransition(context, animation, secondaryAnimation, child),
    );
  }

  /// A dark scrim route for the immersive live room (no slide, instant audio).
  static Route<dynamic> liveRoomRoute(LiveRoomArgs args) => PageRouteBuilder(
    settings: const RouteSettings(name: Routes.liveRoom),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => LiveRoomPage(args: args),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation,
      child: ColoredBox(color: DnkColors.ink, child: child),
    ),
  );
}
