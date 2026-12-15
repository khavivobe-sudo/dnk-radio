import '../../core/models/models.dart';

/// Feature-local DM models (the backend contract from
/// `03-docs/API_DM_V2.md`).
///
/// Parsing is deliberately tolerant: unknown nullable fields degrade to
/// `null`/empty instead of throwing, so a backend detail can never crash the
/// chat screen. Every v2 field is additive — a build running before the backend
/// deploy still renders fine.

String _s(dynamic value, [String fallback = '']) {
  if (value is String) return value;
  if (value == null) return fallback;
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
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'true' || normalized == '1') return true;
    if (normalized == 'false' || normalized == '0' || normalized.isEmpty) {
      return false;
    }
  }
  return fallback;
}

DateTime? _dt(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value)?.toLocal();
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      value.toInt(),
      isUtc: true,
    ).toLocal();
  }
  return null;
}

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, val) => MapEntry('$key', val));
  return <String, dynamic>{};
}

List<dynamic> _list(dynamic value) => value is List ? value : const [];

String _text(dynamic value) => _s(value).trim();

/// Sentinel used by [DmMessage.copyWith] so a nullable field can be *cleared*
/// (`replyTo: null`) instead of only replaced.
const Object _unset = Object();

// ============================================================================
// v2 message operations (contract §2)
// ============================================================================

/// Emoji allowed by the backend reaction whitelist (contract §2.3).
const List<String> kDmReactionEmojis = ['❤️', '😂', '😮', '😢', '👍', '🔥'];

/// Edit is allowed for 15 minutes after `createdAt` (contract §2.4).
const Duration kDmEditWindow = Duration(minutes: 15);

/// Unsend is allowed for 24 hours after `createdAt` (contract §2.5).
const Duration kDmUnsendWindow = Duration(hours: 24);

/// Compact preview of the message a reply points at (contract §2.1).
class DmReplyPreview {
  const DmReplyPreview({
    required this.id,
    this.senderId = '',
    this.senderName,
    this.type = 'text',
    this.text = '',
    this.deleted = false,
    this.stickerId,
  });

  final String id;
  final String senderId;
  final String? senderName;

  /// `text` | `image` | `voice` | `sticker`.
  final String type;
  final String text;

  /// The original message was recalled: never leak its body.
  final bool deleted;

  /// Built-in sticker id when the quoted message is a sticker (v3.5.0).
  final String? stickerId;

  bool get isImage => type == 'image';
  bool get isVoice => type == 'voice';
  bool get isSticker => type == 'sticker';
  bool get isText => !isImage && !isVoice && !isSticker;

  /// One-line label used inside the quote strip.
  String get previewText {
    if (deleted) return 'Tin nhắn đã thu hồi';
    if (isImage) return 'Ảnh';
    if (isVoice) return 'Tin nhắn thoại';
    if (isSticker) return 'Nhãn dán';
    if (text.trim().isNotEmpty) return text.trim();
    return 'Tin nhắn';
  }

  static DmReplyPreview? tryParse(dynamic raw) {
    if (raw == null) return null;
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    final senderName = _text(json['senderName']);
    final stickerId = _s(json['stickerId']);
    return DmReplyPreview(
      id: id,
      senderId: _s(json['senderId']),
      senderName: senderName.isEmpty ? null : senderName,
      type: _s(json['type'], 'text'),
      text: _s(json['text']),
      deleted: _b(json['deleted']),
      stickerId: stickerId.isEmpty ? null : stickerId,
    );
  }

  /// Builds the preview for a locally known message (optimistic replies).
  static DmReplyPreview fromMessage(DmMessage message) {
    return DmReplyPreview(
      id: message.id,
      senderId: message.senderId,
      senderName: message.senderName,
      type: message.type,
      text: message.text,
      deleted: message.isDeleted,
      stickerId: message.stickerId,
    );
  }
}

