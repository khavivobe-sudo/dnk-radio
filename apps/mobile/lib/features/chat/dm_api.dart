import 'dart:convert';
import 'dart:typed_data';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import 'dm_models.dart';

/// REST surface for direct messages (contract `03-docs/API_DM_V2.md`).
///
/// Uses [ApiClient.raw] so the new DM endpoints stay feature-local; every call
/// throws [ApiException] which the screens translate with [dmErrorText].
class DmApi {
  const DmApi(this.api);

  final ApiClient api;

  /// Extracts `{ message: DmMessageDto }` from a v2 operation response.
  static DmMessage _messageFrom(Json json) {
    final message = DmMessage.tryParse(json['message']);
    if (message == null) {
      throw StateError('Malformed DM message response');
    }
    return message;
  }

  Future<List<DmConversation>> conversations({String? myId}) async {
    final json = await api.raw('GET', '/api/v1/conversations');
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          DmConversation.parse(
            item.map((key, value) => MapEntry('$key', value)),
            myId: myId,
          ),
    ];
  }

  Future<({DmConversation conversation, bool created})> getOrCreate(
    String userId,
  ) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations',
      body: {'userId': userId},
    );
    final raw = json['conversation'];
    final map = raw is Map
        ? raw.map((key, value) => MapEntry('$key', value))
        : <String, dynamic>{};
    return (
      conversation: DmConversation.parse(map),
      created: json['created'] == true,
    );
  }

  Future<DmConversation> conversation(
    String conversationId, {
    String? myId,
  }) async {
    final json = await api.raw('GET', '/api/v1/conversations/$conversationId');
    final raw = json['conversation'];
    final map = raw is Map
        ? raw.map((key, value) => MapEntry('$key', value))
        : <String, dynamic>{};
    return DmConversation.parse(map, myId: myId);
  }

  // ------------------------------------------------------- group management

  static DmConversation _conversationFrom(Json json, {String? myId}) {
    final raw = json['conversation'];
    final map = raw is Map
        ? raw.map((key, value) => MapEntry('$key', value))
        : <String, dynamic>{};
    return DmConversation.parse(map, myId: myId);
  }

  /// `POST /api/v1/conversations/groups`
  Future<DmConversation> createGroup({
    required String title,
    required List<String> participantIds,
    String? avatarUrl,
    String? myId,
  }) async {
    final trimmedAvatar = avatarUrl != null && avatarUrl.trim().isNotEmpty
        ? avatarUrl.trim()
        : null;
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/groups',
      body: <String, dynamic>{
        'title': title.trim(),
        'participantIds': participantIds,
        'avatarUrl': ?trimmedAvatar,
      },
    );
    return _conversationFrom(json, myId: myId);
  }

  /// `PATCH /api/v1/conversations/:id`
  Future<DmConversation> updateGroup(
    String conversationId, {
    String? title,
    String? avatarUrl,
    String? myId,
  }) async {
    final trimmedTitle = title != null && title.trim().isNotEmpty
        ? title.trim()
        : null;
    final trimmedAvatar = avatarUrl != null && avatarUrl.trim().isNotEmpty
        ? avatarUrl.trim()
        : null;
    final json = await api.raw(
      'PATCH',
      '/api/v1/conversations/$conversationId',
      body: <String, dynamic>{
        'title': ?trimmedTitle,
        'avatarUrl': ?trimmedAvatar,
      },
    );
    return _conversationFrom(json, myId: myId);
  }

  /// `POST /api/v1/conversations/:id/members`
  Future<DmConversation> addGroupMembers(
    String conversationId,
    List<String> userIds, {
    String? myId,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/$conversationId/members',
      body: <String, dynamic>{'userIds': userIds},
    );
    return _conversationFrom(json, myId: myId);
  }

  /// `DELETE /api/v1/conversations/:id/members/:userId`
  Future<DmConversation> removeGroupMember(
    String conversationId,
    String userId, {
    String? myId,
  }) async {
    final json = await api.raw(
      'DELETE',
      '/api/v1/conversations/$conversationId/members/$userId',
    );
    return _conversationFrom(json, myId: myId);
  }

  Future<({List<DmMessage> items, String? nextCursor})> messages(
    String conversationId, {
    String? cursor,
    int limit = 30,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/conversations/$conversationId/messages',
      query: {'limit': limit, 'cursor': ?cursor},
    );
    final raw = json['items'];
    return (
      items: [
        if (raw is List)
          for (final item in raw)
            if (DmMessage.tryParse(item) != null) DmMessage.tryParse(item)!,
      ],
      nextCursor: json['nextCursor'] is String
          ? json['nextCursor'] as String
          : null,
    );
  }

  Future<DmMessage> send(
    String conversationId, {
    required String type,
    String? text,
    String? mediaUrl,
    int durationMs = 0,
    String? replyToId,
    String? forwardFromId,
    bool isEncrypted = false,
    String? encryptionAlgo,
    String? ciphertext,
    String? nonce,
    String? senderPublicKey,
    String? recipientPublicKey,
    int? keyVersion,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/$conversationId/messages',
      body: {
        'type': type,
        if (!isEncrypted) 'text': ?text,
        'mediaUrl': ?mediaUrl,
        if (type == 'voice') 'durationMs': durationMs,
        'replyToId': ?replyToId,
        'forwardFromId': ?forwardFromId,
        if (isEncrypted) ...{
          'isEncrypted': true,
          'encryptionAlgo': ?encryptionAlgo,
          'ciphertext': ?ciphertext,
          'nonce': ?nonce,
          'senderPublicKey': ?senderPublicKey,
          'recipientPublicKey': ?recipientPublicKey,
          'keyVersion': ?keyVersion,
        },
      },
    );
    return _messageFrom(json);
  }

  Future<void> markRead(String conversationId, {String? messageId}) async {
    await api.raw(
      'PATCH',
      '/api/v1/conversations/$conversationId/read',
      body: {'messageId': ?messageId},
    );
  }

  // ---------------------------------------------------------------- v2 (§2)

  /// `POST /conversations/:id/messages/:messageId/reactions` (contract §2.3).
  Future<DmMessage> react(
    String conversationId,
    String messageId,
    String emoji,
  ) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/$conversationId/messages/$messageId/reactions',
      body: {'emoji': emoji},
    );
    return _messageFrom(json);
  }

  /// `DELETE /conversations/:id/messages/:messageId/reactions?emoji=`
  ///
  /// Passing `null` clears every reaction of mine on that message.
  Future<DmMessage> unreact(
    String conversationId,
    String messageId, {
    String? emoji,
  }) async {
    final json = await api.raw(
      'DELETE',
      '/api/v1/conversations/$conversationId/messages/$messageId/reactions',
      query: {'emoji': ?emoji},
    );
    return _messageFrom(json);
  }

  /// `PATCH /conversations/:id/messages/:messageId` — edit own text or E2EE ciphertext (§2.4).
  Future<DmMessage> editMessage(
    String conversationId,
    String messageId,
    String text, {
    bool isEncrypted = false,
    String? encryptionAlgo,
    String? ciphertext,
    String? nonce,
    String? senderPublicKey,
    String? recipientPublicKey,
  }) async {
    final json = await api.raw(
      'PATCH',
      '/api/v1/conversations/$conversationId/messages/$messageId',
      body: isEncrypted
          ? {
              'text': '',
              'isEncrypted': true,
              'encryptionAlgo': ?encryptionAlgo,
              'ciphertext': ?ciphertext,
              'nonce': ?nonce,
              'senderPublicKey': ?senderPublicKey,
              'recipientPublicKey': ?recipientPublicKey,
            }
          : {'text': text},
    );
    return _messageFrom(json);
  }

  /// `DELETE /conversations/:id/messages/:messageId` — recall own (§2.5).
  Future<DmMessage> unsendMessage(
    String conversationId,
    String messageId,
  ) async {
    final json = await api.raw(
      'DELETE',
      '/api/v1/conversations/$conversationId/messages/$messageId',
    );
    return _messageFrom(json);
  }

  /// `POST /conversations/:id/messages/:messageId/pin` (contract §2.6).
  Future<DmMessage> pin(String conversationId, String messageId) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/$conversationId/messages/$messageId/pin',
    );
    return _messageFrom(json);
  }

  /// `DELETE /conversations/:id/messages/:messageId/pin` (contract §2.6).
  Future<DmMessage> unpin(String conversationId, String messageId) async {
    final json = await api.raw(
      'DELETE',
      '/api/v1/conversations/$conversationId/messages/$messageId/pin',
    );
    return _messageFrom(json);
  }

  /// `GET /conversations/:id/pins` — newest-pinned first, max 20 (§2.6).
  Future<List<DmMessage>> pins(String conversationId) async {
    final json = await api.raw(
      'GET',
      '/api/v1/conversations/$conversationId/pins',
    );
    final raw = json['items'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (DmMessage.tryParse(item) != null) DmMessage.tryParse(item)!,
    ];
  }

  /// `GET /conversations/search?q=` (contract §2.7).
  ///
  /// Returns the conversations that matched, each with up to 5 messages.
  Future<List<({DmConversation conversation, List<DmMessage> messages})>>
  searchMessages(String query, {String? myId}) async {
    final json = await api.raw(
      'GET',
      '/api/v1/conversations/search',
      query: {'q': query},
    );
    final raw = json['items'];
    if (raw is! List) return const [];
    final results =
        <({DmConversation conversation, List<DmMessage> messages})>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = item.map((key, value) => MapEntry('$key', value));
      final rawConversation = map['conversation'];
      if (rawConversation is! Map) continue;
      final conversation = DmConversation.parse(
        rawConversation.map((key, value) => MapEntry('$key', value)),
        myId: myId,
      );
      final messages = <DmMessage>[];
      final rawMessages = map['messages'];
      if (rawMessages is List) {
        for (final rawMessage in rawMessages) {
          final message = DmMessage.tryParse(rawMessage);
          if (message != null) messages.add(message);
        }
      }
      results.add((conversation: conversation, messages: messages));
    }
    return results;
  }

  // ------------------------------------------------------- v3.5.0 (R1) ----

  /// `GET /conversations/:id/search?q=` — search inside one conversation.
  ///
  /// Newest-first with the same cursor shape as [messages], so the caller can
  /// page through hits exactly like history.
  Future<({List<DmMessage> items, String? nextCursor, int total})>
  searchInConversation(
    String conversationId, {
    required String query,
    String? cursor,
    int limit = 20,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/conversations/$conversationId/search',
      query: {'q': query, 'limit': limit, 'cursor': ?cursor},
    );
    final raw = json['items'];
    final items = <DmMessage>[];
    if (raw is List) {
      for (final item in raw) {
        final message = DmMessage.tryParse(item);
        if (message != null) items.add(message);
      }
    }
    return (
      items: items,
      nextCursor: json['nextCursor'] is String
          ? json['nextCursor'] as String
          : null,
      total: json['total'] is num ? (json['total'] as num).toInt() : items.length,
    );
  }

  /// `GET /messages/search?q=` — search every conversation the user is in.
  Future<({List<({DmMessage message, DmConversation conversation})> items, String? nextCursor})>
  searchAllMessages(
    String query, {
    String? cursor,
    int limit = 20,
    String? myId,
  }) async {
    final json = await api.raw(
      'GET',
      '/api/v1/messages/search',
      query: {'q': query, 'limit': limit, 'cursor': ?cursor},
    );
    final raw = json['items'];
    final items = <({DmMessage message, DmConversation conversation})>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final map = item.map((key, value) => MapEntry('$key', value));
        final message = DmMessage.tryParse(map['message']);
        final rawConversation = map['conversation'];
        if (message == null || rawConversation is! Map) continue;
        items.add((
          message: message,
          conversation: DmConversation.parse(
            rawConversation.map((key, value) => MapEntry('$key', value)),
            myId: myId,
          ),
        ));
      }
    }
    return (
      items: items,
      nextCursor: json['nextCursor'] is String
          ? json['nextCursor'] as String
          : null,
    );
  }

  /// `POST /conversations/:id/messages/forward` — batch forward (v3.5.0).
  ///
  /// Copies [messageIds] from [sourceConversationId] into every target thread.
  /// Returns one result row per target so the sheet can report failures
  /// per-conversation instead of failing the whole action.
  Future<({
    bool ok,
    int totalCreated,
    List<({String conversationId, bool ok, int saved, String? error})> results,
  })>
  forwardMessages(
    String sourceConversationId, {
    required List<String> messageIds,
    required List<String> targetConversationIds,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/$sourceConversationId/messages/forward',
      body: {
        'messageIds': messageIds,
        'targetConversationIds': targetConversationIds,
      },
    );
    final raw = json['results'];
    final results =
        <({String conversationId, bool ok, int saved, String? error})>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final map = item.map((key, value) => MapEntry('$key', value));
        final conversationId = map['conversationId'];
        if (conversationId is! String) continue;
        final messages = map['messages'];
        results.add((
          conversationId: conversationId,
          ok: map['ok'] == true,
          saved: messages is List ? messages.length : 0,
          error: map['error'] is String ? map['error'] as String : null,
        ));
      }
    }
    return (
      ok: json['ok'] == true,
      totalCreated: json['totalCreated'] is num
          ? (json['totalCreated'] as num).toInt()
          : results.fold<int>(0, (sum, item) => sum + item.saved),
      results: results,
    );
  }

  /// `POST /messages/:messageId/reaction` — react without knowing the thread.
  Future<DmMessage> reactById(String messageId, String emoji) async {
    final json = await api.raw(
      'POST',
      '/api/v1/messages/$messageId/reaction',
      body: {'emoji': emoji},
    );
    return _messageFrom(json);
  }

  /// `DELETE /messages/:messageId/reaction?emoji=` — clear my reaction.
  Future<DmMessage> unreactById(String messageId, {String? emoji}) async {
    final json = await api.raw(
      'DELETE',
      '/api/v1/messages/$messageId/reaction',
      query: {'emoji': ?emoji},
    );
    return _messageFrom(json);
  }

  /// `GET /stickers` — built-in sticker catalog, grouped by pack.
  Future<List<DmStickerPack>> stickerPacks() async {
    final json = await api.raw('GET', '/api/v1/stickers');
    return DmStickerPack.listFrom(json['packs']);
  }

  /// Sends a built-in sticker as a real message (no upload involved).
  Future<DmMessage> sendSticker(
    String conversationId, {
    required String stickerId,
    String? replyToId,
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/conversations/$conversationId/messages',
      body: {
        'type': 'sticker',
        'stickerId': stickerId,
        'replyToId': ?replyToId,
      },
    );
    return _messageFrom(json);
  }

  /// Uploads a DM image/voice blob through the shared `/media` pipeline and
  /// returns the absolute-or-relative `url` to send inside a message.
  Future<String> uploadMedia({
    required Uint8List bytes,
    required String mimeType,
    String purpose = 'dm',
  }) async {
    final json = await api.raw(
      'POST',
      '/api/v1/media',
      body: {
        'dataBase64': base64Encode(bytes),
        'mimeType': mimeType,
        'purpose': purpose,
      },
    );
    final url = json['url'];
    if (url is String && url.isNotEmpty) return url;
    throw StateError('Malformed media response');
  }

  /// Parses a `User` defensively (used by entries that only have a preview).
  static User? user(dynamic raw) => User.tryParse(raw);
}
