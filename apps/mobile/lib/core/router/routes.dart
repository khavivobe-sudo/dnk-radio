/// Route names for the whole app. Every navigation goes through these strings so
/// deep-links and the mini-player shell stay consistent.
abstract final class Routes {
  // boot
  static const String splash = '/';

  // auth
  static const String login = '/login';

  // main shell (bottom navigation)
  static const String shell = '/shell';

  /// Live room — argument: `LiveRoomArgs(roomId: ...)`.
  static const String liveRoom = '/live/room';

  /// Create a live room (DJ flow).
  static const String createRoom = '/live/create';

  /// Another user's profile — argument: `String userId`.
  static const String userProfile = '/user';

  /// Followers of a user — argument: `String userId`.
  static const String userFollowers = '/user/followers';

  /// Accounts a user is following — argument: `String userId`.
  static const String userFollowing = '/user/following';

  /// Post detail — argument: `String postId`.
  static const String postDetail = '/post';

  // profile / wallet
  static const String editProfile = '/profile/edit';
  static const String wallet = '/wallet';

  /// VIP membership, tiers and leaderboard.
  static const String vip = '/vip';
  static const String topup = '/wallet/topup';
  static const String transactions = '/wallet/transactions';

  // social
  static const String feed = '/feed';
  static const String createPost = '/feed/create';
  static const String search = '/search';
  static const String notifications = '/notifications';

  /// “Hoạt động” — who followed / reacted / commented / gifted me.
  ///
  /// Pushed directly with `MaterialPageRoute` from the community surfaces; the
  /// constant exists so deep links and analytics can name the destination.
  static const String activity = '/social/activity';

  /// The community discover hub (also the Community shell tab).
  static const String discover = '/social/discover';

  // settings & safety
  static const String settings = '/settings';
  static const String blockedUsers = '/settings/blocked';

  /// Realtime latency / socket diagnostics (QA + power users).
  static const String realtimeDiagnostics = '/settings/realtime';
  static const String report = '/report';
  static const String feedback = '/feedback';
  static const String disclaimer = '/legal/disclaimer';

  // v6.0 social & retention routes
  static const String moments24h = '/social/moments-24h';
  static const String teams = '/social/teams';
  static const String cashoutKyc = '/wallet/stars-cashout';

  /// Developer/QA preview of the 100-diamond gift effect (no room required).
  /// Open it directly in a browser: `http://<host>/#/dev/gift`
  static const String giftPreview = '/dev/gift';

  /// Developer/QA: play a painted gift scene and print real frame timings.
  /// Argument: `String code` (e.g. `canhdong`). Open `http://<host>/#/dev/painted`.
  ///
  /// This exists because a painted scene can only be judged — and its frame
  /// cost only measured — while the engine is actually driving it. The offline
  /// PNG harness proves the *picture*; this proves the *playback*.
  static const String paintedPreview = '/dev/painted';

  // shell tabs (index based, used by the bottom bar)
  //
  // v3.5.0 — five gates around the centre orb:
  //  0 Home · 1 Feed · 2 Community · (orb) · 3 Ranking · 4 Profile
  // `tabGoLive` is NOT a page: the orb opens `createRoom` as a pushed route.
  static const int tabHome = 0;
  static const int tabFeed = 1;
  static const int tabCommunity = 2;
  static const int tabGoLive = 5;
  static const int tabRanking = 3;
  static const int tabProfile = 4;
}

/// Arguments for the live room route.
class LiveRoomArgs {
  const LiveRoomArgs({required this.roomId, this.isHost = false});

  final String roomId;

  /// True when the caller just created the room and is its DJ.
  final bool isHost;
}

/// Arguments for the report sheet.
class ReportArgs {
  const ReportArgs({
    required this.targetType,
    required this.targetId,
    this.targetLabel = '',
  });

  /// `user` | `room` | `post` | `comment`
  final String targetType;
  final String targetId;
  final String targetLabel;
}
