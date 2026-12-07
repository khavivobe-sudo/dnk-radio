/// GiftAudioEngine — preloaded `audioplayers` players with timer-driven
/// fade-in (500 ms) / fade-out (800 ms) volume envelopes and voice ducking.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'gift_config.dart';

/// Extra duck factor applied while somebody in the room is speaking.
const double kGiftVoiceDuckFactor = 0.6;

/// Interval of the volume ramp (8 Hz — smooth 500/800 ms fades with zero
/// platform-channel congestion on Android WebRTC sessions).
const int kGiftRampStepMs = 120;

/// Per-call platform timeout for fast control ops (seek/volume/stop) so a
/// stalled native MediaPlayer can never hang the Flutter UI thread.
const Duration _kAudioOpTimeout = Duration(milliseconds: 1200);

/// Load timeout for `setSource` (WAV gift SFX are 0.3–1.54 MB and fetched over
/// HTTP on Flutter Web, so 1.2 s triggers false `TimeoutException`s).
Duration get _kAudioLoadTimeout =>
    kIsWeb ? const Duration(seconds: 6) : const Duration(milliseconds: 2200);

/// WebRTC-safe AudioContext: `AndroidAudioFocus.none` + `inCommunication`
/// preserves the active live-room voice session and loudspeaker routing so
/// playing a gift SFX never steals audio focus or collides with WebRTC HAL.
AudioContext _giftSfxAudioContext() => AudioContext(
      android: const AudioContextAndroid(
        isSpeakerphoneOn: true,
        audioMode: AndroidAudioMode.inCommunication,
        stayAwake: false,
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.assistanceSonification,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.playAndRecord,
        options: <AVAudioSessionOptions>{
          AVAudioSessionOptions.mixWithOthers,
          AVAudioSessionOptions.defaultToSpeaker,
          AVAudioSessionOptions.allowBluetooth,
        },
      ),
    );

/// Pure policy: the peak volume of a gift sound.
double giftVolumePolicy({required double audioVolume, required bool voiceActive}) {
  final v = math.min(audioVolume, kMaxAudioGainDuringVoice);
  final out = voiceActive ? v * kGiftVoiceDuckFactor : v;
  return out.clamp(0.0, 1.0).toDouble();
}

/// Pure envelope 0..1 at [elapsedMs] of a [durationMs] sound.
double giftEnvelope(int elapsedMs, int durationMs,
    {int fadeInMs = kVfxFadeInMs, int fadeOutMs = kVfxFadeOutMs}) {
  if (elapsedMs <= 0) return 0;
  if (elapsedMs >= durationMs) return 0;
  var g = 1.0;
  if (elapsedMs < fadeInMs) g = elapsedMs / fadeInMs;
  final outStart = durationMs - fadeOutMs;
  if (elapsedMs > outStart) {
    g = math.min(g, (durationMs - elapsedMs) / fadeOutMs);
  }
  return g.clamp(0.0, 1.0).toDouble();
}

/// Minimal player surface so tests can inject a fake.
abstract class GiftPlayer {
  Future<void> preload(String assetPath);
  Future<void> start();
  Future<void> setVolume(double v);
  Future<void> stop();
  Future<void> dispose();
}

class _AudioplayersGiftPlayer implements GiftPlayer {
  AudioPlayer? _p;
  String? _loadedAsset;
  bool _contextApplied = false;
  bool _played = false;
  bool _disposed = false;
  Future<void> _serial = Future<void>.value();

  Future<void> _enqueue(
    Future<void> Function() op, {
    Duration? timeout,
  }) {
    final limit = timeout ?? _kAudioOpTimeout;
    final next = _serial.then((_) async {
      if (_disposed) return;
      try {
        await op().timeout(limit);
      } catch (e) {
        debugPrint('GiftAudioEngine player op ignored: $e');
      }
    });
    _serial = next.catchError((Object _) {});
    return next;
  }

  Future<AudioPlayer> _ensurePlayer() async {
    var p = _p;
    if (p == null) {
      p = AudioPlayer();
      _p = p;
      if (kIsWeb) {
        try {
          await p.setPlayerMode(PlayerMode.mediaPlayer).timeout(_kAudioOpTimeout);
        } catch (_) {}
      }
      await p.setReleaseMode(ReleaseMode.stop).timeout(_kAudioOpTimeout);
    }
    if (!_contextApplied) {
      _contextApplied = true;
      if (!kIsWeb) {
        try {
          await p.setAudioContext(_giftSfxAudioContext()).timeout(_kAudioOpTimeout);
        } catch (_) {
          // Desktop platforms may not implement setAudioContext.
        }
      }
    }
    return p;
  }

