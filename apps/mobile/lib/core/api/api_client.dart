import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../../features/gift/gift_models.dart' show GiftSendResponse;
import '../config/server_config.dart';
import '../models/models.dart';
import '../state/connectivity_state.dart';
import '../storage/local_store.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'api_metrics.dart';
import 'circuit_breaker.dart';
import 'clock_sync.dart';
import 'request_deduper.dart';
import 'retry_policy.dart';

typedef Json = Map<String, dynamic>;

enum _RefreshOutcome { refreshed, authRejected, transientFailure }

/// The single HTTP gateway to the DNK Radio backend.
///
/// Every screen goes through this class — there is no mock data anywhere in the
/// app. It owns:
///  * bearer auth + transparent refresh-token rotation (single-flight);
///  * clock sync (`/time`);
///  * uniform error translation into [ApiException].
class ApiClient {
  ApiClient({
    String? baseUrl,
    required this.store,
    ClockSync? clock,
    http.Client? httpClient,
  }) : _baseUrl = baseUrl ?? ServerConfig.apiBaseUrl,
       clock = clock ?? ClockSync(),
       _http = httpClient ?? http.Client();

  String _baseUrl;

  /// The backend this client talks to. Setting it also forgets the circuit
  /// breaker's verdict: a failure count is a claim about *one* server, and
  /// carrying it across a host change would refuse requests to a healthy
  /// backend. The server-settings sheet mutates this live, and it is the last
  /// thing a user can reach for when the app looks dead — so it must not be
  /// answered by an already-open circuit.
  String get baseUrl => _baseUrl;
  set baseUrl(String value) {
    if (value == _baseUrl) return;
    _baseUrl = value;
    _breaker.reset();
  }

  final LocalStore store;
  final ClockSync clock;
  final http.Client _http;

  String? _access;
  String? _refresh;
  String? _pendingTurnstileToken;
  int _sessionEpoch = 0;
  Future<_RefreshOutcome>? _refreshInFlight;

  // ------------------------------------------------------- resilience layers
  //
  // These wrap `_sendOnce` (one real HTTP round-trip). The signature of `_send`
  // is deliberately unchanged: ~98 call sites and every public API method depend
  // on it, so this upgrade has to be invisible to them.
  final RequestDeduper _deduper = RequestDeduper();
  final CircuitBreaker _breaker = CircuitBreaker(
    failureThreshold: ApiConfig.breakerThreshold,
    cooldown: ApiConfig.breakerCooldown,
  );

  /// Local-only telemetry (never leaves the device). Public so a debug overlay
  /// can read `api.metrics.snapshot()`.
  final ApiMetrics metrics = ApiMetrics(enabled: ApiConfig.metricsEnabled);

  /// Optional offline tracker, wired from `main.dart`; stays `null` in tests.
  ConnectivityState? connectivity;

  /// Called when the session can no longer be recovered (refresh failed).
  void Function()? onAuthLost;

  /// Called whenever token refresh rotates the access token so realtime sockets stay synced.
  void Function(String accessToken)? onTokenRefreshed;

  /// Machine code from the most recent terminal auth failure (e.g. `SESSION_REPLACED`).
  String? lastAuthFailureCode;

  String? get accessToken => _access;
  String? get refreshToken => _refresh;
  bool get hasSession => (_access ?? '').isNotEmpty;

  void applySession({
    String? accessToken,
    String? refreshToken,
    bool bumpEpoch = true,
  }) {
    if (bumpEpoch) {
      _sessionEpoch++;
      _refreshInFlight = null;
      lastAuthFailureCode = null;
    }
    if (accessToken != null) _access = accessToken;
    if (refreshToken != null) _refresh = refreshToken;
  }

  void clearSession() {
    _sessionEpoch++;
    _refreshInFlight = null;
    _access = null;
    _refresh = null;
    lastAuthFailureCode = null;
    clock.reset();
  }

