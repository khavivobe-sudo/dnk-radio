import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Contract the gift audio service uses to duck the live room while a gift
/// sting plays (§2.4 A4: room volume → 0.3 over 200 ms, back to 1.0 over 600 ms).
///
/// Kept as an abstract hook (like [LiveAudioSession] in `mini_player.dart`) so
/// the gift layer never imports the WebRTC engine directly. Register the real
/// implementation once at startup with [GiftSoundService.attachDucker].
abstract class GiftRoomDucker {
  /// Fade the room output to [volume] over [duration].
  Future<void> duckTo(double volume, Duration duration);

  /// Restore the room output to full volume over [duration].
  Future<void> unduck(Duration duration);
}

/// Low-latency, never-throwing gift audio.
///
/// Two dedicated [AudioPlayer]s are kept warm:
///  * `_music` — the Chang'e theme, pre-decoded with `setSource` so the first
///    frame of the gift animation and the first note land together. It plays
///    the client's song from a drop-in slot when present
///    ([clientIntroAsset]) and falls back to our generated track
///    ([changEAsset]) otherwise;
///  * `_sfx`   — short stingers for the small gifts, in low-latency mode.
///
/// The gift overlay calls [playGiftSound] exactly when its synchronized visual
/// starts, so audio and animation share a single clock anchor
/// (`GiftEvent.startsAtMs`).
///
/// Everything is wrapped: a missing platform plugin (tests / unsupported
/// platform), a browser auto-play block or a decode failure must never break
/// the live room. Audio is a garnish on top of the visual, not a dependency.
class GiftSoundService {
  GiftSoundService._();

  static final GiftSoundService instance = GiftSoundService._();

  // ------------------------------------------------------------------ assets
  /// `AssetSource` paths are relative to the `assets/` prefix (AudioCache).
  ///
  /// v7.1 — the assets are `.m4a` (AAC-LC 72 kbps mono) instead of `.wav`. The
  /// 16-bit PCM originals were about 7× larger for no audible gain on a 1–3 s
  /// sound effect, and they were 7.3 MB of a mobile download. Only `.m4a` is
  /// probed; there is no fallback because there is no other file in the bundle.
  ///
  /// COPYRIGHT (2026-11-03): `sa_vao_nguy_hiem_intro.wav` was REMOVED from the
  /// bundle. A legal audit proved it was the reference client's TikTok clip
  /// audio re-exported (waveform correlation 1.000000), i.e. third-party
  /// copyrighted material. Gift audio now uses [changEAsset] only — a track
  /// synthesised from scratch by `04-tools/gen_audio.py` (verified independent,
  /// correlation ≈ 0.002 against the clip). Do NOT re-add any file derived from
  /// that reference video; see `03-docs/ASSET_LICENSE_AUDIT.md`.
  static const List<String> clientIntroAssets = <String>[];
  static const String changEAsset = 'audio/chang_e_moon.m4a';
  static const String giftPopAsset = 'audio/gift_pop.m4a';
  static const String heartAsset = 'audio/heart.m4a';
  static const String fireworksAsset = 'audio/fireworks.m4a';
  static const String countrysideAsset = 'audio/canhdong_night.m4a';
  static const String meadowWindAsset = 'audio/canhdong_gio.m4a';
  static const String memoryRainAsset = 'audio/mua_saobang.m4a';
  static const String moonCoupleAsset = 'audio/capdoi_tinhyeu.m4a';
  static const String grandFireworksAsset = 'audio/phaohoa_ruc_ro.m4a';
  static const String confessionAsset = 'audio/totinh_langman.m4a';
  static const String cosmicGalaxyAsset = 'audio/vutru_nganha.m4a';
  static const String autumnMemoryAsset = 'audio/hoiuc_muathu.m4a';
  static const String loveStoryAsset = 'audio/chuyendoita.m4a';
  static const String fairyCastleAsset = 'audio/thienduong_cotich.m4a';
  static const String neonSupercarAsset = 'audio/sieuxe_neon.m4a';
  static const String royalYachtAsset = 'audio/duthuyen_hoanggia.m4a';
  static const String lightDragonAsset = 'audio/rong_anhsang.m4a';
  static const String dnkUniverseAsset = 'audio/dnk_universe.m4a';
  // v6.3 Small-Tier Combo SFX stingers (low-latency, never ducks DJ voice)
  static const String redRoseAsset = 'audio/hoahong.m4a';
  static const String heartClusterAsset = 'audio/timbay.m4a';
  static const String loveBalloonAsset = 'audio/bongbay_tinhyeu.m4a';
  static const String ringBoxAsset = 'audio/hopnhan_nho.m4a';

