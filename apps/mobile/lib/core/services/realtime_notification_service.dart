import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/chat/dm_api.dart';
import '../../features/chat/dm_chat_page.dart';
import '../../features/chat/dm_entry.dart';
import '../../features/chat/dm_inbox_state.dart';
import '../../features/chat/dm_models.dart';
import '../../features/vip/vip_models.dart';
import '../api/api_client.dart';
import '../api/socket_client.dart';
import '../app_services.dart' show AppNav, Haptics;
import '../router/routes.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';

/// Category of an instant 0-delay realtime alert.
enum RealtimeAlertKind { dm, liveStarted, seatInvite, social }

/// One 0-delay realtime notification item rendered as a floating top banner
/// inside the app AND mirrored to Android/iOS system notifications outside the app.
class RealtimeAlert {
  const RealtimeAlert({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.at,
    this.avatarUrl,
    this.initials = 'DNK',
    this.actionLabel,
    this.roomId,
    this.conversationId,
    this.postId,
    this.senderUserId,
    this.routeName,
  });

  final String id;
  final RealtimeAlertKind kind;
  final String title;
  final String body;
  final DateTime at;
  final String? avatarUrl;
  final String initials;
  final String? actionLabel;
  final String? roomId;
  final String? conversationId;
  final String? postId;
  final String? senderUserId;
  final String? routeName;
}

/// Native OS bridge (`app.dnkradio/system_notifications`) for Android/iOS
/// heads-up notifications and the compact Zalo-style ongoing status bar in
/// Android's pull-down notification shade.
class SystemNotificationBridge {
  const SystemNotificationBridge();

  static const MethodChannel _channel =
      MethodChannel('app.dnkradio/system_notifications');

  static const String channelDm = 'dnk_dm_messages';
  static const String channelLive = 'dnk_live_alerts';
  static const String channelSocial = 'dnk_social_alerts';

  Future<bool> isPermissionGranted() async {
    if (kIsWeb) return false;
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('checkPermission');
      return map?['granted'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    try {
      return (await _channel.invokeMethod<bool>('requestPermission')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openNotificationSettings() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('openSettings');
    } catch (_) {}
  }

  Future<void> showSystemAlert({
    required String channel,
    required int id,
    required String title,
    required String body,
    String? deepLink,
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('showAlert', <String, dynamic>{
        'channel': channel,
        'id': id,
        'title': title,
        'body': body,
        'deepLink': ?deepLink,
      });
    } catch (_) {}
  }

  /// Displays or refreshes the compact Zalo-style horizontal bar inside
  /// Android's pull-down notification shade.
  Future<void> updateZaloQuickBar({
    required String title,
    required String subtitle,
    required int liveCount,
    required int unreadCount,
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('updateQuickBar', <String, dynamic>{
        'title': title,
        'subtitle': subtitle,
        'liveCount': liveCount,
        'unreadCount': unreadCount,
      });
    } catch (_) {}
  }

  Future<void> clearZaloQuickBar() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('clearQuickBar');
    } catch (_) {}
  }
}

/// 0-Delay Realtime Notification Center.
///
/// Subscribes directly to Socket.IO (`dm:new`, `room:started`, `seat:invited`,
/// `notification:new`, `presence:update`) with zero polling lag:
/// - Immediately flashes an interactive glassmorphism in-app top banner.
/// - Immediately dispatches an OS heads-up notification outside the app when
///   notification permission is granted (DM message, DJ going live, seat invite).
/// - Keeps Android's compact Zalo-style pull-down status bar updated in real time
///   with live room count & unread message count.
class RealtimeNotificationService extends ChangeNotifier with WidgetsBindingObserver {
  RealtimeNotificationService._();

  static final RealtimeNotificationService instance = RealtimeNotificationService._();

  static const String _prefPromptedKey = 'dnk_notif_prompted_v1';
  static const String _prefQuickBarKey = 'dnk_zalo_quick_bar_v1';

