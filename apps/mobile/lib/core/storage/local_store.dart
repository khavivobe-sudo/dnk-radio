import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Backend abstraction for hardware-backed encrypted token & key storage on Android.
abstract interface class SecureTokenStorage {
  Future<Map<String, String>> readAll();
  Future<void> writeAll(Map<String, String> entries);
  Future<void> deleteKeys(List<String> keys);
}

class _MethodChannelSecureTokenStorage implements SecureTokenStorage {
  const _MethodChannelSecureTokenStorage();

  static const MethodChannel _channel =
      MethodChannel('app.dnkradio/secure_storage');

  @override
  Future<Map<String, String>> readAll() async {
    final raw = await _channel.invokeMapMethod<String, dynamic>('readAll');
    if (raw == null || raw.isEmpty) return <String, String>{};
    final out = <String, String>{};
    raw.forEach((k, v) {
      if (v is String) out[k] = v;
    });
    return out;
  }

  @override
  Future<void> writeAll(Map<String, String> entries) async {
    if (entries.isEmpty) return;
    await _channel.invokeMethod<bool>(
      'writeAll',
      <String, Object?>{'entries': entries},
    );
  }

  @override
  Future<void> deleteKeys(List<String> keys) async {
    if (keys.isEmpty) return;
    await _channel.invokeMethod<bool>(
      'deleteKeys',
      <String, Object?>{'keys': keys},
    );
  }
}

/// Small typed wrapper over `shared_preferences` (plus Android Keystore AES-GCM
/// via `app.dnkradio/secure_storage` on Android) for tokens and local settings.
///
/// On Android, auth tokens (`dnk.access_token`, `dnk.refresh_token`) and DM
/// E2EE private key rings (`dnk_e2ee_*`) are encrypted in Android Keystore
/// AES-256-GCM and any legacy plaintext `SharedPreferences` copies are
/// transparently migrated and wiped on [open]. On Web, `SharedPreferences`
/// (`localStorage`) continues to be used because Web has no Keystore enclave.
class LocalStore {
  LocalStore(
    this._prefs, {
    this.scope = '',
    this.secureStorage,
  });

  final SharedPreferences _prefs;
  @visibleForTesting
  final SecureTokenStorage? secureStorage;
  final Map<String, String> _secureCache = <String, String>{};
  bool _useNativeSecure = false;

  /// Optional key prefix so two browser tabs can hold two different sessions.
  ///
  /// Browsers share `localStorage` per origin, so opening two tabs as two
  /// accounts normally means the second login overwrites the first. When [scope]
  /// is non-empty every session key is prefixed with `dnk.s<scope>.`, giving each
  /// tab its own isolated token store. Preferences (sound, theme, …) are NOT
  /// scoped: those describe the device, not the account.
  final String scope;

  String _k(String key) => scope.isEmpty ? key : 'dnk.s$scope.$key';

  @visibleForTesting
  bool get isSecureStorageActive => _useNativeSecure;

  static bool _isProtectedStorageKey(String fullKey) =>
      fullKey == _kAccess ||
      fullKey == _kRefresh ||
      fullKey.endsWith('.$_kAccess') ||
      fullKey.endsWith('.$_kRefresh') ||
      fullKey.startsWith('dnk_e2ee_') ||
      fullKey.contains('.dnk_e2ee_');

  static bool get _isFlutterTestBinding =>
      ServicesBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');

  static bool get _shouldAttemptNativeSecure =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !_isFlutterTestBinding;

