import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/socket_client.dart';
import '../models/models.dart';

/// Client-side mirror of "what is live right now", fed by the server's
/// `live:state` / `user:live` broadcasts.
///
/// ## Why this class exists
///
/// The owner's bug report was: *"khi tôi live xong tôi tắt live nó vẫn hiện,
/// không mất"* — after the DJ ends the stream, the room is still on screen.
///
/// The server end was only partly the problem. The other half was that **each
/// screen decided for itself when to refresh**. Home listened for `room:ended`;
/// the ranking page did not. A profile header kept whatever `isLive` the last
/// DTO said. The mini-player is not a screen at all and subscribed to nothing, so
/// a minimised room kept playing after its host had gone.
///
/// This is the single subscription that answers "is this still live?" for every
/// surface, and it is deliberately *not* a second source of truth:
///
///  * it never invents a state the server has not announced;
///  * every entry carries the server timestamp it arrived with, and an older
///    announcement is ignored — so a replayed or out-of-order socket frame (which
///    happens on a reconnect: Socket.IO can deliver a buffered `live:state: true`
///    after a newer `false`) can never resurrect a dead room;
///  * [reconcile] lets a fresh lobby fetch clear stale "ended" markers, so a DJ
///    who restarts a room with the same id is shown again.
///
/// ## Usage
///
/// ```dart
/// LivePresence.instance.attach(socket);           // once, at boot
///
/// AnimatedBuilder(
///   animation: LivePresence.instance,
///   builder: (context, _) => RoomCard(
///     room: room,
///     live: LivePresence.instance.isRoomLive(room),
///   ),
/// )
/// ```
class LivePresence extends ChangeNotifier {
  LivePresence._();

  static final LivePresence instance = LivePresence._();

  /// A room the server has announced as ended (or transiently hidden via `stale`).
  final Map<String, int> _endedAt = <String, int>{};

  /// A room confirmed **terminally** ended (`dj_ended`, `admin_stop`, `timeout`,
  /// or explicit `room:ended`). Transient `stale` network flaps and lobby
  /// `reconcile` pagination misses do NOT populate this map, so listeners are
  /// never falsely kicked out of a live room mid-session.
  final Map<String, int> _terminalEndedAt = <String, int>{};

  /// A room the server has announced as started, keyed by room id.
  final Map<String, int> _liveAt = <String, int>{};

  /// Which room each DJ is in, from `user:live` / `live:state`.
  final Map<String, String?> _userRoom = <String, String?>{};

  /// The highest server timestamp applied per room, so out-of-order frames lose.
  final Map<String, int> _appliedAt = <String, int>{};

  /// Ref-counted peer presence subscriptions (`presence:watch` / `presence:unwatch`).
  final Map<String, int> _watchCounts = <String, int>{};

  /// Latest online / lastSeenAt status per peer from `presence:state` & `user:presence`.
  final Map<String, ({bool online, int lastSeenAtMs})> _peerPresence =
      <String, ({bool online, int lastSeenAtMs})>{};

  SocketClient? _socket;
  final List<StreamSubscription<Map<String, dynamic>>> _subs =
      <StreamSubscription<Map<String, dynamic>>>[];
  StreamSubscription<void>? _authSub;

  /// Max userIds accepted per `presence:watch` frame by the server.
  static const int maxWatchBatchSize = 100;

  /// How long an "ended" marker is kept. Long enough to cover a slow refetch and
  /// a couple of retries; short enough that a room id reused later is shown again.
  static const Duration endedTtl = Duration(minutes: 12);

  /// Bumped on every applied change so a listener can cheaply detect "anything
  /// changed" without diffing the sets itself.
  int _revision = 0;
  int get revision => _revision;

  /// Diagnostics only.
  int get endedCount => _endedAt.length;

  /// Count of currently active (non-ended) live rooms known to this registry.
  int get liveRoomCount => _liveAt.keys.where((id) => !isRoomEnded(id)).length;

  /// Active DJ userIds whose room is currently live (and not ended).
  List<String> get liveUserIds => _userRoom.entries
      .where((e) => e.value != null && e.value!.isNotEmpty && !isRoomEnded(e.value!))
      .map((e) => e.key)
      .toList(growable: false);

  /// Active live room id for [userId], or null if not currently live.
  String? roomForUser(String userId) {
    final r = _userRoom[userId];
    if (r == null || r.isEmpty || isRoomEnded(r)) return null;
    return r;
  }

