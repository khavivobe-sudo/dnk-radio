import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/models.dart';

/// DNK Radio — LIVE-PRO backend surface (categories, mic queue, DJ moderation,
/// scheduled rooms, gift leaderboard, room history).
///
/// The backend team is adding these endpoints in parallel, so every call is
/// **defensive**:
///  * a `404 / NOT_FOUND` flips the feature to [FeatureAvailability.unavailable]
///    and the UI simply hides the affordance (never fabricates data),
///  * a network error leaves it [FeatureAvailability.unknown] so it can be
///    retried on the next refresh,
///  * parsers accept the shapes both the contract draft and the backend use
///    (`items` / `queue` / `entries`, wrapped or bare), tolerating additive
///    fields.
///
/// Exact contract we need (also reported to the Lead):
///  GET    /api/v1/rooms/:id/queue                → { items: QueueEntry[] }
///  POST   /api/v1/rooms/:id/queue                → { entry, position, items?: QueueEntry[] }
///  DELETE /api/v1/rooms/:id/queue                → { ok: true }
///  POST   /api/v1/rooms/queue/:entryId/approve → { seats?: Seat[], items?: QueueEntry[], seatIndex? }
///  POST   /api/v1/rooms/queue/:entryId/skip    → { items?: QueueEntry[] }
///  GET    /api/v1/rooms/:id/moderation           → { chatLocked: bool, listenOnly: bool }
///  POST   /api/v1/rooms/:id/moderate             → { chatLocked, listenOnly }
///  GET    /api/v1/rooms/schedule                 → { items: ScheduledRoom[] }
///  POST   /api/v1/rooms/schedule                 → { schedule: ScheduledRoom } | ScheduledRoom
///  DELETE /api/v1/rooms/schedule/:id             → { ok: true }
///  GET    /api/v1/rooms/:id/gift-leaderboard     → { items: [{ rank, user, diamonds, count }] }
///  GET    /api/v1/rooms/history?cursor=&limit=   → { items: RoomHistoryEntry[], nextCursor }
///
/// Socket events (server → client):
///  queue:update     { roomId, items: QueueEntry[] }
///  queue:approved   { roomId, userId, seatIndex, seats? }
///  queue:skipped    { roomId, userId, entryId }
///  moderation:update{ roomId, chatLocked, listenOnly }
///  schedule:reminder{ schedule: ScheduledRoom, minutesBefore: 15 }

/// 0 = not probed, 1 = available, 2 = unavailable (404).
enum FeatureAvailability { unknown, available, unavailable }

/// A room category/topic chip. Codes are the stable API keys; labels are the
/// Vietnamese UI copy. `topic` on the room/schedule record stores the code.
class LiveCategory {
  const LiveCategory(this.code, this.label, {this.description = ''});

  final String code;
  final String label;
  final String description;
}

/// Unified live-room category/topic catalogue shared by Home, Create Room,
/// and Schedule editors. Codes are the canonical `<slug>` query params sent to
/// `GET /api/v1/rooms?topic=<slug>` and saved in `rooms.topic`.
abstract final class LiveCategories {
  static const List<LiveCategory> all = <LiveCategory>[
    LiveCategory('tam_su', 'Tâm sự đêm khuya', description: 'Trò chuyện, sẻ chia mỗi tối'),
    LiveCategory('acoustic', 'Acoustic / Hát live', description: 'Guitar mộc, giọng hát trực tiếp'),
    LiveCategory('bolero', 'Bolero', description: 'Nhạc vàng, trữ tình sâu lắng'),
    LiveCategory('nhac_co_phong', 'Nhạc cổ phong', description: 'Đàn tranh, sáo trúc, nhị, cổ điển'),
    LiveCategory('chua_lanh', 'Chữa lành', description: 'Thư giãn, ASMR, lắng dịu tâm hồn'),
    LiveCategory('ke_chuyen_ma', 'Kể chuyện ma', description: 'Truyện đêm khuya ly kỳ'),
    LiveCategory('chill', 'Chill & Lofi', description: 'Nhạc thư giãn nhẹ nhàng'),
    LiveCategory('hoc_bai', 'Học bài cùng nhau', description: 'Study with me, tập trung'),
    LiveCategory('lgbt', 'LGBT', description: 'Không gian cởi mở, kết nối'),
    LiveCategory('khac', 'Khác', description: 'Chủ đề tự do'),
  ];