  /// Full room volume the duck restores to (A4).
  static const double roomFullVolume = 1.0;

  /// Duck target while a gift theme plays (A4: 25–35 % → 0.3).
  static const double roomDuckVolume = 0.3;

  static const Duration roomDuckFade = Duration(milliseconds: 200);
  static const Duration roomUnduckFade = Duration(milliseconds: 600);

  // ------------------------------------------------------------------ state
  AudioPlayer? _music;
  AudioPlayer? _sfx;
  Future<void>? _preloadFuture;
  bool _preloaded = false;
  bool _muted = false;
  bool _disposed = false;

  /// A4: the room ducker, registered from the live layer at startup.
  GiftRoomDucker? _ducker;

  /// Set while a gift theme is playing so [stop]/[dispose] can restore the room
  /// exactly once (A4 — never leave the room stuck at 0.3).
  bool _ducked = false;
  StreamSubscription<void>? _musicCompleteSub;
  Timer? _unduckTimer;
  /// A4: how long the current sting will run, learned from the decoded stream.
  /// `null` until the platform reports a duration (web often does not).
  Duration? _musicDuration;
  StreamSubscription<Duration>? _durationSub;

  /// Which client song file is actually bundled (`null` while unknown / absent).
  String? _clientIntroResolved;
  bool _clientIntroProbed = false;

  /// Bumped on every play/stop so an in-flight async start can be abandoned.
  int _generation = 0;

  bool get isMuted => _muted;
  bool get isPreloaded => _preloaded;
  bool get isDucking => _ducked;

  /// Registers the live-room volume hook used for ducking (A4). Call once after
  /// the live engine exists; safe to call again to replace it.
  void attachDucker(GiftRoomDucker? ducker) {
    _ducker = ducker;
  }

  // ------------------------------------------------------------------ preload
  /// Warms the audio cache and prepares both players. Idempotent, safe to call
  /// from `initState` of the live room and from the gift overlay.
  Future<void> preload() {
    if (_disposed || _preloaded) return Future<void>.value();
    final inFlight = _preloadFuture;
    if (inFlight != null) return inFlight;
    return _preloadFuture = _doPreload().whenComplete(() {
      _preloadFuture = null;
    });
  }

  Future<void> _doPreload() async {
    if (_disposed) return;
    try {
      final music = _music ??= AudioPlayer(playerId: 'dnk-gift-music');
      final sfx = _sfx ??= AudioPlayer(playerId: 'dnk-gift-sfx');

      // A1-style separation: the gift sting mixes with the room but never takes
      // audio focus away from the WebRTC room track.
      final ctx = AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          audioMode: AndroidAudioMode.normal,
          stayAwake: false,
          contentType: AndroidContentType.music,
          usageType: AndroidUsageType.media,
          audioFocus: AndroidAudioFocus.none,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: <AVAudioSessionOptions>{AVAudioSessionOptions.mixWithOthers},
        ),
      );
      try {
        await music.setAudioContext(ctx);
      } catch (e) {
        debugPrint('GiftSoundService: music context unsupported (ignored): $e');
      }
      try {
        await sfx.setAudioContext(ctx);
      } catch (e) {
        debugPrint('GiftSoundService: sfx context unsupported (ignored): $e');
      }

      try {
        await music.setReleaseMode(ReleaseMode.stop);
      } catch (e) {
        debugPrint('GiftSoundService: music release mode (ignored): $e');
      }
      try {
        await sfx.setReleaseMode(ReleaseMode.stop);
        await sfx.setPlayerMode(PlayerMode.lowLatency);
      } catch (e) {
        // lowLatency is Android-only; fall back to mediaPlayer silently.
        debugPrint('GiftSoundService: lowLatency unavailable (ignored): $e');
        try {
          await sfx.setPlayerMode(PlayerMode.mediaPlayer);
        } catch (_) {}
      }

      // A6: restore the room when the theme finishes on its own — the old code
      // only restored it when stop() happened to be called.
      _musicCompleteSub?.cancel();
      _musicCompleteSub = music.onPlayerComplete.listen((_) {
        _unduckRoom();
        // A6: release the player once the sting is over so the native handle
        // does not stay alive for the rest of the session.
        unawaited(_releaseMusicPlayer());
      });

      // A4: learn the sting duration in the background (non-blocking — a slow
      // platform must not delay preload). Used to restore the room exactly when
      // the theme ends.
      _durationSub?.cancel();
      _durationSub = music.onDurationChanged.listen((d) {
        if (d > Duration.zero) _musicDuration = d;
      });

