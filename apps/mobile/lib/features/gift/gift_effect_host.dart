/// GiftEffectHost — overlay layer of the live room.
///
/// IgnorePointer + RepaintBoundary: chat / mic / hearts / gifts keep working
/// while an effect plays. Plays `buildGiftVfx` for the current queue item with
/// an AnimationController of `durationMs`, spawns flying trajectories and the
/// gift audio, and disposes everything when the room is left.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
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
  Widget? _cachedVfxWidget;
  int _playSeq = 0;
  Timer? _watchdog;
  StreamSubscription<GiftEvent>? _sub;
  final List<_Flight> _flights = <_Flight>[];
  final ValueNotifier<int> _flightsVersion = ValueNotifier<int>(0);
  int _flightSeq = 0;
  DateTime? _lastComboFlightAt;
  final GlobalKey _overlayKey = GlobalKey(debugLabel: 'gift-overlay');

  @override
  void initState() {
    super.initState();
    _vfx.addStatusListener(_onVfxStatus);
    _vfx.addListener(_hapticTick);
    _bind();
  }

  void _bind() {
    if (widget.coordinator.isDisposed) return;
    widget.coordinator.queue.current.addListener(_onCurrent);
    _sub = widget.coordinator.accepted.listen(_onAccepted);
    widget.audio?.muted = widget.muted;
    // An item may already be waiting.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onCurrent());
  }

  void _unbind() {
    if (!widget.coordinator.isDisposed) {
      widget.coordinator.queue.current.removeListener(_onCurrent);
    }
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
    if (!mounted || widget.coordinator.isDisposed) return;
    final item = widget.coordinator.queue.current.value;
    if (item == null) {
      _watchdog?.cancel();
      _watchdog = null;
      if (_playing != null) {
        _vfx.stop();
        setState(() {
          _playing = null;
          _cachedVfxWidget = null;
        });
      }
      return;
    }
    if (identical(item, _playing)) return;
    _watchdog?.cancel();
    // Always reset the controller cleanly before re-forwarding so consecutive
    // queued gifts (even back-to-back identical giftIds) ALWAYS start from 0.0
    // and emit a fresh AnimationStatus.completed without stalling the queue.
    _vfx.stop();
    _vfx.reset();
    final safeDurationMs = math.max(400, item.durationMs);
    final seq = ++_playSeq;
    // Build the VFX widget ONCE per queue item with a unique monotonic play
    // sequence key so parent rebuilds (drawer close, room:update, flights)
    // never destroy cached scenes, while back-to-back identical gifts always
    // mount cleanly with fresh state.
    final builtVfx = KeyedSubtree(
      key: ValueKey('vfx-$seq-${item.eventId}-${item.giftId}'),
      child: buildGiftVfx(
        giftId: item.giftId,
        progress: _vfx,
        durationMs: safeDurationMs,
      ),
    );
    setState(() {
      _playing = item;
      _cachedVfxWidget = builtVfx;
    });
    _vfx.duration = Duration(milliseconds: safeDurationMs);
    GiftDensityGovernor.instance.attach();
    _beatIdx = 0;
    _lastBeatSec = -1;
    _revealed = false;
    // Safety watchdog guarantees the queue can never stay wedged even if a
    // platform lifecycle transition drops an AnimationStatus.completed frame.
    _watchdog = Timer(Duration(milliseconds: safeDurationMs + 2500), () {
      if (!mounted || !identical(_playing, item)) return;
      _finishPlayingItem(item);
    });
    // Non-blocking WebRTC-safe SFX trigger (restart=true ensures back-to-back
    // identical VFX gifts always replay audio cleanly from 0:00).
    unawaited(_audio(item.giftId, safeDurationMs, restart: true));
    _vfx.forward(from: 0);
    widget.onEffectStart?.call(item);
  }

  void _finishPlayingItem(GiftVfxItem item) {
    if (!mounted || !identical(_playing, item)) return;
    _watchdog?.cancel();
    _watchdog = null;
    // Defer advancing the queue by one microtask so we never re-enter
    // `_vfx.forward(from: 0)` synchronously inside `AnimationController`'s
    // own `completed` status notification, and only fire `onEffectEnd` once
    // the queue actually drains (prevents backdrop TickerMode thrash between
    // consecutive gifts).
    scheduleMicrotask(() {
      if (!mounted || !identical(_playing, item)) return;
      if (!identical(widget.coordinator.queue.current.value, item)) return;
      widget.coordinator.queue.completeCurrent(expectedEventId: item.eventId);
      if (!mounted) return;
      if (widget.coordinator.queue.current.value == null) {
        widget.onEffectEnd?.call(item);
        if (_playing != null) {
          setState(() {
            _playing = null;
            _cachedVfxWidget = null;
          });
        }
      }
    });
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
    _finishPlayingItem(item);
  }

  Future<void> _audio(String giftId, int durationMs, {bool restart = false}) async {
    final a = widget.audio;
    final cfg = giftById(giftId);
    if (a == null || cfg == null || widget.muted) return;
    await a.play(
      giftId,
      durationMs: durationMs,
      audioVolume: cfg.audioVolume,
      restart: restart,
    );
  }

  void _onAccepted(GiftEvent e) {
    if (!mounted) return;
    if (e.gift.renderType == kRenderComboToast) {
      unawaited(_audio(e.gift.code, e.gift.durationMs));
    }
    // During rapid gift combos (5-15 taps/sec across any gift tier), throttle
    // flying particle trajectories to <= 1 every 180 ms once the cap threshold
    // is active while combo banners, chat, & diamond counts stay instantaneous.
    final now = DateTime.now();
    final last = _lastComboFlightAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 180) &&
        _flights.length >= (kIsWeb ? 1 : 2)) {
      return;
    }
    _lastComboFlightAt = now;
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
    final flight = _Flight(_flightSeq++, e);
    _flightGeometry[flight.id] = (from, to);
    _flights.add(flight);
    final maxFlights = kIsWeb ? 2 : 3;
    while (_flights.length > maxFlights) {
      final dropped = _flights.removeAt(0);
      _flightGeometry.remove(dropped.id);
    }
    // Isolated ValueNotifier update: spawning a flight NEVER calls setState on
    // GiftEffectHost or rebuilds the active full-screen VFX layer.
    _flightsVersion.value = _flightsVersion.value + 1;
  }

  final Map<int, (Offset, Offset)> _flightGeometry = <int, (Offset, Offset)>{};

  @override
  void dispose() {
    _watchdog?.cancel();
    _watchdog = null;
    _unbind();
    _vfx.removeStatusListener(_onVfxStatus);
    _vfx.removeListener(_hapticTick);
    _vfx.dispose();
    _flights.clear();
    _flightGeometry.clear();
    _flightsVersion.dispose();
    // Stop sounds; the engine itself is owned (and disposed) by the room.
    GiftDensityGovernor.instance.detach();
    unawaited(widget.audio?.stopAll() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vfxWidget = _cachedVfxWidget;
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
                  ?vfxWidget,
                  ValueListenableBuilder<int>(
                    valueListenable: _flightsVersion,
                    builder: (_, _, _) => Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final f in _flights)
                          if (_flightGeometry[f.id] != null)
                            GiftFlyingTrajectory(
                              key: ValueKey('flight-${f.id}'),
                              giftId: f.event.gift.code,
                              from: _flightGeometry[f.id]!.$1,
                              to: _flightGeometry[f.id]!.$2,
                              onDone: () {
                                scheduleMicrotask(() {
                                  if (!mounted) return;
                                  _flights.removeWhere((x) => x.id == f.id);
                                  _flightGeometry.remove(f.id);
                                  _flightsVersion.value = _flightsVersion.value + 1;
                                });
                              },
                            ),
                      ],
                    ),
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
