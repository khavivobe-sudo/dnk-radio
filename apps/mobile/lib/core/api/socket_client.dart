import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config/server_config.dart';
import 'clock_sync.dart';

enum SocketStatus { disconnected, connecting, connected, reconnecting, error }

/// Real-time channel to the backend (`/rt` Socket.IO namespace).
///
/// Responsibilities:
///  * auth handshake with the current access token;
///  * exponential-ish auto-reconnect with a fast first retry;
///  * a typed, broadcast event bus that any feature can subscribe to;
///  * exposing [status] changes so the live room can re-join and jump back to
///    the audio live-edge after a network flap (no replay, no stale buffer).
class SocketClient {
  SocketClient({required this.clock});

  final ClockSync clock;

  io.Socket? _socket;
  String? _token;

  final Map<String, StreamController<dynamic>> _controllers = {};
  StreamController<SocketStatus>? _statusCtrl;
  StreamController<void>? _authenticatedCtrl;
  StreamController<void>? _reconnectedCtrl;

  SocketStatus _status = SocketStatus.disconnected;
  SocketStatus get status => _status;

  String? _userId;
  String? get userId => _userId;

  bool _ghostMode = false;
  bool get ghostMode => _ghostMode;

  bool _hasConnectedOnce = false;
  DateTime? _lastInboundAt;
  DateTime? _awaitingPongSince;
  DateTime? _lastAuthErrorAt;
  Timer? _keepaliveTimer;

  /// Fired when the Socket.IO handshake/transport fails with an auth/JWT error
  /// (rate-limited so the auth layer can refresh the JWT and reconnect cleanly).
  void Function()? onAuthError;

  /// Fired immediately when the server evicts this socket via `session:revoked`
  /// (e.g. `session_replaced`, `logout`, `account_banned`).
  void Function(String reason)? onSessionRevoked;

  void _markInboundActivity() {
    _lastInboundAt = DateTime.now();
    _awaitingPongSince = null;
  }

  /// Pure decision seam for the keepalive watchdog.
  ///
  /// On Web background tabs (Chrome/Safari) and mobile backgrounded apps,
  /// timers are throttled to >=60 s. Checking `_lastInboundAt > 55 s` before
  /// sending a probe used to kill healthy idle sockets every ~60 s. Instead,
  /// we ONLY recycle after a probe (`ping:app`) was already sent and went
  /// unanswered for >=20 s AND total silence exceeds >=75 s.
  @visibleForTesting
  static bool shouldRecycleKeepalive({
    required DateTime now,
    required DateTime? lastInboundAt,
    required DateTime? awaitingPongSince,
  }) {
    if (awaitingPongSince == null) return false;
    if (now.difference(awaitingPongSince) < const Duration(seconds: 20)) {
      return false;
    }
    if (lastInboundAt != null &&
        now.difference(lastInboundAt) < const Duration(seconds: 75)) {
      return false;
    }
    return true;
  }

  /// Server time from `session:ready` (used to seed the clock before REST /time).
  int? lastServerTimeMs;

  Stream<SocketStatus> get statusStream => (_statusCtrl ??= StreamController<SocketStatus>.broadcast()).stream;

  /// Fires on every successful (re)authentication — the live room uses this to
  /// re-join and snap the RTC layer to the live edge.
  Stream<void> get authenticated => (_authenticatedCtrl ??= StreamController<void>.broadcast()).stream;

  /// Fires only when a previously connected socket comes back (network flap).
  Stream<void> get reconnected => (_reconnectedCtrl ??= StreamController<void>.broadcast()).stream;

  bool get isConnected => _status == SocketStatus.connected;

