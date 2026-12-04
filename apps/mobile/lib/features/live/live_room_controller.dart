import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show BuildContext;
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/socket_client.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/app_settings.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/state/mini_player.dart';
import '../../core/utils/formatters.dart';
import '../../services/audio/background_audio_handler.dart';
import '../../services/audio/live_audio_engine.dart';
import '../../services/audio/audio_level_relay.dart';
import '../../services/audio/media_engine_adapter.dart';
import '../../services/audio/mic_profile.dart' show LatencyMode, VoicePreset;
import '../gift/gift_sound_service.dart' show GiftRoomDucker, attachGiftRoomDucker;
import '../gift/vap_pag_gift_queue.dart';
import '../social/decree147_gate.dart' show isDecree147Error;
import 'live_pro_api.dart';
import 'live_music_controller.dart' show LiveMusicController, RoomMusicState;
import 'v6_highload_room_engine.dart';
import 'widgets/live_controls.dart';
import 'widgets/chat_voice_bubble.dart';
import 'widgets/floating_reactions.dart' show LiveReactionTap;
import 'widgets/live_toast_layer.dart' show LiveToastEvent, LiveToastKind;


/// A pending "xin lên ghế" request, shown to the DJ in a bottom sheet.
class SeatRequest {
  const SeatRequest({required this.seatIndex, required this.user, required this.at});

  final int seatIndex;
  final User user;
  final DateTime at;
}

/// Active gift combo summary pushed by `gift:combo`.
class RoomGiftCombo {
  const RoomGiftCombo({
    required this.comboId,
    required this.comboSeq,
    required this.giftCode,
    required this.count,
    required this.senderId,
    this.bonusMultiplier = 1,
  });

  final String comboId;
  final int comboSeq;
  final String giftCode;
  final int count;
  final String senderId;
  final int bonusMultiplier;
}

/// An invitation the current user received for a seat.
class SeatInvite {
  const SeatInvite({required this.seatIndex, required this.by, required this.at});

  final int seatIndex;
  final User by;
  final DateTime at;
}

/// The live-room brain: owns the REST join, the Socket.IO room subscription,
/// the WebRTC transport, all room state, and implements the shell-facing
/// [LiveAudioSession] contract so audio survives route changes (mini-player).
///
/// It is deliberately a plain `ChangeNotifier` with small, boring methods so
/// the page can rebuild only the slices it needs:
///  * chat rows listen to [messagesListenable] (never rebuilds the room),
///  * hearts particles listen to [heartPulses],
///  * everything else listens to this notifier.
///
/// Created through [LiveRoomController.open] so that pushing/popping the room
/// route never tears the audio session down; only [leaveRoom] does.
class LiveRoomController extends ChangeNotifier implements LiveAudioSession, HeartSender {
  LiveRoomController({
    required this.args,
    required this.api,
    required this.socket,
    required this.auth,
    required this.settings,
    required this.miniPlayer,
    LiveAudioEngine? engine,
  }) : _providedEngine = engine {
    _wireSocket();
  }

  /// The currently alive session (there is at most one live room at a time).
  static LiveRoomController? current;

  /// True while a live-room route is mounted or about to be pushed — used by
  /// [MiniPlayerBar] to guarantee a single push for a tap.
  static bool get routeOpenOrOpening => (current?._routeOpen ?? false) || (current?._routeOpening ?? false);

  /// Opens (or re-opens) the room. Joins, attaches to the mini-player and keeps
  /// the session alive; safe to call from a page `initState`.
  static Future<LiveRoomController> open(BuildContext context, LiveRoomArgs args) async {
    final services = context.dnk;
    final mini = services.miniPlayer;
    final auth = Provider.of<AuthState>(context, listen: false);

    final existing = current;
    if (existing != null && existing.roomId == args.roomId && !existing._disposed && !existing._ended) {
      if (!identical(mini.session, existing)) mini.attach(existing);
      existing._routeOpen = true;
      existing._resumeAfterRouteReturn();
      return existing;
    }
    if (existing != null) {
      await existing.disposeSession();
    }

    final controller = LiveRoomController(
      args: args,
      api: services.api,
      socket: services.socket,
      auth: auth,
      settings: services.settings,
      miniPlayer: mini,
    );
    current = controller;
    controller._routeOpen = true;
    mini.attach(controller);
    await controller.start();
    return controller;
  }

  // ------------------------------------------------------------------ identity
  final LiveRoomArgs args;
  final ApiClient api;
  final SocketClient socket;
  final AuthState auth;
  final AppSettings settings;
  final MiniPlayerState miniPlayer;
  final LiveAudioEngine? _providedEngine;

  String get roomId => args.roomId;
  bool get isHost => args.isHost;

  String get myId => auth.user?.id ?? '';
  User? get me => auth.user;
  bool get ghostMode => auth.user?.ghostMode ?? false;

  /// DJ-only room switch: announce "X joined" in chat and as a toast.
  /// Server-enforced (PATCH /rooms/:id/notice); the UI simply mirrors it.
  bool joinNotice = true;

  Future<bool> setJoinNotice(bool enabled) async {
    if (!isDj) return joinNotice;
    final previous = joinNotice;
    joinNotice = enabled;
    notifyListeners();
    try {
      joinNotice = await api.setRoomJoinNotice(roomId, enabled);
    } catch (_) {
      joinNotice = previous;
    }
    notifyListeners();
    return joinNotice;
  }

  // ------------------------------------------------------------------ room state
  Room? _room;
  List<Seat> _seats = const <Seat>[];
  int _viewerCount = 0;
  int _heartsTotal = 0;
  int _mySeatIndex = -1;
  DateTime? _startedAt;
  DateTime? _joinedAt;

  bool _joined = false;
  bool _joining = false;
  bool _fatal = false;
  bool _reconnecting = false;
  bool _muted = false;
  bool _micOn = false;
  bool _micPermissionDenied = false;
  bool _ended = false;
  bool _endByAdmin = false;
  bool _kicked = false;
  bool _kickedBanned = false;
  String? _kickedReason;
  bool _voluntaryLeave = false;
  bool _leaving = false;
  bool _disposed = false;
  bool _routeOpen = false;
  bool _routeOpening = false;
  bool _pageAttached = false;
  String? _error;
  String? _endMessage;

  @override
  Room? get room => _room;
  List<Seat> get seats => List<Seat>.unmodifiable(_seats);
  int get viewerCount => _viewerCount;
  int get heartsTotal => _heartsTotal;
  int get mySeatIndex => _mySeatIndex;
  bool get isDj => _room?.dj?.id == myId && myId.isNotEmpty;
  bool get isManager => _room?.isManager(myId) ?? false;
  bool get canModerate => isDj || isManager;
  List<String> get managerIds => _room?.managerIds ?? const <String>[];
  bool isUserManager(String? userId) => _room?.isManager(userId) ?? false;
  bool isUserDj(String? userId) =>
      userId != null && userId.isNotEmpty && _room?.dj?.id == userId;

  /// True when the current user may kick/mute/manage seats for [targetUserId].
  /// DJ can moderate anyone except themselves; managers can moderate listeners
  /// and seated guests, except the DJ, other managers, and themselves.
  bool canModerateTarget(String? targetUserId) {
    if (targetUserId == null || targetUserId.isEmpty || targetUserId == myId) {
      return false;
    }
    if (isUserDj(targetUserId)) return false;
    if (isDj) return true;
    if (isManager) return !isUserManager(targetUserId);
    return false;
  }

  bool get isSeated => _mySeatIndex >= 0;
  bool get canPublish => isDj || isSeated;
  bool get joined => _joined;
  bool get joining => _joining;
  bool get fatal => _fatal;
  String? get error => _error;
  bool get micPermissionDenied => _micPermissionDenied;
  bool get isEnded => _ended;
  bool get endedByAdmin => _endByAdmin;
  bool get wasKicked => _kicked;
  bool get kickedBanned => _kickedBanned;
  String? get kickedReason => _kickedReason;

  /// True when the user chose to leave (so the page must not show an "ended"
  /// dialog — it simply pops back to the shell).
  bool get leftVoluntarily => _voluntaryLeave;
  String? get endMessage => _endMessage;
  bool get isClosed => _disposed;
  bool get isRouteOpen => _routeOpen;
  bool get isPageAttached => _pageAttached;

  /// Marks that a mounted [LiveRoomPage] is currently listening to this
  /// controller (so disposal waits until the page unmounts its listeners).
  void attachPage() {
    _pageAttached = true;
    setRouteOpen(true);
  }

  /// Called from `LiveRoomPage.dispose()` after removing its listener.
  /// If the room already ended, disposes on the next microtask (right after
  /// child `ValueListenableBuilder` widgets finish detaching).
  void detachPage() {
    _pageAttached = false;
    if (!_ended && !_disposed) {
      setRouteOpen(false);
    } else if (_ended && !_disposed) {
      scheduleMicrotask(() {
        if (!_disposed && _ended && !_pageAttached) {
          dispose();
        }
      });
    }
  }
  List<GiftDef> gifts = const <GiftDef>[];
  final Set<String> _vapPagCodes = <String>{};

  // ---- v6.0 High-Load, Audio Routing, VAP/PAG 3D Queue & Sleep Timer ----
  final AudioDeviceRouter audioDeviceRouter = AudioDeviceRouter();
  AudioBroadcastMode broadcastMode = AudioBroadcastMode.speechMono;
  late final VapPagGiftPlaybackQueue vapPagGiftQueue = VapPagGiftPlaybackQueue();
  late final MicroBatchRoomDecoder microBatchDecoder = MicroBatchRoomDecoder(
    currentUserId: myId,
  );
  late final SleepTimerController sleepTimer = SleepTimerController(
    onExpired: () {
      unawaited(setMuted(true));
      AppNav.snack('Đã tự động tắt âm theo hẹn giờ ngủ.');
    },
  );
  final ValueNotifier<String?> globalMarqueeBanner = ValueNotifier<String?>(null);
  Timer? _marqueeClearTimer;

  String get title => _room?.title ?? 'Phòng Live';
  String get djName => _room?.dj?.displayName ?? 'DJ';
  String get coverUrl => api.absoluteUrl(_room?.coverUrl);

  /// Live elapsed time, used by the top bar, mini-player and lock-screen.
  @override
  Duration get elapsed {
    final start = _startedAt ?? _joinedAt;
    if (start == null) return Duration.zero;
    final d = DateTime.now().difference(start);
    return d.isNegative ? Duration.zero : d;
  }

  String get elapsedLabel => formatElapsed(_startedAt ?? _joinedAt);

  // LiveAudioSession surface
  @override
  bool get isMicOn => _micOn;
  @override
  bool get isConnected => !_disposed && (_engine?.connected ?? false);
  @override
  bool get isReconnecting => _reconnecting;

  /// Current engine transport state, for UI that must distinguish
  /// "connecting/failed" from a healthy-but-silent room.
  ///
  /// [isConnected]/[isReconnecting] are booleans and cannot express
  /// "the mesh has given up"; this exposes the engine enum directly so the
  /// reconnect banner can stay up permanently on a hard failure.
  AudioEngineState get engineState => _engine?.state ?? AudioEngineState.idle;
  int get retryCount => _engine?.retryCount ?? 0;
  double get micGain => _engine?.micGain ?? 1.0;
  @override
  bool get isMuted => _muted;
  bool get isExpanded => _routeOpen;

  /// Round-trip time to the best peer, in ms (`null` until stats arrive).
  /// Per-speaker levels, published by each member and merged locally.
  ///
  /// Distinct from [audioLevel], which is the aggregate room loudness: this is the
  /// map a seat uses to show *who* is speaking and how loudly.
  AudioLevelRelay? _levelRelay;

  /// Per-user audio levels, 0..1. Empty until the relay starts.
  Stream<Map<String, double>> get peerLevels =>
      _levelRelay?.levels ?? const Stream<Map<String, double>>.empty();

  /// Synchronous snapshot of [peerLevels] for a `build`.
  Map<String, double> get peerLevelsSnapshot =>
      _levelRelay?.snapshot ?? const <String, double>{};

  /// Room output level 0..1 for the stage bloom / visualisers.
  ///
  /// Forwarded from the audio engine's 10 Hz meter. Zero when no engine is
  /// attached (preview, tests) so a visualiser simply rests.
  double get audioLevel => _engine?.audioLevel ?? 0.0;

  // ------------------------------------------------- mic test (v3.11.0)
  //
  // `micLevel` is a polled snapshot, which is fine for a ring glow but useless
  // for a live meter: the mic-test sheet needs a stream so it can show the level
  // move while the user talks, and needs to be able to drive that stream from a
  // fake in tests. The engine already pushes every level update through
  // `levelSink`, so this is a fan-out of an existing signal — no new polling.
  final StreamController<double> _micLevelCtrl =
      StreamController<double>.broadcast();

  /// Local microphone level, 0..1, emitted at the engine's meter rate (~10 Hz).
  ///
  /// Broadcast so the sheet and any future meter can listen at once. Empty when
  /// the engine has not started; the sheet handles that by timing out to
  /// `unknown` rather than hanging.
  Stream<double> get micLevelStream => _micLevelCtrl.stream;

  /// True when the OS has granted the microphone (or the platform prompts).
  ///
  /// The sheet uses this to short-circuit to `unknown` instead of asking the user
  /// to talk into a mic that will never produce a sample.
  bool get hasMicPermission => _micPermissionGranted;
  bool _micPermissionGranted = true;

  void _publishMicLevel(double level) {
    // Mirror the local mic level into the relay so the room can see it even on
    // platforms where peers cannot read our `inbound-rtp` report (SFU bridge).
    _levelRelay?.setOwnLevel(level);
    if (_disposed || _micLevelCtrl.isClosed) return;
    _micLevelCtrl.add(level);
  }

  /// Feeds the engine's per-peer measurement into the relay.
  ///
  /// The relay merges these local readings with relayed ones (local wins) and
  /// exposes the result as [peerLevels] / [peerLevelsSnapshot]. SeatView reads
  /// that, so a quiet guest and a loud guest finally render differently.
  ///
  /// Also drives the relay's `tick()`: the engine calls this every 100 ms
  /// unconditionally, which is exactly the cadence the relay needs to expire
  /// stale relayed peers. Without it a peer that disconnected would hold its last
  /// level forever and its seat would stay lit.
  void _publishPeerLevels(Map<String, double> levels) {
    final relay = _levelRelay;
    if (relay == null) return;
    for (final entry in levels.entries) {
      relay.setLocalLevel(entry.key, entry.value);
    }
    relay.tick();
  }

  /// Requests the seat **after** a microphone check (v3.11.0).
  ///
  /// The old path called `requestSeat` immediately, so a user with a dead mic
  /// found out only after the DJ approved them and they were on air. Now the
  /// caller shows the mic-test sheet and this method gates the request on it.
  ///
  /// Returns `true` when the seat request was actually sent.
  Future<bool> testMicThenRequestSeat(
    int index, {
    required Future<bool?> Function(Stream<double> levelStream, bool permissionGranted) confirm,
  }) async {
    if (micRequestsBlocked) {
      AppNav.snack('Phòng đang ở chế độ chỉ nghe.', isError: true);
      return false;
    }
    // Ask for permission *before* the sheet and start a local-only mic preview
    // loopback so `MicTestSheet` measures real hardware microphone RMS instead
    // of dead silence while the listener's room mic is still off.
    _micPermissionGranted = await _ensureMicPermission();
    var previewStarted = false;
    if (_micPermissionGranted && !_micOn) {
      try {
        previewStarted = await (_engine?.startMicPreview() ?? Future<bool>.value(false));
      } catch (_) {
        previewStarted = false;
      }
    }
    bool? proceed;
    try {
      proceed = await confirm(micLevelStream, _micPermissionGranted);
    } finally {
      if (previewStarted) {
        unawaited(_engine?.stopMicPreview().catchError((Object _) {}));
      }
    }
    if (proceed != true || _disposed) return false;
    await requestSeat(index);
    return true;
  }


  /// Local microphone level 0..1.
  double get micLevel => _engine?.micLevel ?? 0.0;

  double? get rttMs => _engine?.rttMs;

  /// Estimated playout delay in ms from the jitter buffer, when the platform
  /// reports it. `null` means "not measured", never "zero".
  double? get latencyEstimateMs => _engine?.latencyEstimateMs;

  /// The latency/stability mode this room is running with.
  LatencyMode get latencyMode => _engine?.latencyMode ?? settings.latencyMode;

  /// The jitter buffer the engine is currently asking the far end for (ms).
  ///
  /// Starts at [latencyMode]'s floor and rises only when the measured path
  /// degrades — so a listener on good Wi-Fi sits at the floor and a listener on
  /// a loaded mobile link gets the headroom it needs, without either of them
  /// touching a setting.
  int get adaptiveJitterTargetMs =>
      _engine?.adaptiveJitterTargetMs ?? settings.jitterTargetMs;

  /// True when the last network sample looked congested.
  bool get networkStressed => _engine?.networkStressed ?? false;

  /// Whether room audio is on the loudspeaker rather than the earpiece.
  bool get speakerOn => _engine?.speakerOn ?? true;

  /// True where the platform can actually route between speaker and earpiece.
  bool get canSwitchSpeaker => _engine?.speakerSwitchSupported ?? false;

  /// Routes room audio to the loudspeaker or the earpiece.
  Future<void> setSpeakerOn(bool on) async {
    if (speakerOn == on) return;
    await _engine?.setSpeakerOn(on);
    if (!_disposed) notifyListeners();
  }

  /// Applies a latency mode chosen in settings to the running room.
  ///
  /// Called by the settings screen when the user flips the switch mid-session, so
  /// the change is audible immediately instead of on the next room entry.
  Future<void> applyLatencyMode(LatencyMode mode) async {
    final engine = _engine;
    if (engine == null) return;
    await engine.applyLatencyMode(mode);
    notifyListeners();
  }

  /// Bounded (≤150) conversation ring buffer for the overlay; isolated so a
  /// chat message never rebuilds the whole room (GEMINI.md §3).
  final ValueNotifier<List<ChatMessage>> _messages = ValueNotifier<List<ChatMessage>>(const <ChatMessage>[]);
  ValueListenable<List<ChatMessage>> get messagesListenable => _messages;
  List<ChatMessage> get messages => _messages.value;