  bool get isAttached => _socket != null;

  /// Wires the registry to the socket bus. Idempotent: calling it twice (a hot
  /// reload, a second shell instance) must not double-subscribe.
  void attach(SocketClient socket) {
    if (identical(_socket, socket)) return;
    detach();
    _socket = socket;
    _subs.add(socket.onMap('live:state').listen(_onLiveState));
    _subs.add(socket.onMap('user:live').listen(_onUserLive));
    _subs.add(socket.onMap('room:ended').listen(_onRoomEnded));
    // `room:started` only reaches followers, but it is the cheapest positive
    // signal for a room that was previously marked ended, so it clears the mark.
    _subs.add(socket.onMap('room:started').listen(_onRoomStarted));
    // `rooms:changed` deliberately does NOT clear an ended marker: it carries no
    // authoritative per-room liveness, and clearing on it would resurrect the
    // very room the ended event just removed.
    _subs.add(socket.onMap('rooms:changed').listen(_onRoomsChanged));
    _subs.add(socket.onMap('presence:state').listen(_onPresenceState));
    _subs.add(socket.onMap('user:presence').listen(_onUserPresence));
    _authSub = socket.authenticated.listen((_) => _resubscribeWatchedPeers());
    _resubscribeWatchedPeers();
  }

  void detach() {
    if (_socket != null && _watchCounts.isNotEmpty) {
      _emitPresenceBatched(
        'presence:unwatch',
        _watchCounts.keys.toList(growable: false),
      );
    }
    unawaited(_authSub?.cancel());
    _authSub = null;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _socket = null;
  }

  @override
  void dispose() {
    detach();
    super.dispose();
  }

  // ------------------------------------------------------------------ queries

  /// True when the server has announced this room as ended (recently).
  bool isRoomEnded(String roomId) {
    final at = _endedAt[roomId];
    if (at == null) return false;
    if (_isStale(at)) {
      _endedAt.remove(roomId);
      _terminalEndedAt.remove(roomId);
      return false;
    }
    return true;
  }

  /// True ONLY when the room was confirmed terminally ended by the DJ, admin,
  /// or timeout (never from a transient `stale` blip or lobby reconcile miss).
  bool isRoomTerminallyEnded(String roomId) {
    final at = _terminalEndedAt[roomId];
    if (at == null) return false;
    if (_isStale(at)) {
      _terminalEndedAt.remove(roomId);
      return false;
    }
    return true;
  }

  /// True when [room] should be drawn as a live room.
  ///
  /// Combines the DTO's own `status`, the DTO's `djOnline` hint (v7 backends),
  /// and this registry. Deliberately conservative: an unknown room is trusted
  /// from its DTO, so a backend that predates every one of these fields still
  /// renders exactly as it did before.
  bool isRoomLive(Room room) {
    if (!room.isLive) return false;
    if (isRoomEnded(room.id)) return false;
    // `djOnline == false` means the server itself said the host is gone. Honour
    // it, unless a *newer* live:state has since said the room is back.
    if (!room.djOnline) {
      final liveAt = _liveAt[room.id];
      final endedAt = _endedAt[room.id];
      if (liveAt == null || (endedAt != null && endedAt > liveAt)) return false;
    }
    return true;
  }

  /// True when [userId] should be drawn with a LIVE ring.
  ///
  /// [hintRoomId] is the `liveRoomId` that came with the DTO. When the registry
  /// has a fresher opinion it wins, because a profile screen can hold a DTO that
  /// is minutes old.
  bool isUserLive(String userId, {String? hintRoomId}) {
    final knownRoom = _userRoom[userId];
    if (knownRoom == null) {
      // The registry has never heard of this user: fall back to whatever the DTO
      // said, and only veto it when that room is known to have ended.
      if (hintRoomId == null || hintRoomId.isEmpty) return false;
      return !isRoomEnded(hintRoomId);
    }
    if (knownRoom.isEmpty) return false;
    return !isRoomEnded(knownRoom);
  }

  // ----------------------------------------------------------------- mutations