  /// Updates the access token for an active socket session WITHOUT tearing down
  /// a healthy WebSocket (preventing false DJ `stale` and listener `viewer_leave`
  /// drops during routine 15-minute JWT rotations). Falls back to [connect] when
  /// the socket is not currently connected or the server rejects `auth:refresh`.
  Future<void> updateAuthToken(String token) async {
    if (token.isEmpty) return;
    if (_token == token && _socket != null && _socket!.connected) return;
    final socket = _socket;
    if (socket != null && socket.connected && _status == SocketStatus.connected) {
      _token = token;
      final clientPlatform = kIsWeb
          ? 'web'
          : switch (defaultTargetPlatform) {
              TargetPlatform.android => 'android',
              TargetPlatform.iOS => 'ios',
              _ => 'desktop',
            };
      final authPayload = <String, dynamic>{
        'token': token,
        'clientPlatform': clientPlatform,
      };
      try {
        // `socket_io_client` reads `socket.auth` directly on `onopen()` during
        // reconnects, NOT `socket.io.options['auth']`. Update both so any future
        // transport flap authenticates with the rotated JWT instead of an expired one.
        socket.auth = authPayload;
        final opts = socket.io.options;
        if (opts is Map) {
          opts['auth'] = authPayload;
        }
      } catch (_) {
        // best effort updating future reconnect handshake auth
      }

      final acked = Completer<bool>();
      try {
        socket.emitWithAck(
          'auth:refresh',
          <String, dynamic>{'token': token},
          ack: (dynamic response) {
            if (acked.isCompleted) return;
            final ok = response is Map && response['ok'] == true;
            acked.complete(ok);
          },
        );
      } catch (_) {
        if (!acked.isCompleted) acked.complete(false);
      }

      final ok = await acked.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
      if (ok) {
        _markInboundActivity();
        return;
      }
      // Server rejected or timed out: fall back to a clean reconnect if this
      // token is still the active session token.
      if (_token == token) {
        final stale = _socket;
        _socket = null;
        try {
          stale?.dispose();
        } catch (_) {
          // ignore
        }
        await connect(token);
      }
      return;
    }
    await connect(token);
  }

  // ------------------------------------------------------------------ lifecycle
  Future<void> connect(String token) async {
    final sameToken = _token == token;
    _token = token;
    if (_socket != null) {
      if (sameToken) {
        if (!_socket!.connected) _socket!.connect();
        return;
      }
      // Token rotated or user re-logged in: dispose the old socket cleanly so
      // the Engine.IO manager never retries with an expired/revoked JWT.
      final old = _socket;
      _socket = null;
      try {
        old?.dispose();
      } catch (_) {
        // ignore
      }
    }
    _emitStatus(SocketStatus.connecting);

    final clientPlatform = kIsWeb
        ? 'web'
        : switch (defaultTargetPlatform) {
            TargetPlatform.android => 'android',
            TargetPlatform.iOS => 'ios',
            _ => 'desktop',
          };

    final options = io.OptionBuilder()
        .setTransports(['websocket', 'polling'])
        .setPath(ServerConfig.socketPath)
        .enableForceNew()
        .disableAutoConnect()
        .enableReconnection()
        .setReconnectionAttempts(100000)
        .setReconnectionDelay(500)
        .setReconnectionDelayMax(5000)
        .setAuth({'token': token, 'clientPlatform': clientPlatform})
        .build();
    // Jittered exponential backoff prevents thundering-herd reconnect storms in mega-rooms.
    options['randomizationFactor'] = 0.5;

    final socket = io.io(ServerConfig.socketOrigin, options);
    _socket = socket;

    socket.onConnect((_) {
      _lastInboundAt = DateTime.now();
      _startKeepaliveWatchdog();
      _emitStatus(SocketStatus.connected);
    });

    socket.onConnectError((data) {
      if (!socket.connected) _emitStatus(SocketStatus.error);
      _maybeNotifyConnectAuthError(data);
    });

    socket.onDisconnect((_) {
      if (_status != SocketStatus.disconnected) _emitStatus(SocketStatus.reconnecting);
    });

    // socket.io manager-level reconnect
    socket.io.on('reconnect', (_) {
      _emitStatus(SocketStatus.connecting);
    });
    socket.io.on('reconnect_attempt', (_) {
      if (_status == SocketStatus.connected) return;
      _emitStatus(SocketStatus.reconnecting);
    });
    socket.io.on('reconnect_error', (_) {
      if (!socket.connected) _emitStatus(SocketStatus.error);
    });

    socket.on('session:ready', (data) {
      _markInboundActivity();
      final map = data is Map ? data.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};
      final user = map['user'];
      if (user is Map) _userId = '${user['id']}';
      final ghost = map['ghostMode'];
      _ghostMode = ghost == true;
      final serverMs = (map['serverTimeMs'] as num?)?.toInt();
      if (serverMs != null) {
        lastServerTimeMs = serverMs;
        clock.applyServerTime(serverMs);
      }
      final isReconnect = _hasConnectedOnce;
      _hasConnectedOnce = true;
      _startKeepaliveWatchdog();
      _emitStatus(SocketStatus.connected);
      _authenticatedCtrl?.add(null);
      if (isReconnect) {
        _reconnectedCtrl?.add(null);
      }
      _dispatch('session:ready', data);
    });

