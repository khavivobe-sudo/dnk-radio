import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import 'social_v390_models.dart';

/// Typed wrappers over the v3.9.0 `/api/v1/social/*` endpoints that back the
/// "Cộng đồng" upgrade.
///
/// Same contract as `community_api.dart`: everything goes through
/// [ApiClient.raw] so a backend without these routes simply returns an empty
/// model (never throws inside a build), and all parsing lives in
/// `social_v390_models.dart`.
class SocialV390Api {
  const SocialV390Api(this.api);

  final ApiClient api;

  // ---------------------------------------------------------------- polls
  /// Fetch the poll of a post (null when it has none).
  ///
  /// Reads the raw post payload rather than the typed [Post] model: `poll` is an
  /// additive v3.9.0 field on `PostDto`, and `lib/core/models/models.dart` mirrors
  /// the *frozen* contract, so parsing it here keeps that file untouched.
  Future<PostPoll?> pollOf(String postId) async {
    final json = await api.raw('GET', '/api/v1/posts/$postId');
    return PostPoll.tryParse(json['poll'], fallbackPostId: postId);
  }

  /// Cast (or change) a vote. Returns the authoritative poll state.
  Future<PostPoll?> votePoll(String postId, String optionId) async {
    final json = await api.raw(
      'POST',
      '/api/v1/social/posts/$postId/poll/vote',
      body: {'optionId': optionId},
    );
    return PostPoll.fromVoteResponse(json);
  }

  // -------------------------------------------------------------- reposts
  /// `quote` absent → a plain repost; non-empty → a quote-post.
  Future<RepostResult?> repost(String postId, {String? quote}) async {
    final json = await api.raw(
      'POST',
      '/api/v1/social/posts/$postId/repost',
      body: {
        if ((quote ?? '').trim().isNotEmpty) 'quote': quote!.trim(),
      },
    );
    return RepostResult.parse(json);
  }

  Future<({List<Post> items, String? nextCursor})> repostsOf(
    String postId, {
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/posts/$postId/reposts',
      auth: false,
      query: {
        'limit': '$limit',
        if ((cursor ?? '').isNotEmpty) 'cursor': cursor!,
      },
    );
    final raw = json['items'];
    if (raw is! List) return (items: const <Post>[], nextCursor: null);
    return (
      items: [
        for (final item in raw)
          if (item is Map) Post.fromJson(item.map((k, v) => MapEntry('$k', v))),
      ],
      nextCursor: (json['nextCursor'] as String?)?.isEmpty ?? true
          ? null
          : json['nextCursor'] as String?,
    );
  }

  // ----------------------------------------------------------- communities
  Future<CommunityPage> communities({
    String? query,
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities',
      auth: false,
      query: {
        'limit': '$limit',
        if ((query ?? '').trim().isNotEmpty) 'q': query!.trim(),
        if ((cursor ?? '').isNotEmpty) 'cursor': cursor!,
      },
    );
    return CommunityPage.fromJson(json);
  }