      // Decode now so the first play has no preparation gap. The client's song
      // is the primary music source when it exists in the bundle.
      final clientIntro = await _resolveClientIntro();
      if (clientIntro != null) {
        await _prime(music, clientIntro);
      }
      // Prime every music asset: each `setSource` puts the bytes in the
      // AudioCache, so the first gift of each kind does not stutter while a
      // 1.2 MB WAV is read off disk. The player itself is reset by _startMusic.
      await _prime(music, changEAsset);
      await _prime(music, countrysideAsset);
      await _prime(music, fireworksAsset);
      await _prime(music, meadowWindAsset);
      await _prime(music, memoryRainAsset);
      await _prime(music, moonCoupleAsset);
      await _prime(music, grandFireworksAsset);
      await _prime(music, confessionAsset);
      await _prime(music, cosmicGalaxyAsset);
      await _prime(music, autumnMemoryAsset);
      await _prime(music, loveStoryAsset);
      await _prime(music, fairyCastleAsset);
      await _prime(music, neonSupercarAsset);
      await _prime(music, royalYachtAsset);
      await _prime(music, lightDragonAsset);
      await _prime(music, dnkUniverseAsset);
      await _prime(sfx, giftPopAsset);
      await _prime(sfx, heartAsset);
      await _prime(sfx, redRoseAsset);
      await _prime(sfx, heartClusterAsset);
      await _prime(sfx, loveBalloonAsset);
      await _prime(sfx, ringBoxAsset);

