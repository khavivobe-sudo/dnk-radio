import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../models/models.dart';
import 'live_presence_state.dart';

/// Contract implemented by the live-room audio engine (`features/live`).
///
/// The mini-player shell and the background-audio host only ever talk to this
/// interface, which keeps navigation state and the realtime engine decoupled:
/// the engine keeps running (audio alive) while the user browses Home, Feed or
/// Profile, and the shell renders the floating bar from it.
abstract class LiveAudioSession extends ChangeNotifier {
  /// Room currently being listened to (null when nothing is active).
  Room? get room;

  /// True while the user is on the mic (DJ or seated co-host).
  bool get isMicOn;

  /// True when the realtime audio transport is healthy.
  bool get isConnected;

  /// True while the transport is recovering from a network flap — the UI shows
  /// a subtle “đang kết nối lại” pill but keeps the room and never errors out.
  bool get isReconnecting;

  /// True while the app is deliberately muted by the user.
  bool get isMuted;

  /// Elapsed live time (for the mini-player and lock-screen metadata).
  Duration get elapsed;

  /// Opens/navigates to the full live-room UI.
  void expand();

  /// Collapses the full UI back to the mini-player (audio continues).
  void collapse();

  Future<void> setMuted(bool muted);

  Future<void> toggleMic(bool on);

  /// Fully leaves the room: stops audio, disconnects transport, clears state.
  Future<void> leaveRoom();

  /// Called by the shell before app exit / logout.
  Future<void> disposeSession();
}

/// Global mini-player state: which session is alive + whether its full-screen
/// UI is on top. The bottom navigation shell renders the bar from here.
class MiniPlayerState extends ChangeNotifier {
  LiveAudioSession? _session;

  LiveAudioSession? get session => _session;
  bool get hasSession => _session != null;
  Room? get room => _session?.room;

  /// True when the full live-room route is currently on top.
  bool _expanded = false;
  bool get isExpanded => _expanded;

  /// True while a `leaveRoom()` triggered by [LivePresence] is in flight, so the
  /// auto-detach cannot race a user-initiated leave (or re-enter itself).
  bool _autoDetaching = false;

  MiniPlayerState() {
    LivePresence.instance.addListener(_onLivePresenceChanged);
  }

  /// The whole point of the mini-player: a listener can minimise a room and keep
  /// hearing it. That means it is also the one surface with no screen of its own
  /// to re-read `status` from, so it must react to the server's `live:state`
  /// broadcast itself.
  ///
  /// Before v7.0.0 nothing did this: a minimised room whose DJ had ended kept the
  /// floating bar on screen (and, on Android, kept the media notification alive)
  /// until the user navigated back into a dead room and saw the recap. That is the
  /// "tắt live nó vẫn hiện" report.
  void _onLivePresenceChanged() {
    final current = _session;
    if (current == null || _autoDetaching) return;
    // CRITICAL: When the full LiveRoomPage is currently mounted on top
    // (`_expanded == true`), LiveRoomPage + LiveRoomController own the room
    // lifecycle — they handle `room:ended`, show the DJ-closed notification
    // dialog + recap sheet, and never silently kick the viewer to the lobby!
    if (_expanded) return;
    final roomId = current.room?.id ?? '';
    if (roomId.isEmpty) return;
    // Only auto-detach a collapsed mini-player on a CONFIRMED terminal room end
    // (`dj_ended`, `admin_stop`, `timeout`, or explicit `room:ended`) — NEVER on
    // a transient `stale` DJ network blip or lobby `reconcile` pagination miss.
    if (!LivePresence.instance.isRoomTerminallyEnded(roomId)) return;
    final endedRoom = current.room;
    _autoDetaching = true;
    _expanded = false;
    notifyListeners();
    // Detach first so every widget rebuilding off `hasSession` collapses in this
    // frame, then let the session tear its own audio down and inform the user.
    final leaving = _session;
    _session = null;
    leaving?.removeListener(_onSessionChanged);
    notifyListeners();
    final djName = endedRoom?.dj?.displayName.trim() ?? '';
    final title = endedRoom?.title.trim() ?? '';
    final notice = djName.isNotEmpty
        ? 'DJ $djName đã kết thúc phòng Live${title.isNotEmpty ? ' "$title"' : ''}.'
        : 'Phòng Live đã kết thúc.';
    AppNav.snack(notice);
    Future<void>(() async {
      try {
        await leaving?.leaveRoom();
        await leaving?.disposeSession();
      } catch (_) {
        // A dead room's leave call may 410 — that is success for our purposes.
      } finally {
        _autoDetaching = false;
      }
    });
  }

  /// Attach a freshly created engine (called by the live room route).
  void attach(LiveAudioSession session) {
    if (identical(_session, session)) return;
    _session?.removeListener(_onSessionChanged);
    _session = session;
    _session!.addListener(_onSessionChanged);
    _expanded = true;
    notifyListeners();
  }

  void setExpanded(bool v) {
    if (_expanded == v) return;
    _expanded = v;
    notifyListeners();
  }

  void expand() {
    _expanded = true;
    _session?.expand();
    notifyListeners();
  }

  void collapse() {
    _expanded = false;
    _session?.collapse();
    notifyListeners();
  }

  /// Detaches [session] from the mini-player bar without disposing it (used
  /// when a room ends/kicks while the full room page is still showing its exit
  /// dialog; the page disposes the controller on unmount).
  void detach(LiveAudioSession session) {
    if (!identical(_session, session)) return;
    _session = null;
    _expanded = false;
    session.removeListener(_onSessionChanged);
    notifyListeners();
  }

  Future<void> leaveRoom() async {
    final s = _session;
    _session = null;
    _expanded = false;
    s?.removeListener(_onSessionChanged);
    notifyListeners();
    if (s == null) return;
    try {
      await s.leaveRoom();
    } finally {
      await s.disposeSession();
    }
  }

  void _onSessionChanged() => notifyListeners();

  @override
  void dispose() {
    LivePresence.instance.removeListener(_onLivePresenceChanged);
    _session?.removeListener(_onSessionChanged);
    super.dispose();
  }
}
