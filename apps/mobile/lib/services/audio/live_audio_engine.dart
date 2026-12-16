import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/api/socket_client.dart';
import 'audio_level_monitor.dart';
import 'media_engine_adapter.dart'
    show AudioBroadcastMode, AudioDeviceRouter, DualModeOpusSdpTransformer;
import 'mic_profile.dart';

/// Lifecycle of the live audio transport.
enum AudioEngineState {
  /// Not connected and not trying (no room joined yet, or disposed).
  idle,

  /// Peers/ICE are being established for the first time.
  connecting,

  /// Audio is flowing (or the room has no other publishers — a DJ alone).
  live,

  /// A network flap was detected; the engine is recovering and must never
  /// replay stale audio — it will re-mesh and jump to the live edge.
  reconnecting,

  /// The transport could not be established at all (all peers failed).
  failed,
}

/// Thrown by [LiveAudioEngine.startMic] when the microphone can never be
/// acquired. The controller turns this into a friendly permission sheet and
/// keeps the user in the room as a listener.
class AudioEngineException implements Exception {
  AudioEngineException(this.code, this.message);

  /// `MIC_PERMISSION_DENIED` | `MIC_UNAVAILABLE` | `RTC_FAILED`.
  final String code;
  final String message;

  bool get isPermissionDenied => code == 'MIC_PERMISSION_DENIED';

  @override
  String toString() => 'AudioEngineException($code: $message)';
}

/// Reconnect retry policy — the *schedule and budget* of live-audio recovery.
///
/// ## Why a policy object and not another state enum
///
/// The engine already owns the state machine: [AudioEngineState] has
/// `connecting`/`live`/`reconnecting`/`failed`, and both the reconnect banner and
/// the debug overlay read it. A second enum would give the process two answers to
/// "what is the connection doing" that could drift apart — a banner claiming
/// "reconnecting" while the overlay says "live".
///
/// So this class models **no state**. It answers only the two questions the state
/// machine cannot:
///
///  1. *how long before attempt N?* — [delayForAttempt]
///  2. *have we run out of attempts?* — [isExhausted]
///
/// ## The schedule
///
/// 1 s → 2 s → 4 s → 8 s, four attempts, then give up. The doubling has a concrete
/// reason: a flapping network emits a burst of drop events, and reconnecting
/// immediately on each one rebuilds every peer connection (tear down + re-offer),
/// which on a 4-peer mesh is several SDP round-trips and a fresh jitter buffer
/// each time. Backing off lets the network settle.
///
/// A successful mesh resets the budget, so a room that drops once an hour never
/// exhausts its retries.
class ReconnectPolicy {
  const ReconnectPolicy({
    this.backoff = defaultBackoff,
    this.maxAttempts = 4,
  });

  /// Default schedule: 1 s, 2 s, 4 s, 8 s.
  static const List<Duration> defaultBackoff = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
  ];

  /// Delay before each attempt, indexed by attempt − 1.
  final List<Duration> backoff;

  /// Attempts allowed before the connection is considered permanently failed.
  final int maxAttempts;

  /// Delay before attempt number [attempt] (1-based). Overshooting returns the
  /// last entry instead of throwing, so a caller can never crash the engine with
  /// an arithmetic slip.
  Duration delayForAttempt(int attempt) {
    if (backoff.isEmpty) return Duration.zero;
    if (attempt <= 0) return backoff.first;
    final index = attempt - 1;
    return index < backoff.length ? backoff[index] : backoff.last;
  }

  /// True when [attempts] already made means no further attempt should be tried.
  bool isExhausted(int attempts) => attempts >= maxAttempts;

  /// Whether the terminal callback should fire after failing at [attempts].
  bool shouldNotifyPermanentFailure(int attempts) => isExhausted(attempts);
}


/// Read-only per-peer audio diagnostics snapshot for the live Audio Health sheet.
class PeerAudioDiagnostic {
  const PeerAudioDiagnostic({
    required this.userId,
    required this.connected,
    required this.micOn,
    required this.isSpeaker,
    required this.localVolume,
    this.rttMs,
    this.lossPct,
    this.jitterMs,
    this.inboundBytes = 0,
    this.outboundBytes = 0,
  });

  final String userId;
  final bool connected;
  final bool micOn;
  final bool isSpeaker;
  final double localVolume;
  final double? rttMs;
  final double? lossPct;
  final double? jitterMs;
  final int inboundBytes;
  final int outboundBytes;
}

/// Pure, unit-testable W3C Perfect Negotiation & mesh-pruning decision helpers.
abstract final class PerfectNegotiationLogic {
  /// Deterministic W3C Perfect Negotiation role: higher userId is always polite
  /// and rolls back its own offer when glare happens. Never mutated at runtime.
  static bool isPolite({required String selfUserId, required String peerUserId}) {
    if (selfUserId.isEmpty || peerUserId.isEmpty) return false;
    return selfUserId.compareTo(peerUserId) > 0;
  }

  /// Deterministic initial offerer on peer creation (lower userId offers first).
  static bool isInitialOfferer({required String selfUserId, required String peerUserId}) {
    if (selfUserId.isEmpty || peerUserId.isEmpty) return false;
    return selfUserId.compareTo(peerUserId) < 0;
  }

  /// Returns whether an incoming remote offer should be ignored (impolite glare).
  static bool shouldIgnoreIncomingOffer({
    required bool polite,
    required bool makingOffer,
    required bool signalingStable,
    required bool settingRemoteAnswerPending,
  }) {
    final offerCollision = makingOffer || !signalingStable || settingRemoteAnswerPending;
    return !polite && offerCollision;
  }

  /// Computes which peers this node should maintain WebRTC PeerConnections with.
  ///
  /// - Speakers (DJ or seated guest, or anyone with an active mic) connect to
  ///   every room member (all other speakers + all listeners).
  /// - Passive listeners connect ONLY to active speakers (DJ + occupied seats),
  ///   eliminating O(L²) listener-to-listener PeerConnection waste.
  /// - Legacy servers that do not send `isSpeaker` metadata fall back safely to
  ///   `serverPeers` when `speakerPeers` and `publishers` are both empty.
  static Set<String> computeWantedMeshPeers({
    required String? selfUserId,
    required bool selfIsSpeaker,
    required bool selfMicOn,
    required Set<String> publishers,
    required Set<String> serverPeers,
    required Set<String> speakerPeers,
    required bool hasRoleMetadata,
  }) {
    final Set<String> wanted;
    if (selfIsSpeaker || selfMicOn) {
      wanted = <String>{...publishers, ...serverPeers};
    } else if (hasRoleMetadata || publishers.isNotEmpty || speakerPeers.isNotEmpty) {
      wanted = <String>{...publishers, ...speakerPeers};
    } else {
      wanted = <String>{...serverPeers};
    }
    wanted.removeWhere((id) => id.isEmpty || id == selfUserId);
    return wanted;
  }

  /// Determines whether an existing peer should be pruned when `rtc:peers` or
  /// publisher hints change.
  ///
  /// Ghost-mode listeners are intentionally omitted from public `rtc:peers`
  /// rosters (`ghost_mode = 1`) and connect to the DJ/speakers via an inbound
  /// `rtc:offer`. Speakers MUST NOT prune active inbound listener peers simply
  /// because they do not appear in the public roster; they are only closed on
  /// `rtc:bye`, terminal ICE/DTLS failure, or when this client stops speaking.
  static bool shouldPrunePeer({
    required bool inWanted,
    required bool isInboundListener,
    required bool selfIsSpeaker,
    required bool isTerminalFailure,
  }) {
    if (inWanted) return false;
    if (isInboundListener && selfIsSpeaker && !isTerminalFailure) return false;
    return true;
  }
}

/// One remote peer connection with a single persistent audio transceiver and
/// serialized W3C Perfect Negotiation signaling queue.
class _Peer {
  _Peer({
    required this.userId,
    required this.pc,
    required this.initialOfferer,
    required this.polite,
  });

  final String userId;
  RTCPeerConnection pc;

  /// Deterministic initial offerer for cold-start connection setup.
  final bool initialOfferer;

  /// Immutable W3C Perfect Negotiation role: higher userId rolls back on glare.
  final bool polite;

  /// True while `createOffer` + `setLocalDescription` is in progress.
  bool makingOffer = false;
  /// ICE restarts already tried since the last healthy connection.
  int iceRestartAttempts = 0;

  /// True when an impolite peer ignored a colliding offer and should also ignore
  /// its paired ICE candidates until the next clean offer/answer cycle.
  bool ignoreOffer = false;

  /// True while applying a remote answer so a simultaneous incoming offer is
  /// recognized as an offer collision.
  bool isSettingRemoteAnswerPending = false;

  /// A local track/direction/preset change still needs to be signalled.
  bool needsNegotiation = false;

  /// Single persistent Unified Plan audio transceiver (`mid: 0`).
  /// Reused across mute/unmute/preset swaps via `replaceTrack` + `setDirection`.
  RTCRtpTransceiver? audioTransceiver;

  Timer? renegotiateTimer;

  MediaStream? remoteStream;
  MediaStreamTrack? remoteTrack;
  String? remoteTrackId;

  /// Web-only audio sink.
  VideoRenderer? renderer;

  final List<RTCIceCandidate> pendingIce = <RTCIceCandidate>[];
  final List<RTCRtpSender> senders = <RTCRtpSender>[];

  RTCPeerConnectionState? connectionState;
  RTCIceConnectionState? iceConnectionState;
  bool hasRemoteDescription = false;
  bool closed = false;

  /// True when this peer initiated an inbound `rtc:offer` to us while we are
  /// speaking (e.g., a ghost-mode admin listener omitted from public `rtc:peers`).
  bool isInboundListener = false;

  // Per-peer live diagnostics populated by `_pollStats`.
  double? rttMs;
  double? lossPct;
  double? jitterMs;
  int inboundBytes = 0;
  int outboundBytes = 0;

  // Serializes all SDP/transceiver operations on this peer to prevent races.
  Future<void> _sigChain = Future<void>.value();

  Future<void> enqueue(Future<void> Function() task) {
    final next = _sigChain.then((_) async {
      if (closed) return;
      await task();
    });
    _sigChain = next.catchError((Object _) {});
    return next;
  }

  bool get isConnected =>
      connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
      ((connectionState == null ||
              connectionState == RTCPeerConnectionState.RTCPeerConnectionStateNew ||
              connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnecting) &&
          (iceConnectionState == RTCIceConnectionState.RTCIceConnectionStateConnected ||
              iceConnectionState == RTCIceConnectionState.RTCIceConnectionStateCompleted));
}

/// WebRTC mesh transport for a DNK Radio live room.
///
/// Topology (documented, deliberate):
///  * 1 DJ + up to 3 seated guests are publishers → at most 4 publishing peers.
///  * Listeners are receive-only and connect to the DJ only → at most 6 peer
///    connections for any node, which is comfortably inside what a mesh can do.
///  * Production scale-out (hundreds/thousands of listeners) swaps this class
///    for an SFU client behind the same public surface; the controller, UI and
///    mini-player never learn about the topology change.
///
/// Latency strategy:
///  * `rtcpMuxPolicy: require` + `bundlePolicy: max-bundle` → one transport.
///  * Opus is moved to the front of the SDP payload list and in-band FEC is
///    forced on (`useinbandfec=1`), so a lost packet is repaired locally instead
///    of forcing a jitter-buffer expansion.
///  * `RTCRtpTransceiver.setCodecPreferences` is attempted when the platform
///    exposes usable capabilities; failures are swallowed.
///  * flutter_webrtc 1.6.3 does not expose `RTCRtpReceiver.jitterBufferTarget`
///    (verified against the package source: `webrtc_interface 1.5.1` has no such
///    member). The supported way to guarantee “live edge, never replay” is to
///    rebuild the peer connections on every reconnect — a fresh receiver means
///    a fresh jitter buffer and zero queued RTP. That is exactly what
///    [reconnectToLiveEdge] does.
///
/// Everything platform-specific is wrapped in `try/catch`; on web and in widget
/// tests the engine degrades to a silent no-op instead of crashing.
class LiveAudioEngine {
  LiveAudioEngine(
    this._socket, {
    int jitterTargetMs = 90,
    List<Map<String, dynamic>>? iceServers,
    LatencyMode latencyMode = LatencyMode.balanced,
    ReconnectPolicy? reconnectPolicy,
    bool previewOnly = false,
  })  : _jitterTargetMs = (latencyMode == LatencyMode.balanced
                ? jitterTargetMs
                : latencyMode.jitterTargetMs)
            .clamp(0, 2000),
        _latencyMode = latencyMode,
        _governor = JitterGovernor(
          mode: latencyMode,
          startMs: latencyMode == LatencyMode.balanced
              ? jitterTargetMs
              : latencyMode.jitterTargetMs,
        ),
        _micProfiles = MicProfile.constraintChain(latencyMode),
        _iceServers = iceServers ?? _resolveIceServers(),
        _reconnectPolicy = reconnectPolicy ?? defaultReconnectPolicy {
    if (!previewOnly) {
      _subs.add(_socket.onMap('rtc:signal').listen(_onSignal));
      _subs.add(_socket.onMap('rtc:peers').listen(_onPeers));
      _subs.add(_socket.statusStream.listen(_onSocketStatus));
      _subs.add(_socket.authenticated.listen((_) => _onSocketAuthenticated()));
    }
  }

  /// The default schedule used by every production engine.
  static const ReconnectPolicy defaultReconnectPolicy = ReconnectPolicy();

  static const List<Map<String, dynamic>> _defaultIceServers = <Map<String, dynamic>>[
    <String, dynamic>{'urls': 'stun:stun.l.google.com:19302'},
    <String, dynamic>{'urls': 'stun:stun1.l.google.com:19302'},
  ];

