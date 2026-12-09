import 'package:flutter/material.dart';

import 'pillars/pillar_community.dart' deferred as pillar_community;
import 'pillars/pillar_dm.dart' deferred as pillar_dm;
import 'pillars/pillar_family.dart' deferred as pillar_family;
import 'pillars/pillar_live.dart' deferred as pillar_live;
import 'pillars/pillar_shell.dart' deferred as pillar_shell;
import 'pillars/pillar_wallet_vip.dart' deferred as pillar_wallet_vip;
import 'routes.dart';

/// Single-owner hub for every Dart `deferred as` pillar import in DNK Radio.
///
/// CRITICAL DART2JS INVARIANT:
/// In Dart compiled to JS (`flutter build web`), EACH `import '...' deferred as`
/// statement in each file generates an independent deferred-prefix load flag
/// (`checkLibraryIsLoaded`). If File A calls `prefixA.loadLibrary()` and marks
/// `'shell'` loaded in a shared registry, File B's separate `prefixB` is STILL
/// unloaded and throws a synchronous `DeferredLoadException` inside `build()`!
///
/// Keeping ALL 6 `deferred as` imports exclusively in this single file guarantees
/// every caller (`app.dart`, `app_router.dart`, `main_shell.dart`) shares the
/// exact same Dart deferred prefix while preserving full coarse-grained `.part.js`
/// code splitting so Splash/Login (`main.dart.js`) stays lean.
abstract final class DeferredPillars {
  // ---- Pillar 0: Post-login MainShell + Realtime Notification Banner Host
  static const String shellId = 'shell';
  static Future<void> loadShell() => pillar_shell.loadLibrary();
  static Widget buildMainShell() => pillar_shell.MainShell();
  static Widget buildRealtimeNotificationBannerHost({required Widget child}) =>
      pillar_shell.RealtimeNotificationBannerHost(child: child);

  // ---- Pillar 1: Live Room + Gift VFX + Cover Editor + Create Room
  static const String liveId = 'live';
  static Future<void> loadLive() => pillar_live.loadLibrary();
  static Widget buildLiveRoomPage(LiveRoomArgs args) =>
      pillar_live.LiveRoomPage(args: args);
  static Widget buildCreateRoomPage() => pillar_live.CreateRoomPage();

  // ---- Pillar 2: Social Feed, Community, Search & Notifications
  static const String communityId = 'community';
  static Future<void> loadCommunity() => pillar_community.loadLibrary();
  static Widget buildFeedPage({required ValueNotifier<int> scrollToTopSignal}) =>
      pillar_community.FeedPage(scrollToTopSignal: scrollToTopSignal);
  static Widget buildCommunityTabPage() => pillar_community.CommunityTabPage();
  static Widget buildConnectionsPage({
    required String userId,
    required bool followers,
  }) =>
      pillar_community.ConnectionsPage(userId: userId, followers: followers);
  static Widget buildPostDetailPage(String postId) =>
      pillar_community.PostDetailPage(postId: postId);
  static Widget buildCreatePostPage() => pillar_community.CreatePostPage();
  static Widget buildSearchPage({String? initialQuery}) =>
      pillar_community.SearchPage(initialQuery: initialQuery);
  static Widget buildNotificationsPage() =>
      pillar_community.NotificationsPage();

  // ---- Pillar 3: Gia tộc + Family Hub + 30 Vector Emblems
  static const String familyId = 'family';
  static Future<void> loadFamily() => pillar_family.loadLibrary();
  static Widget buildTeamsPage() => pillar_family.TeamsPage();

  // ---- Pillar 4: End-to-End Encrypted DM Inbox
  static const String dmId = 'dm';
  static Future<void> loadDm() => pillar_dm.loadLibrary();
  static Future<void> openDmInbox(BuildContext context) =>
      pillar_dm.openDmInbox(context);

  // ---- Pillar 5: Wallet, VIP, Profile, Ranking, Drawer & Settings
  static const String walletVipId = 'wallet_vip';
  static Future<void> loadWalletVip() => pillar_wallet_vip.loadLibrary();
  static Widget buildDnkDrawer() => pillar_wallet_vip.DnkDrawer();
  static Widget buildRankingPage() => pillar_wallet_vip.RankingPage();
  static Widget buildProfilePage() => pillar_wallet_vip.ProfilePage();
  static Widget buildUserProfilePage(String userId) =>
      pillar_wallet_vip.UserProfilePage(userId: userId);
  static Widget buildEditProfilePage() => pillar_wallet_vip.EditProfilePage();
  static Widget buildVipPage() => pillar_wallet_vip.VipPage();
  static Widget buildRealtimeDiagnosticsPage() =>
      pillar_wallet_vip.RealtimeDiagnosticsPage();
  static Widget buildWalletPage() => pillar_wallet_vip.WalletPage();
  static Widget buildTopupPage({String? packageId}) =>
      pillar_wallet_vip.TopupPage(packageId: packageId);
  static Widget buildSettingsPage() => pillar_wallet_vip.SettingsPage();
  static Widget buildBlockedUsersPage() =>
      pillar_wallet_vip.BlockedUsersPage();
  static Widget buildReportPage(ReportArgs args) =>
      pillar_wallet_vip.ReportPage(args: args);
  static Widget buildFeedbackPage() => pillar_wallet_vip.FeedbackPage();
  static Widget buildDisclaimerPage() => pillar_wallet_vip.DisclaimerPage();
}