/// One aggregated reaction bucket: `{emoji, count, mine}` (contract §2.1).
class DmReaction {
  const DmReaction({required this.emoji, this.count = 0, this.mine = false});

  final String emoji;
  final int count;

  /// True when the signed-in user reacted with [emoji].
  final bool mine;

  DmReaction copyWith({int? count, bool? mine}) {
    return DmReaction(
      emoji: emoji,
      count: count ?? this.count,
      mine: mine ?? this.mine,
    );
  }

  static DmReaction? tryParse(dynamic raw) {
    final json = _map(raw);
    final emoji = _s(json['emoji']);
    if (emoji.isEmpty) return null;
    return DmReaction(
      emoji: emoji,
      count: _i(json['count']),
      mine: _b(json['mine']),
    );
  }

  static List<DmReaction> listFrom(dynamic raw) {
    final items = <DmReaction>[];
    for (final item in _list(raw)) {
      final reaction = DmReaction.tryParse(item);
      if (reaction != null) items.add(reaction);
    }
    return items;
  }
}

/// The emoji the signed-in user picked on [reactions], if any.
String? dmMyReaction(List<DmReaction> reactions) {
  for (final reaction in reactions) {
    if (reaction.mine) return reaction.emoji;
  }
  return null;
}

/// Optimistically toggles [emoji] for the signed-in user.
///
/// Mirrors the backend rule: at most one reaction per user per message, so
/// picking a different emoji replaces the previous one (contract §2.3).
List<DmReaction> dmToggleReaction(List<DmReaction> current, String emoji) {
  String? mineEmoji;
  for (final reaction in current) {
    if (reaction.mine) {
      mineEmoji = reaction.emoji;
      break;
    }
  }
  final next = <DmReaction>[];
  for (final reaction in current) {
    if (mineEmoji != null && reaction.emoji == mineEmoji) {
      if (reaction.count > 1) {
        next.add(reaction.copyWith(count: reaction.count - 1, mine: false));
      }
      continue;
    }
    next.add(reaction);
  }
  if (mineEmoji == emoji) return next; // tapped my own reaction ⇒ unreact
  final index = next.indexWhere((reaction) => reaction.emoji == emoji);
  if (index >= 0) {
    next[index] = next[index].copyWith(
      count: next[index].count + 1,
      mine: true,
    );
  } else {
    next.add(DmReaction(emoji: emoji, count: 1, mine: true));
  }
  return next;
}

/// Preview of a Community post shared into a DM (`sharedPost`).
class DmSharedPost {
  const DmSharedPost({
    required this.id,
    this.imageUrl,
    this.text = '',
    this.author,
    this.authorName,
  });

  final String id;
  final String? imageUrl;
  final String text;
  final User? author;
  final String? authorName;

  String get displayAuthor {
    final user = author;
    if (user != null && user.displayName.trim().isNotEmpty) {
      return user.displayName.trim();
    }
    if (user != null && user.username.trim().isNotEmpty) {
      return '@${user.username.trim()}';
    }
    final fallback = (authorName ?? '').trim();
    return fallback.isEmpty ? 'Bài viết' : fallback;
  }

  static DmSharedPost? tryParse(dynamic raw) {
    if (raw == null) return null;
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    var imageUrl = _text(json['imageUrl']);
    if (imageUrl.isEmpty && json['imageUrls'] is List) {
      for (final item in json['imageUrls'] as List) {
        if (item is String && item.trim().isNotEmpty) {
          imageUrl = item.trim();
          break;
        }
      }
    }
    final rawAuthor = json['author'];
    final author = rawAuthor is Map ? User.tryParse(rawAuthor) : null;
    final authorName = rawAuthor is String
        ? rawAuthor.trim()
        : _text(json['authorName']);
    final body = _text(json['text']).isNotEmpty
        ? _text(json['text'])
        : _text(json['content']);
    return DmSharedPost(
      id: id,
      imageUrl: imageUrl.isEmpty ? null : imageUrl,
      text: body,
      author: author,
      authorName: authorName.isEmpty ? null : authorName,
    );
  }
}