  static const Map<String, String> _legacyAliases = <String, String>{
    'nhaccodien': 'nhac_co_phong',
    'nhạc cổ điển': 'nhac_co_phong',
    'talk': 'tam_su',
    'talkshow': 'tam_su',
    'trò chuyện': 'tam_su',
    'acoustic/hát live': 'acoustic',
    'ballad': 'bolero',
    'demnhac': 'acoustic',
    'đêm nhạc': 'acoustic',
    'radio': 'chill',
    'game': 'khac',
  };

  static LiveCategory? byCode(String? code) {
    if (code == null || code.isEmpty) return null;
    final needle = code.toLowerCase().trim();
    final canonical = _legacyAliases[needle] ?? needle;
    for (final category in all) {
      if (category.code == canonical) return category;
    }
    // Tolerate a free-text topic: match the Vietnamese label too.
    for (final category in all) {
      if (category.label.toLowerCase() == needle) return category;
    }
    return null;
  }

  /// Human label for a stored `topic` value (falls back to the raw text).
  static String labelOf(String? code) {
    final category = byCode(code);
    if (category != null) return category.label;
    final raw = (code ?? '').trim();
    return raw.isEmpty ? 'Tự do' : raw;
  }
}

/// One person waiting for a mic seat.
class QueueEntry {
  const QueueEntry({
    required this.id,
    required this.user,
    this.position = 1,
    this.status = 'waiting',
    this.seatIndex,
    this.createdAt,
  });

  final String id;
  final User user;
  final int position;
  final String status; // waiting | approved | skipped | seated
  final int? seatIndex;
  final DateTime? createdAt;

  bool get isWaiting => status == 'waiting';
  bool get isApproved => status == 'approved';

  factory QueueEntry.fromJson(Map<String, dynamic> json) {
    final userRaw = json['user'];
    return QueueEntry(
      id: _s(json['id'] ?? json['entryId'] ?? json['queueId']),
      user: User.tryParse(userRaw) ??
          const User(id: '', username: '', displayName: 'Người nghe'),
      position: _i(json['position'] ?? json['rank'], 1),
      status: _s(json['status'], 'waiting'),
      seatIndex: _in(json['seatIndex']),
      createdAt: _dt(json['createdAt'] ?? json['joinedAt']),
    );
  }
}

/// DJ moderation switches for the room.
class ModerationState {
  const ModerationState({this.chatLocked = false, this.listenOnly = false, this.available = false});

  final bool chatLocked;
  final bool listenOnly;

  /// False until the backend answered once (used to hide the panel).
  final bool available;

  bool get isActive => chatLocked || listenOnly;

  factory ModerationState.fromJson(Map<String, dynamic> json) => ModerationState(
        chatLocked: _b(json['chatLocked'] ?? json['chat_locked']),
        listenOnly: _b(json['listenOnly'] ?? json['listen_only']),
        available: true,
      );

  ModerationState copyWith({bool? chatLocked, bool? listenOnly}) => ModerationState(
        chatLocked: chatLocked ?? this.chatLocked,
        listenOnly: listenOnly ?? this.listenOnly,
        available: available,
      );
}

/// A room scheduled for later (saved server-side; a reminder is due 15 min
/// before [scheduledAt]).
class ScheduledRoom {
  const ScheduledRoom({
    required this.id,
    required this.title,
    required this.scheduledAt,
    this.topic,
    this.category,
    this.coverUrl,
    this.dj,
    this.status = 'scheduled',
    this.roomId,
    this.maxListeners = 100,
    this.subscribedByMe = false,
    this.subscriberCount = 0,
    this.createdAt,
  });

  final String id;
  final String title;
  final DateTime scheduledAt;
  final String? topic;
  final String? category;
  final String? coverUrl;
  final User? dj;
  final String status; // scheduled | live | cancelled | ended
  final String? roomId;
  final int maxListeners;
  final bool subscribedByMe;
  final int subscriberCount;
  final DateTime? createdAt;

