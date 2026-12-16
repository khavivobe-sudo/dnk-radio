/// GiftEffectHost — overlay layer of the live room.
///
/// IgnorePointer + RepaintBoundary: chat / mic / hearts / gifts keep working
/// while an effect plays. Plays `buildGiftVfx` for the current queue item with
/// an AnimationController of `durationMs`, spawns flying trajectories, combo
/// evolution bursts, persistent seat auras, synchronized haptics, and gift audio,
/// and disposes everything when the room is left.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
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
import 'vfx/vfx_common.dart';
import 'vfx/vip_timeline.dart';

class GiftEffectHost extends StatefulWidget {
  const GiftEffectHost({
    super.key,
    required this.coordinator,
    required this.child,
    this.audio,
    this.muted = false,
    this.localUserId,
    this.roomTitle,
    this.audioLevelListenable,
    this.onEffectStart,
    this.onEffectEnd,
  });

  final GiftCoordinator coordinator;
  final Widget child;
  final GiftAudioEngine? audio;
  final bool muted;

  /// Used to pick the "send button" spot (bottom centre) for own gifts.
  final String? localUserId;
  final String? roomTitle;
  final ValueListenable<double>? audioLevelListenable;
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

class _SeatAura {
  _SeatAura({
    required this.userId,
    required this.color,
    required this.icon,
    required this.expiresAt,
  });
  final String userId;
  final Color color;
  final String icon;
  final DateTime expiresAt;
}

class _GiftEffectHostState extends State<GiftEffectHost> with TickerProviderStateMixin {
  late final AnimationController _vfx = AnimationController(vsync: this);
  late final AnimationController _comboBurst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  int _comboMilestone = 0;
  Offset? _comboTargetLocal;
  Color _comboBurstColor = const Color(0xFFFF9CC4);

  GiftVfxItem? _playing;
  Widget? _cachedVfxWidget;
  int _playSeq = 0;
  Timer? _watchdog;
  Timer? _auraPruneTimer;
  StreamSubscription<GiftEvent>? _sub;
  final List<_Flight> _flights = <_Flight>[];
  final ValueNotifier<int> _flightsVersion = ValueNotifier<int>(0);
  final Map<String, _SeatAura> _seatAuras = <String, _SeatAura>{};
  final ValueNotifier<int> _aurasVersion = ValueNotifier<int>(0);
  int _flightSeq = 0;
  DateTime? _lastComboFlightAt;
  final GlobalKey _overlayKey = GlobalKey(debugLabel: 'gift-overlay');

