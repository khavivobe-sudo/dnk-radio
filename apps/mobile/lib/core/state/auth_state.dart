import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../features/settings/account_api.dart';
import '../../features/chat/dm_e2ee.dart';
import '../../features/chat/dm_inbox_state.dart';
import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/socket_client.dart';
import '../app_services.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../storage/local_store.dart';
import 'app_settings.dart';
import 'live_presence_state.dart';
import 'session_cleanup.dart';

export '../../features/settings/account_api.dart'
    show Pending2faChallenge, TwoFactorRequiredException;

/// The current session: identity, tokens, realtime connection and auth flows.
///
/// There is no mock user anywhere — this class is the only source of identity
/// and every screen reads `AuthState.user`.
class AuthState extends ChangeNotifier {
  AuthState({
    required this.api,
    required this.socket,
    required this.store,
    required this.settings,
  }) {
    api.onAuthLost = _onAuthLost;
    api.onTokenRefreshed = (_) => refreshSocketAuth();
    socket.onAuthError = _onSocketAuthError;
    socket.onSessionRevoked = _onSessionRevoked;
    _socketSubs.add(socket.onMap('vip:update').listen(_onVipUpdate));
    _socketSubs.add(socket.onMap('vip:upgraded').listen(_onVipUpgraded));
    _socketSubs.add(socket.onMap('wallet:update').listen(_onWalletUpdate));
  }

  final ApiClient api;
  final SocketClient socket;
  final LocalStore store;
  final AppSettings settings;
  final List<StreamSubscription<Map<String, dynamic>>> _socketSubs = [];

  /// Runs before the session is torn down — lets the app stop a live audio
  /// session (WebRTC + foreground service) before the token/socket disappears.
  Future<void> Function()? onBeforeLogout;

  User? _user;
  Pending2faChallenge? _pending2fa;
  String? _pendingPassword;
  bool _initialized = false;
  bool _busy = false;
  String? _error;
  bool _bootstrappedFromCache = false;
  int _authGeneration = 0;
  Future<void>? _bootstrapInFlight;
  String? _signOutNotice;

  User? get user => _user;
  Pending2faChallenge? get pending2fa => _pending2fa;
  bool get initialized => _initialized;
  bool get busy => _busy;
  String? get error => _error;
  bool get isLoggedIn => _user != null;
  bool get isAdmin => _user?.isAdmin ?? false;
  bool get isSuperAdmin => _user?.isSuperAdmin ?? false;
  bool get ghostMode => _user?.ghostMode ?? false;
  String? get signOutNotice => _signOutNotice;

  String? consumeSignOutNotice() {
    final msg = _signOutNotice;
    _signOutNotice = null;
    return msg;
  }

  void clearPending2fa() {
    _pendingPassword = null;
    if (_pending2fa == null) return;
    _pending2fa = null;
    notifyListeners();
  }