  /// `--dart-define=DNK_DISABLE_STUN=true` removes external STUN servers.
  /// Needed for LAN/CI proof runs where DNS to `stun.l.google.com` is blocked
  /// (those produce harmless `icecandidateerror 701` events); production keeps
  /// STUN enabled for NAT traversal.
  ///
  /// TURN is required for listeners on mobile/CGNAT networks, where a direct or
  /// STUN-reflexive path does not exist. Configure it at build time:
  ///
  /// ```
  /// --dart-define=TURN_URL=turn:turn.example.com:3478?transport=udp
  /// --dart-define=TURN_USERNAME=dnk
  /// --dart-define=TURN_CREDENTIAL=secret
  /// ```
  ///
  /// `TURN_URLS` accepts a comma-separated list (udp + tcp + tls) and wins over
  /// `TURN_URL`. With no values the engine keeps the STUN-only behaviour.
  static List<Map<String, dynamic>> _resolveIceServers() {
    const disabled = bool.fromEnvironment('DNK_DISABLE_STUN');
    final servers = <Map<String, dynamic>>[];
    if (!disabled) servers.addAll(_defaultIceServers);

    const turnList = String.fromEnvironment('TURN_URLS');
    const turnUrl = String.fromEnvironment('TURN_URL');
    const turnUser = String.fromEnvironment('TURN_USERNAME');
    const turnCred = String.fromEnvironment('TURN_CREDENTIAL');
    final urls = (turnList.isNotEmpty ? turnList : turnUrl)
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (urls.isEmpty) return servers;

    if (turnUser.isEmpty || turnCred.isEmpty) {
      debugPrint('LiveAudioEngine: TURN urls set without credentials; ignoring TURN');
      return servers;
    }
    for (final url in urls) {
      servers.add(<String, dynamic>{
        'urls': url,
        'username': turnUser,
        'credential': turnCred,
      });
    }
    return servers;
  }

  final SocketClient _socket;
  int _jitterTargetMs;
  LatencyMode _latencyMode;

  /// Adapts the jitter target to the measured path, on top of the user's floor.
  final JitterGovernor _governor;

  /// Set once [_pollStats] has asked for a renegotiation off a governor change,
  /// so a churning link cannot schedule one offer per stats tick.
  bool _governorOfferPending = false;

  /// Clears [_governorOfferPending] after a cool-down. Held as a field so
  /// [dispose] can cancel it — a stray timer outliving the engine is exactly
  /// what the widget test framework reports as a leak.
  Timer? _governorCooldown;
  List<MicProfile> _micProfiles;
  final List<Map<String, dynamic>> _iceServers;

  final StreamController<AudioEngineState> _stateCtrl = StreamController<AudioEngineState>.broadcast();
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  final Map<String, _Peer> _peers = <String, _Peer>{};

  /// Hint set from the controller (DJ + occupied seats).
  final Set<String> _publishers = <String>{};

  /// Authoritative membership from the server's `rtc:peers` (every presence
  /// entry).
  final Set<String> _serverPeers = <String>{};

  /// Subset of peers who are active speakers (DJ or seated guest or micOn).
  final Set<String> _speakerPeers = <String>{};
  bool _hasServerRoleMetadata = false;
  bool _selfIsSpeaker = false;
  bool _preferInitiator = false;

  final Map<String, bool> _peerMic = <String, bool>{};
  final Map<String, int> _peerMicSeq = <String, int>{};

  /// Per-speaker local output gain (`0.0..1.5`, default `1.0`). Persists across
  /// peer rebuilds so locally muting or boosting a speaker sticks.
  final Map<String, double> _peerVolumes = <String, double>{};

  /// Active studio vocal preset (`radioWarm`, `podcastCrisp`, `noisyRoom`, `liveSinging`).
  VoicePreset _voicePreset = VoicePreset.radioWarm;

  /// Local mic preview loopback state (drives `MicTestSheet` without publishing).
  MediaStream? _previewStream;
  RTCPeerConnection? _previewPcA;
  RTCPeerConnection? _previewPcB;
  Timer? _previewTimer;
  bool _previewActive = false;
  bool _pollingLevel = false;

  /// True when Push-to-Talk mode is enabled for the local mic.
  bool _pushToTalkEnabled = false;
  bool _pushToTalkPressed = false;

  String? _roomId;
  String? _selfUserId;
  MediaStream? _localStream;
  bool _micOn = false;
  bool _outputMuted = false;

  /// Room output gain (0..1). Kept separately from [_outputMuted] so a gift
  /// duck (A4, §2.1 rule 5) can lower the room without touching the user's own
  /// mute switch, and restore it to exactly the previous level afterwards.
  double _outputVolume = 1.0;
  Timer? _volumeRampTimer;

  bool _disposed = false;
  bool _disposing = false;
  bool _flapped = false;
  int _epoch = 0;
  double? _rttMs;
  AudioEngineState _state = AudioEngineState.idle;

  Timer? _statsTimer;
  Timer? _reconnectTimer;
  Timer? _fallbackOfferTimer;

  /// Compile-time tracing switch (`--dart-define=DNK_AUDIO_LOGS=true`); the QA
  /// proof harness enables it, production builds compile it out.
  static const bool _audioLogs = bool.fromEnvironment('DNK_AUDIO_LOGS');

  static void _log(String message) {
    if (_audioLogs) debugPrint('AUDIO $message');
  }

  // ------------------------------------------------------------------ surface
  AudioEngineState get state => _state;

  Stream<AudioEngineState> get stateStream => _stateCtrl.stream;

  /// True while the local microphone is publishing.
  bool get micOn => _micOn;

  /// True when the transport is healthy: socket up + mesh established.
  bool get connected => _socket.isConnected && _state == AudioEngineState.live;

  /// Estimated peer round-trip time in ms (best peer), for a signal meter.
  double? get rttMs => _rttMs;

  /// Number of remote peers in the mesh.
  int get peers => _peers.values.where((p) => !p.closed).length;

  Set<String> _wantedPeerIds() => PerfectNegotiationLogic.computeWantedMeshPeers(
        selfUserId: _selfUserId,
        selfIsSpeaker: _selfIsSpeaker,
        selfMicOn: _micOn,
        publishers: _publishers,
        serverPeers: _serverPeers,
        speakerPeers: _speakerPeers,
        hasRoleMetadata: _hasServerRoleMetadata,
      );

  /// Updates whether THIS client is currently a speaker (DJ or seated guest).
  ///
  /// When switching from listener → speaker, the mesh expands immediately so
  /// all room listeners and fellow speakers establish audio paths with us.
  /// When leaving a seat, listener-to-listener connections are pruned cleanly.
  Future<void> setSelfSpeaker(bool isSpeaker) async {
    if (_disposed || _selfIsSpeaker == isSpeaker) return;
    _selfIsSpeaker = isSpeaker;
    if (_roomId != null) {
      await _updatePublishers(_publishers.toList());
    }
  }

  /// Active vocal studio preset (`Radio Ấm`, `Podcast Trong`, `Khử ồn Mạnh`, `Hát Live Stereo`).
  VoicePreset get voicePreset => _voicePreset;

  /// Push-to-Talk state (when enabled, mic only transmits audio while pressed).
  bool get pushToTalkEnabled => _pushToTalkEnabled;
  bool get pushToTalkPressed => _pushToTalkPressed;

  void setPushToTalkMode(bool enabled) {
    _pushToTalkEnabled = enabled;
    if (!enabled) {
      _pushToTalkPressed = false;
      _setLocalTracksEnabled(_micOn);
    } else {
      _pushToTalkPressed = false;
      _setLocalTracksEnabled(false);
    }
  }

  void setPushToTalkPressed(bool pressed) {
    if (!_pushToTalkEnabled || !_micOn) return;
    _pushToTalkPressed = pressed;
    _setLocalTracksEnabled(pressed);
  }

  void _setLocalTracksEnabled(bool enabled) {
    final stream = _localStream;
    if (stream == null) return;
    for (final track in stream.getAudioTracks()) {
      track.enabled = enabled;
    }
  }

  /// Per-speaker local gain (`0.0` = muted for me, `1.0` = default, `1.5` = boost).
  double peerVolume(String userId) => _peerVolumes[userId] ?? 1.0;

  Future<void> setPeerVolume(String userId, double volume) async {
    final clamped = volume.clamp(0.0, 1.5).toDouble();
    if ((clamped - 1.0).abs() < 0.01) {
      _peerVolumes.remove(userId);
    } else {
      _peerVolumes[userId] = clamped;
    }
    await _applyOutputVolume();
  }

  double _effectiveGainForPeer(String userId) {
    if (_outputMuted) return 0.0;
    final perPeer = _peerVolumes[userId] ?? 1.0;
    return (_outputVolume * perPeer).clamp(0.0, 1.5);
  }

  /// Live diagnostics snapshot for every active peer in the room.
  List<PeerAudioDiagnostic> get peerDiagnostics => _peers.values
      .where((p) => !p.closed)
      .map(
        (p) => PeerAudioDiagnostic(
          userId: p.userId,
          connected: p.isConnected,
          micOn: _peerMic[p.userId] ?? false,
          isSpeaker: _speakerPeers.contains(p.userId) || _publishers.contains(p.userId),
          localVolume: peerVolume(p.userId),
          rttMs: p.rttMs,
          lossPct: p.lossPct,
          jitterMs: p.jitterMs,
          inboundBytes: p.inboundBytes,
          outboundBytes: p.outboundBytes,
        ),
      )
      .toList(growable: false);

