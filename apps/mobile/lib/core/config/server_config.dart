import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb, kReleaseMode, visibleForTesting;

import '../security/app_integrity.dart';
import '../storage/local_store.dart';
import 'app_config.dart';

/// Mutable, persisted server endpoints.
///
/// The build-time `--dart-define` values are only the *factory default*: this
/// lets a tester point an already-installed APK at any backend (LAN IP, VPS,
/// staging) from the login screen — no rebuild required. That is essential for
/// the handover build, which is installed on devices that cannot reach
/// `localhost`.
class ServerConfig {
  ServerConfig._();

  static const _defaultApi = AppConfig.baseApiUrl;
  static const _defaultWs = AppConfig.wsUrl;

  static String _apiBase = _defaultApi;
  static String _ws = _defaultWs;
  static LocalStore? _store;

  /// Production web builds MUST stay pinned to their trusted origin / compile-time
  /// backend so localStorage tampering or social engineering cannot redirect
  /// authentication tokens or credentials to an attacker server.
  static bool get allowsCustomEndpoints =>
      isCustomEndpointOverrideAllowed(isWeb: kIsWeb, isDebug: kDebugMode);

  @visibleForTesting
  static bool isCustomEndpointOverrideAllowed({
    required bool isWeb,
    required bool isDebug,
  }) => !isWeb || isDebug;

  /// `true` when the build is meant to talk to the page's own origin — used for
  /// the hosted web app, where one URL serves the UI + REST + WebSocket.
  ///
  /// On Flutter Web, if neither `--dart-define=BASE_API_URL` nor a saved custom
  /// endpoint was configured, default to same-origin automatically so serving
  /// the built web bundle from any host/port never breaks against `localhost:8080`.
  static bool get isSameOrigin =>
      (kIsWeb && !kDebugMode && !AppConfig.hasExplicitBaseApiUrl) ||
      _apiBase.isEmpty ||
      _apiBase == 'same-origin' ||
      _ws == 'same-origin' ||
      (kIsWeb && !AppConfig.hasExplicitBaseApiUrl && _apiBase == _defaultApi);

  /// Origin of the page the app is running in (works on web; on a native build
  /// `Uri.base` is a file:// URI, so we fall back to the configured default).
  static String get _pageOrigin {
    final base = Uri.base;
    if (base.scheme == 'http' || base.scheme == 'https') return base.origin;
    return 'https://app.dunukha.store';
  }

  /// REST base URL, e.g. `http://192.168.1.10:8080`.
  static String get apiBaseUrl => isSameOrigin ? _pageOrigin : _apiBase;

  /// Full Socket.IO URL, e.g. `ws://192.168.1.10:8080/rt`.
  static String get wsUrl {
    if (!isSameOrigin) return _ws;
    final origin = _pageOrigin;
    final scheme = origin.startsWith('https') ? 'wss' : 'ws';
    final host = origin.replaceFirst(RegExp(r'^https?://'), '');
    return '$scheme://$host/rt';
  }

  static bool get isDefault =>
      _apiBase == _defaultApi && _ws == _defaultWs;

  static String get defaultApiBaseUrl {
    final uri = Uri.tryParse(_defaultApi);
    if (uri == null) return _defaultApi;
    return '${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  static Future<void> load(
    LocalStore store, {
    @visibleForTesting bool? isReleaseOverride,
  }) async {
    final isRelease = isReleaseOverride ?? kReleaseMode;
    _store = store;
    if (!allowsCustomEndpoints) {
      // Production web: never trust persisted localStorage API/WS overrides.
      _apiBase = _defaultApi;
      _ws = _defaultWs;
      return;
    }
    final savedApi = store.serverApiUrl;
    final savedWs = store.serverWsUrl;
    if (isRelease &&
        ((savedApi != null && isStaleLocalhostUrl(savedApi)) ||
            (savedWs != null && isStaleLocalhostUrl(savedWs)))) {
      _apiBase = _defaultApi;
      _ws = _defaultWs;
      await store.saveServerEndpoints(api: _defaultApi, ws: _defaultWs);
      return;
    }
    var nextApi = _defaultApi;
    var nextWs = _defaultWs;
    var purgedUnsafe = false;
    if (savedApi != null && savedApi.isNotEmpty) {
      if (_validateApi(savedApi) == null) {
        final candidateApi = _normaliseApi(savedApi);
        if (!isRelease || AppIntegrity.isAllowedApiBaseUrl(candidateApi, isRelease: true, isWeb: kIsWeb)) {
          nextApi = candidateApi;
        } else {
          purgedUnsafe = true;
        }
      } else {
        purgedUnsafe = true;
      }
    }
    if (savedWs != null && savedWs.isNotEmpty) {
      if (_validateWs(savedWs) == null) {
        final candidateWs = _normaliseWs(savedWs);
        if (!isRelease || AppIntegrity.isAllowedApiBaseUrl(candidateWs, isRelease: true, isWeb: kIsWeb)) {
          nextWs = candidateWs;
        } else {
          purgedUnsafe = true;
        }
      } else {
        purgedUnsafe = true;
      }
    }
    _apiBase = nextApi;
    _ws = nextWs;
    if (purgedUnsafe) {
      await store.saveServerEndpoints(api: _apiBase, ws: _ws);
    }
  }