class DmMessage {
  const DmMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    this.senderName,
    this.senderAvatar,
    this.type = 'text',
    this.text = '',
    this.mediaUrl,
    this.durationMs = 0,
    this.createdAt,
    this.pending = false,
    this.failed = false,
    this.read = false,
    this.replyToId,
    this.replyTo,
    this.forwardedFromId,
    this.deletedAt,
    this.editedAt,
    this.pinned = false,
    this.reactions = const [],
    this.stickerId,
    this.stickerEmoji,
    this.sharedPost,
    this.isEncrypted = false,
    this.encryptionAlgo,
    this.ciphertext,
    this.nonce,
    this.senderPublicKey,
    this.recipientPublicKey,
    this.keyVersion = 1,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String? senderName;
  final String? senderAvatar;

  /// `text` | `image` | `voice`.
  final String type;
  final String text;
  final String? mediaUrl;
  final int durationMs;
  final DateTime? createdAt;

  /// Local-only flags for optimistic messages.
  final bool pending;
  final bool failed;
  final bool read;

  // ---- v2 additive fields (may be null/false/[] on an old backend) ----

  /// Id of the message this one replies to.
  final String? replyToId;

  /// Compact preview of the replied-to message.
  final DmReplyPreview? replyTo;

  /// Id of the source message when this one was forwarded.
  final String? forwardedFromId;

  /// Non-null ⇒ the message was recalled (contract §2.1).
  final DateTime? deletedAt;

  /// Non-null ⇒ the message was edited (contract §2.1).
  final DateTime? editedAt;

  /// Pinned inside the conversation.
  final bool pinned;

  /// Aggregated reactions, empty when nobody reacted.
  final List<DmReaction> reactions;

  /// Built-in sticker id when [type] is `sticker` (v3.5.0).
  final String? stickerId;

  /// Emoji fallback resolved by the server, so a client that lacks the painted
  /// art still renders something meaningful instead of an empty bubble.
  final String? stickerEmoji;

  /// Optional shared Community post preview (`POST /api/v1/posts/:id/share`).
  final DmSharedPost? sharedPost;

  /// v8.1 client-side End-to-End Encryption (X25519 + ChaCha20-Poly1305 AEAD).
  final bool isEncrypted;
  final String? encryptionAlgo;
  final String? ciphertext;
  final String? nonce;
  final String? senderPublicKey;
  final String? recipientPublicKey;
  final int keyVersion;

  bool get isImage => type == 'image';
  bool get isVoice => type == 'voice';
  bool get isSticker => type == 'sticker';
  bool get isText => !isImage && !isVoice && !isSticker;

  /// Recalled message: no body, no media, no actions.
  bool get isDeleted => deletedAt != null;
  bool get isEdited => editedAt != null;
  bool get isForwarded => (forwardedFromId ?? '').isNotEmpty;

  /// True when the signed-in user reacted to this message.
  bool get hasMyReaction => reactions.any((reaction) => reaction.mine);