  static Future<LocalStore> open({
    String scope = '',
    @visibleForTesting SecureTokenStorage? secureStorage,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = secureStorage ??
        (_shouldAttemptNativeSecure
            ? const _MethodChannelSecureTokenStorage()
            : null);
    final store = LocalStore(prefs, scope: scope, secureStorage: backend);
    await store._initSecureStorage();
    return store;
  }

  Future<void> _initSecureStorage() async {
    final backend = secureStorage;
    if (backend == null) return;
    try {
      final loaded = await backend.readAll().timeout(const Duration(seconds: 2));
      _secureCache
        ..clear()
        ..addAll(loaded);
      _useNativeSecure = true;

      // Transparently migrate any legacy plaintext tokens or E2EE key rings out
      // of SharedPreferences and wipe the plaintext copies once persisted.
      final toMigrate = <String, String>{};
      final toRemoveFromPrefs = <String>[];
      for (final fullKey in _prefs.getKeys().toList(growable: false)) {
        if (!_isProtectedStorageKey(fullKey)) continue;
        toRemoveFromPrefs.add(fullKey);
        final legacyVal = _prefs.getString(fullKey);
        if (legacyVal != null &&
            legacyVal.isNotEmpty &&
            !_secureCache.containsKey(fullKey)) {
          toMigrate[fullKey] = legacyVal;
        }
      }
      if (toMigrate.isNotEmpty) {
        await backend.writeAll(toMigrate).timeout(const Duration(seconds: 2));
        _secureCache.addAll(toMigrate);
      }
      for (final k in toRemoveFromPrefs) {
        await _prefs.remove(k);
      }
    } on MissingPluginException {
      // Test / desktop host without native Android Activity channel.
      _useNativeSecure = false;
    } on PlatformException {
      // Never lock out boot if an OEM keystore throws transiently.
      _useNativeSecure = false;
    } on TimeoutException {
      // Never hang app bootstrap if a platform channel stalls.
      _useNativeSecure = false;
    }
  }

  static const _kAccess = 'dnk.access_token';
  static const _kRefresh = 'dnk.refresh_token';
  static const _kUser = 'dnk.user_json';
  static const _kDevice = 'dnk.device_id';
  static const _kSound = 'dnk.settings.sound';
  static const _kGiftSfx = 'dnk.settings.gift_sfx';
  static const _kHaptics = 'dnk.settings.haptics';
  static const _kQuality = 'dnk.settings.audio_quality';
  static const _kLatencyMode = 'dnk.settings.latency_mode';
  static const _kNotifications = 'dnk.settings.notifications';
  static const _kGhost = 'dnk.settings.ghost';
  static const _kSplashSeen = 'dnk.splash_seen';

  // ---- appearance / “Tuỳ biến giao diện”
  static const _kAccent = 'dnk.settings.appearance.accent';
  static const _kBubble = 'dnk.settings.appearance.bubble';
  static const _kTextSize = 'dnk.settings.appearance.text_size';
  static const _kMotion = 'dnk.settings.appearance.motion';
  static const _kAurora = 'dnk.settings.appearance.aurora';

  String? get accessToken {
    final key = _k(_kAccess);
    if (_useNativeSecure) return _secureCache[key];
    return _prefs.getString(key);
  }

  String? get refreshToken {
    final key = _k(_kRefresh);
    if (_useNativeSecure) return _secureCache[key];
    return _prefs.getString(key);
  }

  String? get rawUserJson => _prefs.getString(_k(_kUser));

  Future<void> _fallbackDisableNativeSecure(Map<String, String> newEntries) async {
    _useNativeSecure = false;
    _secureCache.addAll(newEntries);
    for (final entry in _secureCache.entries) {
      await _prefs.setString(entry.key, entry.value);
    }
  }

  Future<void> saveSession({
    required String accessToken,
    String? refreshToken,
    String? userJson,
  }) async {
    final ak = _k(_kAccess);
    final rk = _k(_kRefresh);
    if (_useNativeSecure && secureStorage != null) {
      final entries = <String, String>{ak: accessToken};
      if (refreshToken != null) entries[rk] = refreshToken;
      try {
        await secureStorage!.writeAll(entries).timeout(const Duration(seconds: 2));
        _secureCache.addAll(entries);
        await _prefs.remove(ak);
        await _prefs.remove(rk);
      } on PlatformException {
        await _fallbackDisableNativeSecure(entries);
      } on MissingPluginException {
        await _fallbackDisableNativeSecure(entries);
      } on TimeoutException {
        await _fallbackDisableNativeSecure(entries);
      }
    } else {
      await _prefs.setString(ak, accessToken);
      if (refreshToken != null) await _prefs.setString(rk, refreshToken);
    }
    if (userJson != null) await _prefs.setString(_k(_kUser), userJson);
  }

  Future<void> saveUserJson(String json) => _prefs.setString(_k(_kUser), json);

  Future<void> clearSession() async {
    final ak = _k(_kAccess);
    final rk = _k(_kRefresh);
    _secureCache.remove(ak);
    _secureCache.remove(rk);
    if (_useNativeSecure && secureStorage != null) {
      try {
        await secureStorage!.deleteKeys(<String>[ak, rk]);
      } on PlatformException {
        // Best-effort clear; in-memory cache and prefs are still wiped below.
      } on MissingPluginException {
        // Ignore on non-native hosts.
      }
    }
    await _prefs.remove(ak);
    await _prefs.remove(rk);
    await _prefs.remove(_k(_kUser));
  }

  // ------------------------------------------------------------------ device id
  String get deviceId {
    var id = _prefs.getString(_kDevice);
    if (id == null || id.isEmpty) {
      id = _generateDeviceId();
      _prefs.setString(_kDevice, id);
    }
    return id;
  }

  static String _generateDeviceId() {
    math.Random rng;
    try {
      rng = math.Random.secure();
    } catch (_) {
      rng = math.Random();
    }
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'dev-$hex';
  }

  // ------------------------------------------------------------------ settings
  bool get soundEnabled => _prefs.getBool(_kSound) ?? true;
  Future<void> setSoundEnabled(bool v) => _prefs.setBool(_kSound, v);

  bool get giftSfxEnabled => _prefs.getBool(_kGiftSfx) ?? true;
  Future<void> setGiftSfxEnabled(bool v) => _prefs.setBool(_kGiftSfx, v);

  bool get hapticsEnabled => _prefs.getBool(_kHaptics) ?? true;
  Future<void> setHapticsEnabled(bool v) => _prefs.setBool(_kHaptics, v);

  /// `low` | `balanced` | `high` — maps to jitter-buffer / sample-rate policy.
  String get audioQuality => _prefs.getString(_kQuality) ?? 'high';
  Future<void> setAudioQuality(String v) => _prefs.setString(_kQuality, v);

  /// `ultra` | `balanced` | `stable` — the live-mic latency mode.
  ///
  /// Separate from [audioQuality] because they answer different questions:
  /// `latencyMode` is "how much delay can you tolerate in a live conversation",
  /// `audioQuality` is "how much bandwidth may ambient/playback audio use".
  String get latencyMode => _prefs.getString(_kLatencyMode) ?? 'balanced';
  Future<void> setLatencyMode(String v) => _prefs.setString(_kLatencyMode, v);

  bool get notificationsEnabled => _prefs.getBool(_kNotifications) ?? true;
  Future<void> setNotificationsEnabled(bool v) => _prefs.setBool(_kNotifications, v);

  bool get ghostModePreferred => _prefs.getBool(_kGhost) ?? true;
  Future<void> setGhostModePreferred(bool v) => _prefs.setBool(_kGhost, v);

  // ---- appearance (Tuỳ biến giao diện)
  /// Id of the chosen accent palette (see `core/theme/accent_palette.dart`).
  String? get accentPaletteId => _prefs.getString(_kAccent);
  Future<void> setAccentPaletteId(String v) => _prefs.setString(_kAccent, v);

  /// Id of the chosen chat bubble style.
  String? get bubbleStyleId => _prefs.getString(_kBubble);
  Future<void> setBubbleStyleId(String v) => _prefs.setString(_kBubble, v);

  /// Id of the chosen chat text size.
  String? get chatTextSizeId => _prefs.getString(_kTextSize);
  Future<void> setChatTextSizeId(String v) => _prefs.setString(_kTextSize, v);

  bool get motionEffectsEnabled => _prefs.getBool(_kMotion) ?? true;
  Future<void> setMotionEffectsEnabled(bool v) => _prefs.setBool(_kMotion, v);

  bool get auroraEnabled => _prefs.getBool(_kAurora) ?? true;
  Future<void> setAuroraEnabled(bool v) => _prefs.setBool(_kAurora, v);

  // ---- feature-flag overrides (v4.1) -----------------------------------
  //
  // Stored under `flags.<key>` in the same preferences bucket. Kept as three narrow
  // helpers rather than exposing the raw SharedPreferences: a flag override is a
  // QA/developer affordance, and nothing else in the app should be tempted to read
  // arbitrary preference keys.
  //
  // Returns null when there is no override, so `FeatureFlags` can fall through to
  // the backend value and then to the compile-time default.
  bool? flagOverride(String key) => _prefs.getBool('flags.$key');

  Future<void> setFlagOverride(String key, bool value) => _prefs.setBool('flags.$key', value);

  Future<void> clearFlagOverride(String key) => _prefs.remove('flags.$key');

  bool get splashSeen => _prefs.getBool(_kSplashSeen) ?? false;
  Future<void> setSplashSeen(bool v) => _prefs.setBool(_kSplashSeen, v);

  // ------------------------------------------------------------------ server
  static const _kServerApi = 'dnk.server.api';
  static const _kServerWs = 'dnk.server.ws';

  String? get serverApiUrl => _prefs.getString(_kServerApi);
  String? get serverWsUrl => _prefs.getString(_kServerWs);

  Future<void> saveServerEndpoints({required String api, required String ws}) async {
    await _prefs.setString(_kServerApi, api);
    await _prefs.setString(_kServerWs, ws);
  }

  // ------------------------------------------------------------------ search
  static const _kRecentSearch = 'dnk.search.recent';

  List<String> get recentSearches {
    final list = _prefs.getStringList(_kRecentSearch);
    return list == null ? const <String>[] : List<String>.from(list);
  }

  Future<void> addRecentSearch(String term) async {
    final t = term.trim();
    if (t.isEmpty) return;
    final list = recentSearches.where((e) => e.toLowerCase() != t.toLowerCase()).toList();
    list.insert(0, t);
    if (list.length > 12) list.removeRange(12, list.length);
    await _prefs.setStringList(_kRecentSearch, list);
  }

  Future<void> clearRecentSearches() => _prefs.remove(_kRecentSearch);

  // ------------------------------------------------------------------ e2ee / generic
  String? getString(String key) {
    final fullKey = _k(key);
    if (_useNativeSecure && _isProtectedStorageKey(fullKey)) {
      return _secureCache[fullKey];
    }
    return _prefs.getString(fullKey);
  }

  Future<void> setString(String key, String value) async {
    final fullKey = _k(key);
    if (_useNativeSecure &&
        secureStorage != null &&
        _isProtectedStorageKey(fullKey)) {
      final entries = <String, String>{fullKey: value};
      try {
        await secureStorage!.writeAll(entries).timeout(const Duration(seconds: 2));
        _secureCache[fullKey] = value;
        await _prefs.remove(fullKey);
        return;
      } on PlatformException {
        await _fallbackDisableNativeSecure(entries);
        return;
      } on MissingPluginException {
        await _fallbackDisableNativeSecure(entries);
        return;
      } on TimeoutException {
        await _fallbackDisableNativeSecure(entries);
        return;
      }
    }
    await _prefs.setString(fullKey, value);
  }
}
