import '../models/models.dart';

/// Tolerant mapping from a Socket.IO `notification:new` payload to the app
/// model.
///
/// The documented shape is `{ notification: Notification }`, but the backend is
/// landing per-event notifications at the same time as this UI, so the mapper
/// deliberately accepts several variants and never throws:
///
///  * `{ notification: {...} }` or a bare notification object;
///  * `actor` / `fromUser` / `user` for the person who caused the event;
///  * `body` / `message` / `text` and `type` / `event` / `kind`;
///  * missing `id`, `createdAt`, `read` or `title` — sensible Vietnamese
///    defaults are generated from the type and the actor name.
AppNotification mapSocketNotification(Map<String, dynamic> payload) {
  final inner = _asMap(payload['notification']);
  final src = inner.isNotEmpty ? inner : payload;

  final data = <String, dynamic>{..._asMap(src['data'])};

  // Lift navigation ids to the top of `data` so screens can act on the tap.
  for (final key in const [
    'roomId',
    'postId',
    'commentId',
    'userId',
    'actorId',
    'targetId',
    'targetType',
  ]) {
    final value = _string(src[key]);
    if (value != null && !data.containsKey(key)) data[key] = value;
  }

  // Some backends nest the target object instead of its id.
  for (final entry in const {'room': 'roomId', 'post': 'postId'}.entries) {
    final nested = _asMap(src[entry.key]);
    final id = _string(nested['id']);
    if (id != null) data.putIfAbsent(entry.value, () => id);
  }

  var actor = _firstMap(src, const ['actor', 'fromUser', 'user', 'sender']);
  if (actor.isEmpty) actor = _asMap(data['actor']);
  if (actor.isNotEmpty) {
    data.putIfAbsent('actor', () => actor);
    final actorId = _string(actor['id']) ?? _string(actor['userId']);
    if (actorId != null) data.putIfAbsent('actorId', () => actorId);
  }

  final type = normalizeNotificationType(
    _string(src['type']) ??
        _string(src['event']) ??
        _string(src['kind']) ??
        _string(src['notificationType']) ??
        _string(data['type']) ??
        _string(data['event']),
  );
  final actorName =
      _string(actor['displayName']) ??
      _string(actor['name']) ??
      _string(actor['username']) ??
      _string(data['displayName']);

  final title =
      _string(src['title']) ??
      _string(src['heading']) ??
      defaultNotificationTitle(type, actorName);
  final body =
      _string(src['body']) ??
      _string(src['message']) ??
      _string(src['text']) ??
      _string(src['content']) ??
      defaultNotificationBody(type, actorName);

  final createdAt =
      _dateTime(src['createdAt']) ??
      _dateTime(src['created_at']) ??
      _dateTime(src['timestamp']) ??
      DateTime.now();
  final id =
      _string(src['id']) ??
      _string(src['notificationId']) ??
      _string(src['eventId']) ??
      'local-${DateTime.now().microsecondsSinceEpoch}';

  return AppNotification(
    id: id,
    type: type,
    title: title,
    body: body,
    data: data,
    read: _truthy(src['read']) || _truthy(src['isRead']),
    createdAt: createdAt,
  );
}

/// Normalises backend event names into the stable UI type set:
/// `follow | like | comment | room_live | gift | seat_request | report |
/// warning | admin | system`.
String normalizeNotificationType(String? raw) {
  final value = (raw ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(':', '_')
      .replaceAll('-', '_')
      .replaceAll(' ', '_');
  if (value.isEmpty) return 'system';
  switch (value) {
    case 'new_follower':
    case 'user_follow':
    case 'followed':
    case 'follow_new':
      return 'follow';
    case 'post_like':
    case 'like_post':
    case 'liked':
      return 'like';
    case 'post_comment':
    case 'comment_post':
    case 'commented':
      return 'comment';
    case 'room_started':
    case 'stream_started':
    case 'live_started':
    case 'live':
    case 'room_live':
      return 'room_live';
    case 'gift_received':
    case 'gift_sent':
      return 'gift';
    case 'seat_requested':
    case 'seat_invite':
    case 'seat_invited':
    case 'seat':
      return 'seat_request';
    case 'admin_warning':
    case 'warning':
      return 'warning';
    case 'report_resolved':
    case 'report_new':
      return 'report';
    case 'banned':
    case 'ban':
    case 'unban':
      return 'admin';
    case 'new_notification':
      return 'system';
    default:
      if (value.startsWith('follow_')) return 'follow';
      if (value.startsWith('like')) return 'like';
      if (value.startsWith('comment')) return 'comment';
      if (value.startsWith('room_') || value.contains('live')) {
        return 'room_live';
      }
      return value;
  }
}

/// Default Vietnamese title when the backend omits one.
String defaultNotificationTitle(String type, String? actorName) {
  final who = (actorName ?? '').trim();
  final name = who.isEmpty ? 'Ai đó' : who;
  switch (type) {
    case 'follow':
      return '$name đã theo dõi bạn';
    case 'like':
      return '$name đã thích bài viết của bạn';
    case 'comment':
      return '$name đã bình luận bài viết của bạn';
    case 'room_live':
      return '$name vừa mở phòng Live';
    case 'gift':
      return '$name đã tặng quà cho bạn';
    case 'seat_request':
      return '$name xin lên ghế mic';
    case 'report':
      return 'Báo cáo của bạn đã được xử lý';
    case 'warning':
      return 'Cảnh báo từ Ban quản trị';
    case 'admin':
      return 'Thông báo từ Ban quản trị';
    default:
      return 'Thông báo mới';
  }
}

/// Default Vietnamese body when the backend omits one.
String defaultNotificationBody(String type, String? actorName) {
  final who = (actorName ?? '').trim();
  final name = who.isEmpty ? 'Ai đó' : who;
  switch (type) {
    case 'follow':
      return '$name bắt đầu theo dõi bạn.';
    case 'like':
      return '$name đã thả tim bài viết của bạn.';
    case 'comment':
      return '$name vừa để lại bình luận cho bài viết của bạn.';
    case 'room_live':
      return '$name đang phát sóng. Nhấn để vào phòng Live.';
    case 'gift':
      return '$name vừa gửi tặng bạn một món quà.';
    case 'seat_request':
      return '$name muốn lên ghế mic trong phòng của bạn.';
    case 'report':
      return 'Ban quản trị đã xem xét báo cáo của bạn.';
    case 'warning':
      return 'Bạn vừa nhận một cảnh báo từ Ban quản trị DNK Radio.';
    case 'admin':
      return 'Bạn có một cập nhật mới từ Ban quản trị.';
    default:
      return 'Nhấn để xem chi tiết.';
  }
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((k, v) => MapEntry('$k', v));
  return <String, dynamic>{};
}

Map<String, dynamic> _firstMap(Map<String, dynamic> src, List<String> keys) {
  for (final key in keys) {
    final map = _asMap(src[key]);
    if (map.isNotEmpty) return map;
  }
  return <String, dynamic>{};
}

String? _string(dynamic value) {
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  if (value is num) return '$value';
  return null;
}

bool _truthy(dynamic value) =>
    value == true || value == 1 || value == 'true' || value == '1';

DateTime? _dateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      value.toInt(),
      isUtc: true,
    ).toLocal();
  }
  final text = '$value';
  final numeric = int.tryParse(text);
  if (numeric != null && text.length >= 10) {
    return DateTime.fromMillisecondsSinceEpoch(numeric, isUtc: true).toLocal();
  }
  return DateTime.tryParse(text)?.toLocal();
}
