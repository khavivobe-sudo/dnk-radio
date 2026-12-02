import '../../core/models/models.dart';

/// Feature-local models for the Instagram layer (stories / comments).
///
/// The core `Post`/`Comment` models predate the 2026-10-28 backend additions
/// (story groups, comment replies + likes), so these parse the new payloads
/// defensively without touching `lib/core/**`.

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

/// Nullable string: absent/empty → null (never an empty string on a DTO).
String? _sn(dynamic value) {
  if (value == null) return null;
  if (value is String) return value.isEmpty ? null : value;
  final text = '$value';
  return text.isEmpty ? null : text;
}

int _i(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool _b(dynamic value) => value == true || value == 1;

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

/// One 24h story.
class IgStory {
  IgStory({
    required this.id,
    this.author,
    this.mediaUrl = '',
    this.caption = '',
    this.closeFriendsOnly = false,
    this.expiresAt,
    this.createdAt,
    this.viewedByMe = false,
  });

  final String id;
  final User? author;
  final String mediaUrl;
  final String caption;
  final bool closeFriendsOnly;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  bool viewedByMe;

  static IgStory? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    return IgStory(
      id: id,
      author: User.tryParse(json['author']),
      mediaUrl: _s(json['mediaUrl']),
      caption: _s(json['caption']),
      closeFriendsOnly: _b(json['closeFriendsOnly']),
      expiresAt: _dt(json['expiresAt']),
      createdAt: _dt(json['createdAt']),
      viewedByMe: _b(json['viewedByMe']),
    );
  }
}

/// A story author and their ordered stories.
class IgStoryGroup {
  IgStoryGroup({required this.author, required this.stories});

  final User author;
  final List<IgStory> stories;

  bool get allViewed => stories.every((story) => story.viewedByMe);

  static IgStoryGroup? tryParse(dynamic raw) {
    final json = _map(raw);
    final author = User.tryParse(json['author']);
    final rawStories = json['stories'];
    if (author == null || rawStories is! List) return null;
    final stories = [
      for (final item in rawStories)
        if (IgStory.tryParse(item) != null) IgStory.tryParse(item)!,
    ];
    if (stories.isEmpty) return null;
    return IgStoryGroup(author: author, stories: stories);
  }
}

/// A comment with one-level replies and like state.
class IgComment {
  const IgComment({
    required this.id,
    required this.postId,
    required this.author,
    this.content = '',
    this.parentId,
    this.likeCount = 0,
    this.likedByMe = false,
    this.createdAt,
    this.replies = const [],
  });

  final String id;
  final String postId;
  final User author;
  final String content;
  final String? parentId;
  final int likeCount;
  final bool likedByMe;
  final DateTime? createdAt;
  final List<IgComment> replies;

  IgComment copyWith({
    int? likeCount,
    bool? likedByMe,
    List<IgComment>? replies,
  }) {
    return IgComment(
      id: id,
      postId: postId,
      author: author,
      content: content,
      parentId: parentId,
      likeCount: likeCount ?? this.likeCount,
      likedByMe: likedByMe ?? this.likedByMe,
      createdAt: createdAt,
      replies: replies ?? this.replies,
    );
  }

  static IgComment? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    final author = User.tryParse(json['author']);
    if (id.isEmpty || author == null) return null;
    final rawReplies = json['replies'];
    return IgComment(
      id: id,
      postId: _s(json['postId']),
      author: author,
      content: _s(json['content']),
      parentId: _s(json['parentId']).isEmpty ? null : _s(json['parentId']),
      likeCount: _i(json['likeCount']),
      likedByMe: _b(json['likedByMe']),
      createdAt: _dt(json['createdAt']),
      replies: [
        if (rawReplies is List)
          for (final reply in rawReplies)
            if (IgComment.tryParse(reply) != null) IgComment.tryParse(reply)!,
      ],
    );
  }
}

