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

/// Interval of the volume ramp.
const int kGiftRampStepMs = 50;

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

  AudioPlayer get _player =>
      _p ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);

  bool _played = false;

  @override
  Future<void> preload(String assetPath) async {
    await _player.setSource(AssetSource(assetPath));
    // Silent until the ramp raises it: set ONCE here, not before every start.
    await _player.setVolume(0);
    _played = false;
  }

  @override
  Future<void> start() async {
    // A fresh preloaded source is already at 0; only rewind after a previous play.
    if (_played) await _player.seek(Duration.zero);
    _played = true;
    await _player.resume();
  }

  @override
  Future<void> setVolume(double v) => _player.setVolume(v);

  @override
  Future<void> stop() async {
    final p = _p;
    if (p != null) await p.stop();
  }

  @override
  Future<void> dispose() async {
    final p = _p;
    _p = null;
    if (p != null) await p.dispose();
  }
}

class GiftAudioEngine {
  GiftAudioEngine({
    GiftPlayer Function()? playerFactory,
    this.voiceActive,
  }) : _factory = playerFactory ?? _AudioplayersGiftPlayer.new;

  final GiftPlayer Function() _factory;

  /// True while a guest/host is speaking in the room.
  final bool Function()? voiceActive;

  final Map<String, GiftPlayer> _players = <String, GiftPlayer>{};
  final Map<String, Timer> _ramps = <String, Timer>{};
  bool _disposed = false;
  bool muted = false;

  static String assetPathFor(String giftId) => 'gifts/audio/$giftId.wav';

  /// Pre-creates one player per gift and loads its WAV. Never throws.
  Future<void> preload() async {
    for (final id in kGiftIds) {
      if (_disposed) return;
      try {
        final p = _players[id] ?? (_players[id] = _factory());
        await p.preload(assetPathFor(id));
      } catch (e) {
        debugPrint('GiftAudioEngine: preload $id failed: $e');
      }
    }
  }

  bool isPlaying(String giftId) => _ramps.containsKey(giftId);

  /// Plays [giftId] for [durationMs] with fade in/out. Never throws.
  Future<void> play(String giftId, {required int durationMs, required double audioVolume}) async {
    if (_disposed || muted) return;
    if (_ramps.containsKey(giftId)) return; // already playing (flower combos)
    try {
      final primed = _players.containsKey(giftId);
      final p = _players[giftId] ?? (_players[giftId] = _factory());
      // Preloaded players are already silent: no extra await before start.
      if (!primed) await p.setVolume(0);
      final sw = Stopwatch()..start();
      final started = p.start();
      _ramps[giftId] = Timer.periodic(
        const Duration(milliseconds: kGiftRampStepMs),
        (t) async {
          final el = sw.elapsedMilliseconds;
          if (_disposed || el >= durationMs) {
            await _end(giftId);
            return;
          }
          final peak = giftVolumePolicy(
            audioVolume: audioVolume,
            voiceActive: voiceActive?.call() ?? false,
          );
          try {
            await p.setVolume(peak * giftEnvelope(el, durationMs));
          } catch (_) {}
        },
      );
      await started;
    } catch (e) {
      debugPrint('GiftAudioEngine: play $giftId failed: $e');
      _ramps.remove(giftId)?.cancel();
    }
  }

  Future<void> _end(String giftId) async {
    _ramps.remove(giftId)?.cancel();
    try {
      final p = _players[giftId];
      await p?.stop();
      await p?.setVolume(0); // keep primed-silent for the next start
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
    for (final p in _players.values) {
      try {
        await p.stop();
        await p.dispose();
      } catch (_) {}
    }
    _players.clear();
  }
}