  DmMessage copyWith({
    String? id,
    String? text,
    String? mediaUrl,
    bool? pending,
    bool? failed,
    bool? read,
    String? type,
    int? durationMs,
    Object? replyToId = _unset,
    Object? replyTo = _unset,
    Object? forwardedFromId = _unset,
    Object? deletedAt = _unset,
    Object? editedAt = _unset,
    bool? pinned,
    List<DmReaction>? reactions,
    Object? stickerId = _unset,
    Object? stickerEmoji = _unset,
    Object? sharedPost = _unset,
    bool? isEncrypted,
    Object? encryptionAlgo = _unset,
    Object? ciphertext = _unset,
    Object? nonce = _unset,
    Object? senderPublicKey = _unset,
    Object? recipientPublicKey = _unset,
    int? keyVersion,
  }) {
    return DmMessage(
      id: id ?? this.id,
      conversationId: conversationId,
      senderId: senderId,
      senderName: senderName,
      senderAvatar: senderAvatar,
      type: type ?? this.type,
      text: text ?? this.text,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      durationMs: durationMs ?? this.durationMs,
      createdAt: createdAt,
      pending: pending ?? this.pending,
      failed: failed ?? this.failed,
      read: read ?? this.read,
      replyToId: identical(replyToId, _unset)
          ? this.replyToId
          : replyToId as String?,
      replyTo: identical(replyTo, _unset)
          ? this.replyTo
          : replyTo as DmReplyPreview?,
      forwardedFromId: identical(forwardedFromId, _unset)
          ? this.forwardedFromId
          : forwardedFromId as String?,
      deletedAt: identical(deletedAt, _unset)
          ? this.deletedAt
          : deletedAt as DateTime?,
      editedAt: identical(editedAt, _unset)
          ? this.editedAt
          : editedAt as DateTime?,
      pinned: pinned ?? this.pinned,
      reactions: reactions ?? this.reactions,
      stickerId: identical(stickerId, _unset)
          ? this.stickerId
          : stickerId as String?,
      stickerEmoji: identical(stickerEmoji, _unset)
          ? this.stickerEmoji
          : stickerEmoji as String?,
      sharedPost: identical(sharedPost, _unset)
          ? this.sharedPost
          : sharedPost as DmSharedPost?,
      isEncrypted: isEncrypted ?? this.isEncrypted,
      encryptionAlgo: identical(encryptionAlgo, _unset)
          ? this.encryptionAlgo
          : encryptionAlgo as String?,
      ciphertext: identical(ciphertext, _unset)
          ? this.ciphertext
          : ciphertext as String?,
      nonce: identical(nonce, _unset) ? this.nonce : nonce as String?,
      senderPublicKey: identical(senderPublicKey, _unset)
          ? this.senderPublicKey
          : senderPublicKey as String?,
      recipientPublicKey: identical(recipientPublicKey, _unset)
          ? this.recipientPublicKey
          : recipientPublicKey as String?,
      keyVersion: keyVersion ?? this.keyVersion,
    );
  }

