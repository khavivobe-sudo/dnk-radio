import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import 'community_models.dart';

/// Typed wrappers over the `/api/v1/social/*` endpoints.
///
/// Mirrors `ig_api.dart`: everything flows through [ApiClient] (raw JSON), and
/// parsing lives in `community_models.dart`, so a backend that has not yet been
/// upgraded degrades to empty collections instead of throwing.
class CommunityApi {
  const CommunityApi(this.api);

  final ApiClient api;

  // ---------------------------------------------------------------- discover
  Future<DiscoverPayload> discover({int limit = 12}) async {
    final json = await api.socialDiscover(limit: limit);
    return DiscoverPayload.fromJson(json);
  }

  Future<List<TrendingHashtag>> trending({
    String window = '7d',
    int limit = 12,
  }) async {
    final json = await api.socialTrending(window: window, limit: limit);
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (TrendingHashtag.tryParse(item) != null)
          TrendingHashtag.tryParse(item)!,
    ];
  }

  Future<Paged<Post>> trendingPosts({String? cursor, int limit = 20}) =>
      api.socialTrendingPosts(cursor: cursor, limit: limit);

  // ----------------------------------------------------------------- people
  Future<List<User>> suggestedUsers({int limit = 10}) =>
      api.suggestedUsers(limit: limit);

  Future<({List<User> online, List<Room> rooms, int onlineNow})>
  peopleNearby({int limit = 12}) async {
    final json = await api.peopleNearby(limit: limit);
    final online = <User>[];
    final raw = json['online'];
    if (raw is List) {
      for (final item in raw) {
        final user = User.tryParse(item);
        if (user != null) online.add(user);
      }
    }
    final rooms = <Room>[];
    final rawRooms = json['rooms'];
    if (rawRooms is List) {
      for (final item in rawRooms) {
        if (item is Map) {
          rooms.add(Room.fromJson(item.map((k, v) => MapEntry('$k', v))));
        }
      }
    }
    return (
      online: online,
      rooms: rooms,
      onlineNow: (json['onlineNow'] as num?)?.toInt() ?? online.length,
    );
  }

  Future<List<LovedUser>> leaderboard({
    String period = 'week',
    int limit = 10,
  }) async {
    final json = await api.socialLeaderboard(period: period, limit: limit);
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (LovedUser.tryParse(item) != null) LovedUser.tryParse(item)!,
    ];
  }

  // --------------------------------------------------------------- activity
  Future<ActivityFeedPage> activity({String? cursor, int limit = 20}) async {
    final json = await api.socialActivity(cursor: cursor, limit: limit);
    return ActivityFeedPage.fromJson(json);
  }

  // -------------------------------------------------------------- reactions
  Future<ReactionState> reactions(String postId, {int limit = 100}) async {
    final json = await api.postReactions(postId, limit: limit);
    return ReactionState.fromJson(json);
  }

  /// One request for a whole feed page: `{postId: state}`.
  Future<Map<String, ReactionState>> reactionSummaries(
    List<String> postIds,
  ) async {
    if (postIds.isEmpty) return const {};
    final json = await api.raw(
      'GET',
      '/api/v1/social/reactions',
      query: {'postIds': postIds.take(100).join(',')},
    );
    final raw = json['items'];
    if (raw is! Map) return const {};
    final out = <String, ReactionState>{};
    raw.forEach((key, value) {
      if (value is Map) {
        out['$key'] = ReactionState.fromJson(
          value.map((k, v) => MapEntry('$k', v)),
        );
      }
    });
    return out;
  }
  Future<ReactionState> react(String postId, ReactionKind kind) async {
    final json = await api.reactToPost(postId, kind.wire);
    return ReactionState.fromJson(json);
  }

  Future<ReactionState> unreact(String postId) async {
    final json = await api.unreactToPost(postId);
    return ReactionState.fromJson(json);
  }

  // ------------------------------------------------------------------ share
  Future<({String url, int count})> share(
    String postId, {
    String channel = 'link',
  }) async {
    final json = await api.sharePostTo(postId, channel: channel);
    return (
      url: (json['shareUrl'] as String?) ?? '',
      count: (json['shareCount'] as num?)?.toInt() ?? 0,
    );
  }

  // ------------------------------------------------------------------ saves
  /// Bookmark toggle → returns the *new* saved state.
  Future<bool> toggleSaved(String postId, {required bool currentlySaved}) async {
    if (currentlySaved) {
      await api.raw('DELETE', '/api/v1/posts/$postId/save');
      return false;
    }
    await api.raw('POST', '/api/v1/posts/$postId/save');
    return true;
  }
}
