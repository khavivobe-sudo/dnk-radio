import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// Small typed wrapper over `shared_preferences` for tokens and local settings.
///
/// Tokens live here (not in a secure enclave) because the app must work on web
/// too; the refresh token is short-lived and revocable server-side, and every
/// device is fingerprinted server-side.
class LocalStore {
  LocalStore(this._prefs, {this.scope = ''});

  final SharedPreferences _prefs;

  /// Optional key prefix so two browser tabs can hold two different sessions.
  ///
  /// Browsers share `localStorage` per origin, so opening two tabs as two
  /// accounts normally means the second login overwrites the first. When [scope]
  /// is non-empty every session key is prefixed with `dnk.s<scope>.`, giving each
  /// tab its own isolated token store. Preferences (sound, theme, …) are NOT
  /// scoped: those describe the device, not the account.
  final String scope;

  String _k(String key) => scope.isEmpty ? key : 'dnk.s$scope.$key';

  static Future<LocalStore> open({String scope = ''}) async =>
      LocalStore(await SharedPreferences.getInstance(), scope: scope);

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

  String? get accessToken => _prefs.getString(_k(_kAccess));
  String? get refreshToken => _prefs.getString(_k(_kRefresh));
  String? get rawUserJson => _prefs.getString(_k(_kUser));

  Future<void> saveSession({
    required String accessToken,
    String? refreshToken,
    String? userJson,
  }) async {
    await _prefs.setString(_k(_kAccess), accessToken);
    if (refreshToken != null) await _prefs.setString(_k(_kRefresh), refreshToken);
    if (userJson != null) await _prefs.setString(_k(_kUser), userJson);
  }

  Future<void> saveUserJson(String json) => _prefs.setString(_k(_kUser), json);

  Future<void> clearSession() async {
    await _prefs.remove(_k(_kAccess));
    await _prefs.remove(_k(_kRefresh));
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
  String? getString(String key) => _prefs.getString(_k(key));
  Future<void> setString(String key, String value) => _prefs.setString(_k(key), value);
}