      _preloaded = true;
    } catch (e) {
      debugPrint('GiftSoundService.preload failed: $e');
    }
  }

  /// A8: probes the asset bundle once for the client's track using the generated
  /// [AssetManifest] (never a speculative `rootBundle.load`, which would fire a
  /// real 404 on web). Returns null when it is not bundled.
  Future<String?> _resolveClientIntro() async {
    if (_clientIntroProbed) return _clientIntroResolved;
    _clientIntroProbed = true;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      for (final candidate in clientIntroAssets) {
        if (assets.contains('assets/$candidate')) {
          _clientIntroResolved = candidate;
          return candidate;
        }
      }
    } catch (e) {
      // No manifest (tests / old engine): fall back to the generated theme.
      debugPrint('GiftSoundService: asset manifest unavailable (ignored): $e');
    }
    _clientIntroResolved = null;
    return null;
  }

  Future<void> _prime(AudioPlayer player, String asset) async {
    try {
      await player.setSource(AssetSource(asset));
    } catch (e) {
      // Some platforms (web, older engines) refuse to set a source without a
      // user gesture — that is fine, [play] retries lazily.
      debugPrint('GiftSoundService: prime "$asset" deferred (ignored): $e');
    }
  }

  // ------------------------------------------------------------------ playback
  /// Plays the stinger for [code] (`hangnga` → the 12 s theme, start at 0).
  ///
  /// Returns as soon as playback is *requested*; it never throws and never
  /// blocks the animation start on audio work.
  Future<void> play(String code) async {
    if (_muted || _disposed) return;
    final track = _Track.forGift(code);
    final generation = ++_generation;
    try {
      await preload();
      if (_muted || _disposed || generation != _generation) return;

      if (track.isMusic) {
        await _startMusic(track, generation);
      } else {
        await _startSfx(track, generation);
      }
    } catch (e) {
      debugPrint('GiftSoundService.play($code) failed: $e');
    }
  }

  Future<void> _startMusic(_Track track, int generation) async {
    final player = _music;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    if (_muted || _disposed || generation != _generation) return;

    // A4: duck the room *before* the first note so there is no moment where the
    // sting and the full-volume room compete.
    await _duckRoom();

    // Client's reference song first (`.wav`), otherwise the generated track.
    // Both always start at 0 and neither can throw.
    final clientIntro = await _resolveClientIntro();
    final candidates = <String>[
      ?clientIntro,
      track.asset,
    ];
    var started = false;
    for (final asset in candidates) {
      if (_muted || _disposed || generation != _generation) {
        await _unduckRoom();
        return;
      }
      try {
        await player.setSource(AssetSource(asset));
        await player.seek(Duration.zero);
        await player.setVolume(track.volume);
        await player.resume();
        started = true;
        break;
      } catch (e) {
        debugPrint('GiftSoundService: "$asset" unavailable ($e)');
      }
    }
    if (!started) {
      // Nothing could play → never leave the room ducked.
      await _unduckRoom();
      return;
    }
    _scheduleUnduck(track);
  }

  /// A4: restores full room volume when the sting ends. Prefers the decoded
  /// duration; falls back to a hard cap so the room can never stay quiet.
  void _scheduleUnduck(_Track track) {
    _unduckTimer?.cancel();
    final dur = _musicDuration ?? Duration(milliseconds: track.fallbackDurationMs);
    final safe = dur > const Duration(seconds: 30) ? const Duration(seconds: 30) : dur;
    _unduckTimer = Timer(safe + roomUnduckFade, () {
      _unduckTimer = null;
      _unduckRoom();
    });
  }

  Future<void> _startSfx(_Track track, int generation) async {
    final player = _sfx;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    if (_muted || _disposed || generation != _generation) return;
    try {
      // `play` re-asserts the source; the AudioCache already holds the bytes.
      await player.play(
        AssetSource(track.asset),
        volume: track.volume,
      );
    } catch (e) {
      debugPrint('GiftSoundService sfx failed: $e');
    }
  }

  // ------------------------------------------------------------------ ducking
  Future<void> _duckRoom() async {
    final ducker = _ducker;
    if (ducker == null) return;
    if (_ducked) return;
    _ducked = true;
    try {
      await ducker.duckTo(roomDuckVolume, roomDuckFade);
    } catch (e) {
      debugPrint('GiftSoundService: room duck failed (ignored): $e');
    }
  }

  Future<void> _unduckRoom() async {
    _unduckTimer?.cancel();
    _unduckTimer = null;
    final ducker = _ducker;
    if (ducker == null || !_ducked) return;
    _ducked = false;
    try {
      await ducker.unduck(roomUnduckFade);
    } catch (e) {
      debugPrint('GiftSoundService: room unduck failed (ignored): $e');
    }
  }

  /// Stops every gift sound (leaving the room, muting, effect finished).
  Future<void> stop() async {
    _generation++;
    await _unduckRoom();
    try {
      await _music?.stop();
    } catch (e) {
      debugPrint('GiftSoundService: music stop failed (ignored): $e');
    }
    try {
      await _sfx?.stop();
    } catch (e) {
      debugPrint('GiftSoundService: sfx stop failed (ignored): $e');
    }
  }

  /// A6: `AudioPlayer.release()` frees the native decoder while keeping the
  /// object reusable; used once a music sting has finished so a long session
  /// does not hold a decoded 14 s track for ever.
  Future<void> _releaseMusicPlayer() async {
    final player = _music;
    if (player == null || _disposed) return;
    try {
      await player.release();
    } catch (e) {
      debugPrint('GiftSoundService: music release failed (ignored): $e');
    }
  }

  /// Mutes/unmutes gift audio. Muting also cuts whatever is playing.
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    if (muted) await stop();
  }

  /// Releases the native players (only when the whole app tears down).
  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _musicCompleteSub?.cancel();
    _musicCompleteSub = null;
    await _durationSub?.cancel();
    _durationSub = null;
    _unduckTimer?.cancel();
    _unduckTimer = null;
    try {
      await _music?.dispose();
    } catch (e) {
      debugPrint('GiftSoundService: music dispose failed (ignored): $e');
    }
    try {
      await _sfx?.dispose();
    } catch (e) {
      debugPrint('GiftSoundService: sfx dispose failed (ignored): $e');
    }
    _music = null;
    _sfx = null;
    _preloaded = false;
  }
}

// ---------------------------------------------------------------------------- tracks
class _Track {
  const _Track({
    required this.asset,
    required this.volume,
    this.isMusic = false,
    this.fallbackDurationMs = 12000,
  });

  final String asset;
  final double volume;
  final bool isMusic;
  final int fallbackDurationMs;