  /// True if [raw] targets a loopback/localhost host (which release builds must
  /// never keep persisted as a stale developer override).
  @visibleForTesting
  static bool isStaleLocalhostUrl(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return false;
    final withScheme = trimmed.contains('://') ? trimmed : 'http://$trimmed';
    final uri = Uri.tryParse(withScheme);
    final host = (uri?.host ?? '').toLowerCase();
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '0.0.0.0' ||
        host == '::1' ||
        host == '[::1]';
  }

  /// Applies and persists new endpoints. Returns an error message, or null.
  static Future<String?> save({
    required String apiBaseUrl,
    required String wsUrl,
    @visibleForTesting bool? isReleaseOverride,
  }) async {
    if (!allowsCustomEndpoints) {
      return 'Phiên bản Web chính thức chỉ cho phép kết nối tới máy chủ cùng nguồn an toàn.';
    }
    final apiErr = _validateApi(apiBaseUrl);
    if (apiErr != null) return apiErr;
    final wsErr = _validateWs(wsUrl);
    if (wsErr != null) return wsErr;

    final nextApi = _normaliseApi(apiBaseUrl);
    final nextWs = wsUrl.trim().isEmpty ? suggestWsFrom(nextApi) : _normaliseWs(wsUrl);
    final isRelease = isReleaseOverride ?? kReleaseMode;
    if (isRelease &&
        (!AppIntegrity.isAllowedApiBaseUrl(nextApi, isRelease: true, isWeb: kIsWeb) ||
            !AppIntegrity.isAllowedApiBaseUrl(nextWs, isRelease: true, isWeb: kIsWeb))) {
      return 'Bản phát hành chỉ cho phép kết nối máy chủ HTTPS/WSS công khai.';
    }

    _apiBase = nextApi;
    _ws = nextWs;
    await _store?.saveServerEndpoints(api: _apiBase, ws: _ws);
    return null;
  }

  static Future<void> reset() async {
    _apiBase = _defaultApi;
    _ws = _defaultWs;
    await _store?.saveServerEndpoints(api: _defaultApi, ws: _defaultWs);
  }

  /// Origin (`http(s)://host:port`) for the Socket.IO handshake.
  static String get socketOrigin {
    // NOTE: always parse the *resolved* `wsUrl`, never the raw `_ws` define —
    // for same-origin web builds `_ws` is the literal sentinel "same-origin",
    // which used to make the socket dial `ws://same-origin/` and fail with
    // ERR_NAME_NOT_RESOLVED (no realtime at all on the hosted web build).
    final uri = Uri.tryParse(wsUrl);
    if (uri == null) return _apiBase;
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$port';
  }

  /// Socket.IO mount path (`/rt`).
  static String get socketPath {
    final uri = Uri.tryParse(wsUrl);
    final path = uri?.path ?? '';
    return path.isEmpty ? '/socket.io' : path;
  }

  // ------------------------------------------------------------------ helpers
  static String _normaliseApi(String value) {
    var v = value.trim();
    if (v.isEmpty) return _defaultApi;
    if (!v.startsWith('http://') && !v.startsWith('https://')) v = 'http://$v';
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  static String _normaliseWs(String value) {
    var v = value.trim();
    if (v.isEmpty) return _defaultWs;
    if (!v.startsWith('ws://') && !v.startsWith('wss://')) {
      v = v.startsWith('https://') ? 'wss://${v.substring(8)}' : 'ws://${v.replaceFirst('http://', '')}';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    if (!v.endsWith('/rt')) v = '$v/rt';
    return v;
  }

  static final RegExp _controlOrSpaceRe = RegExp(r'[\x00-\x20\x7F\\]');

  @visibleForTesting
  static String? validateApiForTest(String value) => _validateApi(value);

  @visibleForTesting
  static String? validateWsForTest(String value) => _validateWs(value);

  static String? _validateApi(String value) {
    final v = value.trim();
    if (v.isEmpty) return 'Vui lòng nhập địa chỉ máy chủ (API).';
    if (_controlOrSpaceRe.hasMatch(v)) return 'Địa chỉ API không hợp lệ.';
    final hasExplicitScheme = v.contains('://') || v.contains(':') && !RegExp(r'^[^/:]+:\d+(/.*)?$').hasMatch(v);
    final withScheme = hasExplicitScheme ? v : 'http://$v';
    final uri = Uri.tryParse(withScheme);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return 'Địa chỉ API không hợp lệ.';
    }
    return null;
  }

  static String? _validateWs(String value) {
    final v = value.trim();
    if (v.isEmpty) return null; // derived from API is fine
    if (_controlOrSpaceRe.hasMatch(v)) return 'Địa chỉ WebSocket không hợp lệ.';
    final hasExplicitScheme = v.contains('://') || v.contains(':') && !RegExp(r'^[^/:]+:\d+(/.*)?$').hasMatch(v);
    final withScheme = hasExplicitScheme ? v : 'ws://$v';
    final uri = Uri.tryParse(withScheme);
    if (uri == null ||
        (uri.scheme != 'ws' && uri.scheme != 'wss' && uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return 'Địa chỉ WebSocket không hợp lệ.';
    }
    return null;
  }

  /// Suggests the WS URL matching an API URL (`http://h:8080` → `ws://h:8080/rt`).
  static String suggestWsFrom(String api) {
    final v = _normaliseApi(api);
    final uri = Uri.tryParse(v);
    if (uri == null) return _defaultWs;
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$port/rt';
  }
}
