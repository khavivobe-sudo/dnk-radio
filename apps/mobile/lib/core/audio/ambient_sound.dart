import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../state/app_settings.dart';

/// Background ambience beds.
///
/// v3.12.0 — the beds are GONE. Both `amb_night.wav` (wind + crickets, which the
/// client reported as an irritating frog noise) and `amb_water.wav` played for the
/// whole session underneath every screen, including the live room. That reads as
/// undifferentiated noise rather than ambience, so the app no longer ships any
/// looping bed: the only audio is the room's actual audio and the one-shot UI SFX.
///
/// The enum is kept — with a single `none` member — so call sites that still name
/// a bed keep compiling; every one of them now resolves to "play nothing".
enum AmbientBed {
  /// No background bed. The default and only state.
  none(null);

  const AmbientBed(this.asset);

  /// Always null now: no asset is played.
  final String? asset;
}

/// A one-shot UI sound effect. All five are pre-cached on room entry (A2) so a
/// tap never pays the 40–120 ms `setSource` cost.
///
/// Note on [volume]: the WAV files themselves are now loudness-normalised to the
/// spec in `assets/audio/README_AUDIO.md` (−18 LUFS for tap/notif, −20 LUFS for
/// the silk rustle). That means the *service* must NOT apply per-file gain
/// multipliers any more — doing so would re-introduce exactly the 13 LU spread
/// the normalisation removed. Every one-shot SFX therefore plays at the single
/// [AmbientSound.sfxMasterVolume], so what the user hears is the mastered
/// loudness of the file.
enum UiSfx {
  /// Small heart burst when the listener taps the heart button.
  heart('audio/heart.m4a'),

  /// Generic tactile tap (tabs, buttons).
  tap('audio/ui_tap.m4a'),

  /// Seat promotion stinger.
  seatUp('audio/seat_up.m4a'),

  /// Soft glass bell — gate / tab changes.
  chime('audio/ui_chime.m4a'),

  /// Gift pop stinger.
  giftPop('audio/gift_pop.m4a');

  const UiSfx(this.asset);

  final String asset;
}

/// The sensory layer of DNK Radio: a very quiet, looped space bed plus a small
/// set of tactile interface sounds.
///
/// Behaviour:
///  * silent until the first user gesture ([wake]) — browsers and mobile OSes
///    both require a gesture before audio may start;
///  * cross-fades between beds in ~1.1 s, never hard-cuts;
///  * follows [AppSettings.soundEnabled] (persisted mute toggle) at the *service*
///    layer — muting really stops playback, it does not merely hide a button (A5);
///  * pauses when the app goes to the background and breathes back on resume;
///  * is completely fire-and-forget — a missing plugin (tests), a missing asset,
///    a browser autoplay block or a decode error is logged with the asset name
///    and ignored (A7).
///
/// The service is a lazily-created singleton so `main.dart` stays untouched:
/// the shell / login screen attach it on first build and wake it on the first
/// tap.
class AmbientSound with WidgetsBindingObserver {
  AmbientSound._();

  static final AmbientSound instance = AmbientSound._();

  // ------------------------------------------------------------------ tuning
  /// Perceived loudness of the space bed — intentionally just above silence.
  static const double bedVolume = 0.16;

  /// Single gain for every one-shot SFX.
  ///
  /// The WAVs are already mastered to the loudness spec (§2.1), so the app must
  /// not stack per-file multipliers on top — that would undo the normalisation.
  /// This value only trims the whole SFX bus so interface sounds stay polite
  /// under the room mix; relative loudness between files comes from the files.
  static const double sfxMasterVolume = 0.80;


  // ---------------------------------------------------------------- A3 tuning
  /// Maximum heart bursts per second (contract §2.4 A3: ≤ 6/s).
  static const int heartBurstsPerSecond = 6;

  /// Size of the rotating heart player pool (A3: never create a player per tap).
  static const int heartPoolSize = 3;

  // ------------------------------------------------------------------ state
  AppSettings? _settings;
  bool _observerAttached = false;
  bool _started = false;
  bool _muted = false;
  bool _prepared = false;
  Future<void>? _preparing;
  bool _disposed = false;