  /// Marks a room ended locally. Called by the live-room controller the instant
  /// it handles `_handleEnded`, so the UI closes in the same frame rather than
  /// waiting for a socket round-trip.
  ///
  /// Pass [terminal]: `false` for transient `stale` DJ network drops so the room
  /// leaves lobby lists immediately without kicking in-room / mini-player listeners.
  void markEnded(String roomId, {int? serverTimeMs, bool terminal = true}) {
    if (roomId.isEmpty) return;
    final at = serverTimeMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_isOlderThanApplied(roomId, at)) return;
    _appliedAt[roomId] = at;
    _endedAt[roomId] = at;
    if (terminal) {
      _terminalEndedAt[roomId] = at;
    }
    _liveAt.remove(roomId);
    var changed = false;
    _userRoom.forEach((userId, room) {
      if (room == roomId) {
        _userRoom[userId] = null;
        changed = true;
      }
    });
    _bump();
    if (changed) notifyListeners();
  }

  /// Marks a room live locally (a gift of a fresh `room:started` or `live:state`).
  void markLive(String djId, String roomId, {int? serverTimeMs}) {
    if (roomId.isEmpty) return;
    final at = serverTimeMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_isOlderThanApplied(roomId, at)) return;
    _appliedAt[roomId] = at;
    _liveAt[roomId] = at;
    _endedAt.remove(roomId);
    _terminalEndedAt.remove(roomId);
    if (djId.isNotEmpty) _userRoom[djId] = roomId;
    _bump();
  }

  /// Drops every marker for a room (used when its recap is dismissed).
  void forget(String roomId) {
    _endedAt.remove(roomId);
    _terminalEndedAt.remove(roomId);
    _liveAt.remove(roomId);
    _appliedAt.remove(roomId);
    _userRoom.forEach((userId, room) {
      if (room == roomId) _userRoom[userId] = null;
    });
    _bump();
  }

  /// Reconciles the registry with an authoritative lobby page.
  ///
  /// * A room that is **in** the fresh page is live: any `ended` mark is cleared
  ///   (the DJ reopened, or the id got reused).
  /// * A room that was previously seen **live** but is now **absent** is marked
  ///   ended — this is what removes a ghost room from the follow rail when its
  ///   `room:ended` frame was missed during a reconnect.
  void reconcile(Iterable<Room> rooms) {
    var changed = false;
    final seen = <String>{};
    for (final room in rooms) {
      seen.add(room.id);
      if (!room.isLive || !room.djOnline) {
        if (room.isLive && !room.djOnline && !_endedAt.containsKey(room.id)) {
          _endedAt[room.id] = DateTime.now().millisecondsSinceEpoch;
          changed = true;
        }
        continue;
      }
      if (_endedAt.remove(room.id) != null) changed = true;
      _terminalEndedAt.remove(room.id);
      if (_liveAt[room.id] == null) {
        _liveAt[room.id] = DateTime.now().millisecondsSinceEpoch;
      }
      final djId = room.dj?.id ?? '';
      if (djId.isNotEmpty && _userRoom[djId] != room.id) {
        _userRoom[djId] = room.id;
        changed = true;
      }
    }
    // Previously-live rooms that vanished from an authoritative page are over.
    for (final roomId in _liveAt.keys.toList(growable: false)) {
      if (seen.contains(roomId)) continue;
      _liveAt.remove(roomId);
      _endedAt[roomId] = DateTime.now().millisecondsSinceEpoch;
      changed = true;
    }
    if (_endedAt.length > 400) _prune();
    if (changed) _bump();
  }

  /// Currently watched peer userIds (ref-count > 0).
  Set<String> get watchedUserIds => Set<String>.unmodifiable(_watchCounts.keys);

  /// True when `presence:state` / `user:presence` has reported at least one frame for [userId].
  bool hasPeerPresence(String userId) => _peerPresence.containsKey(userId);

  /// True when [userId] is currently online according to `presence:state` /
  /// `user:presence`.
  bool isUserOnline(String userId) => _peerPresence[userId]?.online == true;

  /// Last seen timestamp for [userId], if known.
  DateTime? userLastSeenAt(String userId) {
    final ms = _peerPresence[userId]?.lastSeenAtMs ?? 0;
    if (ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Subscribes to online/offline updates for [userIds] (ref-counted).
  ///
  /// Only ids transitioning from 0 -> 1 emit `presence:watch` so repeated
  /// callers never stack redundant subscriptions on the server socket.
  void watchUsers(Iterable<String> userIds) {
    final unique = _normalizePeerIds(userIds);
    if (unique.isEmpty) return;
    final newlyAdded = <String>[];
    for (final id in unique) {
      final prev = _watchCounts[id] ?? 0;
      _watchCounts[id] = prev + 1;
      if (prev == 0) newlyAdded.add(id);
    }
    if (newlyAdded.isNotEmpty) {
      _emitPresenceBatched('presence:watch', newlyAdded);
    }
  }

  /// Decrements watch ref-counts for [userIds] and emits `presence:unwatch`
  /// for every id that reaches zero so server socket rooms do not leak.
  void unwatchUsers(Iterable<String> userIds) {
    final unique = _normalizePeerIds(userIds);
    if (unique.isEmpty) return;
    final toUnwatch = <String>[];
    for (final id in unique) {
      final prev = _watchCounts[id];
      if (prev == null) continue;
      if (prev <= 1) {
        _watchCounts.remove(id);
        toUnwatch.add(id);
      } else {
        _watchCounts[id] = prev - 1;
      }
    }
    if (toUnwatch.isNotEmpty) {
      _emitPresenceBatched('presence:unwatch', toUnwatch);
    }
  }

  /// Convenience single-user watch returning an idempotent unsubscribe handle
  /// safe to call from `State.dispose()`.
  VoidCallback watchUser(String userId) {
    final id = userId.trim();
    if (id.isEmpty || id.length > 64) return () {};
    watchUsers(<String>[id]);
    var active = true;
    return () {
      if (!active) return;
      active = false;
      unwatchUsers(<String>[id]);
    };
  }

  /// Releases every active peer presence subscription and emits
  /// `presence:unwatch` for all watched ids.
  void unwatchAll() {
    if (_watchCounts.isEmpty) return;
    final ids = _watchCounts.keys.toList(growable: false);
    _watchCounts.clear();
    _emitPresenceBatched('presence:unwatch', ids);
  }

  /// Wipes everything — logout / account switch. A stale marker from the previous
  /// account must never hide a room from the next one.
  void reset() {
    unwatchAll();
    final had =
        _endedAt.isNotEmpty ||
        _terminalEndedAt.isNotEmpty ||
        _liveAt.isNotEmpty ||
        _userRoom.isNotEmpty ||
        _peerPresence.isNotEmpty;
    _endedAt.clear();
    _terminalEndedAt.clear();
    _liveAt.clear();
    _userRoom.clear();
    _appliedAt.clear();
    _peerPresence.clear();
    if (had) _bump();
  }

  // ------------------------------------------------------------------ handlers

  void _onLiveState(Map<String, dynamic> payload) {
    final roomId = '${payload['roomId'] ?? ''}';
    final djId = '${payload['djId'] ?? ''}';
    if (roomId.isEmpty) return;
    final isLive = payload['isLive'] == true;
    final serverTimeMs = (payload['serverTimeMs'] as num?)?.toInt();
    if (isLive) {
      markLive(djId, roomId, serverTimeMs: serverTimeMs);
    } else {
      // `stale` means "the DJ's transport blipped, but the room is not over yet":
      // hide from lobby lists immediately (`_endedAt`) WITHOUT marking it
      // terminally ended, so listeners currently in the room or mini-player are
      // never kicked out during a 1-second DJ reconnect.
      final reason = '${payload['reason'] ?? ''}';
      final isTerminal = reason != 'stale';
      markEnded(roomId, serverTimeMs: serverTimeMs, terminal: isTerminal);
      if (djId.isNotEmpty) _userRoom[djId] = null;
    }
  }

  void _onUserLive(Map<String, dynamic> payload) {
    final userId = '${payload['userId'] ?? ''}';
    if (userId.isEmpty) return;
    final isLive = payload['isLive'] == true;
    final roomId = payload['liveRoomId']?.toString() ?? payload['roomId']?.toString();
    final serverTimeMs = (payload['serverTimeMs'] as num?)?.toInt();
    if (isLive && roomId != null && roomId.isNotEmpty) {
      markLive(userId, roomId, serverTimeMs: serverTimeMs);
    } else {
      _userRoom[userId] = null;
      if (roomId != null && roomId.isNotEmpty) {
        // `user:live { isLive: false }` does not distinguish `stale` from
        // `dj_ended`; leave terminal status to `live:state` / `room:ended`.
        markEnded(roomId, serverTimeMs: serverTimeMs, terminal: false);
      } else {
        _bump();
      }
    }
  }

  void _onRoomEnded(Map<String, dynamic> payload) {
    final roomId = '${payload['roomId'] ?? ''}';
    if (roomId.isEmpty) return;
    markEnded(roomId, serverTimeMs: (payload['serverTimeMs'] as num?)?.toInt());
  }

  void _onRoomStarted(Map<String, dynamic> payload) {
    final roomId = '${payload['roomId'] ?? ''}';
    if (roomId.isEmpty) return;
    final rawRoom = payload['room'];
    final djId = rawRoom is Map
        ? '${(rawRoom['dj'] is Map ? (rawRoom['dj'] as Map)['id'] : null) ?? ''}'
        : '${payload['djId'] ?? ''}';
    markLive(djId, roomId, serverTimeMs: (payload['serverTimeMs'] as num?)?.toInt());
  }

  void _onRoomsChanged(Map<String, dynamic> payload) {
    // A `rooms:changed` with reason 'ended' is a weaker form of `live:state`
    // (some backend versions only send this). Apply it, but never let it *clear*
    // an ended marker: that would resurrect the room.
    final reason = '${payload['reason'] ?? ''}';
    if (reason != 'ended' && reason != 'reaped' && reason != 'stale') return;
    final roomId = '${payload['roomId'] ?? ''}';
    if (roomId.isEmpty) return;
    markEnded(roomId, serverTimeMs: (payload['serverTimeMs'] as num?)?.toInt());
  }

  void _onPresenceState(Map<String, dynamic> payload) {
    final states = payload['states'];
    if (states is! List) return;
    var changed = false;
    for (final raw in states) {
      if (raw is! Map) continue;
      final userId = '${raw['userId'] ?? ''}'.trim();
      if (userId.isEmpty) continue;
      final online = raw['online'] == true;
      final lastSeenAt = (raw['lastSeenAt'] as num?)?.toInt() ?? 0;
      final prev = _peerPresence[userId];
      if (prev == null ||
          prev.online != online ||
          prev.lastSeenAtMs != lastSeenAt) {
        _peerPresence[userId] = (online: online, lastSeenAtMs: lastSeenAt);
        changed = true;
      }
    }
    if (changed) _bump();
  }

  void _onUserPresence(Map<String, dynamic> payload) {
    final userId = '${payload['userId'] ?? ''}'.trim();
    if (userId.isEmpty) return;
    final online = payload['online'] == true;
    final lastSeenAt =
        (payload['lastSeenAt'] as num?)?.toInt() ??
        _peerPresence[userId]?.lastSeenAtMs ??
        0;
    final prev = _peerPresence[userId];
    if (prev != null &&
        prev.online == online &&
        prev.lastSeenAtMs == lastSeenAt) {
      return;
    }
    _peerPresence[userId] = (online: online, lastSeenAtMs: lastSeenAt);
    _bump();
  }

  void _resubscribeWatchedPeers() {
    if (_socket == null || _watchCounts.isEmpty) return;
    _emitPresenceBatched(
      'presence:watch',
      _watchCounts.keys.toList(growable: false),
    );
  }

  void _emitPresenceBatched(String event, List<String> userIds) {
    final socket = _socket;
    if (socket == null || userIds.isEmpty) return;
    for (var i = 0; i < userIds.length; i += maxWatchBatchSize) {
      final end = (i + maxWatchBatchSize > userIds.length)
          ? userIds.length
          : i + maxWatchBatchSize;
      socket.emit(event, <String, dynamic>{
        'userIds': userIds.sublist(i, end),
      });
    }
  }

  static Set<String> _normalizePeerIds(Iterable<String> raw) {
    final out = <String>{};
    for (final item in raw) {
      final trimmed = item.trim();
      if (trimmed.isNotEmpty && trimmed.length <= 64) {
        out.add(trimmed);
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ internals

  bool _isStale(int atMs) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return now - atMs > endedTtl.inMilliseconds;
  }

  bool _isOlderThanApplied(String roomId, int atMs) {
    final applied = _appliedAt[roomId];
    if (applied == null) return false;
    return atMs < applied;
  }

  void _prune() {
    _endedAt.removeWhere((_, at) => _isStale(at));
  }

  void _bump() {
    _revision++;
    notifyListeners();
  }
}
