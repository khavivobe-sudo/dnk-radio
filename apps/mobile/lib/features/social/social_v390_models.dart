import 'dart:ui';

import '../../core/models/models.dart';

/// Feature-local models for the v3.9.0 "Cộng đồng" upgrade.
///
/// Like `community_models.dart`, nothing here may throw on a missing or extra
/// field: an app shipped before the backend upgrade must keep rendering. Every
/// parser returns `null` (or a safe default) instead of raising.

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
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true)
        .toLocal();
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
// POLLS
// ===========================================================================

/// One selectable answer of a poll.
class PollOption {
  const PollOption({
    required this.id,
    required this.text,
    this.votes = 0,
    this.percent = 0,
    this.position = 0,
  });

  final String id;
  final String text;
  final int votes;

  /// 0–100 as sent by the server (already rounded).
  final int percent;

  final int position;

  /// `0.0 – 1.0` for the animated bar.
  double get fraction => (percent.clamp(0, 100)) / 100;

  static PollOption? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    return PollOption(
      id: id,
      text: _s(json['text']),
      votes: _i(json['votes']),
      percent: _i(json['percent']).clamp(0, 100),
      position: _i(json['position']),
    );
  }
}

/// A poll attached to a post (`post.poll`).
class PostPoll {
  const PostPoll({
    required this.postId,
    required this.question,
    this.options = const [],
    this.totalVotes = 0,
    this.myOptionId,
    this.endsAt,
    this.closed = false,
  });

  final String postId;
  final String question;
  final List<PollOption> options;
  final int totalVotes;

  /// The option this viewer picked (`null` = has not voted).
  final String? myOptionId;

  final DateTime? endsAt;
  final bool closed;

  bool get hasVoted => myOptionId != null;
  bool get canVote => !closed;

  /// Whether results should be shown as bars. Results are visible after voting
  /// (so the reader is not influenced) and once the poll closes (so everyone
  /// sees the outcome).
  bool get showsResults => hasVoted || closed;

  /// Time left in human Vietnamese, or `null` once closed / no deadline.
  String? get timeLeftLabel {
    final deadline = endsAt;
    if (deadline == null || closed) return null;
    final left = deadline.difference(DateTime.now());
    if (left.isNegative) return null;
    if (left.inDays >= 1) return 'còn ${left.inDays} ngày';
    if (left.inHours >= 1) return 'còn ${left.inHours} giờ';
    if (left.inMinutes >= 1) return 'còn ${left.inMinutes} phút';
    return 'sắp kết thúc';
  }

  /// Optimistic local update after the viewer taps an option.
  ///
  /// Mirrors the server exactly: a first vote increments the total, changing an
  /// answer moves it, and the percentages are recomputed from the new tally so
  /// the bars settle on the true value when the response arrives.
  PostPoll withVote(String optionId) {
    if (closed) return this;
    final previous = myOptionId;
    if (previous == optionId) return this;
    final nextOptions = <PollOption>[];
    var total = totalVotes;
    for (final option in options) {
      var votes = option.votes;
      if (option.id == previous) votes = (votes - 1).clamp(0, 1 << 30);
      if (option.id == optionId) votes += 1;
      nextOptions.add(
        PollOption(
          id: option.id,
          text: option.text,
          votes: votes,
          percent: option.percent,
          position: option.position,
        ),
      );
    }
    if (previous == null) total += 1;
    final withPercent = <PollOption>[
      for (final option in nextOptions)
        PollOption(
          id: option.id,
          text: option.text,
          votes: option.votes,
          percent: total <= 0 ? 0 : ((option.votes / total) * 100).round(),
          position: option.position,
        ),
    ];
    return PostPoll(
      postId: postId,
      question: question,
      options: withPercent,
      totalVotes: total,
      myOptionId: optionId,
      endsAt: endsAt,
      closed: closed,
    );
  }

  static PostPoll? tryParse(dynamic raw, {String? fallbackPostId}) {
    if (raw == null) return null;
    final json = _map(raw);
    final postId = _s(json['postId'], fallbackPostId ?? '');
    final question = _s(json['question']).trim();
    if (question.isEmpty) return null;
    final options = <PollOption>[
      for (final item in _objects(json['options']))
        if (PollOption.tryParse(item) != null) PollOption.tryParse(item)!,
    ];
    if (options.length < 2) return null;
    options.sort((a, b) => a.position.compareTo(b.position));
    return PostPoll(
      postId: postId,
      question: question,
      options: options,
      totalVotes: _i(json['totalVotes']),
      myOptionId: _sn(json['myOptionId']),
      endsAt: _dt(json['endsAt']),
      closed: _b(json['closed']),
    );
  }

  /// Server response of `POST /social/posts/:id/poll/vote`.
  static PostPoll? fromVoteResponse(dynamic raw) => tryParse(raw);
}