  String get platformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.android:
        return 'android';
      default:
        return 'android';
    }
  }

  bool get isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  // ------------------------------------------------------------------ bootstrap
  /// Restores the persisted session (instant UI) then validates it in the
  /// background so a cold start is fast even on a slow network.
  Future<void> bootstrap() {
    if (_initialized) return Future<void>.value();
    final pending = _bootstrapInFlight;
    if (pending != null) return pending;
    final run = _doBootstrap().whenComplete(() {
      _bootstrapInFlight = null;
    });
    _bootstrapInFlight = run;
    return run;
  }

  Future<void> _doBootstrap() async {
    if (_initialized) return;
    final token = store.accessToken;
    final refresh = store.refreshToken;

    if ((token ?? '').isEmpty) {
      _initialized = true;
      notifyListeners();
      return;
    }

    api.applySession(accessToken: token, refreshToken: refresh);
    final cached = store.rawUserJson;
    if (cached != null && cached.isNotEmpty) {
      try {
        _user = User.fromJson(
          (jsonDecode(cached) as Map).map((k, v) => MapEntry('$k', v)),
        );
        _bootstrappedFromCache = true;
        notifyListeners();
      } catch (_) {
        // ignore corrupt cache
      }
    }

    try {
      final me = await api.me();
      await _applyUser(me);
      _connectSocket();
      unawaited(
        DmE2eeVault.instance.publishPublicKeyIfNeeded(
          userId: me.id,
          api: api,
          store: store,
        ),
      );
    } on ApiException catch (e) {
      if (e.isUnauthorized || e.isBanned) {
        await _hardSignOut();
      } else if (!_bootstrappedFromCache) {
        // Offline: keep cached identity but expose only sanitized friendly text.
        _error = e.friendly;
      }
    } catch (_) {
      // offline — cached identity is enough
    } finally {
      unawaited(api.syncTime());
      _initialized = true;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------ google

  /// The client id the plugin was initialised with, or null while not ready.
  ///
  /// Held as a string rather than a `bool` because the id can arrive *after*
  /// the first attempt: `/config` is fetched during the splash and may publish
  /// a server client id that the APK was not built with. A `bool` would pin the
  /// first (unconfigured) initialisation and Google would stay broken until the
  /// app was restarted.
  String? _googleReadyFor;

  Future<void> _ensureGoogleInitialized() async {
    final serverClientId = AppConfig.effectiveGoogleServerClientId;
    final iosClientId = AppConfig.googleIosClientId.isNotEmpty
        ? AppConfig.googleIosClientId
        : (defaultTargetPlatform == TargetPlatform.iOS && serverClientId.isNotEmpty
              ? serverClientId
              : null);
    final key = '$serverClientId|$iosClientId';
    if (_googleReadyFor == key) return;
    final g = GoogleSignIn.instance;
    await g.initialize(
      clientId: iosClientId,
      serverClientId: serverClientId.isEmpty ? null : serverClientId,
    );
    _googleReadyFor = key;
  }

  /// Real Google OAuth2 sign-in. The backend validates the `idToken` against
  /// Google's JWKS — the client never trusts itself.
  Future<void> loginWithGoogle() async {
    await _run(() async {
      _authGeneration++;
      // On-demand remote config refresh: if the server's `GOOGLE_CLIENT_ID`
      // was turned on after app boot (or boot was offline), fetch `/config`
      // once before deciding Google is unavailable.
      if (!AppConfig.hasGoogleClientId) {
        try {
          final cfg = await api.appConfig();
          AppConfig.applyRemoteGoogleClientId(cfg['googleClientId']);
        } catch (_) {
          // Offline or unreachable — fall through to clear error below.
        }
      }
      if (!AppConfig.hasGoogleClientId) {
        throw ApiException(
          code: 'GOOGLE_NOT_CONFIGURED',
          message:
              'Máy chủ chưa cấu hình GOOGLE_CLIENT_ID. '
              'Bạn có thể đăng nhập nhanh bằng email & mật khẩu bên dưới.',
        );
      }
      try {
        await _ensureGoogleInitialized();
        final g = GoogleSignIn.instance;
        if (!g.supportsAuthenticate()) {
          throw ApiException(
            code: 'GOOGLE_UNSUPPORTED',
            message:
                'Thiết bị này chưa hỗ trợ Google Play Services để đăng nhập Google trực tiếp.',
          );
        }
        final account = await g.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw ApiException(
            code: 'GOOGLE_NO_TOKEN',
            message:
                'Không lấy được Google ID Token. '
                'Hãy kiểm tra SHA-1 của APK và Web Client ID trên Google Cloud.',
          );
        }
        final res = await api.loginWithGoogle(
          idToken: idToken,
          platform: platformName,
        );
        await _applyAuth(res);
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled ||
            e.code == GoogleSignInExceptionCode.interrupted) {
          throw ApiException(
            code: 'GOOGLE_CANCELED',
            message: 'Bạn đã huỷ chọn tài khoản Google.',
          );
        }
        if (e.code == GoogleSignInExceptionCode.clientConfigurationError) {
          throw ApiException(
            code: 'GOOGLE_CONFIG_ERROR',
            message:
                'Cấu hình OAuth Google chưa khớp (kiểm tra SHA-1 & Client ID của gói app.dnkradio).',
          );
        }
        throw ApiException(
          code: 'GOOGLE_FAILED',
          message: e.description?.isNotEmpty == true
              ? 'Đăng nhập Google lỗi: ${e.description}'
              : 'Không thể đăng nhập Google lúc này. Vui lòng thử lại.',
        );
      }
    });
  }

  /// QA / demo shortcut. Only shown when the build enables `SHOW_DEV_LOGIN`.
  Future<void> devLogin({required String email, String? displayName}) async {
    await _run(() async {
      _authGeneration++;
      final res = await api.devLogin(
        email: email,
        displayName: displayName,
        platform: platformName,
      );
      await _applyAuth(res);
    });
  }

  /// Email or username + password sign-in.
  ///
  /// When the account has email-OTP 2FA enabled, stores [pending2fa] without
  /// applying an empty session and throws [TwoFactorRequiredException] so the
  /// login screen can transition to the 6-digit OTP step.
  Future<void> loginWithPassword({
    required String identifier,
    required String password,
    String? cfTurnstileToken,
  }) async {
    await _run(() async {
      _authGeneration++;
      // Drop any leftover expired tokens before starting a fresh sign-in.
      api.clearSession();
      final cleanId = identifier.trim();
      final hasTurnstile = (cfTurnstileToken ?? '').trim().isNotEmpty;
      var effectivePassword = password;
      AuthResult res;
      try {
        api.stageTurnstileToken(cfTurnstileToken);
        res = await api.loginWithPassword(
          identifier: cleanId,
          password: password,
        );
      } on ApiException catch (e) {
        // Common mobile/web copy-paste pitfall: trailing space or newline in
        // the password. Only retry when no single-use Turnstile token was
        // consumed, otherwise a second call without a fresh token would fail
        // with 403 TURNSTILE_REQUIRED and record a security strike.
        final trimmed = password.trim();
        if (!hasTurnstile &&
            e.isUnauthorized &&
            trimmed.isNotEmpty &&
            trimmed != password) {
          res = await api.loginWithPassword(
            identifier: cleanId,
            password: trimmed,
          );
          effectivePassword = trimmed;
        } else {
          rethrow;
        }
      }
      if (res.requires2fa) {
        final challengeId = (res.challengeId ?? '').trim();
        if (challengeId.isEmpty) {
          throw ApiException(
            code: 'OTP_INVALID',
            message: 'Không nhận được phiên xác thực 2FA. Vui lòng thử lại.',
          );
        }
        final challenge = Pending2faChallenge(
          challengeId: challengeId,
          maskedEmail: (res.maskedEmail ?? '').trim().isNotEmpty
              ? res.maskedEmail!.trim()
              : 'email đã đăng ký',
          expiresInSec: res.expiresInSec ?? 300,
          devCode: res.devCode,
        );
        _pending2fa = challenge;
        _pendingPassword = effectivePassword;
        notifyListeners();
        throw TwoFactorRequiredException(challenge);
      }
      if (res.accessToken.isEmpty) {
        throw ApiException(
          code: 'INVALID_SESSION',
          message: 'Phiên đăng nhập không hợp lệ. Vui lòng thử lại.',
        );
      }
      _pending2fa = null;
      _pendingPassword = null;
      await _applyAuth(res, syncPublicKey: false);
      unawaited(
        DmE2eeVault.instance
            .syncBackupWithPassword(
              userId: res.user.id,
              password: effectivePassword,
              api: api,
              store: store,
            )
            .catchError((_) {}),
      );
    });
  }

  /// Completes step 2 of a 2FA password login (`POST /api/v1/auth/2fa/verify`).
  Future<void> verifyTwoFactor({
    required String code,
    String? challengeId,
  }) async {
    await _run(() async {
      _authGeneration++;
      final cid = (challengeId ?? _pending2fa?.challengeId ?? '').trim();
      final pendingPw = _pendingPassword;
      if (cid.isEmpty) {
        _pendingPassword = null;
        throw ApiException(
          code: 'OTP_INVALID',
          message: 'Phiên xác thực 2FA đã hết hạn. Vui lòng đăng nhập lại.',
        );
      }
      try {
        final res = await api.verifyTwoFactorLogin(
          challengeId: cid,
          code: code.trim(),
        );
        if (res.accessToken.isEmpty) {
          throw ApiException(
            code: 'INVALID_SESSION',
            message: 'Phiên đăng nhập không hợp lệ. Vui lòng thử lại.',
          );
        }
        _pending2fa = null;
        _pendingPassword = null;
        final hasPw = pendingPw != null && pendingPw.isNotEmpty;
        await _applyAuth(res, syncPublicKey: !hasPw);
        if (hasPw) {
          unawaited(
            DmE2eeVault.instance
                .syncBackupWithPassword(
                  userId: res.user.id,
                  password: pendingPw,
                  api: api,
                  store: store,
                )
                .catchError((_) {}),
          );
        }
      } finally {
        _pendingPassword = null;
      }
    });
  }

  /// Create a new account with email + password, then sign in immediately.
  Future<void> register({
    required String email,
    required String password,
    String? displayName,
    String? cfTurnstileToken,
  }) async {
    await _run(() async {
      _authGeneration++;
      // Drop any leftover tokens so stale pre-register 401s can never race.
      api.clearSession();
      api.stageTurnstileToken(cfTurnstileToken);
      final res = await api.registerWithPassword(
        email: email.trim(),
        password: password,
        displayName: displayName,
      );
      await _applyAuth(res, syncPublicKey: false);
      unawaited(
        DmE2eeVault.instance
            .syncBackupWithPassword(
              userId: res.user.id,
              password: password,
              api: api,
              store: store,
            )
            .catchError((_) {}),
      );
    });
  }

  Future<void> changeOwnPassword({
    required String current,
    required String next,
  }) async {
    await _run(() async {
      await api.changeOwnPassword(currentPassword: current, newPassword: next);
      final u = _user;
      if (u != null && next.isNotEmpty) {
        unawaited(
          DmE2eeVault.instance
              .syncBackupWithPassword(
                userId: u.id,
                password: next,
                api: api,
                store: store,
              )
              .catchError((_) {}),
        );
      }
    });
  }

  // ------------------------------------------------------------------ session ops
  Future<void> refreshUser() async {
    try {
      final me = await api.me();
      await _applyUser(me);
    } catch (_) {
      // keep previous
    }
  }

  /// Applies a locally-known user update (e.g. after profile edit or a gift).
  Future<void> applyUser(User u) => _applyUser(u);

  void applyDiamondDelta(int delta) {
    final u = _user;
    if (u == null || u.isUnlimitedDiamonds) return;
    final next = (u.diamonds ?? 0) + delta;
    _user = u.copyWith(diamonds: next < 0 ? 0 : next);
    unawaited(store.saveUserJson(jsonEncode(_userToJson(_user!))));
    notifyListeners();
  }

  Future<void> logout() async {
    _authGeneration++;
    _busy = true;
    notifyListeners();
    try {
      await onBeforeLogout?.call();
    } catch (_) {
      // never block logout on audio teardown
    }
    try {
      await socket.disposeAsync();
    } catch (_) {
      // ignore socket teardown failure so session cleanup always proceeds
    }
    try {
      await api.logout();
    } catch (_) {
      // ignore server logout failure — always wipe local state below
    } finally {
      api.clearSession();
      try {
        await store.clearSession();
      } catch (_) {}
      await _googleSignOut();
      DmE2eeVault.instance.clearMemoryCache();
      DmInboxState.reset();
      LivePresence.instance.reset();
      SessionCleanup.runAll();
      _user = null;
      _pending2fa = null;
      _pendingPassword = null;
      _busy = false;
      _initialized = true;
      notifyListeners();
    }
  }

  /// Tears down local session state cleanly after `DELETE /api/v1/me/delete`
  /// without calling `/auth/logout` on an already-deleted account.
  Future<void> completeAccountDeleted() async {
    _authGeneration++;
    _busy = true;
    notifyListeners();
    try {
      await onBeforeLogout?.call();
    } catch (_) {
      // never block sign-out on audio teardown
    }
    try {
      await socket.disposeAsync();
    } catch (_) {
      // ignore
    }
    try {
      api.clearSession();
      try {
        await store.clearSession();
      } catch (_) {
        // Storage failure must never block wiping in-memory credentials.
      }
      await _googleSignOut();
    } finally {
      DmE2eeVault.instance.clearMemoryCache();
      DmInboxState.reset();
      LivePresence.instance.reset();
      SessionCleanup.runAll();
      _user = null;
      _pending2fa = null;
      _pendingPassword = null;
      _busy = false;
      _initialized = true;
      notifyListeners();
    }
  }

  /// Drops the Google account from the plugin's cache.
  ///
  /// Without this, logging out of DNK and tapping "Tiếp tục với Google" signs the
  /// same account straight back in with no chooser — the user sees logout as
  /// broken. Failures are swallowed: a shared device where the plugin was never
  /// initialised has nothing to sign out of, and that must not fail a logout.
  Future<void> _googleSignOut() async {
    if (_googleReadyFor == null) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Plugin not initialised on this platform, or no cached account.
    } finally {
      _googleReadyFor = null;
    }
  }

  void _onAuthLost() {
    // Ignore stale 401s when there is already no active session or while a
    // fresh login/register flow is in flight — otherwise a stray background
    // request can invoke `AppNav.root('/login')`, destroy the in-flight
    // `LoginPage`, and leave the user stuck on `/login` even after login
    // succeeded and persisted the session token.
    if (_busy || (!isLoggedIn && !api.hasSession)) return;
    if (api.lastAuthFailureCode == 'SESSION_REPLACED') {
      _signOutNotice ??= 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.';
    }
    unawaited(_hardSignOut());
  }

  void _onSocketAuthError() {
    if (_busy || (!isLoggedIn && !api.hasSession)) return;
    unawaited(() async {
      final ok = await api.refreshAccessTokenNow();
      if (ok && (isLoggedIn || api.hasSession)) {
        refreshSocketAuth();
      }
    }());
  }

  void _onSessionRevoked(String reason) {
    if (!isLoggedIn && !api.hasSession) return;
    if (reason == 'session_replaced') {
      _signOutNotice = 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.';
    }
    unawaited(_hardSignOut());
  }

  Future<void> _hardSignOut() async {
    await _hardSignOutInternal();
  }

  Future<void> _hardSignOutInternal() async {
    final gen = ++_authGeneration;
    try {
      socket.disconnect();
    } catch (_) {
      // ignore
    }
    api.clearSession();
    try {
      await store.clearSession();
    } catch (_) {
      // Storage failure (e.g. restricted Web localStorage) must never skip memory wipe.
    }
    if (gen != _authGeneration) return;
    try {
      await _googleSignOut();
    } catch (_) {
      // ignore
    }
    if (gen != _authGeneration) return;
    if (api.lastAuthFailureCode == 'SESSION_REPLACED') {
      _signOutNotice ??= 'Tài khoản của bạn vừa đăng nhập trên thiết bị khác.';
    }
    DmE2eeVault.instance.clearMemoryCache();
    DmInboxState.reset();
    LivePresence.instance.reset();
    SessionCleanup.runAll();
    _user = null;
    _pending2fa = null;
    _pendingPassword = null;
    notifyListeners();
    AppNav.root('/login');
  }

  // ------------------------------------------------------------------ internals
  Future<void> _run(Future<void> Function() action) async {
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await action();
    } on ApiException catch (e) {
      _error = e.friendly;
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _applyAuth(AuthResult res, {bool syncPublicKey = true}) async {
    if (_user != null && _user!.id != res.user.id) {
      DmE2eeVault.instance.clearMemoryCache();
      DmInboxState.reset();
      LivePresence.instance.reset();
      SessionCleanup.runAll();
    }
    api.applySession(
      accessToken: res.accessToken,
      refreshToken: res.refreshToken,
    );
    try {
      await store.saveSession(
        accessToken: res.accessToken,
        refreshToken: res.refreshToken,
        userJson: jsonEncode(_userToJson(res.user)),
      );
    } catch (_) {
      // Restricted browser storage (e.g. Safari Private Mode) must not fail login.
    }
    await _applyUser(res.user);
    try {
      _connectSocket();
    } catch (_) {}
    if (syncPublicKey) {
      try {
        unawaited(
          DmE2eeVault.instance.publishPublicKeyIfNeeded(
            userId: res.user.id,
            api: api,
            store: store,
          ),
        );
      } catch (_) {}
    }
    unawaited(api.syncTime());
  }

  Future<void> _applyUser(User u) async {
    _user = u;
    try {
      await store.saveUserJson(jsonEncode(_userToJson(u)));
    } catch (_) {}
    settings.setGhostPreferred(u.ghostMode);
    notifyListeners();
  }

  void _connectSocket() {
    final token = api.accessToken;
    if (token == null || token.isEmpty) return;
    unawaited(socket.connect(token));
  }

  /// Re-auths the socket in-band after a token rotation (zero WebSocket drop).
  void refreshSocketAuth() {
    final token = api.accessToken;
    if (token == null || token.isEmpty) return;
    unawaited(socket.updateAuthToken(token));
  }

  /// Serialises the user for local caching without leaking server-only fields.
  Map<String, dynamic> _userToJson(User u) => <String, dynamic>{
    'id': u.id,
    'username': u.username,
    'displayName': u.displayName,
    'bio': u.bio,
    'avatarUrl': u.avatarUrl,
    'coverUrl': u.coverUrl,
    'role': u.role,
    'provider': u.provider,
    'diamonds': u.diamonds,
    'isUnlimitedDiamonds': u.isUnlimitedDiamonds,
    'isVfxTestAccount': u.isVfxTestAccount,
    'ghostMode': u.ghostMode,
    'isBanned': u.isBanned,
    'level': u.level,
    'xp': u.xp,
    'vipTier': u.vipTier,
    'vipPoints': u.vipPoints,
    'vipRechargedDiamonds': u.vipRechargedDiamonds,
    'followerCount': u.followerCount,
    'followingCount': u.followingCount,
    'isFollowing': u.isFollowing,
    'isLive': u.isLive,
    'liveRoomId': u.liveRoomId,
    'postsCount': u.postsCount,
    'createdAt': u.createdAt?.toIso8601String(),
  };

  void _onWalletUpdate(Map<String, dynamic> payload) {
    final current = _user;
    if (current == null || current.isUnlimitedDiamonds) return;
    final nextDiamonds = _intOf(payload['diamonds']);
    if (nextDiamonds == null || nextDiamonds < 0) return;
    if (nextDiamonds == current.diamonds) return;
    _user = current.copyWith(diamonds: nextDiamonds);
    unawaited(store.saveUserJson(jsonEncode(_userToJson(_user!))));
    notifyListeners();
  }

  void _onVipUpdate(Map<String, dynamic> payload) =>
      handleVipSocketEvent(payload, requireMatchingUserId: false);

  void _onVipUpgraded(Map<String, dynamic> payload) =>
      handleVipSocketEvent(payload, requireMatchingUserId: true);

  /// Applies a live `vip:update` or `vip:upgraded` socket frame to the signed-in
  /// user so VIP badges and tier progress refresh immediately without restart.
  void handleVipSocketEvent(
    Map<String, dynamic> payload, {
    bool requireMatchingUserId = false,
  }) {
    final current = _user;
    if (current == null) return;
    final rawUserId = payload['userId'];
    final eventUserId = rawUserId is String ? rawUserId.trim() : '';
    if (requireMatchingUserId && eventUserId != current.id) return;
    if (eventUserId.isNotEmpty && eventUserId != current.id) return;

    final profile = payload['profile'] is Map
        ? payload['profile'] as Map
        : null;
    final profileTier = profile?['tier'] is Map
        ? profile!['tier'] as Map
        : null;

    final nextTier =
        _intOf(payload['tier']) ??
        _intOf(payload['vipTier']) ??
        _intOf(profileTier?['level']);
    final nextPoints =
        _intOf(payload['points']) ??
        _intOf(payload['vipPoints']) ??
        _intOf(profile?['points']);

    if (nextTier == null && nextPoints == null) return;
    final resolvedTier = nextTier ?? current.vipTier;
    final resolvedPoints = nextPoints ?? current.vipPoints;
    if (resolvedTier == current.vipTier && resolvedPoints == current.vipPoints) {
      return;
    }

    _user = current.copyWith(vipTier: resolvedTier, vipPoints: resolvedPoints);
    unawaited(store.saveUserJson(jsonEncode(_userToJson(_user!))));
    notifyListeners();
  }

  static int? _intOf(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  @override
  void dispose() {
    api.onAuthLost = null;
    api.onTokenRefreshed = null;
    socket.onAuthError = null;
    socket.onSessionRevoked = null;
    for (final sub in _socketSubs) {
      unawaited(sub.cancel());
    }
    _socketSubs.clear();
    super.dispose();
  }
}

extension on SocketClient {
  Future<void> disposeAsync() async => disconnect();
}
