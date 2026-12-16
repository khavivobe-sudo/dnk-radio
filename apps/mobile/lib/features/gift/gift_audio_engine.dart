/// GiftAudioEngine — ultra-low-overhead, WebRTC-safe gift SFX player.
///
/// Performance architecture (v8.5):
/// - All 6 gift AAC-LC `.m4a` assets (`+faststart`, ~620 KB total vs 5.4 MB WAV)
///   ship with silky fade-in/out baked directly into the waveform, eliminating
///   periodic `Timer` MethodChannel `setVolume()` spam during 60 FPS gift VFX.
/// - Mobile uses a lean 2-slot reusable player pool (`toast` for `gift_flower`
///   combos + `vfx` for sequential fullscreen/mini gifts) instead of 6 concurrent
///   native `MediaPlayer` decoders competing with WebRTC.
/// - Flutter Web (`singleSharedPlayer: true`) caps usage at <= 1 `web.AudioContext`
///   and skips eager room-boot downloads.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'gift_config.dart';

/// Extra duck factor applied while somebody in the room is speaking.
const double kGiftVoiceDuckFactor = 0.6;

/// Legacy envelope step constant retained for pure-policy compatibility.
const int kGiftRampStepMs = 120;

/// Per-call platform timeout for fast control ops (seek/volume/stop) so a
/// stalled native MediaPlayer can never hang the Flutter UI thread.
const Duration _kAudioOpTimeout = Duration(milliseconds: 1200);

/// Load timeout for `setSource` (compressed AAC-LC `.m4a` tracks are 40–175 KB).
Duration get _kAudioLoadTimeout =>
    kIsWeb ? const Duration(seconds: 6) : const Duration(milliseconds: 2200);

/// WebRTC-safe AudioContext: `AndroidAudioFocus.none` + `inCommunication`
/// preserves the active live-room voice session and loudspeaker routing so
/// playing a gift SFX never steals audio focus or collides with WebRTC HAL.
AudioContext _giftSfxAudioContext({bool speakerphoneOn = true}) => AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: speakerphoneOn,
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
  _AudioplayersGiftPlayer({
    this.isSpeakerphonePreferred,
    this.onAudioContextApplied,
  });

  final bool Function()? isSpeakerphonePreferred;
  final VoidCallback? onAudioContextApplied;
  AudioPlayer? _p;
  String? _loadedAsset;
  bool _contextApplied = false;
  bool _played = false;
  bool _stopped = false;
  bool _disposed = false;
  int _queueGen = 0;
  Future<void> _serial = Future<void>.value();

  Future<void> _enqueue(
    Future<void> Function() op, {
    Duration? timeout,
    int? generation,
  }) {
    final limit = timeout ?? _kAudioOpTimeout;
    final next = _serial.then((_) async {
      if (_disposed) return;
      if (generation != null && generation != _queueGen) return;
      try {
        await op().timeout(limit);
      } catch (e) {
        // Non-fatal: audio engine stalls or unsupported platform ops must never
        // propagate into the live-room UI isolate.
        assert(() {
          return e.toString().isNotEmpty;
        }());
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
        } catch (e) {
          // Web browsers without custom player mode fall back to default HTMLAudio.
          _contextApplied = false;
          assert(e.toString().isNotEmpty);
        }
      }
      await p.setReleaseMode(ReleaseMode.stop).timeout(_kAudioOpTimeout);
    }
    if (!_contextApplied) {
      _contextApplied = true;
      if (!kIsWeb) {
        try {
          final preferSpeaker = isSpeakerphonePreferred?.call() ?? true;
          await p
              .setAudioContext(_giftSfxAudioContext(speakerphoneOn: preferSpeaker))
              .timeout(_kAudioOpTimeout);
          onAudioContextApplied?.call();
        } catch (_) {
          // Desktop platforms may not implement setAudioContext.
        }
      }
    }
    return p;
  }

  @override
  Future<void> preload(String assetPath) {
    final gen = ++_queueGen;
    return _enqueue(
      () async {
        if (_loadedAsset == assetPath && !_stopped) return;
        final p = await _ensurePlayer();
        await p.setSource(AssetSource(assetPath));
        _loadedAsset = assetPath;
        _played = false;
        _stopped = false;
      },
      timeout: _kAudioLoadTimeout,
      generation: gen,
    );
  }

  @override
  Future<void> start() {
    final gen = _queueGen;
    return _enqueue(
      () async {
        final asset = _loadedAsset;
        if (asset == null) return;
        final p = await _ensurePlayer();
        if (_played || _stopped) {
          try {
            await p.seek(Duration.zero);
          } catch (_) {
            // Android MediaPlayer after stop() may require re-preparing source.
            await p.setSource(AssetSource(asset));
          }
        }
        _played = true;
        _stopped = false;
        await p.resume();
      },
      generation: gen,
    );
  }

  @override
  Future<void> setVolume(double v) {
    final gen = _queueGen;
    return _enqueue(
      () async {
        final p = _p;
        if (p == null) return;
        await p.setVolume(v.clamp(0.0, 1.0));
      },
      generation: gen,
    );
  }

  @override
  Future<void> stop() {
    final gen = ++_queueGen;
    return _enqueue(
      () async {
        final p = _p;
        if (p != null) {
          await p.stop();
          _stopped = true;
        }
      },
      generation: gen,
    );
  }

  @override
  Future<void> dispose() {
    _disposed = true;
    final p = _p;
    _p = null;
    if (p == null) return Future<void>.value();
    return () async {
      try {
        await p.stop().timeout(_kAudioOpTimeout);
      } catch (e) {
        // Best-effort stop during teardown before releasing native handle.
        _stopped = true;
        assert(e.toString().isNotEmpty);
      }
      try {
        await p.dispose().timeout(_kAudioOpTimeout);
      } catch (e) {
        // Native MediaPlayer already released or unavailable during shutdown.
        _loadedAsset = null;
        assert(e.toString().isNotEmpty);
      }
    }();
  }
}

