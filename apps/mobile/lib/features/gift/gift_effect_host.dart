/// GiftEffectHost — overlay layer of the live room.
///
/// IgnorePointer + RepaintBoundary: chat / mic / hearts / gifts keep working
/// while an effect plays. Plays `buildGiftVfx` for the current queue item with
/// an AnimationController of `durationMs`, spawns flying trajectories and the
/// gift audio, and disposes everything when the room is left.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_services.dart' show Haptics;
import '../../core/models/models.dart';
import 'gift_audio_engine.dart';
import 'gift_config.dart';
import 'gift_coordinator.dart';
import 'gift_density_governor.dart';
import 'gift_effect_queue.dart';
import 'gift_flying_trajectory.dart';
import 'gift_target_registry.dart';
import 'vfx/gift_vfx.dart';
import 'vfx/vip_timeline.dart';

class GiftEffectHost extends StatefulWidget {
  const GiftEffectHost({
    super.key,
    required this.coordinator,
    required this.child,
    this.audio,
    this.muted = false,
    this.localUserId,
    this.onEffectStart,
    this.onEffectEnd,
  });

  final GiftCoordinator coordinator;
  final Widget child;
  final GiftAudioEngine? audio;
  final bool muted;

  /// Used to pick the "send button" spot (bottom centre) for own gifts.
  final String? localUserId;
  final void Function(GiftVfxItem item)? onEffectStart;
  final void Function(GiftVfxItem item)? onEffectEnd;

  @override
  State<GiftEffectHost> createState() => _GiftEffectHostState();
}

class _Flight {
  _Flight(this.id, this.event);
  final int id;
  final GiftEvent event;
}

class _GiftEffectHostState extends State<GiftEffectHost> with SingleTickerProviderStateMixin {
  late final AnimationController _vfx = AnimationController(vsync: this);
  GiftVfxItem? _playing;
  StreamSubscription<GiftEvent>? _sub;
  final List<_Flight> _flights = <_Flight>[];
  int _flightSeq = 0;
  final GlobalKey _overlayKey = GlobalKey(debugLabel: 'gift-overlay');

  @override
  void initState() {
    super.initState();
    _vfx.addStatusListener(_onVfxStatus);
    _vfx.addListener(_hapticTick);
    _bind();
  }

  void _bind() {
    widget.coordinator.queue.current.addListener(_onCurrent);
    _sub = widget.coordinator.accepted.listen(_onAccepted);
    widget.audio?.muted = widget.muted;
    // An item may already be waiting.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onCurrent());
  }

  void _unbind() {
    widget.coordinator.queue.current.removeListener(_onCurrent);
    _sub?.cancel();
    _sub = null;
  }

  @override
  void didUpdateWidget(GiftEffectHost old) {
    super.didUpdateWidget(old);
    if (old.coordinator != widget.coordinator) {
      _unbind();
      _bind();
    }
    widget.audio?.muted = widget.muted;
    if (widget.muted && !old.muted) unawaited(widget.audio?.stopAll() ?? Future<void>.value());
  }

  void _onCurrent() {
    if (!mounted) return;
    final item = widget.coordinator.queue.current.value;
    if (item == null) {
      if (_playing != null) {
        _vfx.stop();
        setState(() => _playing = null);
      }
      return;
    }
    if (identical(item, _playing)) return;
    setState(() => _playing = item);
    _vfx.duration = Duration(milliseconds: item.durationMs);
    GiftDensityGovernor.instance.attach();
    _beatIdx = 0;
    _lastBeatSec = -1;
    _revealed = false;
    // Audio request first: native start latency is the larger of the two.
    unawaited(_audio(item.giftId, item.durationMs));
    _vfx.forward(from: 0);
    widget.onEffectStart?.call(item);
  }

  int _beatIdx = 0;
  double _lastBeatSec = -1;
  bool _revealed = false;