  /// Increments on every heart (local tap or remote fan) — drives the particle
  /// layer without rebuilding anything else.
  final ValueNotifier<int> heartPulses = ValueNotifier<int>(0);

  /// Latest floating-reaction tap (v3.10.0). Drives `FloatingReactionLayer`
  /// through a `ValueListenable` for the same reason as [heartPulses]: dozens of
  /// emoji per second must never rebuild the room tree.
  ///
  /// The server broadcasts with `emitRoomExcept(sender)`, so the author's own tap
  /// is spawned locally here — waiting for an echo would show nothing at all.
  final ValueNotifier<LiveReactionTap?> reactionTap = ValueNotifier<LiveReactionTap?>(null);

  /// Sends one floating reaction (v3.10.0).
  ///
  /// Spawns the emoji locally first so the tap feels instant, then emits the
  /// socket event for everyone else. Rate limiting is entirely server-side
  /// (burst 8, refill 4/s) and drops silently, so there is nothing to handle.
  void sendReaction(String emoji) {
    if (!_joined || _ended) return;
    final glyph = emoji.trim();
    if (glyph.isEmpty || glyph.length > 8) return;
    _spawnReaction(
      LiveReactionTap(emoji: glyph, isMine: true),
    );
    try {
      socket.emit('room:reaction', <String, dynamic>{'roomId': roomId, 'emoji': glyph});
    } catch (_) {
      // Offline: the local particles still played, which is the right fallback.
    }
  }

  /// Applies a reaction broadcast from another viewer.
  void _onRoomReaction(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    if (payload['roomId'] != roomId) return;
    final emoji = payload['emoji'];
    if (emoji is! String || emoji.isEmpty || emoji.length > 8) return;
    final count = payload['count'];
    final name = payload['displayName'];
    _spawnReaction(
      LiveReactionTap(
        emoji: emoji,
        count: count is num ? count.toInt().clamp(1, 5) : 1,
        displayName: name is String && name.trim().isNotEmpty ? name.trim() : null,
      ),
    );
  }

  void _spawnReaction(LiveReactionTap tap) {
    // A fresh object every time, even for the same emoji: the layer reacts to
    // value changes, so reusing an identical instance would be a silent no-op.
    reactionTap.value = tap;
  }

  final StreamController<GiftEvent> _giftCtrl = StreamController<GiftEvent>.broadcast();
  Stream<GiftEvent> get giftEvents => _giftCtrl.stream;

  /// Live reaction toasts (gift banners, milestones, seat/mic changes).
  ///
  /// Kept as a broadcast stream rather than `notifyListeners()` on purpose: a
  /// toast arrives several times a minute in a busy room, and rebuilding the whole
  /// room widget tree for each one would drop frames during the gift effects that
  /// are the whole point of the room. `LiveToastLayer` listens to this stream and
  /// rebuilds only its own column.
  final StreamController<LiveToastEvent> _toastCtrl =
      StreamController<LiveToastEvent>.broadcast();
  Stream<LiveToastEvent> get liveToasts => _toastCtrl.stream;
  void _pushToast(LiveToastEvent event) {
    if (_disposed || _toastCtrl.isClosed) return;
    _toastCtrl.add(event);
  }

  // ------------------------------------------------- room music (v3.5.0)

  /// Broadcast stream of the room's background-music state.
  ///
  /// A stream rather than `notifyListeners()` because the music controller needs
  /// every transition (play/pause/seek) but the room widget tree does not: the
  /// player bar lives in its own sheet and must not rebuild the stage on each
  /// one-second tick.
  final StreamController<RoomMusicState?> _musicCtrl =
      StreamController<RoomMusicState?>.broadcast();
  Stream<RoomMusicState?> get roomMusicStream => _musicCtrl.stream;

  /// Last known music state (null = no track).
  RoomMusicState? _musicState;
  RoomMusicState? get roomMusic => _musicState;

  /// True when the current user is the DJ and may therefore control the music.
  bool get canControlMusic => isDj;

  /// Plays the room's soundtrack locally, in sync with everyone else.
  ///
  /// Owned by the room (not the sheet) on purpose: the music must keep playing
  /// while the sheet is closed and must survive the route being backgrounded
  /// into the mini-player, exactly like the voice engine.
  LiveMusicController? _music;
  LiveMusicController get music => _music ??= LiveMusicController(clock: socket.clock);

  /// Extracts the music state from a socket payload.
  ///
  /// The server sends `music` (the full row: includes `roomId`, `djName`,
  /// `updatedAt`) *and* `track` (the compact spec shape). Preferring `music` and
  /// falling back to `track` keeps this working against either shape, including
  /// the older docs' `{track: {...}}`-only contract.
  static RoomMusicState? _parseMusicPayload(Map<String, dynamic> payload) {
    return RoomMusicState.tryParse(payload['music']) ??
        RoomMusicState.tryParse(payload['track']);
  }

  void _publishMusic(RoomMusicState? state) {
    if (_disposed || (_ended && state != null)) return;
    _musicState = state;
    if (!_musicCtrl.isClosed) _musicCtrl.add(state);
    // The player is driven from here (not from the sheet) so that a state that
    // arrives while the sheet is closed still lands in the audio player.
    if (state == null && _music == null) return;
    unawaited(music.applyState(state));
  }

  void _onRoomMusic(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    if (!_belongsToThisRoom(payload)) return;
    _publishMusic(_parseMusicPayload(payload));
  }

  void _onRoomMusicControl(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    if (!_belongsToThisRoom(payload)) return;
    final state = _parseMusicPayload(payload);
    if (state == null) {
      // A control event for a track we never saw (e.g. we joined mid-flight and
      // missed `room:music`): re-read the authoritative row instead of guessing.
      unawaited(refreshRoomMusic());
      return;
    }
    _publishMusic(state);
  }

  void _onRoomMusicStop(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    if (!_belongsToThisRoom(payload)) return;
    _publishMusic(null);
  }

  /// Pulls the current track from the server (used on open and on resync).
  Future<void> refreshRoomMusic() async {
    if (_ended || _disposed) return;
    try {
      final json = await api.getRoomMusic(roomId);
      if (_ended || _disposed) return;
      _publishMusic(RoomMusicState.tryParse(json['track']));
    } catch (e) {
      // An older backend has no `/music` route: 404 just means "no music".
      debugPrint('LiveRoomController.refreshRoomMusic ignored: $e');
    }
  }

  final StreamController<SeatRequest> _seatRequestCtrl = StreamController<SeatRequest>.broadcast();
  Stream<SeatRequest> get seatRequests => _seatRequestCtrl.stream;

  final List<SeatRequest> _pendingRequests = <SeatRequest>[];
  List<SeatRequest> get pendingSeatRequests => List<SeatRequest>.unmodifiable(_pendingRequests);
  int get pendingRequestCount => _pendingRequests.length;

  SeatInvite? _pendingInvite;
  SeatInvite? get pendingInvite => _pendingInvite;

  static const int _maxMessages = 150;

  /// Fires when a live action (chat, seat request, image comment, v6 gift) is
  /// gated by Decree 147 (`details.decree147`), so the room page opens the OTP
  /// verification sheet cleanly without false positives on unrelated 403s.
  final StreamController<ApiException> _decree147Ctrl =
      StreamController<ApiException>.broadcast();
  Stream<ApiException> get decree147Required => _decree147Ctrl.stream;

  /// Latest `gift:combo` update for the room.
  final ValueNotifier<RoomGiftCombo?> activeGiftCombo =
      ValueNotifier<RoomGiftCombo?>(null);
  Timer? _giftComboClearTimer;

  /// Broadcasts `leaderboard:update` payloads received on the socket.
  final StreamController<Map<String, dynamic>> _leaderboardUpdateCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get leaderboardUpdates =>
      _leaderboardUpdateCtrl.stream;


  /// Starts publishing the local level and listening for peers.
  ///
  /// Called once the room is joined: before that the socket is not in the room
  /// channel, so a published frame would be dropped server-side anyway.
  void startLevelRelay(String roomId) {
    _levelRelay ??= AudioLevelRelay(socket: socket);
    _levelRelay!.start(roomId);
    _levelRelay!.setMuted(!isMicOn);
  }

  /// Reflects the microphone state so a muted publisher sends nothing.
  void syncLevelRelayMute(bool muted) => _levelRelay?.setMuted(muted);

  // ------------------------------------------------------------------ internals
  LiveAudioEngine? _engine;
  StreamSubscription<AudioEngineState>? _engineSub;
  LiveAudioBackgroundHandler? _background;
  StreamSubscription<void>? _backgroundSub;
  Timer? _ticker;
  Timer? _pingTimer;
  Timer? _heartFlush;
  Timer? _selfLeaveGraceTimer;
  Timer? _resyncFallbackTimer;
  int _heartBuffer = 0;
  int _lastMessageServerMs = 0;
  bool _needsResyncAfterJoin = false;
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  final Map<String, ChatMessage> _pendingChat = <String, ChatMessage>{};
  final Set<String> _seenGiftIds = <String>{};
  final Set<String> _seenVapPagEventIds = <String>{};
  int _msgSeq = 0;

  // ---- live chat media (image + voice)
  final LiveVoicePlayback _voicePlayback = LiveVoicePlayback();
  LiveVoicePlayback get voicePlayback => _voicePlayback;
  final Set<String> _pendingVoiceClientIds = <String>{};
  final Map<String, String> _pendingVoiceUrls = <String, String>{};
  final Map<String, int> _pendingVoiceDurations = <String, int>{};
  final Map<String, Timer> _pendingVoiceTimers = <String, Timer>{};

  // ------------------------------------------------------------------ LIVE-PRO
  /// Defensive client for the wave-2 endpoints (queue/moderation/schedule/
  /// gift-leaderboard/history). 404 hides the affordance, never fakes data.
  late final LiveProApi _proApi = LiveProApi(api, roomId);
  List<QueueEntry> _queue = const <QueueEntry>[];
  List<ScheduledRoom> _schedules = const <ScheduledRoom>[];
  List<GiftSupporter> _supporterBoard = const <GiftSupporter>[];
  List<RoomHistoryEntry> _historyEntries = const <RoomHistoryEntry>[];
  ModerationState _moderation = const ModerationState();
  RoomHistoryEntry? _lastRecap;
  int _peakViewers = 0;
  bool _queueBusy = false;
  bool _giftBoardBusy = false;
  bool _historyBusy = false;
  bool _scheduleBusy = false;
  bool _liveProProbed = false;
  Timer? _scheduleTimer;
  final Set<String> _remindedScheduleIds = <String>{};
  final StreamController<ScheduledRoom> _scheduleReminderCtrl = StreamController<ScheduledRoom>.broadcast();
  final StreamController<void> _liveProChangedCtrl = StreamController<void>.broadcast();

  LiveProApi get proApi => _proApi;

  /// Fires whenever queue/moderation/schedule/leaderboard/history data changes.
  Stream<void> get liveProChanges => _liveProChangedCtrl.stream;

  /// Emits once when a saved schedule is 15 minutes away (in-app reminder).
  Stream<ScheduledRoom> get scheduleReminders => _scheduleReminderCtrl.stream;

  bool get liveProProbed => _liveProProbed;
  bool get queueAvailable => _proApi.queueSupported;
  bool get moderationAvailable => _proApi.moderationConfirmed;
  bool get scheduleAvailable => _proApi.scheduleSupported;
  bool get giftLeaderboardAvailable => _proApi.giftLeaderboardSupported;
  bool get historyAvailable => _proApi.historySupported;

  List<QueueEntry> get queue => List<QueueEntry>.unmodifiable(_queue);
  int get queueWaitingCount => _queue.where((e) => e.isWaiting).length;
  QueueEntry? get myQueueEntry {
    for (final entry in _queue) {
      if (entry.user.id == myId && myId.isNotEmpty) return entry;
    }
    return null;
  }

  bool get isInQueue => myQueueEntry != null;
  int get myQueuePosition => myQueueEntry?.position ?? 0;
  bool get queueBusy => _queueBusy;

  ModerationState get moderation => _moderation;
  bool get isChatLocked => _moderation.chatLocked;
  bool get isListenOnly => _moderation.listenOnly;

  List<ScheduledRoom> get schedules => List<ScheduledRoom>.unmodifiable(_schedules);
  List<ScheduledRoom> get upcomingSchedules =>
      _schedules.where((s) => s.isUpcoming).toList(growable: false)..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  bool get scheduleBusy => _scheduleBusy;

  List<GiftSupporter> get giftLeaderboard => List<GiftSupporter>.unmodifiable(_supporterBoard);
  bool get giftBoardBusy => _giftBoardBusy;

  List<RoomHistoryEntry> get roomHistory => List<RoomHistoryEntry>.unmodifiable(_historyEntries);
  bool get historyBusy => _historyBusy;
  RoomHistoryEntry? get lastRecap => _lastRecap;
  int get peakViewers => _peakViewers;

  /// Category code stored in the room topic (real record), with a human label.
  String get categoryCode => (_room?.topic ?? '').trim();
  String get categoryLabel => LiveCategories.labelOf(categoryCode);

  /// Listen-only rooms allow nobody but the DJ to publish or request the mic.
  bool get micRequestsBlocked => isListenOnly && !isDj;

  void _notifyLivePro() {
    if (_disposed) return;
    if (!_liveProChangedCtrl.isClosed) _liveProChangedCtrl.add(null);
    notifyListeners();
  }

  // ------------------------------------------------------------------ lifecycle
  /// Joins the room (REST join → socket subscribe) and boots the audio engine.
  Future<void> start() async {
    if (_disposed || _joined || _joining) return;
    _joining = true;
    _fatal = false;
    _error = null;
    notifyListeners();
    try {
      final join = await api.joinRoom(roomId);
      if (_disposed || _ended) return;
      _joinedAt = DateTime.now();
      _applyRoom(join.room, initial: true);
      if (join.messages.isNotEmpty) _replaceMessages(join.messages);
      if (join.serverTimeMs > 0) {
        socket.clock.applyServerTime(join.serverTimeMs);
        _advanceMessageCursor(join.serverTimeMs);
      }
      socket.emitReliable('room:join', <String, dynamic>{'roomId': roomId});
      socket.ping();
      _joined = true;
      _startTicker();
      _startPingTimer();
      // The DJ's microphone must not open before the OS audio session has been
      // put into record mode. `AudioService.init` → `configureAudioSession()` is
      // what applies `playAndRecord` / `MODE_IN_COMMUNICATION` on Android, and it
      // used to run as a fire-and-forget *in parallel* with the mic open below.
      // When `getUserMedia` won that race the device handed back a stream that
      // captured silence, which is exactly the owner's report: "mic live nó hông
      // hoạt động tôi không hiểu". The listener path is unaffected — it never
      // publishes — so this is awaited only for the host, and bounded by a
      // timeout so a stuck audio service can never leave the DJ unable to talk.
      final backgroundReady = _initBackgroundAudio();
      unawaited(backgroundReady);
      unawaited(_loadGifts());
      unawaited(_initLivePro());
      // v3.5.0 — the socket snapshot also carries `music`, but this REST read is
      // the fallback for a backend that predates the snapshot field; a 404 just
      // means "this server has no room music", so the failure is swallowed.
      unawaited(refreshRoomMusic());
      // v3.10.0 — first fill of the header avatar marquee.
      unawaited(refreshMarqueeViewers());
      // v6.0 — daily +30 EXP check-in on first live room visit.
      unawaited(api.claimDailyFirstRoomExp().catchError((_) => <String, dynamic>{}));
      await _createEngineAndConnect();
      // The DJ goes on air immediately; listeners stay receive-only.
      if (isDj) {
        unawaited(
          backgroundReady
              .timeout(const Duration(seconds: 3), onTimeout: () {})
              .then((_) => _startMicInternal(fromDjStart: true)),
        );
      }
      notifyListeners();
    } on ApiException catch (e) {
      _error = e.friendly;
      _fatal = true;
      if (e.isRoomGone) {
        _ended = true;
        _endMessage = e.friendly;
      }
    } catch (e) {
      _error = 'Không vào được phòng Live. Vui lòng thử lại.';
      _fatal = true;
      debugPrint('LiveRoomController.start failed: $e');
    } finally {
      _joining = false;
      notifyListeners();
    }
  }

  /// Retry after a failed join.
  Future<void> retry() async {
    _fatal = false;
    _error = null;
    _ended = false;
    _voluntaryLeave = false;
    _endMessage = null;
    notifyListeners();
    await start();
  }

  void _resumeAfterRouteReturn() {
    // Coming back from the mini-player: re-subscribe presence. The audio stayed
    // alive the whole time, so only repair the mesh when it is actually down —
    // a healthy session must not hiccup just because the UI re-opened.
    if (!_joined || _ended) return;
    if (!socket.isConnected) {
      _reconnecting = true;
      notifyListeners();
      socket.ensureConnected();
      return;
    }
    socket.emitReliable('room:join', <String, dynamic>{'roomId': roomId});
    final engine = _engine;
    if (engine == null || (!engine.connected && engine.state != AudioEngineState.live)) {
      unawaited(engine?.reconnectToLiveEdge());
    }
  }

  /// Called by the page's `initState`/`dispose` so [collapse] only pops the
  /// live-room route (never the whole app stack).
  void setRouteOpen(bool open) {
    if (_routeOpen == open && !open) return;
    _routeOpen = open;
    miniPlayer.setExpanded(open);
  }

  // ------------------------------------------------------------------ LiveAudioSession
  @override
  void expand() {
    if (_disposed || _ended || _routeOpen || _routeOpening) return;
    _routeOpening = true;
    miniPlayer.setExpanded(true);
    AppNav.push(Routes.liveRoom, args: LiveRoomArgs(roomId: roomId, isHost: isDj));
    Future<void>.delayed(const Duration(milliseconds: 900), () => _routeOpening = false);
  }

  @override
  void collapse() {
    miniPlayer.setExpanded(false);
    if (!_routeOpen) return;
    AppNav.nav?.maybePop();
  }

  @override
  Future<void> setMuted(bool muted) async {
    if (_muted == muted) return;
    _muted = muted;
    _engine?.setOutputMuted(muted);
    _background?.setMuted(muted);
    notifyListeners();
  }

