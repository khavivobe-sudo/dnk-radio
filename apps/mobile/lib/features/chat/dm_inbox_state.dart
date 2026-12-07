import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../../core/api/socket_client.dart';
import 'dm_api.dart';
import 'dm_models.dart';

/// Session-wide DM inbox state.
///
/// Keeps the conversation list + unread counters live from the `dm:new` socket
/// event, shows a soft in-app toast for messages that arrive while the user is
/// not inside that conversation, and is shared by the inbox, the profile badge
/// and the drawer entry.
class DmInboxState extends ChangeNotifier {
  DmInboxState._(this.api, this.socket, this.myId) {
    _bind();
  }

  static DmInboxState? _instance;
  static DmInboxState? get instance => _instance;

  static DmInboxState ensure({
    required ApiClient api,
    required SocketClient socket,
    required String? myId,
  }) {
    final current = _instance;
    if (current != null &&
        identical(current.api, api) &&
        current.myId == myId) {
      return current;
    }
    current?._unbind();
    final created = DmInboxState._(api, socket, myId);
    _instance = created;
    unawaited(created.refresh(silent: true));
    return created;
  }

  /// Clears the singleton inbox cache on logout or account switch so no
  /// previous-user conversations or unread badges linger in memory.
  static void reset() {
    final current = _instance;
    _instance = null;
    if (current == null || current._disposed) return;
    current._unbind();
    current.activeConversationId = null;
    current._conversations = const [];
    current._loading = false;
    current._error = null;
    current.notifyListeners();
  }