  // ------------------------------------------------------------------ internals
  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$base$path');
    if (query == null || query.isEmpty) return uri;
    final q = <String, String>{};
    query.forEach((k, v) {
      if (v == null) return;
      q[k] = '$v';
    });
    return uri.replace(queryParameters: {...uri.queryParameters, ...q});
  }

  static String get clientPlatformTag {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => 'desktop',
    };
  }

  Map<String, String> _headers({bool auth = true, Map<String, String>? extra}) {
    final h = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json; charset=utf-8',
      'X-App-Version': AppConfig.version,
      'X-Device-Id': store.deviceId,
      'X-Client-Platform': clientPlatformTag,
    };
    if (auth && (_access ?? '').isNotEmpty) {
      h['Authorization'] = 'Bearer $_access';
    }
    if (extra != null) h.addAll(extra);
    return h;
  }

  /// One logical request: dedupe → circuit breaker → retry → metrics.
  ///
  /// Pipeline order is not arbitrary:
  ///  1. **dedupe** — the cheapest win; stops duplicate in-flight work before it
  ///     consumes a breaker slot or a retry budget;
  ///  2. **breaker** — fail fast when the server is known-down, otherwise the
  ///     retry loop would multiply timeouts during an outage;
  ///  3. **retry** — bounded, jittered, idempotent-only;
  ///  4. **metrics** — records the final outcome of the logical request.
  ///
  /// The signature is unchanged from the original `_send` on purpose: every
  /// public API method in this 1400-line client calls it, and they must not need
  /// to know that this layer exists.
  Future<dynamic> _send(
    String method,
    String path, {
    Json? body,
    Map<String, dynamic>? query,
    bool auth = true,
    Map<String, String>? headers,
    bool retryOnAuth = true,
  }) async {
    // Escape hatch: reproduce the exact pre-resilience behaviour for bisecting.
    if (!ApiConfig.resilienceEnabled) {
      return _sendOnce(
        method,
        path,
        body: body,
        query: query,
        auth: auth,
        headers: headers,
        retryOnAuth: retryOnAuth,
      );
    }

    Future<dynamic> attempt() => _sendWithRetry(
      method,
      path,
      body: body,
      query: query,
      auth: auth,
      headers: headers,
      retryOnAuth: retryOnAuth,
    );

    // Only read-only requests (`GET`/`HEAD`) are coalesced in the deduper.
    // `PUT`/`DELETE` carry side effects / request bodies and must never be
    // collapsed by URL alone.
    final upper = method.toUpperCase();
    if (upper == 'GET' || upper == 'HEAD') {
      return _deduper.run<dynamic>(
        RequestDeduper.keyFor(upper, path, query),
        attempt,
      );
    }
    return attempt();
  }

  /// Bounded retry loop around [_sendOnce].
  Future<dynamic> _sendWithRetry(
    String method,
    String path, {
    Json? body,
    Map<String, dynamic>? query,
    bool auth = true,
    Map<String, String>? headers,
    bool retryOnAuth = true,
  }) async {
    final policy = RetryPolicy.custom(
      maxAttempts: ApiConfig.maxAttempts,
    ).forMethod(method);
    final endpoint = _endpointTemplate(path);
    final stopwatch = Stopwatch()..start();
    var retryCount = 0;

    // Ask the breaker ONCE per logical request, not once per attempt.
    //
    // The distinction is the whole bug. `allowsRequest` consumes the half-open
    // trial, and the loop below used to call it on every iteration, so a single
    // `GET` that retried three times cast three votes about the server's health.
    // Two failed boot requests (`/config` and `/health`, each 3 attempts) were
    // therefore enough to open a 5-failure circuit *before the user had typed
    // anything* — and every later call, including the login the user was about
    // to submit, failed instantly with "Máy chủ đang tạm thời gián đoạn" while
    // the server was answering 200. That is the banner this fixes.
    if (!_breaker.allowsRequest) {
      final open = CircuitOpenException(retryAfter: _breaker.retryAfter);
      metrics.record(
        method: method,
        endpoint: endpoint,
        latency: stopwatch.elapsed,
        ok: false,
        retryCount: 0,
      );
      throw ApiException(code: 'SERVICE_UNAVAILABLE', message: open.friendly);
    }

    for (var attempt = 0; ; attempt++) {
      try {
        final result = await _sendOnce(
          method,
          path,
          body: body,
          query: query,
          auth: auth,
          headers: headers,
          retryOnAuth: retryOnAuth,
        );
        _breaker.recordSuccess();
        connectivity?.markOnline();
        metrics.record(
          method: method,
          endpoint: endpoint,
          latency: stopwatch.elapsed,
          ok: true,
          retryCount: retryCount,
        );
        return result;
      } catch (e) {
        final error = e is ApiException ? e : ApiException.network();

        // A 401 after a failed refresh is final. Retrying here would create the
        // infinite `401 → refresh → 401` loop this layer must never introduce.
        if (error.isUnauthorized) {
          metrics.record(
            method: method,
            endpoint: endpoint,
            latency: stopwatch.elapsed,
            ok: false,
            retryCount: retryCount,
          );
          rethrow;
        }

        final canRetry =
            policy.classifyError(error) == RetryDecision.retry &&
            policy.canRetryAfter(attempt);

        // The breaker hears about the request exactly once: after its last
        // attempt, or as soon as the failure is final. Voting mid-retry would
        // let one flaky request with three attempts look like three dead ones.
        if (!canRetry) {
          // Only genuine server-health failures move the breaker. A 400/403/404
          // means the server answered fine — a buggy screen firing 400s must not
          // be able to trip the breaker and take the whole app offline.
          if (_isServerHealthFailure(error)) {
            _breaker.recordFailure();
            if (error.isNetwork) connectivity?.markOffline();
          } else {
            _breaker.recordSuccess();
          }
          metrics.record(
            method: method,
            endpoint: endpoint,
            latency: stopwatch.elapsed,
            ok: false,
            retryCount: retryCount,
          );
          throw error;
        }

        retryCount++;
        metrics.recordRetry();
        await Future<void>.delayed(
          policy.delayFor(attempt, retryAfter: error.retryAfter),
        );
      }
    }
  }

  /// Test seam for the circuit-breaker classification rule.
  ///
  /// Exposed because the rule itself is the bug surface: a 429 counted as a
  /// health failure took the whole app offline on a device that merely scrolled
  /// fast, and a regression there is invisible until a real user hits it.
  @visibleForTesting
  static bool isServerHealthFailureForTest(ApiException error) =>
      _isServerHealthFailure(error);

  /// True for failures that indicate the *server* is unhealthy.
  static bool _isServerHealthFailure(ApiException error) {
    if (error.isNetwork) return true;
    final status = error.statusCode;
    if (status == 0) return true; // non-HTTP failure: treat as transport
    // 429 is NOT a health failure. It means "the server is up and is pacing you",
    // which is the opposite of unhealthy. Counting it here let a burst of feed
    // reads trip the circuit breaker and take the whole app offline for everyone
    // on that device — the rate limiter punished the user twice.
    return status >= 500 || status == 408;
  }

  /// Collapses concrete resource ids into `:id` so metrics bucket by *route*
  /// instead of by object (`GET /api/v1/rooms/:id/music`, not one bucket per
  /// room). Display-only — never used for routing.
  static String _endpointTemplate(String path) {
    final segments = path.split('/');
    for (var i = 0; i < segments.length; i++) {
      if (_looksLikeId(segments[i])) segments[i] = ':id';
    }
    return segments.join('/');
  }

  static bool _looksLikeId(String segment) {
    if (segment.isEmpty) return false;
    if (int.tryParse(segment) != null) return true;
    if (segment.length < 8) return false;
    return RegExp(r'^[0-9a-zA-Z_-]+$').hasMatch(segment);
  }

  /// One real HTTP round-trip plus the existing single-flight token refresh.
  Future<dynamic> _sendOnce(
    String method,
    String path, {
    Json? body,
    Map<String, dynamic>? query,
    bool auth = true,
    Map<String, String>? headers,
    bool retryOnAuth = true,
  }) async {
    final requestEpoch = _sessionEpoch;
    final hadSession = (_access ?? '').isNotEmpty || (_refresh ?? '').isNotEmpty;
    final uri = _uri(path, query);
    http.Response res;
    try {
      final encoded = body == null ? null : jsonEncode(body);
      final baseTimeout = ApiConfig.requestTimeout;
      final timeout =
          path == '/api/v1/media' && baseTimeout < const Duration(seconds: 60)
          ? const Duration(seconds: 60)
          : baseTimeout;
      switch (method.toUpperCase()) {
        case 'GET':
          res = await _http
              .get(uri, headers: _headers(auth: auth, extra: headers))
              .timeout(timeout);
          break;
        case 'POST':
          res = await _http
              .post(
                uri,
                headers: _headers(auth: auth, extra: headers),
                body: encoded,
              )
              .timeout(timeout);
          break;
        case 'PUT':
          res = await _http
              .put(
                uri,
                headers: _headers(auth: auth, extra: headers),
                body: encoded,
              )
              .timeout(timeout);
          break;
        case 'PATCH':
          res = await _http
              .patch(
                uri,
                headers: _headers(auth: auth, extra: headers),
                body: encoded,
              )
              .timeout(timeout);
          break;
        case 'DELETE':
          res = await _http
              .delete(
                uri,
                headers: _headers(auth: auth, extra: headers),
                body: encoded,
              )
              .timeout(timeout);
          break;
        default:
          throw ApiException(
            code: 'INTERNAL',
            message: 'Unsupported method $method',
          );
      }
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.network();
    }

    var shouldNotifyAuthLost = true;
    if (res.statusCode == 401 &&
        auth &&
        retryOnAuth &&
        requestEpoch == _sessionEpoch &&
        (_refresh ?? '').isNotEmpty) {
      final outcome = await _tryRefresh(requestEpoch);
      if (outcome == _RefreshOutcome.refreshed && requestEpoch == _sessionEpoch) {
        // Re-enters `_sendOnce`, NOT `_send`: the auth retry must not consume
        // another breaker slot or a fresh retry budget.
        return _sendOnce(
          method,
          path,
          body: body,
          query: query,
          auth: auth,
          headers: headers,
          retryOnAuth: false,
        );
      }
      if (outcome == _RefreshOutcome.transientFailure) {
        // Transient network / 5xx error during refresh or session already
        // rotated/cleared elsewhere: do NOT wipe a valid user session.
        shouldNotifyAuthLost = false;
      }
    }

    final text = res.body;
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (text.isEmpty) return null;
      try {
        return jsonDecode(text);
      } catch (_) {
        return null;
      }
    }
    final err = ApiException.fromHttp(res.statusCode, text);
    if (err.isUnauthorized && err.code == 'SESSION_REPLACED') {
      lastAuthFailureCode = err.code;
    }
    // Carry the server's own backoff hint through to the retry loop.
    err.retryAfter = RetryPolicy.parseRetryAfter(res.headers['retry-after']);
    if (err.isUnauthorized &&
        auth &&
        hadSession &&
        shouldNotifyAuthLost &&
        requestEpoch == _sessionEpoch) {
      onAuthLost?.call();
    }
    throw err;
  }

  /// Actively attempts to refresh the access token (e.g. when Socket.IO reports
  /// an expired JWT handshake). Returns `true` when a valid access token is now
  /// held; notifies [onAuthLost] if the refresh token was explicitly rejected.
  Future<bool> refreshAccessTokenNow() async {
    final epoch = _sessionEpoch;
    final outcome = await _tryRefresh(epoch);
    if (outcome == _RefreshOutcome.refreshed) return true;
    if (outcome == _RefreshOutcome.authRejected && epoch == _sessionEpoch) {
      onAuthLost?.call();
    }
    return false;
  }

  Future<_RefreshOutcome> _tryRefresh(int epoch) {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;
    final created = _doRefresh(epoch);
    _refreshInFlight = created;
    created.whenComplete(() {
      if (identical(_refreshInFlight, created)) {
        _refreshInFlight = null;
      }
    });
    return created;
  }

  static String? _jwtSub(String? token) {
    if (token == null || token.isEmpty) return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final jsonStr = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return null;
      final sub = decoded['sub'];
      return sub is String && sub.isNotEmpty ? sub : null;
    } catch (_) {
      return null;
    }
  }

  Future<_RefreshOutcome> _doRefresh(int epoch) async {
    final tokenToUse = _refresh;
    if (tokenToUse == null || tokenToUse.isEmpty || epoch != _sessionEpoch) {
      return _RefreshOutcome.transientFailure;
    }
    // Cross-tab Web sync: another tab in the same origin may have already rotated
    // the refresh token in localStorage. Adopt the newer tokens without calling
    // `/auth/refresh` with the stale rotated token (which would trigger reuse revocation).
    try {
      final storedRefresh = store.refreshToken;
      final storedAccess = store.accessToken;
      final storedSub = _jwtSub(storedAccess);
      final currentSub = _jwtSub(_access);
      if (storedRefresh != null &&
          storedRefresh.isNotEmpty &&
          storedRefresh != tokenToUse &&
          storedAccess != null &&
          storedAccess.isNotEmpty &&
          storedSub != null &&
          storedSub == currentSub) {
        applySession(
          accessToken: storedAccess,
          refreshToken: storedRefresh,
          bumpEpoch: false,
        );
        if (epoch == _sessionEpoch) {
          onTokenRefreshed?.call(storedAccess);
          return _RefreshOutcome.refreshed;
        }
        return _RefreshOutcome.transientFailure;
      }
    } catch (_) {}
    try {
      final res = await _send(
        'POST',
        '/api/v1/auth/refresh',
        body: {'refreshToken': tokenToUse},
        auth: false,
        retryOnAuth: false,
      );
      if (epoch != _sessionEpoch) {
        // Session was cleared or replaced by another login while refresh was in
        // flight — drop the stale tokens instead of resurrecting the old user.
        return _RefreshOutcome.transientFailure;
      }
      if (res is Map && res['accessToken'] is String) {
        final nextAccess = res['accessToken'] as String;
        final nextRefresh = res['refreshToken'] as String? ?? tokenToUse;
        applySession(
          accessToken: nextAccess,
          refreshToken: nextRefresh,
          bumpEpoch: false,
        );
        await store.saveSession(accessToken: nextAccess, refreshToken: nextRefresh);
        if (epoch == _sessionEpoch) {
          onTokenRefreshed?.call(nextAccess);
          return _RefreshOutcome.refreshed;
        }
        return _RefreshOutcome.transientFailure;
      }
      return _RefreshOutcome.authRejected;
    } on ApiException catch (e) {
      if (e.code == 'SESSION_REPLACED') {
        lastAuthFailureCode = e.code;
      }
      if (e.isUnauthorized || e.statusCode == 403 || e.statusCode == 400) {
        return _RefreshOutcome.authRejected;
      }
      return _RefreshOutcome.transientFailure;
    } catch (_) {
      return _RefreshOutcome.transientFailure;
    }
  }

  Map<String, dynamic> _asJson(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.map((k, val) => MapEntry('$k', val));
    return <String, dynamic>{};
  }

  /// Public escape hatch for endpoints whose payload is only inspected in one
  /// screen (keeps the client surface small).
  Future<Json> raw(
    String method,
    String path, {
    Json? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    final r = await _send(method, path, body: body, query: query, auth: auth);
    return _asJson(r);
  }

  // =========================================================== room music (v3.5.0)
  //
  // The DJ uploads one track per room; everybody else plays it from the returned
  // URL, synchronised on `startedAtMs` (see `features/live/live_music_controller.dart`).
  // All four calls return `{ track: <state|null> }` and are parsed by the caller
  // with `RoomMusicState.tryParse`, so a shape change degrades to "no music"
  // instead of throwing inside a build.

  Future<Json> getRoomMusic(String roomId) async =>
      _asJson(await _send('GET', '/api/v1/rooms/$roomId/music'));

  Future<Json> setRoomMusic(
    String roomId, {
    required String mediaUrl,
    String? title,
    int? durationMs,
  }) async =>
      _asJson(await _send('POST', '/api/v1/rooms/$roomId/music', body: {
        'mediaUrl': mediaUrl,
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        if (durationMs != null && durationMs >= 0) 'durationMs': durationMs,
      }));

  Future<Json> controlRoomMusic(
    String roomId, {
    required String action,
    int? positionMs,
    double? volume,
  }) async =>
      _asJson(await _send('PATCH', '/api/v1/rooms/$roomId/music', body: {
        'action': action,
        'positionMs': ?positionMs,
        'volume': ?volume,
      }));

  Future<Json> stopRoomMusic(String roomId) async =>
      _asJson(await _send('DELETE', '/api/v1/rooms/$roomId/music'));

  // =========================================================== system
  Future<Json> health({bool auth = false}) async =>
      _asJson(await _send('GET', '/api/v1/health', auth: auth));

  /// Syncs [clock] with the server. Safe to call repeatedly.
  Future<int> syncTime() async {
    final sent = DateTime.now().millisecondsSinceEpoch;
    try {
      final r = _asJson(await _send('GET', '/api/v1/time', auth: false));
      final serverMs = (r['serverTimeMs'] as num?)?.toInt();
      if (serverMs != null) {
        clock.applyWithRtt(serverMs, sent);
        return clock.offsetMs;
      }
    } catch (_) {
      // offline is fine — keep the previous offset
    }
    return clock.offsetMs;
  }

  Future<Json> appConfig({bool auth = false}) async =>
      _asJson(await _send('GET', '/api/v1/config', auth: auth));

  Future<Json> disclaimer() async =>
      _asJson(await _send('GET', '/api/v1/legal/disclaimer', auth: false));

  // =========================================================== auth
  Future<AuthResult> loginWithGoogle({
    required String idToken,
    required String platform,
    String? appVersion,
  }) async {
    _breaker.reset();
    final r = await _send(
      'POST',
      '/api/v1/auth/google',
      auth: false,
      body: {
        'idToken': idToken,
        'deviceId': store.deviceId,
        'fingerprint': store.deviceId,
        'platform': platform,
        'appVersion': appVersion ?? AppConfig.version,
      },
    );
    return AuthResult.fromJson(_asJson(r));
  }

  Future<AuthResult> devLogin({
    required String email,
    String? displayName,
    String platform = 'android',
  }) async {
    final r = await _send(
      'POST',
      '/api/v1/auth/dev-login',
      auth: false,
      body: {
        'email': email,
        'displayName': ?displayName,
        'deviceId': store.deviceId,
        'fingerprint': store.deviceId,
        'platform': platform,
      },
    );
    return AuthResult.fromJson(_asJson(r));
  }

  /// Stages a single-use Cloudflare Turnstile token consumed by the next
  /// `registerWithPassword` or `loginWithPassword` call (and immediately wiped).
  void stageTurnstileToken(String? token) {
    final clean = (token ?? '').trim();
    _pendingTurnstileToken = clean.isEmpty ? null : clean;
  }

  String? _consumeTurnstileToken() {
    final tok = _pendingTurnstileToken;
    _pendingTurnstileToken = null;
    return tok;
  }

  /// Public auth security configuration (e.g. Cloudflare Turnstile enablement
  /// and public site key — zero secrets). Gracefully falls back when absent.
  Future<Json> authSecurityConfig() async {
    _breaker.reset();
    final r = await _send(
      'GET',
      '/api/v1/auth/security-config',
      auth: false,
      retryOnAuth: false,
    );
    return _asJson(r);
  }

  /// Public email + password registration (works without a Google Cloud project).
  Future<AuthResult> registerWithPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    _breaker.reset();
    final turnstile = _consumeTurnstileToken();
    final r = await _send(
      'POST',
      '/api/v1/auth/register',
      auth: false,
      body: {
        'email': email,
        'password': password,
        if (displayName != null && displayName.trim().isNotEmpty)
          'displayName': displayName.trim(),
        if (turnstile != null && turnstile.isNotEmpty)
          'cfTurnstileToken': turnstile,
        'deviceId': store.deviceId,
        'fingerprint': store.deviceId,
        'platform': platformName,
      },
    );
    return AuthResult.fromJson(_asJson(r));
  }

  /// One sign-in form for email or username + password.
  Future<AuthResult> loginWithPassword({
    required String identifier,
    required String password,
  }) async {
    _breaker.reset();
    final turnstile = _consumeTurnstileToken();
    final r = await _send(
      'POST',
      '/api/v1/auth/login',
      auth: false,
      body: {
        'identifier': identifier,
        'password': password,
        if (turnstile != null && turnstile.isNotEmpty)
          'cfTurnstileToken': turnstile,
        'deviceId': store.deviceId,
        'fingerprint': store.deviceId,
        'platform': platformName,
      },
    );
    return AuthResult.fromJson(_asJson(r));
  }

  /// `web` | `android` | `ios` — resolved without importing dart:io.
  static String get platformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'android';
    }
  }

  /// Change the caller's own password (works for any account that has one).
  Future<void> changeOwnPassword({
    required String currentPassword,
    required String newPassword,
  }) => _send(
    'POST',
    '/api/v1/auth/password',
    body: {'currentPassword': currentPassword, 'newPassword': newPassword},
  );

  Future<void> logout() async {
    final refreshToRevoke = _refresh;
    try {
      await _send(
        'POST',
        '/api/v1/auth/logout',
        body: {'refreshToken': refreshToRevoke},
        retryOnAuth: false,
      ).timeout(const Duration(seconds: 4));
    } catch (_) {
      // Best-effort server revoke; always wipe local session below even when offline.
    } finally {
      clearSession();
      try {
        await store.clearSession();
      } catch (_) {
        // Storage failures on restricted web browsers must never block logout.
      }
    }
  }

  Future<User> me() async =>
      User.fromJson(_asJson(await _send('GET', '/api/v1/auth/me')));

  // =========================================================== users
  Future<User> myProfile() async =>
      User.fromJson(_asJson(await _send('GET', '/api/v1/users/me')));

  Future<User> updateProfile({
    String? displayName,
    String? username,
    String? bio,
    String? avatarUrl,
    String? coverUrl,
  }) async {
    final body = <String, dynamic>{};
    if (displayName != null) body['displayName'] = displayName;
    if (username != null) body['username'] = username;
    if (bio != null) body['bio'] = bio;
    if (avatarUrl != null) body['avatarUrl'] = avatarUrl;
    if (coverUrl != null) body['coverUrl'] = coverUrl;
    return User.fromJson(
      _asJson(await _send('PATCH', '/api/v1/users/me', body: body)),
    );
  }

  Future<List<User>> searchUsers(String q, {int limit = 20}) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/users/search',
        query: {'q': q, 'limit': limit},
      ),
    );
    return _list(r, 'items').map((e) => User.fromJson(_asJson(e))).toList();
  }

  Future<UserProfileView> userProfile(String id) async =>
      UserProfileView.fromJson(
        _asJson(await _send('GET', '/api/v1/users/$id')),
      );

  Future<bool> follow(String id) async {
    final r = _asJson(await _send('POST', '/api/v1/users/$id/follow'));
    final value = r['isFollowing'] ?? r['following'];
    // A 2xx POST means “now following” even if the server omits the flag.
    return value == null || value == true;
  }

  Future<bool> unfollow(String id) async {
    final r = _asJson(await _send('DELETE', '/api/v1/users/$id/follow'));
    final value = r['isFollowing'] ?? r['following'];
    return value == null || value == false;
  }

  Future<Paged<Post>> userPosts(
    String id, {
    String? cursor,
    int limit = 20,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/users/$id/posts',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => Post.fromJson(m));
  }

  Future<List<User>> followers(String id) async {
    final raw = await _send('GET', '/api/v1/users/$id/followers');
    return _userList(raw);
  }

  Future<List<User>> following(String id) async {
    final raw = await _send('GET', '/api/v1/users/$id/following');
    return _userList(raw);
  }

  /// Followed DJs who are live right now.
  ///
  /// The backend may return `[{ user, roomId, roomTitle, coverUrl }]` or an
  /// equivalent shape with a nested `room` summary, so the parsing is tolerant.
  Future<List<LiveFollow>> followingLive() async {
    final raw = await _send('GET', '/api/v1/users/following/live');
    return [
      for (final entry in _listFrom(raw)) _liveFollowFrom(_asJson(entry)),
    ];
  }

  Future<List<User>> blockedUsers() async {
    final raw = await _send('GET', '/api/v1/blocks');
    return _userList(raw);
  }

  Future<void> block(String userId) => _send('POST', '/api/v1/blocks/$userId');
  Future<void> unblock(String userId) =>
      _send('DELETE', '/api/v1/blocks/$userId');

  // =========================================================== rooms
  Future<Paged<Room>> rooms({
    String? cursor,
    int limit = 20,
    String? q,
    String? topic,
    String? sort,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/rooms',
        auth: true,
        query: {
          'cursor': ?cursor,
          'limit': limit,
          'q': ?q,
          'topic': ?topic,
          'sort': ?sort,
        },
      ),
    );
    return Paged.fromJson(r, (m) => Room.fromJson(m));
  }

  /// Appoints [userId] as a room manager (max 3 per room, DJ-only).
  /// Returns the updated manager ID list, or `null` when the server returns 404.
  Future<List<String>?> appointRoomManager(String roomId, String userId) async {
    try {
      final r = _asJson(
        await _send('POST', '/api/v1/rooms/$roomId/managers/$userId'),
      );
      final ids = r['managerIds'];
      if (ids is List) return ids.map((e) => '$e').toList(growable: false);
      return const <String>[];
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') return null;
      rethrow;
    }
  }

  /// Removes [userId] from room managers (DJ-only).
  /// Returns the updated manager ID list, or `null` when the server returns 404.
  Future<List<String>?> removeRoomManager(String roomId, String userId) async {
    try {
      final r = _asJson(
        await _send('DELETE', '/api/v1/rooms/$roomId/managers/$userId'),
      );
      final ids = r['managerIds'];
      if (ids is List) return ids.map((e) => '$e').toList(growable: false);
      return const <String>[];
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') return null;
      rethrow;
    }
  }

  /// Public upcoming scheduled shows for the Home "Sắp lên sóng" rail.
  /// Degrades cleanly to an empty list on 404.
  Future<List<Json>> upcomingSchedules({int limit = 12}) async {
    try {
      final r = _asJson(
        await _send(
          'GET',
          '/api/v1/rooms/schedule/upcoming',
          query: {'limit': limit},
        ),
      );
      return _list(r, 'items').map(_asJson).toList();
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') return const <Json>[];
      rethrow;
    }
  }

  /// Toggles "Nhắc tôi" reminder subscription on a scheduled show.
  Future<({bool subscribed, int subscriberCount})> toggleScheduleReminder(
    String scheduleId,
  ) async {
    final r = _asJson(
      await _send('POST', '/api/v1/rooms/schedule/$scheduleId/remind'),
    );
    return (
      subscribed: r['subscribed'] == true,
      subscriberCount: (r['subscriberCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Top DJs ranked by gifts received (`day` | `week` | `month`).
  /// Degrades cleanly to an empty list on 404.
  Future<List<RankingUserEntry>> djRankings({
    String period = 'week',
    int limit = 30,
  }) async {
    try {
      final r = _asJson(
        await _send(
          'GET',
          '/api/v1/rankings/djs',
          query: {'period': period, 'limit': limit},
        ),
      );
      final items = _list(r, 'items');
      return <RankingUserEntry>[
        for (var i = 0; i < items.length; i++)
          RankingUserEntry.fromJson(_asJson(items[i]), fallbackRank: i + 1),
      ];
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        return const <RankingUserEntry>[];
      }
      rethrow;
    }
  }

  /// Top fans ranked by gifts sent (`day` | `week` | `month`).
  /// Degrades cleanly to an empty list on 404.
  Future<List<RankingUserEntry>> fanRankings({
    String period = 'week',
    int limit = 30,
  }) async {
    try {
      final r = _asJson(
        await _send(
          'GET',
          '/api/v1/rankings/fans',
          query: {'period': period, 'limit': limit},
        ),
      );
      final items = _list(r, 'items');
      return <RankingUserEntry>[
        for (var i = 0; i < items.length; i++)
          RankingUserEntry.fromJson(_asJson(items[i]), fallbackRank: i + 1),
      ];
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        return const <RankingUserEntry>[];
      }
      rethrow;
    }
  }

  /// Top fans of a specific DJ (`GET /api/v1/users/:id/top-fans`).
  /// Degrades cleanly to an empty list on 404.
  Future<List<RankingUserEntry>> userTopFans(
    String userId, {
    int limit = 20,
  }) async {
    try {
      final r = _asJson(
        await _send(
          'GET',
          '/api/v1/users/$userId/top-fans',
          query: {'limit': limit},
        ),
      );
      final items = _list(r, 'items');
      return <RankingUserEntry>[
        for (var i = 0; i < items.length; i++)
          RankingUserEntry.fromJson(_asJson(items[i]), fallbackRank: i + 1),
      ];
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        return const <RankingUserEntry>[];
      }
      rethrow;
    }
  }

  Future<List<LeaderboardEntry>> leaderboard({
    String period = 'live',
    int limit = 20,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/rooms/leaderboard',
        auth: true,
        query: {'period': period, 'limit': limit},
      ),
    );
    return _list(
      r,
      'items',
    ).map((e) => LeaderboardEntry.fromJson(_asJson(e))).toList();
  }

  Future<Room> createRoom({
    required String title,
    String? topic,
    String? coverUrl,
    int? maxListeners,
    int? guestSeatCount,
    String? audioMode,
  }) async {
    final r = await _send(
      'POST',
      '/api/v1/rooms',
      body: {
        'title': title,
        'topic': ?topic,
        'coverUrl': ?coverUrl,
        'maxListeners': ?maxListeners,
        'guestSeatCount': ?guestSeatCount,
        'audioMode': ?audioMode,
      },
    );
    return Room.fromJson(_asJson(r));
  }

  Future<Room> room(String id) async =>
      Room.fromJson(_asJson(await _send('GET', '/api/v1/rooms/$id')));

  Future<RoomJoin> joinRoom(String id) async =>
      RoomJoin.fromJson(_asJson(await _send('POST', '/api/v1/rooms/$id/join')));

  Future<void> leaveRoom(String id) => _send('POST', '/api/v1/rooms/$id/leave');

  Future<void> endRoom(String id, {String? reason}) =>
      _send('POST', '/api/v1/rooms/$id/end', body: {'reason': ?reason});

  Future<void> kickFromRoom(
    String id, {
    required String userId,
    bool ban = false,
    String? reason,
  }) => _send(
    'POST',
    '/api/v1/rooms/$id/kick',
    body: {'userId': userId, 'ban': ban, 'reason': ?reason},
  );

  Future<void> muteUserInRoom(
    String id, {
    required String userId,
    required bool muted,
  }) => _send(
    'POST',
    '/api/v1/rooms/$id/mute-user',
    body: {'userId': userId, 'muted': muted},
  );

  Future<Paged<ChatMessage>> roomMessages(
    String id, {
    String? cursor,
    int limit = 50,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/rooms/$id/messages',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => ChatMessage.fromJson(m));
  }

  Future<Json> sendHearts(String roomId, int count) async => _asJson(
    await _send('POST', '/api/v1/rooms/$roomId/hearts', body: {'count': count}),
  );

  Future<List<User>> roomViewers(String id) async {
    final r = _asJson(await _send('GET', '/api/v1/rooms/$id/viewers'));
    return _list(r, 'items').map((e) => User.fromJson(_asJson(e))).toList();
  }

  // =========================================================== seats
  Future<Seat> requestSeat(String roomId, int index) async {
    final r = _asJson(
      await _send('POST', '/api/v1/rooms/$roomId/seats/$index/request'),
    );
    return Seat.fromJson(_asJson(r['seat']));
  }

  Future<void> inviteSeat(String roomId, int index, String userId) => _send(
    'POST',
    '/api/v1/rooms/$roomId/seats/$index/invite',
    body: {'userId': userId},
  );

  Future<List<Seat>> acceptSeat(
    String roomId,
    int index, {
    String? userId,
  }) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/rooms/$roomId/seats/$index/accept',
        body: {'userId': ?userId},
      ),
    );
    return Seat.listFrom(r['seats']);
  }

  Future<List<Seat>> leaveSeat(String roomId, int index) async {
    final r = _asJson(
      await _send('POST', '/api/v1/rooms/$roomId/seats/$index/leave'),
    );
    return Seat.listFrom(r['seats']);
  }

  Future<List<Seat>> removeFromSeat(String roomId, int index) async {
    final r = _asJson(
      await _send('POST', '/api/v1/rooms/$roomId/seats/$index/remove'),
    );
    return Seat.listFrom(r['seats']);
  }

  Future<Seat> setSeatMic(String roomId, int index, bool muted) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/rooms/$roomId/seats/$index/mic',
        body: {'muted': muted},
      ),
    );
    return Seat.fromJson(_asJson(r['seat']));
  }

  Future<List<Seat>> setSeatLock(String roomId, int index, bool locked) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/rooms/$roomId/seats/$index/lock',
        body: {'locked': locked},
      ),
    );
    return Seat.listFrom(r['seats']);
  }

  Future<List<Seat>> setSeatHostMute(String roomId, int index, bool muted) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/rooms/$roomId/seats/$index/host-mute',
        body: {'muted': muted},
      ),
    );
    return Seat.listFrom(r['seats']);
  }

  Future<void> heartbeatSeat(String roomId, int index) =>
      _send('POST', '/api/v1/rooms/$roomId/seats/$index/heartbeat');

  // =========================================================== gifts
  Future<List<GiftDef>> giftCatalog() async {
    final r = _asJson(await _send('GET', '/api/v1/gifts', auth: true));
    return _list(r, 'items').map((e) => GiftDef.fromJson(_asJson(e))).toList();
  }

  /// ICE servers (STUN + TURN) issued by the server.
  ///
  /// TURN credentials rotate server-side, so the APK never embeds them.
  /// Returns an empty list when the server has no provider configured or the
  /// request fails — the audio engine then falls back to its built-in STUN.
  Future<List<Map<String, dynamic>>> iceServers() async {
    try {
      final r = await raw('GET', '/api/v1/rtc/ice');
      final list = r['iceServers'];
      if (list is! List) return const <Map<String, dynamic>>[];
      return list
          .whereType<Map>()
          .map((item) => item.map((k, v) => MapEntry('$k', v)))
          .where((item) => item['urls'] != null)
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  /// Fetches a short-lived, audio-only LiveKit Cloud SFU token for [roomId].
  /// Returns `null` when LiveKit is unavailable or the request fails so the
  /// controller can fall back to the built-in WebRTC mesh cleanly.
  Future<LiveKitTokenInfo?> livekitToken(String roomId) async {
    try {
      final r = await raw('POST', '/api/v1/rtc/livekit/token', body: {'roomId': roomId});
      final url = '${r['url'] ?? ''}'.trim();
      final token = '${r['token'] ?? ''}'.trim();
      if (url.isEmpty || token.isEmpty) return null;
      return LiveKitTokenInfo(
        url: url,
        token: token,
        canPublish: r['canPublish'] == true,
        expiresInSec: (r['expiresInSec'] as num?)?.toInt() ?? 900,
      );
    } catch (_) {
      return null;
    }
  }

  /// `POST /api/v1/gifts/send` (v7.3). Server de-dupes by [clientRequestId].
  Future<GiftSendResponse> sendGiftV73({
    required String roomId,
    required String receiverId,
    required String giftId,
    required int quantity,
    required String clientRequestId,
  }) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/gifts/send',
        body: {
          'roomId': roomId,
          'receiverId': receiverId,
          'giftId': giftId,
          'quantity': quantity,
          'clientRequestId': clientRequestId,
        },
        headers: {'Idempotency-Key': clientRequestId},
      ),
    );
    return GiftSendResponse.fromJson(r);
  }
  // =========================================================== wallet
  Future<WalletInfo> wallet() async =>
      WalletInfo.fromJson(_asJson(await _send('GET', '/api/v1/wallet')));

  Future<Paged<Transaction>> transactions({
    String? cursor,
    int limit = 20,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/wallet/transactions',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => Transaction.fromJson(m));
  }

  Future<List<TopupPackage>> topupPackages() async {
    final r = _asJson(await _send('GET', '/api/v1/wallet/packages'));
    return _list(
      r,
      'items',
    ).map((e) => TopupPackage.fromJson(_asJson(e))).toList();
  }

  /// Fetches wallet top-up options (including `demoTopupEnabled`).
  /// Falls back to `/api/v1/config` when `/wallet/topup-options` is 404.
  Future<Json> walletTopupOptions() async {
    try {
      return _asJson(await _send('GET', '/api/v1/wallet/topup-options'));
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        try {
          return await appConfig();
        } catch (_) {
          return const <String, dynamic>{};
        }
      }
      rethrow;
    }
  }

  Future<TopupResult> topup({
    required String packageId,
    required String method,
  }) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/wallet/topup',
        body: {
          'packageId': packageId,
          'method': method,
          'idempotencyKey': 'topup-${DateTime.now().microsecondsSinceEpoch}',
        },
      ),
    );
    return TopupResult(
      order: TopupOrder.fromJson(_asJson(r['order'])),
      balance: (r['balance'] as num?)?.toInt() ?? 0,
    );
  }

  Future<TopupOrder> order(String id) async => TopupOrder.fromJson(
    _asJson(_asJson(await _send('GET', '/api/v1/wallet/orders/$id'))['order']),
  );

  /// v8.0.0 — Creates an MB Bank VietQR top-up order (`1,000 VNĐ = 1 💎`).
  Future<Json> createMbBankOrder({
    String? packageId,
    int? amountVnd,
    required String idempotencyKey,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/wallet/mb-order',
      body: {
        if (packageId != null && packageId.isNotEmpty) 'packageId': packageId,
        'amountVnd': ?amountVnd,
        'idempotencyKey': idempotencyKey,
      },
    ),
  );

  /// v8.0.0 — Checks an MB Bank VietQR order & triggers throttled auto-sync.
  Future<Json> checkMbBankOrder(String orderId) async =>
      _asJson(await _send('POST', '/api/v1/wallet/orders/$orderId/check'));

  /// v8.0.0 — Requests 30%-fee Diamond Buyback / Cashout (immediate deduction).
  Future<Json> requestDiamondCashout({
    required int diamonds,
    required String bankName,
    required String bankAccountNumber,
    required String accountHolderName,
    String? note,
    required String idempotencyKey,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/wallet/diamond-cashout',
      body: {
        'diamonds': diamonds,
        'bankName': bankName,
        'bankAccountNumber': bankAccountNumber,
        'accountHolderName': accountHolderName,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        'idempotencyKey': idempotencyKey,
      },
    ),
  );

  /// v8.0.0 — Lists user's own Diamond Buyback / Cashout history.
  Future<List<Json>> myDiamondCashouts() async {
    final r = _asJson(await _send('GET', '/api/v1/wallet/diamond-cashouts'));
    return _list(r, 'items').map(_asJson).toList(growable: false);
  }

  /// v8.0.0 — Sends a 1 💎 (1,000 VNĐ) non-refundable Bouquet Tip in comments.
  Future<Json> sendPostBouquetTip(
    String postId, {
    String? idempotencyKey,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/posts/$postId/bouquet-tip',
      body: {
        'idempotencyKey':
            idempotencyKey ?? 'bouquet-${DateTime.now().microsecondsSinceEpoch}',
      },
    ),
  );

  // =========================================================== v8.1 global broadcast receiver & E2EE keys
  /// Lists currently active global broadcasts across all live rooms.
  Future<List<Json>> fetchActiveGlobalBroadcasts() async {
    final r = _asJson(await _send('GET', '/api/v1/live/global-broadcasts/active'));
    return _list(r, 'items').map(_asJson).toList(growable: false);
  }

  /// Registers the caller's X25519 public key for client-side E2EE private messaging.
  Future<Json> registerE2eePublicKey({
    required String publicKey,
    String algorithm = 'x25519-chacha20poly1305-v1',
  }) async => _asJson(
    await _send(
      'PUT',
      '/api/v1/e2ee/keys',
      body: {
        'publicKey': publicKey,
        'algorithm': algorithm,
      },
    ),
  );

  /// Fetches another user's X25519 public key for 1:1 E2EE private messaging.
  Future<Json?> getE2eePublicKey(String userId) async {
    final r = _asJson(await _send('GET', '/api/v1/e2ee/keys/$userId'));
    final key = r['key'];
    return key is Map ? _asJson(key) : null;
  }

  /// Fetches multiple users' X25519 public keys in a single round-trip.
  Future<Map<String, Json>> getE2eePublicKeysBatch(List<String> userIds) async {
    if (userIds.isEmpty) return const <String, Json>{};
    final r = _asJson(
      await _send('POST', '/api/v1/e2ee/keys/batch', body: {'userIds': userIds}),
    );
    final raw = r['keys'];
    if (raw is! Map) return const <String, Json>{};
    return raw.map((k, v) => MapEntry('$k', _asJson(v)));
  }

  /// Fetches the encrypted E2EE keyring backup blob (opaque to server).
  Future<String?> getE2eeBackup() async {
    final r = _asJson(await _send('GET', '/api/v1/e2ee/backup'));
    final raw = r['backup'];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return null;
  }

  /// Stores the password-wrapped E2EE keyring backup blob.
  Future<void> putE2eeBackup(String backup) async {
    await _send('PUT', '/api/v1/e2ee/backup', body: {'backup': backup});
  }

  // =========================================================== media
  /// Uploads raw bytes as base64 JSON (works identically on mobile and web).
  Future<UploadedMedia> uploadImage({
    required Uint8List bytes,
    required String mimeType,
    required String purpose,
  }) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/media',
        body: {
          'dataBase64': base64Encode(bytes),
          'mimeType': mimeType,
          'purpose': purpose,
        },
      ),
    );
    return UploadedMedia(
      url: (r['url'] as String?) ?? '',
      width: (r['width'] as num?)?.toInt(),
      height: (r['height'] as num?)?.toInt(),
      size: (r['size'] as num?)?.toInt() ?? bytes.length,
    );
  }

  /// Uploads a room-background-music file.
  ///
  /// Same transport as [uploadImage] (base64 JSON, which behaves identically on
  /// mobile and web) but with `purpose:'music'`, which is what tells the server
  /// to apply its larger audio ceiling (`MAX_MUSIC_UPLOAD_MB`, 15 MB by default)
  /// instead of the image cap.
  ///
  /// [onProgress] is called with a 0..1 fraction. It is an *estimate*: the
  /// base64 body is sent in one request, so the only honest signal available is
  /// encode-progress (0 → 0.35) plus completion (1.0). A fake smooth animation
  /// would be a lie about a 15 MB upload on a 3G connection.
  Future<UploadedMedia> uploadMusic({
    required Uint8List bytes,
    required String mimeType,
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0);
    final encoded = base64Encode(bytes);
    onProgress?.call(0.35);
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/media',
        body: {
          'dataBase64': encoded,
          'mimeType': mimeType,
          'purpose': 'music',
        },
      ),
    );
    onProgress?.call(1);
    return UploadedMedia(
      url: (r['url'] as String?) ?? '',
      width: (r['width'] as num?)?.toInt(),
      height: (r['height'] as num?)?.toInt(),
      size: (r['size'] as num?)?.toInt() ?? bytes.length,
    );
  }

  /// Makes relative upload paths absolute so `Image.network` works everywhere.
  /// Absolute URL for a server-relative or absolute media URL.
  ///
  /// Gift assets, avatars and seeded media rows store an **absolute** URL that
  /// was baked in when the row was created (`PUBLIC_BASE_URL`). If the server
  /// was seeded on localhost and later exposed through a tunnel or a real
  /// domain, those rows keep pointing at `http://localhost:8080` — which the
  /// phone resolves to itself and fails ("GiftAssetCache … Connection refused").
  /// Loopback origins are therefore rewritten to the configured server; any
  /// other host (a CDN, an S3 bucket, an external image host) is left alone.
  String absoluteUrl(String? url) {
    if (url == null || url.isEmpty) return '';
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      final uri = Uri.tryParse(url);
      final host = uri?.host.toLowerCase() ?? '';
      final loopback = host == 'localhost' ||
          host == '127.0.0.1' ||
          host == '0.0.0.0' ||
          host == '10.0.2.2' ||
          host == '::1';
      if (!loopback) return url;
      final rest = url.substring(uri!.origin.length);
      return rest.isEmpty ? base : '$base$rest';
    }
    return url.startsWith('/') ? '$base$url' : '$base/$url';
  }

  // =========================================================== posts
  Future<Paged<Post>> feed({
    String? cursor,
    int limit = 20,
    String filter = 'all',
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/feed',
        query: {'cursor': cursor, 'limit': limit, 'filter': filter},
      ),
    );
    return Paged.fromJson(r, (m) => Post.fromJson(m));
  }

  Future<Post> createPost({
    required String content,
    List<String>? imageUrls,
    String mood = 'neutral',
    String visibility = 'public',
    Map<String, dynamic>? poll,
  }) async => Post.fromJson(
    _asJson(
      await _send(
        'POST',
        '/api/v1/posts',
        body: {
          'content': content,
          'imageUrls': imageUrls ?? const <String>[],
          'mood': mood,
          // v5.1.0 — omitted when public so the request stays byte-identical to
          // an old client's for the overwhelmingly common case.
          if (visibility != 'public') 'visibility': visibility,
          'poll': ?poll,
        },
      ),
    ),
  );

  /// v5.1.0 — the public discovery grid (`GET /feed/community`).
  ///
  /// Returns one cursor page of posts that carry media, ranked by the server.
  /// Unlike [feed] this is its own screen's data source, so a failure surfaces
  /// there rather than degrading the personal feed.
  Future<Paged<Post>> communityFeed({String? cursor, int limit = 24}) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/feed/community',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => Post.fromJson(m));
  }

  Future<Post> post(String id) async =>
      Post.fromJson(_asJson(await _send('GET', '/api/v1/posts/$id')));

  Future<void> deletePost(String id) => _send('DELETE', '/api/v1/posts/$id');

  /// Author-only caption edit (`PATCH /posts/:id {text}`) → the updated post.
  Future<Post> editPost(String id, String text) async => Post.fromJson(
    _asJson(
      await _send('PATCH', '/api/v1/posts/$id', body: {'text': text}),
    ),
  );

  /// Real DM fan-out of a post (`POST /posts/:id/share {conversationIds}`).
  Future<Json> sharePostToConversations(
    String postId,
    List<String> conversationIds,
  ) async => _asJson(
    await _send(
      'POST',
      '/api/v1/posts/$postId/share',
      body: {'conversationIds': conversationIds},
    ),
  );

  Future<Json> likePost(String id) async =>
      _asJson(await _send('POST', '/api/v1/posts/$id/like'));
  Future<Json> unlikePost(String id) async =>
      _asJson(await _send('DELETE', '/api/v1/posts/$id/like'));

  Future<Paged<Comment>> comments(
    String postId, {
    String? cursor,
    int limit = 30,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/posts/$postId/comments',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => Comment.fromJson(m));
  }

  Future<Comment> addComment(String postId, String content) async =>
      Comment.fromJson(
        _asJson(
          await _send(
            'POST',
            '/api/v1/posts/$postId/comments',
            body: {'content': content},
          ),
        ),
      );

  Future<void> deleteComment(String id) =>
      _send('DELETE', '/api/v1/comments/$id');

  // =========================================================== community (v3.5.0)
  //
  // Everything under `/api/v1/social`. Reads stay raw JSON: the shapes are
  // parsed by the feature's own models (`features/social/community_models.dart`)
  // so `lib/core/models` keeps mirroring the frozen API contract.

  /// One round-trip for the Discover page.
  ///
  /// Returns the raw map: `trendingHashtags`, `suggestedUsers`, `activeRooms`,
  /// `topPosts`, `stats {liveNow, onlineNow, postsToday}`.
  Future<Json> socialDiscover({int limit = 12}) async => _asJson(
    await _send(
      'GET',
      '/api/v1/social/discover',
      query: {'limit': limit},
    ),
  );

  /// Trending hashtags with their delta against the previous window.
  Future<Json> socialTrending({
    String window = '7d',
    int limit = 12,
  }) async => _asJson(
    await _send(
      'GET',
      '/api/v1/social/trending',
      query: {'window': window, 'limit': limit},
    ),
  );

  /// The "Thịnh hành" feed tab: public posts ranked by engagement.
  Future<Paged<Post>> socialTrendingPosts({
    String? cursor,
    int limit = 20,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/social/trending-posts',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => Post.fromJson(m));
  }

  /// People worth following (never me, never someone I already follow).
  Future<List<User>> suggestedUsers({int limit = 10}) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/social/suggested-users',
        query: {'limit': limit},
      ),
    );
    return _list(r, 'items').map((e) => User.fromJson(_asJson(e))).toList();
  }

  /// What happened to me: follows, reactions, comments, gifts, mentions.
  Future<Json> socialActivity({String? cursor, int limit = 20}) async =>
      _asJson(
        await _send(
          'GET',
          '/api/v1/social/activity',
          query: {'cursor': cursor, 'limit': limit},
        ),
      );

  /// Who is online right now + every live room.
  Future<Json> peopleNearby({int limit = 12}) async => _asJson(
    await _send(
      'GET',
      '/api/v1/social/people-nearby',
      query: {'limit': limit},
    ),
  );

  /// Set (or replace) my reaction. [type] is one of
  /// `like · love · haha · wow · sad · angry`.
  Future<Json> reactToPost(String postId, String type) async => _asJson(
    await _send(
      'POST',
      '/api/v1/social/posts/$postId/reaction',
      body: {'type': type},
    ),
  );

  Future<Json> unreactToPost(String postId) async =>
      _asJson(await _send('DELETE', '/api/v1/social/posts/$postId/reaction'));

  Future<Json> postReactions(String postId, {int limit = 100}) async => _asJson(
    await _send(
      'GET',
      '/api/v1/social/posts/$postId/reactions',
      query: {'limit': limit},
    ),
  );

  /// Counts one share and returns `{shareUrl, shareCount, channel}`.
  Future<Json> sharePostTo(
    String postId, {
    String channel = 'link',
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/social/posts/$postId/share',
      body: {'channel': channel},
    ),
  );

  /// "Most loved" people of the period (`day` | `week` | `all`).
  Future<Json> socialLeaderboard({
    String period = 'week',
    int limit = 10,
  }) async => _asJson(
    await _send(
      'GET',
      '/api/v1/social/leaderboard',
      query: {'period': period, 'limit': limit},
    ),
  );

  // =========================================================== moderation
  Future<Report> createReport({
    required String targetType,
    required String targetId,
    required String reason,
    String? description,
    String? screenshotUrl,
  }) async {
    final r = _asJson(
      await _send(
        'POST',
        '/api/v1/reports',
        body: {
          'targetType': targetType,
          'targetId': targetId,
          'reason': reason,
          'description': ?description,
          'screenshotUrl': ?screenshotUrl,
        },
      ),
    );
    return Report.fromJson(_asJson(r['report'] ?? r));
  }

  Future<void> sendFeedback({
    required String subject,
    required String content,
    String? contact,
    String? screenshotUrl,
  }) => _send(
    'POST',
    '/api/v1/feedback',
    body: {
      'subject': subject,
      'content': content,
      'contact': ?contact,
      'screenshotUrl': ?screenshotUrl,
    },
  );

  Future<Paged<AppNotification>> notifications({
    String? cursor,
    int limit = 30,
  }) async {
    final r = _asJson(
      await _send(
        'GET',
        '/api/v1/notifications',
        query: {'cursor': cursor, 'limit': limit},
      ),
    );
    return Paged.fromJson(r, (m) => AppNotification.fromJson(m));
  }

  Future<void> markNotificationsRead({List<String>? ids, bool all = false}) =>
      _send(
        'POST',
        '/api/v1/notifications/read',
        body: {'ids': ?ids, 'all': all},
      );

  Future<void> deleteNotification(String id) =>
      _send('DELETE', '/api/v1/notifications/$id');

  Future<void> deleteNotifications({
    List<String>? ids,
    bool all = false,
    bool readOnly = false,
  }) => _send(
    'POST',
    '/api/v1/notifications/delete',
    body: {
      'ids': ?ids,
      'all': all,
      'readOnly': readOnly,
    },
  );

  // =========================================================== room host & v6 super-app
  /// DJ Host only: broadcast "X joined" lines in this room.
  Future<bool> setRoomJoinNotice(String roomId, bool enabled) async {
    final r = _asJson(
      await _send('PATCH', '/api/v1/rooms/$roomId/notice', body: {'announceJoin': enabled}),
    );
    return r['announceJoin'] == true;
  }

  // ---- Decree 147 Vietnam Phone OTP & Guardian Verification ----
  Future<Map<String, dynamic>> requestVietnamPhoneOtp({
    required String phone,
    int? birthYear,
    String? guardianPhone,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/auth/phone-otp/request',
      body: {
        'phone': phone,
        'birthYear': ?birthYear,
        if (guardianPhone != null && guardianPhone.isNotEmpty)
          'guardianPhone': guardianPhone,
      },
    ),
  );

  Future<Map<String, dynamic>> verifyVietnamPhoneOtp({
    required String challengeId,
    required String code,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/auth/phone-otp/verify',
      body: {'challengeId': challengeId, 'code': code},
    ),
  );

  // ---- Following Bar Live-Dot Direct Room Discovery ----
  Future<List<Map<String, dynamic>>> fetchFollowingLiveRooms() async {
    final r = _asJson(await _send('GET', '/api/v1/v6/presence/following-live'));
    return _list(r, 'items').map(_asJson).toList();
  }

  // ---- Khoanh Khac Tha Troi 24h (Mutual-Follow Moments) ----
  Future<List<Map<String, dynamic>>> fetchMoments24hFeed() async {
    final r = _asJson(await _send('GET', '/api/v1/v6/moments-24h/feed'));
    return _list(r, 'items').map(_asJson).toList();
  }

  Future<Map<String, dynamic>> createMoment24h({
    required String mediaUrl,
    String mediaType = 'webp',
    int durationMs = 0,
    String caption = '',
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/moments-24h',
      body: {
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
        'durationMs': durationMs,
        'caption': caption,
      },
    ),
  );

  // ---- Dual-Ledger IAP, VAP/PAG 3D Gifts & DJ Star Cashout (KYC 18+) ----
  Future<Map<String, dynamic>> verifyIapReceipt({
    required String store,
    required String productId,
    required String transactionId,
    required String idempotencyKey,
    required String attestationToken,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/wallet/iap/verify',
      body: {
        'store': store,
        'productId': productId,
        'transactionId': transactionId,
        'idempotencyKey': idempotencyKey,
        'attestationToken': attestationToken,
      },
    ),
  );

  Future<Map<String, dynamic>> fetchDualLedgerSummary() async =>
      _asJson(await _send('GET', '/api/v1/v6/wallet/dual-ledger'));

  Future<Map<String, dynamic>> submitDjKyc18Plus({
    required String fullName,
    required int birthYear,
    required String citizenIdNumber,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/wallet/kyc/submit',
      body: {
        'fullName': fullName,
        'birthYear': birthYear,
        'citizenIdNumber': citizenIdNumber,
      },
    ),
  );

  Future<Map<String, dynamic>> requestStarCashout({
    required int starsToCashout,
    required String bankCode,
    required String bankAccountNumber,
    required String accountHolderName,
    required String idempotencyKey,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/wallet/stars/cashout',
      body: {
        'starsToCashout': starsToCashout,
        'bankCode': bankCode,
        'bankAccountNumber': bankAccountNumber,
        'accountHolderName': accountHolderName,
        'idempotencyKey': idempotencyKey,
      },
    ),
  );

  // ---- Retention: Voice Tags (14), Fanboard, Poke DJ, Daily EXP & Image Comments ----
  Future<Map<String, dynamic>> fetchComplianceSummary() async =>
      _asJson(await _send('GET', '/api/v1/v6/me/compliance'));

  Future<Map<String, int>> fetchVoiceTags(String userId) async {
    final r = _asJson(
      await _send('GET', '/api/v1/v6/users/$userId/voice-tags', auth: false),
    );
    final raw = r['tallies'];
    if (raw is! Map) return const <String, int>{};
    return <String, int>{
      for (final e in raw.entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    };
  }

  Future<Map<String, dynamic>> voteVoiceTag(String userId, String voiceTag) async =>
      _asJson(
        await _send(
          'POST',
          '/api/v1/v6/users/$userId/voice-tags/vote',
          body: {'voiceTag': voiceTag},
        ),
      );

  Future<List<Map<String, dynamic>>> fetchUserCasts(String userId) async {
    final r = _asJson(
      await _send('GET', '/api/v1/v6/users/$userId/casts', auth: false),
    );
    return _list(r, 'items').map(_asJson).toList();
  }

  Future<Map<String, dynamic>> saveRoomCast(
    String roomId, {
    required String title,
    required String audioUrl,
    required int durationMs,
    String? summaryAi,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/rooms/$roomId/casts',
      body: {
        'title': title,
        'audioUrl': audioUrl,
        'durationMs': durationMs,
        'summaryAi': ?summaryAi,
      },
    ),
  );

  Future<void> triggerSoundboardFx(String roomId, String fxCode) => _send(
    'POST',
    '/api/v1/v6/rooms/$roomId/soundboard',
    body: {'fxCode': fxCode},
  );

  Future<Map<String, dynamic>> submitWordChain(
    String roomId,
    String phrase,
  ) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/rooms/$roomId/minigame/word-chain',
      body: {'phrase': phrase},
    ),
  );

  Future<List<Map<String, dynamic>>> fetchFanboard(String djId) async {
    final r = _asJson(
      await _send('GET', '/api/v1/v6/users/$djId/fanboard', auth: false),
    );
    return _list(r, 'items').map(_asJson).toList();
  }

  Future<Map<String, dynamic>> postFanboard(String djId, String content) async =>
      _asJson(
        await _send(
          'POST',
          '/api/v1/v6/users/$djId/fanboard',
          body: {'content': content},
        ),
      );

  Future<void> pokeOfflineDj(String djId) =>
      _send('POST', '/api/v1/v6/users/$djId/poke');

  Future<Map<String, dynamic>> claimDailyFirstRoomExp() async =>
      _asJson(await _send('POST', '/api/v1/v6/gamification/daily-room-checkin'));

  Future<Map<String, dynamic>> sendRoomImageComment({
    required String roomId,
    required String webpUrl,
    required int byteSize,
    String? caption,
  }) async => _asJson(
    await _send(
      'POST',
      '/api/v1/v6/rooms/$roomId/image-comment',
      body: {
        'webpUrl': webpUrl,
        'byteSize': byteSize,
        if (caption != null && caption.isNotEmpty) 'caption': caption,
      },
    ),
  );

  // ------------------------------------------------------------------ helpers
  static List<dynamic> _list(Json r, String key) {
    final v = r[key];
    return v is List ? v : const <dynamic>[];
  }

  /// Accepts `{ items: [...] }`, `{ data: [...] }` or a bare JSON array.
  static List<dynamic> _listFrom(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final key in const ['items', 'data', 'users', 'rooms']) {
        final value = raw[key];
        if (value is List) return value;
      }
    }
    return const <dynamic>[];
  }

  List<User> _userList(dynamic raw) => [
    for (final entry in _listFrom(raw)) User.fromJson(_asJson(entry)),
  ];

  LiveFollow _liveFollowFrom(Json json) {
    final user = User.fromJson(
      json['user'] is Map ? _asJson(json['user']) : json,
    );
    final room = json['room'] is Map
        ? _asJson(json['room'])
        : <String, dynamic>{};
    final roomId =
        _stringOf(json['roomId']) ??
        _stringOf(room['id']) ??
        user.liveRoomId ??
        '';
    return LiveFollow(
      user: user,
      roomId: roomId,
      roomTitle: _stringOf(json['roomTitle']) ?? _stringOf(room['title']) ?? '',
      coverUrl:
          _stringOf(json['coverUrl']) ??
          _stringOf(room['coverUrl']) ??
          user.coverUrl,
    );
  }

  static String? _stringOf(dynamic value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  void dispose() {
    _http.close();
  }
}