  final SystemNotificationBridge bridge = const SystemNotificationBridge();

  ApiClient? _api;
  SocketClient? _socket;
  String? _myId;
  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];
  bool _bound = false;
  bool _appInForeground = true;

  bool _permissionGranted = false;
  bool _quickBarEnabled = true;
  int _liveRoomsCount = 0;
  int _unreadNotifCount = 0;
  String? _activeLiveRoomTitle;
  int? _lastCelebratedVipTier;

  final StreamController<RealtimeAlert> _bannerCtrl =
      StreamController<RealtimeAlert>.broadcast();
  Stream<RealtimeAlert> get bannerStream => _bannerCtrl.stream;

  /// Recent realtime alerts received in this session (newest first).
  final List<RealtimeAlert> _recent = <RealtimeAlert>[];
  List<RealtimeAlert> get recent => List<RealtimeAlert>.unmodifiable(_recent);

  bool get permissionGranted => _permissionGranted;
  bool get quickBarEnabled => _quickBarEnabled;
  int get liveRoomsCount => _liveRoomsCount;
  int get unreadNotifications => _unreadNotifCount;

  /// Binds once per authenticated user session.
  Future<void> attach({
    required ApiClient api,
    required SocketClient socket,
    required String myId,
  }) async {
    if (_bound && _myId == myId && identical(_socket, socket)) return;
    detach();
    _api = api;
    _socket = socket;
    _myId = myId;
    _bound = true;
    WidgetsBinding.instance.addObserver(this);

    _subs.add(socket.onMap('dm:new').listen(_onDmNew));
    _subs.add(socket.onMap('dm:read').listen((_) => unawaited(syncZaloQuickBar())));
    _subs.add(socket.onMap('room:started').listen(_onRoomStarted));
    _subs.add(socket.onMap('room:ended').listen(_onRoomEnded));
    _subs.add(socket.onMap('seat:invited').listen(_onSeatInvited));
    _subs.add(socket.onMap('notification:new').listen(_onNotificationNew));
    _subs.add(socket.onMap('presence:update').listen(_onPresenceUpdate));
    _subs.add(socket.onMap('vip:update').listen(_onVipUpdate));
    _subs.add(socket.onMap('vip:upgraded').listen(_onVipUpgraded));
    DmInboxState.instance?.addListener(_onDmInboxChanged);

    await _hydratePreferences();
    unawaited(_refreshInitialLiveCount());
    if (_permissionGranted && _quickBarEnabled) {
      unawaited(syncZaloQuickBar());
    }
  }

  void detach() {
    if (_bound) {
      WidgetsBinding.instance.removeObserver(this);
      DmInboxState.instance?.removeListener(_onDmInboxChanged);
    }
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    _bound = false;
    _api = null;
    _socket = null;
    _myId = null;
    _unreadNotifCount = 0;
    _lastCelebratedVipTier = null;
  }

  void _onDmInboxChanged() {
    if (_permissionGranted && _quickBarEnabled) {
      unawaited(syncZaloQuickBar());
    }
  }

  Future<void> _refreshInitialLiveCount() async {
    final api = _api;
    if (api == null) return;
    try {
      final page = await api.rooms(limit: 50);
      final count = page.items.length;
      if (count != _liveRoomsCount) {
        _liveRoomsCount = count;
        if (_permissionGranted && _quickBarEnabled) {
          unawaited(syncZaloQuickBar());
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncPermissionOnResume());
    }
  }

  Future<void> _syncPermissionOnResume() async {
    final granted = await bridge.isPermissionGranted();
    if (granted != _permissionGranted) {
      _permissionGranted = granted;
      if (granted && _quickBarEnabled) {
        unawaited(syncZaloQuickBar());
      }
      notifyListeners();
    }
  }

  Future<void> _hydratePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Opt-in: the always-on shade bar is intrusive, so it is OFF unless the
      // user turns it on in Settings. An older install that had it on is
      // cleared below the first time this version runs.
      final migrated = prefs.getBool('dnk_quick_bar_default_off_v75') ?? false;
      if (!migrated) {
        await prefs.setBool(_prefQuickBarKey, false);
        await prefs.setBool('dnk_quick_bar_default_off_v75', true);
      }
      _quickBarEnabled = prefs.getBool(_prefQuickBarKey) ?? false;
    } catch (_) {
      _quickBarEnabled = false;
    }
    _permissionGranted = await bridge.isPermissionGranted();
    if (!_quickBarEnabled) unawaited(bridge.clearZaloQuickBar());
    notifyListeners();
  }

  /// Requests OS notification permission and activates the Zalo-style quick bar
  /// when granted.
  Future<bool> enableNotifications() async {
    final granted = await bridge.requestPermission();
    _permissionGranted = granted;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefPromptedKey, true);
    } catch (_) {}
    if (granted && _quickBarEnabled) {
      await syncZaloQuickBar();
    }
    notifyListeners();
    return granted;
  }

  Future<void> setZaloQuickBarEnabled(bool enabled) async {
    _quickBarEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefQuickBarKey, enabled);
    } catch (_) {}
    if (enabled && _permissionGranted) {
      await syncZaloQuickBar();
    } else {
      await bridge.clearZaloQuickBar();
    }
    notifyListeners();
  }

  void setActiveRoomTitle(String? title) {
    _activeLiveRoomTitle = title;
    if (_permissionGranted && _quickBarEnabled) {
      unawaited(syncZaloQuickBar());
    }
  }

  void clearUnreadNotifications() {
    if (_unreadNotifCount == 0) return;
    _unreadNotifCount = 0;
    notifyListeners();
  }

  Future<void> syncZaloQuickBar() async {
    if (!_permissionGranted || !_quickBarEnabled) return;
    final unreadDm = DmInboxState.instance?.unreadTotal ?? 0;
    final activeTitle = _activeLiveRoomTitle;
    final title = (activeTitle != null && activeTitle.isNotEmpty)
        ? '🔴 Đang nghe: $activeTitle'
        : 'DNK Radio · Đang kết nối trực tuyến';
    final parts = <String>[
      if (_liveRoomsCount > 0) '🔴 $_liveRoomsCount phòng đang Live' else '🎙️ Sẵn sàng nghe Live',
      if (unreadDm > 0) '💬 $unreadDm tin nhắn mới' else '💬 Tin nhắn thời gian thực',
    ];
    await bridge.updateZaloQuickBar(
      title: title,
      subtitle: parts.join(' · '),
      liveCount: _liveRoomsCount,
      unreadCount: unreadDm,
    );
  }

  /// Shows the friendly permission pre-prompt once on first sign-in if OS
  /// notifications are not yet granted.
  Future<void> maybePromptPermission(BuildContext context) async {
    if (kIsWeb || _permissionGranted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_prefPromptedKey) == true) return;
      await prefs.setBool(_prefPromptedKey, true);
    } catch (_) {
      return;
    }
    if (!context.mounted) return;
    await showNotificationPermissionSheet(context);
  }

  // ------------------------------------------------------------------ 0-delay socket handlers
  void _onDmNew(Map<String, dynamic> payload) {
    final msg = DmMessage.tryParse(payload['message']);
    final convId = payload['conversationId'] is String
        ? payload['conversationId'] as String
        : msg?.conversationId ?? '';
    if (msg == null || convId.isEmpty) return;
    if (msg.senderId == _myId) return;

    final activeConv = DmInboxState.instance?.activeConversationId;
    final senderName = (msg.senderName?.trim().isNotEmpty ?? false)
        ? msg.senderName!.trim()
        : 'Tin nhắn mới';
    final preview = dmPreview(msg);

    final alert = RealtimeAlert(
      id: 'dm_${msg.id}',
      kind: RealtimeAlertKind.dm,
      title: senderName,
      body: preview,
      at: DateTime.now(),
      avatarUrl: msg.senderAvatar,
      initials: _initials(senderName),
      actionLabel: 'Trả lời',
      conversationId: convId,
      senderUserId: msg.senderId,
    );

    if (activeConv != convId || !_appInForeground) {
      _dispatch(
        alert,
        osChannel: SystemNotificationBridge.channelDm,
        osTitle: '💬 $senderName',
        osBody: preview,
        deepLink: 'dnkradio://dm/$convId',
      );
    }
    unawaited(syncZaloQuickBar());
  }

  void _onRoomStarted(Map<String, dynamic> payload) {
    final roomId = '${payload['roomId'] ?? ''}';
    if (roomId.isEmpty) return;
    final dj = payload['dj'];
    final djName = dj is Map
        ? '${dj['displayName'] ?? dj['username'] ?? 'DJ'}'
        : 'DJ';
    final djAvatar = dj is Map ? dj['avatarUrl']?.toString() : null;
    final room = payload['room'];
    final roomTitle = room is Map ? '${room['title'] ?? 'Phòng Live mới'}' : 'Phòng Live mới';

    final alert = RealtimeAlert(
      id: 'live_$roomId',
      kind: RealtimeAlertKind.liveStarted,
      title: '🔴 $djName đang phát Live!',
      body: roomTitle,
      at: DateTime.now(),
      avatarUrl: djAvatar,
      initials: _initials(djName),
      actionLabel: 'Vào nghe',
      roomId: roomId,
    );

    _liveRoomsCount = (_liveRoomsCount + 1).clamp(1, 9999);
    _dispatch(
      alert,
      osChannel: SystemNotificationBridge.channelLive,
      osTitle: '🔴 $djName vừa mở phòng Live',
      osBody: roomTitle,
      deepLink: 'dnkradio://live/$roomId',
    );
    unawaited(syncZaloQuickBar());
  }

  void _onSeatInvited(Map<String, dynamic> payload) {
    final roomId = '${payload['roomId'] ?? ''}';
    final by = payload['by'];
    final djName = by is Map ? '${by['displayName'] ?? by['username'] ?? 'DJ'}' : 'DJ';
    final seatIdx = (payload['seatIndex'] as num?)?.toInt() ?? 0;

    final alert = RealtimeAlert(
      id: 'invite_${roomId}_${DateTime.now().millisecondsSinceEpoch}',
      kind: RealtimeAlertKind.seatInvite,
      title: '🎙️ $djName mời bạn lên ghế ${seatIdx + 1}',
      body: 'Chạm để vào phòng Live và bật mic giao lưu ngay!',
      at: DateTime.now(),
      initials: _initials(djName),
      actionLabel: 'Lên ghế',
      roomId: roomId.isNotEmpty ? roomId : null,
    );
    _dispatch(
      alert,
      osChannel: SystemNotificationBridge.channelLive,
      osTitle: alert.title,
      osBody: alert.body,
      deepLink: roomId.isNotEmpty ? 'dnkradio://live/$roomId' : null,
    );
  }

  void _onRoomEnded(Map<String, dynamic> _) {
    if (_liveRoomsCount > 0) {
      _liveRoomsCount -= 1;
      if (_permissionGranted && _quickBarEnabled) {
        unawaited(syncZaloQuickBar());
      }
      notifyListeners();
    }
  }

  void _onNotificationNew(Map<String, dynamic> payload) {
    final raw = payload['notification'];
    if (raw is! Map) return;
    final type = '${raw['type'] ?? ''}';
    // `room_live` and `dm` already emit richer `room:started` and `dm:new`
    // 0-delay banners — never double-alert the user with duplicate OS buzzes.
    if (type == 'room_live' || type == 'dm') {
      _unreadNotifCount += 1;
      notifyListeners();
      return;
    }
    _unreadNotifCount += 1;
    final id = '${raw['id'] ?? DateTime.now().millisecondsSinceEpoch}';
    final title = '${raw['title'] ?? 'Thông báo mới'}';
    final body = '${raw['body'] ?? ''}';
    final data = raw['data'] is Map ? raw['data'] as Map : const <String, dynamic>{};
    final actor = data['actor'] is Map ? data['actor'] as Map : null;
    final roomId = _nonEmptyStr(data['roomId']);
    final conversationId = _nonEmptyStr(data['conversationId']);
    final postId = _nonEmptyStr(data['postId']) ?? _nonEmptyStr(data['originalPostId']);
    final actorId =
        _nonEmptyStr(actor?['id']) ??
        _nonEmptyStr(data['actorId']) ??
        _nonEmptyStr(data['userId']) ??
        _nonEmptyStr(data['followerId']) ??
        _nonEmptyStr(data['pokerId']) ??
        _nonEmptyStr(data['djId']);

    final alert = RealtimeAlert(
      id: 'notif_$id',
      kind: RealtimeAlertKind.social,
      title: title,
      body: body.isNotEmpty ? body : 'Vừa có tương tác mới dành cho bạn',
      at: DateTime.now(),
      avatarUrl: actor?['avatarUrl']?.toString(),
      initials: _initials(actor?['displayName']?.toString() ?? title),
      actionLabel: conversationId != null
          ? 'Trả lời'
          : roomId != null
              ? 'Vào nghe'
              : postId != null
                  ? 'Xem bài'
                  : 'Xem',
      roomId: roomId,
      conversationId: conversationId,
      postId: postId,
      senderUserId: actorId,
    );
    _dispatch(
      alert,
      osChannel: SystemNotificationBridge.channelSocial,
      osTitle: alert.title,
      osBody: alert.body,
      deepLink: roomId != null ? 'dnkradio://live/$roomId' : null,
    );
  }

  void _onVipUpdate(Map<String, dynamic> payload) {
    final userId = _nonEmptyStr(payload['userId']);
    if (userId != null && _myId != null && userId != _myId) return;
    if (payload['upgraded'] != true) return;
    final tier = _intOf(payload['tier']);
    if (tier == null || tier <= 0) return;
    _celebrateVipUpgrade(tier);
  }

  void _onVipUpgraded(Map<String, dynamic> payload) {
    final userId = _nonEmptyStr(payload['userId']);
    if (userId == null || _myId == null || userId != _myId) return;
    final tier = _intOf(payload['tier']);
    if (tier == null || tier <= 0) return;
    _celebrateVipUpgrade(tier);
  }

  void _celebrateVipUpgrade(int tier) {
    if (_lastCelebratedVipTier == tier) return;
    _lastCelebratedVipTier = tier;
    final style = VipStyles.of(tier);
    final alert = RealtimeAlert(
      id: 'vip_upgrade_$tier',
      kind: RealtimeAlertKind.social,
      title: 'Chúc mừng thăng hạng VIP ${style.name}!',
      body: style.perk.isNotEmpty
          ? 'Ưu đãi mới: ${style.perk}'
          : 'Huy hiệu và ưu đãi VIP của bạn đã được cập nhật.',
      at: DateTime.now(),
      initials: 'V$tier',
      actionLabel: 'Xem VIP',
      routeName: Routes.vip,
    );
    _dispatch(
      alert,
      osChannel: SystemNotificationBridge.channelSocial,
      osTitle: alert.title,
      osBody: alert.body,
    );
  }

  static String? _nonEmptyStr(dynamic value) {
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    return null;
  }

  static int? _intOf(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  void _onPresenceUpdate(Map<String, dynamic> payload) {
    final djs = (payload['djs'] as num?)?.toInt();
    if (djs != null && djs != _liveRoomsCount) {
      _liveRoomsCount = djs;
      if (_permissionGranted && _quickBarEnabled) {
        unawaited(syncZaloQuickBar());
      }
      notifyListeners();
    }
  }

  void _dispatch(
    RealtimeAlert alert, {
    required String osChannel,
    required String osTitle,
    required String osBody,
    String? deepLink,
  }) {
    _recent.insert(0, alert);
    if (_recent.length > 40) _recent.removeLast();
    if (_appInForeground && !_bannerCtrl.isClosed) {
      _bannerCtrl.add(alert);
    }
    // Smart notifications: heads-up OS alerts only for things that matter -
    // new DMs, a followed DJ going live, and seat invites. Generic social
    // noise (likes, VIP, etc.) stays in-app and never nags the lock screen.
    if (_permissionGranted && osChannel != SystemNotificationBridge.channelSocial) {
      unawaited(
        bridge.showSystemAlert(
          channel: osChannel,
          id: alert.id.hashCode & 0x7FFFFFFF,
          title: osTitle,
          body: osBody,
          deepLink: deepLink,
        ),
      );
    }
    notifyListeners();
  }

  /// Opens the target destination for a tapped in-app banner or deep link.
  Future<void> openAlertTarget(RealtimeAlert alert) async {
    final nav = AppNav.navigatorKey.currentState;
    if (nav == null) return;
    if (alert.routeName != null && alert.routeName!.isNotEmpty) {
      unawaited(nav.pushNamed(alert.routeName!));
      return;
    }
    if (alert.roomId != null && alert.roomId!.isNotEmpty) {
      // Guarded: the alert may be a few seconds old and the room already over.
              unawaited(AppNav.openLiveRoom(alert.roomId!));
      return;
    }
    if (alert.conversationId != null && alert.conversationId!.isNotEmpty) {
      await openDmByConversationId(alert.conversationId!);
      return;
    }
    if (alert.postId != null && alert.postId!.isNotEmpty) {
      unawaited(nav.pushNamed(Routes.postDetail, arguments: alert.postId!));
      return;
    }
    if (alert.senderUserId != null && alert.senderUserId!.isNotEmpty) {
      unawaited(nav.pushNamed(Routes.userProfile, arguments: alert.senderUserId!));
      return;
    }
    unawaited(nav.pushNamed(Routes.notifications));
  }

  Future<void> openDmByConversationId(String conversationId) async {
    final nav = AppNav.navigatorKey.currentState;
    final api = _api;
    if (nav == null || api == null) return;
    final existing = DmInboxState.instance?.conversations
        .where((c) => c.id == conversationId)
        .firstOrNull;
    if (existing != null) {
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => DmChatPage(conversation: existing, myId: _myId),
          ),
        ),
      );
      return;
    }
    try {
      final list = await DmApi(api).conversations(myId: _myId);
      final match = list.where((c) => c.id == conversationId).firstOrNull;
      if (match != null) {
        unawaited(
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => DmChatPage(conversation: match, myId: _myId),
            ),
          ),
        );
        return;
      }
    } catch (_) {}
    if (nav.mounted) {
      unawaited(openDmInbox(nav.context));
    }
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return 'DNK';
    if (parts.length == 1) return parts.first.characters.take(2).toString().toUpperCase();
    return '${parts.first.characters.first}${parts.last.characters.first}'.toUpperCase();
  }
}