/// Hashtags in [content] (`#NhạcCổĐiển` style, unicode letters ok).
List<String> igHashtags(String content) {
  final tags = <String>[];
  final seen = <String>{};
  for (final match in RegExp(
    r'#([\p{L}\p{N}_]{1,50})',
    unicode: true,
  ).allMatches(content)) {
    final tag = (match.group(1) ?? '').toLowerCase();
    if (tag.isEmpty || !seen.add(tag)) continue;
    tags.add(tag);
  }
  return tags;
}

// ===========================================================================
// v3.6 — hashtag pages, saved collections, trending sounds
// ===========================================================================

/// One hashtag page (`GET /social/hashtags/:tag`).
///
/// `postCount` is the *true* size of the tag (all time), which is what the
/// header shows; [topPosts] is the "Hàng đầu" tab and [latestPosts] is fetched
/// separately through the existing cursor-paged `/hashtags/:tag/posts`.
class HashtagPageData {
  const HashtagPageData({
    required this.tag,
    required this.postCount,
    required this.topPosts,
    this.relatedTags = const [],
  });

  final String tag;
  final int postCount;
  final List<Post> topPosts;
  final List<({String tag, int postCount})> relatedTags;

  static HashtagPageData fromJson(dynamic raw, {String fallbackTag = ''}) {
    final json = _map(raw);
    final tag = _s(json['tag'], fallbackTag);
    final rawTop = json['topPosts'];
    final rawRelated = json['relatedTags'];
    return HashtagPageData(
      tag: tag.isEmpty ? fallbackTag : tag,
      postCount: _i(json['postCount']),
      topPosts: [
        if (rawTop is List)
          for (final item in rawTop)
            if (item is Map)
              Post.fromJson(item.map((key, val) => MapEntry('$key', val))),
      ],
      relatedTags: [
        if (rawRelated is List)
          for (final item in rawRelated)
            if (item is Map && item['tag'] is String)
              (
                tag: item['tag'] as String,
                postCount: _i(item['postCount']),
              ),
      ],
    );
  }
}

/// One named saved-post shelf (`/saved/collections`).
class SavedCollection {
  const SavedCollection({
    required this.id,
    required this.name,
    this.itemCount = 0,
    this.coverUrls = const [],
    this.createdAt,
  });

  final String id;
  final String name;
  final int itemCount;

  /// Up to four cover images, newest first — the 2×2 shelf preview.
  final List<String> coverUrls;
  final DateTime? createdAt;

  SavedCollection copyWith({String? name, int? itemCount}) => SavedCollection(
    id: id,
    name: name ?? this.name,
    itemCount: itemCount ?? this.itemCount,
    coverUrls: coverUrls,
    createdAt: createdAt,
  );

  static SavedCollection? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    final rawCovers = json['coverUrls'];
    return SavedCollection(
      id: id,
      name: _s(json['name']).isEmpty ? 'Bộ sưu tập' : _s(json['name']),
      itemCount: _i(json['itemCount']),
      coverUrls: [
        if (rawCovers is List)
          for (final item in rawCovers)
            if (item is String && item.isNotEmpty) item,
      ],
      createdAt: _dt(json['createdAt']),
    );
  }
}

/// A track a live room is playing right now (`/social/trending-v2` → `sounds`).
class TrendingSound {
  const TrendingSound({
    required this.url,
    required this.title,
    this.roomId,
    this.roomTitle,
  });

  final String url;
  final String title;
  final String? roomId;
  final String? roomTitle;

  static TrendingSound? tryParse(dynamic raw) {
    final json = _map(raw);
    final url = _s(json['url']);
    if (url.isEmpty) return null;
    return TrendingSound(
      url: url,
      title: _s(json['title']).isEmpty ? 'Nhạc nền' : _s(json['title']),
      roomId: _sn(json['roomId']),
      roomTitle: _sn(json['roomTitle']),
    );
  }
}