// ===========================================================================
// REPOSTS
// ===========================================================================

/// The repost context embedded in a post payload (`post.repostOf`).
class RepostContext {
  const RepostContext({
    required this.postId,
    this.original,
    this.quoteText,
    this.repostCount = 0,
  });

  /// The repost row itself.
  final String postId;

  /// The post that was reposted (parsed leniently — an old backend omits it).
  final Post? original;

  /// Commentary of a quote-post; `null` for a plain repost.
  final String? quoteText;

  final int repostCount;

  bool get isQuote => (quoteText ?? '').trim().isNotEmpty;
  bool get isPlainRepost => !isQuote;

  static RepostContext? tryParse(dynamic raw, {required String postId}) {
    if (raw == null) return null;
    final json = _map(raw);
    final originalJson = json['repostOf'];
    return RepostContext(
      postId: postId,
      original: originalJson == null ? null : Post.fromJson(_map(originalJson)),
      quoteText: _sn(json['quoteText']),
      repostCount: _i(json['repostCount']),
    );
  }
}

/// Result of `POST /social/posts/:id/repost`.
class RepostResult {
  const RepostResult({
    required this.created,
    required this.repostCount,
    this.post,
  });

  /// `false` on an idempotent replay (the user had already plain-reposted it).
  final bool created;

  final int repostCount;
  final Post? post;

  static RepostResult parse(dynamic raw) {
    final json = _map(raw);
    final postJson = json['post'];
    return RepostResult(
      created: _b(json['created'], true),
      repostCount: _i(json['repostCount']),
      post: postJson == null ? null : Post.fromJson(_map(postJson)),
    );
  }
}

// ===========================================================================
// COMMUNITIES
// ===========================================================================