/// Friendly Vietnamese permission pre-prompt sheet explaining outside-app Live &
/// DM alerts plus the compact Zalo-style pull-down status bar.
Future<bool> showNotificationPermissionSheet(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: DnkColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: DnkColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: DnkColors.goldGradient,
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: DnkColors.textOnGold,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bật thông báo tức thì (0 độ trễ)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Không bỏ lỡ phòng Live & tin nhắn ngoài màn hình',
                        style: TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Mini preview of the Zalo-style horizontal bar in Android shade
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: DnkColors.gold.withValues(alpha: 0.32)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.podcasts_rounded, color: DnkColors.goldBright, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'DNK Radio · Thanh trạng thái nhanh (như Zalo)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          '🔴 Báo ngay ai đang Live · 💬 Hiện tin nhắn mới khi kéo thanh thông báo xuống',
                          style: TextStyle(fontSize: 11, color: DnkColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            PrimaryButton(
              label: 'Cho phép thông báo ngay',
              icon: Icons.check_circle_outline_rounded,
              onPressed: () async {
                final ok = await RealtimeNotificationService.instance.enableNotifications();
                if (ctx.mounted) Navigator.of(ctx).pop(ok);
              },
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(
                'Để sau',
                style: TextStyle(color: DnkColors.textTertiary),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return result == true;
}

/// Global 0-delay floating notification banner mounted inside `DnkRadioApp.builder`.
/// Slides down smoothly from the top safe area whenever a DM, Live Start, Seat
/// Invite, or Social alert arrives over Socket.IO — tap to jump straight there
/// or swipe up to dismiss.
class RealtimeNotificationBannerHost extends StatefulWidget {
  const RealtimeNotificationBannerHost({super.key, required this.child});

  final Widget child;

  @override
  State<RealtimeNotificationBannerHost> createState() =>
      _RealtimeNotificationBannerHostState();
}

class _RealtimeNotificationBannerHostState
    extends State<RealtimeNotificationBannerHost> {
  StreamSubscription<RealtimeAlert>? _sub;
  RealtimeAlert? _active;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _sub = RealtimeNotificationService.instance.bannerStream.listen(_show);
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }

  void _show(RealtimeAlert alert) {
    if (!mounted) return;
    _dismissTimer?.cancel();
    Haptics.tap();
    setState(() => _active = alert);
    _dismissTimer = Timer(const Duration(milliseconds: 4200), () {
      if (mounted) setState(() => _active = null);
    });
  }

  void _dismiss() {
    _dismissTimer?.cancel();
    if (mounted) setState(() => _active = null);
  }

  Color _accentFor(RealtimeAlertKind kind) => switch (kind) {
        RealtimeAlertKind.liveStarted => DnkColors.live,
        RealtimeAlertKind.dm => DnkColors.goldBright,
        RealtimeAlertKind.seatInvite => DnkColors.jade,
        RealtimeAlertKind.social => DnkColors.gold,
      };

  IconData _iconFor(RealtimeAlertKind kind) => switch (kind) {
        RealtimeAlertKind.liveStarted => Icons.podcasts_rounded,
        RealtimeAlertKind.dm => Icons.chat_bubble_rounded,
        RealtimeAlertKind.seatInvite => Icons.mic_rounded,
        RealtimeAlertKind.social => Icons.notifications_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final alert = _active;
    return Stack(
      children: [
        widget.child,
        if (alert != null)
          Positioned(
            top: MediaQuery.viewPaddingOf(context).top + 8,
            left: 12,
            right: 12,
            child: Dismissible(
              key: ValueKey<String>(alert.id),
              direction: DismissDirection.up,
              onDismissed: (_) => _dismiss(),
              child: Material(
                color: Colors.transparent,
                child: GestureDetector(
                  onTap: () {
                    final target = alert;
                    _dismiss();
                    unawaited(
                      RealtimeNotificationService.instance.openAlertTarget(target),
                    );
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: DnkColors.surface.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: _accentFor(alert.kind).withValues(alpha: 0.65),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _accentFor(alert.kind).withValues(alpha: 0.18),
                            border: Border.all(
                              color: _accentFor(alert.kind).withValues(alpha: 0.65),
                            ),
                          ),
                          child: Icon(
                            _iconFor(alert.kind),
                            size: 19,
                            color: _accentFor(alert.kind),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                alert.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: DnkColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                alert.body,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 12,
                                  color: DnkColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (alert.actionLabel != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _accentFor(alert.kind),
                              borderRadius: BorderRadius.circular(DnkRadius.pill),
                            ),
                            child: Text(
                              alert.actionLabel!,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: DnkColors.textOnGold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