  Future<Community?> community(String slug) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}',
      auth: false,
    );
    return Community.tryParse(json);
  }

  Future<Community?> createCommunity({
    required String name,
    String? description,
    String? slug,
    String? coverUrl,
    bool isPublic = true,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/social/communities',
      body: {
        'name': name.trim(),
        if ((description ?? '').trim().isNotEmpty)
          'description': description!.trim(),
        if ((slug ?? '').trim().isNotEmpty) 'slug': slug!.trim(),
        if ((coverUrl ?? '').trim().isNotEmpty) 'coverUrl': coverUrl!.trim(),
        'isPublic': isPublic,
      },
    );
    return Community.tryParse(json);
  }

  Future<Community?> updateCommunity(
    String slug, {
    String? name,
    String? description,
    String? coverUrl,
    bool? isPublic,
  }) async {
    final json = await api.raw(
      'PATCH',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}',
      body: {
        if (name != null) 'name': name.trim(),
        if (description != null) 'description': description.trim(),
        if (coverUrl != null) 'coverUrl': coverUrl.trim(),
        'isPublic': ?isPublic,
      },
    );
    return Community.tryParse(json);
  }

  /// Join or leave, returning the fresh community (null when the route is
  /// missing on an older backend).
  Future<Community?> setMembership(String slug, {required bool join}) async {
    final json = await api.raw(
      join ? 'POST' : 'DELETE',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}/join',
    );
    return Community.tryParse(json['community']);
  }

  Future<CommunityFeedPage> communityFeed(
    String slug, {
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}/posts',
      auth: false,
      query: {
        'limit': '$limit',
        if ((cursor ?? '').isNotEmpty) 'cursor': cursor!,
      },
    );
    return CommunityFeedPage.fromJson(json);
  }

  /// `GET /social/communities/mine` — the viewer's groups, with unread badges.
  ///
  /// This is the v7 version (it can also be called from a screen that wants the
  /// badge counts); the v3.9 method of the same purpose lives below as
  /// [myCommunities] and is kept so no existing call site changes.
  Future<CommunityPage> myCommunitiesWithUnread({int limit = 20}) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities/mine',
      query: {'limit': '$limit'},
    );
    return CommunityPage.fromJson(json);
  }

  // -------------------------------------------------------- trending topics
  Future<TrendingTopicsPayload> trendingTopics({
    String region = 'global',
    String window = '7d',
    int limit = 12,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/trending-topics',
      auth: false,
      query: {'region': region, 'window': window, 'limit': '$limit'},
    );
    return TrendingTopicsPayload.fromJson(json);
  }

  // =========================================================================
  // v7.0.0 — Community hub
  //
  // Everything below is additive and degrades to "no data" against a v6 backend,
  // so an older server never breaks the new UI.
  // =========================================================================

  /// The four hub sorts, matching the server's `sort` vocabulary exactly.
  static const List<String> communitySorts = <String>[
    'hot',
    'new',
    'active',
    'members',
  ];

  /// `GET /social/communities` with real search + sort + keyset paging.
  Future<CommunityPage> browseCommunities({
    String? query,
    String sort = 'hot',
    String? category,
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities',
      auth: false,
      query: {
        'limit': '$limit',
        'sort': sort,
        if ((query ?? '').trim().isNotEmpty) 'q': query!.trim(),
        if ((category ?? '').trim().isNotEmpty) 'category': category!.trim(),
        if ((cursor ?? '').isNotEmpty) 'cursor': cursor!,
      },
    );
    return CommunityPage.fromJson(json);
  }

  /// `GET /social/communities/mine` — the viewer's groups, with unread badges.
  Future<CommunityPage> myCommunities({int limit = 20}) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities/mine',
      query: {'limit': '$limit'},
    );
    return CommunityPage.fromJson(json);
  }

  /// `GET /social/communities/:slug?detail=1` — members, stats, admin block.
  Future<CommunityDetail?> communityDetail(String slug) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}',
      auth: false,
      query: {'detail': '1'},
    );
    return CommunityDetail.fromJson(json);
  }

  /// `GET /social/communities/:slug/members` — paged member list.
  Future<CommunityMemberPage> communityMembers(
    String slug, {
    String sort = 'role',
    String? cursor,
    int limit = 24,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}/members',
      auth: false,
      query: {
        'limit': '$limit',
        'sort': sort,
        if ((cursor ?? '').isNotEmpty) 'cursor': cursor!,
      },
    );
    return CommunityMemberPage.fromJson(json);
  }

  /// `POST /social/communities/:slug/seen` — clear the unread badge.
  Future<void> markCommunitySeen(String slug) async {
    await api.raw(
      'POST',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}/seen',
    );
  }

  /// `POST /social/communities/:slug/members/:userId/role` — owner only.
  Future<void> setCommunityMemberRole(
    String slug,
    String userId, {
    required bool moderator,
  }) async {
    await api.raw(
      'POST',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}/members/'
          '${Uri.encodeComponent(userId)}/role',
      body: {'role': moderator ? 'moderator' : 'member'},
    );
  }

  /// `DELETE /social/communities/:slug/members/:userId` — kick (or leave self).
  Future<void> removeCommunityMember(String slug, String userId) async {
    await api.raw(
      'DELETE',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}/members/'
          '${Uri.encodeComponent(userId)}',
    );
  }

  /// `PATCH /social/communities/:slug` — edit name/description/rules/etc.
  Future<Community?> updateCommunityEntity(
    String slug, {
    String? name,
    String? description,
    List<String>? rules,
    String? category,
    bool? isPublic,
  }) async {
    final json = await api.raw(
      'PATCH',
      '/api/v1/social/communities/${Uri.encodeComponent(slug)}',
      body: <String, dynamic>{
        // `if` entries (not the `?` null-aware form) because the value types are
        // heterogeneous and an absent key means "do not change this field".
        // ignore: use_null_aware_elements
        if (name != null) 'name': name,
        // ignore: use_null_aware_elements
        if (description != null) 'description': description,
        // ignore: use_null_aware_elements
        if (rules != null) 'rules': rules,
        // ignore: use_null_aware_elements
        if (category != null) 'category': category,
        // ignore: use_null_aware_elements
        if (isPublic != null) 'isPublic': isPublic,
      },
    );
    return Community.tryParse(json);
  }
}
