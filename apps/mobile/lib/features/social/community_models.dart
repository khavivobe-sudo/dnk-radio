import '../../core/models/models.dart';

/// Feature-local models for the v3.5.0 community layer.
///
/// `lib/core/models/models.dart` mirrors the frozen API contract, so the new
/// `/api/v1/social/*` payloads are parsed here instead — defensively, with the
/// same tolerant helpers the Instagram layer uses. Nothing in this file may
/// throw on a missing/extra field: an old backend must still render.

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, val) => MapEntry('$key', val));
  return <String, dynamic>{};
}

String _s(dynamic value, [String fallback = '']) {
  if (value is String) return value;
  if (value == null) return fallback;
  return '$value';
}

String? _sn(dynamic value) {
  if (value == null) return null;
  if (value is String) return value.isEmpty ? null : value;
  return '$value';
}

int _i(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool _b(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value == 'true' || value == '1';
  return fallback;
}

DateTime? _dt(dynamic value) {
  if (value is String) return DateTime.tryParse(value)?.toLocal();
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      value.toInt(),
      isUtc: true,
    ).toLocal();
  }
  return null;
}

List<Map<String, dynamic>> _objects(dynamic raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) _map(item),
  ];
}

// ===========================================================================
// Reactions
// ===========================================================================

/// The six emoji reactions, in picker order.
enum ReactionKind {
  like('like', '👍', 'Thích', 0xFFB9C7E6),
  love('love', '❤️', 'Yêu', 0xFFFF5C8A),
  haha('haha', '😆', 'Haha', 0xFFF5A524),
  wow('wow', '😮', 'Wow', 0xFFF0CE8E),
  sad('sad', '😢', 'Buồn', 0xFF9FB8CF),
  angry('angry', '😠', 'Phẫn nộ', 0xFFFF5A5F);

  const ReactionKind(this.wire, this.glyph, this.label, this.colorValue);

  /// The value the API expects in `{type}`.
  final String wire;

  /// Emoji painted on the picker + the summary pill.
  final String glyph;

  /// Vietnamese label used by the picker tooltip and the a11y tree.
  final String label;

  /// Accent colour (ARGB int — kept const-friendly, converted on use).
  final int colorValue;

  /// Parses any wire value; unknown → `like` (never throws).
  static ReactionKind parse(dynamic raw) {
    final value = _s(raw).toLowerCase();
    for (final kind in ReactionKind.values) {
      if (kind.wire == value) return kind;
    }
    return ReactionKind.like;
  }