  static DmMessage? tryParse(dynamic raw) {
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    final sender = _map(json['sender']);
    var deletedAt = _dt(json['deletedAt']);
    // Tolerate a plain `deleted: true` flag from alternative payloads.
    if (deletedAt == null && _b(json['deleted'])) {
      deletedAt =
          _dt(json['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
    }
    final deleted = deletedAt != null;
    var senderName = _text(json['senderName']);
    if (senderName.isEmpty) senderName = _text(sender['displayName']);
    final mediaUrl = _text(json['mediaUrl']);
    final replyToId = _text(json['replyToId']);
    final forwardedFromId = _text(json['forwardedFromId']);
    final stickerId = _text(json['stickerId']);
    final sticker = _map(json['sticker']);
    return DmMessage(
      id: id,
      conversationId: _s(json['conversationId']),
      senderId: _s(json['senderId'], _s(sender['id'])),
      senderName: senderName.isEmpty ? null : senderName,
      senderAvatar: _s(sender['avatarUrl']).isEmpty
          ? null
          : _s(sender['avatarUrl']),
      type: _s(json['type'], 'text'),
      // A recalled message never exposes its body/media (contract §2.1).
      text: deleted ? '' : _s(json['text']),
      mediaUrl: deleted || mediaUrl.isEmpty ? null : mediaUrl,
      durationMs: deleted ? 0 : _i(json['durationMs']),
      createdAt: _dt(json['createdAt']),
      replyToId: replyToId.isEmpty ? null : replyToId,
      replyTo: DmReplyPreview.tryParse(json['replyTo']),
      forwardedFromId: forwardedFromId.isEmpty ? null : forwardedFromId,
      deletedAt: deletedAt,
      editedAt: _dt(json['editedAt']),
      pinned: _b(json['pinned']),
      reactions: deleted ? const [] : DmReaction.listFrom(json['reactions']),
      stickerId: deleted || stickerId.isEmpty ? null : stickerId,
      stickerEmoji: deleted
          ? null
          : (_text(sticker['emoji']).isEmpty
                ? null
                : _text(sticker['emoji'])),
      sharedPost: deleted ? null : DmSharedPost.tryParse(json['sharedPost']),
      isEncrypted: deleted ? false : _b(json['isEncrypted']),
      encryptionAlgo: deleted || _text(json['encryptionAlgo']).isEmpty
          ? null
          : _text(json['encryptionAlgo']),
      ciphertext: deleted || _text(json['ciphertext']).isEmpty
          ? null
          : _text(json['ciphertext']),
      nonce: deleted || _text(json['nonce']).isEmpty
          ? null
          : _text(json['nonce']),
      senderPublicKey: deleted || _text(json['senderPublicKey']).isEmpty
          ? null
          : _text(json['senderPublicKey']),
      recipientPublicKey: deleted || _text(json['recipientPublicKey']).isEmpty
          ? null
          : _text(json['recipientPublicKey']),
      keyVersion: _i(json['keyVersion'], 1),
    );
  }

  /// Whether the signed-in user may edit this message (contract §2.4).
  static bool canEdit(DmMessage message, String myId, {DateTime? now}) {
    if (myId.isEmpty || message.senderId != myId) return false;
    if (message.isDeleted || !message.isText || message.pending) return false;
    final createdAt = message.createdAt;
    if (createdAt == null) return true; // let the server arbitrate
    return (now ?? DateTime.now()).difference(createdAt) < kDmEditWindow;
  }

  /// Whether the signed-in user may recall this message (contract §2.5).
  static bool canUnsend(DmMessage message, String myId, {DateTime? now}) {
    if (myId.isEmpty || message.senderId != myId) return false;
    if (message.isDeleted || message.pending) return false;
    final createdAt = message.createdAt;
    if (createdAt == null) return true; // let the server arbitrate
    return (now ?? DateTime.now()).difference(createdAt) < kDmUnsendWindow;
  }
}

class DmConversation {
  const DmConversation({
    required this.id,
    this.otherUser,
    this.lastMessage,
    this.unreadCount = 0,
    this.lastActivityAt,
    this.createdAt,
    this.participants = const [],
    this.kind = 'direct',
    this.groupTitle,
    this.groupAvatarUrl,
    this.memberCount = 0,
    this.myRole = 'member',
    this.peerLastReadMessageId,
  });

  final String id;
  final User? otherUser;
  final DmMessage? lastMessage;
  final int unreadCount;
  final DateTime? lastActivityAt;
  final DateTime? createdAt;
  final List<User> participants;

  // ---- v2 additive fields: group support (contract §3.1) ----

  /// `direct` | `group`.
  final String kind;

  /// Group name; `null` for 1:1 conversations.
  final String? groupTitle;

  /// Group avatar; `null` for 1:1 conversations.
  final String? groupAvatarUrl;

  final int memberCount;

  /// `owner` | `admin` | `member`.
  final String myRole;

  /// Peer's last read message id in 1:1 chats for initial double-tick hydration.
  final String? peerLastReadMessageId;

  bool get isGroup => kind == 'group';

  DmConversation copyWith({
    User? otherUser,
    DmMessage? lastMessage,
    int? unreadCount,
    DateTime? lastActivityAt,
    String? peerLastReadMessageId,
  }) {
    return DmConversation(
      id: id,
      otherUser: otherUser ?? this.otherUser,
      lastMessage: lastMessage ?? this.lastMessage,
      unreadCount: unreadCount ?? this.unreadCount,
      lastActivityAt: lastActivityAt ?? this.lastActivityAt,
      createdAt: createdAt,
      participants: participants,
      kind: kind,
      groupTitle: groupTitle,
      groupAvatarUrl: groupAvatarUrl,
      memberCount: memberCount,
      myRole: myRole,
      peerLastReadMessageId:
          peerLastReadMessageId ?? this.peerLastReadMessageId,
    );
  }

  String get title {
    final group = groupTitle?.trim() ?? '';
    if (group.isNotEmpty) return group;
    return otherUser?.displayName ?? 'Người dùng';
  }

  /// Avatar shown in the chat header (group avatar for groups).
  String? get avatarUrl => otherUser?.avatarUrl ?? groupAvatarUrl;

  /// Initials fallback for the header avatar.
  String get initials {
    if (!isGroup && otherUser != null) return otherUser!.initials;
    final source = groupTitle?.trim() ?? '';
    if (source.isEmpty) return otherUser?.initials ?? '?';
    final words = source
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final word = words.first;
      return (word.length <= 2 ? word : word.substring(0, 1)).toUpperCase();
    }
    return '${words.first.substring(0, 1)}${words.last.substring(0, 1)}'
        .toUpperCase();
  }

  static DmConversation parse(Map<String, dynamic> json, {String? myId}) {
    final participants = <User>[
      for (final raw
          in (json['participants'] is List
              ? json['participants'] as List
              : const []))
        if (User.tryParse(raw) != null) User.tryParse(raw)!,
    ];
    var other = User.tryParse(json['otherUser']);
    if (other == null && myId != null) {
      for (final user in participants) {
        if (user.id != myId) {
          other = user;
          break;
        }
      }
    }
    final title = _text(json['title']);
    final avatarUrl = _text(json['avatarUrl']);
    final peerLastRead = _text(json['peerLastReadMessageId']);
    return DmConversation(
      id: _s(json['id']),
      otherUser: other,
      lastMessage: DmMessage.tryParse(json['lastMessage']),
      unreadCount: _i(json['unreadCount']),
      lastActivityAt: _dt(json['lastActivityAt']),
      createdAt: _dt(json['createdAt']),
      participants: participants,
      kind: _s(json['kind'], 'direct'),
      groupTitle: title.isEmpty ? null : title,
      groupAvatarUrl: avatarUrl.isEmpty ? null : avatarUrl,
      memberCount: _i(json['memberCount'], participants.length),
      myRole: _s(json['myRole'], 'member'),
      peerLastReadMessageId: peerLastRead.isEmpty ? null : peerLastRead,
    );
  }
}

/// “Ảnh” / “Tin nhắn thoại · 0:07” / “Nhãn dán” / the text itself.
String dmPreview(DmMessage? message) {
  if (message == null) return 'Bắt đầu cuộc trò chuyện';
  if (message.isDeleted) return 'Tin nhắn đã thu hồi';
  if (message.isImage) return 'Ảnh';
  if (message.isVoice) {
    return 'Tin nhắn thoại · ${dmDuration(message.durationMs)}';
  }
  if (message.isSticker) {
    final emoji = (message.stickerEmoji ?? '').trim();
    if (emoji.isNotEmpty) return 'Nhãn dán $emoji';
    final sid = (message.stickerId ?? '').trim();
    if (sid.startsWith('nv_')) return 'Biểu cảm nhân vật';
    return 'Nhãn dán';
  }
  if (message.sharedPost != null) return 'Đã chia sẻ một bài viết';
  if (message.text.isNotEmpty) return message.text;
  if (message.isEncrypted) return '🔒 Tin nhắn mã hóa đầu cuối';
  return 'Tin nhắn';
}

/// `0:07` / `1:24`.
String dmDuration(int durationMs) {
  final total = (durationMs / 1000).round().clamp(0, 60 * 60);
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// “Hôm nay” / “Hôm qua” / `12/10/2026`.
String dmDayLabel(DateTime? time) {
  if (time == null) return '';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Hôm nay';
  if (diff == 1) return 'Hôm qua';
  final d = time.day.toString().padLeft(2, '0');
  final m = time.month.toString().padLeft(2, '0');
  return '$d/$m/${time.year}';
}

bool dmSameDay(DateTime? a, DateTime? b) {
  if (a == null || b == null) return false;
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// User-facing copy for the DM error codes from the contract.
String dmErrorText(String code, String fallback) {
  switch (code) {
    case 'MESSAGE_BLOCKED':
      return 'Người này chỉ nhận tin nhắn từ người họ cho phép.';
    case 'BLOCKED':
      return 'Không thể nhắn tin vì một trong hai người đã chặn.';
    case 'FORBIDDEN':
      return 'Bạn không có quyền nhắn tin trong cuộc trò chuyện này.';
    case 'NOT_FOUND':
      return 'Cuộc trò chuyện không còn tồn tại.';
    case 'VALIDATION_ERROR':
      return 'Tin nhắn không hợp lệ. Vui lòng thử lại.';
    case 'NOT_MESSAGE_OWNER':
      return 'Bạn chỉ có thể sửa hoặc thu hồi tin nhắn của mình.';
    case 'MESSAGE_NOT_FOUND':
      return 'Tin nhắn không còn tồn tại.';
    case 'EDIT_WINDOW_EXPIRED':
      return 'Đã quá 15 phút nên không thể sửa tin nhắn này.';
    case 'UNSEND_WINDOW_EXPIRED':
      return 'Đã quá 24 giờ nên không thể thu hồi tin nhắn này.';
    case 'NOT_PARTICIPANT':
      return 'Bạn không phải thành viên của cuộc trò chuyện này.';
    case 'RATE_LIMITED':
      return 'Bạn thao tác quá nhanh, vui lòng thử lại sau ít giây.';
    case 'EMOJI_INVALID':
      return 'Cảm xúc này không được hỗ trợ.';
    default:
      return fallback;
  }
}

// ============================================================================
// v3.5.0 — stickers
// ============================================================================

/// One built-in sticker from `GET /stickers` (v3.5.0 R1).
///
/// Stickers are bundled art keyed by id, never uploaded media: a sticker
/// message is `{ type: 'sticker', stickerId }`, so it costs a few bytes instead
/// of a multi-megabyte image upload.
class DmSticker {
  const DmSticker({
    required this.id,
    required this.name,
    required this.emoji,
    this.pack = 'cam_xuc',
    this.size = 160,
  });

  final String id;
  final String name;

  /// Emoji fallback for clients that cannot render the painted art.
  final String emoji;
  final String pack;
  final int size;

  static DmSticker? tryParse(dynamic raw) {
    if (raw == null) return null;
    final json = _map(raw);
    final id = _s(json['id']);
    if (id.isEmpty) return null;
    return DmSticker(
      id: id,
      name: _s(json['name'], id),
      emoji: _s(json['emoji'], '🙂'),
      pack: _s(json['pack'], 'cam_xuc'),
      size: _i(json['size'], 160),
    );
  }

  static List<DmSticker> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    final out = <DmSticker>[];
    for (final item in raw) {
      final sticker = tryParse(item);
      if (sticker != null) out.add(sticker);
    }
    return out;
  }
}

/// A picker tab: one sticker pack plus its items.
class DmStickerPack {
  const DmStickerPack({required this.pack, required this.items});

  final String pack;
  final List<DmSticker> items;

  /// Vietnamese label for the pack tab.
  String get label {
    switch (pack) {
      case 'nhan_vat':
        return 'Nhân vật';
      case 'cam_xuc':
        return 'Cảm xúc';
      case 'dang_yeu':
        return 'Đáng yêu';
      case 'phong_cach':
        return 'Phong cách';
      default:
        return pack;
    }
  }

  static List<DmStickerPack> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    final out = <DmStickerPack>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final json = item.map((key, value) => MapEntry('$key', value));
      final pack = _s(json['pack']);
      final items = DmSticker.listFrom(json['items']);
      if (pack.isEmpty || items.isEmpty) continue;
      out.add(DmStickerPack(pack: pack, items: items));
    }
    return out;
  }
}