  static const _changE = _Track(
    asset: GiftSoundService.changEAsset,
    volume: 0.94,
    isMusic: true,
    fallbackDurationMs: 14000,
  );
  static const _countryside = _Track(
    asset: GiftSoundService.countrysideAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 12000,
  );
  static const _fireworks = _Track(
    asset: GiftSoundService.fireworksAsset,
    volume: 0.90,
    isMusic: true,
    fallbackDurationMs: 6000,
  );
  static const _meadowWind = _Track(
    asset: GiftSoundService.meadowWindAsset,
    volume: 0.90,
    isMusic: true,
    fallbackDurationMs: 6000,
  );
  static const _memoryRain = _Track(
    asset: GiftSoundService.memoryRainAsset,
    volume: 0.90,
    isMusic: true,
    fallbackDurationMs: 6000,
  );
  static const _moonCouple = _Track(
    asset: GiftSoundService.moonCoupleAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 7000,
  );
  static const _grandFireworks = _Track(
    asset: GiftSoundService.grandFireworksAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 7000,
  );
  static const _confession = _Track(
    asset: GiftSoundService.confessionAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 7500,
  );
  static const _cosmicGalaxy = _Track(
    asset: GiftSoundService.cosmicGalaxyAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 8000,
  );
  static const _autumnMemory = _Track(
    asset: GiftSoundService.autumnMemoryAsset,
    volume: 0.90,
    isMusic: true,
    fallbackDurationMs: 6500,
  );
  static const _loveStory = _Track(
    asset: GiftSoundService.loveStoryAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 7500,
  );
  static const _fairyCastle = _Track(
    asset: GiftSoundService.fairyCastleAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 8000,
  );
  static const _neonSupercar = _Track(
    asset: GiftSoundService.neonSupercarAsset,
    volume: 0.94,
    isMusic: true,
    fallbackDurationMs: 7500,
  );
  static const _royalYacht = _Track(
    asset: GiftSoundService.royalYachtAsset,
    volume: 0.92,
    isMusic: true,
    fallbackDurationMs: 8000,
  );
  static const _lightDragon = _Track(
    asset: GiftSoundService.lightDragonAsset,
    volume: 0.95,
    isMusic: true,
    fallbackDurationMs: 8500,
  );
  static const _dnkUniverse = _Track(
    asset: GiftSoundService.dnkUniverseAsset,
    volume: 0.95,
    isMusic: true,
    fallbackDurationMs: 8000,
  );
  static const _redRose = _Track(asset: GiftSoundService.redRoseAsset, volume: 0.78);
  static const _heartCluster = _Track(asset: GiftSoundService.heartClusterAsset, volume: 0.80);
  static const _loveBalloon = _Track(asset: GiftSoundService.loveBalloonAsset, volume: 0.82);
  static const _ringBox = _Track(asset: GiftSoundService.ringBoxAsset, volume: 0.85);
  static const _heart = _Track(asset: GiftSoundService.heartAsset, volume: 0.85);
  static const _pop = _Track(asset: GiftSoundService.giftPopAsset, volume: 0.8);

  static _Track forGift(String code) {
    final c = code.toLowerCase().trim();
    if (c == 'hoahong') return _redRose;
    if (c == 'timbay') return _heartCluster;
    if (c == 'bongbay_tinhyeu') return _loveBalloon;
    if (c == 'hopnhan_nho') return _ringBox;
    if (c == 'hangnga' || c == 'chang_e' || c == 'change' || c == 'chang_e_fullscreen') {
      return _changE;
    }
    if (c == 'canhdong_gio') return _meadowWind;
    if (c == 'mua_saobang') return _memoryRain;
    if (c == 'capdoi_tinhyeu') return _moonCouple;
    if (c == 'phaohoa_ruc_ro') return _grandFireworks;
    if (c == 'totinh_langman') return _confession;
    if (c == 'vutru_nganha') return _cosmicGalaxy;
    if (c == 'hoiuc_muathu') return _autumnMemory;
    if (c == 'chuyendoita') return _loveStory;
    if (c == 'thienduong_cotich') return _fairyCastle;
    if (c == 'sieuxe_neon') return _neonSupercar;
    if (c == 'duthuyen_hoanggia') return _royalYacht;
    if (c == 'rong_anhsang') return _lightDragon;
    if (c == 'dnk_universe') return _dnkUniverse;
    // Each full-screen scene now has its own theme. Before this, both fell
    // through to the 0.8 s pop, so a 6–12 s animation played over a blip.
    if (c == 'canhdong' || c == 'countryside') return _countryside;
    if (c == 'phaohoa' || c == 'fireworks') return _fireworks;
    if (c == 'tim' || c == 'heart' || c == 'heart_burst') return _heart;
    return _pop;
  }
}

// ---------------------------------------------------------------------------- module API
/// Pre-loads/decode the gift sounds. Call once when the live room opens.
Future<void> preloadGiftSounds() => GiftSoundService.instance.preload();

/// Plays the sound for a catalog gift [code]. Never throws.
Future<void> playGiftSound(String code) => GiftSoundService.instance.play(code);

/// Stops gift audio (leave room / effect cancelled / muted).
Future<void> stopGiftSound() => GiftSoundService.instance.stop();

/// Mutes/unmutes gift audio globally (used by [GiftEffectHost.muted]).
void setGiftSoundMuted(bool muted) {
  unawaited(GiftSoundService.instance.setMuted(muted));
}

/// Registers the live-room volume hook used for ducking (A4).
void attachGiftRoomDucker(GiftRoomDucker? ducker) {
  GiftSoundService.instance.attachDucker(ducker);
}