  @override
  Future<void> preload(String assetPath) => _enqueue(
        () async {
          if (_loadedAsset == assetPath) return;
          final p = await _ensurePlayer();
          await p.setSource(AssetSource(assetPath));
          await p.setVolume(0);
          _loadedAsset = assetPath;
          _played = false;
        },
        timeout: _kAudioLoadTimeout,
      );

  @override
  Future<void> start() => _enqueue(() async {
        if (_loadedAsset == null) return;
        final p = await _ensurePlayer();
        if (_played) {
          // `ReleaseMode.stop` already rewinds on stop; pause/seek defensively
          // inside the serialized queue so rapid sends never collide.
          await p.seek(Duration.zero);
        }
        _played = true;
        await p.resume();
      });

  @override
  Future<void> setVolume(double v) async {
    final p = _p;
    if (_disposed || p == null) return;
    try {
      await p.setVolume(v).timeout(_kAudioOpTimeout);
    } catch (_) {}
  }

  @override
  Future<void> stop() => _enqueue(() async {
        final p = _p;
        if (p != null) {
          await p.stop();
        }
      });

  @override
  Future<void> dispose() {
    _disposed = true;
    final p = _p;
    _p = null;
    if (p == null) return Future<void>.value();
    return () async {
      try {
        await p.stop().timeout(_kAudioOpTimeout);
      } catch (_) {}
      try {
        await p.dispose().timeout(_kAudioOpTimeout);
      } catch (_) {}
    }();
  }
}

class GiftAudioEngine {
  GiftAudioEngine({
    GiftPlayer Function()? playerFactory,
    this.voiceActive,
    bool? singleSharedPlayer,
  })  : _factory = playerFactory ?? _AudioplayersGiftPlayer.new,
        _singleSharedPlayer = singleSharedPlayer ?? kIsWeb;

  final GiftPlayer Function() _factory;

  /// On Flutter Web (`audioplayers_web`), every `AudioPlayer` allocates its own
  /// browser `web.AudioContext` (Chrome caps active contexts per tab and WebRTC
  /// already owns one). Using a single shared player + lazy loading on Web keeps
  /// browser `AudioContext` usage at <= 1 and avoids eager 4.4 MB WAV downloads
  /// on room entry.
  final bool _singleSharedPlayer;

  /// True while a guest/host is speaking in the room.
  final bool Function()? voiceActive;

  final Map<String, GiftPlayer> _players = <String, GiftPlayer>{};
  GiftPlayer? _sharedPlayer;
  String? _sharedLoadedGiftId;
  final Set<String> _loaded = <String>{};
  final Set<String> _starting = <String>{};
  final Map<String, Timer> _ramps = <String, Timer>{};
  final Map<String, DateTime> _lastStartAt = <String, DateTime>{};
  bool _disposed = false;
  bool muted = false;

  static String assetPathFor(String giftId) => 'gifts/audio/$giftId.wav';

  @visibleForTesting
  int get activeRampCount => _ramps.length;

  @visibleForTesting
  int get allocatedPlayerCount =>
      _singleSharedPlayer ? (_sharedPlayer == null ? 0 : 1) : _players.length;

  /// Sequentially primes gift SFX players with short yields so room boot and
  /// WebRTC voice setup are never contended by 5 simultaneous native decoders.
  /// On Flutter Web (`_singleSharedPlayer`), skips eager preload so we never
  /// spawn 5 suspended `web.AudioContext`s or fetch 4.4 MB of WAVs on join.
  /// Never throws.
  Future<void> preload() async {
    if (_disposed || _singleSharedPlayer) return;
    for (final id in kGiftIds) {
      if (_disposed) return;
      if (_loaded.contains(id)) continue;
      try {
        final p = _players[id] ?? (_players[id] = _factory());
        await p.preload(assetPathFor(id)).timeout(_kAudioLoadTimeout);
        _loaded.add(id);
      } catch (e) {
        debugPrint('GiftAudioEngine: preload $id failed: $e');
      }
      // Yield between native decoder opens to keep the main isolate responsive.
      await Future<void>.delayed(Duration.zero);
    }
  }