  bool get isUpcoming => status == 'scheduled' && scheduledAt.isAfter(DateTime.now());
  DateTime get remindAt => scheduledAt.subtract(const Duration(minutes: 15));
  String get categoryLabel => LiveCategories.labelOf(category ?? topic);

  ScheduledRoom copyWith({
    bool? subscribedByMe,
    int? subscriberCount,
  }) =>
      ScheduledRoom(
        id: id,
        title: title,
        scheduledAt: scheduledAt,
        topic: topic,
        category: category,
        coverUrl: coverUrl,
        dj: dj,
        status: status,
        roomId: roomId,
        maxListeners: maxListeners,
        subscribedByMe: subscribedByMe ?? this.subscribedByMe,
        subscriberCount: subscriberCount ?? this.subscriberCount,
        createdAt: createdAt,
      );

  factory ScheduledRoom.fromJson(Map<String, dynamic> json) {
    DateTime? at = _dt(json['scheduledAt'] ?? json['startAt'] ?? json['scheduled_at']);
    if (at == null) {
      final startMs = _in(json['startsAtMs'] ?? json['scheduledAtMs']);
      if (startMs != null) at = DateTime.fromMillisecondsSinceEpoch(startMs);
    }
    return ScheduledRoom(
      id: _s(json['id'] ?? json['scheduleId']),
      title: _s(json['title'], 'Phòng Live'),
      scheduledAt: at ?? DateTime.now().add(const Duration(hours: 1)),
      topic: _sn(json['topic']),
      category: _sn(json['category'] ?? json['categoryCode']),
      coverUrl: _sn(json['coverUrl']),
      dj: User.tryParse(json['dj'] ?? json['host']),
      status: _s(json['status'], 'scheduled'),
      roomId: _sn(json['roomId']),
      maxListeners: _i(json['maxListeners'], 100),
      subscribedByMe: _b(json['subscribedByMe']),
      subscriberCount: _i(json['subscriberCount']),
      createdAt: _dt(json['createdAt']),
    );
  }
}

/// One line of the in-room gift leaderboard (top supporters of this room).
class GiftSupporter {
  const GiftSupporter({
    required this.rank,
    required this.user,
    required this.diamonds,
    required this.count,
  });

  final int rank;
  final User user;
  final int diamonds;
  final int count;

  factory GiftSupporter.fromJson(Map<String, dynamic> json) => GiftSupporter(
        rank: _i(json['rank']),
        user: User.tryParse(json['user'] ?? json['sender']) ??
            const User(id: '', username: '', displayName: 'Ẩn danh'),
        diamonds: _i(json['diamonds'] ?? json['totalDiamonds'] ?? json['value']),
        count: _i(json['count'] ?? json['gifts'], 1),
      );
}

/// A finished room, from the real room record (+ peak listeners when the
/// backend history endpoint provides it).
class RoomHistoryEntry {
  const RoomHistoryEntry({
    required this.id,
    required this.title,
    this.topic,
    this.coverUrl,
    this.dj,
    this.startedAt,
    this.endedAt,
    this.peakListeners = 0,
    this.likeTotal = 0,
    this.giftDiamondTotal = 0,
    this.score = 0,
    this.endReason,
  });

  final String id;
  final String title;
  final String? topic;
  final String? coverUrl;
  final User? dj;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int peakListeners;
  final int likeTotal;
  final int giftDiamondTotal;
  final int score;
  final String? endReason;

  Duration get duration {
    final start = startedAt;
    final end = endedAt ?? DateTime.now();
    if (start == null) return Duration.zero;
    final d = end.difference(start);
    return d.isNegative ? Duration.zero : d;
  }

  String get durationLabel {
    final d = duration;
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$m:$s' : '$m:$s';
  }