  @override
  Future<void> toggleMic(bool on) async {
    if (on) {
      if (!canPublish) {
        AppNav.snack('Hãy xin lên ghế để bật micro', isError: true);
        return;
      }
      await _startMicInternal();
    } else {
      await _stopMicInternal();
    }
  }

  /// Fully leaves the room: stops audio, music, level relay, voice playback,
  /// all timers, disconnects the RTC mesh, posts REST leave, drops the socket
  /// room and detaches from the mini-player.
  @override
  Future<void> leaveRoom() async {
    if (_leaving) return;
    _leaving = true;
    try {
      if (_joined && !_ended) {
        try {
          await api.leaveRoom(roomId);
        } catch (e) {
          debugPrint('LiveRoomController.leaveRoom api failed: $e');
        }
      }
      socket.emit('room:leave', <String, dynamic>{'roomId': roomId});
      _joined = false;
      _ended = true;
      if (!_kicked) _voluntaryLeave = true;
      _mySeatIndex = -1;
      await _teardownMediaAndTimers();
      _cancelSubscriptions();
      if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
      if (identical(miniPlayer.session, this)) {
        miniPlayer.detach(this);
      }
      if (!_disposed) notifyListeners();
    } finally {
      _leaving = false;
    }
  }

  /// Stops and disposes all media players, relays, timers, and background audio
  /// hooks without tearing down [ChangeNotifier] / [ValueNotifier] listeners
  /// that a mounted [LiveRoomPage] may still unmount on the next frame.
  Future<void> _teardownMediaAndTimers() async {
    _cancelAllTimers();
    final musicCtrl = _music;
    _music = null;
    _musicState = null;
    if (!_musicCtrl.isClosed) _musicCtrl.add(null);
    if (musicCtrl != null) {
      try {
        await musicCtrl.applyState(null);
      } catch (_) {}
      musicCtrl.dispose();
    }
    final relay = _levelRelay;
    _levelRelay = null;
    if (relay != null) {
      try {
        await relay.dispose();
      } catch (_) {}
    }
    await _voicePlayback.releasePlayer();
    await _stopAudio();
    await _backgroundSub?.cancel();
    _backgroundSub = null;
    _background?.clear();
    _background = null;
  }

  void _cancelAllTimers() {
    _ticker?.cancel();
    _ticker = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _heartFlush?.cancel();
    _heartFlush = null;
    _heartBuffer = 0;
    _scheduleTimer?.cancel();
    _scheduleTimer = null;
    _seatHeartbeatTimer?.cancel();
    _seatHeartbeatTimer = null;
    _marqueeClearTimer?.cancel();
    _marqueeClearTimer = null;
    _viewerRefreshTimer?.cancel();
    _viewerRefreshTimer = null;
    _selfLeaveGraceTimer?.cancel();
    _selfLeaveGraceTimer = null;
    _resyncFallbackTimer?.cancel();
    _resyncFallbackTimer = null;
    _giftComboClearTimer?.cancel();
    _giftComboClearTimer = null;
    _musicUnduckTimer?.cancel();
    _musicUnduckTimer = null;
    _musicGiftDepth = 0;
    for (final timer in _pendingVoiceTimers.values) {
      timer.cancel();
    }
    _pendingVoiceTimers.clear();
    sleepTimer.cancel();
  }

  @override
  Future<void> disposeSession() async {
    try {
      await leaveRoom();
    } catch (_) {
      // best effort on logout / app exit
    }
    if (!_disposed && !_pageAttached) {
      dispose();
    }
  }

  // ------------------------------------------------------------------ socket wiring
  void _wireSocket() {
    _subs.add(socket.onMap('room:snapshot').listen(_onSnapshot));
    _subs.add(socket.onMap('room:resync').listen(_onRoomResync));
    _subs.add(socket.onMap('chat:message').listen(_onChatMessage));
    _subs.add(socket.onMap('chat:ack').listen(_onChatAck));
    _subs.add(socket.onMap('room:viewer_join').listen(_onViewerJoin));
    _subs.add(socket.onMap('room:viewer_leave').listen(_onViewerLeave));
    _subs.add(socket.onMap('room:update').listen(_onRoomUpdate));
    _subs.add(socket.onMap('room:managers_updated').listen(_onManagersUpdated));
    _subs.add(socket.onMap('room:kicked').listen(_onRoomKicked));
    _subs.add(socket.onMap('heart:update').listen(_onHeartUpdate));
    _subs.add(socket.onMap('room:reaction').listen(_onRoomReaction));
    _subs.add(socket.onMap('seat:update').listen(_onSeatUpdate));
    _subs.add(socket.onMap('seat:removed').listen(_onSeatRemoved));
    _subs.add(socket.onMap('seat:requested').listen(_onSeatRequested));
    _subs.add(socket.onMap('seat:invited').listen(_onSeatInvited));
    _subs.add(socket.onMap('gift:event').listen(_onGiftEvent));
    _subs.add(socket.onMap('gift:combo').listen(_onGiftCombo));
    _subs.add(socket.onMap('leaderboard:update').listen(_onLeaderboardUpdate));
    _subs.add(socket.onMap('vip:upgraded').listen(_onVipUpgraded));
    // v3.4.0 live reactions — additive events; a backend that does not emit them
    // simply never fires these, so the room behaves exactly as before.
    _subs.add(socket.onMap('room:gift_banner').listen(_onGiftBanner));
    _subs.add(socket.onMap('room:milestone').listen(_onRoomMilestone));
    _subs.add(socket.onMap('room:announcement').listen(_onRoomAnnouncement));
    _subs.add(socket.onMap('room:toast').listen(_onRoomToast));
    // v3.5.0 — DJ background music.
    _subs.add(socket.onMap('room:music').listen(_onRoomMusic));
    _subs.add(socket.onMap('room:music_control').listen(_onRoomMusicControl));
    _subs.add(socket.onMap('room:music_stop').listen(_onRoomMusicStop));
    _subs.add(socket.onMap('room:ended').listen(_onRoomEnded));
    _subs.add(socket.onMap('admin:warning').listen(_onAdminWarning));
    _subs.add(socket.onMap('admin:force_stop').listen(_onAdminForceStop));
    _subs.add(socket.onMap('error').listen(_onSocketError));
    // ---- LIVE-PRO (defensive: events only arrive when the backend added them)
    _subs.add(socket.onMap(LiveProEvents.queueUpdate).listen(_onQueueUpdate));
    _subs.add(socket.onMap(LiveProEvents.queueJoined).listen(_onQueueUpdate));
    _subs.add(socket.onMap(LiveProEvents.queueApproved).listen(_onQueueApproved));
    _subs.add(socket.onMap(LiveProEvents.queueSkipped).listen(_onQueueSkipped));
    _subs.add(socket.onMap(LiveProEvents.moderationUpdate).listen(_onModerationUpdate));
    _subs.add(socket.onMap(LiveProEvents.scheduleReminder).listen(_onScheduleReminder));
    // ---- v6.0 Edge 250ms Micro-Batch, VAP/PAG 3D Gifts, Soundboard & Mini-game
    // Note: `chat:image_comment` is intentionally NOT rendered here because the
    // image already arrives via `chat:message` (avoids duplicate bubbles).
    _subs.add(socket.onMap('room:batch').listen(_onV6BatchFrame));
    _subs.add(socket.onMap('gift:vap_pag').listen(_onVapPagGiftSocket));
    _subs.add(socket.onMap('soundboard:fx').listen(_onSoundboardFxSocket));
    _subs.add(socket.onMap('minigame:word_chain').listen(_onWordChainSocket));
    _subs.add(socket.onMap('app:global_gift_marquee').listen(_onGlobalMarqueeSocket));
    _subs.add(socket.onMap('seat:host_muted').listen(_onSeatHostMutedSocket));
    _subs.add(socket.statusStream.listen(_onSocketStatus));
    _subs.add(socket.authenticated.listen((_) => _onAuthenticated()));
    _subs.add(socket.reconnected.listen((_) => _onAuthenticated()));
  }