  /// VIP gift: light taps on the audible heartbeat, a strong pulse at the map
  /// reveal. Driven by the same controller as the visuals (one timeline).
  void _hapticTick() {
    final item = _playing;
    if (item == null || item.giftId != kGiftMeteorVip) return;
    final sec = _vfx.value * item.durationMs / 1000.0;
    while (_beatIdx < kVipBeatSeconds.length && kVipBeatSeconds[_beatIdx] <= sec) {
      final b = kVipBeatSeconds[_beatIdx++];
      if (b - _lastBeatSec >= 0.3) {
        _lastBeatSec = b;
        Haptics.impact();
      }
    }
    if (!_revealed && sec >= kVipRevealSec) {
      _revealed = true;
      Haptics.heavy();
    }
  }

  void _onVfxStatus(AnimationStatus s) {
    if (s != AnimationStatus.completed) return;
    final item = _playing;
    if (item == null) return;
    widget.onEffectEnd?.call(item);
    widget.coordinator.queue.completeCurrent();
    // If nothing else is queued the listener cleared _playing; make sure of it.
    if (mounted && widget.coordinator.queue.current.value == null) {
      setState(() => _playing = null);
    }
  }

  Future<void> _audio(String giftId, int durationMs) async {
    final a = widget.audio;
    final cfg = giftById(giftId);
    if (a == null || cfg == null || widget.muted) return;
    await a.play(giftId, durationMs: durationMs, audioVolume: cfg.audioVolume);
  }

  void _onAccepted(GiftEvent e) {
    if (!mounted) return;
    if (e.gift.renderType == kRenderComboToast) {
      unawaited(_audio(e.gift.code, e.gift.durationMs));
    }
    final box = _overlayKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final size = box.size;
    final toGlobal = GiftTargetRegistry.instance.centerOf(e.receiver.id);
    final fromGlobal = GiftTargetRegistry.instance.centerOf(e.sender.id);
    final to = toGlobal != null
        ? box.globalToLocal(toGlobal)
        : Offset(size.width * 0.5, size.height * 0.24);
    final isMe = widget.localUserId != null && e.sender.id == widget.localUserId;
    final selfTarget = e.sender.id == e.receiver.id;
    final rawFrom = (!selfTarget && fromGlobal != null)
        ? box.globalToLocal(fromGlobal)
        : (isMe ? Offset(size.width * 0.5, size.height - 76) : Offset(48, size.height - 150));
    final from = (rawFrom - to).distance < 48
        ? Offset(size.width * 0.5, size.height - 76)
        : rawFrom;
    setState(() => _flights.add(_Flight(_flightSeq++, e)));
    _flightGeometry[_flights.last.id] = (from, to);
    while (_flights.length > 8) {
      final dropped = _flights.removeAt(0);
      _flightGeometry.remove(dropped.id);
    }
  }

  final Map<int, (Offset, Offset)> _flightGeometry = <int, (Offset, Offset)>{};

  @override
  void dispose() {
    _unbind();
    _vfx.removeStatusListener(_onVfxStatus);
    _vfx.dispose();
    _flights.clear();
    _flightGeometry.clear();
    // Stop sounds; the engine itself is owned (and disposed) by the room.
    GiftDensityGovernor.instance.detach();
    unawaited(widget.audio?.stopAll() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _playing;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          key: _overlayKey,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item != null)
                    buildGiftVfx(giftId: item.giftId, progress: _vfx, durationMs: item.durationMs),
                  for (final f in _flights)
                    GiftFlyingTrajectory(
                      key: ValueKey('flight-${f.id}'),
                      giftId: f.event.gift.code,
                      from: _flightGeometry[f.id]!.$1,
                      to: _flightGeometry[f.id]!.$2,
                      onDone: () {
                        if (!mounted) return;
                        setState(() {
                          _flights.removeWhere((x) => x.id == f.id);
                          _flightGeometry.remove(f.id);
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