// --------------------------------------------------------------------------- response wrappers
class AuthResult {
  AuthResult({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
    this.requires2fa = false,
    this.challengeId,
    this.maskedEmail,
    this.expiresInSec,
    this.devCode,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final User user;

  /// True when `/auth/login` paused on email-OTP 2FA instead of issuing tokens.
  final bool requires2fa;
  final String? challengeId;
  final String? maskedEmail;
  final int? expiresInSec;
  final String? devCode;

  factory AuthResult.fromJson(Json j) => AuthResult(
    accessToken: (j['accessToken'] as String?) ?? '',
    refreshToken: (j['refreshToken'] as String?) ?? '',
    expiresIn: (j['expiresIn'] as num?)?.toInt() ?? 900,
    user: User.fromJson(_m(j['user'])),
    requires2fa: j['requires2fa'] == true,
    challengeId: j['challengeId'] as String?,
    maskedEmail: j['maskedEmail'] as String?,
    expiresInSec: (j['expiresInSec'] as num?)?.toInt(),
    devCode: j['devCode'] as String?,
  );
}

class TopupResult {
  TopupResult({required this.order, required this.balance});

  final TopupOrder order;
  final int balance;
}

class UploadedMedia {
  UploadedMedia({required this.url, this.width, this.height, this.size = 0});

  final String url;
  final int? width;
  final int? height;
  final int size;
}

class RoomJoin {
  RoomJoin({
    required this.room,
    required this.messages,
    required this.serverTimeMs,
    this.startedAtMs,
  });

  final Room room;
  final List<ChatMessage> messages;
  final int serverTimeMs;
  final int? startedAtMs;

  factory RoomJoin.fromJson(Json j) {
    final raw = j['messages'];
    return RoomJoin(
      room: Room.fromJson(_m(j['room'])),
      messages: raw is List
          ? raw.map((e) => ChatMessage.fromJson(_m(e))).toList(growable: false)
          : const [],
      serverTimeMs:
          (j['serverTimeMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      startedAtMs: ((j['liveEdge'] as Map?)?['startedAtMs'] as num?)?.toInt(),
    );
  }
}

class UserProfileView {
  UserProfileView({
    required this.user,
    this.isFollowing = false,
    this.followerCount = 0,
    this.followingCount = 0,
    this.postsCount = 0,
  });

  final User user;
  final bool isFollowing;
  final int followerCount;
  final int followingCount;
  final int postsCount;

  factory UserProfileView.fromJson(Json j) => UserProfileView(
    user: User.fromJson(_m(j['user'])),
    isFollowing: j['isFollowing'] == true,
    followerCount: (j['followerCount'] as num?)?.toInt() ?? 0,
    followingCount: (j['followingCount'] as num?)?.toInt() ?? 0,
    postsCount: (j['postsCount'] as num?)?.toInt() ?? 0,
  );
}

class RankingUserEntry {
  const RankingUserEntry({
    required this.rank,
    required this.user,
    this.diamonds = 0,
    this.giftCount = 0,
  });

  final int rank;
  final User user;
  final int diamonds;
  final int giftCount;

  factory RankingUserEntry.fromJson(Json j, {int fallbackRank = 0}) =>
      RankingUserEntry(
        rank: (j['rank'] as num?)?.toInt() ?? fallbackRank,
        user: User.fromJson(_m(j['user'] ?? j['sender'])),
        diamonds:
            (j['diamonds'] as num?)?.toInt() ??
            (j['totalDiamonds'] as num?)?.toInt() ??
            0,
        giftCount:
            (j['giftCount'] as num?)?.toInt() ??
            (j['count'] as num?)?.toInt() ??
            0,
      );
}

class LiveKitTokenInfo {
  const LiveKitTokenInfo({
    required this.url,
    required this.token,
    required this.canPublish,
    this.expiresInSec = 900,
  });

  final String url;
  final String token;
  final bool canPublish;
  final int expiresInSec;
}

Map<String, dynamic> _m(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry('$k', val));
  return <String, dynamic>{};
}