  /// Builds the recap from the real `Room` record (works even when the history
  /// endpoint is not deployed yet). [peakListeners] may be supplied from the
  /// listeners observed live by the controller.
  factory RoomHistoryEntry.fromRoom(Room room, {int? peakListeners, String? endReason}) {
    return RoomHistoryEntry(
      id: room.id,
      title: room.title,
      topic: room.topic,
      coverUrl: room.coverUrl,
      dj: room.dj,
      startedAt: room.startedAt,
      endedAt: room.endedAt,
      peakListeners: peakListeners ?? room.listenerCount,
      likeTotal: room.likeTotal,
      giftDiamondTotal: room.giftDiamondTotal,
      score: room.score,
      endReason: endReason,
    );
  }

  factory RoomHistoryEntry.fromJson(Map<String, dynamic> json) {
    final roomRaw = json['room'];
    if (roomRaw is Map) {
      final parsed = RoomHistoryEntry.fromRoom(
        Room.fromJson(_map(roomRaw)),
        peakListeners: _in(json['peakListeners']),
        endReason: _sn(json['endReason'] ?? json['reason']),
      );
      return parsed;
    }
    return RoomHistoryEntry(
      id: _s(json['id'] ?? json['roomId']),
      title: _s(json['title'], 'Phòng Live'),
      topic: _sn(json['topic']),
      coverUrl: _sn(json['coverUrl']),
      dj: User.tryParse(json['dj']),
      startedAt: _dt(json['startedAt']),
      endedAt: _dt(json['endedAt']),
      peakListeners: _i(json['peakListeners'] ?? json['peak_viewers'] ?? json['peakViewers']),
      likeTotal: _i(json['likeTotal']),
      giftDiamondTotal: _i(json['giftDiamondTotal'] ?? json['totalDiamonds']),
      score: _i(json['score']),
      endReason: _sn(json['endReason'] ?? json['reason']),
    );
  }
}

/// Result of joining the mic queue.
class QueueJoinResult {
  const QueueJoinResult({required this.entry, required this.items, this.position = 1});

  final QueueEntry? entry;
  final List<QueueEntry> items;
  final int position;
}

/// Defensive client for the LIVE-PRO endpoints. One instance per live session.
class LiveProApi {
  LiveProApi(this._api, this.roomId);

  final ApiClient _api;
  final String roomId;

  FeatureAvailability queue = FeatureAvailability.unknown;
  FeatureAvailability moderation = FeatureAvailability.unknown;
  FeatureAvailability schedule = FeatureAvailability.unknown;
  FeatureAvailability giftLeaderboard = FeatureAvailability.unknown;
  FeatureAvailability history = FeatureAvailability.unknown;

  bool get queueSupported => queue != FeatureAvailability.unavailable;
  bool get queueConfirmed => queue == FeatureAvailability.available;
  bool get moderationSupported => moderation != FeatureAvailability.unavailable;
  bool get moderationConfirmed => moderation == FeatureAvailability.available;
  bool get scheduleSupported => schedule != FeatureAvailability.unavailable;
  bool get scheduleConfirmed => schedule == FeatureAvailability.available;
  bool get giftLeaderboardSupported => giftLeaderboard != FeatureAvailability.unavailable;
  bool get giftLeaderboardConfirmed => giftLeaderboard == FeatureAvailability.available;
  bool get historySupported => history != FeatureAvailability.unavailable;
  bool get historyConfirmed => history == FeatureAvailability.available;

  bool get probePending =>
      queue == FeatureAvailability.unknown ||
      moderation == FeatureAvailability.unknown ||
      giftLeaderboard == FeatureAvailability.unknown ||
      schedule == FeatureAvailability.unknown ||
      history == FeatureAvailability.unknown;

  /// Probes every optional endpoint once; 404 hides the feature, other errors
  /// leave it `unknown` (retried later).
  Future<void> probeAll() async {
    await Future.wait<void>([
      _probe(() => fetchQueue(), (value) => queue = value),
      _probe(() => fetchModeration(), (value) => moderation = value),
      _probe(() => fetchGiftLeaderboard(limit: 5), (value) => giftLeaderboard = value),
      _probe(() => fetchSchedules(), (value) => schedule = value),
      _probe(() => fetchHistory(limit: 5), (value) => history = value),
    ]);
  }

