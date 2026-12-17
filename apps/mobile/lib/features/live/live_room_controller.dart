import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show BuildContext;
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/socket_client.dart';
import '../../core/app_services.dart';
import '../../core/config/app_config.dart';
import '../../core/config/feature_flags.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/app_settings.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/state/mini_player.dart';
import '../../core/state/session_cleanup.dart';
import '../../core/utils/formatters.dart';
import '../../services/audio/background_audio_handler.dart';
import '../../services/audio/live_audio_engine.dart';
import '../../services/audio/livekit_audio_engine.dart';
import '../../services/audio/audio_level_relay.dart';
import '../../services/audio/media_engine_adapter.dart';
import '../../services/audio/mic_permission.dart';
import '../../services/audio/mic_profile.dart' show LatencyMode, VoicePreset;
import '../gift/gift_audio_engine.dart';
import '../gift/gift_config.dart';
import '../gift/gift_coordinator.dart';
import '../gift/gift_models.dart';
import '../gift/gift_sender.dart';
import '../social/decree147_gate.dart' show isDecree147Error;
import 'live_pro_api.dart';
import 'live_music_controller.dart' show LiveMusicController, RoomMusicState;
import 'v6_highload_room_engine.dart';
import 'widgets/live_controls.dart';
import 'widgets/chat_voice_bubble.dart';
import 'widgets/floating_reactions.dart' show LiveReactionTap;
import 'widgets/live_toast_layer.dart' show LiveToastEvent, LiveToastKind;
import 'widgets/petal_fairy_banner.dart';
import '../vip/vip_models.dart' show VipStyles;


/// A pending "xin lên ghế" request, shown to the DJ in a bottom sheet.
class SeatRequest {
  const SeatRequest({required this.seatIndex, required this.user, required this.at});

  final int seatIndex;
  final User user;
  final DateTime at;
}

/// An invitation the current user received for a seat.
class SeatInvite {
  const SeatInvite({required this.seatIndex, required this.by, required this.at});

  final int seatIndex;
  final User by;
  final DateTime at;
}

/// Immutable snapshot driving [ConnectionBanner] and [ReconnectingPill] without
/// missing transitions or forcing full-screen rebuilds.
class LiveConnectionState {
  const LiveConnectionState({
    required this.connected,
    required this.socketConnected,
    required this.reconnecting,
    required this.engineState,
    required this.retryCount,
  });

  final bool connected;
  final bool socketConnected;
  final bool reconnecting;
  final AudioEngineState engineState;
  final int retryCount;

  /// True while the room's realtime connection is healthy (not reconnecting
  /// and not failed). Avoids showing a false "Đang kết nối lại…" banner during
  /// initial WebRTC handshake or listen-only rooms when Socket.IO `/rt` is live.
  bool get bannerConnected =>
      !reconnecting &&
      socketConnected &&
      engineState != AudioEngineState.reconnecting &&
      engineState != AudioEngineState.failed;

  @override
  bool operator ==(Object other) =>
      other is LiveConnectionState &&
      other.connected == connected &&
      other.socketConnected == socketConnected &&
      other.reconnecting == reconnecting &&
      other.engineState == engineState &&
      other.retryCount == retryCount;