  @override
  void initState() {
    super.initState();
    _vfx.addStatusListener(_onVfxStatus);
    _vfx.addListener(_hapticTick);
    _comboBurst.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted && _comboMilestone != 0) {
        setState(() => _comboMilestone = 0);
      }
    });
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

  Offset? _localSeatCenter(String? userId) {
    if (userId == null || userId.isEmpty) return null;
    final box = _overlayKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final global = GiftTargetRegistry.instance.centerOf(userId);
    if (global == null || !global.isFinite) return null;
    return box.globalToLocal(global);
  }

  VfxSceneContext? _buildSceneContext(GiftVfxItem item) {
    final ev = item.event;
    if (ev == null) return null;
    return VfxSceneContext(
      senderName: ev.sender.displayName,
      receiverName: ev.receiver.displayName,
      senderAvatarUrl: ev.sender.avatarUrl,
      receiverAvatarUrl: ev.receiver.avatarUrl,
      senderInitials: ev.sender.initials,
      receiverInitials: ev.receiver.initials,
      roomName: (widget.roomTitle ?? '').trim().isNotEmpty ? widget.roomTitle!.trim() : 'Phòng Live',
      senderOffset: _localSeatCenter(ev.sender.id),
      receiverOffset: _localSeatCenter(ev.receiver.id),
      comboCount: ev.comboCount ?? ev.count,
    );
  }

  void _installPersistentAuras(GiftVfxItem item) {
    final ev = item.event;
    if (ev == null) return;
    final now = DateTime.now();
    switch (item.giftId) {
      case kGiftRainUmbrella:
        _seatAuras[ev.receiver.id] = _SeatAura(
          userId: ev.receiver.id,
          color: const Color(0xFF7ED8FF),
          icon: '☂️',
          expiresAt: now.add(const Duration(seconds: 10)),
        );
        break;
      case kGiftBiolumCamp:
        _seatAuras[ev.receiver.id] = _SeatAura(
          userId: ev.receiver.id,
          color: const Color(0xFFFFAE4C),
          icon: '🔥',
          expiresAt: now.add(const Duration(seconds: 10)),
        );
        break;
      case kGiftAuroraSymphony:
        final exp = now.add(const Duration(seconds: 30));
        _seatAuras[ev.sender.id] = _SeatAura(
          userId: ev.sender.id,
          color: const Color(0xFF68FFCE),
          icon: '🌌',
          expiresAt: exp,
        );
        _seatAuras[ev.receiver.id] = _SeatAura(
          userId: ev.receiver.id,
          color: const Color(0xFFFF98CC),
          icon: '🌌',
          expiresAt: exp,
        );
        break;
      default:
        return;
    }
    _aurasVersion.value = _aurasVersion.value + 1;
    _scheduleAuraPrune();
  }

  void _scheduleAuraPrune() {
    _auraPruneTimer?.cancel();
    if (_seatAuras.isEmpty) return;
    _auraPruneTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      final now = DateTime.now();
      final before = _seatAuras.length;
      _seatAuras.removeWhere((_, a) => !a.expiresAt.isAfter(now));
      if (_seatAuras.length != before) {
        _aurasVersion.value = _aurasVersion.value + 1;
      }
      if (_seatAuras.isNotEmpty) _scheduleAuraPrune();
    });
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
    final sceneCtx = _buildSceneContext(item);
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
        sceneContext: sceneCtx,
        audioLevelListenable:
            item.giftId == kGiftAuroraSymphony ? widget.audioLevelListenable : null,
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
    _hapticStage = 0;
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
    _installPersistentAuras(item);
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
  int _hapticStage = 0;

  /// Synchronized Haptics driven by the single VFX timeline across VIP & 7 Storyboards.
  void _hapticTick() {
    final item = _playing;
    if (item == null) return;
    final sec = _vfx.value * item.durationMs / 1000.0;
    if (item.giftId == kGiftMeteorVip) {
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
      return;
    }

    switch (item.giftId) {
      case kGiftRainUmbrella:
        if (_hapticStage == 0 && sec >= 0.8) {
          _hapticStage = 1;
          Haptics.tap();
        } else if (_hapticStage == 1 && sec >= 1.5) {
          _hapticStage = 2;
          Haptics.tap();
        }
        break;
      case kGiftHoianLantern:
        if (_hapticStage == 0 && sec >= 3.5) {
          _hapticStage = 1;
          Haptics.impact();
        }
        break;
      case kGiftDalatFireflies:
        if (_hapticStage == 0 && sec >= 3.6) {
          _hapticStage = 1;
          Haptics.impact();
        } else if (_hapticStage == 1 && sec >= 3.95) {
          _hapticStage = 2;
          Haptics.tap();
        }
        break;
      case kGiftBiolumCamp:
        if (_hapticStage == 0 && sec >= 1.8) {
          _hapticStage = 1;
          Haptics.tap();
        } else if (_hapticStage == 1 && sec >= 4.2) {
          _hapticStage = 2;
          Haptics.impact();
        }
        break;
      case kGiftCloudTrain:
        if (_hapticStage == 0 && sec >= 2.5) {
          _hapticStage = 1;
          Haptics.tap();
        } else if (_hapticStage == 1 && sec >= 3.6) {
          _hapticStage = 2;
          Haptics.tap();
        } else if (_hapticStage == 2 && sec >= 4.8) {
          _hapticStage = 3;
          Haptics.impact();
        }
        break;
      case kGiftAuroraSymphony:
        if (_hapticStage == 0 && sec >= 3.8) {
          _hapticStage = 1;
          Haptics.heavy();
        }
        break;
      case kGiftGalaxyWedding:
        if (_hapticStage == 0 && sec >= 6.5) {
          _hapticStage = 1;
          Haptics.impact();
        } else if (_hapticStage == 1 && sec >= 7.5) {
          _hapticStage = 2;
          Haptics.impact();
        } else if (_hapticStage == 2 && sec >= 8.5) {
          _hapticStage = 3;
          Haptics.heavy();
        }
        break;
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

  void _triggerComboEvolutionIfMilestone(GiftEvent e, Offset to) {
    final c = e.comboCount ?? e.count;
    if (giftTierOf(e.gift.code) > 2) return;
    if (!kComboEvolutionMilestones.contains(c)) return;
    Haptics.impact();
    if (c >= 99) {
      _seatAuras[e.receiver.id] = _SeatAura(
        userId: e.receiver.id,
        color: e.gift.code == kGiftDewRose || e.gift.code == kGiftFlower
            ? const Color(0xFFFF88BA)
            : const Color(0xFFFFD872),
        icon: e.gift.emoji,
        expiresAt: DateTime.now().add(const Duration(seconds: 10)),
      );
      _aurasVersion.value = _aurasVersion.value + 1;
      _scheduleAuraPrune();
    }
    setState(() {
      _comboMilestone = c;
      _comboTargetLocal = to;
      _comboBurstColor = e.gift.code == kGiftDewRose || e.gift.code == kGiftFlower
          ? const Color(0xFFFF88BA)
          : const Color(0xFFFFD872);
    });
    _comboBurst.forward(from: 0);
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

    _triggerComboEvolutionIfMilestone(e, to);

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
    _auraPruneTimer?.cancel();
    _auraPruneTimer = null;
    _unbind();
    _vfx.removeStatusListener(_onVfxStatus);
    _vfx.removeListener(_hapticTick);
    _vfx.dispose();
    _comboBurst.dispose();
    _flights.clear();
    _flightGeometry.clear();
    _flightsVersion.dispose();
    _seatAuras.clear();
    _aurasVersion.dispose();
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
                  ValueListenableBuilder<int>(
                    valueListenable: _aurasVersion,
                    builder: (_, _, _) {
                      if (_seatAuras.isEmpty) return const SizedBox.shrink();
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          for (final a in _seatAuras.values)
                            if (_localSeatCenter(a.userId) case final c?)
                              Positioned(
                                left: c.dx - 34,
                                top: c.dy - 34,
                                width: 68,
                                height: 68,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: a.color.withValues(alpha: 0.78), width: 2.0),
                                    boxShadow: [
                                      BoxShadow(color: a.color.withValues(alpha: 0.42), blurRadius: 12, spreadRadius: 1),
                                    ],
                                  ),
                                  child: Align(
                                    alignment: Alignment.topRight,
                                    child: Text(a.icon, style: const TextStyle(fontSize: 13)),
                                  ),
                                ),
                              ),
                        ],
                      );
                    },
                  ),
                  ?vfxWidget,
                  if (_comboMilestone > 0)
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _ComboEvolutionPainter(
                          progress: _comboBurst,
                          milestone: _comboMilestone,
                          target: _comboTargetLocal,
                          color: _comboBurstColor,
                        ),
                      ),
                    ),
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

