import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/models.dart';
import 'ig_models.dart';

/// REST wrappers for the Instagram layer (`/stories`, `/explore`, hashtags,
/// saves, archive, comment replies + likes).
///
/// Everything goes through [ApiClient.raw] so the feature stays self-contained;
/// the endpoints and shapes are documented in the live backend contract.
class IgApi {
  const IgApi(this.api);

  final ApiClient api;

  // ---------------------------------------------------------------- stories
  Future<List<IgStoryGroup>> storiesFeed() async {
    final json = await api.raw('GET', '/api/v1/stories/feed');
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (IgStoryGroup.tryParse(item) != null) IgStoryGroup.tryParse(item)!,
    ];
  }

  Future<IgStory?> createStory({
    required String mediaUrl,
    String? caption,
    bool closeFriendsOnly = false,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/stories',
      body: {
        'mediaUrl': mediaUrl,
        if (caption != null && caption.trim().isNotEmpty)
          'caption': caption.trim(),
        'closeFriendsOnly': closeFriendsOnly,
      },
    );
    return IgStory.tryParse(json['story']);
  }

  Future<void> viewStory(String storyId) async {
    await api.raw('POST', '/api/v1/stories/$storyId/view');
  }

  Future<void> deleteStory(String storyId) async {
    await api.raw('DELETE', '/api/v1/stories/$storyId');
  }

  /// Author-only "Seen by" list (`GET /stories/:id/viewers`).
  Future<({List<({User user, DateTime? viewedAt})> items, int total})>
  storyViewers(String storyId) async {
    final json = await api.raw('GET', '/api/v1/stories/$storyId/viewers');
    final raw = json['items'];
    final items = <({User user, DateTime? viewedAt})>[
      if (raw is List)
        for (final item in raw)
          if (item is Map && User.tryParse(item['user']) != null)
            (
              user: User.tryParse(item['user'])!,
              viewedAt: DateTime.tryParse('${item['viewedAt'] ?? ''}'),
            ),
    ];
    return (
      items: items,
      total: (json['total'] as num?)?.toInt() ?? items.length,
    );
  }

  // ------------------------------------------------------------ post editing
  /// Author-only caption edit. Accepts either a bare PostDto or `{post: ...}`.
  Future<Post?> editPost(String postId, String text) async {
    final json = await api.raw(
      'PATCH',
      '/api/v1/posts/$postId',
      body: {'text': text},
    );
    final raw = json['post'] is Map ? json['post'] : json;
    if (raw is! Map || raw['id'] == null) return null;
    return Post.fromJson(raw.map((key, val) => MapEntry('$key', val)));
  }

  /// Posts that @mention [userId] (the profile's "Được gắn thẻ" tab).
  Future<({List<Post> items, String? nextCursor})> taggedPosts(
    String userId, {
    String? cursor,
    int limit = 24,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/tags/$userId/posts',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    return _posts(json);
  }

  // ------------------------------------------------------- explore/hashtags
  Future<({List<Post> items, String? nextCursor})> explore({
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/explore',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    return _posts(json);
  }

  Future<({String tag, List<Post> items, String? nextCursor})> hashtagPosts(
    String tag, {
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/hashtags/$tag/posts',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    final parsed = _posts(json);
    return (
      tag: json['tag'] is String ? json['tag'] as String : tag,
      items: parsed.items,
      nextCursor: parsed.nextCursor,
    );
  }

  Future<List<({String tag, int postCount})>> trendingHashtags({
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/hashtags/trending',
      query: {'limit': limit},
    );
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map && item['tag'] is String)
          (
            tag: item['tag'] as String,
            postCount: (item['postCount'] as num?)?.toInt() ?? 0,
          ),
    ];
  }

  // ------------------------------------------------------------ save/archive
  Future<void> save(String postId) async {
    await api.raw('POST', '/api/v1/posts/$postId/save');
  }

  Future<void> unsave(String postId) async {
    await api.raw('DELETE', '/api/v1/posts/$postId/save');
  }

  Future<({List<Post> items, String? nextCursor})> savedPosts({
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/me/saved',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    return _posts(json);
  }

  Future<void> archive(String postId) async {
    await api.raw('POST', '/api/v1/posts/$postId/archive');
  }

  Future<({List<Post> items, String? nextCursor})> archivedPosts({
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/me/archive',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    return _posts(json);
  }

  // ---------------------------------------------------------------- comments
  Future<({List<IgComment> items, String? nextCursor})> comments(
    String postId, {
    String? cursor,
    int limit = 30,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/posts/$postId/comments',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    final raw = json['items'];
    return (
      items: [
        if (raw is List)
          for (final item in raw)
            if (IgComment.tryParse(item) != null) IgComment.tryParse(item)!,
      ],
      nextCursor: json['nextCursor'] is String
          ? json['nextCursor'] as String
          : null,
    );
  }

  Future<IgComment?> createComment(
    String postId,
    String content, {
    String? parentId,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/posts/$postId/comments',
      body: {'content': content, 'parentId': ?parentId},
    );
    return IgComment.tryParse(json['comment'] ?? json);
  }

  Future<void> deleteComment(String commentId) async {
    await api.raw('DELETE', '/api/v1/comments/$commentId');
  }

  Future<({bool liked, int likeCount})> likeComment(String commentId) async {
    final json = await api.raw('POST', '/api/v1/comments/$commentId/like');
    return (
      liked: json['liked'] != false,
      likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
    );
  }

  Future<({bool liked, int likeCount})> unlikeComment(String commentId) async {
    final json = await api.raw('DELETE', '/api/v1/comments/$commentId/like');
    return (
      liked: json['liked'] == true,
      likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
    );
  }

  // -------------------------------------------------------- hashtag pages (v3.6)
  /// One call for the whole hashtag page: true count, best posts, related tags.
  ///
  /// Falls back to the legacy `/hashtags/:tag/posts` shape when the backend does
  /// not have `/social/hashtags/:tag` yet, so an old server still renders the
  /// grid — only the stats/related shelves stay empty.
  Future<HashtagPageData> hashtagPage(String tag, {int limit = 12}) async {
    try {
      final json = await api.raw(
        'GET',
        '/api/v1/social/hashtags/${Uri.encodeComponent(tag)}',
        query: {'limit': limit},
      );
      return HashtagPageData.fromJson(json, fallbackTag: tag);
    } on ApiException catch (error) {
      // 404/route-missing on an older backend: degrade to the plain post list.
      if (error.statusCode != 404 && error.statusCode != 400) rethrow;
      final legacy = await hashtagPosts(tag, limit: limit);
      return HashtagPageData(
        tag: legacy.tag,
        postCount: legacy.items.length,
        topPosts: legacy.items,
        relatedTags: const [],
      );
    }
  }

  /// Type-ahead over tags people actually use. Empty [query] → trending tags.
  Future<List<({String tag, int postCount})>> suggestHashtags(
    String query, {
    int limit = 10,
  }) async {
    try {
      final json = await api.raw(
        'GET',
        '/api/v1/social/hashtags',
        query: {'q': query, 'limit': limit},
      );
      return _tagCounts(json);
    } on ApiException {
      // Old backend: fall back to trending so the composer still suggests.
      final trending = await trendingHashtags(limit: limit);
      final needle = query.trim().toLowerCase().replaceFirst(RegExp(r'^#'), '');
      if (needle.isEmpty) return trending;
      return [
        for (final item in trending)
          if (item.tag.contains(needle)) item,
      ];
    }
  }

  /// Trending-v2: hashtags + posts + people + the sounds live rooms are playing.
  Future<({List<Post> posts, List<User> users, List<TrendingSound> sounds})>
  trendingV2({int limit = 12}) async {
    try {
      final json = await api.raw(
        'GET',
        '/api/v1/social/trending-v2',
        query: {'limit': limit},
      );
      return (
        posts: _posts(json).items,
        users: [
          for (final item in (json['users'] is List ? json['users'] as List : const []))
            if (User.tryParse(item) != null) User.tryParse(item)!,
        ],
        sounds: [
          for (final item in (json['sounds'] is List ? json['sounds'] as List : const []))
            if (TrendingSound.tryParse(item) != null)
              TrendingSound.tryParse(item)!,
        ],
      );
    } on ApiException {
      // Old backend: keep the trending tab alive with posts only.
      final posts = await _trendingPostsFallback(limit: limit);
      return (posts: posts, users: const <User>[], sounds: const <TrendingSound>[]);
    }
  }

  Future<List<Post>> _trendingPostsFallback({int limit = 12}) async {
    try {
      final json = await api.raw(
        'GET',
        '/api/v1/social/trending-posts',
        query: {'limit': limit},
      );
      return _posts(json).items;
    } catch (_) {
      return const [];
    }
  }

  // --------------------------------------------------- saved collections (v3.6)
  /// My named shelves.
  Future<List<SavedCollection>> savedCollections() async {
    final json = await api.raw('GET', '/api/v1/saved/collections');
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (SavedCollection.tryParse(item) != null)
          SavedCollection.tryParse(item)!,
    ];
  }

  Future<SavedCollection?> createCollection(String name) async {
    final json = await api.raw(
      'POST',
      '/api/v1/saved/collections',
      body: {'name': name},
    );
    return SavedCollection.tryParse(json['collection']);
  }

  Future<SavedCollection?> renameCollection(String id, String name) async {
    final json = await api.raw(
      'PATCH',
      '/api/v1/saved/collections/$id',
      body: {'name': name},
    );
    return SavedCollection.tryParse(json['collection']);
  }

  Future<void> deleteCollection(String id) async {
    await api.raw('DELETE', '/api/v1/saved/collections/$id');
  }

  Future<({SavedCollection? collection, List<Post> items, String? nextCursor})>
  collectionItems(String id, {String? cursor, int limit = 20}) async {
    final json = await api.raw(
      'GET',
      '/api/v1/saved/collections/$id/items',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    final parsed = _posts(json);
    return (
      collection: SavedCollection.tryParse(json['collection']),
      items: parsed.items,
      nextCursor: parsed.nextCursor,
    );
  }

  /// Files [postId] into [collectionId]; returns the shelf's new item count.
  Future<int> addToCollection(String collectionId, String postId) async {
    final json = await api.raw(
      'POST',
      '/api/v1/saved/collections/$collectionId/items',
      body: {'postId': postId},
    );
    return (json['itemCount'] as num?)?.toInt() ?? 0;
  }

  Future<int> removeFromCollection(String collectionId, String postId) async {
    final json = await api.raw(
      'DELETE',
      '/api/v1/saved/collections/$collectionId/items/$postId',
    );
    return (json['itemCount'] as num?)?.toInt() ?? 0;
  }

  // ---------------------------------------------------------------- helpers
  static List<({String tag, int postCount})> _tagCounts(Json json) {
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map && item['tag'] is String)
          (
            tag: item['tag'] as String,
            postCount: (item['postCount'] as num?)?.toInt() ?? 0,
          ),
    ];
  }

  static ({List<Post> items, String? nextCursor}) _posts(Json json) {
    final raw = json['items'];
    return (
      items: [
        if (raw is List)
          for (final item in raw)
            if (item is Map)
              Post.fromJson(item.map((key, val) => MapEntry('$key', val))),
      ],
      nextCursor: json['nextCursor'] is String
          ? json['nextCursor'] as String
          : null,
    );
  }
}

/// Friendly error copy shared by the Instagram surfaces.
String igErrorText(ApiException error) => error.friendly;