  @override
  int get hashCode =>
      Object.hash(connected, socketConnected, reconnecting, engineState, retryCount);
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
    this.flags,
    LiveAudioEngine? engine,
    GiftAudioEngine? giftAudio,
  })  : _providedEngine = engine,
        _providedGiftAudio = giftAudio {
    _wireSocket();
    _syncConnectionState();
    SessionCleanup.register(_onSessionCleanup);
  }

  void _onSessionCleanup() {
    if (_disposed || _leaving || _ended) return;
    unawaited(disposeSession());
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
      flags: services.flags,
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
  final FeatureFlags? flags;
  final LiveAudioEngine? _providedEngine;
  final ValueNotifier<bool> needsAudioGestureNotifier = ValueNotifier<bool>(false);

  bool get usingLiveKit => _engine is LiveKitAudioEngine;

  Future<void> resumeLiveAudio() async {
    final e = _engine;
    if (e is LiveKitAudioEngine) {
      await e.resumeAudio();
      needsAudioGestureNotifier.value = e.needsUserGestureForAudio;
    }
  }
  final GiftAudioEngine? _providedGiftAudio;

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
  int _seatVersion = 0;
  int _viewerCount = 0;
  int _heartsTotal = 0;
  int _giftDiamondTotal = 0;
  int _mySeatIndex = -1;
  DateTime? _startedAt;
  DateTime? _joinedAt;
  DateTime? _lastDirectHeartAt;

  bool _joined = false;
  bool _joining = false;
  bool _fatal = false;
  bool _reconnecting = false;
  bool _muted = false;
  bool _micOn = false;
  bool _micPermissionDenied = false;
  MicPermissionResult _lastMicPermissionResult = MicPermissionResult.granted;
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
  int get seatVersion => _seatVersion;
  int get viewerCount => _viewerCount;
  int get heartsTotal => _heartsTotal;
  int get giftDiamondTotal => _giftDiamondTotal;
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
  MicPermissionResult get micPermissionResult => _lastMicPermissionResult;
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
  List<GiftDef> gifts = kGiftCatalog;

  // ---- v6.0 High-Load, Audio Routing, VAP/PAG 3D Queue & Sleep Timer ----
  final AudioDeviceRouter audioDeviceRouter = AudioDeviceRouter();
  AudioBroadcastMode broadcastMode = AudioBroadcastMode.speechMono;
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
  final ValueNotifier<GlobalBannerItem?> activeGlobalBanner = ValueNotifier<GlobalBannerItem?>(null);
  final List<GlobalBannerItem> _globalBannerQueue = <GlobalBannerItem>[];
  final Set<String> _seenGlobalBannerIds = <String>{};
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
    relay.replaceLocalLevels(levels);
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
    if (!_micPermissionGranted || _disposed) {
      // Permission denied/permanentlyDenied: `_warmUpMicForSeat` already
      // flipped `micPermissionDenied` so `LiveRoomPage` presents the flexible
      // permission sheet without stacking a second MicTestSheet on top.
      return false;
    }
    var previewStarted = false;
    if (!_micOn) {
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

  void _resyncAudioOutputRoute() {
    if (_disposed || _ended) return;
    final e = _engine;
    if (e == null || !e.speakerSwitchSupported) return;
    unawaited(e.setSpeakerOn(speakerOn));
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

  /// Narrow high-frequency live-room counters so 1 Hz duration ticks, audience
  /// joins/leaves, heart taps, gifts, and 10 Hz audio bloom NEVER trigger
  /// screen-wide `notifyListeners()` rebuilds (GEMINI.md §1 & §3).
  final ValueNotifier<Duration> elapsedNotifier = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<int> viewerCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> heartsTotalNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> giftDiamondTotalNotifier = ValueNotifier<int>(0);
  final ValueNotifier<double> audioLevelNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<LiveConnectionState> connectionStateNotifier =
      ValueNotifier<LiveConnectionState>(
    const LiveConnectionState(
      connected: false,
      socketConnected: false,
      reconnecting: false,
      engineState: AudioEngineState.idle,
      retryCount: 0,
    ),
  );

  void _syncConnectionState() {
    if (_disposed) return;
    final next = LiveConnectionState(
      connected: isConnected,
      socketConnected: socket.isConnected,
      reconnecting: _reconnecting,
      engineState: engineState,
      retryCount: retryCount,
    );
    if (connectionStateNotifier.value != next) {
      connectionStateNotifier.value = next;
    }
  }

  /// Clears a stale `_reconnecting` flag when healthy realtime traffic proves
  /// both Socket.IO `/rt` and the audio transport are live (e.g. after a brief
  /// transient blip where no second `session:ready` fired).
  void _healStaleReconnectingIfHealthy() {
    if (!_reconnecting || _disposed || _ended) return;
    final eng = _engine;
    final engineHealthy = eng == null || eng.state == AudioEngineState.live;
    if (socket.isConnected && engineHealthy) {
      _reconnecting = false;
      _syncConnectionState();
      notifyListeners();
    }
  }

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
  LiveMusicController get music => _music ??= LiveMusicController(
        clock: socket.clock,
        isSpeakerphonePreferred: () => speakerOn,
        onAudioContextApplied: _resyncAudioOutputRoute,
      );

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
    _levelRelay ??= AudioLevelRelay(socket: socket, selfUserId: myId);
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
    if (roomId.trim().isEmpty) {
      _error = 'Phòng Live không tồn tại.';
      notifyListeners();
      return;
    }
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
      _syncConnectionState();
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

  /// Retry after a failed join or stalled audio/socket link.
  Future<void> retry() async {
    _fatal = false;
    _error = null;
    _ended = false;
    _voluntaryLeave = false;
    _endMessage = null;
    if (_joined) {
      _reconnecting = !socket.isConnected;
      _syncConnectionState();
      notifyListeners();
      socket.ensureConnected();
      await repairAudioMesh();
      return;
    }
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
      _syncConnectionState();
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
  /// all timers, disconnects the RTC mesh, drops the socket room, detaches from
  /// the mini-player immediately, and posts REST leave with a short timeout so
  /// audio NEVER leaks on slow or hung networks.
  @override
  Future<void> leaveRoom() async {
    if (_leaving || _disposed) return;
    _leaving = true;
    final wasJoinedAndLive = _joined && !_ended;
    try {
      _joined = false;
      _ended = true;
      if (!_kicked) _voluntaryLeave = true;
      _mySeatIndex = -1;
      socket.emit('room:leave', <String, dynamic>{'roomId': roomId});
      _cancelSubscriptions();
      if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
      if (identical(miniPlayer.session, this)) {
        miniPlayer.detach(this);
      }
      await _teardownMediaAndTimers();
      if (!_disposed) notifyListeners();
      if (wasJoinedAndLive) {
        try {
          await api.leaveRoom(roomId).timeout(const Duration(seconds: 2));
        } catch (e) {
          debugPrint('LiveRoomController.leaveRoom api failed: $e');
        }
      }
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
    _musicUnduckTimer?.cancel();
    _musicUnduckTimer = null;
    _musicDuckUntil = null;
    _musicTimerDucking = false;
    _vfxOverlayDucking = false;
    _flushWalletPersist();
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
    _subs.add(socket.onMap('gift:received').listen(_onGiftReceived));
    _subs.add(socket.onMap('leaderboard:update').listen(_onLeaderboardUpdate));
    _subs.add(socket.onMap('vip:upgraded').listen(_onVipUpgraded));
    // v3.4.0 live reactions — additive events; a backend that does not emit them
    // simply never fires these, so the room behaves exactly as before.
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
    _subs.add(socket.onMap('soundboard:fx').listen(_onSoundboardFxSocket));
    _subs.add(socket.onMap('minigame:word_chain').listen(_onWordChainSocket));
    _subs.add(socket.onMap('app:global_announcement').listen(_onGlobalBroadcastSocket));
    _subs.add(socket.onMap('app:global_vip_gift').listen(_onGlobalBroadcastSocket));
    _subs.add(socket.onMap('app:global_gift_marquee').listen(_onGlobalMarqueeSocket));
    _subs.add(socket.onMap('seat:host_muted').listen(_onSeatHostMutedSocket));
    _subs.add(socket.statusStream.listen(_onSocketStatus));
    // `socket.authenticated` already fires on BOTH initial connect and every
    // reconnect (`session:ready`). Subscribing `socket.reconnected` as well
    // triggered a duplicate resync + double WebRTC mesh rebuild on every flap.
    _subs.add(socket.authenticated.listen((_) => _onAuthenticated()));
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
    final rawSeatVer = payload['seatVersion'];
    if (rawSeatVer is num && rawSeatVer.toInt() > _seatVersion) {
      _seatVersion = rawSeatVer.toInt();
      microBatchDecoder.syncSeatVersion(_seatVersion);
    }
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
    final activeBroadcasts = payload['activeGlobalBroadcasts'];
    if (activeBroadcasts is List) {
      for (final raw in activeBroadcasts.whereType<Map>()) {
        _enqueueGlobalBanner(GlobalBannerItem.fromServerPayload(
          raw.map((k, v) => MapEntry('$k', v)),
        ));
      }
    }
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
    _syncConnectionState();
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
    if (count is num) _setViewerCount(count.toInt());
    final rawUser = payload['user'];
    if (rawUser is Map) {
      final joinedUser = User.fromJson(rawUser.map((k, v) => MapEntry('$k', v)));
      if (joinedUser.vipTier >= 6 && !joinedUser.ghostMode) {
        final tier = VipStyles.of(joinedUser.vipTier);
        final isSupreme = joinedUser.vipTier >= 10;
        _enqueueGlobalBanner(
          GlobalBannerItem(
            id: 'vip-enter-${joinedUser.id}-${DateTime.now().millisecondsSinceEpoch ~/ 3000}',
            kind: 'vip_entrance',
            badgeLabel: isSupreme ? '👑 VIP 10 CHÍ TÔN' : '✨ VIP ${joinedUser.vipTier} · ${tier.name.toUpperCase()}',
            giftEmoji: isSupreme ? '👑' : '✨',
            senderName: joinedUser.displayName,
            senderVipTier: joinedUser.vipTier,
            message: isSupreme
                ? '${joinedUser.displayName} (VIP 10 Chí Tôn) vừa giá lâm phòng Radio!'
                : '${joinedUser.displayName} (VIP ${joinedUser.vipTier}) vừa tiến vào phòng Radio!',
            durationMs: isSupreme ? 9000 : 6500,
            theme: PetalBannerTheme.vipEntrance,
            accentOverride: tier.color,
          ),
        );
      }
    }
    _scheduleViewerRefresh();
  }

  void _setViewerCount(int next) {
    final safe = next < 0 ? 0 : next;
    _viewerCount = safe;
    if (_viewerCount > _peakViewers) _peakViewers = _viewerCount;
    if (!_disposed && viewerCountNotifier.value != safe) {
      viewerCountNotifier.value = safe;
    }
  }

  void _setHeartsTotal(int next) {
    final safe = next < 0 ? 0 : next;
    _heartsTotal = safe;
    if (!_disposed && heartsTotalNotifier.value != safe) {
      heartsTotalNotifier.value = safe;
    }
  }

  void _setGiftDiamondTotal(int next) {
    final safe = next < 0 ? 0 : next;
    _giftDiamondTotal = safe;
    if (!_disposed && giftDiamondTotalNotifier.value != safe) {
      giftDiamondTotalNotifier.value = safe;
    }
  }

  void _onViewerLeave(Map<String, dynamic> payload) {
    if (_disposed || !_belongsToThisRoom(payload)) return;
    final count = payload['count'];
    if (count is num) _setViewerCount(count.toInt());
    final leftUserId = '${payload['userId'] ?? ''}';
    if (leftUserId.isNotEmpty &&
        leftUserId == myId &&
        !_voluntaryLeave &&
        !_leaving &&
        !_ended &&
        !_kicked) {
      // A secondary tab/device closing or a brief socket reconnect race can emit
      // `room:viewer_leave` for our own userId while our current room socket is
      // STILL healthy. Wait briefly for `room:kicked` (which arrives immediately
      // after on an actual kick); if we were NOT kicked and the socket is still
      // connected, re-assert presence via `room:join` instead of booting ourselves!
      _selfLeaveGraceTimer?.cancel();
      _selfLeaveGraceTimer = Timer(const Duration(milliseconds: 1200), () {
        if (_disposed || _ended || _kicked || _voluntaryLeave || _leaving) return;
        if (socket.isConnected) {
          socket.emitReliable('room:join', <String, dynamic>{'roomId': roomId});
          return;
        }
        if (_mySeatIndex >= 0) {
          _mySeatIndex = -1;
          _syncSeatHeartbeatTimer();
          _syncMesh();
          unawaited(_stopMicInternal());
        }
        _handleSelfRemovedFromRoom();
      });
    }
    _scheduleViewerRefresh();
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
    final prev = _room;
    final room = Room.fromJson(raw.map((k, v) => MapEntry('$k', v)));
    if (room.id.isNotEmpty && room.id != roomId) return;
    _healStaleReconnectingIfHealthy();
    final structuralChanged = prev == null ||
        prev.title != room.title ||
        prev.topic != room.topic ||
        prev.coverUrl != room.coverUrl ||
        prev.isLive != room.isLive ||
        prev.announceJoin != room.announceJoin ||
        prev.expiresAtMs != room.expiresAtMs ||
        prev.dj?.id != room.dj?.id ||
        !listEquals(prev.managerIds, room.managerIds) ||
        room.seats.length != _seats.length ||
        _seatsStructurallyChanged(_seats, room.seats);
    _applyRoom(room, initial: false);
    // `room:update` also carries the final DTO after an end. Without this the
    // screen kept rendering a dead room whenever the `room:ended` event itself
    // was missed (reconnect race, or a client that joined late).
    if (!room.isLive && !_ended) {
      _handleEnded(message: 'Phòng Live đã kết thúc.', byAdmin: false);
      return;
    }
    // High-frequency counters (giftDiamondTotal, likeTotal, listenerCount) are
    // already published via narrow ValueNotifiers in `_applyRoom`; skip full
    // page rebuilds when a gift/heart `room:update` changed no structural UI.
    if (structuralChanged) {
      notifyListeners();
    }
  }

  static bool _seatsStructurallyChanged(List<Seat> a, List<Seat> b) {
    if (b.isEmpty) return false;
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if (a[i].index != b[i].index ||
          a[i].state != b[i].state ||
          a[i].locked != b[i].locked ||
          a[i].micMuted != b[i].micMuted ||
          a[i].user?.id != b[i].user?.id) {
        return true;
      }
    }
    return false;
  }

  void _onHeartUpdate(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final total = payload['likeTotal'];
    if (total is num) _setHeartsTotal(total.toInt());
    final byUserId = '${payload['byUserId'] ?? ''}';
    if (byUserId.isEmpty || byUserId != myId) {
      _lastDirectHeartAt = DateTime.now();
      heartPulses.value = heartPulses.value + 1;
    }
  }

  void _onSeatUpdate(Map<String, dynamic> payload) {
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    final raw = payload['seats'];
    if (raw is! List) return;
    final rawVer = payload['seatVersion'];
    if (rawVer is num) {
      final incomingVer = rawVer.toInt();
      if (incomingVer > 0 && incomingVer <= _seatVersion) return;
      if (incomingVer > _seatVersion) {
        _seatVersion = incomingVer;
        microBatchDecoder.syncSeatVersion(incomingVer);
      }
    }
    final previousSeat = _mySeatIndex;
    final wasHostMuted = _isMySeatHostMuted();
    _seats = Seat.listFrom(raw);
    _computeMySeat();
    final isNowHostMuted = _isMySeatHostMuted();
    // Always sync speaker topology BEFORE opening mic so newly seated guests
    // expand their mesh to all room peers and fellow seated speakers cleanly.
    _syncMesh();
    if (_mySeatIndex < 0 && previousSeat >= 0) {
      // We were removed / left our seat: stop publishing immediately.
      unawaited(_stopMicInternal(syncServer: false));
    } else if (_mySeatIndex >= 0 && isNowHostMuted) {
      if (_micOn) {
        unawaited(_stopMicInternal(syncServer: false));
      }
      if (!wasHostMuted) {
        AppNav.snack('DJ đã tạm tắt micro ghế của bạn.');
      }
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

  void _onGiftReceived(Map<String, dynamic> payload) {
    if (_disposed || _ended) return;
    if (!_belongsToThisRoom(payload)) return;
    final rawTotal = payload['roomDiamondTotal'] ?? payload['giftDiamondTotal'];
    if (rawTotal is num && rawTotal.toInt() > _giftDiamondTotal) {
      _setGiftDiamondTotal(rawTotal.toInt());
    }
    try {
      _ingestGift(GiftEvent.fromJson(payload));
    } catch (e) {
      debugPrint('LiveRoomController gift:received parse failed: $e');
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
            _setHeartsTotal(likeTotal.toInt());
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
    if (_disposed) return;
    if (!_joined) {
      _syncConnectionState();
      return;
    }
    final down = status == SocketStatus.disconnected ||
        status == SocketStatus.reconnecting ||
        status == SocketStatus.error;
    if (down) {
      final changed = !_reconnecting;
      _reconnecting = true;
      _syncConnectionState();
      if (changed) notifyListeners();
    } else if (status == SocketStatus.connected) {
      final eng = _engine;
      if (_reconnecting && (eng == null || eng.state == AudioEngineState.live)) {
        _reconnecting = false;
      }
      _syncConnectionState();
      notifyListeners();
    } else {
      _syncConnectionState();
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
      final engine = _engine;
      if (engine != null &&
          !engine.isRetryScheduled &&
          engine.state != AudioEngineState.reconnecting) {
        unawaited(engine.reconnectToLiveEdge());
      }
    }
    if (_mySeatIndex >= 0) {
      final idx = _mySeatIndex;
      unawaited(api.heartbeatSeat(roomId, idx).catchError((Object _) {}));
    }
  }

  Future<void> _resyncRoom({bool retriedAfterGone = false}) async {
    if (_disposed || _ended) return;
    try {
      final room = await api.room(roomId);
      if (_disposed || _ended) return;
      _applyRoom(room, initial: false);
      if (!room.isLive) {
        _handleEnded(
          message: djName.isNotEmpty
              ? 'DJ $djName đã kết thúc phòng Live.'
              : 'Phòng Live đã kết thúc.',
          byAdmin: false,
        );
        return;
      }
    } on ApiException catch (e) {
      if (_disposed || _ended) return;
      // 410 ROOM_ENDED / STREAM_STOPPED. A transient 1-2s DJ network flap can
      // momentarily backdate `dj_heartbeat_at`; verify ONCE after 2.2 s before
      // kicking listeners so brief DJ handovers never interrupt an active show.
      if (e.isRoomGone) {
        if (!retriedAfterGone && e.code != 'STREAM_STOPPED') {
          await Future<void>.delayed(const Duration(milliseconds: 2200));
          if (_disposed || _ended) return;
          await _resyncRoom(retriedAfterGone: true);
          return;
        }
        _handleEnded(
          message: djName.isNotEmpty
              ? 'DJ $djName đã kết thúc phòng Live.'
              : e.friendly,
          byAdmin: e.code == 'STREAM_STOPPED',
        );
        return;
      }
      debugPrint('LiveRoomController._resyncRoom failed: $e');
    } catch (e) {
      debugPrint('LiveRoomController._resyncRoom failed: $e');
    }
    if (_disposed || _ended) return;
    _reconnecting = false;
    _syncConnectionState();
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
    _setViewerCount(room.listenerCount);
    _setHeartsTotal(room.likeTotal);
    _setGiftDiamondTotal(room.giftDiamondTotal);
    _startedAt ??= room.startedAt;
    if (!_disposed) elapsedNotifier.value = elapsed;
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
    if (_providedEngine == null) {
      await AppConfig.ensureRemoteConfigLoaded(api, flags ?? FeatureFlags());
      if (_disposed || _ended) return;
    }
    // TURN credentials are issued by the server (rotating, never embedded in
    // the APK). Empty list → the engine falls back to its built-in STUN.
    final iceServers = _providedEngine == null ? await api.iceServers() : const <Map<String, dynamic>>[];
    if (_disposed || _ended) return;
    final useLiveKit = _providedEngine == null && AppConfig.useLiveKit;
    LiveAudioEngine engine;
    if (_providedEngine != null) {
      engine = _providedEngine;
    } else if (useLiveKit) {
      final lkEngine = LiveKitAudioEngine(
        socket,
        tokenFetcher: api.livekitToken,
        jitterTargetMs: settings.jitterTargetMs,
        latencyMode: settings.latencyMode,
        deviceRouter: audioDeviceRouter,
      );
      lkEngine.onAudioGestureNeededChanged = (needed) {
        if (!_disposed) needsAudioGestureNotifier.value = needed;
      };
      lkEngine.onMicStateChanged = (micOn) {
        if (_disposed) return;
        if (_micOn != micOn) {
          _micOn = micOn;
          syncLevelRelayMute(!micOn);
          notifyListeners();
        }
      };
      engine = lkEngine;
    } else {
      engine = LiveAudioEngine(
        socket,
        jitterTargetMs: settings.jitterTargetMs,
        latencyMode: settings.latencyMode,
        iceServers: iceServers.isEmpty ? null : iceServers,
      );
    }
    _engine = engine;
    _engineSub = engine.stateStream.listen(_onEngineState);
    // The relay must exist BEFORE the engine's first stats sample, otherwise the
    // first peer levels are handed to a null relay and silently dropped until the
    // next sample. `startLevelRelay` is idempotent, so calling it here guarantees
    // ordering regardless of which path joined the room.
    startLevelRelay(roomId);
    final isSpeaker = isDj || isSeated;
    if (engine is LiveKitAudioEngine) {
      const retryDelays = <Duration>[
        Duration(seconds: 1),
        Duration(seconds: 2),
        Duration(seconds: 4),
      ];
      Object? lastError;
      var connectedOk = false;
      for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
        if (_disposed || _ended) break;
        try {
          await engine.connect(
            roomId: roomId,
            selfUserId: myId,
            publisherIds: _publisherIds(),
            isSelfSpeaker: isSpeaker,
            preferInitiator: (auth.user?.ghostMode ?? false) && !isSpeaker,
          );
          connectedOk = true;
          break;
        } catch (e) {
          lastError = e;
          debugPrint('LiveRoomController: LiveKit connect attempt ${attempt + 1} failed: $e');
          if (attempt < retryDelays.length && !_disposed && !_ended) {
            await Future<void>.delayed(retryDelays[attempt]);
          }
        }
      }
      if (!connectedOk && !_disposed && !_ended) {
        debugPrint('LiveRoomController: LiveKit connect exhausted retries: $lastError');
        engine.markFailed();
        _error = 'Không kết nối được âm thanh phòng Live.';
        _onEngineState(AudioEngineState.failed);
      }
    } else {
      try {
        await engine.connect(
          roomId: roomId,
          selfUserId: myId,
          publisherIds: _publisherIds(),
          isSelfSpeaker: isSpeaker,
          preferInitiator: (auth.user?.ghostMode ?? false) && !isSpeaker,
        );
      } catch (e) {
        debugPrint('LiveRoomController: engine connect failed: $e');
      }
    }
    if (_disposed || _ended) {
      await _stopAudio();
      return;
    }
    // Re-seed all sinks now that the relay exists: assigning a sink immediately
    // pushes the current value (see the engine setters), so no sample is lost.
    engine.levelSink = _publishMicLevel;
    engine.peerLevelSink = _publishPeerLevels;
    engine.audioLevelSink = (level) {
      if (!_disposed && (audioLevelNotifier.value - level).abs() > 0.005) {
        audioLevelNotifier.value = level;
      }
    };
  }

  void _onEngineState(AudioEngineState state) {
    if (_disposed) return;
    switch (state) {
      case AudioEngineState.reconnecting:
        _reconnecting = true;
        _syncConnectionState();
        notifyListeners();
        break;
      case AudioEngineState.live:
        // ALWAYS sync & notify on entering `live` — even when `_reconnecting`
        // was false (e.g. initial WebRTC connect took > 1.5 s and tripped
        // `ConnectionBanner.showAfter`). Skipping `notifyListeners()` left
        // "Đang kết nối lại…" stuck on screen while WebRTC audio was live!
        if (socket.isConnected) {
          _reconnecting = false;
        }
        _syncConnectionState();
        notifyListeners();
        break;
      case AudioEngineState.failed:
        _reconnecting = false;
        _error = 'Không kết nối được âm thanh phòng Live.';
        _syncConnectionState();
        notifyListeners();
        break;
      case AudioEngineState.idle:
      case AudioEngineState.connecting:
        _syncConnectionState();
        break;
    }
  }

  Future<bool> _ensureMicPermission() => _warmUpMicForSeat();

  bool _isMySeatHostMuted() {
    final idx = _mySeatIndex;
    if (idx < 0) return false;
    for (final seat in _seats) {
      if (seat.index == idx) return seat.isOccupied && seat.hostMuted;
    }
    return false;
  }

  /// Flexible re-check / re-request of microphone access from inside the room.
  Future<MicPermissionResult> retryMicPermission() async {
    final granted = await _warmUpMicForSeat();
    if (granted && !_disposed && !_ended && canPublish && !_micOn && !_isMySeatHostMuted()) {
      await _startMicInternal();
    }
    return _lastMicPermissionResult;
  }

  /// Silent check (no OS prompt) used when returning from OS App Settings.
  Future<MicPermissionResult> refreshMicPermissionFromResume() async {
    final result = await MicPermission.checkStatus();
    if (_disposed) return result;
    _lastMicPermissionResult = result;
    if (result == MicPermissionResult.granted) {
      _micPermissionDenied = false;
      _micPermissionGranted = true;
      notifyListeners();
      if (!_ended && canPublish && !_micOn && !_isMySeatHostMuted()) {
        unawaited(_startMicInternal());
      }
    }
    return result;
  }

  Future<bool> _startMicInternal({bool fromDjStart = false, bool syncServer = true}) async {
    if (_disposed || _ended) return false;
    if (micRequestsBlocked && !fromDjStart) {
      // Listen-only mode: only the DJ may publish.
      notifyListeners();
      return false;
    }
    if (!fromDjStart && _isMySeatHostMuted()) {
      AppNav.snack('DJ đã tạm tắt micro ghế của bạn.', isError: true);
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
      if (syncServer && _mySeatIndex >= 0) {
        final index = _mySeatIndex;
        unawaited(
          api.setSeatMic(roomId, index, false).catchError((Object err) {
            if (err is ApiException && (err.statusCode == 403 || err.code == 'HOST_MUTED')) {
              if (!_disposed && !_ended) {
                unawaited(_stopMicInternal(syncServer: false));
                AppNav.snack(err.friendly, isError: true);
              }
              return _seatFallback(index);
            }
            return _seatFallback(index);
          }),
        );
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

  Future<void> _stopMicInternal({bool syncServer = true}) async {
    if (_engine == null) {
      _micOn = false;
      syncLevelRelayMute(true);
      notifyListeners();
      return;
    }
    await _engine!.stopMic();
    _micOn = false;
    syncLevelRelayMute(true);
    notifyListeners();
    if (syncServer && _mySeatIndex >= 0) {
      final index = _mySeatIndex;
      unawaited(api.setSeatMic(roomId, index, true).catchError((Object _) => _seatFallback(index)));
    }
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
    if (!_disposed) elapsedNotifier.value = elapsed;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || _ended) return;
      final nowElapsed = elapsed;
      elapsedNotifier.value = nowElapsed;
      _background?.updateElapsed(nowElapsed);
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

  /// Uploads chat media with the first-class `purpose:'live'`. Retries with
  /// `'chat'` ONLY if an older backend rejects the `'live'` purpose enum;
  /// preserves the real server error (format/size/quota) instead of swallowing it.
  Future<String?> _uploadLiveMedia(Uint8List bytes, String mimeType) async {
    try {
      final media = await api.uploadImage(bytes: bytes, mimeType: mimeType, purpose: 'live');
      return media.url;
    } on ApiException catch (e) {
      final isPurposeReject = e.statusCode == 400 &&
          (e.message.toLowerCase().contains('purpose') || e.code == 'VALIDATION');
      if (!isPurposeReject) rethrow;
      final fallback = await api.uploadImage(bytes: bytes, mimeType: mimeType, purpose: 'chat');
      return fallback.url;
    }
  }

  Future<void> sendImageBytes(Uint8List bytes, {String mimeType = 'image/jpeg'}) async {
    if (!_joined || _ended) return;
    try {
      final url = await _uploadLiveMedia(bytes, mimeType);
      if (url == null || url.isEmpty) {
        AppNav.snack('Không tải được ảnh lên.', isError: true);
        return;
      }
      // Best-effort Decree 147 Edge AI moderation audit trail for live-room image comments
      try {
        await api.sendRoomImageComment(
          roomId: roomId,
          webpUrl: url.startsWith('http') ? url : api.absoluteUrl(url),
          byteSize: bytes.length.clamp(1, 6 * 1024 * 1024),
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
      AppNav.snack('Không gửi được ảnh: ${ApiException.friendlyMessage(e)}', isError: true);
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
      AppNav.snack('Không gửi được tin nhắn thoại: ${ApiException.friendlyMessage(e)}', isError: true);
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
    _setHeartsTotal(_heartsTotal + n);
    _lastDirectHeartAt = DateTime.now();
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
      if (total is num) _setHeartsTotal(total.toInt());
    } catch (_) {
      // offline hearts are best-effort — the room must stay calm
    }
  }

  // ------------------------------------------------------------------ seats
  Future<bool> _warmUpMicForSeat() async {
    final result = await MicPermission.warmUp();
    if (_disposed) return false;
    _lastMicPermissionResult = result;
    if (result == MicPermissionResult.denied ||
        result == MicPermissionResult.permanentlyDenied ||
        result == MicPermissionResult.unsupported) {
      _micPermissionDenied = true;
      _micPermissionGranted = false;
      notifyListeners();
      return false;
    }
    _micPermissionDenied = false;
    _micPermissionGranted = true;
    notifyListeners();
    return true;
  }

  Future<void> requestSeat(int index) async {
    if (micRequestsBlocked) {
      AppNav.snack('Phòng đang ở chế độ chỉ nghe.', isError: true);
      return;
    }
    if (!await _warmUpMicForSeat()) return;
    if (_disposed || _ended) return;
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
      AppNav.snack('Không gửi được yêu cầu: ${ApiException.friendlyMessage(e)}', isError: true);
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
    if (!await _warmUpMicForSeat()) return;
    if (_disposed || _ended) return;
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
          await _stopMicInternal(syncServer: false);
        } else {
          await _startMicInternal(syncServer: false);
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

  // ------------------------------------------------------------------ gifts (v8.2)
  /// The 6 official gifts (server catalog overlaid on the local authoritative config).
  /// Listens ONLY to `gift:received`; legacy gift events are ignored.
  final GiftCoordinator giftCoordinator = GiftCoordinator();

  Timer? _walletPersistTimer;
  int? _pendingWalletBalance;

  void _scheduleWalletPersist(int balance) {
    _pendingWalletBalance = balance;
    _walletPersistTimer?.cancel();
    _walletPersistTimer = Timer(const Duration(milliseconds: 900), _flushWalletPersist);
  }

  void _flushWalletPersist() {
    _walletPersistTimer?.cancel();
    _walletPersistTimer = null;
    final nextBalance = _pendingWalletBalance;
    _pendingWalletBalance = null;
    if (nextBalance == null) return;
    final current = auth.user;
    if (current != null &&
        !current.isUnlimitedDiamonds &&
        current.diamonds != nextBalance) {
      unawaited(auth.applyUser(current.copyWith(diamonds: nextBalance)));
    }
  }

  late final GiftAudioEngine giftAudio = _providedGiftAudio ??
      GiftAudioEngine(
        voiceActive: _anyoneSpeaking,
        isSpeakerphonePreferred: () => speakerOn,
        onAudioContextApplied: _resyncAudioOutputRoute,
      );

  late final GiftSender giftSender = GiftSender(
    roomId: roomId,
    balance: auth.user?.diamonds ?? 0,
    unlimited: auth.user?.isUnlimitedDiamonds ?? false,
    transport: _giftTransport,
  );

  /// True while a seated guest / the host is audibly speaking (gift ducking).
  bool _anyoneSpeaking() {
    for (final v in peerLevelsSnapshot.values) {
      if (v > 0.08) return true;
    }
    return false;
  }

  Future<void> _loadGifts() async {
    List<GiftDef> resolved;
    try {
      final base = await api.giftCatalog();
      resolved = <GiftDef>[
        for (final cfg in kGiftCatalog)
          () {
            final m = base.where((g) => g.code == cfg.code);
            return m.isEmpty ? cfg : resolveGift(m.first);
          }(),
      ];
    } catch (e) {
      debugPrint('LiveRoomController: gift catalog load failed: $e');
      resolved = kGiftCatalog;
    }
    final changed = resolved.length != gifts.length ||
        List<int>.generate(resolved.length, (i) => i).any(
          (i) =>
              resolved[i].code != gifts[i].code ||
              resolved[i].name != gifts[i].name ||
              resolved[i].diamonds != gifts[i].diamonds ||
              resolved[i].durationMs != gifts[i].durationMs,
        );
    gifts = resolved;
    if (changed && !_disposed) notifyListeners();
  }

  /// Re-fetches the gift catalog.
  Future<void> refreshGifts() => _loadGifts();

  /// Targets for the gift drawer: the host first, then everyone seated.
  List<GiftTarget> giftTargets() {
    final out = <GiftTarget>[];
    final seen = <String>{};
    final dj = _room?.dj;
    if (dj != null && dj.id.isNotEmpty && dj.id != myId) {
      out.add(GiftTarget(
        id: dj.id,
        name: dj.displayName,
        avatarUrl: dj.avatarUrl,
        initials: dj.initials,
        isHost: true,
      ));
      seen.add(dj.id);
    }
    for (final s in seats) {
      final u = s.user;
      if (!s.isOccupied || u == null || u.id == myId || !seen.add(u.id)) continue;
      out.add(GiftTarget(id: u.id, name: u.displayName, avatarUrl: u.avatarUrl, initials: u.initials));
    }
    return out;
  }

  User? _userById(String id) {
    final dj = _room?.dj;
    if (dj != null && dj.id == id) return dj;
    for (final s in seats) {
      if (s.user?.id == id) return s.user;
    }
    final u = auth.user;
    if (u != null && u.id == id) return u;
    return null;
  }

  /// Sends one gift (optimistic wallet + rollback in [GiftSender]).
  Future<GiftSendOutcome> sendGiftTo(GiftDef gift, String receiverId, {int quantity = 1}) {
    if (_pendingWalletBalance == null) {
      giftSender.syncIfIdle(auth.user?.diamonds, auth.user?.isUnlimitedDiamonds);
    }
    return giftSender.send(gift: gift, receiverId: receiverId, quantity: quantity);
  }

  Future<GiftSendResponse> _giftTransport(GiftSendRequest r) async {
    try {
      final res = await api.sendGiftV73(
        roomId: r.roomId,
        receiverId: r.receiverId,
        giftId: r.giftId,
        quantity: r.quantity,
        clientRequestId: r.clientRequestId,
      );
      _applyGiftResponse(r, res);
      return res;
    } on ApiException catch (e) {
      _emitIfDecree147(e);
      rethrow;
    }
  }

  void _applyGiftResponse(GiftSendRequest r, GiftSendResponse res) {
    final user = auth.user;
    if (user != null && !res.unlimited && user.diamonds != res.balance) {
      // Debounce AuthState + SharedPreferences disk persistence so rapid gift
      // taps never stall Frame 0 of the VFX with disk I/O or global rebuilds.
      _scheduleWalletPersist(res.balance);
    }
    // Local echo: same eventId as the socket broadcast => shown exactly once.
    // On real 2-device networks Socket `gift:received` often beats the HTTP
    // response; bail early if the coordinator already accepted this eventId.
    final raw = res.event;
    final eventId = (raw?['eventId'] ?? raw?['id'] ?? '').toString();
    if (eventId.isNotEmpty && giftCoordinator.hasSeenEventId(eventId)) return;
    final cfg = giftById(r.giftId);
    final sender = user;
    final receiver = _userById(r.receiverId);
    if (cfg == null || sender == null || receiver == null) return;
    _ingestGift(GiftEvent(
      eventId: eventId.isEmpty ? 'local-${r.clientRequestId}' : eventId,
      roomId: r.roomId,
      gift: cfg,
      sender: sender,
      receiver: receiver,
      startsAtMs: DateTime.now().millisecondsSinceEpoch,
      count: r.quantity,
      durationMs: cfg.durationMs,
      comboKey: res.comboKey ?? (raw?['comboKey'])?.toString(),
      comboCount: res.comboCount ?? (raw?['comboCount'] as num?)?.toInt(),
    ));
  }

  void _ingestGift(GiftEvent event) {
    if (_disposed) return;
    if (!giftCoordinator.ingest(event)) return; // dedupe: REST echo + socket
    final resolved = resolveGift(event.gift);
    if (resolved.renderType != kRenderComboToast) {
      _duckMusicFor(Duration(milliseconds: resolved.durationMs.clamp(500, 20000)));
    }
  }

  /// Test hook: feed a raw `gift:received` payload.
  @visibleForTesting
  void ingestGiftReceivedForTest(Map<String, dynamic> payload) => _onGiftReceived(payload);

  Timer? _musicUnduckTimer;
  DateTime? _musicDuckUntil;
  bool _musicTimerDucking = false;
  bool _vfxOverlayDucking = false;

  void _syncMusicDuck() {
    final controller = _music;
    if (controller == null || !controller.hasTrack) return;
    unawaited(controller.setDucked(_vfxOverlayDucking || _musicTimerDucking));
  }

  /// Driven by `GiftEffectHost.onEffectStart` / `onEffectEnd` so background
  /// music stays ducked cleanly across sequential queued gifts and always
  /// restores when the queue drains.
  void setGiftVfxDucking(bool active) {
    if (_disposed) return;
    _vfxOverlayDucking = active;
    if (!active) {
      _musicDuckUntil = null;
      _musicTimerDucking = false;
      _musicUnduckTimer?.cancel();
      _musicUnduckTimer = null;
    }
    _syncMusicDuck();
  }

  /// Lowers the music while any gift effect is on screen using a monotonic
  /// deadline rather than a single-timer refcount (which could previously leak
  /// `> 0` and leave music stuck at 35% volume on consecutive gifts).
  void _duckMusicFor(Duration tail) {
    final controller = _music;
    if (controller == null || !controller.hasTrack) return;
    final now = DateTime.now();
    final candidate = now.add(tail);
    _musicTimerDucking = true;
    final shouldReschedule = _musicDuckUntil == null ||
        candidate.isAfter(_musicDuckUntil!) ||
        _musicUnduckTimer == null;
    if (shouldReschedule) {
      _musicDuckUntil = candidate;
      _musicUnduckTimer?.cancel();
      _musicUnduckTimer = Timer(tail, () {
        _musicUnduckTimer = null;
        _musicDuckUntil = null;
        _musicTimerDucking = false;
        _syncMusicDuck();
      });
    }
    _syncMusicDuck();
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
      AppNav.snack('Không đặt được nhạc nền: ${ApiException.friendlyMessage(e)}', isError: true);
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
      AppNav.snack('Không điều khiển được nhạc nền: ${ApiException.friendlyMessage(e)}', isError: true);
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
      AppNav.snack('Không tắt được nhạc nền: ${ApiException.friendlyMessage(e)}', isError: true);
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
      if (e.isRoomGone) {
        _handleEnded(message: 'Bạn đã kết thúc phòng Live.', byAdmin: false);
        return;
      }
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
      if (viewers.length > _viewerCount) _setViewerCount(viewers.length);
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
    if (!await _warmUpMicForSeat()) return false;
    if (_disposed || _ended) return false;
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
      AppNav.snack('Không vào được hàng chờ: ${ApiException.friendlyMessage(e)}', isError: true);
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
      AppNav.snack('Không cập nhật được chế độ phòng: ${ApiException.friendlyMessage(e)}', isError: true);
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
      AppNav.snack('Không lưu được lịch: ${ApiException.friendlyMessage(e)}', isError: true);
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
    final hostName = '${payload['djName'] ?? ''}'.trim();
    final effectiveHost = hostName.isNotEmpty ? hostName : djName.trim();
    if (message is String && message.trim().isNotEmpty) {
      if (message.trim() == 'DJ đã rời phòng' || message.trim() == 'DJ đã kết thúc phòng') {
        return effectiveHost.isNotEmpty
            ? 'DJ $effectiveHost đã đóng phòng Live. Cảm ơn bạn đã lắng nghe!'
            : 'DJ đã đóng phòng Live. Cảm ơn bạn đã lắng nghe!';
      }
      return message.trim();
    }
    final reason = '${payload['reason'] ?? ''}';
    switch (reason) {
      case 'admin_stop':
        return 'Ban quản trị đã dừng phòng Live này vì vi phạm quy định.';
      case 'timeout':
        return 'Phòng Live đã kết thúc do hết thời lượng cho phép.';
      default:
        return effectiveHost.isNotEmpty
            ? 'DJ $effectiveHost đã kết thúc phòng Live. Cảm ơn bạn đã lắng nghe!'
            : 'DJ đã kết thúc phòng Live. Cảm ơn bạn đã lắng nghe!';
    }
  }

  void _handleEnded({required String message, required bool byAdmin}) {
    if (_ended) return;
    _ended = true;
    _joined = false;
    _endByAdmin = byAdmin;
    _endMessage = message;

    // 1. Detach from the mini-player FIRST (before marking LivePresence ended!)
    //    so `MiniPlayerState._onLivePresenceChanged` cannot race and invoke
    //    `leaveRoom()` (`_voluntaryLeave = true`), which would suppress the
    //    DJ-closed notification dialog for viewers!
    if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
    if (identical(miniPlayer.session, this)) {
      miniPlayer.detach(this);
    } else {
      miniPlayer.setExpanded(false);
    }

    // 2. Tell the shared registry: every other surface (lobby, follow rail,
    //    profile badge, Discover, ranking) repaints immediately.
    LivePresence.instance.markEnded(roomId, terminal: true);

    // 3. Stop all audio, background music, level relay, voice playback & timers.
    unawaited(_teardownMediaAndTimers());
    _cancelSubscriptions();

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
    if (_disposed || _ended || !_belongsToThisRoom(payload)) return;
    _healStaleReconnectingIfHealthy();
    unawaited(microBatchDecoder.ingestBatchFrame(payload));

    final rawListenerCount = payload['listenerCount'];
    if (rawListenerCount is num) {
      _setViewerCount(rawListenerCount.toInt());
    }

    // Priority Lane 0 (zero-drop): seat, manager, gift, count & global broadcast frames.
    final rawPriority = payload['priority'];
    if (rawPriority is List) {
      for (final item in rawPriority.whereType<Map>()) {
        final type = '${item['kind'] ?? item['type'] ?? ''}';
        final rawData = item['payload'] ?? item['data'];
        if (rawData is! Map) continue;
        final data = rawData.map((k, v) => MapEntry('$k', v));
        switch (type) {
          case 'room:count':
            final c = data['count'];
            if (c is num) _setViewerCount(c.toInt());
            break;
          case 'seat:update':
            if (data['seats'] is List) {
              _onSeatUpdate(data);
            }
            break;
          case 'dj:managers_update':
            final rawIds = data['managerIds'];
            if (rawIds is List) {
              _applyManagerIds(rawIds.map((e) => '$e').toList(growable: false));
            }
            break;
          case 'gift:received':
          case 'gift:play':
            _onGiftReceived(data);
            break;
          case 'global:announcement':
            _onGlobalBroadcastSocket(data);
            break;
        }
      }
    }

    // Priority Lane 1 (capped chat): batch-append in a single list copy & preserve VIP badges.
    final rawChat = payload['chat'];
    if (rawChat is List && rawChat.isNotEmpty) {
      final list = List<ChatMessage>.from(_messages.value);
      final seenIds = <String>{
        for (final m in list)
          if (m.id.isNotEmpty && !m.pending) m.id,
      };
      var changed = false;
      for (final item in rawChat.whereType<Map>()) {
        final m = item.map((k, v) => MapEntry('$k', v));
        final msgId = '${m['id'] ?? 'b-${DateTime.now().microsecondsSinceEpoch}'}';
        if (msgId.isNotEmpty && !seenIds.add(msgId)) continue;
        final userId = '${m['userId'] ?? ''}';
        final vipTier = (m['vipTier'] as num?)?.toInt() ?? (m['crownTier'] as num?)?.toInt() ?? 0;
        final tsMs = (m['ts'] as num?)?.toInt();
        final createdAt = tsMs != null && tsMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(tsMs)
            : DateTime.now();
        final msg = ChatMessage(
          id: msgId,
          roomId: roomId,
          type: m['kind'] == 'image_webp' ? 'image' : 'text',
          text: '${m['text'] ?? ''}',
          imageUrl: m['imageUrl']?.toString(),
          user: User(
            id: userId,
            username: userId.isNotEmpty ? userId : 'user',
            displayName: '${m['displayName'] ?? 'Thính giả'}',
            vipTier: vipTier,
          ),
          createdAt: createdAt,
        );
        if (userId.isNotEmpty && userId == myId) {
          final pendingIdx = list.indexWhere(
            (existing) =>
                existing.pending &&
                existing.type == msg.type &&
                (existing.text ?? '') == (msg.text ?? '') &&
                (existing.imageUrl ?? '') == (msg.imageUrl ?? ''),
          );
          if (pendingIdx >= 0) list.removeAt(pendingIdx);
        }
        list.add(msg);
        _advanceMessageCursor(tsMs);
        changed = true;
      }
      if (changed) {
        _messages.value = List<ChatMessage>.unmodifiable(_trim(list));
      }
    }

    // Priority Lane 2 (aggregated hearts): update total and avoid double-pulsing when
    // direct `heart:update` already animated within the last 700ms.
    final rawHearts = payload['hearts'];
    if (rawHearts is Map) {
      final delta = (rawHearts['delta'] as num?)?.toInt() ?? 0;
      final rawTotal = (rawHearts['total'] as num?)?.toInt();
      if (rawTotal != null && rawTotal > _heartsTotal) {
        _setHeartsTotal(rawTotal);
      } else if (delta > 0 && rawTotal == null) {
        _setHeartsTotal(_heartsTotal + delta);
      }
      if (delta > 0) {
        final lastDirect = _lastDirectHeartAt;
        if (lastDirect == null || DateTime.now().difference(lastDirect) > const Duration(milliseconds: 700)) {
          heartPulses.value = heartPulses.value + 1;
        }
      }
    }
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

  static int _bannerPriority(String kind) {
    if (kind == 'admin_broadcast') return 3;
    if (kind == 'vip_gift') return 2;
    return 1;
  }

  void _enqueueGlobalBanner(GlobalBannerItem item) {
    if (_disposed) return;
    if (item.id.isNotEmpty && !_seenGlobalBannerIds.add(item.id)) return;
    if (_seenGlobalBannerIds.length > 120) {
      _seenGlobalBannerIds.clear();
      _seenGlobalBannerIds.add(item.id);
    }
    final incomingPrio = _bannerPriority(item.kind);
    final current = activeGlobalBanner.value;
    if (current == null) {
      activeGlobalBanner.value = item;
      return;
    }
    // Admin broadcasts and exclusive VIP gifts always preempt ordinary VIP entrances.
    final currentPrio = _bannerPriority(current.kind);
    if (incomingPrio > currentPrio && current.kind == 'vip_entrance') {
      _globalBannerQueue.insert(0, current);
      activeGlobalBanner.value = item;
      return;
    }
    // Insert ahead of lower-priority items in the queue (stable FIFO within same priority).
    var insertIdx = _globalBannerQueue.length;
    for (var i = 0; i < _globalBannerQueue.length; i++) {
      if (incomingPrio > _bannerPriority(_globalBannerQueue[i].kind)) {
        insertIdx = i;
        break;
      }
    }
    _globalBannerQueue.insert(insertIdx, item);
    if (_globalBannerQueue.length > 8) {
      // Evict the lowest-priority oldest entry from the tail.
      _globalBannerQueue.removeLast();
    }
  }

  /// Advances the global petal/fairy-dust banner queue after the current banner finishes.
  void dismissActiveGlobalBanner() {
    if (_disposed) return;
    if (_globalBannerQueue.isNotEmpty) {
      activeGlobalBanner.value = _globalBannerQueue.removeAt(0);
    } else {
      activeGlobalBanner.value = null;
    }
  }

  void _onGlobalBroadcastSocket(Map<String, dynamic> payload) {
    if (_disposed) return;
    _enqueueGlobalBanner(GlobalBannerItem.fromServerPayload(payload));
  }

  void _onGlobalMarqueeSocket(Map<String, dynamic> payload) {
    if (_disposed) return;
    final hasStructured = payload['id'] != null && payload['kind'] != null;
    if (hasStructured) {
      _enqueueGlobalBanner(GlobalBannerItem.fromServerPayload(payload));
      return;
    }
    final sender = '${payload['senderName'] ?? 'Đại gia'}';
    final receiver = '${payload['receiverName'] ?? ''}'.trim();
    final roomTitle = '${payload['roomTitle'] ?? ''}'.trim();
    final giftName = '${payload['giftName'] ?? 'Vũ Điệu Sao Băng (VIP)'}';
    final msg = receiver.isNotEmpty
        ? '🌠 $sender vừa tặng quà VIP độc quyền $giftName đến $receiver${roomTitle.isNotEmpty ? ' tại phòng 「$roomTitle」' : ''}!'
        : '🌠 $sender vừa tặng siêu quà $giftName toàn server!';
    _enqueueGlobalBanner(
      GlobalBannerItem(
        id: 'marquee-${payload['eventId'] ?? DateTime.now().millisecondsSinceEpoch}',
        kind: 'vip_gift',
        badgeLabel: 'QUÀ VIP ĐỘC QUYỀN',
        giftEmoji: '🌠',
        senderName: sender,
        receiverName: receiver.isNotEmpty ? receiver : null,
        roomId: payload['roomId']?.toString(),
        roomTitle: roomTitle.isNotEmpty ? roomTitle : null,
        giftName: giftName,
        message: msg,
        durationMs: 15000,
        theme: PetalBannerTheme.celestialSakura,
      ),
    );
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
    if (_engine == null) {
      await _createEngineAndConnect();
    } else {
      await _engine!.repairAudioMesh();
    }
    AppNav.snack('Đang làm mới kết nối âm thanh đa chiều…');
    notifyListeners();
  }

  /// Re-acquires the active microphone after a wired/Bluetooth headset switch.
  Future<void> refreshAudioInput() async {
    await _engine?.refreshAudioInput();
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
    SessionCleanup.unregister(_onSessionCleanup);
    _disposed = true;
    _cancelAllTimers();
    giftCoordinator.dispose();
    unawaited(giftAudio.dispose());
    giftSender.dispose();
    microBatchDecoder.dispose();
    sleepTimer.dispose();
    globalMarqueeBanner.dispose();
    activeGlobalBanner.dispose();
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
    if (!_toastCtrl.isClosed) unawaited(_toastCtrl.close());
    if (!_musicCtrl.isClosed) unawaited(_musicCtrl.close());
    if (!_seatRequestCtrl.isClosed) unawaited(_seatRequestCtrl.close());
    if (!_scheduleReminderCtrl.isClosed) unawaited(_scheduleReminderCtrl.close());
    if (!_liveProChangedCtrl.isClosed) unawaited(_liveProChangedCtrl.close());
    if (!_decree147Ctrl.isClosed) unawaited(_decree147Ctrl.close());
    if (!_leaderboardUpdateCtrl.isClosed) unawaited(_leaderboardUpdateCtrl.close());
    _messages.dispose();
    heartPulses.dispose();
    elapsedNotifier.dispose();
    viewerCountNotifier.dispose();
    heartsTotalNotifier.dispose();
    giftDiamondTotalNotifier.dispose();
    audioLevelNotifier.dispose();
    connectionStateNotifier.dispose();
    reactionTap.dispose();
    if (!_micLevelCtrl.isClosed) unawaited(_micLevelCtrl.close());
    marqueeViewers.dispose();
    if (identical(LiveRoomController.current, this)) LiveRoomController.current = null;
    super.dispose();
  }
}