  void _cancelSubscriptions() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
  }

  bool _belongsToThisRoom(Map<String, dynamic> payload) {
    final id = payload['roomId'];
    if (id == null) return true;
    return '$id' == roomId;
  }

  void _advanceMessageCursor(int? ms) {
    if (ms != null && ms > _lastMessageServerMs) {
      _lastMessageServerMs = ms;
    }
  }

  void _emitResyncIfPending() {
    if (!_needsResyncAfterJoin || _disposed || _ended || !_joined) return;
    _needsResyncAfterJoin = false;
    _resyncFallbackTimer?.cancel();
    _resyncFallbackTimer = null;
    if (!socket.isConnected) return;
    final afterMs = _lastMessageServerMs > 0
        ? _lastMessageServerMs
        : socket.clock.nowMs;
    socket.emit('room:resync', <String, dynamic>{
      'roomId': roomId,
      'afterMs': afterMs,
    });
  }

  void _onSnapshot(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    final rawRoom = payload['room'];
    if (rawRoom is Map) {
      _applyRoom(Room.fromJson(rawRoom.map((k, v) => MapEntry('$k', v))), initial: false);
    }
    final rawMessages = payload['messages'];
    if (rawMessages is List) {
      final list = rawMessages
          .whereType<Map>()
          .map((m) => _normalizeChatMessage(m.map((k, v) => MapEntry('$k', v))))
          .toList(growable: false);
      // Reconnect snapshots intentionally return `messages: []` for ephemeral
      // chat; keep already-received messages intact so `room:resync` fills the
      // gap cleanly instead of blanking the chat window.
      if (list.isNotEmpty || _messages.value.isEmpty) {
        _replaceMessages(list);
      }
    }
    // v3.5.0 — the room may already be playing background music when we walk in.
    // The snapshot carries the full row (anchor included), which is exactly what
    // a late joiner needs to seek into the middle of a song in sync. An older
    // backend has no `music` key at all, which means "no track".
    _publishMusic(RoomMusicState.tryParse(payload['music']));
    final serverMs = payload['serverTimeMs'];
    if (serverMs is num) {
      socket.clock.applyServerTime(serverMs.toInt());
      if (_lastMessageServerMs == 0) _advanceMessageCursor(serverMs.toInt());
    }
    final cursorMs = payload['messageCursorMs'];
    if (cursorMs is num && _lastMessageServerMs == 0) {
      _advanceMessageCursor(cursorMs.toInt());
    }
    _reconnecting = false;
    _emitResyncIfPending();
    notifyListeners();
  }

  void _onRoomResync(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final serverMs = payload['serverTimeMs'];
    if (serverMs is num) {
      socket.clock.applyServerTime(serverMs.toInt());
    }
    final rawMessages = payload['messages'];
    if (rawMessages is List && rawMessages.isNotEmpty) {
      final list = List<ChatMessage>.from(_messages.value);
      final seenIds = <String>{
        for (final m in list)
          if (m.id.isNotEmpty && !m.pending) m.id,
      };
      var changed = false;
      for (final raw in rawMessages.whereType<Map>()) {
        final msg = _normalizeChatMessage(raw.map((k, v) => MapEntry('$k', v)));
        if (msg.id.isNotEmpty && !seenIds.add(msg.id)) continue;
        if (msg.user != null && msg.user!.id == myId) {
          final pendingIdx = list.indexWhere(
            (m) =>
                m.pending &&
                m.type == msg.type &&
                (m.text ?? '') == (msg.text ?? '') &&
                (m.imageUrl ?? '') == (msg.imageUrl ?? ''),
          );
          if (pendingIdx >= 0) list.removeAt(pendingIdx);
        }
        list.add(msg);
        _advanceMessageCursor(msg.createdAt?.millisecondsSinceEpoch);
        changed = true;
      }
      if (changed) {
        _messages.value = List<ChatMessage>.unmodifiable(_trim(list));
      }
    }
    if (serverMs is num) _advanceMessageCursor(serverMs.toInt());
  }

  void _onChatMessage(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    final raw = payload['message'];
    if (raw is! Map) return;
    final message = _normalizeChatMessage(raw.map((k, v) => MapEntry('$k', v)));
    // Old servers coerce unknown types to an empty text bubble — don't show it.
    if (message.user?.id == myId && message.type == 'text' && (message.text ?? '').isEmpty) return;
    _advanceMessageCursor(message.createdAt?.millisecondsSinceEpoch ?? socket.clock.nowMs);
    _appendMessage(message);
  }

  void _onChatAck(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    final raw = payload['message'];
    if (raw is! Map) return;
    final clientMsgId = '${payload['clientMsgId'] ?? ''}';
    _pendingVoiceTimers.remove(clientMsgId)?.cancel();
    final server = _normalizeChatMessage(raw.map((k, v) => MapEntry('$k', v)));
    _advanceMessageCursor(server.createdAt?.millisecondsSinceEpoch ?? socket.clock.nowMs);
    final isPendingVoice = _pendingVoiceClientIds.remove(clientMsgId);
    final localId = 'local-$clientMsgId';
    if (isPendingVoice) {
      final url = _pendingVoiceUrls.remove(clientMsgId) ?? '';
      final durationMs = _pendingVoiceDurations.remove(clientMsgId) ?? 0;
      if (server.type != 'voice' && url.isNotEmpty) {
        // Server does not understand the new voice shape: re-send the media URL
        // as a marked text message so nothing is lost and every client can show
        // the voice bubble from the marker.
        _messages.value = List<ChatMessage>.unmodifiable(
          _messages.value.where((m) => m.id != localId),
        );
        _sendVoiceFallbackText(url, durationMs);
        return;
      }
    }
    final list = List<ChatMessage>.from(_messages.value);
    final index = list.indexWhere((m) => m.id == localId);
    if (index >= 0) {
      list[index] = server;
    } else if (!list.any((m) => m.id == server.id)) {
      list.add(server);
    }
    _pendingChat.remove(clientMsgId);
    _messages.value = List<ChatMessage>.unmodifiable(_trim(list));
  }

  void _onViewerJoin(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final count = payload['count'];
    if (count is num) _viewerCount = count.toInt();
    if (_viewerCount > _peakViewers) _peakViewers = _viewerCount;
    _scheduleViewerRefresh();
    notifyListeners();
  }

  void _onViewerLeave(Map<String, dynamic> payload) {
    if (_disposed || !_belongsToThisRoom(payload)) return;
    final count = payload['count'];
    if (count is num) _viewerCount = count.toInt();
    if (_viewerCount > _peakViewers) _peakViewers = _viewerCount;
    final leftUserId = '${payload['userId'] ?? ''}';
    if (leftUserId.isNotEmpty &&
        leftUserId == myId &&
        !_voluntaryLeave &&
        !_leaving &&
        !_ended &&
        !_kicked) {
      // Stop mic immediately if we were seated. Wait briefly (250 ms) before
      // closing the room in case `room:kicked` arrives immediately after
      // `room:viewer_leave` (the backend emits them in that order on kick).
      if (_mySeatIndex >= 0) {
        _mySeatIndex = -1;
        _syncSeatHeartbeatTimer();
        _syncMesh();
        unawaited(_stopMicInternal());
      }
      _selfLeaveGraceTimer?.cancel();
      _selfLeaveGraceTimer = Timer(const Duration(milliseconds: 250), () {
        if (_disposed || _ended || _kicked || _voluntaryLeave || _leaving) return;
        _handleSelfRemovedFromRoom();
      });
    }
    _scheduleViewerRefresh();
    notifyListeners();
  }

  void _handleSelfRemovedFromRoom() {
    if (_ended || _disposed) return;
    _joined = false;
    _ended = true;
    _mySeatIndex = -1;
    _endMessage ??= 'Bạn đã rời khỏi phòng Live.';
    unawaited(_teardownMediaAndTimers());
    _cancelSubscriptions();
    if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
    if (identical(miniPlayer.session, this)) {
      miniPlayer.detach(this);
    }
    notifyListeners();
    if (!_pageAttached && !_disposed) {
      dispose();
    }
  }

  void _onRoomKicked(Map<String, dynamic> payload) {
    if (_disposed || !_belongsToThisRoom(payload)) return;
    _selfLeaveGraceTimer?.cancel();
    _selfLeaveGraceTimer = null;
    final reason = '${payload['reason'] ?? ''}'.trim();
    final banned = payload['banned'] == true;
    _kicked = true;
    _kickedBanned = banned;
    _kickedReason = reason.isEmpty ? null : reason;
    final base = banned
        ? 'Bạn đã bị mời ra khỏi phòng và không thể tham gia lại.'
        : 'Bạn đã bị mời ra khỏi phòng.';
    _endMessage = reason.isEmpty ? base : '$base\nLý do: $reason';
    _joined = false;
    _ended = true;
    _voluntaryLeave = false;
    _mySeatIndex = -1;
    socket.emit('room:leave', <String, dynamic>{'roomId': roomId});
    unawaited(_teardownMediaAndTimers());
    _cancelSubscriptions();
    if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
    if (identical(miniPlayer.session, this)) {
      miniPlayer.detach(this);
    }
    notifyListeners();
    if (!_pageAttached && !_disposed) {
      dispose();
    }
  }

  void _onSeatRemoved(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final seatIndex = (payload['seatIndex'] as num?)?.toInt();
    _seats = _seats
        .map(
          (s) => (seatIndex != null && s.index == seatIndex) || s.user?.id == myId
              ? Seat(index: s.index, state: 'empty', locked: s.locked)
              : s,
        )
        .toList(growable: false);
    _mySeatIndex = -1;
    _syncSeatHeartbeatTimer();
    _syncMesh();
    unawaited(_stopMicInternal());
    AppNav.snack('Bạn đã được mời xuống ghế.');
    notifyListeners();
  }

  void _onManagersUpdated(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final raw = payload['managerIds'];
    if (raw is List) {
      final ids = raw.map((e) => '$e').toList(growable: false);
      _applyManagerIds(ids);
    }
  }

  // ------------------------------------------------- avatar marquee (v3.10.0)

  /// Cached viewer faces for the header marquee.
  ///
  /// The room already has a viewer *count* from `room:viewer_join/leave`, but the
  /// marquee needs identities. Refetching the list on every join would hammer the
  /// API in a busy room, so the refresh is coalesced to at most once every 6 s and
  /// never blocks a rebuild.
  final ValueNotifier<List<User>> marqueeViewers =
      ValueNotifier<List<User>>(const <User>[]);

  Timer? _viewerRefreshTimer;
  bool _viewerFetchInFlight = false;

  void _scheduleViewerRefresh() {
    if (_disposed || _viewerRefreshTimer != null || _viewerFetchInFlight) return;
    _viewerRefreshTimer = Timer(const Duration(seconds: 6), () {
      _viewerRefreshTimer = null;
      unawaited(refreshMarqueeViewers());
    });
  }

  /// Re-reads the viewer list for the marquee. Best-effort: a failure keeps the
  /// previous faces rather than blanking the strip.
  Future<void> refreshMarqueeViewers() async {
    if (_disposed || !_joined || _ended || _viewerFetchInFlight) return;
    _viewerFetchInFlight = true;
    try {
      final viewers = await fetchViewers();
      if (_disposed) return;
      // Cap the strip: more than ~20 faces is unreadable at 22 px anyway.
      marqueeViewers.value = viewers.length > 20 ? viewers.sublist(0, 20) : viewers;
    } catch (_) {
      // Keep the last good list.
    } finally {
      _viewerFetchInFlight = false;
    }
  }

  void _onRoomUpdate(Map<String, dynamic> payload) {
    final raw = payload['room'];
    if (raw is! Map) return;
    final room = Room.fromJson(raw.map((k, v) => MapEntry('$k', v)));
    _applyRoom(room, initial: false);
    // `room:update` also carries the final DTO after an end. Without this the
    // screen kept rendering a dead room whenever the `room:ended` event itself
    // was missed (reconnect race, or a client that joined late).
    if (!room.isLive && !_ended) {
      _handleEnded(message: 'Phòng Live đã kết thúc.', byAdmin: false);
      return;
    }
    notifyListeners();
  }

  void _onHeartUpdate(Map<String, dynamic> payload) {
    if (!_belongsToThisRoom(payload)) return;
    final total = payload['likeTotal'];
    if (total is num) _heartsTotal = total.toInt();
    final byUserId = '${payload['byUserId'] ?? ''}';
    if (byUserId.isEmpty || byUserId != myId) {
      heartPulses.value = heartPulses.value + 1;
    }
    notifyListeners();
  }

  void _onSeatUpdate(Map<String, dynamic> payload) {
    if (!_belongsToThisRoom(payload)) return;
    final raw = payload['seats'];
    if (raw is! List) return;
    final previousSeat = _mySeatIndex;
    _seats = Seat.listFrom(raw);
    _computeMySeat();
    // Always sync speaker topology BEFORE opening mic so newly seated guests
    // expand their mesh to all room peers and fellow seated speakers cleanly.
    _syncMesh();
    if (_mySeatIndex < 0 && previousSeat >= 0) {
      // We were removed / left our seat: stop publishing immediately.
      unawaited(_stopMicInternal());
    } else if (_mySeatIndex >= 0 && previousSeat < 0 && !_micOn) {
      // The DJ just accepted our request (or we accepted an invite): go on air.
      unawaited(_startMicInternal());
    }
    unawaited(_processQueueAutoSeat());
    notifyListeners();
  }

  void _onSeatRequested(Map<String, dynamic> payload) {
    if (!canModerate || !_belongsToThisRoom(payload)) return;
    final rawUser = payload['user'];
    if (rawUser is! Map) return;
    final request = SeatRequest(
      seatIndex: (payload['seatIndex'] as num?)?.toInt() ?? 0,
      user: User.fromJson(rawUser.map((k, v) => MapEntry('$k', v))),
      at: DateTime.now(),
    );
    _pendingRequests.removeWhere((r) => r.user.id == request.user.id && r.seatIndex == request.seatIndex);
    _pendingRequests.add(request);
    if (!_seatRequestCtrl.isClosed) _seatRequestCtrl.add(request);
    notifyListeners();
  }

  void _onSeatInvited(Map<String, dynamic> payload) {
    if (!_belongsToThisRoom(payload)) return;
    final rawBy = payload['by'];
    final by = rawBy is Map ? User.fromJson(rawBy.map((k, v) => MapEntry('$k', v))) : null;
    _pendingInvite = SeatInvite(
      seatIndex: (payload['seatIndex'] as num?)?.toInt() ?? 0,
      by: by ?? const User(id: '', username: '', displayName: 'DJ'),
      at: DateTime.now(),
    );
    notifyListeners();
  }

  void _onGiftEvent(Map<String, dynamic> payload) {
    try {
      _pushGift(GiftEvent.fromJson(payload));
    } catch (e) {
      debugPrint('LiveRoomController gift parse failed: $e');
    }
  }

  void _onGiftCombo(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final comboId = _str(payload['comboId']);
    final giftCode = _str(payload['giftCode']);
    final comboSeq = _int(payload['comboSeq']);
    final count = _int(payload['count']);
    final senderId = _str(payload['senderId']);
    final bonus = _int(payload['bonusMultiplier']);
    if (comboId.isEmpty && giftCode.isEmpty) return;
    final combo = RoomGiftCombo(
      comboId: comboId,
      comboSeq: comboSeq > 0 ? comboSeq : 1,
      giftCode: giftCode,
      count: count > 0 ? count : 1,
      senderId: senderId,
      bonusMultiplier: bonus > 0 ? bonus : 1,
    );
    activeGiftCombo.value = combo;
    _giftComboClearTimer?.cancel();
    _giftComboClearTimer = Timer(const Duration(seconds: 4), () {
      if (!_disposed) activeGiftCombo.value = null;
    });
    if (combo.comboSeq >= 2 || combo.bonusMultiplier > 1) {
      GiftDef? def;
      for (final g in gifts) {
        if (g.code == giftCode) {
          def = g;
          break;
        }
      }
      final label = def?.name ?? (giftCode.isEmpty ? 'Quà tặng' : giftCode);
      final lucky = combo.bonusMultiplier > 1 ? ' · May mắn ×${combo.bonusMultiplier}' : '';
      _pushToast(
        LiveToastEvent(
          kind: combo.bonusMultiplier > 1 ? LiveToastKind.legendary : LiveToastKind.gift,
          title: 'Combo ×${combo.comboSeq} $label$lucky',
          emoji: def?.emoji,
        ),
      );
    }
  }

  void _onLeaderboardUpdate(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    if (!_leaderboardUpdateCtrl.isClosed) {
      _leaderboardUpdateCtrl.add(payload);
    }
    final rawRoomId = payload['roomId'];
    final rawSupporters = payload['supporters'];
    if (rawRoomId != null && '$rawRoomId' == roomId && rawSupporters is List) {
      final parsed = rawSupporters
          .whereType<Map>()
          .map((m) => GiftSupporter.fromJson(m.map((k, v) => MapEntry('$k', v))))
          .toList(growable: false);
      _supporterBoard = parsed;
      _notifyLivePro();
      return;
    }
    final items = payload['items'];
    if (items is List) {
      for (final raw in items.whereType<Map>()) {
        final roomRaw = raw['room'];
        if (roomRaw is Map && '${roomRaw['id'] ?? ''}' == roomId) {
          final likeTotal = raw['likeTotal'];
          if (likeTotal is num && likeTotal.toInt() > _heartsTotal) {
            _heartsTotal = likeTotal.toInt();
            notifyListeners();
          }
          break;
        }
      }
    }
  }

  void _onVipUpgraded(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final userId = _str(payload['userId']);
    final displayName = _str(payload['displayName']);
    final tier = _int(payload['tier']);
    final points = _int(payload['points']);
    final tierName = _vipTierName(tier);
    final who = displayName.isEmpty ? 'Thính giả' : displayName;
    _pushToast(
      LiveToastEvent(
        kind: LiveToastKind.legendary,
        title: '$who vừa thăng hạng VIP $tierName!',
        subtitle: 'Chúc mừng lên hạng VIP ✨',
        emoji: '👑',
      ),
    );
    _appendMessage(ChatMessage.system(roomId, '👑 $who vừa thăng hạng VIP $tierName!'));
    if (userId.isNotEmpty && userId == myId) {
      final currentUser = auth.user;
      if (currentUser != null) {
        unawaited(
          auth.applyUser(
            currentUser.copyWith(
              vipTier: tier > 0 ? tier : currentUser.vipTier,
              vipPoints: points > 0 ? points : currentUser.vipPoints,
            ),
          ),
        );
      }
    }
  }

  static String _vipTierName(int tier) => switch (tier) {
    1 => 'Đồng',
    2 => 'Bạc',
    3 => 'Vàng',
    4 => 'Bạch Kim',
    5 => 'Kim Cương',
    6 => 'Huyền Thoại',
    _ => 'VIP',
  };

  // -------------------------------------------------- live reactions (v3.4.0)

  /// Someone sent a gift: name the sender and receiver above the stage.
  ///
  /// The big effect is already handled by `GiftEffectHost`; this line exists
  /// because the effect only shows the gift, and in a room with several speakers
  /// the viewer needs to know *who* sent it to *whom*.
  void _onGiftBanner(Map<String, dynamic> payload) {
    if (_disposed) return;
    if (!_belongsToThisRoom(payload)) return;
    final sender = _str(payload['senderName']);
    final receiver = _str(payload['receiverName']);
    final giftName = _str(payload['giftName']);
    final emoji = _str(payload['emoji']);
    final count = _int(payload['count']);
    final diamonds = _int(payload['totalDiamonds']);
    final legendary = payload['isLegendary'] == true;

    // A combo of 20 identical gifts must read as one line, not 20 toasts.
    final countLabel = count > 1 ? ' ×$count' : '';
    final senderLabel = sender.isEmpty ? 'Ai đó' : sender;
    final title = receiver.isEmpty && giftName.isEmpty
        ? '$senderLabel vừa tặng mỹ phẩm quà'
        : '$senderLabel đã tặng $giftName$countLabel'
            '${receiver.isEmpty ? '' : ' cho $receiver'}';
    final subtitle = diamonds > 0
        ? (legendary ? 'Món quà huyền thoại • $diamonds 💎' : '$diamonds 💎')
        : null;
    _pushToast(
      LiveToastEvent(
        kind: legendary ? LiveToastKind.legendary : LiveToastKind.gift,
        title: title,
        subtitle: subtitle,
        emoji: emoji.isEmpty ? null : emoji,
      ),
    );
  }

  /// The room crossed a milestone (every 10 000 💎 in this session).
  void _onRoomMilestone(Map<String, dynamic> payload) {
    if (_disposed) return;
    if (!_belongsToThisRoom(payload)) return;
    final milestone = _int(payload['milestone']);
    final total = _int(payload['totalDiamonds']);
    if (milestone <= 0) return;
    _pushToast(
      LiveToastEvent(
        kind: LiveToastKind.milestone,
        title: 'Phòng đã đạt ${_formatDiamonds(milestone)} 💎',
        subtitle: total > milestone
            ? 'Cả phòng đang có ${_formatDiamonds(total)} 💎'
            : 'Cập nhật mức mới của phòng!',
      ),
    );
  }

  /// A legendary gift gets a room-wide announcement on top of its banner.
  void _onRoomAnnouncement(Map<String, dynamic> payload) {
    if (_disposed) return;
    if (!_belongsToThisRoom(payload)) return;
    final message = _str(payload['message']);
    if (message.isEmpty) return;
    _pushToast(
      LiveToastEvent(
        kind: LiveToastKind.legendary,
        title: message,
        subtitle: 'Huyền thoại xuất hiện',
      ),
    );
  }

  /// Seat / mic activity (the backend emits these for everyone in the room).
  void _onRoomToast(Map<String, dynamic> payload) {
    if (_disposed) return;
    if (!_belongsToThisRoom(payload)) return;
    final kind = _str(payload['kind']);
    final name = _str(payload['displayName']);
    final who = name.isEmpty ? 'Ai đó' : name;
    switch (kind) {
      case 'seat_join':
        _pushToast(LiveToastEvent(
          kind: LiveToastKind.seat,
          title: '$who đã lên ghế',
          subtitle: 'Chào mừng lên sóng',
        ));
        break;
      case 'seat_leave':
        _pushToast(LiveToastEvent(
          kind: LiveToastKind.seat,
          title: '$who đã rời ghế',
        ));
        break;
      case 'mic_on':
        _pushToast(LiveToastEvent(
          kind: LiveToastKind.mic,
          title: '$who đã bật micro',
        ));
        break;
      case 'mic_off':
        _pushToast(LiveToastEvent(
          kind: LiveToastKind.mic,
          title: '$who đã tắt micro',
        ));
        break;
      default:
        break;
    }
  }

  static String _str(Object? value) => value is String ? value : '';
  static int _int(Object? value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  static String _formatDiamonds(int value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}K';
    return '$value';
  }

  void _onRoomEnded(Map<String, dynamic> payload) {
    if (_disposed) return;
    if (!_belongsToThisRoom(payload)) return;
    _handleEnded(
      message: _endMessageFrom(payload),
      byAdmin: payload['stoppedByAdmin'] == true || '${payload['reason']}' == 'admin_stop',
    );
  }

  void _onAdminForceStop(Map<String, dynamic> payload) {
    if (_disposed) return;
    if (!_belongsToThisRoom(payload)) return;
    final reason = '${payload['reason'] ?? ''}';
    _handleEnded(
      message: reason.isEmpty
          ? 'Ban quản trị đã dừng phòng Live này vì vi phạm quy định.'
          : 'Ban quản trị đã dừng phòng Live: $reason',
      byAdmin: true,
    );
  }

  void _onAdminWarning(Map<String, dynamic> payload) {
    final message = '${payload['message'] ?? ''}';
    if (message.isEmpty) return;
    _appendMessage(ChatMessage.system(roomId, '⚠️ $message'));
    AppNav.snack(message, isError: true);
    notifyListeners();
  }

  void _onSocketError(Map<String, dynamic> payload) {
    if (_disposed) return;
    final code = '${payload['code'] ?? ''}';
    final message = '${payload['message'] ?? ''}';
    if (code == 'UNAUTHORIZED') return; // auth layer handles it
    final rawDetails = payload['details'];
    final details = rawDetails is Map
        ? rawDetails.map((k, v) => MapEntry('$k', v))
        : null;
    if (details != null && details['decree147'] != null) {
      _dropLatestPendingChat();
      final err = ApiException(
        code: code.isEmpty ? 'FORBIDDEN' : code,
        message: message.isEmpty
            ? 'Cần xác thực số điện thoại theo Nghị định 147.'
            : message,
        statusCode: 403,
        details: details,
      );
      if (!_decree147Ctrl.isClosed) _decree147Ctrl.add(err);
      return;
    }
    if (code == 'ROOM_ENDED' || code == 'STREAM_STOPPED') {
      _handleEnded(message: message.isEmpty ? 'Phòng Live đã kết thúc.' : message, byAdmin: code == 'STREAM_STOPPED');
      return;
    }
    if (message.isNotEmpty) {
      _error = message;
      notifyListeners();
    }
  }

  void _dropLatestPendingChat() {
    if (_pendingChat.isEmpty) return;
    final lastKey = _pendingChat.keys.last;
    final removed = _pendingChat.remove(lastKey);
    if (removed == null) return;
    _messages.value = List<ChatMessage>.unmodifiable(
      _messages.value.where((m) => m.id != removed.id),
    );
  }

  bool _emitIfDecree147(ApiException e) {
    if (!isDecree147Error(e)) return false;
    if (!_disposed && !_decree147Ctrl.isClosed) {
      _decree147Ctrl.add(e);
    }
    return true;
  }

  void _onSocketStatus(SocketStatus status) {
    if (_disposed || !_joined) return;
    final down = status == SocketStatus.disconnected ||
        status == SocketStatus.reconnecting ||
        status == SocketStatus.error;
    if (down && !_reconnecting) {
      _reconnecting = true;
      notifyListeners();
    } else if (status == SocketStatus.connected && _reconnecting) {
      // `authenticated` re-joins and snaps to the live edge; keep the pill until
      // the snapshot/engine confirms.
      notifyListeners();
    }
  }

  void _onAuthenticated() {
    if (_disposed || !_joined || _ended) return;
    // A routine re-auth (token refresh) must not hiccup audio: only repair the
    // mesh when we actually lost the transport. A `session:ready` after a flap
    // is exactly the moment to jump back to the live edge.
    final wasReconnecting = _reconnecting;
    socket.emitReliable('room:join', <String, dynamic>{'roomId': roomId});
    _needsResyncAfterJoin = true;
    _resyncFallbackTimer?.cancel();
    _resyncFallbackTimer = Timer(const Duration(milliseconds: 1500), () {
      _emitResyncIfPending();
    });
    socket.ping();
    unawaited(_resyncRoom());
    if (wasReconnecting) {
      unawaited(_engine?.reconnectToLiveEdge());
    }
  }

  Future<void> _resyncRoom() async {
    if (_disposed || _ended) return;
    try {
      final room = await api.room(roomId);
      if (_disposed || _ended) return;
      _applyRoom(room, initial: false);
      if (!room.isLive) {
        _handleEnded(message: 'Phòng Live đã kết thúc.', byAdmin: false);
        return;
      }
    } on ApiException catch (e) {
      if (_disposed || _ended) return;
      // 410 ROOM_ENDED / STREAM_STOPPED. Since v5.1.1 the server also answers
      // this for a room whose DJ stopped heartbeating, so a listener who missed
      // the socket event still leaves instead of sitting in a dead room.
      if (e.isRoomGone) {
        _handleEnded(message: e.friendly, byAdmin: false);
        return;
      }
      debugPrint('LiveRoomController._resyncRoom failed: $e');
    } catch (e) {
      debugPrint('LiveRoomController._resyncRoom failed: $e');
    }
    if (_disposed || _ended) return;
    _reconnecting = false;
    // Re-sync the LIVE-PRO surfaces too (queue/moderations may have changed
    // while we were offline).
    unawaited(refreshLivePro());
    notifyListeners();
  }

  // ------------------------------------------------------------------ state apply
  void _applyRoom(Room room, {required bool initial}) {
    _room = room;
    joinNotice = room.announceJoin;
    if (room.seats.isNotEmpty || initial) _seats = room.seats;
    _viewerCount = room.listenerCount;
    _heartsTotal = room.likeTotal;
    _startedAt ??= room.startedAt;
    _computeMySeat();
    _syncMesh();
    final bg = _background;
    bg?.updateRoom(
      roomId: roomId,
      title: title,
      djName: djName,
      coverUrl: coverUrl,
      elapsed: elapsed,
      muted: _muted,
      connected: true,
      playing: true,
    );
    if (!room.isLive && initial) {
      _ended = true;
      _endMessage ??= 'Phòng Live đã kết thúc.';
    }
  }

  void _computeMySeat() {
    final id = myId;
    _mySeatIndex = -1;
    if (id.isNotEmpty) {
      for (final seat in _seats) {
        if (seat.isOccupied && seat.user?.id == id) {
          _mySeatIndex = seat.index;
          break;
        }
      }
    }
    _syncSeatHeartbeatTimer();
  }

  List<String> _publisherIds() {
    final ids = <String>{};
    final djId = _room?.dj?.id ?? '';
    if (djId.isNotEmpty && djId != myId) ids.add(djId);
    for (final seat in _seats) {
      if (!seat.isOccupied) continue;
      final user = seat.user;
      if (user == null || user.id == myId) continue;
      ids.add(user.id);
    }
    return ids.toList(growable: false);
  }

  void _syncMesh() {
    final engine = _engine;
    if (engine == null) return;
    unawaited(engine.setSelfSpeaker(isDj || isSeated));
    unawaited(engine.setPublishers(_publisherIds()));
  }

  // ------------------------------------------------------------------ audio
  Future<void> _createEngineAndConnect() async {
    if (_engine != null || _disposed || _ended) return;
    // TURN credentials are issued by the server (rotating, never embedded in
    // the APK). Empty list → the engine falls back to its built-in STUN.
    final iceServers = _providedEngine == null ? await api.iceServers() : const <Map<String, dynamic>>[];
    if (_disposed || _ended) return;
    final engine = _providedEngine ??
        LiveAudioEngine(
          socket,
          jitterTargetMs: settings.jitterTargetMs,
          latencyMode: settings.latencyMode,
          iceServers: iceServers.isEmpty ? null : iceServers,
        );
    _engine = engine;
    // A4 (task-11): let the gift layer duck the room while a gift theme plays
    // (§2.1 rule 5 — 0.3 over 200 ms, back to 1.0 over 600 ms).
    attachGiftRoomDucker(_LiveRoomDucker(engine));
    _engineSub = engine.stateStream.listen(_onEngineState);
    // The relay must exist BEFORE the engine's first stats sample, otherwise the
    // first peer levels are handed to a null relay and silently dropped until the
    // next sample. `startLevelRelay` is idempotent, so calling it here guarantees
    // ordering regardless of which path joined the room.
    startLevelRelay(roomId);
    try {
      await engine.connect(
        roomId: roomId,
        selfUserId: myId,
        publisherIds: _publisherIds(),
        isSelfSpeaker: isDj || isSeated,
      );
    } catch (e) {
      debugPrint('LiveRoomController: engine connect failed: $e');
    }
    if (_disposed || _ended) {
      await _stopAudio();
      return;
    }
    // Re-seed both sinks now that the relay exists: assigning a sink immediately
    // pushes the current value (see the engine setters), so no sample is lost.
    engine.levelSink = _publishMicLevel;
    engine.peerLevelSink = _publishPeerLevels;
  }

  void _onEngineState(AudioEngineState state) {
    if (_disposed) return;
    switch (state) {
      case AudioEngineState.reconnecting:
        if (!_reconnecting) {
          _reconnecting = true;
          notifyListeners();
        }
        break;
      case AudioEngineState.live:
        if (_reconnecting) {
          _reconnecting = false;
          notifyListeners();
        }
        break;
      case AudioEngineState.failed:
        _reconnecting = false;
        _error = 'Không kết nối được âm thanh phòng Live.';
        notifyListeners();
        break;
      case AudioEngineState.idle:
      case AudioEngineState.connecting:
        break;
    }
  }

  Future<bool> _ensureMicPermission() async {
    if (kIsWeb) return true; // the browser prompts; engine reports denial
    try {
      var status = await Permission.microphone.status;
      if (!status.isGranted) status = await Permission.microphone.request();
      return status.isGranted;
    } catch (_) {
      // permission_handler unavailable (desktop/tests): let WebRTC try.
      return true;
    }
  }

  Future<bool> _startMicInternal({bool fromDjStart = false}) async {
    if (_disposed || _ended) return false;
    if (micRequestsBlocked && !fromDjStart) {
      // Listen-only mode: only the DJ may publish.
      notifyListeners();
      return false;
    }
    if (_engine == null) {
      _error = 'Chưa kết nối được âm thanh.';
      notifyListeners();
      if (fromDjStart) AppNav.snack(_error!, isError: true);
      return false;
    }
    if (!await _ensureMicPermission()) {
      if (_disposed || _ended) return false;
      _micPermissionDenied = true;
      notifyListeners();
      // The DJ opening a room and silently publishing nothing is the worst
      // outcome here: they think the show is on. Tell them, and point at the
      // system setting, instead of only flipping a flag the room screen uses for
      // listeners who tapped a seat.
      if (fromDjStart) AppNav.snack('Chưa được cấp quyền micro — người nghe sẽ không có tiếng.', isError: true);
      return false;
    }
    if (_disposed || _ended || _engine == null) return false;
    try {
      await _engine!.startMic();
      if (_disposed || _ended) {
        await _engine?.stopMic();
        return false;
      }
      _micOn = true;
      _micPermissionDenied = false;
      // Enable audio level relay so this speaker's avatar ring pulses live for everyone!
      syncLevelRelayMute(false);
      if (_mySeatIndex >= 0) {
        final index = _mySeatIndex;
        unawaited(api.setSeatMic(roomId, index, false).catchError((Object _) => _seatFallback(index)));
      }
      final bg = _background;
      bg?.updateRoom(
        roomId: roomId,
        title: title,
        djName: djName,
        coverUrl: coverUrl,
        elapsed: elapsed,
        muted: _muted,
        connected: true,
        playing: true,
      );
      notifyListeners();
      return true;
    } on AudioEngineException catch (e) {
      _micPermissionDenied = e.isPermissionDenied;
      _error = e.message;
      notifyListeners();
      // Always surface a failure. The DJ path used to pass `fromDjStart: true`,
      // which suppressed the snackbar entirely — so a host whose mic could not be
      // acquired went live with no audio and no message at all.
      AppNav.snack(e.message, isError: true);
      return false;
    } catch (e) {
      _error = 'Không bật được micro: $e';
      notifyListeners();
      AppNav.snack(_error!, isError: true);
      return false;
    }
  }

  Future<Seat> _seatFallback(int index) async {
    final existing = _seats.firstWhere((s) => s.index == index, orElse: () => Seat(index: index, state: 'occupied', user: me));
    return existing.copyWith(micMuted: false);
  }

  Future<void> _stopMicInternal() async {
    if (_engine == null) {
      _micOn = false;
      return;
    }
    await _engine!.stopMic();
    _micOn = false;
    syncLevelRelayMute(true);
    if (_mySeatIndex >= 0) {
      try {
        await api.setSeatMic(roomId, _mySeatIndex, true);
      } catch (_) {
        // best effort — server seat:update will correct us
      }
    }
    notifyListeners();
  }

  Future<void> _stopAudio() async {
    _ticker?.cancel();
    _ticker = null;
    _heartFlush?.cancel();
    _heartFlush = null;
    _heartBuffer = 0;
    _scheduleTimer?.cancel();
    _scheduleTimer = null;
    final engine = _engine;
    _engine = null;
    // Detach the ducker so a stale engine reference can never be faded after
    // the room is gone (A4).
    attachGiftRoomDucker(null);
    await _engineSub?.cancel();
    _engineSub = null;
    _micOn = false;
    try {
      await engine?.dispose();
    } catch (_) {
      // ignore
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || _ended) return;
      _background?.updateElapsed(elapsed);
      notifyListeners();
    });
  }

  /// Sends a lightweight `room:ping` every 60 s while in the room so server
  /// presence stays fresh even during long passive listening sessions.
  void _startPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_disposed || !_joined || _ended) return;
      if (socket.isConnected) {
        socket.emit('room:ping', <String, dynamic>{'roomId': roomId});
      }
    });
  }

  Future<void> _initBackgroundAudio() async {
    if (_disposed || _ended) return;
    try {
      // Android 13+ needs POST_NOTIFICATIONS for the media notification to be
      // visible; ask once, non-blocking (a denial only hides the notification).
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        unawaited(_requestNotificationPermission());
      }
      final handler = await BackgroundAudio.ensureInitialized(onLeave: leaveRoom);
      if (_disposed || _ended) {
        handler?.clear();
        return;
      }
      _background = handler;
      _backgroundSub = handler?.leaveRequests.listen((_) => leaveRoom());
      handler?.updateRoom(
        roomId: roomId,
        title: title,
        djName: djName,
        coverUrl: coverUrl,
        elapsed: elapsed,
        muted: _muted,
        connected: true,
        playing: true,
      );
    } catch (e) {
      debugPrint('LiveRoomController: background audio init failed: $e');
    }
  }

  Future<void> _requestNotificationPermission() async {
    try {
      final status = await Permission.notification.status;
      if (!status.isGranted) await Permission.notification.request();
    } catch (_) {
      // Not fatal: background audio still works without a visible notification.
    }
  }

  // ------------------------------------------------------------------ chat
  void sendText(String raw) {
    final text = raw.trim();
    if (text.isEmpty || !_joined || _ended) return;
    if (isChatLocked && !isDj) {
      AppNav.snack('Chủ phòng đã khoá chat.', isError: true);
      return;
    }
    final clientMsgId = 'c${DateTime.now().microsecondsSinceEpoch}${_msgSeq++}';
    final local = ChatMessage(
      id: 'local-$clientMsgId',
      roomId: roomId,
      type: 'text',
      text: text,
      user: me,
      createdAt: DateTime.now(),
      pending: true,
    );
    _pendingChat[clientMsgId] = local;
    _appendMessage(local);
    if (socket.isConnected) {
      socket.emit('chat:send', <String, dynamic>{
        'roomId': roomId,
        'clientMsgId': clientMsgId,
        'type': 'text',
        'text': text,
      });
    } else {
      _messages.value = List<ChatMessage>.unmodifiable(
        _messages.value.where((m) => m.id != local.id),
      );
      _pendingChat.remove(clientMsgId);
      AppNav.snack('Mất kết nối — tin nhắn chưa gửi được.', isError: true);
    }
  }

  /// Sends an already-uploaded chat image (call [ApiClient.uploadImage] with
  /// `purpose: 'chat'` first — the page uses `pickAndUploadImage`).
  void sendImageUrl(String imageUrl) {
    if (imageUrl.isEmpty || !_joined || _ended) return;
    if (isChatLocked && !isDj) {
      AppNav.snack('Chủ phòng đã khoá chat.', isError: true);
      return;
    }
    final clientMsgId = 'c${DateTime.now().microsecondsSinceEpoch}${_msgSeq++}';
    final local = ChatMessage(
      id: 'local-$clientMsgId',
      roomId: roomId,
      type: 'image',
      imageUrl: imageUrl,
      user: me,
      createdAt: DateTime.now(),
      pending: true,
    );
    _pendingChat[clientMsgId] = local;
    _appendMessage(local);
    if (!socket.isConnected) {
      _messages.value = List<ChatMessage>.unmodifiable(_messages.value.where((m) => m.id != local.id));
      _pendingChat.remove(clientMsgId);
      AppNav.snack('Mất kết nối ảnh chưa gửi được.', isError: true);
      return;
    }
    socket.emit('chat:send', <String, dynamic>{
      'roomId': roomId,
      'clientMsgId': clientMsgId,
      'type': 'image',
      'imageUrl': imageUrl,
      // Newer contract field name; ignored by older servers.
      'mediaUrl': imageUrl,
    });
  }

  /// Uploads chat media with the first-class `purpose:'live'`. The `'chat'`
  /// retry is a compatibility net for servers older than the live-media contract
  /// (they reject the `live` enum with 400).
  Future<String?> _uploadLiveMedia(Uint8List bytes, String mimeType) async {
    Future<String?> attempt(String purpose) async {
      try {
        final media = await api.uploadImage(bytes: bytes, mimeType: mimeType, purpose: purpose);
        return media.url;
      } on ApiException catch (e) {
        final rejectedPurpose = e.statusCode == 400 || e.code == 'VALIDATION_ERROR';
        if (rejectedPurpose) return null;
        rethrow;
      }
    }

    final live = await attempt('live');
    if (live != null && live.isNotEmpty) return live;
    return attempt('chat');
  }

  Future<void> sendImageBytes(Uint8List bytes, {String mimeType = 'image/jpeg'}) async {
    if (!_joined || _ended) return;
    try {
      final url = await _uploadLiveMedia(bytes, mimeType);
      if (url == null || url.isEmpty) {
        AppNav.snack('Không tải được ảnh lên.', isError: true);
        return;
      }
      // Decree 147 Edge AI moderation audit trail for live-room image comments
      try {
        await api.sendRoomImageComment(
          roomId: roomId,
          webpUrl: url.startsWith('http') ? url : api.absoluteUrl(url),
          byteSize: bytes.length.clamp(1, 250000),
        );
      } on ApiException catch (modErr) {
        if (_emitIfDecree147(modErr)) return;
        if (modErr.statusCode == 403 || modErr.statusCode == 422) {
          AppNav.snack(modErr.friendly, isError: true);
          return;
        }
      } catch (_) {
        // Fallback when running against an older backend without /v6
      }
      sendImageUrl(url);
    } on ApiException catch (e) {
      if (_emitIfDecree147(e)) return;
      AppNav.snack(e.friendly, isError: true);
    } catch (e) {
      AppNav.snack('Không gửi được ảnh: $e', isError: true);
    }
  }

  /// Sends a recorded voice clip (≤60 s) to the room.
  ///
  /// Shape: `chat:send {type:'voice', mediaUrl, imageUrl, durationMs, text}`.
  /// `imageUrl` + the marked `text` are deliberately included so an older
  /// server (which coerces unknown types to `text` and only stores
  /// `imageUrl`) still carries the data; the ack fallback below covers servers
  /// that strip unknown fields entirely.
  Future<void> sendVoiceBytes(
    Uint8List bytes, {
    String mimeType = 'audio/mp4',
    required int durationMs,
  }) async {
    if (!_joined || _ended) return;
    if (isChatLocked && !isDj) {
      AppNav.snack('Chủ phòng đã khoá chat.', isError: true);
      return;
    }
    try {
      final url = await _uploadLiveMedia(bytes, mimeType);
      if (url == null || url.isEmpty) {
        AppNav.snack('Không tải được tin nhắn thoại lên.', isError: true);
        return;
      }
      _sendVoiceMessage(url, durationMs);
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    } catch (e) {
      AppNav.snack('Không gửi được tin nhắn thoại: $e', isError: true);
    }
  }

  void _sendVoiceMessage(String url, int durationMs) {
    final clientMsgId = 'c${DateTime.now().microsecondsSinceEpoch}${_msgSeq++}';
    final local = ChatMessage(
      id: 'local-$clientMsgId',
      roomId: roomId,
      type: 'voice',
      text: VoicePayload.encode(url, durationMs),
      user: me,
      createdAt: DateTime.now(),
      pending: true,
    );
    _pendingChat[clientMsgId] = local;
    _pendingVoiceClientIds.add(clientMsgId);
    _pendingVoiceUrls[clientMsgId] = url;
    _pendingVoiceDurations[clientMsgId] = durationMs;
    _appendMessage(local);
    if (!socket.isConnected) {
      _pendingVoiceClientIds.remove(clientMsgId);
      _pendingVoiceUrls.remove(clientMsgId);
      _pendingVoiceDurations.remove(clientMsgId);
      _messages.value = List<ChatMessage>.unmodifiable(_messages.value.where((m) => m.id != local.id));
      _pendingChat.remove(clientMsgId);
      AppNav.snack('Mất kết nối tin nhắn thoại chưa gửi được.', isError: true);
      return;
    }
    socket.emit('chat:send', <String, dynamic>{
      'roomId': roomId,
      'clientMsgId': clientMsgId,
      'type': 'voice',
      // First-class contract: server stores media_url/duration_ms and broadcasts
      // `mediaUrl` + `durationMs`; the ack fallback below covers old servers.
      'mediaUrl': url,
      'durationMs': durationMs.clamp(0, 600000),
    });
    // Safety net: if the server never acks the new shape, fall back to a marked
    // text message so the clip is still delivered.
    _pendingVoiceTimers[clientMsgId]?.cancel();
    _pendingVoiceTimers[clientMsgId] = Timer(const Duration(seconds: 6), () {
      _pendingVoiceTimers.remove(clientMsgId);
      if (!_pendingVoiceClientIds.remove(clientMsgId)) return;
      final pendingUrl = _pendingVoiceUrls.remove(clientMsgId) ?? url;
      final pendingDuration = _pendingVoiceDurations.remove(clientMsgId) ?? durationMs;
      _messages.value = List<ChatMessage>.unmodifiable(
        _messages.value.where((m) => m.id != local.id),
      );
      _sendVoiceFallbackText(pendingUrl, pendingDuration);
    });
  }

  /// Old-server path: a marked text message that every client can still render
  /// as a voice bubble.
  void _sendVoiceFallbackText(String url, int durationMs) {
    if (url.isEmpty || !_joined || !socket.isConnected) return;
    final clientMsgId = 'c${DateTime.now().microsecondsSinceEpoch}${_msgSeq++}';
    final local = ChatMessage(
      id: 'local-$clientMsgId',
      roomId: roomId,
      type: 'voice',
      text: VoicePayload.encode(url, durationMs),
      user: me,
      createdAt: DateTime.now(),
      pending: true,
    );
    _pendingChat[clientMsgId] = local;
    _appendMessage(local);
    socket.emit('chat:send', <String, dynamic>{
      'roomId': roomId,
      'clientMsgId': clientMsgId,
      'type': 'text',
      'text': VoicePayload.fallbackText(url, durationMs),
    });
  }

  /// Normalises raw chat payloads: voice messages (new `mediaUrl/durationMs`
  /// shape, legacy coerced-text shape, or the marker fallback) become
  /// `type:'voice'` with the payload encoded in [ChatMessage.text]; images sent
  /// with the newer `mediaUrl` field get their `imageUrl` filled.
  ChatMessage _normalizeChatMessage(Map<String, dynamic> raw) {
    final base = ChatMessage.fromJson(raw);
    String readString(dynamic value) => value is String ? value.trim() : '';
    int readInt(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    final rawType = readString(raw['type']);
    final mediaUrl = readString(raw['mediaUrl'] ?? raw['voiceUrl'] ?? raw['audioUrl'] ?? raw['imageUrl']);
    final durationMs = readInt(raw['durationMs'] ?? raw['duration'] ?? raw['voiceDurationMs']);
    final parsed = VoicePayload.parse(base);
    if (VoicePayload.detect(rawType, mediaUrl.isEmpty ? null : mediaUrl, base.text)) {
      final url = mediaUrl.isNotEmpty ? mediaUrl : (parsed?.url ?? '');
      final ms = durationMs > 0 ? durationMs : (parsed?.durationMs ?? 0);
      return ChatMessage(
        id: base.id,
        roomId: base.roomId,
        type: 'voice',
        text: VoicePayload.encode(url, ms),
        user: base.user,
        createdAt: base.createdAt,
        pending: base.pending,
      );
    }
    if (base.type == 'image' && mediaUrl.isNotEmpty && (base.imageUrl ?? '').isEmpty) {
      return ChatMessage(
        id: base.id,
        roomId: base.roomId,
        type: 'image',
        text: base.text,
        imageUrl: mediaUrl,
        user: base.user,
        gift: base.gift,
        createdAt: base.createdAt,
        pending: base.pending,
      );
    }
    return base;
  }

  void _appendMessage(ChatMessage message) {
    final list = List<ChatMessage>.from(_messages.value);
    if (message.id.isNotEmpty && list.any((m) => m.id == message.id && !m.pending)) return;
    // Reconcile an optimistic echo with the server copy.
    if (message.user != null && message.user!.id == myId) {
      final index = list.indexWhere(
        (m) => m.pending && m.type == message.type && (m.text ?? '') == (message.text ?? '') && (m.imageUrl ?? '') == (message.imageUrl ?? ''),
      );
      if (index >= 0) list.removeAt(index);
    }
    list.add(message);
    _messages.value = List<ChatMessage>.unmodifiable(_trim(list));
  }

  void _replaceMessages(List<ChatMessage> incoming) {
    final list = List<ChatMessage>.from(incoming);
    // Keep in-flight local echoes at the end.
    for (final pending in _pendingChat.values) {
      if (!list.any((m) => m.id == pending.id)) list.add(pending);
    }
    _messages.value = List<ChatMessage>.unmodifiable(_trim(list));
  }

  List<ChatMessage> _trim(List<ChatMessage> list) {
    if (list.length <= _maxMessages) return list;
    return list.sublist(list.length - _maxMessages);
  }

  // ------------------------------------------------------------------ hearts
  /// Adds hearts. Locally throttled to ≤4 socket emits/s, batched by count; when
  /// offline it falls back to the REST endpoint (at most once per second).
  @override
  void sendHearts([int count = 1]) {
    if (!_joined || _ended) return;
    final n = count.clamp(1, 50);
    _heartsTotal += n;
    heartPulses.value = heartPulses.value + 1;
    _heartBuffer += n;
    _heartFlush ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      final pending = _heartBuffer;
      _heartBuffer = 0;
      if (pending <= 0) return;
      if (socket.isConnected) {
        socket.emit('heart:send', <String, dynamic>{'roomId': roomId, 'count': pending.clamp(1, 50)});
      } else {
        unawaited(_sendHeartsRest(pending));
      }
    });
    notifyListeners();
  }

  DateTime? _lastRestHeartAt;

  Future<void> _sendHeartsRest(int count) async {
    final last = _lastRestHeartAt;
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(milliseconds: 900)) return;
    _lastRestHeartAt = now;
    try {
      final result = await api.sendHearts(roomId, count.clamp(1, 50));
      final total = result['likeTotal'];
      if (total is num) _heartsTotal = total.toInt();
      notifyListeners();
    } catch (_) {
      // offline hearts are best-effort — the room must stay calm
    }
  }

  // ------------------------------------------------------------------ seats
  Future<void> requestSeat(int index) async {
    if (micRequestsBlocked) {
      AppNav.snack('Phòng đang ở chế độ chỉ nghe.', isError: true);
      return;
    }
    try {
      final seat = await api.requestSeat(roomId, index);
      _upsertSeat(seat);
      socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
      AppNav.snack('Đã gửi yêu cầu lên ghế. Chờ DJ duyệt nhé!');
      notifyListeners();
    } on ApiException catch (e) {
      if (_emitIfDecree147(e)) return;
      AppNav.snack(e.friendly, isError: true);
    } catch (e) {
      AppNav.snack('Không gửi được yêu cầu: $e', isError: true);
    }
  }

  Future<void> acceptSeatRequest(SeatRequest request) async {
    try {
      final seats = await api.acceptSeat(roomId, request.seatIndex, userId: request.user.id);
      _seats = seats;
      _computeMySeat();
      _pendingRequests.removeWhere((r) => r.user.id == request.user.id && r.seatIndex == request.seatIndex);
      socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
      _syncMesh();
      notifyListeners();
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> declineSeatRequest(SeatRequest request) async {
    _pendingRequests.removeWhere((r) => r.user.id == request.user.id && r.seatIndex == request.seatIndex);
    notifyListeners();
    try {
      // DJ-only: clearing the request seat is the contract's decline path.
      final seats = await api.removeFromSeat(roomId, request.seatIndex);
      _seats = seats;
      socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
      notifyListeners();
    } catch (_) {
      // Local dismissal is enough if the server kept the request.
    }
  }

  Future<void> inviteToSeat(int index, String userId) async {
    try {
      await api.inviteSeat(roomId, index, userId);
      AppNav.snack('Đã gửi lời mời lên ghế.');
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> acceptSeatInvite([SeatInvite? invite]) async {
    final target = invite ?? _pendingInvite;
    if (target == null) return;
    try {
      final seats = await api.acceptSeat(roomId, target.seatIndex);
      _seats = seats;
      _pendingInvite = null;
      _computeMySeat();
      socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
      _syncMesh();
      notifyListeners();
      await _startMicInternal();
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> declineSeatInvite() async {
    _pendingInvite = null;
    notifyListeners();
  }

  Future<void> leaveSeat() async {
    final index = _mySeatIndex;
    if (index < 0) return;
    try {
      final seats = await api.leaveSeat(roomId, index);
      _seats = seats;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return;
    } catch (e) {
      debugPrint('LiveRoomController.leaveSeat failed: $e');
      AppNav.snack('Không rời ghế được. Vui lòng thử lại.', isError: true);
      return;
    }
    _mySeatIndex = -1;
    _syncSeatHeartbeatTimer();
    await _stopMicInternal();
    socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
    _syncMesh();
    notifyListeners();
  }

  Future<void> removeFromSeat(int index) async {
    try {
      final seats = await api.removeFromSeat(roomId, index);
      _seats = seats;
      socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
      _syncMesh();
      notifyListeners();
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> toggleSeatMic(int index, bool muted) async {
    try {
      final seat = await api.setSeatMic(roomId, index, muted);
      _upsertSeat(seat);
      if (seat.user?.id == myId) {
        if (muted) {
          await _stopMicInternal();
        } else {
          await _startMicInternal();
        }
      }
      notifyListeners();
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  void _upsertSeat(Seat seat) {
    final list = List<Seat>.from(_seats);
    final index = list.indexWhere((s) => s.index == seat.index);
    if (index >= 0) {
      list[index] = seat;
    } else {
      list.add(seat);
    }
    list.sort((a, b) => a.index.compareTo(b.index));
    _seats = list;
    _computeMySeat();
    _syncMesh();
  }

  // ------------------------------------------------------------------ gifts
  Future<void> _loadGifts() async {
    try {
      final base = await api.giftCatalog();
      final merged = List<GiftDef>.of(base);
      try {
        final sigRaw = await api.fetchVapPagGiftCatalog();
        for (final item in sigRaw) {
          final code = '${item['code'] ?? ''}';
          if (code.isEmpty) continue;
          _vapPagCodes.add(code);
          if (merged.any((g) => g.code == code)) continue;
          final diamonds = (item['diamonds'] as num?)?.toInt() ?? 10;
          final renderer = '${item['renderer'] ?? 'pag'}';
          merged.add(
            GiftDef(
              code: code,
              name: '${item['name'] ?? code}',
              description: renderer == 'vap'
                  ? 'Siêu quà 3D Alpha VAP tách nền'
                  : 'Hiệu ứng PAG mượt 60 FPS',
              diamonds: diamonds,
              emoji: switch (code) {
                'cafe_sua_da' => '☕',
                'dia_than_vinyl' => '💿',
                'phao_hoa_sai_gon' => '🎆',
                'sieu_xe_neon' => '🏎️',
                'rong_anh_sang' => '🐉',
                _ => '🎁',
              },
              effect: renderer == 'vap' ? 'sparkle' : 'none',
              rarity: diamonds >= 1000 ? 'legendary' : 'rare',
            ),
          );
        }
      } catch (_) {
        // Optional v6 catalog enrichment
      }
      gifts = merged;
      notifyListeners();
    } catch (e) {
      debugPrint('LiveRoomController: gift catalog load failed: $e');
    }
  }

  /// Re-fetches the gift catalog (used when the room is opened before the
  /// catalog request has finished).
  Future<void> refreshGifts() => _loadGifts();

  /// Sends a gift through REST (atomic server-side). The authoritative
  /// `gift:event` arrives over WS and drives [giftEvents] for `GiftEffectHost`.
  Future<bool> sendGift(
    String giftCode, {
    String? receiverId,
    int count = 1,
    String? comboId,
    int? comboSeq,
  }) async {
    final receiver = receiverId ?? _room?.dj?.id;
    if (receiver == null || receiver.isEmpty) {
      AppNav.snack('Chưa chọn người nhận quà.', isError: true);
      return false;
    }
    if (_vapPagCodes.contains(giftCode)) {
      try {
        final res = await api.sendVapPagGift(
          roomId: roomId,
          receiverId: receiver,
          giftCode: giftCode,
          count: count,
          idempotencyKey: comboId == null
              ? 'vap-${DateTime.now().microsecondsSinceEpoch}'
              : 'vap-$comboId-${comboSeq ?? 1}',
        );
        final user = auth.user;
        final nextDiamonds = (res['senderDiamondsAfter'] as num?)?.toInt();
        if (user != null && nextDiamonds != null && !user.isUnlimitedDiamonds) {
          unawaited(auth.applyUser(user.copyWith(diamonds: nextDiamonds)));
        }
        final restPayload = <String, dynamic>{
          ...res,
          if (res['senderId'] == null && res['sender'] == null && myId.isNotEmpty) ...{
            'senderId': myId,
            'senderName': me?.displayName ?? 'Thính giả',
            if (me?.avatarUrl != null) 'senderAvatar': me!.avatarUrl,
          },
        };
        _enqueueVapPagPayload(restPayload);
        if (res['sameTeamBonusApplied'] == true ||
            ((res['teamBonusStars'] as num?) ?? 0) > 0) {
          AppNav.snack('Đã tặng quà! DJ cùng Gia tộc nhận thêm +5% Sao thưởng ✨');
        }
        return true;
      } on ApiException catch (e) {
        if (_emitIfDecree147(e)) return false;
        AppNav.snack(e.friendly, isError: true);
        return false;
      } catch (e) {
        AppNav.snack('Không gửi được siêu quà 3D: $e', isError: true);
        return false;
      }
    }
    try {
      final result = await api.sendGift(
        roomId,
        giftCode: giftCode,
        receiverId: receiver,
        count: count,
        comboId: comboId,
        comboSeq: comboSeq,
      );
      final user = auth.user;
      if (user != null && !result.unlimited) {
        unawaited(
          auth.applyUser(
            user.copyWith(
              diamonds: result.balance,
              vipTier: result.vipTier,
              vipPoints: result.vipPoints,
            ),
          ),
        );
      }
      _pushGift(result.event);
      if (result.vipUpgraded) {
        final tierName = switch (result.vipTier ?? 0) {
          1 => 'Đồng',
          2 => 'Bạc',
          3 => 'Vàng',
          4 => 'Bạch Kim',
          5 => 'Kim Cương',
          6 => 'Huyễn Thoại',
          _ => 'VIP',
        };
        AppNav.snack('Chúc mừng! Bạn đã lên hạng VIP $tierName');
      }
      return true;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return false;
    } catch (e) {
      AppNav.snack('Không gửi được quà: $e', isError: true);
      return false;
    }
  }

  void _pushGift(GiftEvent event) {
    if (!_seenGiftIds.add(event.eventId)) return; // idempotent: ack + WS + retry
    if (_seenGiftIds.length > 200) _seenGiftIds.clear();
    if (!_giftCtrl.isClosed) _giftCtrl.add(event);
    // v3.5.0 — duck the background music under the gift sting. The gift layer
    // already ducks the *voice* room via `GiftRoomDucker`; music is a third,
    // independent output (its own AudioPlayer), so it needs its own hand-off.
    // Duration comes from the event so an early cancel restores the level.
    final tail = Duration(milliseconds: event.durationMs.clamp(500, 20000));
    _duckMusicFor(tail);
  }

  Timer? _musicUnduckTimer;
  int _musicGiftDepth = 0;

  /// Lowers the music while any gift effect is on screen.
  ///
  /// Ref-counted because a combo fires several `gift:event`s in a row: without
  /// the counter the first one's restore timer would bring the music back up in
  /// the middle of the second one's animation.
  void _duckMusicFor(Duration tail) {
    final controller = _music;
    if (controller == null || !controller.hasTrack) return;
    _musicGiftDepth += 1;
    unawaited(controller.setDucked(true));
    _musicUnduckTimer?.cancel();
    _musicUnduckTimer = Timer(tail, () {
      _musicUnduckTimer = null;
      _musicGiftDepth = math.max(0, _musicGiftDepth - 1);
      if (_musicGiftDepth == 0) unawaited(_music?.setDucked(false));
    });
  }

  // ------------------------------------------------------------------ room music (DJ)
  /// Publishes a newly picked track to the whole room.
  ///
  /// Returns the server's state on success, or `null` when the call failed (the
  /// caller shows the snackbar with the real error, so no fake success state).
  Future<RoomMusicState?> setRoomMusic({
    required String mediaUrl,
    String? title,
    int? durationMs,
  }) async {
    if (!canControlMusic) {
      AppNav.snack('Chỉ DJ của phòng mới được đặt nhạc nền.', isError: true);
      return null;
    }
    try {
      final json = await api.setRoomMusic(
        roomId,
        mediaUrl: mediaUrl,
        title: title,
        durationMs: durationMs,
      );
      final state = RoomMusicState.tryParse(json['track']);
      // Apply locally right away: the socket echo may take a round-trip, and the
      // DJ's own phone should start the song immediately after the upload.
      if (state != null) _publishMusic(state);
      return state;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return null;
    } catch (e) {
      AppNav.snack('Không đặt được nhạc nền: $e', isError: true);
      return null;
    }
  }

  /// Transport control: `play` / `pause` / `resume` / `seek` / `volume`.
  Future<bool> controlRoomMusic({
    required String action,
    int? positionMs,
    double? volume,
  }) async {
    if (!canControlMusic) return false;
    try {
      final json = await api.controlRoomMusic(
        roomId,
        action: action,
        positionMs: positionMs,
        volume: volume,
      );
      final state = RoomMusicState.tryParse(json['track']);
      if (state != null) _publishMusic(state);
      return true;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return false;
    } catch (e) {
      AppNav.snack('Không điều khiển được nhạc nền: $e', isError: true);
      return false;
    }
  }

  /// Convenience: seek by tapping anywhere on the progress bar.
  Future<bool> seekRoomMusic(int positionMs) =>
      controlRoomMusic(action: 'seek', positionMs: positionMs < 0 ? 0 : positionMs);

  Future<bool> stopRoomMusic() async {
    if (!canControlMusic) return false;
    try {
      await api.stopRoomMusic(roomId);
      _publishMusic(null);
      return true;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return false;
    } catch (e) {
      AppNav.snack('Không tắt được nhạc nền: $e', isError: true);
      return false;
    }
  }

  // ------------------------------------------------------------------ moderation (DJ & Room Managers)
  Future<void> kickUser(String userId, {bool ban = false}) async {
    if (!canModerateTarget(userId)) {
      AppNav.snack('Bạn không có quyền mời người này ra khỏi phòng.', isError: true);
      return;
    }
    try {
      await api.kickFromRoom(roomId, userId: userId, ban: ban);
      AppNav.snack(ban ? 'Đã mời ra và cấm người dùng.' : 'Đã mời người dùng ra khỏi phòng.');
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> muteUser(String userId, bool muted) async {
    if (!canModerateTarget(userId)) {
      AppNav.snack('Bạn không có quyền tắt tiếng người này.', isError: true);
      return;
    }
    try {
      await api.muteUserInRoom(roomId, userId: userId, muted: muted);
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  /// DJ-only: appoint [userId] as a room manager (max 3 per room).
  Future<bool> appointManager(String userId) async {
    if (!isDj || userId.isEmpty || userId == myId) return false;
    if (isUserManager(userId)) return true;
    if (managerIds.length >= 3) {
      AppNav.snack('Mỗi phòng chỉ có tối đa 3 Quản lý.', isError: true);
      return false;
    }
    try {
      final updated = await api.appointRoomManager(roomId, userId);
      if (updated == null) {
        AppNav.snack('Máy chủ chưa hỗ trợ chỉ định Quản lý phòng.', isError: true);
        return false;
      }
      _applyManagerIds(
        updated.isNotEmpty ? updated : <String>[...managerIds, userId],
      );
      AppNav.snack('Đã chỉ định làm Quản lý phòng.');
      return true;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return false;
    }
  }

  /// DJ-only: revoke manager permissions from [userId].
  Future<bool> removeManager(String userId) async {
    if (!isDj || userId.isEmpty) return false;
    try {
      final updated = await api.removeRoomManager(roomId, userId);
      if (updated == null) {
        AppNav.snack('Máy chủ chưa hỗ trợ gỡ Quản lý phòng.', isError: true);
        return false;
      }
      _applyManagerIds(
        updated.isNotEmpty || !managerIds.contains(userId)
            ? updated
            : managerIds.where((id) => id != userId).toList(growable: false),
      );
      AppNav.snack('Đã gỡ quyền Quản lý phòng.');
      return true;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return false;
    }
  }

  void _applyManagerIds(List<String> ids) {
    final current = _room;
    if (current == null) return;
    _room = Room(
      id: current.id,
      title: current.title,
      topic: current.topic,
      coverUrl: current.coverUrl,
      dj: current.dj,
      status: current.status,
      maxListeners: current.maxListeners,
      listenerCount: _viewerCount,
      likeTotal: _heartsTotal,
      giftDiamondTotal: current.giftDiamondTotal,
      score: current.score,
      seats: _seats,
      startedAt: current.startedAt,
      endedAt: current.endedAt,
      tags: current.tags,
      announceJoin: current.announceJoin,
      expiresAtMs: current.expiresAtMs,
      djOnline: current.djOnline,
      managerIds: List<String>.unmodifiable(ids.toSet()),
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> endRoom({String? reason}) async {
    try {
      await api.endRoom(roomId, reason: reason);
      _handleEnded(message: 'Bạn đã kết thúc phòng Live.', byAdmin: false);
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> reportUser(String targetUserId, String reason, {String? description}) async {
    socket.emit('viewer:report', <String, dynamic>{
      'roomId': roomId,
      'targetUserId': targetUserId,
      'reason': reason,
      'description': ?description,
    });
    AppNav.snack('Đã gửi báo cáo tới Ban quản trị.');
  }

  // ------------------------------------------------------------------ viewers
  Future<List<User>> fetchViewers() async {
    try {
      final viewers = await api.roomViewers(roomId);
      if (viewers.length > _viewerCount) _viewerCount = viewers.length;
      notifyListeners();
      return viewers;
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
      return const <User>[];
    }
  }

  // ------------------------------------------------------------------ LIVE-PRO
  Future<void> _initLivePro() async {
    await _proApi.probeAll();
    _liveProProbed = true;
    _notifyLivePro();
    if (_proApi.queueConfirmed) unawaited(refreshQueue());
    if (_proApi.moderationConfirmed) unawaited(_refreshModeration());
    if (_proApi.scheduleConfirmed) unawaited(loadSchedules());
    if (_proApi.giftLeaderboardConfirmed) unawaited(loadGiftLeaderboard());
  }

  /// Re-probes anything still unknown (called on reconnect / route return).
  Future<void> refreshLivePro() async {
    if (_proApi.probePending) await _proApi.probeAll();
    _liveProProbed = true;
    if (_proApi.queueConfirmed) unawaited(refreshQueue());
    if (_proApi.moderationConfirmed) unawaited(_refreshModeration());
    if (_proApi.scheduleConfirmed) unawaited(loadSchedules());
    _notifyLivePro();
  }

  bool _is404(ApiException e) => e.statusCode == 404 || e.code == 'NOT_FOUND';

  // ---- mic queue
  Future<void> refreshQueue() async {
    if (!queueAvailable) return;
    try {
      _queue = await _proApi.fetchQueue();
      _proApi.queue = FeatureAvailability.available;
      // Drop approvals that were already seated by the server (or no longer
      // waiting) so the auto-seat pass never double-seats anybody.
      _approvedAwaitingSeat.removeWhere(
        (entry) =>
            _seats.any((seat) => seat.isOccupied && seat.user?.id == entry.user.id) ||
            !_queue.any((queued) => queued.id == entry.id && queued.isApproved),
      );
      _notifyLivePro();
    } on ApiException catch (e) {
      if (_is404(e)) _proApi.queue = FeatureAvailability.unavailable;
    } catch (_) {
      // keep previous on transient errors
    }
  }

  /// Joins the mic queue ("Xin lên ghế" with a position). Returns false when the
  /// backend has no queue support — the UI then falls back to the normal seat
  /// request endpoint.
  Future<bool> requestQueue() async {
    if (!queueAvailable || _queueBusy) return false;
    if (micRequestsBlocked || isSeated) return false;
    _queueBusy = true;
    _notifyLivePro();
    try {
      final result = await _proApi.joinQueue();
      _queue = result.items;
      _notifyLivePro();
      final position = result.position;
      AppNav.snack(position > 0 ? 'Đã vào hàng chờ micro, vị trí #$position.' : 'Đã vào hàng chờ micro.');
      return true;
    } on ApiException catch (e) {
      if (_is404(e)) {
        _proApi.queue = FeatureAvailability.unavailable;
        return false;
      }
      if (_emitIfDecree147(e)) return true;
      AppNav.snack(e.friendly, isError: true);
      return true;
    } catch (e) {
      AppNav.snack('Không vào được hàng chờ: $e', isError: true);
      return true;
    } finally {
      _queueBusy = false;
      _notifyLivePro();
    }
  }

  Future<void> leaveQueue() async {
    if (_queueBusy) return;
    _queueBusy = true;
    _notifyLivePro();
    try {
      await _proApi.leaveQueue();
      await refreshQueue();
    } on ApiException catch (e) {
      if (!_is404(e)) AppNav.snack(e.friendly, isError: true);
    } catch (_) {
      // best effort
    } finally {
      _queueBusy = false;
      _notifyLivePro();
    }
  }

  final List<QueueEntry> _approvedAwaitingSeat = <QueueEntry>[];

  Future<void> approveQueueEntry(QueueEntry entry) async {
    if (!canModerate || _queueBusy) return;
    _queueBusy = true;
    _notifyLivePro();
    try {
      await _proApi.approveQueueEntry(entry.id);
      _approvedAwaitingSeat.add(entry);
      await refreshQueue();
      await _processQueueAutoSeat();
      AppNav.snack('Đã duyệt ${entry.user.displayName} lên ghế.');
    } on ApiException catch (e) {
      if (_is404(e)) {
        _proApi.queue = FeatureAvailability.unavailable;
      } else {
        AppNav.snack(e.friendly, isError: true);
      }
    } finally {
      _queueBusy = false;
      _notifyLivePro();
    }
  }

  Future<void> skipQueueEntry(QueueEntry entry) async {
    if (!canModerate || _queueBusy) return;
    _queueBusy = true;
    _notifyLivePro();
    try {
      _queue = await _proApi.skipQueueEntry(entry.id);
      _approvedAwaitingSeat.removeWhere((e) => e.id == entry.id);
      AppNav.snack('Đã bỏ qua ${entry.user.displayName}.');
    } on ApiException catch (e) {
      if (_is404(e)) {
        _proApi.queue = FeatureAvailability.unavailable;
      } else {
        AppNav.snack(e.friendly, isError: true);
      }
    } finally {
      _queueBusy = false;
      _notifyLivePro();
    }
  }

  /// Approved listeners take the next free seat the moment one opens.
  Future<void> _processQueueAutoSeat() async {
    if (!canModerate || _approvedAwaitingSeat.isEmpty) return;
    for (final entry in List<QueueEntry>.from(_approvedAwaitingSeat)) {
      // Backend `approveQueueEntry` already seats the user immediately if a
      // seat was free; clean up our local pending list without duplicating calls.
      final alreadySeated = _seats.any(
        (seat) => seat.isOccupied && seat.user?.id == entry.user.id,
      );
      if (alreadySeated) {
        _approvedAwaitingSeat.removeWhere((e) => e.id == entry.id);
        continue;
      }
      final free = _seats.where((seat) => seat.isEmpty && !seat.isLocked).toList();
      if (free.isEmpty) return;
      final seat = free.first;
      try {
        final seats = await api.acceptSeat(roomId, seat.index, userId: entry.user.id);
        _seats = seats;
        _computeMySeat();
        _approvedAwaitingSeat.removeWhere((e) => e.id == entry.id);
        socket.emit('seat:changed', <String, dynamic>{'roomId': roomId});
        _syncMesh();
        AppNav.snack('${entry.user.displayName} đã lên ghế ${seat.index + 1}.');
      } catch (e) {
        debugPrint('queue auto-seat failed: $e');
        return;
      }
    }
    _notifyLivePro();
  }

  // ---- moderation
  Future<void> _refreshModeration() async {
    try {
      _moderation = await _proApi.fetchModeration();
      _proApi.moderation = FeatureAvailability.available;
      _notifyLivePro();
    } on ApiException catch (e) {
      if (_is404(e)) {
        _proApi.moderation = FeatureAvailability.unavailable;
        _notifyLivePro();
      }
    } catch (_) {
      // transient — keep current
    }
  }

  Future<void> setChatLocked(bool locked) => _setModeration(chatLocked: locked);

  Future<void> setListenOnly(bool listenOnly) => _setModeration(listenOnly: listenOnly);

  Future<void> _setModeration({bool? chatLocked, bool? listenOnly}) async {
    if (!canModerate) return;
    final previous = _moderation;
    // Optimistic apply so the DJ's own UI reacts instantly.
    _moderation = _moderation.copyWith(chatLocked: chatLocked, listenOnly: listenOnly);
    _notifyLivePro();
    try {
      _moderation = await _proApi.setModeration(chatLocked: chatLocked, listenOnly: listenOnly);
      _proApi.moderation = FeatureAvailability.available;
      AppNav.snack(listenOnly != null
          ? (listenOnly ? 'Đã bật chế độ chỉ nghe.' : 'Đã tắt chế độ chỉ nghe.')
          : (chatLocked == true ? 'Đã khóa chat.' : 'Đã mở chat.'));
    } on ApiException catch (e) {
      _moderation = previous;
      if (_is404(e)) {
        _proApi.moderation = FeatureAvailability.unavailable;
        AppNav.snack('Máy chủ chưa hỗ trợ khóa chat / chỉ nghe.', isError: true);
      } else {
        AppNav.snack(e.friendly, isError: true);
      }
    } catch (e) {
      _moderation = previous;
      AppNav.snack('Không cập nhật được chế độ phòng: $e', isError: true);
    } finally {
      _notifyLivePro();
    }
  }

  // ---- scheduled rooms
  Future<void> loadSchedules() async {
    if (!scheduleAvailable) return;
    try {
      _schedules = await _proApi.fetchSchedules();
      _proApi.schedule = FeatureAvailability.available;
      _startScheduleTicker();
      _notifyLivePro();
    } on ApiException catch (e) {
      if (_is404(e)) {
        _proApi.schedule = FeatureAvailability.unavailable;
        _notifyLivePro();
      }
    } catch (_) {
      // transient
    }
  }

  Future<ScheduledRoom?> scheduleRoom({
    required String title,
    required DateTime scheduledAt,
    String? category,
    String? topic,
  }) async {
    if (_scheduleBusy) return null;
    _scheduleBusy = true;
    _notifyLivePro();
    try {
      final created = await _proApi.createSchedule(
        title: title,
        scheduledAt: scheduledAt,
        category: category,
        topic: topic ?? category,
      );
      _schedules = <ScheduledRoom>[..._schedules, created]
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
      _startScheduleTicker();
      AppNav.snack('Đã lên lịch phòng Live.');
      return created;
    } on ApiException catch (e) {
      if (_is404(e)) {
        _proApi.schedule = FeatureAvailability.unavailable;
        AppNav.snack('Máy chủ chưa hỗ trợ lên lịch phòng.', isError: true);
      } else {
        AppNav.snack(e.friendly, isError: true);
      }
      return null;
    } catch (e) {
      AppNav.snack('Không lưu được lịch: $e', isError: true);
      return null;
    } finally {
      _scheduleBusy = false;
      _notifyLivePro();
    }
  }

  Future<void> cancelSchedule(String id) async {
    try {
      await _proApi.cancelSchedule(id);
      _schedules = _schedules.where((s) => s.id != id).toList(growable: false);
      _remindedScheduleIds.remove(id);
      AppNav.snack('Đã huỷ lịch phát sóng.');
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    } finally {
      _notifyLivePro();
    }
  }

  void _startScheduleTicker() {
    _scheduleTimer?.cancel();
    _checkScheduleReminders();
    _scheduleTimer = Timer.periodic(const Duration(seconds: 30), (_) => _checkScheduleReminders());
  }

  void _checkScheduleReminders() {
    final now = DateTime.now();
    for (final schedule in _schedules) {
      if (!schedule.isUpcoming) continue;
      if (now.isBefore(schedule.remindAt)) continue;
      if (!_remindedScheduleIds.add(schedule.id)) continue;
      if (!_scheduleReminderCtrl.isClosed) _scheduleReminderCtrl.add(schedule);
    }
  }

  void _onScheduleReminder(Map<String, dynamic> payload) {
    final raw = payload['schedule'];
    if (raw is! Map) return;
    final schedule = ScheduledRoom.fromJson(raw.map((k, v) => MapEntry('$k', v)));
    if (!_remindedScheduleIds.add(schedule.id)) return;
    if (!_scheduleReminderCtrl.isClosed) _scheduleReminderCtrl.add(schedule);
  }

  // ---- gift leaderboard
  Future<void> loadGiftLeaderboard() async {
    if (!giftLeaderboardAvailable || _giftBoardBusy) return;
    _giftBoardBusy = true;
    _notifyLivePro();
    try {
      _supporterBoard = await _proApi.fetchGiftLeaderboard(limit: 20);
      _proApi.giftLeaderboard = FeatureAvailability.available;
    } on ApiException catch (e) {
      if (_is404(e)) _proApi.giftLeaderboard = FeatureAvailability.unavailable;
    } catch (_) {
      // transient
    } finally {
      _giftBoardBusy = false;
      _notifyLivePro();
    }
  }

  // ---- room history
  Future<void> loadHistory() async {
    if (_historyBusy) return;
    _historyBusy = true;
    _notifyLivePro();
    try {
      if (historyAvailable) {
        try {
          _historyEntries = await _proApi.fetchHistory(limit: 20);
          _proApi.history = FeatureAvailability.available;
        } on ApiException catch (e) {
          if (_is404(e)) _proApi.history = FeatureAvailability.unavailable;
        }
      }
      // Always available: the real record of the current/last room.
      if (_lastRecap == null) await loadRoomRecap();
    } catch (e) {
      debugPrint('loadHistory failed: $e');
    } finally {
      _historyBusy = false;
      _notifyLivePro();
    }
  }

  /// Real ended-room record (title, DJ, duration, peak, likes, diamonds) from
  /// `GET /rooms/:id`, with locally-observed peak listeners as a supplement.
  Future<void> loadRoomRecap() async {
    final entry = await _proApi.fetchRoomRecord(peakListeners: _peakViewers);
    if (entry != null) {
      _lastRecap = entry;
      _notifyLivePro();
    }
  }

  Future<void> _captureEndedRecap() async {
    final room = _room;
    if (room != null) {
      _lastRecap = RoomHistoryEntry.fromRoom(room, peakListeners: _peakViewers, endReason: _endMessage);
      _notifyLivePro();
    }
    await loadRoomRecap();
  }

  // ---- socket handlers
  Future<void> _onQueueUpdate(Map<String, dynamic> payload) async {
    if (!_belongsToThisRoom(payload)) return;
    final raw = payload['items'] ?? payload['queue'] ?? payload['entries'];
    if (raw is List) {
      _queue = _withQueuePositions(
        raw.whereType<Map>().map((m) => QueueEntry.fromJson(m.map((k, v) => MapEntry('$k', v)))).toList(),
      );
      _proApi.queue = FeatureAvailability.available;
      _notifyLivePro();
      return;
    }
    await refreshQueue();
  }

  List<QueueEntry> _withQueuePositions(List<QueueEntry> entries) {
    final waiting = entries.where((e) => e.isWaiting || e.isApproved).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    final rest = entries.where((e) => !(e.isWaiting || e.isApproved)).toList();
    return <QueueEntry>[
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
  }

  Future<void> _onQueueApproved(Map<String, dynamic> payload) async {
    if (!_belongsToThisRoom(payload)) return;
    final userId = '${payload['userId'] ?? ''}';
    if (userId == myId) {
      AppNav.snack('Bạn đã được duyệt lên ghế!');
    }
    await refreshQueue();
  }

  Future<void> _onQueueSkipped(Map<String, dynamic> payload) async {
    if (!_belongsToThisRoom(payload)) return;
    final userId = '${payload['userId'] ?? ''}';
    if (userId == myId) AppNav.snack('Yêu cầu lên ghế của bạn đã bị bỏ qua.');
    await refreshQueue();
  }

  void _onModerationUpdate(Map<String, dynamic> payload) {
    if (!_belongsToThisRoom(payload)) return;
    _moderation = ModerationState.fromJson(payload);
    _proApi.moderation = FeatureAvailability.available;
    if (_moderation.chatLocked && !isDj) {
      _appendMessage(ChatMessage.system(roomId, 'Chủ phòng đã khoá chat.'));
    }
    if (_moderation.listenOnly && !isDj) {
      _appendMessage(ChatMessage.system(roomId, 'Chủ phòng đã bật chế độ chỉ nghe.'));
    }
    _notifyLivePro();
  }

  // ------------------------------------------------------------------ ended
  String _endMessageFrom(Map<String, dynamic> payload) {
    final message = payload['message'];
    if (message is String && message.isNotEmpty) return message;
    final reason = '${payload['reason'] ?? ''}';
    switch (reason) {
      case 'admin_stop':
        return 'Ban quản trị đã dừng phòng Live này vì vi phạm quy định.';
      case 'timeout':
        return 'Phòng Live đã kết thúc do hết thời lượng cho phép.';
      default:
        return 'DJ đã kết thúc phòng Live.';
    }
  }

  /// The single funnel for "this room is over", from every possible trigger:
  /// the DJ tapping Kết thúc, a `room:ended` socket frame, an admin force-stop, a
  /// resync that finds status `ended`, and the `ROOM_ENDED`/`STREAM_STOPPED`
  /// socket error. All five converge here so the ended state is identical no
  /// matter how it was discovered.
  ///
  /// ## The mini-player bug (v7.0.0)
  ///
  /// This used to set `_ended` and stop audio but **leave the session attached to
  /// `MiniPlayerState`**. The bar kept rendering because it is driven by
  /// `MiniPlayerState.hasSession`, not by the controller's `_ended`. The result
  /// was the owner's report: the room was clearly over on the full screen, and a
  /// floating "live" bar for it kept sitting above the nav bar — and on Android
  /// the foreground audio service could keep the app's media notification alive.
  ///
  /// The fix is to detach the session here, so the bar and the audio session go
  /// away in the same frame the ended screen appears. `_leaving`/`_ended` guards
  /// make the re-entrant call from `MiniPlayerState.leaveRoom()` a no-op, and the
  /// `_voluntaryLeave` flag keeps the recap's "you left" path separate from the
  /// "the host ended it" path.
  void _handleEnded({required String message, required bool byAdmin}) {
    if (_ended) return;
    _ended = true;
    _joined = false;
    _endByAdmin = byAdmin;
    _endMessage = message;
    miniPlayer.setExpanded(false);

    // 1. Tell the shared registry first: every other surface (lobby, follow rail,
    //    profile badge, Discover, ranking) repaints from it, so doing this before
    //    the awaits means the whole app agrees at once.
    LivePresence.instance.markEnded(roomId);

    // 2. Stop all audio, background music, level relay, voice playback & timers.
    unawaited(_teardownMediaAndTimers());
    _cancelSubscriptions();

    // 3. Detach from the mini-player so the floating bar disappears immediately
    //    without disposing the controller while LiveRoomPage shows the recap.
    if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
    if (identical(miniPlayer.session, this)) {
      miniPlayer.detach(this);
    }

    // Real ended-room record for the recap/history (title, DJ, duration, peak,
    // likes, diamonds) — fetched after the room stopped so it is authoritative.
    if (_pageAttached) {
      unawaited(_captureEndedRecap());
      if (!_disposed) notifyListeners();
    } else if (!_disposed) {
      dispose();
    }
  }

  // ------------------------------------------------------------------ v6.0 Super-App Handlers
  void _onV6BatchFrame(Map<String, dynamic> payload) {
    if (_disposed) return;
    unawaited(microBatchDecoder.ingestBatchFrame(payload));
    final rawChat = payload['chat'];
    if (rawChat is List) {
      for (final item in rawChat.whereType<Map>()) {
        final m = item.map((k, v) => MapEntry('$k', v));
        _appendMessage(
          ChatMessage(
            id: '${m['id'] ?? 'b-${DateTime.now().microsecondsSinceEpoch}'}',
            roomId: roomId,
            type: m['kind'] == 'image_webp' ? 'image' : 'text',
            text: '${m['text'] ?? ''}',
            imageUrl: m['imageUrl']?.toString(),
            user: User(
              id: '${m['userId'] ?? ''}',
              username: '${m['userId'] ?? 'user'}',
              displayName: '${m['displayName'] ?? 'Thính giả'}',
            ),
            createdAt: DateTime.now(),
          ),
        );
      }
    }
    final rawHearts = payload['hearts'];
    if (rawHearts is Map) {
      final delta = (rawHearts['delta'] as num?)?.toInt() ?? 0;
      if (delta > 0) {
        _heartsTotal = (rawHearts['total'] as num?)?.toInt() ?? (_heartsTotal + delta);
        heartPulses.value = heartPulses.value + 1;
      }
    }
  }

  /// Parses and enqueues a `gift:vap_pag` payload (from REST or Socket.IO).
  ///
  /// - Dedupes by `eventId` (falling back to `txId`) so the sender never plays
  ///   the same animation twice across REST ack + socket broadcast.
  /// - Reads sender identity from flat fields (`senderId`, `senderName`,
  ///   `senderAvatar`) OR nested `sender` (`id`, `displayName`, `avatarUrl`),
  ///   and NEVER falls back to `myId` so another user's gift is never
  ///   misattributed to the local viewer.
  @visibleForTesting
  void enqueueVapPagPayloadForTest(Map<String, dynamic> payload) =>
      _enqueueVapPagPayload(payload);

  void _enqueueVapPagPayload(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    final giftRaw = payload['gift'] is Map
        ? (payload['gift'] as Map).map((k, v) => MapEntry('$k', v))
        : payload;
    final code = '${giftRaw['code'] ?? payload['giftCode'] ?? ''}'.trim();
    if (code.isEmpty) return;

    final rawEventId =
        payload['eventId'] ?? payload['txId'] ?? payload['transactionId'];
    final parsedEventId = rawEventId == null ? '' : '$rawEventId'.trim();
    if (parsedEventId.isNotEmpty) {
      if (!_seenVapPagEventIds.add(parsedEventId)) return;
      if (_seenVapPagEventIds.length > 200) {
        _seenVapPagEventIds
          ..clear()
          ..add(parsedEventId);
      }
    }

    final senderMap = payload['sender'] is Map
        ? (payload['sender'] as Map).map((k, v) => MapEntry('$k', v))
        : const <String, dynamic>{};

    String nonEmpty(Object? v) =>
        v is String ? v.trim() : (v == null ? '' : '$v'.trim());

    final senderId = nonEmpty(payload['senderId']).isNotEmpty
        ? nonEmpty(payload['senderId'])
        : nonEmpty(senderMap['id']);

    final nestedName = nonEmpty(senderMap['displayName']).isNotEmpty
        ? nonEmpty(senderMap['displayName'])
        : nonEmpty(senderMap['username']);
    final senderName = nonEmpty(payload['senderName']).isNotEmpty
        ? nonEmpty(payload['senderName'])
        : (nestedName.isNotEmpty ? nestedName : 'Thính giả');

    final flatAvatar = nonEmpty(payload['senderAvatar']);
    final nestedAvatar = nonEmpty(senderMap['avatarUrl']);
    final senderAvatar = flatAvatar.isNotEmpty
        ? flatAvatar
        : (nestedAvatar.isNotEmpty ? nestedAvatar : null);

    GiftDef? catalogGift;
    for (final g in gifts) {
      if (g.code == code) {
        catalogGift = g;
        break;
      }
    }

    final diamonds = (giftRaw['diamonds'] as num?)?.toInt() ??
        (payload['diamonds'] as num?)?.toInt() ??
        (payload['diamondCost'] as num?)?.toInt() ??
        catalogGift?.diamonds ??
        10;
    final rendererRaw = nonEmpty(giftRaw['renderer'] ?? payload['renderer']);
    final renderer = rendererRaw.isNotEmpty
        ? AlphaGiftRenderer.parse(rendererRaw)
        : (catalogGift?.effect == 'sparkle'
            ? AlphaGiftRenderer.vap
            : AlphaGiftRenderer.pag);

    final req = VapPagGiftPlayRequest(
      eventId: parsedEventId.isNotEmpty
          ? parsedEventId
          : 'vap-${DateTime.now().microsecondsSinceEpoch}',
      giftCode: code,
      giftName: nonEmpty(giftRaw['name'] ?? payload['giftName']).isNotEmpty
          ? nonEmpty(giftRaw['name'] ?? payload['giftName'])
          : (catalogGift?.name ?? code),
      diamonds: diamonds,
      renderer: renderer,
      durationMs: (giftRaw['durationMs'] as num?)?.toInt() ?? 4500,
      senderId: senderId,
      senderDisplayName: senderName,
      senderAvatarUrl: senderAvatar,
      vapxPersonalized:
          giftRaw['vapxPersonalized'] == true ||
          payload['vapxPersonalized'] == true ||
          code == 'sieu_xe_neon',
      globalMarquee:
          giftRaw['globalMarquee'] == true ||
          payload['globalMarquee'] == true ||
          code == 'rong_anh_sang',
      r2AssetUrl: giftRaw['r2AssetKey']?.toString(),
      count: (payload['count'] as num?)?.toInt() ?? 1,
      enqueuedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    vapPagGiftQueue.enqueue(req);
  }

  void _onVapPagGiftSocket(Map<String, dynamic> payload) {
    if (!_belongsToThisRoom(payload)) return;
    _enqueueVapPagPayload(payload);
  }

  void _onSoundboardFxSocket(Map<String, dynamic> payload) {
    if (_disposed || !_belongsToThisRoom(payload)) return;
    final fx = '${payload['fxCode'] ?? ''}';
    if (fx.isEmpty) return;
    _appendMessage(ChatMessage.system(roomId, '🎛️ DJ phát hiệu ứng Soundboard: $fx'));
  }

  void _onWordChainSocket(Map<String, dynamic> payload) {
    if (_disposed || !_belongsToThisRoom(payload)) return;
    final name = '${payload['displayName'] ?? 'Thính giả'}';
    final phrase = '${payload['phrase'] ?? ''}';
    if (phrase.isEmpty) return;
    _appendMessage(ChatMessage.system(roomId, '🎲 Nối từ · $name: "$phrase"'));
  }

  void _onGlobalMarqueeSocket(Map<String, dynamic> payload) {
    if (_disposed) return;
    final sender = '${payload['senderName'] ?? 'Đại gia'}';
    final giftName = '${payload['giftName'] ?? 'Rồng Ánh Sáng'}';
    globalMarqueeBanner.value = '🐉 $sender vừa tặng siêu quà $giftName toàn server!';
    _marqueeClearTimer?.cancel();
    _marqueeClearTimer = Timer(const Duration(seconds: 7), () {
      if (!_disposed) globalMarqueeBanner.value = null;
    });
  }

  Timer? _seatHeartbeatTimer;

  void _syncSeatHeartbeatTimer() {
    if (_disposed || !_joined || _ended || _mySeatIndex < 0) {
      _seatHeartbeatTimer?.cancel();
      _seatHeartbeatTimer = null;
      return;
    }
    _seatHeartbeatTimer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      final idx = _mySeatIndex;
      if (_disposed || !_joined || _ended || idx < 0) return;
      unawaited(api.heartbeatSeat(roomId, idx).catchError((Object _) {}));
    });
  }

  void _onSeatHostMutedSocket(Map<String, dynamic> payload) {
    if (_disposed || !_belongsToThisRoom(payload)) return;
    final muted = payload['muted'] == true;
    if (muted && _micOn) {
      unawaited(_stopMicInternal());
      AppNav.snack('DJ đã tạm tắt micro ghế của bạn.');
    } else if (!muted) {
      AppNav.snack('DJ đã mở khoá micro cho ghế của bạn.');
    }
  }

  Future<void> toggleSeatLock(int index, bool locked) async {
    if (!canModerate) return;
    try {
      final updated = await api.setSeatLock(roomId, index, locked);
      _seats = updated;
      _computeMySeat();
      AppNav.snack(locked ? 'Đã khoá ghế #${index + 1}.' : 'Đã mở khoá ghế #${index + 1}.');
      notifyListeners();
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> toggleSeatHostMute(int index, bool muted) async {
    if (!canModerate) return;
    try {
      final updated = await api.setSeatHostMute(roomId, index, muted);
      _seats = updated;
      _computeMySeat();
      _syncMesh();
      AppNav.snack(
        muted ? 'Đã khoá micro khách tại ghế #${index + 1}.' : 'Đã mở micro cho ghế #${index + 1}.',
      );
      notifyListeners();
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  void setAudioBroadcastMode(AudioBroadcastMode mode) {
    broadcastMode = mode;
    unawaited(_engine?.setBroadcastMode(mode));
    AppNav.snack('Đã chuyển sang ${mode.label}');
    notifyListeners();
  }

  /// Active studio vocal preset (`Radio Ấm`, `Podcast Trong`, `Khử ồn Mạnh`, `Hát Live Stereo`).
  VoicePreset get voicePreset => _engine?.voicePreset ?? VoicePreset.radioWarm;

  Future<void> setVoicePreset(VoicePreset preset) async {
    broadcastMode = preset.isStereoMusic
        ? AudioBroadcastMode.djMusicStereo
        : AudioBroadcastMode.speechMono;
    await _engine?.setVoicePreset(preset);
    AppNav.snack('Chế độ giọng: ${preset.label} (${preset.subtitle})');
    notifyListeners();
  }

  /// Push-to-Talk (nhấn giữ để nói) toggle for seated speakers & DJs.
  bool get pushToTalkEnabled => _engine?.pushToTalkEnabled ?? false;
  bool get pushToTalkPressed => _engine?.pushToTalkPressed ?? false;

  void setPushToTalkMode(bool enabled) {
    _engine?.setPushToTalkMode(enabled);
    syncLevelRelayMute(enabled || !_micOn);
    AppNav.snack(
      enabled
          ? 'Đã bật chế độ Nhấn giữ để nói (PTT).'
          : 'Đã chuyển về Micro mở tự do.',
    );
    notifyListeners();
  }

  void setPushToTalkPressed(bool pressed) {
    if (!pushToTalkEnabled) return;
    _engine?.setPushToTalkPressed(pressed);
    syncLevelRelayMute(!pressed);
    notifyListeners();
  }

  /// Per-speaker local volume (`0.0` = muted only for me, `1.0` = default, `1.5` = boost).
  double peerVolume(String userId) => _engine?.peerVolume(userId) ?? 1.0;

  Future<void> setPeerVolume(String userId, double volume) async {
    await _engine?.setPeerVolume(userId, volume);
    notifyListeners();
  }

  /// Live per-peer audio mesh diagnostics for the Studio Audio & Health sheet.
  List<PeerAudioDiagnostic> get peerDiagnostics =>
      _engine?.peerDiagnostics ?? const <PeerAudioDiagnostic>[];

  Future<void> repairAudioMesh() async {
    await _engine?.repairAudioMesh();
    AppNav.snack('Đang làm mới kết nối âm thanh đa chiều…');
    notifyListeners();
  }

  Future<bool> startMicPreview() async {
    if (_micOn) return false;
    final granted = await _ensureMicPermission();
    _micPermissionGranted = granted;
    if (!granted) return false;
    return await (_engine?.startMicPreview() ?? Future<bool>.value(false));
  }

  Future<void> stopMicPreview() async {
    await _engine?.stopMicPreview();
  }

  void setMicGain(double gain) {
    unawaited(_engine?.setMicGain(gain));
    notifyListeners();
  }

  Future<void> triggerSoundboardFx(String fxCode) async {
    try {
      await api.triggerSoundboardFx(roomId, fxCode);
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  Future<void> submitWordChain(String phrase) async {
    try {
      await api.submitWordChain(roomId, phrase);
    } on ApiException catch (e) {
      AppNav.snack(e.friendly, isError: true);
    }
  }

  /// Saves a real uploaded audio recording (from `POST /api/v1/media`) as a
  /// replayable Cast. Never fabricates a placeholder CDN URL.
  Future<bool> saveCurrentRoomCast({
    required String audioUrl,
    int? durationMs,
    String? summaryAi,
  }) async {
    final cleanedUrl = audioUrl.trim();
    if (cleanedUrl.isEmpty) {
      AppNav.snack('Cần tệp ghi âm hợp lệ đã tải lên để lưu Cast.', isError: true);
      return false;
    }
    try {
      await api.saveRoomCast(
        roomId,
        title: title,
        audioUrl: cleanedUrl,
        durationMs: (durationMs ?? elapsed.inMilliseconds).clamp(5000, 18000000),
        summaryAi: summaryAi ?? 'Bản thu phát lại phòng "$title" của DJ $djName',
      );
      AppNav.snack('Đã lưu buổi phát thành Cast để nghe lại!');
      return true;
    } on ApiException catch (e) {
      if (_emitIfDecree147(e)) return false;
      AppNav.snack(e.friendly, isError: true);
      return false;
    }
  }

  // ------------------------------------------------------------------ dispose
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelAllTimers();
    vapPagGiftQueue.dispose();
    microBatchDecoder.dispose();
    sleepTimer.dispose();
    globalMarqueeBanner.dispose();
    activeGiftCombo.dispose();
    _voicePlayback.dispose();
    _music?.dispose();
    _music = null;
    unawaited(_engineSub?.cancel());
    _engineSub = null;
    // The relay holds a socket subscription and a 10 Hz timer: leaving it alive
    // would keep publishing `audio:level` frames for a room the user has left.
    unawaited(_levelRelay?.dispose());
    _levelRelay = null;
    unawaited(_backgroundSub?.cancel());
    _cancelSubscriptions();
    unawaited(_engine?.dispose());
    _engine = null;
    if (!_giftCtrl.isClosed) unawaited(_giftCtrl.close());
    if (!_toastCtrl.isClosed) unawaited(_toastCtrl.close());
    if (!_musicCtrl.isClosed) unawaited(_musicCtrl.close());
    if (!_seatRequestCtrl.isClosed) unawaited(_seatRequestCtrl.close());
    if (!_scheduleReminderCtrl.isClosed) unawaited(_scheduleReminderCtrl.close());
    if (!_liveProChangedCtrl.isClosed) unawaited(_liveProChangedCtrl.close());
    if (!_decree147Ctrl.isClosed) unawaited(_decree147Ctrl.close());
    if (!_leaderboardUpdateCtrl.isClosed) unawaited(_leaderboardUpdateCtrl.close());
    _messages.dispose();
    heartPulses.dispose();
    reactionTap.dispose();
    if (!_micLevelCtrl.isClosed) unawaited(_micLevelCtrl.close());
    marqueeViewers.dispose();
    if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
    super.dispose();
  }
}

/// Adapts [LiveAudioEngine.setOutputVolume] to the gift layer's [GiftRoomDucker]
/// contract (A4, task-11) so `gift_sound_service.dart` never imports the WebRTC
/// engine directly.
class _LiveRoomDucker implements GiftRoomDucker {
  _LiveRoomDucker(this._engine);

  final LiveAudioEngine _engine;

  @override
  Future<void> duckTo(double volume, Duration duration) =>
      _engine.setOutputVolume(volume, fade: duration);

  @override
  Future<void> unduck(Duration duration) =>
      _engine.setOutputVolume(LiveAudioEngine.fullVolume, fade: duration);
}