    // Keep the local clock honest with RTT-compensated pings while in a room.
    socket.on('pong:app', (data) {
      _markInboundActivity();
      _healConnectedStatusIfAlive(socket);
      final map = data is Map ? data.map((k, v) => MapEntry('$k', v)) : <String, dynamic>{};
      final serverMs = (map['serverTimeMs'] as num?)?.toInt();
      if (serverMs == null) return;
      final sentMs = (map['t'] as num?)?.toInt();
      final localMs = DateTime.now().millisecondsSinceEpoch;
      if (sentMs != null && sentMs > 0 && localMs >= sentMs && (localMs - sentMs) < 30000) {
        clock.applyWithRtt(serverMs, sentMs);
      } else {
        clock.applyServerTime(serverMs);
      }
    });

    // Domain `error` payloads (e.g. stale `NOT_FOUND` on late `rtc:ice`,
    // `RATE_LIMITED`, `CHAT_LOCKED`) must NOT poison a live connected transport
    // into `SocketStatus.error` (which would stick `Đang kết nối lại...` on
    // screen even while `/rt` and WebRTC are healthy). Only `UNAUTHORIZED` or
    // an actually dropped transport may mark `SocketStatus.error`.
    socket.on('error', (data) {
      _markInboundActivity();
      _handleServerErrorEvent(data, transportConnected: socket.connected);
    });

    socket.on('session:revoked', (data) {
      _markInboundActivity();
      final map = _asMap(data);
      final reason = '${map['reason'] ?? 'revoked'}'.trim();
      if (reason == 'session_replaced' || reason.isNotEmpty) {
        onSessionRevoked?.call(reason);
      }
      _dispatch('session:revoked', data);
    });

    // Catch-all so every contract event is observable without pre-registration.
    socket.onAny((event, data) {
      _markInboundActivity();
      _healConnectedStatusIfAlive(socket);
      if (event == 'session:ready' ||
          event == 'pong:app' ||
          event == 'error' ||
          event == 'session:revoked') {
        return;
      }
      _dispatch(event, data);
    });