  Future<void> _probe(Future<Object?> Function() call, void Function(FeatureAvailability) set) async {
    try {
      await call();
      set(FeatureAvailability.available);
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        set(FeatureAvailability.unavailable);
      } else {
        // Keep unknown (network/5xx) — the affordance stays visible and the
        // call surfaces a normal retryable error when actually used.
        set(FeatureAvailability.unknown);
      }
    } catch (_) {
      set(FeatureAvailability.unknown);
    }
  }

  // ------------------------------------------------------------------ queue
  Future<List<QueueEntry>> fetchQueue() async {
    final json = await _get('/api/v1/rooms/$roomId/queue');
    final list = _list(json);
    return _withPositions(list.map(QueueEntry.fromJson).toList());
  }

  Future<QueueJoinResult> joinQueue() async {
    final json = await _api.raw('POST', '/api/v1/rooms/$roomId/queue', body: const <String, dynamic>{});
    final entries = _withPositions(_list(json).map(QueueEntry.fromJson).toList());
    final entry = json['entry'] is Map ? QueueEntry.fromJson(_map(json['entry'])) : _findMine(entries);
    final position = _i(json['position'], entry?.position ?? (entries.isEmpty ? 1 : entries.length));
    return QueueJoinResult(entry: entry, items: entries, position: position);
  }

  Future<void> leaveQueue() => _api.raw('DELETE', '/api/v1/rooms/$roomId/queue');

  Future<List<QueueEntry>> approveQueueEntry(String entryId) async {
    final json = await _api.raw('POST', '/api/v1/rooms/queue/$entryId/approve', body: const <String, dynamic>{});
    return _withPositions(_list(json).map(QueueEntry.fromJson).toList());
  }

  Future<List<QueueEntry>> skipQueueEntry(String entryId) async {
    final json = await _api.raw('POST', '/api/v1/rooms/queue/$entryId/skip', body: const <String, dynamic>{});
    return _withPositions(_list(json).map(QueueEntry.fromJson).toList());
  }

  // ------------------------------------------------------------------ moderation
  Future<ModerationState> fetchModeration() async {
    final json = await _get('/api/v1/rooms/$roomId/moderation');
    return ModerationState.fromJson(json);
  }

  Future<ModerationState> setModeration({bool? chatLocked, bool? listenOnly}) async {
    final body = <String, dynamic>{
      'chatLocked': ?chatLocked,
      'listenOnly': ?listenOnly,
    };
    final json = await _api.raw('POST', '/api/v1/rooms/$roomId/moderate', body: body);
    return ModerationState.fromJson(json);
  }

  // ------------------------------------------------------------------ schedule
  Future<List<ScheduledRoom>> fetchSchedules() async {
    final json = await _get('/api/v1/rooms/schedule');
    return _list(json).map(ScheduledRoom.fromJson).toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  }

  Future<ScheduledRoom> createSchedule({
    required String title,
    required DateTime scheduledAt,
    String? topic,
    String? category,
    String? coverUrl,
    int? maxListeners,
  }) async {
    final json = await _api.raw('POST', '/api/v1/rooms/schedule', body: <String, dynamic>{
      'title': title,
      'scheduledAt': scheduledAt.toUtc().toIso8601String(),
      'topic': ?topic,
      'category': ?category,
      'coverUrl': ?coverUrl,
      'maxListeners': ?maxListeners,
    });
    final raw = json['schedule'] is Map ? _map(json['schedule']) : json;
    return ScheduledRoom.fromJson(raw);
  }

  Future<void> cancelSchedule(String id) => _api.raw('DELETE', '/api/v1/rooms/schedule/$id');

  // ------------------------------------------------------------------ leaderboard
  Future<List<GiftSupporter>> fetchGiftLeaderboard({int limit = 20}) async {
    final json = await _get('/api/v1/rooms/$roomId/gift-leaderboard?limit=$limit');
    final list = _list(json).map(GiftSupporter.fromJson).toList()..sort((a, b) => b.diamonds.compareTo(a.diamonds));
    if (list.every((s) => s.rank == 0)) {
      return <GiftSupporter>[
        for (var i = 0; i < list.length; i++) GiftSupporter(rank: i + 1, user: list[i].user, diamonds: list[i].diamonds, count: list[i].count),
      ];
    }
    return list;
  }

  // ------------------------------------------------------------------ history
  Future<List<RoomHistoryEntry>> fetchHistory({String? cursor, int limit = 20}) async {
    final query = <String, dynamic>{'limit': limit, 'cursor': ?cursor};
    final json = await _api.raw('GET', '/api/v1/rooms/history', query: query);
    return _list(json).map(RoomHistoryEntry.fromJson).toList();
  }

  /// Real ended-room record for one room (uses the existing GET /rooms/:id).
  Future<RoomHistoryEntry?> fetchRoomRecord({int? peakListeners}) async {
    try {
      final room = await _api.room(roomId);
      return RoomHistoryEntry.fromRoom(room, peakListeners: peakListeners);
    } on ApiException {
      return null;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------ helpers
  Future<Map<String, dynamic>> _get(String path) async {
    final uri = Uri.parse(path);
    return _api.raw('GET', uri.path, query: uri.queryParameters.isEmpty ? null : uri.queryParameters);
  }

  QueueEntry? _findMine(List<QueueEntry> entries) {
    final me = _myId;
    if (me.isEmpty) return null;
    for (final entry in entries) {
      if (entry.user.id == me) return entry;
    }
    return null;
  }

  String get _myId => _cachedMyId;
  String _cachedMyId = '';

  /// The controller injects the current user id so [joinQueue] can find the
  /// caller's entry in tolerant payloads.
  void bindMyUserId(String userId) => _cachedMyId = userId;

  static List<Map<String, dynamic>> _list(Map<String, dynamic> json) {
    for (final key in const <String>['items', 'queue', 'entries', 'data', 'results']) {
      final raw = json[key];
      if (raw is List) {
        return raw.whereType<Map>().map(_map).toList();
      }
    }
    if (json.containsKey('id') || json.containsKey('userId')) return <Map<String, dynamic>>[json];
    return const <Map<String, dynamic>>[];
  }

  static List<QueueEntry> _withPositions(List<QueueEntry> entries) {
    final waiting = <QueueEntry>[];
    final rest = <QueueEntry>[];
    for (final entry in entries) {
      if (entry.isWaiting || entry.isApproved) {
        waiting.add(entry);
      } else {
        rest.add(entry);
      }
    }
    waiting.sort((a, b) {
      final byPos = a.position.compareTo(b.position);
      if (byPos != 0) return byPos;
      final ad = a.createdAt, bd = b.createdAt;
      if (ad == null || bd == null) return 0;
      return ad.compareTo(bd);
    });
    final positioned = <QueueEntry>[
      for (var i = 0; i < waiting.length; i++)
        QueueEntry(
          id: waiting[i].id,
          user: waiting[i].user,
          position: i + 1,
          status: waiting[i].status,
          seatIndex: waiting[i].seatIndex,
          createdAt: waiting[i].createdAt,
        ),
      ...rest,
    ];
    return positioned;
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.map((k, v) => MapEntry('$k', v));
    return <String, dynamic>{};
  }
}

/// Scalar JSON readers shared by the LIVE-PRO models (tolerant of `int` vs
/// `String` vs `num`, and of missing fields).
String _s(dynamic value, [String fallback = '']) =>
    value is String ? value : (value == null ? fallback : '$value');

String? _sn(dynamic value) => value == null ? null : (value is String ? value : '$value');

int _i(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? _in(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

bool _b(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value == 'true' || value == '1';
  return fallback;
}

DateTime? _dt(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt()).toLocal();
  return DateTime.tryParse('$value')?.toLocal();
}

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((k, v) => MapEntry('$k', v));
  return <String, dynamic>{};
}

/// Server → client socket events for the LIVE-PRO features.
abstract final class LiveProEvents {
  static const String queueUpdate = 'queue:update';
  static const String queueJoined = 'queue:joined';
  static const String queueApproved = 'queue:approved';
  static const String queueSkipped = 'queue:skipped';
  static const String moderationUpdate = 'moderation:update';
  static const String scheduleReminder = 'schedule:reminder';
}