/// One community group.
class Community {
  const Community({
    required this.id,
    required this.slug,
    required this.name,
    this.description = '',
    this.coverUrl,
    this.owner,
    this.memberCount = 0,
    this.postCount = 0,
    this.isPublic = true,
    this.isMember = false,
    this.myRole,
    this.createdAt,
    // ---- v7.0 additive hub fields ----
    this.rules = const [],
    this.avatarUrl,
    this.pinnedPostId,
    this.category = 'general',
    this.lastActivityAtMs,
    this.unreadCount = 0,
    this.trendingScore = 0,
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final String? coverUrl;
  final User? owner;
  final int memberCount;
  final int postCount;
  final bool isPublic;
  final bool isMember;

  /// `owner` | `moderator` | `member` | `null`.
  final String? myRole;

  final DateTime? createdAt;

  // ---- v7.0 additive hub fields ----

  /// Group rules (owner-editable, max 10). Empty for a group that has none.
  final List<String> rules;

  /// Square avatar; [coverUrl] stays the wide banner.
  final String? avatarUrl;

  /// Currently pinned post id, or null.
  final String? pinnedPostId;

  /// One of the closed category vocabulary (`general`, `music`, …).
  final String category;

  /// Unix-ms of the newest post; drives the "active" sort client-side too.
  final int? lastActivityAtMs;

  /// Posts newer than this member's last visit (0 for a non-member).
  final int unreadCount;

  /// 0..100 activity index the hub draws a heat bar from.
  final int trendingScore;

  bool get hasUnread => unreadCount > 0;

  /// True when the group has had a post in the last week.
  bool get isActiveRecently {
    final at = lastActivityAtMs;
    if (at == null || at <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch - at <
        const Duration(days: 7).inMilliseconds;
  }

  bool get isOwner => myRole == 'owner';
  bool get canModerate => isOwner || myRole == 'moderator';

  /// Deterministic accent so every group card has its own colour without the
  /// server having to store one.
  Color get accent {
    const palette = <Color>[
      Color(0xFFD4A24C),
      Color(0xFF7FD8C4),
      Color(0xFFF3A6C0),
      Color(0xFF9FB8CF),
      Color(0xFFB5773F),
      Color(0xFFCFE3F5),
    ];
    var seed = 7;
    for (final unit in slug.codeUnits) {
      seed = (seed * 31 + unit) & 0x7fffffff;
    }
    return palette[seed % palette.length];
  }

  String get memberLabel =>
      memberCount == 1 ? '1 thành viên' : '$memberCount thành viên';

  static Community? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    final slug = _s(json['slug']);
    final name = _s(json['name']).trim();
    if (id.isEmpty || slug.isEmpty || name.isEmpty) return null;
    return Community(
      id: id,
      slug: slug,
      name: name,
      description: _s(json['description']),
      coverUrl: _sn(json['coverUrl']),
      owner: User.tryParse(json['owner']),
      memberCount: _i(json['memberCount']),
      postCount: _i(json['postCount']),
      isPublic: _b(json['isPublic'], true),
      isMember: _b(json['isMember']),
      myRole: _sn(json['myRole']),
      createdAt: _dt(json['createdAt']),
      rules: [
        for (final rawRule in (json['rules'] is List ? json['rules'] as List : const []))
          if (rawRule is String && rawRule.isNotEmpty) rawRule,
      ],
      avatarUrl: _sn(json['avatarUrl']),
      pinnedPostId: _sn(json['pinnedPostId']),
      category: _s(json['category'], 'general').isEmpty
          ? 'general'
          : _s(json['category'], 'general'),
      lastActivityAtMs:
          json['lastActivityAtMs'] is num ? (json['lastActivityAtMs'] as num).toInt() : null,
      unreadCount: _i(json['unreadCount']),
      trendingScore: _i(json['trendingScore']),
    );
  }

  Community copyWith({bool? isMember, int? memberCount, String? myRole}) =>
      Community(
        id: id,
        slug: slug,
        name: name,
        description: description,
        coverUrl: coverUrl,
        owner: owner,
        memberCount: memberCount ?? this.memberCount,
        postCount: postCount,
        isPublic: isPublic,
        isMember: isMember ?? this.isMember,
        myRole: myRole ?? this.myRole,
        createdAt: createdAt,
      );
}

/// A page of communities.
class CommunityPage {
  const CommunityPage({this.items = const [], this.nextCursor});

  final List<Community> items;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;

  factory CommunityPage.fromJson(Map<String, dynamic> json) => CommunityPage(
        items: [
          for (final raw in _objects(json['items']))
            if (Community.tryParse(raw) != null) Community.tryParse(raw)!,
        ],
        nextCursor: _sn(json['nextCursor']),
      );
}

/// `GET /social/communities/:slug/posts`.
class CommunityFeedPage {
  const CommunityFeedPage({
    required this.community,
    this.items = const [],
    this.nextCursor,
  });

  final Community community;
  final List<Post> items;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;

  factory CommunityFeedPage.fromJson(Map<String, dynamic> json) {
    final community = Community.tryParse(json['community']);
    return CommunityFeedPage(
      community: community ??
          const Community(id: '', slug: '', name: 'Nhóm'),
      items: [
        for (final raw in _objects(json['items'])) Post.fromJson(raw),
      ],
      nextCursor: _sn(json['nextCursor']),
    );
  }
}

/// `POST /join` / `DELETE /join` response.
class CommunityMembership {
  const CommunityMembership({
    required this.community,
    required this.joined,
  });

  final Community community;

  /// `true` = just joined, `false` = just left.
  final bool joined;

  static CommunityMembership? tryParse(dynamic raw, {required bool joining}) {
    final json = _map(raw);
    final community = Community.tryParse(json['community']);
    if (community == null) return null;
    return CommunityMembership(
      community: community,
      joined: joining ? _b(json['joined'], true) : !_b(json['left'], true),
    );
  }
}

// ===========================================================================
// TRENDING TOPICS
// ===========================================================================

/// One trending topic with one representative post.
class TrendingTopic {
  const TrendingTopic({
    required this.tag,
    this.postCount = 0,
    this.delta = 0,
    this.direction = 'flat',
    this.samplePost,
  });

  final String tag;
  final int postCount;
  final int delta;

  /// `up` | `down` | `flat`.
  final String direction;

  final Post? samplePost;

  bool get isRising => direction == 'up' && delta != 0;

  String get display {
    final raw = tag.trim();
    if (raw.isEmpty) return '#';
    final body = raw.length <= 12
        ? raw.toUpperCase()
        : '${raw.substring(0, 1).toUpperCase()}${raw.substring(1)}';
    return '#$body';
  }

  static TrendingTopic? tryParse(dynamic raw) {
    final json = _map(raw);
    final tag = _s(json['tag']);
    if (tag.isEmpty) return null;
    final delta = _i(json['delta']);
    final sampleJson = json['samplePost'];
    return TrendingTopic(
      tag: tag,
      postCount: _i(json['postCount']),
      delta: delta,
      direction: _s(json['direction']).isEmpty
          ? (delta > 0 ? 'up' : (delta < 0 ? 'down' : 'flat'))
          : _s(json['direction']),
      samplePost: sampleJson == null ? null : Post.fromJson(_map(sampleJson)),
    );
  }
}

/// `GET /social/trending-topics` payload.
class TrendingTopicsPayload {
  const TrendingTopicsPayload({
    this.region = 'global',
    this.regionApplied = false,
    this.fallbackReason,
    this.window = '7d',
    this.items = const [],
  });

  final String region;
  final bool regionApplied;
  final String? fallbackReason;
  final String window;
  final List<TrendingTopic> items;

  static const TrendingTopicsPayload empty = TrendingTopicsPayload();

  /// Honest one-liner for the "region unavailable" hint.
  String? get regionNote => fallbackReason == null
      ? null
      : 'Chưa có dữ liệu theo khu vực — đang hiển thị xu hướng toàn cầu';

  factory TrendingTopicsPayload.fromJson(Map<String, dynamic> json) =>
      TrendingTopicsPayload(
        region: _s(json['region'], 'global'),
        regionApplied: _b(json['regionApplied']),
        fallbackReason: _sn(json['fallbackReason']),
        window: _s(json['window'], '7d'),
        items: [
          for (final raw in _objects(json['items']))
            if (TrendingTopic.tryParse(raw) != null)
              TrendingTopic.tryParse(raw)!,
        ],
      );
}

// ===========================================================================
// v7.0.0 — Community hub detail payloads
// ===========================================================================

/// One member row in the group's member list.
class CommunityMember {
  const CommunityMember({
    required this.userId,
    required this.displayName,
    this.username = '',
    this.avatarUrl,
    this.role = 'member',
    this.joinedAt,
    this.isSelf = false,
  });

  final String userId;
  final String displayName;
  final String username;
  final String? avatarUrl;

  /// `owner` | `moderator` | `member`.
  final String role;
  final DateTime? joinedAt;
  final bool isSelf;

  bool get isOwner => role == 'owner';
  bool get isModerator => role == 'moderator';
  bool get canModerate => isOwner || isModerator;

  String get roleLabel => isOwner
      ? 'Chủ nhóm'
      : isModerator
          ? 'Quản trị viên'
          : 'Thành viên';

  static CommunityMember? tryParse(dynamic raw) {
    final json = _map(raw);
    final user = _map(json['user']);
    final userId = _s(user['id']);
    if (userId.isEmpty) return null;
    return CommunityMember(
      userId: userId,
      displayName: _s(user['displayName'], _s(user['username'], 'Thành viên')),
      username: _s(user['username']),
      avatarUrl: _sn(user['avatarUrl']),
      role: _s(json['role'], 'member'),
      joinedAt: _dt(json['joinedAt']),
      isSelf: _b(json['isSelf']),
    );
  }
}

class CommunityMemberPage {
  const CommunityMemberPage({this.items = const [], this.nextCursor});

  final List<CommunityMember> items;
  final String? nextCursor;

  bool get hasMore => (nextCursor ?? '').isNotEmpty;

  factory CommunityMemberPage.fromJson(Map<String, dynamic> json) =>
      CommunityMemberPage(
        items: [
          for (final raw in _objects(json['items']))
            if (CommunityMember.tryParse(raw) != null)
              CommunityMember.tryParse(raw)!,
        ],
        nextCursor: _sn(json['nextCursor']),
      );
}

/// `GET /social/communities/:slug?detail=1`.
class CommunityDetail {
  const CommunityDetail({
    required this.community,
    this.members = const [],
    this.moderators = const [],
    this.recentPosters = const [],
    this.memberCount = 0,
    this.postCount = 0,
    this.activeToday = 0,
    this.growth7d = 0,
    this.pendingCount = 0,
    this.hasAdmin = false,
  });

  final Community community;
  final List<CommunityMember> members;
  final List<CommunityMember> moderators;
  final List<User> recentPosters;

  final int memberCount;
  final int postCount;
  final int activeToday;
  final int growth7d;

  /// Flagged posts waiting for a moderator (0 unless [hasAdmin]).
  final int pendingCount;

  /// True when the server returned an admin block — i.e. the caller may moderate.
  final bool hasAdmin;

  static CommunityDetail? fromJson(Map<String, dynamic> json) {
    final community = Community.tryParse(json['community']);
    if (community == null) return null;
    final stats = _map(json['stats']);
    final admin = json['admin'] is Map ? _map(json['admin']) : null;
    return CommunityDetail(
      community: community,
      members: [
        for (final raw in _objects(json['members']))
          if (CommunityMember.tryParse(raw) != null)
            CommunityMember.tryParse(raw)!,
      ],
      moderators: [
        for (final raw in _objects(json['moderators']))
          if (CommunityMember.tryParse(raw) != null)
            CommunityMember.tryParse(raw)!,
      ],
      recentPosters: [
        for (final raw in _objects(json['recentPosters']))
          if (User.tryParse(raw) != null) User.tryParse(raw)!,
      ],
      memberCount: _i(stats['memberCount'], community.memberCount),
      postCount: _i(stats['postCount'], community.postCount),
      activeToday: _i(stats['activeToday']),
      growth7d: _i(stats['growth7d']),
      pendingCount: admin == null ? 0 : _i(admin['pendingCount']),
      hasAdmin: admin != null,
    );
  }
}