/// Ultra-lightweight Combo Evolution burst (x9 / x66 / x99 / x520) rendered via
/// ONE single `SpriteBatch.flush()` GPU call.
class _ComboEvolutionPainter extends CustomPainter {
  _ComboEvolutionPainter({
    required this.progress,
    required this.milestone,
    required this.target,
    required this.color,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final int milestone;
  final Offset? target;
  final Color color;
  final SpriteBatch _batch = SpriteBatch(120);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !size.isFinite) return;
    final t = progress.value.clamp(0.0, 1.0);
    if (t <= 0.001 || t >= 0.999) return;
    final w = size.width;
    final h = size.height;
    final sc = w / 390.0;
    final focus = (target != null && target!.isFinite) ? target! : Offset(w * 0.5, h * 0.34);
    final env = smoothstep(0.0, 0.15, t) * (1.0 - smoothstep(0.68, 1.0, t));
    _batch.clear();

    // Expanding golden halo ring around receiver seat
    _batch.addColor(focus.dx, focus.dy, (24 + 92 * Curves.easeOutCubic.transform(t)) * sc, color, env * 0.85, tile: VfxGlowSprites.tileRing);

    // Full-screen petal/star evolution shower for x99 / x520; tighter burst for x9 / x66
    final count = GiftDensityGovernor.instance.scale(milestone >= 99 ? 88 : 36);
    for (var i = 0; i < count; i++) {
      final px = milestone >= 99
          ? w * (0.08 + 0.84 * hash(i + 7))
          : focus.dx + math.cos(i * 0.52) * (18 + 115 * t) * sc;
      final py = milestone >= 99
          ? h * (0.05 + t * 0.72) + hash(i + 19) * 45 * sc
          : focus.dy + math.sin(i * 0.52) * (18 + 90 * t) * sc;
      _batch.addColor(
        px,
        py,
        (6.0 + 4.0 * hash(i + 31)) * sc,
        i.isEven ? color : const Color(0xFFFFE594),
        env * 0.88,
        tile: milestone >= 66 ? VfxGlowSprites.tilePetal : VfxGlowSprites.tileStar,
        rotation: t * 4.0 + i,
      );
    }
    _batch.flush(canvas);
  }

  @override
  bool shouldRepaint(covariant _ComboEvolutionPainter old) =>
      old.milestone != milestone || old.target != target || old.color != color;
}