  static ReactionKind? tryParse(dynamic raw) {
    if (raw == null) return null;
    final value = _s(raw).toLowerCase();
    if (value.isEmpty) return null;
    for (final kind in ReactionKind.values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// One person in the stacked "who reacted" avatar row.
class ReactionAvatar {
  const ReactionAvatar({
    required this.id,
    required this.displayName,
    this.username = '',
    this.avatarUrl,
    this.vipTier = 0,
    this.type = ReactionKind.like,
  });

  final String id;
  final String displayName;
  final String username;
  final String? avatarUrl;
  final int vipTier;
  final ReactionKind type;

  static ReactionAvatar? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    return ReactionAvatar(
      id: id,
      displayName: _s(json['displayName'], id),
      username: _s(json['username']),
      avatarUrl: _sn(json['avatarUrl']),
      vipTier: _i(json['vipTier']),
      type: ReactionKind.parse(json['type']),
    );
  }
}

/// The full reaction state of one post.
class ReactionState {
  const ReactionState({
    this.counts = const {},
    this.mine,
    this.total = 0,
    this.avatars = const [],
    this.shareCount = 0,
    this.savedByMe = false,
  });

  /// Per-emoji tally. Missing keys are simply zero.
  final Map<ReactionKind, int> counts;

  /// My current reaction (`null` = I have not reacted).
  final ReactionKind? mine;

  final int total;
  final List<ReactionAvatar> avatars;

  /// Shares recorded for this post (batched endpoint only; 0 elsewhere).
  final int shareCount;

  /// Whether the viewer bookmarked this post (batched hydration only).
  final bool savedByMe;

  int get shareCountOrZero => shareCount;

  static const ReactionState empty = ReactionState();

  bool get hasAny => total > 0;

  int countOf(ReactionKind kind) => counts[kind] ?? 0;

  /// The emoji that best represents this post (most frequent, `like` on ties).
  ReactionKind? get dominant {
    ReactionKind? best;
    var bestCount = 0;
    for (final kind in ReactionKind.values) {
      final n = countOf(kind);
      if (n > bestCount) {
        best = kind;
        bestCount = n;
      }
    }
    return best;
  }

  ReactionState copyWith({
    Map<ReactionKind, int>? counts,
    ReactionKind? mine,
    bool clearMine = false,
    int? total,
    List<ReactionAvatar>? avatars,
  }) {
    return ReactionState(
      counts: counts ?? this.counts,
      mine: clearMine ? null : (mine ?? this.mine),
      total: total ?? this.total,
      avatars: avatars ?? this.avatars,
      shareCount: shareCount,
      savedByMe: savedByMe,
    );
  }

  /// Optimistic flip used by the bar before the server answers.
  ///
  /// Mirrors the server rule exactly: choosing another emoji *moves* the vote
  /// (never adds a second one), so the total only changes on a fresh reaction
  /// or on a full removal.
  ReactionState withReaction(ReactionKind next) {
    final nextCounts = Map<ReactionKind, int>.from(counts);
    final previous = mine;
    if (previous == next) return this;
    if (previous != null) {
      nextCounts[previous] = (countOf(previous) - 1).clamp(0, 1 << 30);
    }
    nextCounts[next] = (nextCounts[next] ?? 0) + 1;
    final nextTotal = previous == null ? total + 1 : total;
    return copyWith(counts: nextCounts, mine: next, total: nextTotal);
  }

  /// Optimistic removal.
  ReactionState withoutReaction() {
    final previous = mine;
    if (previous == null) return this;
    final nextCounts = Map<ReactionKind, int>.from(counts);
    nextCounts[previous] = (countOf(previous) - 1).clamp(0, 1 << 30);
    return copyWith(
      counts: nextCounts,
      clearMine: true,
      total: (total - 1).clamp(0, 1 << 30),
    );
  }

  static ReactionState fromJson(Map<String, dynamic> json) {
    final rawCounts = _map(json['counts']);
    final counts = <ReactionKind, int>{};
    for (final kind in ReactionKind.values) {
      final n = _i(rawCounts[kind.wire]);
      if (n > 0) counts[kind] = n;
    }
    final mine = ReactionKind.tryParse(json['mine']);
    final avatars = [
      for (final raw in _objects(json['avatars']))
        if (ReactionAvatar.tryParse(raw) != null)
          ReactionAvatar.tryParse(raw)!,
    ];
    final total = _i(
      json['total'],
      counts.values.fold<int>(0, (sum, n) => sum + n),
    );
    return ReactionState(
      counts: counts,
      mine: mine,
      total: total,
      avatars: avatars,
      shareCount: _i(json['shareCount']),
      savedByMe: _b(json['saved']),
    );
  }
}

// ===========================================================================
// Trending hashtags
// ===========================================================================

/// One hashtag chip: how many posts, and which way it is moving.
class TrendingHashtag {
  const TrendingHashtag({
    required this.tag,
    this.postCount = 0,
    this.delta = 0,
    this.direction = 'flat',
  });

  final String tag;
  final int postCount;
  final int delta;

  /// `up` | `down` | `flat` — precomputed server-side.
  final String direction;

  bool get isRising => direction == 'up' && delta != 0;
  bool get isFalling => direction == 'down' && delta != 0;

  /// `#nhạctrữtình` → `#NhạcTrữTình` for display.
  String get display {
    final raw = tag.trim();
    if (raw.isEmpty) return '#';
    // We cannot recover the original CamelCase (the backend lowercases the
    // tag), so short tags are shown in full caps and longer ones keep only an
    // initial capital — both read well in Vietnamese.
    final body = raw.length <= 12
        ? raw.toUpperCase()
        : '${raw.substring(0, 1).toUpperCase()}${raw.substring(1)}';
    return '#$body';
  }

  static TrendingHashtag? tryParse(dynamic raw) {
    final json = _map(raw);
    final tag = _s(json['tag']);
    if (tag.isEmpty) return null;
    final delta = _i(json['delta']);
    final direction = _s(json['direction']).isEmpty
        ? (delta > 0 ? 'up' : (delta < 0 ? 'down' : 'flat'))
        : _s(json['direction']);
    return TrendingHashtag(
      tag: tag,
      postCount: _i(json['postCount']),
      delta: delta,
      direction: direction,
    );
  }
}

// ===========================================================================
// Activity
// ===========================================================================

/// One row of "hoạt động" — who did what to me.
class ActivityItem {
  const ActivityItem({
    required this.id,
    required this.kind,
    this.actor,
    this.postId,
    this.commentId,
    this.roomId,
    this.action = '',
    this.excerpt = '',
    this.giftName,
    this.giftEmoji,
    this.createdAt,
    this.read = true,
  });

  final String id;

  /// `follow · reaction · comment · reply · gift · mention`.
  final String kind;

  final User? actor;
  final String? postId;
  final String? commentId;
  final String? roomId;

  /// Short Vietnamese line, e.g. "đã thả ❤️ lên bài viết của bạn".
  final String action;

  /// Snippet of the target content (post caption / comment body).
  final String excerpt;

  final String? giftName;
  final String? giftEmoji;
  final DateTime? createdAt;
  final bool read;

  bool get isSocial => kind == 'follow';
  bool get hasPost => (postId ?? '').isNotEmpty;
  bool get hasRoom => (roomId ?? '').isNotEmpty;

  /// Icon + tint per kind, resolved in one place so the list stays declarative.
  String get glyph {
    switch (kind) {
      case 'follow':
        return '✨';
      case 'reaction':
        return '💗';
      case 'comment':
        return '💬';
      case 'reply':
        return '↩️';
      case 'gift':
        return giftEmoji ?? '🎁';
      case 'mention':
        return '📣';
      default:
        return '•';
    }
  }

  static ActivityItem? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    return ActivityItem(
      id: id,
      kind: _s(json['kind'], 'follow'),
      actor: User.tryParse(json['actor']),
      postId: _sn(json['postId']),
      commentId: _sn(json['commentId']),
      roomId: _sn(json['roomId']),
      action: _s(json['action']),
      excerpt: _s(json['excerpt']),
      giftName: _sn(json['giftName']),
      giftEmoji: _sn(json['giftEmoji']),
      createdAt: _dt(json['createdAt']),
      read: _b(json['read'], true),
    );
  }
}

/// A page of activity, with the collector's cursor.
class ActivityFeedPage {
  const ActivityFeedPage({this.items = const [], this.nextCursor});