  bool isPlaying(String giftId) =>
      _ramps.containsKey(giftId) || _starting.contains(giftId);

  /// Plays [giftId] for [durationMs] with fade in/out. Never throws and never
  /// blocks the UI thread even if native/browser audio stalls.
  Future<void> play(String giftId, {required int durationMs, required double audioVolume}) async {
    if (_disposed || muted) return;
    if (_ramps.containsKey(giftId) || _starting.contains(giftId)) return; // already playing (combos)
    final now = DateTime.now();
    final prev = _lastStartAt[giftId];
    if (prev != null && now.difference(prev) < const Duration(milliseconds: 220)) {
      return; // rapid-fire cooldown protects native/Web MediaPlayer state machine
    }
    _lastStartAt[giftId] = now;
    _starting.add(giftId);
    try {
      final GiftPlayer p;
      if (_singleSharedPlayer) {
        // Cancel any previous gift's ramp before switching the shared Web player.
        for (final prevId in _ramps.keys.toList()) {
          _ramps.remove(prevId)?.cancel();
        }
        p = _sharedPlayer ??= _factory();
        if (_sharedLoadedGiftId != giftId) {
          await p.preload(assetPathFor(giftId)).timeout(_kAudioLoadTimeout);
          _sharedLoadedGiftId = giftId;
          if (_disposed || muted) return;
        }
      } else {
        p = _players[giftId] ?? (_players[giftId] = _factory());
        if (!_loaded.contains(giftId)) {
          await p.preload(assetPathFor(giftId)).timeout(_kAudioLoadTimeout);
          _loaded.add(giftId);
          if (_disposed || muted) return;
        }
      }
      final sw = Stopwatch()..start();
      await p.start().timeout(_kAudioOpTimeout);
      if (_disposed || muted) {
        unawaited(p.stop().timeout(_kAudioOpTimeout).catchError((Object _) {}));
        return;
      }
      var rampBusy = false;
      var lastSentVol = -1.0;
      _ramps[giftId] = Timer.periodic(
        const Duration(milliseconds: kGiftRampStepMs),
        (t) {
          if (_disposed || muted) {
            unawaited(_end(giftId));
            return;
          }
          final el = sw.elapsedMilliseconds;
          if (el >= durationMs) {
            unawaited(_end(giftId));
            return;
          }
          if (rampBusy) return; // never pile up overlapping platform-channel calls
          final peak = giftVolumePolicy(
            audioVolume: audioVolume,
            voiceActive: voiceActive?.call() ?? false,
          );
          final nextVol = peak * giftEnvelope(el, durationMs);
          if ((nextVol - lastSentVol).abs() < 0.02) return;
          lastSentVol = nextVol;
          rampBusy = true;
          unawaited(
            p.setVolume(nextVol).timeout(_kAudioOpTimeout).catchError((Object _) {}).whenComplete(() {
              rampBusy = false;
            }),
          );
        },
      );
    } catch (e) {
      debugPrint('GiftAudioEngine: play $giftId failed: $e');
      _ramps.remove(giftId)?.cancel();
    } finally {
      _starting.remove(giftId);
    }
  }

  Future<void> _end(String giftId) async {
    _ramps.remove(giftId)?.cancel();
    try {
      final p = _singleSharedPlayer ? _sharedPlayer : _players[giftId];
      if (p == null) return;
      await p.stop().timeout(_kAudioOpTimeout);
      await p.setVolume(0).timeout(_kAudioOpTimeout); // keep primed-silent
    } catch (_) {}
  }

  /// Stops one gift (queue skip).
  Future<void> stop(String giftId) => _end(giftId);

  Future<void> stopAll() async {
    for (final id in _ramps.keys.toList()) {
      await _end(id);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final t in _ramps.values) {
      t.cancel();
    }
    _ramps.clear();
    _starting.clear();
    _loaded.clear();
    _lastStartAt.clear();
    final players = <GiftPlayer>[
      ..._players.values,
      ?_sharedPlayer,
    ];
    _players.clear();
    _sharedPlayer = null;
    _sharedLoadedGiftId = null;
    for (final p in players) {
      try {
        await p.stop().timeout(_kAudioOpTimeout);
      } catch (_) {}
      try {
        await p.dispose().timeout(_kAudioOpTimeout);
      } catch (_) {}
    }
  }
}