  final ApiClient api;
  final SocketClient socket;
  final String? myId;

  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];
  List<DmConversation> _conversations = const [];
  bool _loading = true;
  Object? _error;
  bool _disposed = false;

  /// Conversation currently on screen (suppresses toasts + unread bumps).
  String? activeConversationId;

  /// Conversations where the other party is currently typing (`dm:typing`).
  final Map<String, Timer> _typingTimers = <String, Timer>{};

  bool isTyping(String conversationId) =>
      _typingTimers.containsKey(conversationId);

  List<DmConversation> get conversations => _conversations;
  bool get loading => _loading;
  Object? get error => _error;
  int get unreadTotal => _conversations.fold(
    0,
    (sum, conversation) => sum + conversation.unreadCount,
  );

  void _bind() {
    _subs.add(socket.onMap('dm:new').listen(_onNewMessage));
    _subs.add(socket.onMap('dm:typing').listen(_onTyping));
    _subs.add(socket.onMap('dm:read').listen(_onRead));
    _subs.add(socket.onMap('conversation:update').listen(_onConversationUpdate));
    _subs.add(socket.onMap('dm:update').listen(_onMessageUpdated));
  }

  /// Multi-device read sync: when the signed-in user reads a conversation on
  /// another device, immediately clear the unread badge here too.
  void _onRead(Map<String, dynamic> payload) {
    if (_disposed) return;
    final conversationId = payload['conversationId'] is String
        ? payload['conversationId'] as String
        : '';
    final readerId = payload['userId'] is String
        ? payload['userId'] as String
        : '';
    if (conversationId.isEmpty) return;
    if (myId != null && myId!.isNotEmpty && readerId == myId) {
      markConversationRead(conversationId);
    }
  }

  /// A message was edited / unsent. When it is unsent, the inbox preview and the
  /// unread badge must not keep counting it, so re-read the (cheap) server truth.
  void _onMessageUpdated(Map<String, dynamic> payload) {
    if (_disposed) return;
    final message = DmMessage.tryParse(payload['message']);
    if (message == null || !message.isDeleted) return;
    unawaited(refresh(silent: true));
  }

  void _onConversationUpdate(Map<String, dynamic> payload) {
    if (_disposed) return;
    final raw = payload['conversation'];
    final map = raw is Map
        ? raw.map((key, value) => MapEntry('$key', value))
        : payload;
    if (map['id'] is! String || (map['id'] as String).isEmpty) return;
    final incoming = DmConversation.parse(map, myId: myId);
    if (incoming.id.isEmpty) return;
    if (incoming.isGroup &&
        myId != null &&
        myId!.isNotEmpty &&
        incoming.participants.isNotEmpty &&
        !incoming.participants.any((user) => user.id == myId)) {
      removeConversation(incoming.id);
      return;
    }
    applyConversationUpdate(incoming);
  }

  /// Merges a fresh conversation DTO (from REST or `conversation:update`) into
  /// the live list while preserving existing `lastMessage` and `unreadCount`.
  void applyConversationUpdate(DmConversation incoming) {
    if (_disposed || incoming.id.isEmpty) return;
    final index = _conversations.indexWhere((item) => item.id == incoming.id);
    if (index < 0) {
      _conversations = [incoming, ..._conversations];
      notifyListeners();
      return;
    }
    final existing = _conversations[index];
    final merged = DmConversation(
      id: existing.id,
      otherUser: incoming.otherUser ?? existing.otherUser,
      lastMessage: incoming.lastMessage ?? existing.lastMessage,
      unreadCount: existing.unreadCount,
      lastActivityAt: incoming.lastActivityAt ?? existing.lastActivityAt,
      createdAt: incoming.createdAt ?? existing.createdAt,
      participants: incoming.participants.isNotEmpty
          ? incoming.participants
          : existing.participants,
      kind: incoming.kind,
      groupTitle: incoming.groupTitle ?? existing.groupTitle,
      groupAvatarUrl: incoming.groupAvatarUrl ?? existing.groupAvatarUrl,
      memberCount: incoming.memberCount > 0
          ? incoming.memberCount
          : existing.memberCount,
      myRole: incoming.myRole,
    );
    final next = [..._conversations];
    next[index] = merged;
    _conversations = next;
    notifyListeners();
  }

  /// Removes a conversation locally (e.g. after leaving a group).
  void removeConversation(String conversationId) {
    if (_disposed) return;
    final before = _conversations.length;
    final next = _conversations
        .where((item) => item.id != conversationId)
        .toList();
    if (next.length == before) return;
    _conversations = next;
    notifyListeners();
  }

  void _onTyping(Map<String, dynamic> payload) {
    if (_disposed) return;
    final conversationId = payload['conversationId'] is String
        ? payload['conversationId'] as String
        : '';
    final senderId = payload['userId'] is String ? payload['userId'] as String : '';
    if (conversationId.isEmpty || senderId == myId) return;
    final typing = payload['isTyping'] == true;
    _typingTimers.remove(conversationId)?.cancel();
    if (typing) {
      _typingTimers[conversationId] = Timer(const Duration(seconds: 4), () {
        _typingTimers.remove(conversationId);
        if (!_disposed) notifyListeners();
      });
    }
    notifyListeners();
  }

  void _onNewMessage(Map<String, dynamic> payload) {
    if (_disposed) return;
    final message = DmMessage.tryParse(payload['message']);
    final conversationId = payload['conversationId'] is String
        ? payload['conversationId'] as String
        : message?.conversationId ?? '';
    if (message == null || conversationId.isEmpty) return;

    final index = _conversations.indexWhere(
      (item) => item.id == conversationId,
    );
    final fromMe = message.senderId == myId;
    final isActive = activeConversationId == conversationId;
    if (index < 0) {
      // A brand-new conversation: fetch the row (cheap) then re-notify.
      unawaited(refresh(silent: true));
    } else {
      final conversation = _conversations[index];
      final updated = conversation.copyWith(
        lastMessage: message,
        lastActivityAt: DateTime.now(),
        unreadCount: fromMe || isActive ? 0 : conversation.unreadCount + 1,
      );
      final next = [..._conversations];
      next.removeAt(index);
      next.insert(0, updated);
      _conversations = next;
      notifyListeners();
    }
    // 0-delay interactive top banner + OS outside-app notification + Zalo quick bar
    // are handled centrally by `RealtimeNotificationService` listening on `dm:new`.
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed) return;
    if (!silent) {
      _loading = true;
      _error = null;
      notifyListeners();
    }
    try {
      final conversations = await DmApi(api).conversations(myId: myId);
      if (_disposed) return;
      _conversations = conversations;
      _loading = false;
      _error = null;
      notifyListeners();
    } catch (error) {
      if (_disposed) return;
      _loading = false;
      _error = error;
      notifyListeners();
    }
  }

  /// Optimistically clears a conversation's unread pill.
  void markConversationRead(String conversationId) {
    final index = _conversations.indexWhere(
      (item) => item.id == conversationId,
    );
    if (index < 0 || _conversations[index].unreadCount == 0) return;
    final next = [..._conversations];
    next[index] = next[index].copyWith(unreadCount: 0);
    _conversations = next;
    notifyListeners();
  }

  /// Applies a locally-sent/received message to the list order (used by the
  /// chat screen so the inbox preview is instant even before refresh).
  void bumpConversation(String conversationId, DmMessage message) {
    final index = _conversations.indexWhere(
      (item) => item.id == conversationId,
    );
    if (index < 0) return;
    final next = [..._conversations];
    final conversation = next.removeAt(index);
    next.insert(
      0,
      conversation.copyWith(
        lastMessage: message,
        lastActivityAt: DateTime.now(),
      ),
    );
    _conversations = next;
    notifyListeners();
  }

  void setActiveConversation(String? conversationId) {
    activeConversationId = conversationId;
    if (conversationId != null) markConversationRead(conversationId);
  }

  void _unbind() {
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    _typingTimers.clear();
    for (final subscription in _subs) {
      unawaited(subscription.cancel());
    }
    _subs.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _unbind();
    if (identical(_instance, this)) _instance = null;
    super.dispose();
  }
}
