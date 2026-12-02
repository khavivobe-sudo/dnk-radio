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