  final List<ActivityItem> items;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;

  factory ActivityFeedPage.fromJson(Map<String, dynamic> json) =>
      ActivityFeedPage(
        items: [
          for (final raw in _objects(json['items']))
            if (ActivityItem.tryParse(raw) != null) ActivityItem.tryParse(raw)!,
        ],
        nextCursor: _sn(json['nextCursor']),
      );
}

// ===========================================================================
// Discover
// ===========================================================================

class DiscoverStats {
  const DiscoverStats({this.liveNow = 0, this.onlineNow = 0, this.postsToday = 0});

  final int liveNow;
  final int onlineNow;
  final int postsToday;

  factory DiscoverStats.fromJson(dynamic raw) {
    final json = _map(raw);
    return DiscoverStats(
      liveNow: _i(json['liveNow']),
      onlineNow: _i(json['onlineNow']),
      postsToday: _i(json['postsToday']),
    );
  }
}

/// One entry of the "most loved" leaderboard.
class LovedUser {
  const LovedUser({
    required this.user,
    this.rank = 0,
    this.score = 0,
    this.reactions = 0,
    this.comments = 0,
    this.giftsReceived = 0,
    this.posts = 0,
  });

  final User user;
  final int rank;
  final int score;
  final int reactions;
  final int comments;
  final int giftsReceived;
  final int posts;

  static LovedUser? tryParse(dynamic raw) {
    final json = _map(raw);
    final user = User.tryParse(json['user']);
    if (user == null) return null;
    return LovedUser(
      user: user,
      rank: _i(json['rank']),
      score: _i(json['score']),
      reactions: _i(json['reactions']),
      comments: _i(json['comments']),
      giftsReceived: _i(json['giftsReceived']),
      posts: _i(json['posts']),
    );
  }
}

/// The whole Discover payload, parsed once.
class DiscoverPayload {
  const DiscoverPayload({
    this.trendingHashtags = const [],
    this.suggestedUsers = const [],
    this.activeRooms = const [],
    this.topPosts = const [],
    this.stats = const DiscoverStats(),
    this.unreadNotifications = 0,
  });

  final List<TrendingHashtag> trendingHashtags;
  final List<User> suggestedUsers;
  final List<Room> activeRooms;
  final List<Post> topPosts;
  final DiscoverStats stats;
  final int unreadNotifications;

  static const DiscoverPayload empty = DiscoverPayload();

  factory DiscoverPayload.fromJson(Map<String, dynamic> json) {
    return DiscoverPayload(
      trendingHashtags: [
        for (final raw in _objects(json['trendingHashtags']))
          if (TrendingHashtag.tryParse(raw) != null)
            TrendingHashtag.tryParse(raw)!,
      ],
      suggestedUsers: [
        for (final raw in _objects(json['suggestedUsers']))
          if (User.tryParse(raw) != null) User.tryParse(raw)!,
      ],
      activeRooms: [
        for (final raw in _objects(json['activeRooms'])) Room.fromJson(raw),
      ],
      topPosts: [
        for (final raw in _objects(json['topPosts'])) Post.fromJson(raw),
      ],
      stats: DiscoverStats.fromJson(json['stats']),
      unreadNotifications: _i(json['unreadNotifications']),
    );
  }
}

// ===========================================================================
// Small helpers
// ===========================================================================