    socket.connect();
  }

  /// Manual reconnect after the app returns from the background.
  void ensureConnected() {
    final socket = _socket;
    if (socket == null || _token == null) return;
    if (!socket.connected) {
      _emitStatus(SocketStatus.reconnecting);
      socket.connect();
    }
  }

  int _pingSeq = 0;

  /// Round-trip ping used to refine the clock offset (gift sync quality).
  void ping() {
    _pingSeq++;
    emit('ping:app', {'t': DateTime.now().millisecondsSinceEpoch, 'seq': _pingSeq});
  }

  void _startKeepaliveWatchdog() {
    _keepaliveTimer?.cancel();
    _awaitingPongSince = null;
    _keepaliveTimer = Timer.periodic(const Duration(seconds: 22), (_) {
      final socket = _socket;
      if (socket == null || _token == null) return;
      if (!socket.connected) {
        _awaitingPongSince = null;
        socket.connect();
        return;
      }
      final now = DateTime.now();
      if (shouldRecycleKeepalive(
        now: now,
        lastInboundAt: _lastInboundAt,
        awaitingPongSince: _awaitingPongSince,
      )) {
        // Half-open mobile NAT zombie socket detected (a previous probe got no
        // answer for >=20 s and no inbound traffic arrived for >=75 s): recycle
        // cleanly once and reset timestamps so reconnect gets a full window.
        _markInboundActivity();
        _emitStatus(SocketStatus.reconnecting);
        try {
          socket.disconnect();
          socket.connect();
        } catch (_) {}
        return;
      }
      _awaitingPongSince ??= now;
      ping();
    });
  }

  void disconnect() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = null;
    _awaitingPongSince = null;
    _hasConnectedOnce = false;
    _pending.clear();
    _userId = null;
    _ghostMode = false;
    final socket = _socket;
    _socket = null;
    _token = null;
    // Emit disconnected BEFORE disposing so `onDisconnect` never flashes `reconnecting`.
    _emitStatus(SocketStatus.disconnected);
    try {
      socket?.dispose();
    } catch (_) {
      // ignore
    }
  }

  // ------------------------------------------------------------------ events
  StreamController<dynamic> _ctrl(String event) =>
      _controllers.putIfAbsent(event, () => StreamController<dynamic>.broadcast());

  /// Broadcast stream of raw payloads for [event].
  Stream<dynamic> on(String event) => _ctrl(event).stream;

  /// Broadcast stream decoded as a JSON map.
  Stream<Map<String, dynamic>> onMap(String event) =>
      on(event).map(_asMap).where((m) => m.isNotEmpty);

  Stream<T> onMapped<T>(String event, T Function(Map<String, dynamic>) parse) =>
      onMap(event).map(parse);

  void emit(String event, [dynamic data]) {
    final socket = _socket;
    if (socket == null || !socket.connected) return;
    try {
      socket.emit(event, data);
    } catch (_) {
      // ignore — reconnection resync will repair state
    }
  }

  /// Like [emit] but queues the payload until the socket reconnects.
  /// Deduplicates idempotent `room:join` / `room:leave` entries for the same room.
  void emitReliable(String event, [dynamic data]) {
    final socket = _socket;
    if (socket != null && socket.connected) {
      try {
        socket.emit(event, data);
        return;
      } catch (_) {}
    }
    if ((event == 'room:join' || event == 'room:leave') && data is Map) {
      final targetRoomId = '${data['roomId'] ?? ''}';
      if (targetRoomId.isNotEmpty) {
        _pending.removeWhere(
          (entry) =>
              (entry.key == 'room:join' || entry.key == 'room:leave') &&
              entry.value is Map &&
              '${(entry.value as Map)['roomId'] ?? ''}' == targetRoomId,
        );
      }
    }
    _pending.add(MapEntry(event, data));
    if (_pending.length > 64) _pending.removeAt(0);
    ensureConnected();
  }

  final List<MapEntry<String, dynamic>> _pending = [];

  void _flushPending() {
    if (_pending.isEmpty) return;
    final items = List<MapEntry<String, dynamic>>.from(_pending);
    _pending.clear();
    for (final item in items) {
      emit(item.key, item.value);
    }
  }

  void _dispatch(String event, dynamic data) {
    final ctrl = _controllers[event];
    if (ctrl != null && !ctrl.isClosed) ctrl.add(data);
    if (event == 'session:ready') _flushPending();
  }

  void _healConnectedStatusIfAlive(io.Socket socket) {
    if (socket.connected &&
        _status != SocketStatus.connected &&
        _status != SocketStatus.disconnected) {
      _emitStatus(SocketStatus.connected);
    }
  }

  void _maybeNotifyConnectAuthError(dynamic data) {
    final raw = '$data';
    final lower = raw.toLowerCase();
    if (lower.contains('session_replaced') ||
        lower.contains('đăng nhập trên thiết bị khác')) {
      onSessionRevoked?.call('session_replaced');
      return;
    }
    final looksAuth = lower.contains('phiên đăng nhập') ||
        lower.contains('unauthorized') ||
        lower.contains('jwt') ||
        lower.contains('token');
    if (!looksAuth) return;
    final now = DateTime.now();
    if (_lastAuthErrorAt != null &&
        now.difference(_lastAuthErrorAt!) < const Duration(seconds: 30)) {
      return;
    }
    _lastAuthErrorAt = now;
    onAuthError?.call();
  }

  void _handleServerErrorEvent(dynamic data, {required bool transportConnected}) {
    _dispatch('error', data);
    final isAuthError = data is Map && '${data['code']}' == 'UNAUTHORIZED';
    if (isAuthError || !transportConnected) {
      _emitStatus(SocketStatus.error);
    }
    if (isAuthError) {
      _maybeNotifyConnectAuthError(data);
    }
  }

  @visibleForTesting
  void debugSetStatusForTest(SocketStatus next) => _emitStatus(next);

  @visibleForTesting
  void debugHandleServerErrorForTest(dynamic data, {bool transportConnected = true}) {
    _handleServerErrorEvent(data, transportConnected: transportConnected);
  }

  void _emitStatus(SocketStatus s) {
    final wasConnected = _status == SocketStatus.connected;
    _status = s;
    _statusCtrl?.add(s);
    if (s == SocketStatus.connected && wasConnected == false) {
      // ignore the very first connect — `authenticated` covers that
    }
  }

  static Map<String, dynamic> _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.map((k, val) => MapEntry('$k', val));
    return <String, dynamic>{};
  }

  void dispose() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = null;
    for (final c in _controllers.values) {
      c.close();
    }
    _controllers.clear();
    _statusCtrl?.close();
    _authenticatedCtrl?.close();
    _reconnectedCtrl?.close();
    try {
      _socket?.dispose();
    } catch (_) {}
    _socket = null;
  }
}