class _AudioSlot {
  _AudioSlot(this.player);

  final GiftPlayer player;
  String? loadedGiftId;
  String? activeGiftId;
  Timer? stopTimer;
  int generation = 0;
  bool starting = false;
}

class GiftAudioEngine {
  GiftAudioEngine({
    GiftPlayer Function()? playerFactory,
    this.voiceActive,
    bool? singleSharedPlayer,
    bool Function()? isSpeakerphonePreferred,
    VoidCallback? onAudioContextApplied,
  })  : _factory = playerFactory ??
            (() => _AudioplayersGiftPlayer(
                  isSpeakerphonePreferred: isSpeakerphonePreferred,
                  onAudioContextApplied: onAudioContextApplied,
                )),
        _singleSharedPlayer = singleSharedPlayer ?? kIsWeb;

  final GiftPlayer Function() _factory;

  /// On Flutter Web (`audioplayers_web`), every `AudioPlayer` allocates its own
  /// browser `web.AudioContext` (Chrome caps active contexts per tab and WebRTC
  /// already owns one). Using a single shared player + lazy loading on Web keeps
  /// browser `AudioContext` usage at <= 1 and avoids eager audio fetches on join.
  final bool _singleSharedPlayer;

  /// True while a guest/host is speaking in the room.
  final bool Function()? voiceActive;

  static const String _kSlotShared = 'shared';
  static const String _kSlotToast = 'toast';
  static const String _kSlotVfx = 'vfx';

  final Map<String, _AudioSlot> _slots = <String, _AudioSlot>{};
  final Map<String, DateTime> _lastStartAt = <String, DateTime>{};
  bool _disposed = false;
  bool muted = false;

  static String assetPathFor(String giftId) => giftAudioAssetPath(giftId);

  String _slotKeyFor(String giftId) {
    if (_singleSharedPlayer) return _kSlotShared;
    final cfg = giftById(giftId);
    if (cfg == null || cfg.renderType == kRenderComboToast) return _kSlotToast;
    return _kSlotVfx;
  }

  /// Active playback timers (at most 1 per slot; zero periodic ramp timers).
  @visibleForTesting
  int get activeRampCount =>
      _slots.values.where((s) => s.stopTimer != null).length;

  @visibleForTesting
  int get allocatedPlayerCount => _slots.length;

  /// Lazily warms ONLY the lightweight toast slot (`gift_flower`) on native
  /// mobile so we never spin up 6 native decoders or contend with WebRTC boot.
  /// On Flutter Web (`_singleSharedPlayer`), skips eager preload completely.
  /// Never throws.
  Future<void> preload() async {
    if (_disposed || _singleSharedPlayer) return;
    try {
      final slot = _slots[_kSlotToast] ??= _AudioSlot(_factory());
      if (slot.loadedGiftId != kGiftFlower) {
        await slot.player
            .preload(assetPathFor(kGiftFlower))
            .timeout(_kAudioLoadTimeout);
        slot.loadedGiftId = kGiftFlower;
      }
    } catch (e) {
      // Missing/unplayable asset on test or restricted device stays non-fatal.
      assert(e.toString().isNotEmpty);
    }
  }

  bool isPlaying(String giftId) {
    final slot = _slots[_slotKeyFor(giftId)];
    if (slot == null) return false;
    return slot.activeGiftId == giftId &&
        (slot.stopTimer != null || slot.starting);
  }

