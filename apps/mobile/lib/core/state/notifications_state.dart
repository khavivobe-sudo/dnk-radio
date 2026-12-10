import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/socket_client.dart';
import '../models/models.dart';
import '../services/realtime_notification_service.dart';
import 'notification_mapper.dart';
import 'session_cleanup.dart';

/// Session-wide, realtime notification inbox.
///
/// One instance is shared by the Home bell and the Notifications screen so the
/// unread badge and the list can never disagree:
///  * subscribes to `notification:new` and prepends defensively through
///    [mapSocketNotification] (payload-shape tolerant);
///  * keeps [unread] in sync for the app-bar bell dot;
///  * refreshes on socket reconnect and when the app comes back to foreground.
class NotificationsState extends ChangeNotifier with WidgetsBindingObserver {
  NotificationsState._(this.api, this.socket)
    : _sessionToken = api.accessToken {
    _bind();
  }

  static NotificationsState? _instance;

  /// The current shared inbox, if Home or Notifications has been built yet.
  static NotificationsState? get instance => _instance;

  /// Returns the shared inbox, creating (and auto-refreshing) it on first use.
  /// Recreates it when the session (access token) changed so one account never
  /// sees the previous account's inbox.
  static NotificationsState ensure({
    required ApiClient api,
    required SocketClient socket,
  }) {
    final current = _instance;
    if (current != null &&
        !current._disposed &&
        !current._unbound &&
        identical(current.api, api) &&
        current._sessionToken == api.accessToken) {
      return current;
    }
    current?._unbind();
    final created = NotificationsState._(api, socket);
    _instance = created;
    return created;
  }

  /// Tears down the shared inbox on logout, auth-loss, or account switch so
  /// its `WidgetsBindingObserver` and socket listeners never fire stale
  /// authenticated `/notifications` requests while the user is on `/login`.
  static void reset() {
    final current = _instance;
    _instance = null;
    if (current == null || current._disposed) return;
    current._unbind();
    current._items = const [];
    current._unread = 0;
    current._cursor = null;
    current._hasMore = false;
    current._loading = false;
    current._loadingMore = false;
    current._marking = false;
    current._hasLoadedOnce = false;
    current._error = null;
    current.notifyListeners();
  }

  final ApiClient api;
  final SocketClient socket;
  final String? _sessionToken;

  final List<StreamSubscription<dynamic>> _subs = [];
  List<AppNotification> _items = const [];
  int _unread = 0;
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _marking = false;
  bool _hasLoadedOnce = false;
  bool _disposed = false;
  bool _unbound = false;
  Object? _error;

  List<AppNotification> get items => _items;
  int get unread => _unread;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get marking => _marking;
  bool get hasMore => _hasMore;
  bool get hasLoadedOnce => _hasLoadedOnce;
  Object? get error => _error;

