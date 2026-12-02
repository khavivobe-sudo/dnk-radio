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

  /// A room the server has announced as ended.
  final Map<String, int> _endedAt = <String, int>{};

  /// A room the server has announced as started, keyed by room id.
  final Map<String, int> _liveAt = <String, int>{};

  /// Which room each DJ is in, from `user:live` / `live:state`.
  final Map<String, String?> _userRoom = <String, String?>{};

  /// The highest server timestamp applied per room, so out-of-order frames lose.
  final Map<String, int> _appliedAt = <String, int>{};

  SocketClient? _socket;
  final List<StreamSubscription<Map<String, dynamic>>> _subs =
      <StreamSubscription<Map<String, dynamic>>>[];

  /// How long an "ended" marker is kept. Long enough to cover a slow refetch and
  /// a couple of retries; short enough that a room id reused later is shown again.
  static const Duration endedTtl = Duration(minutes: 12);

  /// Bumped on every applied change so a listener can cheaply detect "anything
  /// changed" without diffing the sets itself.
  int _revision = 0;
  int get revision => _revision;

  /// Diagnostics only.
  int get endedCount => _endedAt.length;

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
  }

  void detach() {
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
  void markEnded(String roomId, {int? serverTimeMs}) {
    if (roomId.isEmpty) return;
    final at = serverTimeMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_isOlderThanApplied(roomId, at)) return;
    _appliedAt[roomId] = at;
    _endedAt[roomId] = at;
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
    if (djId.isNotEmpty) _userRoom[djId] = roomId;
    _bump();
  }

  /// Drops every marker for a room (used when its recap is dismissed).
  void forget(String roomId) {
    _endedAt.remove(roomId);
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

  /// Wipes everything — logout / account switch. A stale marker from the previous
  /// account must never hide a room from the next one.
  void reset() {
    final had = _endedAt.isNotEmpty || _liveAt.isNotEmpty || _userRoom.isNotEmpty;
    _endedAt.clear();
    _liveAt.clear();
    _userRoom.clear();
    _appliedAt.clear();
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
      // `stale` means "the DJ's transport died, but the room is not over yet".
      // Mark it ended anyway: the room must leave every list immediately, and if
      // the DJ comes back a newer `isLive: true` (with a higher timestamp) puts
      // it right back.
      markEnded(roomId, serverTimeMs: serverTimeMs);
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
        markEnded(roomId, serverTimeMs: serverTimeMs);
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