  AudioPlayer? _bedA;
  AudioPlayer? _bedB;
  AudioPlayer? _active;

  /// Round-robin pool for the heart burst (A3). Three players so a fast burst
  /// never cuts its own tail off, but never a new player per tap.
  final List<AudioPlayer> _heartPool = <AudioPlayer>[];
  int _heartCursor = 0;

  /// Single player for the remaining UI sounds (tap / chime / seat / gift pop).
  AudioPlayer? _sfx;

  AmbientBed _bed = AmbientBed.none;

  /// Rolling window of heart timestamps for the throttle (A3).
  final List<int> _heartStamps = <int>[];

  bool get isStarted => _started;
  bool get isMuted => _muted;
  AmbientBed get bed => _bed;

  /// `true` when at least one SFX asset failed to load — surfaced in debug so a
  /// missing asset is noticed instead of silently swallowed (A7).
  bool get hasSfxWarning => _sfxWarning;
  bool _sfxWarning = false;

  // -------------------------------------------------------------- lifecycle
  /// Binds the persisted preferences; call once from the app root.
  void attach(AppSettings settings) {
    if (identical(_settings, settings)) return;
    _settings?.removeListener(_onSettingsChanged);
    _settings = settings;
    settings.addListener(_onSettingsChanged);
    _muted = !settings.soundEnabled;
    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }
  }

  /// Starts the ambience. Must be called from / after a user gesture.
  /// Idempotent and safe to call from every tappable entry point.
  ///
  /// This also pre-loads the five hot SFX into the `AudioCache` (A2) so the
  /// first tap in the room is instant.
  void wake() {
    if (_disposed || _started) return;
    _started = true;
    // No ambient bed to start (v3.12.0): waking only unlocks + caches the SFX.
    unawaited(precacheSfx());
  }

  /// Switch the ambient bed.
  ///
  /// v3.12.0 — INERT. The app no longer ships a looping ambience bed: the client
  /// reported the night bed (`amb_night.wav`, wind + distant crickets) as an
  /// irritating frog noise that played under every screen, including the live
  /// room. All audio now comes from the room itself plus the one-shot UI SFX.
  ///
  /// Kept (rather than deleted) so existing call sites still compile; it always
  /// resolves to "no bed".
  void setBed(AmbientBed bed) {
    _bed = AmbientBed.none;
  }

  /// Previously mapped day/night onto the water/cricket beds. Now a no-op.
  void setDaylight(bool daylight) {
    // No ambient bed follows the day/night cycle any more (v3.12.0).
  }

  /// Persisted mute toggle (mirrored from [AppSettings.soundEnabled]).
  ///
  /// A5: muting is enforced here, inside the service — every `play*` entry point
  /// short-circuits on [_muted], so nothing can leak audio while the user has
  /// switched sound off. The haptic equivalent is fired by [playTap] & friends.
  void setMuted(bool muted) {
    if (_muted == muted) return;
    _muted = muted;
    if (muted) {
      unawaited(_stopAllSfx());
    }
  }

  /// Soft glass bell — gate / tab changes.
  Future<void> playChime() => playSfx(UiSfx.chime);

  /// Paper / silk rustle — walking through an arch into a room.
  Future<void> playPaper() => _playSfxAsset('audio/ui_paper.m4a', 0.26);

  /// Heart burst — throttled to [heartBurstsPerSecond] and served from a pool
  /// of exactly [heartPoolSize] players (A3).
  Future<void> playHeart() => playSfx(UiSfx.heart);

  /// Generic tactile tap.
  Future<void> playTap() => playSfx(UiSfx.tap);

  /// Seat-promotion stinger.
  Future<void> playSeatUp() => playSfx(UiSfx.seatUp);

  /// Gift pop stinger.
  Future<void> playGiftPop() => playSfx(UiSfx.giftPop);

  /// Plays an arbitrary [asset] once at [volume]. Never throws (A7).
  ///
  /// Respects the persisted mute flag at the service layer (A5) — when sound is
  /// switched off this is a no-op, so callers do not need their own guard.
  Future<void> playSfxAsset(String asset, {double volume = 1.0}) =>
      _playSfxAsset(asset, volume);

  /// A2: warm the five hot SFX into `AudioCache` once, when the room opens.
  ///
  /// Only the *cache* is warmed here (asset bytes decoded/copied); the players
  /// themselves are created lazily and reused, so this never allocates a native
  /// player just to preload. Safe to call repeatedly.
  Future<void> precacheSfx() async {
    if (_disposed) return;
    try {
      final cache = AudioCache.instance;
      for (final sfx in UiSfx.values) {
        try {
          await cache.load(sfx.asset);
        } catch (e) {
          _sfxWarning = true;
          debugPrint('AmbientSound.precache failed for "${sfx.asset}" (ignored): $e');
        }
      }
      if (!_sfxWarning) debugPrint('AmbientSound: 5 SFX cached from assets/audio/');
    } catch (e) {
      _sfxWarning = true;
      debugPrint('AmbientSound.precache failed (ignored): $e');
    }
  }

  /// Plays one of the pre-loaded [UiSfx] values, falling back gracefully.
  Future<void> playSfx(UiSfx sfx) async {
    // A3: the heart is on a strict rate limit; the others are not.
    if (sfx == UiSfx.heart) {
      if (!_allowHeartNow()) return;
      return _playHeartPooled(sfx);
    }
    return _playSfxAsset(sfx.asset, sfxMasterVolume);
  }

  /// A3 throttle: at most [heartBurstsPerSecond] in any rolling 1 s window.
  /// Also fires the haptic so a rate-limited tap still feels responsive (A5).
  bool _allowHeartNow() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _heartStamps.removeWhere((t) => now - t >= 1000);
    if (_heartStamps.length >= heartBurstsPerSecond) {
      HapticFeedback.selectionClick();
      return false;
    }
    _heartStamps.add(now);
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _pauseBeds();
    }
  }

  void _onSettingsChanged() {
    final settings = _settings;
    if (settings != null) setMuted(!settings.soundEnabled);
  }

  // ------------------------------------------------------------- preparation
  /// A1: an SFX context that never steals focus from the live room.
  ///
  /// `focus: none` + `usage: notification` means Android will not duck/pause the
  /// WebRTC room track when a chime plays, and iOS mixes instead of interrupting.
  /// This is deliberately *different* from the beds, which are long-form audio.
  ///
  /// Note: on iOS we use `ambient` **without** `mixWithOthers` — `ambient` already
  /// mixes and never interrupts other audio, and audioplayers asserts that
  /// `mixWithOthers` may only be combined with playback/playAndRecord/multiRoute.
  AudioContext _sfxAudioContext() {
    return AudioContext(
      android: const AudioContextAndroid(
        isSpeakerphoneOn: false,
        audioMode: AndroidAudioMode.normal,
        stayAwake: false,
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.notification,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
    );
  }

  /// Beds are long-form media that should keep playing with the screen off.
  AudioContext _bedAudioContext() {
    return AudioContextConfig(
      focus: AudioContextConfigFocus.mixWithOthers,
      respectSilence: false,
    ).build();
  }

  Future<void> _ensurePrepared() {
    if (_prepared) return Future<void>.value();
    final inFlight = _preparing;
    if (inFlight != null) return inFlight;
    return _preparing = _doPrepare().whenComplete(() => _preparing = null);
  }

  Future<void> _doPrepare() async {
    if (_disposed) return;
    try {
      final bedContext = _bedAudioContext();
      final sfxContext = _sfxAudioContext();
      final a = _bedA ??= AudioPlayer(playerId: 'dnk-amb-bed-a');
      final b = _bedB ??= AudioPlayer(playerId: 'dnk-amb-bed-b');
      final sfx = _sfx ??= AudioPlayer(playerId: 'dnk-amb-sfx');
      for (final player in <AudioPlayer>[a, b]) {
        try {
          await player.setAudioContext(bedContext);
        } catch (e) {
          debugPrint('AmbientSound: bed context unsupported (ignored): $e');
        }
      }
      try {
        await sfx.setAudioContext(sfxContext);
      } catch (e) {
        debugPrint('AmbientSound: sfx context unsupported (ignored): $e');
      }
      for (final player in <AudioPlayer>[a, b]) {
        try {
          await player.setReleaseMode(ReleaseMode.loop);
        } catch (e) {
          // Web ignores release modes — loop is handled by the bed itself.
          debugPrint('AmbientSound: loop mode unsupported (ignored): $e');
        }
      }
      try {
        await sfx.setReleaseMode(ReleaseMode.stop);
      } catch (e) {
        debugPrint('AmbientSound: stop mode unsupported (ignored): $e');
      }
      _prepared = true;
    } catch (e) {
      debugPrint('AmbientSound.prepare failed (ignored): $e');
    }
  }

  /// Lazily create the rotating heart pool (A3). Three players, all pre-armed
  /// with the same source so a burst never waits on `setSource`.
  Future<void> _ensureHeartPool() async {
    if (_heartPool.isNotEmpty || _disposed) return;
    for (var i = 0; i < heartPoolSize; i += 1) {
      try {
        final player = AudioPlayer(playerId: 'dnk-heart-$i');
        await player.setAudioContext(_sfxAudioContext());
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setSource(AssetSource(UiSfx.heart.asset));
        _heartPool.add(player);
      } catch (e) {
        debugPrint('AmbientSound: heart pool player $i unavailable (ignored): $e');
      }
    }
  }

  // ---------------------------------------------------------------- playback
  void _pauseBeds() {
    final active = _active;
    if (active == null) return;
    try {
      unawaited(active.pause());
    } catch (_) {}
  }

  /// Shared one-shot path for every non-heart SFX. Never throws (A7): a missing
  /// asset or an unsupported platform is logged *with the asset name*.
  Future<void> _playSfxAsset(String asset, double volume) async {
    // A5: enforce the user preference here, not in the widgets.
    if (_disposed || _muted) return;
    try {
      await _ensurePrepared();
      final sfx = _sfx;
      if (sfx == null || _disposed || _muted) return;
      await sfx.stop();
      await sfx.setVolume(volume);
      await sfx.play(AssetSource(asset));
    } catch (e) {
      _sfxWarning = true;
      debugPrint('AmbientSound.sfx("$asset") failed (ignored): $e');
    }
  }

  /// Heart burst from the rotating pool (A3) — no player allocation per tap.
  Future<void> _playHeartPooled(UiSfx sfx) async {
    if (_disposed || _muted) return;
    HapticFeedback.selectionClick();
    try {
      await _ensurePrepared();
      await _ensureHeartPool();
      if (_heartPool.isEmpty || _disposed || _muted) {
        // Pool could not be built (web/unsupported) → degrade to the shared one.
        await _playSfxAsset(sfx.asset, sfxMasterVolume);
        return;
      }
      final player = _heartPool[_heartCursor % _heartPool.length];
      _heartCursor = (_heartCursor + 1) % math.max(1, _heartPool.length);
      await player.stop();
      await player.setVolume(sfxMasterVolume);
      await player.resume();
    } catch (e) {
      _sfxWarning = true;
      debugPrint('AmbientSound.heart failed (ignored): $e');
    }
  }

  Future<void> _stopAllSfx() async {
    try {
      await _sfx?.stop();
    } catch (_) {}
    for (final player in _heartPool) {
      try {
        await player.stop();
      } catch (_) {}
    }
  }

  /// Releases every player. The singleton lives for the process lifetime, so
  /// this is only used by tests / hot-restart teardown.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
    _settings?.removeListener(_onSettingsChanged);
    _settings = null;
    for (final player in <AudioPlayer?>[_sfx, ..._heartPool]) {
      try {
        await player?.dispose();
      } catch (_) {}
    }
    _sfx = null;
    _heartPool.clear();
    _prepared = false;
  }
}