  /// 1-tap audio mesh repair: ICE-restarts existing peers or rebuilds failed ones
  /// without kicking the user out of the room or closing their microphone.
  Future<void> repairAudioMesh() async {
    if (_disposed || _roomId == null) return;
    _emit('rtc:announce', <String, dynamic>{
      'roomId': _roomId,
      'micOn': _micOn,
      'renegotiate': true,
    });
    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      if (peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        await _rebuildPeer(peer.userId, offerIfNeeded: true);
      } else {
        unawaited(_negotiatePeer(peer, iceRestart: true));
      }
    }
  }

  /// Number of remote peers whose ICE/DTLS is currently connected.
  int get connectedPeers => _peers.values.where((p) => p.isConnected).length;

  // ------------------------------------------------------- reconnect retries
  //
  // There is deliberately **no second state enum**. [AudioEngineState] already
  // models the recovery lifecycle (`reconnecting` → `live`/`failed`), and a
  // parallel enum would let the banner and the debug overlay disagree — one
  // showing "reconnecting" while the other says "live". The retry bookkeeping
  // below is a *counter and a schedule*, not a state: it augments the existing
  // transitions instead of duplicating them.
  //
  // Consumers read the state from `engine.state` / `engine.stateStream` and the
  // attempt count from [retryCount]. That keeps exactly one source of truth.

  /// How many automatic reconnect attempts have been made since the last
  /// successful connection. Reset to 0 the moment the mesh is `live`.
  int get retryCount => _retryCount;

  /// Invoked once when the retry budget is exhausted and the engine settles on
  /// [AudioEngineState.failed]. The controller uses it to surface "mất kết nối"
  /// and stop its spinner; the overlay reads the same fact from [state], so a
  /// missing callback is harmless.
  void Function()? onPermanentFailure;

  /// Recovery schedule (1 s / 2 s / 4 s / 8 s, 4 attempts). See [ReconnectPolicy]
  /// for why this is a policy object and not a second state enum.
  ReconnectPolicy get reconnectPolicy => _reconnectPolicy;

  /// Maximum number of automatic reconnect attempts before [AudioEngineState.failed].
  int get maxReconnectAttempts => _reconnectPolicy.maxAttempts;

  /// The backoff schedule, exposed read-only for the overlay/tests.
  List<Duration> get reconnectBackoff => _reconnectPolicy.backoff;

  final ReconnectPolicy _reconnectPolicy;

  int _retryCount = 0;

  /// True while a backoff-delayed attempt is queued, so a burst of flaps cannot
  /// start a parallel schedule. The delay itself lives on the *existing*
  /// [_reconnectTimer] — there is deliberately no second retry timer.
  bool _retryScheduled = false;
  bool get isRetryScheduled => _retryScheduled;

  /// Last callback fired for the terminal state, so `onPermanentFailure` runs
  /// once per failure rather than once per `failed` transition.
  bool _permanentFailureFired = false;

  bool get outputMuted => _outputMuted;

  /// Whether the room is routed to the loudspeaker (true) or the earpiece.
  ///
  /// A live room is normally on the loudspeaker — a radio should sound like one —
  /// but a listener in a quiet room, or one holding the phone to their ear, wants
  /// the earpiece. Resetting this on every room entry would be wrong, so the
  /// engine keeps the last choice for the life of the instance and re-applies it
  /// whenever the audio session is (re)configured.
  bool get speakerOn => _speakerOn;
  bool _speakerOn = true;

  /// Routes room audio to the loudspeaker or the earpiece.
  ///
  /// Best-effort by design: a platform that refuses the switch keeps playing on
  /// whatever route it had, which is far better than tearing the room down over
  /// an output preference.
  Future<void> setSpeakerOn(bool enabled) async {
    if (_disposed) return;
    _speakerOn = enabled;
    try {
      if (kIsWeb) return;
      await AudioDeviceRouter().setSpeakerRoute(enabled);
      await Helper.setSpeakerphoneOn(enabled);
    } catch (e) {
      _log('speaker route unavailable: $e');
    }
  }

  /// True when the platform advertises more than one usable output route, so the
  /// UI can hide the switch instead of offering a control that does nothing.
  bool get speakerSwitchSupported => !kIsWeb;

  /// Full room volume — the value a duck restores to (A4, §2.1 rule 5).
  static const double fullVolume = 1.0;

  /// Current room output gain (0..1). 1.0 = full volume, 0.3 = ducked for a
  /// gift sting. Independent of [outputMuted].
  double get outputVolume => _outputVolume;

  /// Sets the room output gain with a smooth ramp (A4 ducking, §2.1 rule 5).
  ///
  /// The gift layer asks for `0.3` over 200 ms while a gift theme plays, and
  /// `1.0` over 600 ms when it ends. The ramp is done client-side in ~20 ms
  /// steps because the underlying native call is a step, not a fade — a single
  /// jump would be audible as a click on the room track.
  ///
  /// Mobile: applies [Helper.setVolume] to every remote audio track.
  /// Web: `RTCVideoRenderer` only exposes `muted`, so the duck degrades to a
  /// boolean mute above 0.5 gain and unmute below it (documented limitation of
  /// the web platform, not a silent no-op).
  Future<void> setOutputVolume(double volume, {Duration fade = Duration.zero}) async {
    final target = volume.clamp(0.0, 1.0).toDouble();
    _volumeRampTimer?.cancel();
    _volumeRampTimer = null;
    if (fade <= Duration.zero) {
      _outputVolume = target;
      await _applyOutputVolume();
      return;
    }
    final start = _outputVolume;
    const stepMs = 20;
    final steps = (fade.inMilliseconds / stepMs).ceil().clamp(1, 200);
    var step = 0;
    final completer = Completer<void>();
    _volumeRampTimer = Timer.periodic(const Duration(milliseconds: stepMs), (timer) {
      if (_disposed) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete();
        return;
      }
      step++;
      final t = (step / steps).clamp(0.0, 1.0);
      // Perceptual curve so the fade is even to the ear, not to the sampler.
      final eased = t * t * (3.0 - 2.0 * t);
      _outputVolume = start + (target - start) * eased;
      unawaited(_applyOutputVolume());
      if (step >= steps) {
        timer.cancel();
        _volumeRampTimer = null;
        _outputVolume = target;
        unawaited(_applyOutputVolume());
        if (!completer.isCompleted) completer.complete();
      }
    });
    return completer.future;
  }

  /// Pushes [_outputVolume] × per-peer gain (× mute) to every remote audio track.
  Future<void> _applyOutputVolume() async {
    for (final peer in _peers.values) {
      final gain = _effectiveGainForPeer(peer.userId);
      final stream = peer.remoteStream;
      final track = peer.remoteTrack;
      if (kIsWeb) {
        try {
          peer.renderer?.muted = gain < 0.05;
        } catch (_) {
          // best-effort
        }
      } else {
        if (stream != null) {
          for (final t in stream.getAudioTracks()) {
            unawaited(Helper.setVolume(gain, t).catchError((Object _) {}));
          }
        } else if (track != null) {
          unawaited(Helper.setVolume(gain, track).catchError((Object _) {}));
        }
      }
    }
  }

  String? get selfUserId => _selfUserId;

  String? get roomId => _roomId;

  /// Jitter target requested by the app settings (ms). Exposed for diagnostics.
  int get jitterTargetMs => _jitterTargetMs;

  /// The latency/quality mode this engine is tuned for.
  LatencyMode get latencyMode => _latencyMode;

  /// Active Opus broadcast mode (`speechMono` 48–80kbps vs `djMusicStereo` 128kbps).
  AudioBroadcastMode get broadcastMode => _broadcastMode;
  AudioBroadcastMode _broadcastMode = AudioBroadcastMode.speechMono;

  /// Studio microphone input gain preference (`0.2..2.0`, default `1.0`).
  /// Note: `Helper.setVolume` on Android/iOS is strictly for remote playback tracks
  /// and distorts/silences local capture tracks when called on them, so capture gain
  /// is governed cleanly by AGC/VoicePreset profiles rather than `Helper.setVolume`.
  double get micGain => _micGain;
  double _micGain = 1.0;

  Future<void> setMicGain(double gain) async {
    _micGain = gain.clamp(0.2, 2.0);
  }

  int _effectiveTargetBitrate() {
    if (_broadcastMode == AudioBroadcastMode.djMusicStereo ||
        _voicePreset == VoicePreset.liveSinging) {
      return 128000;
    }
    if (_voicePreset != VoicePreset.radioWarm) {
      return _voicePreset.targetBitrate;
    }
    return _latencyMode.opusMaxBitrate;
  }

  /// Applies a studio vocal preset (`Radio Ấm`, `Podcast Trong`, `Khử ồn Mạnh`, `Hát Live Stereo`)
  /// and seamlessly swaps the live microphone track via `replaceTrack` without dropping peers.
  Future<void> setVoicePreset(VoicePreset preset) async {
    if (_disposed || _voicePreset == preset) return;
    _voicePreset = preset;
    _broadcastMode = preset.isStereoMusic
        ? AudioBroadcastMode.djMusicStereo
        : AudioBroadcastMode.speechMono;
    _micProfiles = preset.buildChain(_latencyMode);
    await _applyPlatformAudioMode(publishing: _micOn);

    if (_micOn) {
      await _swapLiveMicTrackWithCurrentProfiles();
    }

    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      if (peer.audioTransceiver != null) {
        await _preferOpus(peer.audioTransceiver!);
      }
      await _tuneSenderForLatency(peer);
      _scheduleRenegotiation(peer);
    }
  }

  /// Seamlessly switches between Speech Mono and DJ Music Stereo (`128 kbps Stereo + RED/FEC`)
  /// using `RTCRtpSender.replaceTrack` without dropping active listeners.
  Future<void> setBroadcastMode(AudioBroadcastMode mode) async {
    if (_disposed || _broadcastMode == mode) return;
    _broadcastMode = mode;
    _voicePreset = mode == AudioBroadcastMode.djMusicStereo
        ? VoicePreset.liveSinging
        : VoicePreset.radioWarm;
    _micProfiles = mode == AudioBroadcastMode.djMusicStereo
        ? MicProfile.djMusicStereoChain()
        : MicProfile.constraintChain(_latencyMode);
    await _applyPlatformAudioMode(publishing: _micOn);

    if (_micOn) {
      await _swapLiveMicTrackWithCurrentProfiles();
    }

    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      if (peer.audioTransceiver != null) {
        await _preferOpus(peer.audioTransceiver!);
      }
      await _tuneSenderForLatency(peer);
      _scheduleRenegotiation(peer);
    }
  }

  Future<void> _swapLiveMicTrackWithCurrentProfiles() async {
    try {
      MediaStream? fresh;
      for (final profile in _micProfiles) {
        try {
          fresh = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
            'audio': <String, dynamic>{
              'echoCancellation': profile.echoCancellation,
              'noiseSuppression': profile.noiseSuppression,
              'autoGainControl': profile.autoGainControl,
              'channelCount': profile.channelCount,
              'sampleRate': profile.sampleRate,
              ...profile.extra,
            },
            'video': false,
          });
          break;
        } catch (_) {}
      }
      if (fresh != null && fresh.getAudioTracks().isNotEmpty) {
        if (_disposed || _disposing || !_micOn) {
          for (final t in fresh.getTracks()) {
            unawaited(t.stop());
          }
          unawaited(fresh.dispose());
          return;
        }
        final oldStream = _localStream;
        _localStream = fresh;
        final newTrack = fresh.getAudioTracks().first;
        newTrack.onEnded = () {
          if (_disposed || !_micOn || !identical(_localStream, fresh)) return;
          _log('swapped mic track ended unexpectedly — recovering mic seamlessly');
          unawaited(_recoverInterruptedMic());
        };
        if (_pushToTalkEnabled) {
          newTrack.enabled = _pushToTalkPressed;
        }
        for (final peer in _peers.values.toList()) {
          if (peer.closed) continue;
          await _syncLocalTrackOnPeer(peer);
        }
        for (final t in oldStream?.getTracks() ?? const <MediaStreamTrack>[]) {
          unawaited(t.stop());
        }
        if (oldStream != null) unawaited(oldStream.dispose());
      }
    } catch (e) {
      _log('live mic track swap fallback: $e');
    }
  }

  /// Re-applies OS audio routing after the user picks a wired/Bluetooth headset
  /// and seamlessly rebinds the live capture track if currently publishing.
  Future<void> refreshAudioInput() async {
    if (_disposed || _disposing) return;
    await _applyPlatformAudioMode(publishing: _micOn);
    if (_micOn) {
      await _swapLiveMicTrackWithCurrentProfiles();
    }
  }

  /// Estimated one-way playout delay in ms, from WebRTC stats.
  ///
  /// Computed as `jitterBufferDelay / jitterBufferEmittedCount` on the inbound
  /// audio stream (the time a packet waits in the buffer before being played).
  /// Returns `null` when the platform does not report those counters — a made-up
  /// number would be worse than no number, because the UI would then be lying to
  /// the user about the thing they complained about.
  double? get latencyEstimateMs => _latencyEstimateMs;
  double? _latencyEstimateMs;

  /// Applies a new latency mode at runtime, without tearing the mesh down.
  ///
  /// What can change live:
  ///  * the jitter-buffer target (takes effect on the next stats-driven
  ///    adjustment / the caller's own policy),
  ///  * the Opus fmtp profile for the NEXT renegotiation,
  ///  * sender RTP parameters (bitrate cap + priority) immediately.
  ///
  /// What cannot: the packetisation already agreed in the current SDP. That is
  /// why this schedules a renegotiation instead of pretending a `ptime` change
  /// applies retroactively.
  Future<void> applyLatencyMode(LatencyMode mode) async {
    if (_disposed) return;
    if (_latencyMode == mode) return;
    _latencyMode = mode;
    _governor.setMode(mode);
    _jitterTargetMs = _governor.targetMs;
    _micProfiles = MicProfile.constraintChain(mode);
    _log('latency mode → $mode (jitter=$_jitterTargetMs, ptime=${mode.opusPtimeMs}ms)');
    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      await _tuneSenderForLatency(peer);
      _scheduleRenegotiation(peer);
    }
  }

  /// Legacy hook kept for callers that only know about a jitter target.
  ///
  /// The value is recorded for diagnostics only: the target actually written into
  /// the SDP is owned by [JitterGovernor], because a fixed number cannot be right
  /// for both a clean Wi-Fi path and a congested mobile one.
  void updateJitterTarget(int ms) {
    _jitterTargetMs = ms.clamp(0, 2000);
  }

  /// The jitter target the governor would ask for right now (ms).
  int get adaptiveJitterTargetMs => _governor.targetMs;

  /// True when the last network sample looked congested.
  bool get networkStressed => _governor.stressed;

  // ------------------------------------------------------------------ connect
  /// Joins the mesh for [roomId]. [publisherIds] is the set of users whose audio
  /// this client must receive (DJ + seated guests, excluding self).
  ///
  /// The microphone is *not* opened here on purpose: the controller asks for
  /// permission first and then calls [startMic].
  Future<void> connect({
    required String roomId,
    required String selfUserId,
    required List<String> publisherIds,
    bool isSelfSpeaker = false,
    bool preferInitiator = false,
  }) async {
    if (_disposed) return;
    _roomId = roomId;
    _selfUserId = selfUserId;
    _selfIsSpeaker = isSelfSpeaker;
    _preferInitiator = preferInitiator;
    _setState(AudioEngineState.connecting);
    unawaited(_applyPlatformAudioMode(publishing: _micOn));

    _log('connect room=$roomId self=$selfUserId speaker=$isSelfSpeaker publishers=$publisherIds');
    // Tell the mesh we are present. The server answers/updates `rtc:peers`.
    _emit('rtc:announce', <String, dynamic>{'roomId': roomId, 'micOn': _micOn});

    await _updatePublishers(publisherIds);
    _startStatsLoop();
    _recomputeState();

    // Initial “live edge” fallback: if any peer is still not connected after
    // 2.6 s (e.g., we joined as polite side and remote peer hasn't offered yet),
    // initiate a glare-safe Perfect Negotiation offer.
    _fallbackOfferTimer?.cancel();
    _fallbackOfferTimer = Timer(const Duration(milliseconds: 2600), () {
      if (_disposed || _peers.isEmpty) return;
      for (final peer in _peers.values.toList()) {
        if (peer.closed || peer.isConnected) continue;
        unawaited(_negotiatePeer(peer));
      }
    });
  }

  /// Replaces the set of peers we should be connected to (seat changes, DJ
  /// changes). Membership from `rtc:peers` remains authoritative; this lets the
  /// controller act before that event arrives.
  Future<void> setPublishers(List<String> publisherIds) async {
    if (_disposed) return;
    await _updatePublishers(publisherIds);
  }

  Future<void> _updatePublishers(List<String> publisherIds, {bool authoritative = false}) async {
    if (_disposed || _roomId == null) return;
    final ids = <String>{
      for (final id in publisherIds)
        if (id.isNotEmpty && id != _selfUserId) id,
    };
    if (authoritative) {
      _serverPeers
        ..clear()
        ..addAll(ids);
    } else {
      _publishers
        ..clear()
        ..addAll(ids);
    }
    final wanted = _wantedPeerIds();
    _log('mesh wanted=$wanted selfSpeaker=$_selfIsSpeaker hints=$_publishers speakers=$_speakerPeers server=$_serverPeers existing=${_peers.keys.toList()}');

    // Close peers that are no longer needed (left seat / left room / listener pruned),
    // while preserving active inbound ghost-listener peers when we are speaking.
    for (final id in _peers.keys.toList()) {
      final peer = _peers[id];
      final terminal = peer == null ||
          peer.closed ||
          peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateClosed;
      if (PerfectNegotiationLogic.shouldPrunePeer(
        inWanted: wanted.contains(id),
        isInboundListener: peer?.isInboundListener ?? false,
        selfIsSpeaker: _selfIsSpeaker || _micOn,
        isTerminalFailure: terminal,
      )) {
        await _closePeer(id, notify: false, sendBye: false);
      }
    }

    final epoch = _epoch;
    final existingBefore = _peers.keys.toSet();
    for (final id in wanted) {
      final peer = await _ensurePeer(id);
      if (peer == null || epoch != _epoch) continue;
      if (peer.initialOfferer && !existingBefore.contains(id)) {
        unawaited(_negotiatePeer(peer));
      }
    }
    if (wanted.isEmpty && _state != AudioEngineState.reconnecting) {
      _setState(AudioEngineState.live);
    }
    _recomputeState();
  }

  Future<_Peer?> _ensurePeer(String userId) async {
    final existing = _peers[userId];
    if (existing != null && !existing.closed) return existing;
    if (_disposed) return null;
    final self = _selfUserId ?? '';
    final initialOfferer = _preferInitiator ||
        PerfectNegotiationLogic.isInitialOfferer(
          selfUserId: self,
          peerUserId: userId,
        );
    final polite = PerfectNegotiationLogic.isPolite(
      selfUserId: self,
      peerUserId: userId,
    );

    RTCPeerConnection pc;
    try {
      pc = await createPeerConnection(
        _rtcConfiguration(),
        <String, dynamic>{
          'mandatory': <String, dynamic>{
            'OfferToReceiveAudio': true,
            'OfferToReceiveVideo': false,
          },
          'optional': <dynamic>[],
        },
      );
    } catch (e) {
      debugPrint('LiveAudioEngine: createPeerConnection($userId) failed: $e');
      _setState(AudioEngineState.failed);
      return null;
    }

    _log('ensurePeer $userId self=$_selfUserId initialOfferer=$initialOfferer polite=$polite micOn=$_micOn');
    final peer = _Peer(
      userId: userId,
      pc: pc,
      initialOfferer: initialOfferer,
      polite: polite,
    );
    _peers[userId] = peer;
    _wirePeer(peer);

    // Only the initial offerer proactively adds the single persistent audio
    // transceiver (`mid: 0`) before the first offer; the answerer adopts it on
    // `setRemoteDescription` (unless the answerer itself initiates an offer first).
    if (initialOfferer) {
      await _ensureAudioTransceiver(peer, allowCreate: true);
      await _syncLocalTrackOnPeer(peer);
    }
    return peer;
  }

  /// Finds the single persistent audio transceiver on [peer], preferring an
  /// SDP-associated (`mid.isNotEmpty`) transceiver and stopping any orphaned
  /// unassociated transceivers left behind after a polite glare rollback.
  Future<RTCRtpTransceiver?> _ensureAudioTransceiver(
    _Peer peer, {
    required bool allowCreate,
  }) async {
    if (peer.closed) return null;

    try {
      final list = await peer.pc.getTransceivers();
      final activeAudio = <RTCRtpTransceiver>[];
      for (final tr in list) {
        if (tr.stoped) continue;
        final kind = tr.receiver.track?.kind ?? tr.sender.track?.kind;
        if (kind == 'audio' || kind == null) {
          activeAudio.add(tr);
        }
      }

      if (activeAudio.isNotEmpty) {
        // Prefer the SDP-associated transceiver (`mid` assigned by offer/answer).
        final associated = activeAudio.where((t) => t.mid.isNotEmpty).toList();
        final canonical = associated.isNotEmpty ? associated.first : activeAudio.first;
        // Stop any orphaned unassociated transceivers left behind by a rolled-back
        // initial glare offer so we strictly preserve 1 audio m-line (`mid: 0`).
        if (associated.isNotEmpty && activeAudio.length > 1) {
          for (final extra in activeAudio) {
            if (identical(extra, canonical)) continue;
            if (extra.mid.isEmpty) {
              try {
                await extra.sender.replaceTrack(null);
                await extra.stop();
              } catch (_) {}
            }
          }
        }
        peer.audioTransceiver = canonical;
        peer.senders
          ..clear()
          ..add(canonical.sender);
        await _preferOpus(canonical);
        return canonical;
      }
    } catch (_) {
      // Fall through to cached or addTransceiver when allowed.
    }

    final cached = peer.audioTransceiver;
    if (cached != null && !cached.stoped) return cached;

    if (!allowCreate) return null;

    try {
      final localTrack = (_micOn && _localStream != null && _localStream!.getAudioTracks().isNotEmpty)
          ? _localStream!.getAudioTracks().first
          : null;
      final desiredDir = (_micOn || _selfIsSpeaker)
          ? TransceiverDirection.SendRecv
          : TransceiverDirection.RecvOnly;
      final tr = localTrack != null
          ? await peer.pc.addTransceiver(
              track: localTrack,
              init: RTCRtpTransceiverInit(
                direction: TransceiverDirection.SendRecv,
                streams: _localStream != null ? <MediaStream>[_localStream!] : null,
              ),
            )
          : await peer.pc.addTransceiver(
              kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
              init: RTCRtpTransceiverInit(direction: desiredDir),
            );
      peer.audioTransceiver = tr;
      peer.senders
        ..clear()
        ..add(tr.sender);
      await _preferOpus(tr);
      return tr;
    } catch (e) {
      debugPrint('LiveAudioEngine: addTransceiver(${peer.userId}) failed: $e');
      return null;
    }
  }

  /// Reuses the single persistent audio transceiver (`replaceTrack` + `setDirection`)
  /// so muting, unmuting, seat promotion, and preset switching NEVER create orphaned m-lines.
  Future<bool> _syncLocalTrackOnPeer(_Peer peer, {bool createIfMissing = false}) async {
    if (peer.closed) return false;
    final tr = await _ensureAudioTransceiver(peer, allowCreate: createIfMissing);
    if (tr == null) return false;

    final stream = _localStream;
    final track = (_micOn && stream != null && stream.getAudioTracks().isNotEmpty)
        ? stream.getAudioTracks().first
        : null;
    final desiredDir = (_micOn && track != null)
        ? TransceiverDirection.SendRecv
        : TransceiverDirection.RecvOnly;

    var directionChanged = false;
    try {
      final currentTrack = tr.sender.track;
      if (currentTrack?.id != track?.id) {
        await tr.sender.replaceTrack(track);
        if (track != null && stream != null) {
          try {
            await tr.sender.setStreams(<MediaStream>[stream]);
          } catch (_) {
            // Optional on some older flutter_webrtc platforms.
          }
        }
      }
      final prevDir = await tr.getDirection();
      if (prevDir != desiredDir) {
        await tr.setDirection(desiredDir);
        directionChanged = true;
      }
      final currentDir = await tr.getCurrentDirection();
      if (desiredDir == TransceiverDirection.SendRecv &&
          currentDir != TransceiverDirection.SendRecv) {
        directionChanged = true;
      }
      peer.senders
        ..clear()
        ..add(tr.sender);
      if (track != null) {
        await _tuneSenderForLatency(peer);
      }
    } catch (e) {
      _log('syncLocalTrackOnPeer(${peer.userId}) error: $e');
      directionChanged = true;
    }
    return directionChanged;
  }

  Map<String, dynamic> _rtcConfiguration() => <String, dynamic>{
        'iceServers': _iceServers,
        'sdpSemantics': 'unified-plan',
        // One transport for one audio track: fewer hops, lower latency.
        'bundlePolicy': 'max-bundle',
        'rtcpMuxPolicy': 'require',
        'iceCandidatePoolSize': 4,
        'iceTransportPolicy': 'all',
      };

  // ------------------------------------------------------------------ signaling
  void _emit(String event, Map<String, dynamic> payload) {
    if (_disposed) return;
    _socket.emit(event, payload);
  }

  void _wirePeer(_Peer peer) {
    final pc = peer.pc;

    pc.onIceCandidate = (candidate) {
      final sdp = candidate.candidate;
      if (sdp == null || sdp.isEmpty) return;
      _emit('rtc:ice', <String, dynamic>{
        'roomId': _roomId,
        'toUserId': peer.userId,
        'candidate': <String, dynamic>{
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      });
    };

    pc.onTrack = (RTCTrackEvent event) {
      final track = event.track;
      if (track.kind != null && track.kind != 'audio') return;
      final stream = event.streams.isNotEmpty ? event.streams.first : null;
      unawaited(_attachRemoteTrack(peer, track, stream));
    };

    pc.onAddStream = (stream) {
      final tracks = stream.getAudioTracks();
      if (tracks.isNotEmpty) {
        unawaited(_attachRemoteTrack(peer, tracks.first, stream));
      } else {
        unawaited(_attachRemoteStream(peer, stream));
      }
    };

    pc.onConnectionState = (state) {
      peer.connectionState = state;
      _onPeerConnectionState(peer, state);
    };

    pc.onIceConnectionState = (state) {
      peer.iceConnectionState = state;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        if (peer.connectionState == null ||
            peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateNew ||
            peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnecting) {
          peer.connectionState = RTCPeerConnectionState.RTCPeerConnectionStateConnected;
        }
        peer.iceRestartAttempts = 0;
        _repairTimers.remove(peer.userId)?.cancel();
        _recomputeState();
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
          state == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        // Disconnected is usually a transient 4G/Wi-Fi blip: give the transport
        // 3 s to recover on its own before restarting ICE. Failed is final.
        _log('ICE ${state.name} ${peer.userId} signaling=${peer.pc.signalingState}');
        _schedulePeerRepair(
          peer,
          delay: state == RTCIceConnectionState.RTCIceConnectionStateFailed
              ? const Duration(milliseconds: 300)
              : const Duration(seconds: 3),
        );
      }
    };

    // Intentionally do NOT fire uncontrolled offers from `onRenegotiationNeeded`:
    // we drive W3C Perfect Negotiation explicitly from `_scheduleRenegotiation`
    // after `replaceTrack`/`setDirection`, preventing double-offer bursts.
    pc.onRenegotiationNeeded = () {};
  }

  /// Schedules a glare-safe W3C Perfect Negotiation offer on [peer].
  ///
  /// Both polite and impolite peers may initiate renegotiation immediately when
  /// their microphone state or audio preset changes; simultaneous glare is
  /// resolved deterministically by `peer.polite` rollback without mutating roles.
  void _scheduleRenegotiation(_Peer peer, {bool iceRestart = false}) {
    if (_disposed || peer.closed) return;
    peer.needsNegotiation = true;
    peer.renegotiateTimer?.cancel();
    peer.renegotiateTimer = Timer(const Duration(milliseconds: 30), () {
      peer.renegotiateTimer = null;
      if (_disposed || peer.closed || !peer.needsNegotiation) return;
      unawaited(_negotiatePeer(peer, iceRestart: iceRestart));
    });
  }

  /// True when the peer connection is in the `stable` signaling state.
  bool _isStable(RTCPeerConnection pc) {
    final state = pc.signalingState;
    return state == null || state == RTCSignalingState.RTCSignalingStateStable;
  }

  Future<void> _negotiatePeer(_Peer peer, {bool iceRestart = false}) {
    return peer.enqueue(() async {
      if (_disposed || peer.closed) return;
      if (!_isStable(peer.pc) || peer.isSettingRemoteAnswerPending) {
        peer.needsNegotiation = true;
        _log('offer deferred ${peer.userId} signaling=${peer.pc.signalingState}');
        return;
      }

      peer.makingOffer = true;
      _log('offer start ${peer.userId} micOn=$_micOn iceRestart=$iceRestart');
      try {
        await _syncLocalTrackOnPeer(peer, createIfMissing: true);
        final offer = await peer.pc.createOffer(
          <String, dynamic>{
            'mandatory': <String, dynamic>{
              'OfferToReceiveAudio': true,
              'OfferToReceiveVideo': false,
            },
            'optional': <dynamic>[],
            if (iceRestart) 'iceRestart': true,
          },
        );
        final tuned = RTCSessionDescription(_tuneSdp(offer.sdp), offer.type);
        await peer.pc.setLocalDescription(tuned);
        peer.needsNegotiation = false;
        peer.renegotiateTimer?.cancel();
        _emit('rtc:offer', <String, dynamic>{
          'roomId': _roomId,
          'toUserId': peer.userId,
          'sdp': tuned.toMap(),
        });
        _log('offer sent ${peer.userId} sdpLen=${tuned.sdp?.length}');
      } catch (e) {
        _log('offer FAILED ${peer.userId}: $e');
        debugPrint('LiveAudioEngine: offer to ${peer.userId} failed: $e');
      } finally {
        peer.makingOffer = false;
      }
    });
  }

  Future<void> _onOffer(String fromUserId, dynamic payload) async {
    final wasWanted = _wantedPeerIds().contains(fromUserId);
    final peer = await _ensurePeer(fromUserId);
    if (peer == null || peer.closed) return;
    if ((_selfIsSpeaker || _micOn) && !wasWanted) {
      peer.isInboundListener = true;
    }
    final description = _descriptionFrom(payload, 'offer');
    if (description == null) return;

    await peer.enqueue(() async {
      if (_disposed || peer.closed) return;
      final stable = _isStable(peer.pc);
      final offerCollision =
          peer.makingOffer || !stable || peer.isSettingRemoteAnswerPending;
      peer.ignoreOffer = PerfectNegotiationLogic.shouldIgnoreIncomingOffer(
        polite: peer.polite,
        makingOffer: peer.makingOffer,
        signalingStable: stable,
        settingRemoteAnswerPending: peer.isSettingRemoteAnswerPending,
      );
      if (peer.ignoreOffer) {
        _log('glare IMPOLITE ignoring offer from $fromUserId');
        return;
      }

      if (offerCollision) {
        _log('glare POLITE rolling back local offer for $fromUserId');
        var rolledBack = false;
        try {
          await peer.pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
          rolledBack = true;
        } catch (_) {
          rolledBack = false;
        }
        if (!rolledBack) {
          await _rebuildPeer(fromUserId);
          final rebuilt = _peers[fromUserId];
          if (rebuilt == null || rebuilt.closed) return;
          await _applyRemoteOfferLocked(rebuilt, description);
          return;
        }
      }

      await _applyRemoteOfferLocked(peer, description);
    });
  }

  Future<void> _applyRemoteOfferLocked(_Peer peer, RTCSessionDescription description) async {
    try {
      await peer.pc.setRemoteDescription(description);
      peer.hasRemoteDescription = true;
      await _flushPendingIce(peer);

      // Adopt the remote-created transceiver and attach our live mic (if any)
      // on the SAME `mid: 0` transceiver before creating the answer.
      await _syncLocalTrackOnPeer(peer, createIfMissing: false);

      final remoteWantsStereo = (description.sdp ?? '').contains('stereo=1') ||
          (description.sdp ?? '').contains('sprop-stereo=1');
      final answer = await peer.pc.createAnswer();
      final tuned = RTCSessionDescription(
        _tuneSdp(answer.sdp, preserveRemoteStereo: remoteWantsStereo),
        answer.type,
      );
      await peer.pc.setLocalDescription(tuned);
      peer.renegotiateTimer?.cancel();
      _emit('rtc:answer', <String, dynamic>{
        'roomId': _roomId,
        'toUserId': peer.userId,
        'sdp': tuned.toMap(),
      });
      _recomputeState();

      // CRITICAL: If our local mic is ON, verify whether the answer was able to
      // send audio (`SendRecv`). When a remote peer offered `RecvOnly`, RFC 3264
      // forces our answer to `Inactive` — we MUST follow up with our own
      // `SendRecv` offer immediately so the remote peer receives our voice!
      final tr = peer.audioTransceiver;
      if (_micOn && tr != null) {
        final currentDir = await tr.getCurrentDirection();
        if (currentDir != TransceiverDirection.SendRecv &&
            currentDir != TransceiverDirection.SendOnly) {
          _log('answer constrained to $currentDir while micOn=true -> triggering follow-up SendRecv offer to ${peer.userId}');
          _scheduleRenegotiation(peer);
        } else {
          peer.needsNegotiation = false;
        }
      } else {
        peer.needsNegotiation = false;
      }
    } catch (e) {
      debugPrint('LiveAudioEngine: answer to ${peer.userId} failed: $e');
      unawaited(_rebuildPeer(peer.userId, offerIfNeeded: true));
    }
  }

  Future<void> _onAnswer(String fromUserId, dynamic payload) async {
    final peer = _peers[fromUserId];
    if (peer == null || peer.closed) return;
    final description = _descriptionFrom(payload, 'answer');
    if (description == null) return;

    await peer.enqueue(() async {
      if (_disposed || peer.closed) return;
      try {
        final state = peer.pc.signalingState;
        if (state == null || state == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          peer.isSettingRemoteAnswerPending = true;
          try {
            await peer.pc.setRemoteDescription(description);
            peer.hasRemoteDescription = true;
            peer.ignoreOffer = false;
          } finally {
            peer.isSettingRemoteAnswerPending = false;
          }
          await _flushPendingIce(peer);
          _recomputeState();

          // If a local mic change arrived while we were waiting for this answer,
          // kick off the deferred renegotiation immediately.
          if (peer.needsNegotiation) {
            _scheduleRenegotiation(peer);
          }
        }
      } catch (e) {
        debugPrint('LiveAudioEngine: applying answer from $fromUserId failed: $e');
      }
    });
  }

  Future<void> _onIce(String fromUserId, dynamic payload) async {
    final peer = _peers[fromUserId];
    if (peer == null || peer.closed) return;
    if (peer.ignoreOffer) return;
    final candidate = _candidateFrom(payload);
    if (candidate == null) return;
    if (!peer.hasRemoteDescription) {
      if (peer.pendingIce.length < 128) peer.pendingIce.add(candidate);
      return;
    }
    try {
      await peer.pc.addCandidate(candidate);
    } catch (e) {
      if (!peer.ignoreOffer) {
        debugPrint('LiveAudioEngine: addCandidate failed: $e');
      }
    }
  }

  Future<void> _flushPendingIce(_Peer peer) async {
    if (peer.pendingIce.isEmpty) return;
    final queued = List<RTCIceCandidate>.from(peer.pendingIce);
    peer.pendingIce.clear();
    for (final candidate in queued) {
      try {
        await peer.pc.addCandidate(candidate);
      } catch (_) {
        // ignore — ICE will re-gather if needed
      }
    }
  }

  Future<void> _onSignal(Map<String, dynamic> data) async {
    if (_disposed || _roomId == null) return;
    final signalRoomId = data['roomId'];
    if (signalRoomId is String && signalRoomId.isNotEmpty && signalRoomId != _roomId) {
      return;
    }
    final fromUserId = '${data['fromUserId'] ?? ''}';
    final kind = '${data['kind'] ?? ''}';
    if (fromUserId.isEmpty || fromUserId == _selfUserId) return;
    final payload = data['payload'];
    _log('signal IN from=$fromUserId kind=$kind');
    switch (kind) {
      case 'offer':
        await _onOffer(fromUserId, payload);
        break;
      case 'answer':
        await _onAnswer(fromUserId, payload);
        break;
      case 'ice':
        await _onIce(fromUserId, payload);
        break;
      case 'bye':
        await _closePeer(fromUserId, notify: false, sendBye: false);
        break;
      case 'announce':
        final peers = payload is Map ? payload['peers'] : null;
        if (peers is List) unawaited(_updatePublishers(peers.map((e) => '$e').toList()));
        break;
    }
  }

  Future<void> _onPeers(Map<String, dynamic> data) async {
    if (_disposed || _roomId == null) return;
    final eventRoomId = data['roomId'];
    if (eventRoomId is String && eventRoomId.isNotEmpty && eventRoomId != _roomId) {
      return;
    }
    final raw = data['peers'];
    if (raw is! List) return;

    final ids = <String>[];
    final micStates = <String, bool>{};
    final micSeqs = <String, int>{};
    final speakers = <String>{};
    var sawRoleMetadata = false;

    for (final item in raw) {
      if (item is Map) {
        final userId = '${item['userId'] ?? item['id'] ?? ''}';
        if (userId.isEmpty) continue;
        final isMic = item['micOn'] == true;
        final hasRole = item.containsKey('isSpeaker') || item.containsKey('role');
        if (hasRole) sawRoleMetadata = true;
        final isSpeaker = item['isSpeaker'] == true ||
            item['role'] == 'dj' ||
            item['role'] == 'speaker' ||
            isMic;
        final seqRaw = item['micSeq'];
        final seq = seqRaw is num ? seqRaw.toInt() : 0;

        if (userId == _selfUserId) {
          if (hasRole) _selfIsSpeaker = isSpeaker;
          continue;
        }
        ids.add(userId);
        micStates[userId] = isMic;
        micSeqs[userId] = seq;
        if (isSpeaker) speakers.add(userId);
      }
    }
    _log('rtc:peers ids=$ids speakers=$speakers mic=$micStates seq=$micSeqs');
    final previousMic = Map<String, bool>.from(_peerMic);
    final previousSeq = Map<String, int>.from(_peerMicSeq);
    _peerMic
      ..clear()
      ..addAll(micStates);
    _peerMicSeq
      ..clear()
      ..addAll(micSeqs);
    _hasServerRoleMetadata = sawRoleMetadata;
    _speakerPeers
      ..clear()
      ..addAll(speakers);

    await _updatePublishers(ids, authoritative: true);

    // If a peer's mic just came live OR their `micSeq` bumped (meaning they
    // actually finished `getUserMedia()` after taking a seat), ensure the link
    // is actively negotiated if we are the initial offerer and not yet connected.
    for (final id in ids) {
      final wasOn = previousMic[id] ?? false;
      final nowOn = micStates[id] ?? false;
      final prevSeq = previousSeq[id] ?? 0;
      final nextSeq = micSeqs[id] ?? 0;
      if ((nowOn && !wasOn) || (nowOn && nextSeq > prevSeq)) {
        final peer = _peers[id];
        if (peer != null && !peer.closed && peer.initialOfferer) {
          _scheduleRenegotiation(peer);
        }
      }
    }
  }

  // ------------------------------------------------------------------ peers
  void _onPeerConnectionState(_Peer peer, RTCPeerConnectionState state) {
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        peer.iceRestartAttempts = 0;
        _recomputeState();
        break;
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        _schedulePeerRepair(peer);
        break;
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        _schedulePeerRepair(peer, delay: const Duration(seconds: 4));
        break;
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        _recomputeState();
        break;
      case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
      case RTCPeerConnectionState.RTCPeerConnectionStateNew:
        break;
    }
  }

  final Map<String, Timer> _repairTimers = <String, Timer>{};

  void _schedulePeerRepair(_Peer peer, {Duration delay = const Duration(milliseconds: 1200)}) {
    if (_disposed || peer.closed) return;
    final existing = _repairTimers.remove(peer.userId);
    existing?.cancel();
    final epoch = _epoch;
    _repairTimers[peer.userId] = Timer(delay, () {
      _repairTimers.remove(peer.userId);
      if (_disposed || epoch != _epoch) return;
      final current = _peers[peer.userId];
      if (current == null || current.closed) return;
      if (current.isConnected) return;
      // Repair ladder: (1) ICE restart twice - keeps the call alive across a
      // network change without tearing the peer down; (2) only then rebuild.
      if (current.iceRestartAttempts < 2) {
        current.iceRestartAttempts += 1;
        _log('ICE restart #${current.iceRestartAttempts} for ${peer.userId}');
        _scheduleRenegotiation(current, iceRestart: true);
        _schedulePeerRepair(current, delay: const Duration(seconds: 6));
        return;
      }
      current.iceRestartAttempts = 0;
      unawaited(_rebuildPeer(peer.userId, offerIfNeeded: true));
    });
  }

  Future<void> _rebuildPeer(String userId, {bool offerIfNeeded = false}) async {
    if (_disposed) return;
    await _closePeer(userId, notify: false, sendBye: false);
    final peer = await _ensurePeer(userId);
    if (peer == null) return;
    if (offerIfNeeded && peer.initialOfferer) {
      unawaited(_negotiatePeer(peer));
    } else if (offerIfNeeded) {
      // Polite side asks the mesh to renegotiate, and also schedules a short
      // Perfect Negotiation offer in case the impolite side is idle.
      _emit('rtc:announce', <String, dynamic>{
        'roomId': _roomId,
        'micOn': _micOn,
        'renegotiate': true,
      });
      _scheduleRenegotiation(peer);
    }
  }

  Future<void> _closePeer(String userId, {required bool notify, required bool sendBye}) async {
    final peer = _peers.remove(userId);
    if (peer == null || peer.closed) return;
    peer.closed = true;
    peer.renegotiateTimer?.cancel();
    peer.renegotiateTimer = null;
    peer.needsNegotiation = false;
    peer.audioTransceiver = null;
    final remoteTrack = peer.remoteTrack;
    final remoteStream = peer.remoteStream;
    peer.remoteTrack = null;
    peer.remoteTrackId = null;
    peer.remoteStream = null;
    if (sendBye) {
      _emit('rtc:bye', <String, dynamic>{'roomId': _roomId, 'toUserId': userId});
    }
    _repairTimers.remove(userId)?.cancel();
    try {
      peer.renderer?.srcObject = null;
      await peer.renderer?.dispose();
    } catch (_) {
      // ignore
    }
    peer.renderer = null;
    try {
      if (remoteTrack != null) {
        remoteTrack.enabled = false;
        await remoteTrack.stop();
      }
      for (final track in remoteStream?.getTracks() ?? const <MediaStreamTrack>[]) {
        track.enabled = false;
        await track.stop();
      }
      await remoteStream?.dispose();
    } catch (_) {
      // ignore
    }
    peer.pendingIce.clear();
    peer.senders.clear();
    try {
      await peer.pc.close();
    } catch (_) {
      // ignore
    }
    try {
      await peer.pc.dispose();
    } catch (_) {
      // ignore
    }
    if (notify) _recomputeState();
  }

  // ------------------------------------------------------------------ mic preview (MicTestSheet)
  /// Opens the microphone into a local-only in-process loopback PeerConnection
  /// so `MicTestSheet` measures real hardware microphone RMS BEFORE the listener
  /// sits on a seat — zero audio packets are sent to the room.
  Future<bool> startMicPreview() async {
    if (_disposed) return false;
    if (_micOn && _localStream != null) {
      // Already publishing live mic; `_pollLevel()` is already feeding `_levelSink`.
      return true;
    }
    if (_previewActive) return true;

    MediaStream? stream;
    for (final profile in _micProfiles) {
      try {
        stream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
          'audio': <String, dynamic>{
            'echoCancellation': profile.echoCancellation,
            'noiseSuppression': profile.noiseSuppression,
            'autoGainControl': profile.autoGainControl,
            'channelCount': profile.channelCount,
            'sampleRate': profile.sampleRate,
            ...profile.extra,
          },
          'video': false,
        });
        break;
      } catch (e) {
        final msg = '$e'.toLowerCase();
        if (msg.contains('permission') ||
            msg.contains('denied') ||
            msg.contains('notallowed') ||
            msg.contains('not allowed')) {
          return false;
        }
      }
    }
    if (stream == null || stream.getAudioTracks().isEmpty) return false;
    if (_disposed || _disposing || _micOn) {
      for (final t in stream.getTracks()) {
        unawaited(t.stop());
      }
      unawaited(stream.dispose());
      return false;
    }
    _previewStream = stream;
    _previewActive = true;

    try {
      final pcA = await createPeerConnection(<String, dynamic>{
        'iceServers': const <Map<String, dynamic>>[],
        'sdpSemantics': 'unified-plan',
      });
      final pcB = await createPeerConnection(<String, dynamic>{
        'iceServers': const <Map<String, dynamic>>[],
        'sdpSemantics': 'unified-plan',
      });
      if (_disposed || _disposing || !_previewActive) {
        unawaited(pcA.close().then((_) => pcA.dispose()).catchError((Object _) {}));
        unawaited(pcB.close().then((_) => pcB.dispose()).catchError((Object _) {}));
        return false;
      }
      _previewPcA = pcA;
      _previewPcB = pcB;

      pcA.onIceCandidate = (c) {
        if (c.candidate != null && c.candidate!.isNotEmpty) {
          unawaited(pcB.addCandidate(c).catchError((Object _) {}));
        }
      };
      pcB.onIceCandidate = (c) {
        if (c.candidate != null && c.candidate!.isNotEmpty) {
          unawaited(pcA.addCandidate(c).catchError((Object _) {}));
        }
      };
      // Silence loopback receiver so user doesn't hear annoying feedback echo.
      pcB.onTrack = (event) {
        event.track.enabled = false;
      };

      await pcA.addTransceiver(
        track: stream.getAudioTracks().first,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendOnly,
          streams: <MediaStream>[stream],
        ),
      );
      final offer = await pcA.createOffer();
      await pcA.setLocalDescription(offer);
      await pcB.setRemoteDescription(offer);
      final answer = await pcB.createAnswer();
      await pcB.setLocalDescription(answer);
      await pcA.setRemoteDescription(answer);

      _previewTimer?.cancel();
      _previewTimer = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => unawaited(_pollPreviewLevel()),
      );
    } catch (e) {
      _log('startMicPreview loopback fallback: $e');
    }
    return true;
  }

  Future<void> _pollPreviewLevel() async {
    if (!_previewActive || _disposed) return;
    final pcA = _previewPcA;
    if (pcA == null) return;
    try {
      final reports = await pcA.getStats();
      double? level;
      for (final report in reports) {
        final type = report.type;
        if (type != 'media-source' && type != 'outbound-rtp') continue;
        final kind = report.values['kind'] ?? report.values['mediaType'];
        if (kind != null && kind != 'audio') continue;
        final raw = report.values['audioLevel'];
        if (raw is num) {
          level = raw.toDouble().clamp(0.0, 1.0);
          if (type == 'media-source') break;
        }
      }
      if (level != null) {
        _micLevel = _smoothLevel(_micLevel, level);
        _levelSink?.call(_micLevel);
      }
    } catch (_) {
      // ignore
    }
  }

  Future<void> stopMicPreview() async {
    _previewActive = false;
    _previewTimer?.cancel();
    _previewTimer = null;
    final pcA = _previewPcA;
    final pcB = _previewPcB;
    final stream = _previewStream;
    _previewPcA = null;
    _previewPcB = null;
    _previewStream = null;
    try {
      await pcA?.close();
      await pcA?.dispose();
    } catch (_) {}
    try {
      await pcB?.close();
      await pcB?.dispose();
    } catch (_) {}
    try {
      for (final t in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
        unawaited(t.stop());
      }
      if (stream != null) unawaited(stream.dispose());
    } catch (_) {}
  }

  // ------------------------------------------------------------------ mic
  bool _recoveringMic = false;

  Future<void> _recoverInterruptedMic() async {
    if (_disposed || !_micOn || _recoveringMic) return;
    _recoveringMic = true;
    try {
      const delaysMs = <int>[350, 900];
      for (var attempt = 0; attempt < delaysMs.length; attempt++) {
        await Future<void>.delayed(Duration(milliseconds: delaysMs[attempt]));
        if (_disposed || !_micOn) return;
        final old = _localStream;
        _localStream = null;
        if (old != null) {
          for (final t in old.getTracks()) {
            try {
              await t.stop();
            } catch (_) {}
          }
          try {
            await old.dispose();
          } catch (_) {}
        }
        try {
          await _acquireMic();
          _log('mic auto-recovery succeeded on attempt ${attempt + 1}');
          return;
        } catch (e) {
          _log('mic auto-recovery attempt ${attempt + 1} failed: $e');
        }
      }
      // All recovery attempts exhausted: keep UI & peers honest instead of showing fake Mic ON.
      if (!_disposed && _localStream == null) {
        _micOn = false;
        _emit('rtc:announce', <String, dynamic>{'roomId': _roomId, 'micOn': false});
        if (!_stateCtrl.isClosed) _stateCtrl.add(_state);
      }
    } finally {
      _recoveringMic = false;
    }
  }

  /// Opens the microphone with WebRTC-tuned DSP and attaches it to every peer
  /// on each peer's single persistent audio transceiver (`replaceTrack` + `SendRecv`).
  Future<void> startMic() async {
    if (_disposed) throw AudioEngineException('RTC_FAILED', 'Phòng đã đóng');
    if (_micOn && _localStream != null) return;
    if (_previewActive) {
      await stopMicPreview();
    }
    await _acquireMic();
  }

  Future<void> _acquireMic() async {
    MediaStream? stream;
    Object? lastError;
    var permissionDenied = false;

    for (final profile in _micProfiles) {
      try {
        stream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
          'audio': <String, dynamic>{
            'echoCancellation': profile.echoCancellation,
            'noiseSuppression': profile.noiseSuppression,
            'autoGainControl': profile.autoGainControl,
            'channelCount': profile.channelCount,
            'sampleRate': profile.sampleRate,
            ...profile.extra,
          },
          'video': false,
        });
        _log('mic opened with profile=${profile.name}');
        break;
      } catch (e) {
        lastError = e;
        final message = '$e'.toLowerCase();
        if (message.contains('permission') ||
            message.contains('denied') ||
            message.contains('notallowed') ||
            message.contains('not allowed')) {
          permissionDenied = true;
          break;
        }
        _log('mic profile=${profile.name} rejected: $e');
      }
    }

    if (stream == null) {
      throw AudioEngineException(
        permissionDenied ? 'MIC_PERMISSION_DENIED' : 'MIC_UNAVAILABLE',
        permissionDenied
            ? 'Ứng dụng chưa được cấp quyền micro'
            : 'Không mở được micro: $lastError',
      );
    }
    // Guard against room leave/dispose occurring while `getUserMedia()` was pending
    // so the OS hardware microphone is NEVER leaked open.
    if (_disposed || _disposing) {
      for (final track in stream.getTracks()) {
        unawaited(track.stop());
      }
      unawaited(stream.dispose());
      return;
    }
    _localStream = stream;
    _micOn = true;
    _selfIsSpeaker = true;
    // Automatic seamless mic track recovery when Bluetooth/wired headsets unplug
    // or the mobile OS interrupts the active audio capture session.
    for (final track in stream.getAudioTracks()) {
      track.onEnded = () {
        if (_disposed || !_micOn || !identical(_localStream, stream)) return;
        _log('local mic track ended unexpectedly (headset/OS route change) — recovering mic seamlessly');
        unawaited(_recoverInterruptedMic());
      };
    }
    if (_pushToTalkEnabled) {
      _setLocalTracksEnabled(_pushToTalkPressed);
    }

    // Configure platform audio routing sequentially (zero race conditions!).
    try {
      await _applyPlatformAudioMode(publishing: true);
    } catch (_) {
      // ignore
    }

    // Expand mesh immediately now that we are an active speaker so all listeners
    // and fellow seated speakers connect to us right away.
    await _updatePublishers(_publishers.toList());

    // Attach our live mic track onto every peer's single persistent transceiver.
    // For brand-new peers where we are the POLITE side (`!hasRemoteDescription && !initialOfferer`),
    // wait briefly so the impolite `initialOfferer` sends its canonical `mid: 0` offer cleanly
    // without creating a colliding pre-associated transceiver!
    final peersToNegotiate = <_Peer>[];
    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      if (!peer.hasRemoteDescription && !peer.initialOfferer) {
        peer.needsNegotiation = true;
        peer.renegotiateTimer?.cancel();
        peer.renegotiateTimer = Timer(const Duration(milliseconds: 220), () {
          peer.renegotiateTimer = null;
          if (_disposed || peer.closed) return;
          if (!peer.hasRemoteDescription || peer.needsNegotiation) {
            unawaited(_negotiatePeer(peer));
          }
        });
        continue;
      }
      final needsSdp = await _syncLocalTrackOnPeer(peer, createIfMissing: true);
      if (needsSdp || !peer.isConnected) {
        peersToNegotiate.add(peer);
      }
    }
    _log('mic on tracks=${_localStream?.getAudioTracks().length} peers=${_peers.length} negotiate=${peersToNegotiate.length}');
    _emit('rtc:announce', <String, dynamic>{
      'roomId': _roomId,
      'micOn': true,
      'renegotiate': true,
    });
    for (final peer in peersToNegotiate) {
      _scheduleRenegotiation(peer);
    }
  }

  Future<void> stopMic() async {
    final stream = _localStream;
    _localStream = null;
    final wasOn = _micOn;
    _micOn = false;
    _pushToTalkPressed = false;
    if (stream == null && !wasOn) return;

    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      try {
        final needsSdp = await _syncLocalTrackOnPeer(peer, createIfMissing: false);
        if (needsSdp) {
          _scheduleRenegotiation(peer);
        }
      } catch (e) {
        debugPrint('LiveAudioEngine: mute transceiver sync failed: $e');
      }
    }

    try {
      for (final track in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
        unawaited(track.stop());
      }
    } catch (_) {
      // ignore
    }
    try {
      final s = stream;
      if (s != null) unawaited(s.dispose());
    } catch (_) {
      // ignore
    }
    _emit('rtc:announce', <String, dynamic>{'roomId': _roomId, 'micOn': false});
    unawaited(_applyPlatformAudioMode(publishing: false));
    _recomputeState();
  }

  // ------------------------------------------------------------------ remote audio
  Future<void> _attachRemoteTrack(
    _Peer peer,
    MediaStreamTrack track,
    MediaStream? stream,
  ) async {
    if (_disposed || peer.closed) return;
    track.enabled = true;
    final sameTrack = peer.remoteTrackId == track.id &&
        (stream == null || peer.remoteStream?.id == stream.id);
    if (sameTrack) {
      // Re-apply output gain in case track was re-enabled after remote unmute.
      await _applyOutputVolume();
      return;
    }

    MediaStream? effectiveStream = stream;
    if (effectiveStream == null) {
      try {
        effectiveStream = await createLocalMediaStream('remote_${peer.userId}_${track.id}');
        await effectiveStream.addTrack(track);
      } catch (_) {
        effectiveStream = null;
      }
    }

    peer.remoteTrack = track;
    peer.remoteTrackId = track.id;
    peer.remoteStream = effectiveStream;

    final gain = _effectiveGainForPeer(peer.userId);
    if (kIsWeb && effectiveStream != null) {
      try {
        if (peer.renderer == null) {
          final renderer = RTCVideoRenderer();
          await renderer.initialize();
          peer.renderer = renderer;
        }
        peer.renderer!.srcObject = effectiveStream;
        peer.renderer!.muted = gain < 0.05;
      } catch (e) {
        debugPrint('LiveAudioEngine: web audio attach failed: $e');
      }
    } else if (!kIsWeb) {
      try {
        await Helper.setVolume(gain, track);
      } catch (_) {
        // ignore — output routing is best-effort
      }
    }
    _recomputeState();
  }

  Future<void> _attachRemoteStream(_Peer peer, MediaStream stream) async {
    if (_disposed || peer.closed) return;
    final audioTracks = stream.getAudioTracks();
    if (audioTracks.isNotEmpty) {
      await _attachRemoteTrack(peer, audioTracks.first, stream);
      return;
    }
    if (peer.remoteStream?.id == stream.id) return;
    peer.remoteStream = stream;
    if (kIsWeb) {
      try {
        if (peer.renderer == null) {
          final renderer = RTCVideoRenderer();
          await renderer.initialize();
          peer.renderer = renderer;
        }
        peer.renderer!.srcObject = stream;
        peer.renderer!.muted = _effectiveGainForPeer(peer.userId) < 0.05;
      } catch (e) {
        debugPrint('LiveAudioEngine: web audio attach failed: $e');
      }
    }
    _recomputeState();
  }

  /// Mutes/unmutes everything coming from the room (user “loa” toggle).
  void setOutputMuted(bool muted) {
    _outputMuted = muted;
    unawaited(_applyOutputVolume());
  }

  // ------------------------------------------------------------------ reconnect / live edge
  void _onSocketStatus(SocketStatus status) {
    if (_disposed || _roomId == null) return;
    switch (status) {
      case SocketStatus.disconnected:
      case SocketStatus.reconnecting:
      case SocketStatus.error:
        _flapped = true;
        // Audio is peer-to-peer: a signaling-socket blip must NOT show
        // "reconnecting" while media is still flowing between connected peers.
        if (connectedPeers == 0) _setState(AudioEngineState.reconnecting);
        break;
      case SocketStatus.connecting:
        break;
      case SocketStatus.connected:
        break;
    }
  }

  void _onSocketAuthenticated() {
    if (_disposed || _roomId == null) return;
    _emit('rtc:announce', <String, dynamic>{
      'roomId': _roomId,
      'micOn': _micOn,
      'renegotiate': _micOn,
    });

    if (_flapped || _state == AudioEngineState.reconnecting) {
      _scheduleReconnectWithBackoff();
      return;
    }

    for (final peer in _peers.values.toList()) {
      if (peer.closed || peer.isConnected || !peer.initialOfferer) continue;
      unawaited(_negotiatePeer(peer));
    }
  }

  /// Drops every buffered RTP path and rebuilds the mesh so playback resumes at
  /// the **current live position**, never from a paused/queued buffer.
  Future<void> reconnectToLiveEdge() async {
    if (_disposed || _disposing || _roomId == null) return;
    _flapped = false;
    _setState(AudioEngineState.reconnecting);
    final epoch = ++_epoch;

    for (final id in _peers.keys.toList()) {
      await _closePeer(id, notify: false, sendBye: false);
    }
    if (epoch != _epoch || _disposed) return;

    _emit('rtc:announce', <String, dynamic>{
      'roomId': _roomId,
      'micOn': _micOn,
      'renegotiate': true,
    });
    for (final id in _wantedPeerIds()) {
      final peer = await _ensurePeer(id);
      if (peer == null || epoch != _epoch) continue;
      if (peer.initialOfferer) unawaited(_negotiatePeer(peer));
    }
    _startStatsLoop();
    _recomputeState();

    _fallbackOfferTimer?.cancel();
    _fallbackOfferTimer = Timer(const Duration(milliseconds: 2400), () {
      if (_disposed || _wantedPeerIds().isEmpty) return;
      for (final peer in _peers.values.toList()) {
        if (peer.closed || peer.isConnected) continue;
        unawaited(_negotiatePeer(peer));
      }
    });
  }

  void _recomputeState() {
    if (_disposed) return;
    final anyConnected = _peers.values.any((p) => p.isConnected);
    if (anyConnected) {
      // Recovers out of `reconnecting` / retry schedule the moment a fresh
      // WebRTC peer transport is actually connected (`_trackRetries` resets
      // `_retryCount` and `_retryScheduled` on entering `live`).
      _setState(AudioEngineState.live);
      return;
    }
    // A reconnect schedule in progress outranks the "no peers means we are live"
    // heuristic below. Without this, a lone peer whose transport died would exit
    // the retry schedule on the first attempt before spending its retry budget.
    if (_retryScheduled || _retryCount > 0) return;
    if (_peers.isEmpty) {
      // A DJ alone (or a room with no other publishers) is immediately “live”.
      if (_wantedPeerIds().isEmpty) {
        _setState(AudioEngineState.live);
      } else if (_state != AudioEngineState.reconnecting && _socket.isConnected) {
        _setState(AudioEngineState.connecting);
      }
      return;
    }
    if (_state != AudioEngineState.reconnecting && _state != AudioEngineState.failed) {
      _setState(AudioEngineState.connecting);
    }
  }

  void _setState(AudioEngineState next) {
    if (_state == next) return;
    _state = next;
    _trackRetries(next);
    if (!_stateCtrl.isClosed) _stateCtrl.add(next);
  }

  /// Retry bookkeeping driven by the *existing* state transitions.
  ///
  /// This is the only place that resets [_retryCount]; keeping it beside
  /// `_setState` is what makes "one source of truth" true in practice rather than
  /// by convention.
  void _trackRetries(AudioEngineState next) {
    if (next == AudioEngineState.live) {
      // Recovered: the next flap starts a fresh 1s/2s/4s/8s schedule.
      _retryCount = 0;
      _permanentFailureFired = false;
      _retryScheduled = false;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
  }

  /// Schedules the next reconnect attempt using [reconnectBackoff].
  ///
  /// The delay is carried by the engine's **existing** [_reconnectTimer] — the
  /// same timer that already coalesces socket flaps — so there is one recovery
  /// clock, not two that could race. `_retryScheduled` only records that an
  /// attempt is queued, which is what stops a burst of flap events from
  /// accelerating the schedule.
  ///
  /// Attempts are spaced 1s, 2s, 4s, 8s. When the budget is exhausted the engine
  /// moves to [AudioEngineState.failed] and [onPermanentFailure] fires once.
  void _scheduleReconnectWithBackoff() {
    // `_disposing` too: dispose() runs asynchronously and a retry attempt fired
    // during teardown would otherwise arm a fresh timer that nothing cancels,
    // which the widget test framework reports as a pending timer after dispose.
    if (_disposed || _disposing || _roomId == null) return;
    if (_retryScheduled) return;
    if (_state == AudioEngineState.live) return;

    if (_retryCount >= reconnectPolicy.maxAttempts) {
      _retryCount = reconnectPolicy.maxAttempts;
      final wasFired = _permanentFailureFired;
      _setState(AudioEngineState.failed);
      if (!wasFired) {
        _permanentFailureFired = true;
        try {
          onPermanentFailure?.call();
        } catch (error) {
          _log('onPermanentFailure threw: $error');
        }
      }
      return;
    }

    final delay = reconnectPolicy.delayForAttempt(_retryCount + 1);
    _retryScheduled = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      _retryScheduled = false;
      if (_disposed) return;
      _retryCount += 1;
      // The state stays `reconnecting` across attempts; the counter is what the
      // UI shows as "lần thử 2/4".
      unawaited(_retryAttempt());
    });
  }

  /// One scheduled reconnect attempt.
  ///
  /// A real recovery needs a live socket and peers; when there is neither (unit
  /// tests, or a socket that never comes back) the attempt cannot succeed, so the
  /// schedule advances — which is exactly the behaviour that must end in `failed`
  /// rather than spinning forever.
  ///
  /// Success is detected by reading the engine's own state afterwards
  /// ([AudioEngineState.live]), *not* by a second return-value contract: that keeps
  /// `reconnectToLiveEdge()`'s existing signature untouched, as required.
  Future<void> _retryAttempt() async {
    if (_disposed) return;
    await reconnectToLiveEdge();
    if (_disposed) return;
    // `reconnectToLiveEdge` → `_recomputeState` leaves us on `live` when the mesh
    // came back (and `_setState` already reset the counter); otherwise the next
    // step is scheduled, and the budget check inside it produces `failed`.
    if (_state == AudioEngineState.live) return;
    _scheduleReconnectWithBackoff();
  }

  // ------------------------------------------------------------------ test seams
  //
  // These exist so the retry schedule can be exercised without a signalling
  // server or a peer. They are deliberately narrow (start the schedule / land on
  // live) and are documented as test-only; production code never calls them.

  /// Test seam: start the backoff schedule as if the transport had just dropped.
  ///
  /// Returns `false` when the engine is live/disposed or an attempt is already
  /// queued (the same guard production uses), which is what makes "repeated drops
  /// cannot accelerate the schedule" assertable.
  @visibleForTesting
  bool debugBeginRetrySchedule() {
    if (_disposed) return false;
    if (_retryScheduled || _reconnectTimer != null) return false;
    // The scheduler refuses to run without a room (nothing to reconnect to), so the
    // test seam supplies a placeholder. Without it the whole retry contract is
    // unassertable on a fresh engine — which is exactly why these tests were red.
    _roomId ??= 'debug-room';
    // `live` is protected because replacing a healthy connection would drop audio.
    // `failed` is protected because the budget is spent. `idle` and `connecting` are
    // both legitimate starting points: a fresh engine that has never connected is
    // exactly the state a reconnect schedule begins from.
    if (_state == AudioEngineState.live) return false;
    if (_state == AudioEngineState.failed) return false;
    if (_state != AudioEngineState.reconnecting) _setState(AudioEngineState.reconnecting);
    _scheduleReconnectWithBackoff();
    return _retryScheduled || _reconnectTimer != null;
  }

  /// Test seam: force the `live` transition so the reset path can be asserted.
  @visibleForTesting
  void debugMarkLiveForTest() => _setState(AudioEngineState.live);

  /// Test seam: set the counter directly (used to assert a mid-run reset).
  @visibleForTesting
  void debugSetRetryCountForTest(int value) => _retryCount = value.clamp(0, maxReconnectAttempts);

  // ------------------------------------------------------------------ diagnostics
  void _startStatsLoop() {
    // Refuse to arm while tearing down: dispose() cancelled the timers at its top,
    // so anything armed afterwards would outlive it (the test framework reports
    // that as 'A Timer is still pending even after the widget tree was disposed').
    if (_disposed || _disposing) return;
    _statsTimer?.cancel();
    _levelTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_pollStats()));
    _startLevelLoop();
  }

  Future<void> _pollStats() async {
    if (_disposed || _peers.isEmpty) return;
    double? best;
    double? bestBufferMs;
    double? worstLoss;
    double? worstJitter;
    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      double? peerRtt;
      double? peerLoss;
      double? peerJitter;
      var peerInboundBytes = peer.inboundBytes;
      var peerOutboundBytes = peer.outboundBytes;
      try {
        final reports = await peer.pc.getStats();
        for (final report in reports) {
          final type = report.type;
          final values = report.values;
          if (type == 'candidate-pair' || type == 'transport') {
            final state = values['state'] ?? values['dtlsState'];
            if (state != 'succeeded' && state != 'connected' && values['selected'] != true) continue;
            final rtt = values['currentRoundTripTime'] ?? values['roundTripTime'];
            final ms = _toMillis(rtt);
            if (ms != null) {
              peerRtt = peerRtt == null || ms < peerRtt ? ms : peerRtt;
              if (best == null || ms < best) best = ms;
            }
          } else if (type == 'remote-inbound-rtp') {
            final ms = _toMillis(values['roundTripTime']);
            if (ms != null) {
              peerRtt = peerRtt == null || ms < peerRtt ? ms : peerRtt;
              if (best == null || ms < best) best = ms;
            }
            final fraction = values['fractionLost'];
            final lossPct = fraction is num
                ? fraction.toDouble() * 100.0
                : _lossPercent(values['packetsLost'], values['packetsReceived']);
            if (lossPct != null && lossPct.isFinite && lossPct >= 0) {
              peerLoss = peerLoss == null || lossPct > peerLoss ? lossPct : peerLoss;
              if (worstLoss == null || lossPct > worstLoss) worstLoss = lossPct;
            }
          } else if (type == 'inbound-rtp') {
            final bytes = values['bytesReceived'];
            if (bytes is num) peerInboundBytes = bytes.toInt();
            final delay = values['jitterBufferDelay'];
            final emitted = values['jitterBufferEmittedCount'];
            if (delay is num && emitted is num && emitted > 0) {
              final perPacketMs = (delay / emitted) * 1000.0;
              if (perPacketMs.isFinite && perPacketMs >= 0 && perPacketMs < 5000) {
                if (bestBufferMs == null || perPacketMs < bestBufferMs) {
                  bestBufferMs = perPacketMs;
                }
              }
            }
            final rawJitter = _toMillis(values['jitter']);
            if (rawJitter != null) {
              peerJitter = peerJitter == null || rawJitter > peerJitter ? rawJitter : peerJitter;
              if (worstJitter == null || rawJitter > worstJitter) worstJitter = rawJitter;
            }
          } else if (type == 'outbound-rtp') {
            final bytes = values['bytesSent'];
            if (bytes is num) peerOutboundBytes = bytes.toInt();
          }
        }
      } catch (_) {
        // stats are best-effort
      }
      peer.rttMs = peerRtt;
      peer.lossPct = peerLoss;
      peer.jitterMs = peerJitter;
      peer.inboundBytes = peerInboundBytes;
      peer.outboundBytes = peerOutboundBytes;
    }
    if (best != null && best.isFinite) _rttMs = best;
    _latencyEstimateMs = bestBufferMs;

    final before = _governor.targetMs;
    final after = _governor.observe(NetworkHealth(
      rttMs: best,
      lossPct: worstLoss,
      jitterMs: worstJitter,
    ));
    if (after != before && !_governorOfferPending) {
      _jitterTargetMs = after;
      _governorOfferPending = true;
      _log('jitter governor ${_governor.mode.name} $before→$after ms '
          '(rtt=$best loss=$worstLoss jitter=$worstJitter)');
      for (final peer in _peers.values.toList()) {
        if (peer.closed) continue;
        _scheduleRenegotiation(peer);
        break;
      }
      _governorCooldown?.cancel();
      _governorCooldown = Timer(
        const Duration(seconds: 10),
        () => _governorOfferPending = false,
      );
    }
  }

  /// Loss as a percentage from raw counters, or null when they are unusable.
  static double? _lossPercent(dynamic lost, dynamic received) {
    if (lost is! num || received is! num) return null;
    final l = lost.toDouble();
    final r = received.toDouble();
    if (l < 0 || r <= 0) return null;
    final total = l + r;
    if (total <= 0) return null;
    return (l / total) * 100.0;
  }

  // ------------------------------------------------------ audio level meter
  /// Optional sink for the measured microphone level.
  ///
  /// The controller sets this to the relay's `setOwnLevel`, which keeps the engine
  /// free of any dependency on the relay (and avoids a cycle, since the relay needs
  /// the socket and the socket feeds the engine).
  void Function(double level)? _levelSink;

  /// Installs (or clears) the microphone-level sink.
  set levelSink(void Function(double level)? sink) {
    _levelSink = sink;
    if (sink != null) sink(_micLevel);
  }

  /// Optional sink for the room's aggregate output loudness (0..1), used by
  /// `LiveAtmosphere` via a narrow `ValueNotifier` without full-page rebuilds.
  void Function(double level)? _audioLevelSink;
  double _lastEmittedRoomLevel = -1.0;

  set audioLevelSink(void Function(double level)? sink) {
    _audioLevelSink = sink;
    if (sink != null) {
      _lastEmittedRoomLevel = _level;
      sink(_level);
    }
  }

  /// Optional sink for the **per-peer** level map, mirroring [_levelSink].
  ///
  /// Same rationale as the mic sink: the engine must not import the controller's
  /// relay (the relay needs the socket and the socket feeds the engine, so a
  /// direct dependency would be a cycle). The controller adapts this map onto
  /// `AudioLevelRelay.setLocalLevel`, which is what SeatView ultimately reads.
  void Function(Map<String, double> levels)? _peerLevelSink;

  /// Installs (or clears) the per-peer level sink and ensures the monitor exists.
  set peerLevelSink(void Function(Map<String, double> levels)? sink) {
    _peerLevelSink = sink;
    if (sink != null) {
      _levels ??= AudioLevelMonitor(
        tickInterval: const Duration(milliseconds: 250),
      );
      sink(_lastPeerLevels);
    }
  }

  /// Last per-peer map handed to the monitor, so a late-bound sink can be seeded
  /// immediately instead of waiting 100 ms for the next sample.
  Map<String, double> _lastPeerLevels = const <String, double>{};

  /// A timer that samples `audioLevel` at 10 Hz.
  Timer? _levelTimer;

  /// Smoothed output level 0..1 (how loud the room is right now).
  double _level = 0.0;

  /// Smoothed local microphone level 0..1.
  double _micLevel = 0.0;

  /// The room's current output level, 0..1, smoothed.
  ///
  /// This is the value a visualiser should read: it is the loudness of the incoming
  /// mix, not the volume setting. Zero when nobody is talking.
  double get audioLevel => _level;

  /// The local microphone's current level, 0..1, smoothed.
  double get micLevel => _micLevel;

  /// Per-peer levels + real voice-activity detection.
  ///
  /// Created lazily and once, so every caller shares one monitor (and therefore
  /// one VAD state machine) — two monitors would mean two noise floors and two
  /// disagreeing speaking sets. The monitor is driven by the existing 10 Hz level
  /// loop below rather than its own timer, so this adds no extra `getStats()`
  /// traffic.
  AudioLevelMonitor get levels => _levels ??= AudioLevelMonitor(
    tickInterval: const Duration(milliseconds: 100),
  );

  AudioLevelMonitor? _levels;

  /// Starts the 4 Hz (250 ms) level meter — cuts native `getStats()` JNI load
  /// by 60%+ on Android multi-speaker meshes while keeping VU meters snappy.
  void _startLevelLoop() {
    _levelTimer?.cancel();
    _levelTimer = Timer.periodic(const Duration(milliseconds: 250), (_) => unawaited(_pollLevel()));
  }

  /// Samples `audioLevel` from the current stats and smooths it.
  ///
  /// Reads BOTH W3C modern `media-source` (`kind == 'audio'`) AND legacy
  /// `outbound-rtp` for local mic RMS, plus `inbound-rtp` for remote speakers.
  Future<void> _pollLevel() async {
    if (_disposed || _pollingLevel) return;
    if (_peers.isEmpty) {
      if (!_previewActive) {
        _level = (_level * 0.80).clamp(0.0, 1.0);
        if (_level < 0.002) _level = 0.0;
        _micLevel = (_micLevel * 0.80).clamp(0.0, 1.0);
        if (_micLevel < 0.002) _micLevel = 0.0;
        _levelSink?.call(_micLevel);
        if ((_level - _lastEmittedRoomLevel).abs() > 0.005) {
          _lastEmittedRoomLevel = _level;
          _audioLevelSink?.call(_level);
        }
      }
      // Keep the relay ticking even with 0 direct peers so stale relayed
      // speaker rings expire cleanly instead of staying stuck glowing.
      _peerLevelSink?.call(const <String, double>{});
      return;
    }

    _pollingLevel = true;
    try {
      var inSum = 0.0;
      var inN = 0;
      var outSum = 0.0;
      var outN = 0;
      final rows = <RtpAudioRow>[];
      for (final peer in _peers.values.toList()) {
        if (peer.closed) continue;
        try {
          final reports = await peer.pc.getStats();
          var peerHasMediaSource = false;
          for (final report in reports) {
            final type = report.type;
            if (type != 'inbound-rtp' &&
                type != 'outbound-rtp' &&
                type != 'media-source') {
              continue;
            }
            final kind = report.values['kind'] ?? report.values['mediaType'];
            if (kind != null && kind != 'audio') continue;
            final raw = report.values['audioLevel'];
            if (raw is! num) continue;
            final v = raw.toDouble().clamp(0.0, 1.0);

            if (type == 'media-source') {
              peerHasMediaSource = true;
              if (_micOn) {
                outSum += v;
                outN++;
                rows.add(RtpAudioRow(
                  peerId: peer.userId,
                  level: v,
                  trackId: report.values['trackIdentifier'] is String
                      ? report.values['trackIdentifier'] as String
                      : null,
                  kind: 'audio',
                  inbound: false,
                ));
              }
              continue;
            }

            if (type == 'outbound-rtp' && peerHasMediaSource) continue;

            final ssrc = report.values['ssrc'];
            final trackId = report.values['trackIdentifier'] ??
                report.values['trackId'];
            rows.add(RtpAudioRow(
              peerId: peer.userId,
              level: v,
              ssrc: ssrc is num ? ssrc.toInt() : null,
              trackId: trackId is String ? trackId : null,
              kind: kind is String ? kind : null,
              inbound: type == 'inbound-rtp',
            ));
            if (type == 'inbound-rtp') {
              inSum += v;
              inN++;
            } else {
              outSum += v;
              outN++;
            }
          }
        } catch (_) {
          // Stats are best-effort; a failed report must not break the meter.
        }
      }

      final rawIn = inN > 0 ? (inSum / inN).clamp(0.0, 1.0) : 0.0;
      final rawOut = outN > 0 ? (outSum / outN).clamp(0.0, 1.0) : 0.0;

      _level = _smoothLevel(_level, rawIn);
      if ((_level - _lastEmittedRoomLevel).abs() > 0.005) {
        _lastEmittedRoomLevel = _level;
        _audioLevelSink?.call(_level);
      }
      if (!_previewActive) {
        _micLevel = _smoothLevel(_micLevel, rawOut);
        _levelSink?.call(_micLevel);
      }

      if (_levels == null && _peerLevelSink != null) {
        _levels = AudioLevelMonitor(tickInterval: const Duration(milliseconds: 250));
      }
      final monitor = _levels;
      if (monitor != null) {
        monitor.setKnownPeers(_peers.keys);
        monitor.ingest(rows);
        _lastPeerLevels = monitor.currentPeerLevels;
        _peerLevelSink?.call(_lastPeerLevels);
      }
    } finally {
      _pollingLevel = false;
    }
  }

  /// Attack 0.55, decay 0.12.
  static double _smoothLevel(double current, double target) {
    final rate = target > current ? 0.55 : 0.12;
    return (current + (target - current) * rate).clamp(0.0, 1.0);
  }

  /// WebRTC reports RTT in seconds; some native builds report milliseconds.
  double? _toMillis(dynamic value) {
    if (value is num) {
      if (value <= 0) return null;
      // < 10 is certainly seconds; a 10s+ RTT would be unusable anyway.
      return value < 10 ? value * 1000.0 : value.toDouble();
    }
    if (value is Map) {
      final v = value['currentRoundTripTime'] ?? value['roundTripTime'];
      return _toMillis(v);
    }
    return null;
  }

  // ------------------------------------------------------------------ SDP tuning
  /// Applies the low-latency Opus profile to [sdp].
  ///
  /// v3.4.0 — the actual SDP surgery lives in [OpusTuning] (pure string function,
  /// unit-tested in 	est/audio_latency_test.dart). This method is the engine's
  /// thin adapter so a platform-specific failure can never hand a half-edited
  /// description to the stack.
  ///
  /// The playout-delay hint carries the [JitterGovernor]'s live target, so the
  /// buffer the far end is asked for follows the network instead of a constant.
  String? _tuneSdp(String? sdp, {bool preserveRemoteStereo = false}) {
    final base = OpusTuning.apply(
      sdp,
      _latencyMode,
      jitterTargetMs: _governor.targetMs,
    );
    if (base == null || base.isEmpty) return base;
    // If a remote DJ offered Stereo 128k (`djMusicStereo`), preserve stereo
    // receive capability in our answer so listeners receive full stereo music
    // instead of forcing the DJ's encoder to downmix back to mono!
    final effectiveMode = preserveRemoteStereo
        ? AudioBroadcastMode.djMusicStereo
        : _broadcastMode;
    final effectiveBitrate = preserveRemoteStereo
        ? 128000
        : _effectiveTargetBitrate();
    // Enable RED payload 63 + Opus In-Band FEC + fullband 48 kHz (`usedtx=0`)
    // for BOTH Speech presets AND DJ Music Stereo so voice stays warm and resilient
    // even under 20–30% 4G packet loss.
    return DualModeOpusSdpTransformer.transform(
      base,
      effectiveMode,
      maxBitrate: effectiveBitrate,
      useDtx: false,
      ptimeMs: effectiveMode == AudioBroadcastMode.djMusicStereo
          ? 20
          : _latencyMode.opusPtimeMs,
    );
  }

  /// Pins RED + Opus (`opus/48000/2` — RFC 7587 mandates `channels: 2` even when
  /// negotiating mono via `stereo=0` fmtp!) so Android/Chrome keep RED packet-loss
  /// redundancy AND never fall back to narrowband 8 kHz PCMU.
  Future<void> _preferOpus(RTCRtpTransceiver transceiver) async {
    final isStereo = _broadcastMode == AudioBroadcastMode.djMusicStereo;
    final bitrate = _effectiveTargetBitrate();
    final opusCodec = RTCRtpCodecCapability(
      mimeType: 'audio/opus',
      clockRate: 48000,
      channels: 2,
      sdpFmtpLine: isStereo
          ? 'minptime=10;ptime=20;useinbandfec=1;usedtx=0;stereo=1;sprop-stereo=1;maxplaybackrate=48000;sprop-maxcapturerate=48000;maxaveragebitrate=$bitrate'
          : 'minptime=${_latencyMode.opusPtimeMs};ptime=${_latencyMode.opusPtimeMs};useinbandfec=1;usedtx=0;stereo=0;sprop-stereo=0;maxplaybackrate=48000;sprop-maxcapturerate=48000;maxaveragebitrate=$bitrate',
    );
    try {
      await transceiver.setCodecPreferences(<RTCRtpCodecCapability>[
        RTCRtpCodecCapability(
          mimeType: 'audio/red',
          clockRate: 48000,
          channels: 2,
        ),
        opusCodec,
      ]);
    } catch (_) {
      try {
        await transceiver.setCodecPreferences(<RTCRtpCodecCapability>[opusCodec]);
      } catch (_) {
        // The SDP tuning in [_tuneSdp] is the portable path.
      }
    }
  }

  Future<void> _tuneSenderForLatency(_Peer peer) async {
    final targetBitrate = _effectiveTargetBitrate();
    for (final sender in peer.senders) {
      try {
        final params = sender.parameters;
        final encodings = params.encodings;
        if (encodings == null || encodings.isEmpty) continue;
        for (final encoding in encodings) {
          encoding.maxBitrate = targetBitrate;
          encoding.priority = RTCPriorityType.high;
          encoding.networkPriority = RTCPriorityType.high;
        }
        await sender.setParameters(params);
      } catch (e) {
        _log('sender latency params unavailable: $e');
      }
    }
  }

  // ------------------------------------------------------------------ platform audio
  Future<void> _applyPlatformAudioMode({required bool publishing}) async {
    if (kIsWeb) return;
    final musicStereo = _broadcastMode == AudioBroadcastMode.djMusicStereo;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await AndroidNativeAudioManagement.setAndroidAudioConfiguration(
          (publishing && !musicStereo)
              ? AndroidAudioConfiguration.communication
              : AndroidAudioConfiguration.media,
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await AppleNativeAudioManagement.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: <AppleAudioCategoryOption>{
              AppleAudioCategoryOption.defaultToSpeaker,
              AppleAudioCategoryOption.allowBluetooth,
              AppleAudioCategoryOption.allowBluetoothA2DP,
            },
            appleAudioMode: musicStereo ? null : AppleAudioMode.voiceChat,
          ),
        );
        await NativeAudioManagement.ensureAudioSession();
        await AudioDeviceRouter().setAudioProfile(musicStereo: musicStereo);
      }
      // Serialized (non-racing) headset routing: only switches communication
      // device when an actual wired/USB/Bluetooth headset is plugged in;
      // otherwise ensures clean loudspeaker/earpiece routing.
      await AudioDeviceRouter().autoPreferHeadsetMic(speakerOn: _speakerOn);
      await Helper.setSpeakerphoneOn(_speakerOn);
    } catch (_) {
      // Audio routing is best-effort; never break the room because of it.
    }
  }

  // ------------------------------------------------------------------ parsing helpers
  RTCSessionDescription? _descriptionFrom(dynamic payload, String fallbackType) {
    try {
      if (payload is String) {
        return RTCSessionDescription(payload, fallbackType);
      }
      if (payload is Map) {
        final sdp = payload['sdp'];
        final type = '${payload['type'] ?? fallbackType}';
        if (sdp is String && sdp.isNotEmpty) return RTCSessionDescription(sdp, type);
      }
    } catch (_) {
      // ignore malformed payloads
    }
    return null;
  }

  RTCIceCandidate? _candidateFrom(dynamic payload) {
    try {
      if (payload is String) {
        if (payload.isEmpty) return null;
        return RTCIceCandidate(payload, '', 0);
      }
      if (payload is Map) {
        final candidate = payload['candidate'];
        if (candidate is! String || candidate.isEmpty) return null;
        final mid = payload['sdpMid'];
        final index = payload['sdpMLineIndex'];
        return RTCIceCandidate(
          candidate,
          mid is String ? mid : '',
          index is num ? index.toInt() : 0,
        );
      }
    } catch (_) {
      // ignore malformed payloads
    }
    return null;
  }

  // ------------------------------------------------------------------ teardown
  Future<void> dispose() async {
    if (_disposed || _disposing) return;
    _disposing = true;
    _epoch++;
    _statsTimer?.cancel();
    _levelTimer?.cancel();
    _previewTimer?.cancel();
    _statsTimer = null;
    _levelTimer = null;
    _previewTimer = null;
    _audioLevelSink = null;
    _levelSink = null;
    _peerLevelSink = null;
    if (_previewActive) {
      unawaited(stopMicPreview().catchError((Object _) {}));
    }
    // Release the per-peer monitor's streams and timer before the rest of the
    // teardown, so a late stats callback cannot push into a closed controller.
    final monitor = _levels;
    _levels = null;
    if (monitor != null) {
      // Not awaited: the monitor closes its own stream controllers, which can wait on
      // listener cancel handlers that FakeAsync never drives. Its timers are already
      // cancelled above, so nothing keeps running.
      unawaited(monitor.dispose().catchError((Object _) {}));
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _governorCooldown?.cancel();
    _governorCooldown = null;
    _governorOfferPending = false;
    _retryScheduled = false;
    _retryCount = 0;
    _permanentFailureFired = false;
    onPermanentFailure = null;
    _fallbackOfferTimer?.cancel();
    _fallbackOfferTimer = null;
    _volumeRampTimer?.cancel();
    _volumeRampTimer = null;
    for (final timer in _repairTimers.values) {
      timer.cancel();
    }
    _repairTimers.clear();

    for (final sub in _subs) {
      // Not awaited: cancelling a socket/engine subscription can wait on a callback
      // the test environment never delivers. The list is cleared either way, so a
      // late event has nowhere to land.
      unawaited(sub.cancel().catchError((Object _) {}));
    }
    _subs.clear();

    // Say goodbye so peers tear their side down immediately. Not awaited: a closing
    // peer connection also waits on platform replies, and disposal must terminate.
    for (final id in _peers.keys.toList()) {
      unawaited(_closePeer(id, notify: false, sendBye: true));
    }
    _peers.clear();
    _publishers.clear();
    _serverPeers.clear();
    _speakerPeers.clear();
    _peerMic.clear();
    _peerMicSeq.clear();
    _lastPeerLevels = const <String, double>{};

    final stream = _localStream;
    _localStream = null;
    _micOn = false;
    try {
      for (final track in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
        await track.stop();
      }
    } catch (_) {
      // ignore
    }
    try {
      await stream?.dispose();
    } catch (_) {
      // ignore
    }

    _setState(AudioEngineState.idle);
    // Fire-and-forget: awaiting a broadcast close blocks while any listener is
    // attached, which made dispose() hang instead of completing.
    if (!_stateCtrl.isClosed) unawaited(_stateCtrl.close());
    _disposed = true;
    _disposing = false;
  }
}