  /// Plays [giftId] for [durationMs] at a single voice-duck-aware volume level
  /// (silky fade-in/out are baked into all 6 WAV assets -> zero periodic
  /// MethodChannel `setVolume()` spam during 60 FPS VFX playback).
  ///
  /// Pass [restart] = `true` for queued sequential VFX gifts so back-to-back
  /// identical gifts ALWAYS restart cleanly from `0:00`.
  Future<void> play(
    String giftId, {
    required int durationMs,
    required double audioVolume,
    bool restart = false,
  }) async {
    if (_disposed || muted) return;
    final slotKey = _slotKeyFor(giftId);
    final existing = _slots[slotKey];

    // Rapid-tap combo guard (only for non-restarting repeats of the SAME gift,
    // e.g. Bông Hoa multi-taps). Sequential VFX items pass `restart: true` so
    // consecutive identical gifts always play cleanly from 0:00.
    if (!restart && existing != null && existing.activeGiftId == giftId) {
      if (existing.stopTimer != null || existing.starting) return;
      final prev = _lastStartAt[giftId];
      if (prev != null &&
          DateTime.now().difference(prev) < const Duration(milliseconds: 220)) {
        return;
      }
    }

    // On Flutter Web (`_singleSharedPlayer`), NEVER let a rapid low-tier combo
    // toast (`gift_flower`) interrupt an active higher-tier VFX track on the
    // single shared HTMLAudioElement — otherwise rapid flower taps during a VIP
    // gift thrash `src` swaps and stutter/freeze the tab.
    if (_singleSharedPlayer && !restart && existing != null) {
      final incomingIsCombo =
          (giftById(giftId)?.renderType ?? kRenderComboToast) ==
          kRenderComboToast;
      final activeId = existing.activeGiftId;
      final activeIsVfx =
          activeId != null &&
          giftById(activeId)?.renderType != kRenderComboToast;
      if (incomingIsCombo &&
          activeIsVfx &&
          (existing.stopTimer != null || existing.starting)) {
        return;
      }
    }

    final slot = existing ?? (_slots[slotKey] = _AudioSlot(_factory()));
    final gen = ++slot.generation;
    slot.stopTimer?.cancel();
    slot.stopTimer = null;
    slot.starting = true;
    slot.activeGiftId = giftId;
    _lastStartAt[giftId] = DateTime.now();

    try {
      final needsSwitch = slot.loadedGiftId != giftId;
      if (needsSwitch) {
        if (slot.loadedGiftId != null) {
          await slot.player.stop().timeout(_kAudioOpTimeout);
          if (_disposed || muted || slot.generation != gen) return;
        }
        await slot.player
            .preload(assetPathFor(giftId))
            .timeout(_kAudioLoadTimeout);
        if (_disposed || muted || slot.generation != gen) return;
        slot.loadedGiftId = giftId;
      } else if (restart) {
        await slot.player.stop().timeout(_kAudioOpTimeout);
        if (_disposed || muted || slot.generation != gen) return;
      }

      final peak = giftVolumePolicy(
        audioVolume: audioVolume,
        voiceActive: voiceActive?.call() ?? false,
      );
      await slot.player.setVolume(peak).timeout(_kAudioOpTimeout);
      if (_disposed || muted || slot.generation != gen) return;

      await slot.player.start().timeout(_kAudioOpTimeout);
      if (_disposed || muted || slot.generation != gen) {
        unawaited(
          slot.player.stop().timeout(_kAudioOpTimeout).catchError((Object _) {}),
        );
        return;
      }

      // Single lightweight one-shot completion timer (ZERO periodic volume ticks).
      slot.stopTimer = Timer(
        Duration(milliseconds: math.max(120, durationMs) + 140),
        () {
          if (_disposed || slot.generation != gen) return;
          unawaited(_endSlot(slotKey, expectedGen: gen));
        },
      );
    } catch (e) {
      // Non-fatal audio failure: clean up slot timers so future gifts still play.
      assert(e.toString().isNotEmpty);
      if (slot.generation == gen) {
        slot.stopTimer?.cancel();
        slot.stopTimer = null;
        slot.activeGiftId = null;
      }
    } finally {
      if (slot.generation == gen) {
        slot.starting = false;
      }
    }
  }

  Future<void> _endSlot(String slotKey, {int? expectedGen}) async {
    final slot = _slots[slotKey];
    if (slot == null) return;
    if (expectedGen != null && slot.generation != expectedGen) return;
    slot.stopTimer?.cancel();
    slot.stopTimer = null;
    slot.activeGiftId = null;
    try {
      await slot.player.stop().timeout(_kAudioOpTimeout);
    } catch (e) {
      // Player already stopped or disposed; slot state is already cleared above.
      assert(e.toString().isNotEmpty);
    }
  }

  /// Stops one gift (queue skip).
  Future<void> stop(String giftId) async {
    final slotKey = _slotKeyFor(giftId);
    final slot = _slots[slotKey];
    if (slot == null || slot.activeGiftId != giftId) return;
    final gen = ++slot.generation;
    await _endSlot(slotKey, expectedGen: gen);
  }

  Future<void> stopAll() async {
    for (final entry in _slots.entries.toList()) {
      final gen = ++entry.value.generation;
      await _endSlot(entry.key, expectedGen: gen);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    final slots = _slots.values.toList();
    _slots.clear();
    _lastStartAt.clear();
    for (final s in slots) {
      s.generation++;
      s.stopTimer?.cancel();
      s.stopTimer = null;
      s.starting = false;
      s.activeGiftId = null;
      try {
        await s.player.stop().timeout(_kAudioOpTimeout);
      } catch (e) {
        // Best-effort stop during room leave dispose.
        assert(e.toString().isNotEmpty);
      }
      try {
        await s.player.dispose().timeout(_kAudioOpTimeout);
      } catch (e) {
        // Best-effort native resource release during room leave dispose.
        assert(e.toString().isNotEmpty);
      }
    }
  }
}