  void _bind() {
    _unbound = false;
    SessionCleanup.register(NotificationsState.reset);
    _subs.add(
      socket
          .onMap('notification:new')
          .listen(
            handleSocketPayload,
            onError: (Object error) =>
                debugPrint('notification socket: $error'),
          ),
    );
    _subs.add(
      socket.statusStream.listen((status) {
        if (status == SocketStatus.connected &&
            !_disposed &&
            !_unbound &&
            api.hasSession) {
          unawaited(refresh(silent: true));
        }
      }),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh(silent: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed || _unbound || !api.hasSession) return;
    if (state == AppLifecycleState.resumed) unawaited(refresh(silent: true));
  }

  /// Parses + prepends a realtime payload. Never throws (a bad payload must not
  /// break the screen).
  void handleSocketPayload(Map<String, dynamic> payload) {
    if (_disposed || _unbound) return;
    try {
      final notification = mapSocketNotification(payload);
      _items = [
        notification,
        ..._items.where((item) => item.id != notification.id),
      ];
      if (_items.length > 200) {
        _items = _items.sublist(0, 200);
      }
      _unread = _items.where((item) => !item.read).length;
      _loading = false;
      _error = null;
      notifyListeners();
    } catch (error, stack) {
      debugPrint('notification:new mapping failed: $error\n$stack');
    }
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed || _unbound) return;
    // If bound to a concrete session token that was subsequently cleared or
    // rotated (logout / account switch), never issue a stale authenticated call.
    final boundToken = _sessionToken;
    if (boundToken != null &&
        boundToken.isNotEmpty &&
        (!api.hasSession || api.accessToken != boundToken)) {
      return;
    }
    if (!silent) {
      _loading = _items.isEmpty;
      _error = null;
      notifyListeners();
    }
    try {
      final page = await api.notifications(limit: 30);
      if (_disposed) return;
      _items = page.items;
      _cursor = page.nextCursor;
      _hasMore = page.hasMore;
      _unread = _items.where((item) => !item.read).length;
      _loading = false;
      _hasLoadedOnce = true;
      _error = null;
      notifyListeners();
    } on ApiException catch (error) {
      if (_disposed) return;
      _loading = false;
      _error = error;
      notifyListeners();
    } catch (error) {
      if (_disposed) return;
      _loading = false;
      _error = error;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (_disposed || _loadingMore || !_hasMore || _cursor == null) return;
    _loadingMore = true;
    notifyListeners();
    try {
      final page = await api.notifications(cursor: _cursor, limit: 30);
      if (_disposed) return;
      _items = [..._items, ...page.items];
      _cursor = page.nextCursor;
      _hasMore = page.hasMore;
      _loadingMore = false;
      notifyListeners();
    } catch (_) {
      if (_disposed) return;
      _loadingMore = false;
      notifyListeners();
    }
  }

  /// Optimistically marks one notification as read (used when it is opened).
  Future<void> markRead(AppNotification notification) async {
    if (_disposed || notification.read) return;
    _items = [
      for (final item in _items)
        item.id == notification.id ? _asRead(item) : item,
    ];
    _unread = _items.where((item) => !item.read).length;
    notifyListeners();
    try {
      await api.markNotificationsRead(ids: [notification.id]);
    } catch (error) {
      debugPrint('markNotificationsRead failed: $error');
    }
  }

  /// Marks everything read; throws on failure so the screen can surface it.
  Future<void> markAllRead() async {
    if (_disposed || _marking) return;
    _marking = true;
    final previous = _items;
    _items = [for (final item in _items) _asRead(item)];
    _unread = 0;
    notifyListeners();
    try {
      await api.markNotificationsRead(all: true);
      RealtimeNotificationService.instance.clearUnreadNotifications();
    } catch (_) {
      if (!_disposed) {
        _items = previous;
        _unread = _items.where((item) => !item.read).length;
      }
      rethrow;
    } finally {
      _marking = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Deletes a single notification optimistically and rolls back on failure.
  Future<void> deleteOne(AppNotification notification) async {
    if (_disposed) return;
    final previous = _items;
    _items = _items.where((item) => item.id != notification.id).toList();
    _unread = _items.where((item) => !item.read).length;
    notifyListeners();
    try {
      await api.deleteNotification(notification.id);
    } catch (_) {
      if (!_disposed) {
        _items = previous;
        _unread = _items.where((item) => !item.read).length;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Deletes a selected set of notifications flexibly.
  Future<void> deleteSelected(Set<String> ids) async {
    if (_disposed || ids.isEmpty) return;
    final previous = _items;
    _items = _items.where((item) => !ids.contains(item.id)).toList();
    _unread = _items.where((item) => !item.read).length;
    notifyListeners();
    try {
      await api.deleteNotifications(ids: ids.toList());
      if (_unread == 0) {
        RealtimeNotificationService.instance.clearUnreadNotifications();
      }
    } catch (_) {
      if (!_disposed) {
        _items = previous;
        _unread = _items.where((item) => !item.read).length;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Deletes every already-read notification while preserving unread ones.
  Future<void> deleteRead() async {
    if (_disposed || _marking) return;
    _marking = true;
    final previous = _items;
    _items = _items.where((item) => !item.read).toList();
    _unread = _items.length;
    notifyListeners();
    try {
      await api.deleteNotifications(readOnly: true);
    } catch (_) {
      if (!_disposed) {
        _items = previous;
        _unread = _items.where((item) => !item.read).length;
      }
      rethrow;
    } finally {
      _marking = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Clears every notification from the inbox.
  Future<void> deleteAll() async {
    if (_disposed || _marking) return;
    _marking = true;
    final previous = _items;
    _items = const [];
    _unread = 0;
    _cursor = null;
    _hasMore = false;
    notifyListeners();
    try {
      await api.deleteNotifications(all: true);
      RealtimeNotificationService.instance.clearUnreadNotifications();
    } catch (_) {
      if (!_disposed) {
        _items = previous;
        _unread = _items.where((item) => !item.read).length;
      }
      rethrow;
    } finally {
      _marking = false;
      if (!_disposed) notifyListeners();
    }
  }

  AppNotification _asRead(AppNotification item) => AppNotification(
    id: item.id,
    type: item.type,
    title: item.title,
    body: item.body,
    data: item.data,
    read: true,
    createdAt: item.createdAt,
  );

  void _unbind() {
    _unbound = true;
    SessionCleanup.unregister(NotificationsState.reset);
    for (final subscription in _subs) {
      unawaited(subscription.cancel());
    }
    _subs.clear();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _unbind();
    if (identical(_instance, this)) _instance = null;
    super.dispose();
  }
}
