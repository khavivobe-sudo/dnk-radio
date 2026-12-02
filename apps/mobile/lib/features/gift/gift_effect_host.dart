import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/clock_sync.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'chang_e_effect.dart';
import 'gift3d_player.dart';
import 'gift_asset_cache.dart';
import 'gift_banner.dart';
import 'gift_icons.dart';
import 'gift_models.dart';
import 'gift_safe_zone.dart';
import 'gift_sound_service.dart';
import 'gift_video_effect.dart';
import 'painted/dnk_universe_scene.dart';
import 'painted/painted_gift_scene.dart';
import 'painted/painted_registry.dart';
import 'tiered_combo_banner.dart';

/// Synchronized, single-slot gift presentation layer.
///
/// Wrap the live-room content once:
///
/// ```dart
/// GiftEffectHost(
///   events: controller.giftEvents,
///   clock: context.dk.clock,
///   muted: roomMuted,
///   api: controller.api,          // optional: enables the video renderer
///   giftCodes: controller.gifts.map((g) => g.code),
///   child: const LiveRoomBody(),
/// )
/// ```
///
/// For every [GiftEvent] the host:
///  * computes `delay = clock.delayUntil(event.startsAtMs)` and waits exactly
///    that long (the API contract's synchronization anchor), starting late
///    events immediately rather than dropping them;
///  * plays at most one effect at a time, queueing the rest FIFO;
///  * coalesces bursts from the same sender + gift into a `×N` counter;
///  * starts the gift audio with the first painted frame and fades the whole
///    overlay out at the end of `durationMs`;
///  * degrades to a 2.5 s static banner when the OS asks to reduce motion.
///
/// **Gói B (LUỒNG 3):** when [api] is supplied, the host also reads the catalog's
/// `renderer`/`assetTiers`, warms the chosen tier five seconds after the room
/// opens, and plays a full-screen 9:16 video for gifts the server marked
/// `renderer: "video"`. Any missing field, failed download or decode error falls
/// back to the painted Hằng Nga puppet, so an old backend (or a slow CDN) keeps
/// behaving exactly as before.
class GiftEffectHost extends StatefulWidget {
  const GiftEffectHost({
    super.key,
    required this.child,
    required this.events,
    required this.clock,
    this.muted = false,
    this.onEffectStart,
    this.onEffectEnd,
    this.api,
    this.giftCodes = const <String>[],
    this.enableVideo = true,
  });

  /// The live-room content the effects paint over.
  final Widget child;

  /// Authoritative `gift:event` stream from the room controller.
  final Stream<GiftEvent> events;

  /// Server ↔ client clock used to honour [GiftEvent.startsAtMs].
  final ClockSync clock;

  /// When true, visuals play silently.
  final bool muted;

  /// Fired the instant an effect (and its audio) begins.
  final void Function(GiftEvent event)? onEffectStart;

  /// Fired after the effect has finished and faded away.
  final void Function(GiftEvent event)? onEffectEnd;

  /// Optional API client. Supplying it enables the video renderer: the host
  /// fetches the raw gift catalog once so `renderer`/`assetTiers` survive into
  /// [GiftRenderAssetsRegistry]. Without it the host stays puppet-only, which is
  /// exactly the pre-Gói-B behaviour.
  final ApiClient? api;

  /// Catalog gift codes to pre-warm (usually `controller.gifts.map((g) => g.code)`).
  final List<String> giftCodes;

  /// Kill switch for the video path (remote config / debugging).
  final bool enableVideo;

  @override
  State<GiftEffectHost> createState() => _GiftEffectHostState();
}

class _GiftEffectHostState extends State<GiftEffectHost> with SingleTickerProviderStateMixin {
  static const int _maxQueued = 25;
  static const int _maxFutureDelayMs = 8000;
  static const List<String> _popularPreloadPriority = <String>[
    'dnk_universe',
    'hoahong',
    'timbay',
    'canhdong_gio',
    'totinh_langman',
    'thienduong_cotich',
    'sieuxe_neon',
    'rong_anhsang',
  ];

  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 0,
  );
  late final Animation<double> _fadeCurve = CurvedAnimation(
    parent: _fade,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Two-Channel Anti-OOM Queue Controller:
  ///  * Light Channel: Small-Tier horizontal Combo Banners (`×2, ×10, ×99`) + overload drop.
  ///  * Heavy Serial Channel: strict `onFinished() → clear() → playNext()` lifecycle.
  late final TieredGiftQueueController _tiered = TieredGiftQueueController(
    maxHeavyQueue: _maxQueued,
    onBeforePlayNext: _clearActiveHeavyHandles,
  );

  final List<_QueuedGift> _queue = <_QueuedGift>[];
  _QueuedGift? _current;
  GiftEvent? _activeSmallVisual;
  int _smallVisualGen = 0;
  Timer? _smallVisualTimer;
  StreamSubscription<GiftEvent>? _sub;
  Timer? _startTimer;
  Timer? _endTimer;
  bool _reduceMotion = false;
  bool _disposed = false;
  int _generation = 0;

  // ---- Gói B (LUỒNG 3): catalog-driven video renderer ----

  /// Tier for this device (high/mid/low) — resolved once per session.
  late final String _tier = pickGiftTier();

  /// Owns the temp-dir cache and the 5 s preload gate.
  GiftAssetPreloader? _preloader;

  /// Verified video/audio for the effect currently on screen.
  GiftCachedAssets? _currentVideo;

  /// Cache for resolving an effect's files at start time.
  GiftAssetCache? _cache;

  /// True once the raw catalog (with `renderer`/`assetTiers`) was captured.
  bool _catalogCaptured = false;
  bool _catalogFetching = false;

  /// Guards [_bindVideoPipeline] so the provider lookup happens exactly once.
  bool _pipelineBound = false;

  /// Room-entry timestamp, so preloading can wait the contract's 5 s.
  DateTime? _roomEnteredAt;

  @override
  void initState() {
    super.initState();
    setGiftSoundMuted(widget.muted);
    // Warm the players + audio cache before the first gift ever arrives.
    unawaited(preloadGiftSounds());
    // Decode the painted Hằng Nga artwork while the room is open, so the figure
    // is already there on the very first frame of the gift (never “only moon”).
    unawaited(precacheChangEArtwork());
    // …and the client's tracked video choreography (motion timeline).
    unawaited(precacheChangEMotion());
    // Warm the offline-rendered 3D gift sprites + moon-gate stage so the first
    // 3D gift arrives with its sprite already decoded.
    unawaited(Gift3dAssets.warmAll());
    _tiered.addListener(_onTieredStateChanged);
    giftDegradationMode.addListener(_onDegradationChanged);
    _bind();
  }

  void _onTieredStateChanged() {
    if (!_disposed && mounted) setState(() {});
  }

  void _onDegradationChanged() {
    if (!_disposed && mounted) setState(() {});
  }

  void _clearActiveHeavyHandles() {
    // Deterministic VRAM/decoder handle release before launching the next heavy gift.
    _currentVideo = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce != _reduceMotion) _reduceMotion = reduce;
    // The video pipeline is bound here (not in initState) because it may resolve
    // the ApiClient from the widget tree via Provider.
    _bindVideoPipeline();
  }

  /// Sets up the optional video renderer (Gói B).
  ///
  /// Everything is best-effort: no API client, no catalog fields, no writable
  /// temp dir or a dead CDN all leave the painted puppet path untouched.
  void _bindVideoPipeline() {
    if (_pipelineBound || !widget.enableVideo) return;
    _pipelineBound = true;
    _roomEnteredAt = DateTime.now();
    final api = widget.api ?? _contextApi();
    if (api == null) return;
    if (!GiftAssetCache.isSupported) {
      // Web: no disk cache, so the catalog is not needed for playback either.
      return;
    }
    _cache = GiftAssetCache();
    _preloader = GiftAssetPreloader(cache: _cache!);
    // Preload is scheduled, not performed: the contract forbids downloading at
    // room entry, it must wait 5 s (§3.5 rule 1).
    _preloader!.enterRoom(widget.giftCodes, tier: _tier);
    unawaited(_captureCatalog(api));
  }

  /// Last-resort API lookup so the host works without the live room passing one.
  ///
  /// `live_room_page.dart` builds this widget and is owned by another stream, so
  /// the host stays drop-in: `Provider<ApiClient>` is already in the tree (see
  /// `app.dart`), and a missing provider simply keeps the puppet path.
  ApiClient? _contextApi() {
    try {
      return Provider.of<ApiClient>(context, listen: false);
    } catch (_) {
      // No provider above us (tests, previews): stay puppet-only.
      return null;
    }
  }

  /// Fetches the **raw** catalog so `renderer`/`assetTiers` are not lost.
  ///
  /// `ApiClient.giftCatalog()` maps entries into `GiftDef`, which ignores the new
  /// fields; `raw()` keeps the payload intact for [GiftRenderAssetsRegistry].
  Future<void> _captureCatalog(ApiClient api) async {
    if (_catalogCaptured || _catalogFetching || _disposed) return;
    _catalogFetching = true;
    try {
      final json = await api.raw('GET', '/api/v1/gifts/catalog');
      if (_disposed) return;
      final items = json['items'];
      if (items is List && items.isNotEmpty) {
        GiftRenderAssetsRegistry.capture(items);
        _catalogCaptured = true;
        // Re-arm the preloader now that the tiers are known.
        final codes = widget.giftCodes.isNotEmpty
            ? widget.giftCodes
            : <String>[
                for (final item in items)
                  if (item is Map && item['code'] is String)
                    item['code'] as String,
              ];
        _schedulePreload(codes);
      }
    } catch (error) {
      // An old backend returns no `renderer`; the puppet path is already active.
      debugPrint('GiftEffectHost: catalog capture skipped ($error)');
    } finally {
      _catalogFetching = false;
    }
  }

  /// Arms the 5 s preload gate, prioritizing popular Small/Medium/VIP gifts first.
  void _schedulePreload(List<String> codes) {
    final preloader = _preloader;
    if (preloader == null || codes.isEmpty || _disposed) return;
    final prioritized = <String>[
      for (final p in _popularPreloadPriority)
        if (codes.contains(p)) p,
      for (final c in codes)
        if (!_popularPreloadPriority.contains(c)) c,
    ];
    final enteredAt = _roomEnteredAt ?? DateTime.now();
    final elapsed = DateTime.now().difference(enteredAt);
    final remaining = kGiftPreloadDelay - elapsed;
    preloader.enterRoom(
      prioritized,
      tier: _tier,
      delay: remaining.isNegative ? Duration.zero : remaining,
    );
  }

  /// True when the GPU hardware video path can be attempted for [event].
  /// Respects OS `reduceMotion` and runtime [giftDegradationMode].
  bool _videoPossible(GiftEvent event) {
    if (!widget.enableVideo) return false;
    if (_reduceMotion) return false;
    if (giftDegradationMode.value != GiftDegradationMode.full) return false;
    if (!giftVideoFilePlaybackSupported) return false;
    // Bundled Split-Alpha YYEVA clips can play directly via GPU shader with 0 ms download.
    if (kBundledVapAssetPaths.containsKey(event.gift.code) &&
        VapAlphaShaderCache.isSupported) {
      return true;
    }
    if (_cache == null) return false;
    final assets = GiftRenderAssetsRegistry.of(event.gift.code);
    return assets.canRenderVideo(_tier);
  }

  @override
  void didUpdateWidget(covariant GiftEffectHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.events != widget.events) _bind();
    if (oldWidget.muted != widget.muted) {
      setGiftSoundMuted(widget.muted);
      if (!widget.muted && _current != null) {
        unawaited(playGiftSound(_current!.event.gift.code));
      }
    }
  }

  void _bind() {
    _sub?.cancel();
    _sub = widget.events.listen(
      _accept,
      onError: (Object _) {
        // A broken socket must never take the room down with it.
      },
    );
  }

  // ------------------------------------------------------------------ queue
  void _accept(GiftEvent event) {
    if (_disposed) return;

    // 1. Light Channel (Small Tier: 1–99💎 rapid-fire combo gifts):
    //    Never blocks Heavy Serial Queue; coalesces into sliding Combo Banners
    //    (`×2, ×10, ×99`) with overload visual shedding under room flood.
    if (GiftLadderTier.ofGift(event.gift).isSmall) {
      final shouldAnimate = _tiered.enqueue(event, nowMs: widget.clock.nowMs);
      if (!widget.muted && shouldAnimate) {
        unawaited(playGiftSound(event.gift.code));
      }
      if (shouldAnimate &&
          !_reduceMotion &&
          giftDegradationMode.value != GiftDegradationMode.staticFallback) {
        _triggerSmallSafeZoneVisual(event);
      }
      widget.onEffectStart?.call(event);
      return;
    }

    // 2. Heavy Serial Channel (Medium & Luxury Tiers):
    //    Single-slot strict serial playback (`maxConcurrent = 1`).
    final current = _current;
    // A burst from the same sender for the same gift while it is already on
    // screen just increments the counter — no duplicate replay.
    if (current != null && _sameGift(current.event, event)) {
      setState(() => current.count += event.count);
      return;
    }
    if (_queue.isNotEmpty && _sameGift(_queue.last.event, event)) {
      setState(() => _queue.last.count += event.count);
      return;
    }
    if (_queue.length >= _maxQueued) _queue.removeLast();
    // Prioritize Luxury over Medium; preserve server startsAtMs FIFO within same tier.
    final incomingTier = GiftLadderTier.ofGift(event.gift).index;
    var index = _queue.length;
    while (index > 0) {
      final prev = _queue[index - 1].event;
      final prevTier = GiftLadderTier.ofGift(prev.gift).index;
      if (incomingTier > prevTier ||
          (incomingTier == prevTier && prev.startsAtMs > event.startsAtMs)) {
        index--;
      } else {
        break;
      }
    }
    setState(() => _queue.insert(index, _QueuedGift(event)));
    _pump();
  }

  /// Launches a lightweight, non-blocking Safe-Zone visual for a Small-Tier combo gift.
  /// Always uses the lightweight GPU vector scene (0 hardware video decoders) so it
  /// can NEVER conflict with an active Medium/Luxury YYEVA video decoder.
  void _triggerSmallSafeZoneVisual(GiftEvent event) {
    final gen = ++_smallVisualGen;
    _smallVisualTimer?.cancel();
    final scene = PaintedGiftAssets.videoFallbackFor(event.gift.code);
    final durMs = (scene?.durationMs ?? event.durationMs).clamp(1800, 4500);
    setState(() => _activeSmallVisual = event);
    _smallVisualTimer = Timer(Duration(milliseconds: durMs), () {
      if (_disposed || gen != _smallVisualGen) return;
      _smallVisualTimer = null;
      if (mounted) {
        setState(() => _activeSmallVisual = null);
      }
    });
  }

  bool _sameGift(GiftEvent a, GiftEvent b) =>
      a.gift.code == b.gift.code && a.sender.id == b.sender.id;

  bool _isFullEffect(GiftEvent event) {
    final effect = event.gift.effect.toLowerCase();
    final code = event.gift.code.toLowerCase();
    // The Chang'e painted scene is full-screen…
    if (effect == 'chang_e_fullscreen' || code == 'hangnga') return true;
    // …and so is every tier-4 painted scene. They own their own `durationMs`
    // and must not be capped to the short 3D-sprite window in `_start`.
    return PaintedGiftAssets.has(code) || PaintedGiftAssets.sceneForEffect(effect) != null;
  }

  /// Duration the painted scene should be given. A painted scene is authored to
  /// exactly `event.durationMs`; the host only guards against a bogus server
  /// value (below 1.5 s the animation would never finish its entrance).
  int _paintedDurationMs(GiftEvent event) {
    final scene = PaintedGiftAssets.resolve(event);
    final authored = scene?.durationMs ?? event.durationMs;
    return math.max(1500, authored);
  }

  /// Starts queued gifts at their `startsAtMs` anchor, one at a time.
  void _pump() {
    if (_disposed || _current != null || _queue.isEmpty) return;
    _startTimer?.cancel();
    _startTimer = null;

    final head = _queue.first;
    final delay = widget.clock.delayUntil(head.event.startsAtMs);
    if (delay > 0) {
      // Never wait forever if a bogus timestamp slips through.
      final waitMs = math.min(delay, _maxFutureDelayMs);
      _startTimer = Timer(Duration(milliseconds: waitMs), () {
        _startTimer = null;
        if (!_disposed) _pump();
      });
      return;
    }

    // Slightly late (< 250 ms) or very late (> 2 s): both start right now,
    // never dropped — a late legendary moment is still worth showing.
    _queue.removeAt(0);
    _start(head);
  }

  void _start(_QueuedGift item) {
    final event = item.event;
    final painted = !_reduceMotion ? PaintedGiftAssets.resolve(event) : null;
    final full = !_reduceMotion && _isFullEffect(event);
    final threeD = !_reduceMotion && !full && Gift3dAssets.has(event.gift.code);
    final durationMs = _reduceMotion
        ? 2500
        : painted != null
            // A painted scene is authored to its own length: give it exactly that
            // so the closing dissolve is never cut off mid-fade.
            ? _paintedDurationMs(event)
            : (full
                ? math.max(ChangEEffect.totalDurationMs, event.durationMs)
                : threeD
                    // The 3D sprite loops for a short, punchy moment (2.8–5.2 s);
                    // longer server durations are capped so cheap gifts don't hog
                    // the stage for the full 12 s slot.
                    ? math.max(2800, math.min(event.durationMs, 5200))
                    : math.max(1800, event.durationMs));
    item.displayDurationMs = durationMs;
    final generation = ++_generation;

    setState(() {
      _current = item;
      item.ending = false;
      _currentVideo = null;
      item.videoPending = _videoPossible(event);
    });
    _fade.forward(from: 0);

    if (!widget.muted) unawaited(playGiftSound(event.gift.code));
    widget.onEffectStart?.call(event);

    // Resolve the cached clip in the background while the puppet already paints:
    // if the file is ready the video swaps in on the next frame, otherwise the
    // puppet simply stays. A missing asset never delays the gift.
    if (item.videoPending) {
      unawaited(_resolveVideoFor(item, generation));
    }

    _endTimer?.cancel();
    _endTimer = Timer(Duration(milliseconds: durationMs), () => _finish(generation));
  }

  /// Loads (or verifies) the cached tier for [item] and swaps in the video.
  Future<void> _resolveVideoFor(_QueuedGift item, int generation) async {
    final cache = _cache;
    if (cache == null) return;
    final event = item.event;
    final assets = GiftRenderAssetsRegistry.of(event.gift.code);
    final tier = assets.tierFor(_tier);
    try {
      final cached = await cache.prepareTier(tier);
      if (!mounted || _disposed || generation != _generation) return;
      if (cached == null) {
        // No playable file: mark it so the overlay keeps the puppet.
        setState(() => item.videoPending = false);
        return;
      }
      setState(() {
        _currentVideo = cached;
        item.videoPending = false;
      });
    } catch (error) {
      debugPrint('GiftEffectHost: video resolve failed ($error)');
      if (!mounted || generation != _generation) return;
      setState(() => item.videoPending = false);
    }
  }

  /// Drops back to the puppet when a clip fails to decode mid-flight (§3.6).
  void _onVideoFailed(int generation) {
    if (!mounted || _disposed || generation != _generation) return;
    setState(() {
      _currentVideo = null;
      final current = _current;
      if (current != null) current.videoPending = false;
    });
  }

  /// Drops back to our pixel-matched 60 FPS transparent vector scene if bundled VAP fails.
  void _onBundledVapFailed(int generation) {
    if (!mounted || _disposed || generation != _generation) return;
    setState(() {
      final current = _current;
      if (current != null) {
        current.bundledVapFailed = true;
        current.videoPending = false;
      }
    });
  }

  void _finish(int generation) {
    if (_disposed || generation != _generation) return;
    final current = _current;
    if (current == null || current.ending) return;
    current.ending = true;

    unawaited(
      _fade.reverse().whenComplete(() {
        if (_disposed || generation != _generation) return;
        unawaited(stopGiftSound());
        widget.onEffectEnd?.call(current.event);
        if (!mounted) return;
        // Strict anti-OOM lifecycle: onFinished() → clear() → playNext().
        // Explicitly release active video/audio/VRAM handles BEFORE pumping next item.
        setState(() {
          _current = null;
          _currentVideo = null;
        });
        _tiered.clear();
        _pump();
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _sub?.cancel();
    _startTimer?.cancel();
    _endTimer?.cancel();
    _smallVisualTimer?.cancel();
    _tiered.removeListener(_onTieredStateChanged);
    giftDegradationMode.removeListener(_onDegradationChanged);
    _tiered.dispose();
    if (_current != null) unawaited(stopGiftSound());
    // Leaving the room: stop preloading and free the video/audio handles.
    _preloader?.leaveRoom();
    _preloader?.dispose();
    _preloader = null;
    _cache = null;
    _currentVideo = null;
    _activeSmallVisual = null;
    _fade.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final smallVisual = _activeSmallVisual;
    final smallScene = smallVisual != null
        ? PaintedGiftAssets.videoFallbackFor(smallVisual.gift.code)
        : null;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        // Heavy Serial Channel (Medium & Luxury Tiers — strict maxConcurrent = 1)
        if (_current != null)
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: _fadeCurve,
                child: _buildOverlay(_current!),
              ),
            ),
          ),
        // Light Channel Safe-Zone visual for Small-Tier combo gifts (0 video decoders)
        if (smallVisual != null && smallScene != null)
          Positioned.fill(
            child: IgnorePointer(
              child: _SmallSafeZoneVisual(
                key: ValueKey<String>('small-vis-$_smallVisualGen'),
                scene: smallScene,
                durationMs: smallScene.durationMs,
              ),
            ),
          ),
        // Light Channel horizontal sliding Combo Banner stack (`×2, ×10, ×99`)
        if (_tiered.comboBanners.isNotEmpty)
          TieredComboBannerStack(entries: _tiered.comboBanners),
      ],
    );
  }

  Widget _buildOverlay(_QueuedGift item) {
    final event = item.event;
    final merged = item.count == event.count
        ? event
        : GiftEvent(
            eventId: event.eventId,
            roomId: event.roomId,
            gift: event.gift,
            sender: event.sender,
            receiver: event.receiver,
            startsAtMs: event.startsAtMs,
            count: item.count,
            durationMs: event.durationMs,
          );

    if (_reduceMotion) {
      return _ReducedMotionMoment(event: merged);
    }
    // Low-end degradation mode: Static icon card + animated sender badge inside Safe Zone.
    if (giftDegradationMode.value == GiftDegradationMode.staticFallback) {
      return _StaticFallbackGiftCard(event: merged);
    }
    // Gói B: the server-controlled video renderer wins when a verified clip is
    // ready and degradation mode is `full`.
    final allowVideo = giftDegradationMode.value == GiftDegradationMode.full;
    final cached = allowVideo ? _currentVideo : null;
    final bundledVap = allowVideo ? kBundledVapAssetPaths[event.gift.code] : null;
    if (cached != null) {
      final assets = GiftRenderAssetsRegistry.of(event.gift.code);
      final tier = assets.tierFor(_tier);
      if (tier.isVideo) {
        return GiftVideoEffect(
          key: ValueKey<String>('gift-video-${event.eventId}'),
          eventId: event.eventId,
          assets: cached,
          startsAtMs: event.startsAtMs,
          nowMs: widget.clock.nowMs,
          durationMs: item.displayDurationMs,
          muted: widget.muted,
          giftName: event.gift.name,
          event: merged,
          onFinished: _finishFromVideo,
          onFailed: () => _onVideoFailed(_generation),
        );
      }
    } else if (bundledVap != null &&
        widget.enableVideo &&
        giftVideoFilePlaybackSupported &&
        VapAlphaShaderCache.isSupported &&
        !item.bundledVapFailed) {
      // Instant 0 ms bundled Split-Alpha VAP MP4 playback with GPU alpha shader!
      return GiftVideoEffect(
        key: ValueKey<String>('gift-vap-bundled-${event.eventId}'),
        eventId: event.eventId,
        bundledAssetPath: bundledVap,
        startsAtMs: event.startsAtMs,
        nowMs: widget.clock.nowMs,
        durationMs: item.displayDurationMs,
        muted: widget.muted,
        giftName: event.gift.name,
        event: merged,
        onFinished: _finishFromVideo,
        onFailed: () => _onBundledVapFailed(_generation),
      );
    }
    // Tier 4 — painted bespoke scenes (v3.4.0). These are the primary renderer
    // for the five new gifts and the guaranteed fallback for their `low` tier:
    // the scene needs no asset, so it can never fail to a white screen.
    //
    // `resolveForEvent` also covers the six pre-rendered catalogue gifts: when
    // their clip is missing or undecodable they resolve to a procedural scene
    // instead of the 2.5 s mini burst, so a legendary gift never degrades to a
    // sparkle. The combo count rides along so a repeated gift escalates.
    //
    // While the clip is still resolving (`videoPending`) the fallback is held
    // back: the puppet shows immediately, and if the file turns out to be
    // missing this same setState replaces it with the full procedural scene.
    //
    // Keyed by whether the fallback is active: when it switches on after a
    // failed resolve, the ValueKey changes, so Flutter builds a fresh
    // PaintedGiftPlayer and its AnimationController restart the timeline from
    // zero. Reusing the key would hand the new scene a controller already at
    // 0.4, which is why a fallback would otherwise appear mid-effect.
    final usingFallback =
        !item.videoPending && !PaintedGiftAssets.has(event.gift.code);
    final painted = PaintedGiftAssets.resolveForEvent(
      event,
      item.count,
      allowVideoFallback: !item.videoPending,
    );
    if (painted != null) {
      return PaintedGiftPlayer(
        key: ValueKey<String>(
          'gift-painted-${event.eventId}${usingFallback ? '-fallback' : ''}',
        ),
        scene: painted,
        event: merged,
        durationMs: item.displayDurationMs,
        onFinished: null, // the host owns the slot (see `_endTimer`)
      );
    }
    if (_isFullEffect(event)) {
      return ChangEEffect(event: merged);
    }
    if (Gift3dAssets.has(event.gift.code)) {
      // Legacy 3D-rendered sprite. Disabled since v3.4.0 (see Gift3dAssets.enabled).
      return Gift3dPlayer(event: merged);
    }
    return _MiniGiftOverlay(event: merged, durationMs: item.displayDurationMs);
  }

  /// Called by [GiftVideoEffect] when the clip ends.
  ///
  /// The host's own `_endTimer` usually fires first (it owns the 12 s window);
  /// this keeps the exit prompt when the clip is shorter than its slot.
  void _finishFromVideo() {
    if (_disposed) return;
    _finish(_generation);
  }
}

// =============================================================================
class _QueuedGift {
  _QueuedGift(this.event) : count = event.count;

  final GiftEvent event;
  int count;
  int displayDurationMs = 2500;
  bool ending = false;

  /// True while the host is still trying to resolve a video for this gift.
  /// The puppet paints immediately either way (`§3.6` never blocks the stage).
  bool videoPending = false;

  /// True if bundled Split-Alpha VAP playback failed and should fall back to vector scene.
  bool bundledVapFailed = false;
}

// =============================================================================
// REDUCED MOTION — a calm 2.5 s banner instead of the full dance.
// =============================================================================
class _ReducedMotionMoment extends StatelessWidget {
  const _ReducedMotionMoment({required this.event});

  final GiftEvent event;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final safe = LivestreamSafeZone.rectFor(size);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(safe.left, safe.top + 8, size.width - safe.right, 0),
        child: GiftBanner.fromEvent(event),
      ),
    );
  }
}

// =============================================================================
// LOW-END DEGRADATION — Static icon card + animated sender/combo badge (0 video)
// =============================================================================
class _StaticFallbackGiftCard extends StatelessWidget {
  const _StaticFallbackGiftCard({required this.event});

  final GiftEvent event;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final safe = LivestreamSafeZone.rectFor(size);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fromRect(
          rect: safe,
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.85, end: 1.0),
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutBack,
              builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    colors: [Color(0xE622133B), Color(0xE6120A22)],
                  ),
                  border: Border.all(
                    color: DnkColors.goldBright.withValues(alpha: 0.72),
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.30),
                      blurRadius: 24,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (event.gift.code == 'dnk_universe')
                      Image.asset(
                        DnkUniverseVectorScene.iconAssetPath,
                        width: 72,
                        height: 72,
                        errorBuilder: (_, __, ___) => GiftIcon(
                          code: event.gift.code,
                          emoji: event.gift.emoji,
                          size: 62,
                          glow: true,
                        ),
                      )
                    else
                      GiftIcon(
                        code: event.gift.code,
                        emoji: event.gift.emoji,
                        size: 62,
                        glow: true,
                      ),
                    const SizedBox(height: 10),
                    Text(
                      event.gift.name,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: DnkColors.goldBright,
                      ),
                    ),
                    const SizedBox(height: 8),
                    GiftBanner.fromEvent(event),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// LIGHT CHANNEL SMALL-TIER SAFE-ZONE VISUAL (0 video decoders, non-blocking)
// =============================================================================
class _SmallSafeZoneVisual extends StatefulWidget {
  const _SmallSafeZoneVisual({
    super.key,
    required this.scene,
    required this.durationMs,
  });

  final PaintedGiftScene scene;
  final int durationMs;

  @override
  State<_SmallSafeZoneVisual> createState() => _SmallSafeZoneVisualState();
}

class _SmallSafeZoneVisualState extends State<_SmallSafeZoneVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: math.max(1200, widget.durationMs)),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) => CustomPaint(
          painter: _SmallSceneCustomPainter(
            scene: widget.scene,
            t: _ctrl.value,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _SmallSceneCustomPainter extends CustomPainter {
  const _SmallSceneCustomPainter({required this.scene, required this.t});

  final PaintedGiftScene scene;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    scene.paint(canvas, size, t, PaintedDetail.medium);
  }

  @override
  bool shouldRepaint(covariant _SmallSceneCustomPainter old) =>
      old.t != t || old.scene != scene;
}

// =============================================================================
// SMALL GIFT — themed sparkle burst + receipt banner.
// =============================================================================
class _MiniGiftOverlay extends StatefulWidget {
  const _MiniGiftOverlay({required this.event, required this.durationMs});

  final GiftEvent event;
  final int durationMs;

  @override
  State<_MiniGiftOverlay> createState() => _MiniGiftOverlayState();
}

class _MiniGiftOverlayState extends State<_MiniGiftOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: math.max(1200, widget.durationMs)),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final top = (media?.padding.top ?? 0) + 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final s = math.min(constraints.maxWidth, constraints.maxHeight);
        return Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0x6605030B)),
            RepaintBoundary(
              child: CustomPaint(
                painter: _GiftBurstPainter(_c, widget.event.gift.code),
                isComplex: true,
                willChange: true,
              ),
            ),
            Align(
              alignment: const Alignment(0, -0.02),
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, child) {
                  final v = _c.value;
                  final pop = Curves.easeOutBack.transform(math.min(1.0, v * 4.5));
                  final settle = 1 - 0.10 * Curves.easeIn.transform(((v - 0.6) / 0.4).clamp(0.0, 1.0));
                  final fade = v < 0.08 ? v / 0.08 : (v > 0.92 ? (1 - v) / 0.08 : 1.0);
                  return Opacity(
                    opacity: fade.clamp(0.0, 1.0),
                    child: Transform.scale(scale: pop * settle, child: child),
                  );
                },
                child: Container(
                  padding: EdgeInsets.all(s * 0.06),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        DnkColors.gold.withValues(alpha: 0.22),
                        DnkColors.gold.withValues(alpha: 0.06),
                        Colors.transparent,
                      ],
                    ),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.45),
                      width: 1,
                    ),
                  ),
                  child: GiftIcon(
                    code: widget.event.gift.code,
                    size: s * 0.20,
                    emoji: widget.event.gift.emoji,
                    glow: true,
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment(0, media != null ? 0.62 : 0.62),
              child: Text(
                widget.event.gift.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13 * (s / 390),
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: DnkColors.goldBright,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 10)],
                ),
              ),
            ),
            Positioned(
              top: top,
              left: 14,
              right: 14,
              child: GiftBanner.fromEvent(widget.event),
            ),
          ],
        );
      },
    );
  }
}

/// Themed sparkle ring: petals for flowers, hearts, stars, moon dust…
class _GiftBurstPainter extends CustomPainter {
  _GiftBurstPainter(this.animation, this.code) : super(repaint: animation) {
    var seed = 7;
    for (final unit in code.codeUnits) {
      seed = (seed * 31 + unit) & 0x7fffffff;
    }
    _rng = math.Random(seed);
    _specks = List<_Speck>.generate(30, (i) {
      final angle = (i / 30) * math.pi * 2 + _rng.nextDouble() * 0.22;
      return _Speck(
        angle: angle,
        distance: 0.22 + _rng.nextDouble() * 0.30,
        size: 0.8 + _rng.nextDouble() * 1.8,
        phase: _rng.nextDouble() * 0.5,
        spin: (_rng.nextDouble() - 0.5) * 3,
      );
    });
  }

  final Animation<double> animation;
  final String code;
  late final math.Random _rng;
  late final List<_Speck> _specks;

  _BurstTheme get _theme => _BurstTheme.of(code);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final v = animation.value;
    final s = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height * 0.48);
    final theme = _theme;

    // Expanding halo ring.
    if (v < 0.7) {
      final t = v / 0.7;
      final radius = s * (0.10 + 0.46 * Curves.easeOutCubic.transform(t));
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * (1 - t)
          ..color = theme.primary.withValues(alpha: 0.45 * (1 - t)),
      );
    }
    // Central bloom.
    canvas.drawCircle(
      center,
      s * 0.20,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            theme.glow.withValues(alpha: 0.30 * (1 - v * 0.8)),
            theme.glow.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: s * 0.20)),
    );

    final paint = Paint();
    for (final speck in _specks) {
      final t = ((v - speck.phase) / (1 - speck.phase)).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final travel = Curves.easeOutCubic.transform(t);
      final distance = s * speck.distance * travel;
      final pos = center +
          Offset(math.cos(speck.angle), math.sin(speck.angle)) * distance +
          Offset(0, -s * 0.05 * t * t);
      final alpha = (1 - t) * 0.9;
      if (alpha <= 0.02) continue;
      paint
        ..color = theme.primary.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      final scale = speck.size * (1 - t * 0.3);
      switch (theme.shape) {
        case _BurstShape.petal:
          canvas.save();
          canvas.translate(pos.dx, pos.dy);
          canvas.rotate(speck.angle + t * speck.spin);
          canvas.drawOval(
            Rect.fromCenter(center: Offset.zero, width: scale * 3.4, height: scale * 5.4),
            paint,
          );
          canvas.restore();
          break;
        case _BurstShape.heart:
          _heart(canvas, pos, scale * 2.2, paint);
          break;
        case _BurstShape.star:
          _star(canvas, pos, scale * 2.2, speck.angle + t * speck.spin, paint);
          break;
        case _BurstShape.ember:
          canvas.drawCircle(pos, scale * (1.4 + t), paint);
          break;
      }
    }
  }

  void _heart(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy + r * 0.85)
      ..cubicTo(c.dx - r * 1.1, c.dy - r * 0.1, c.dx - r * 0.55, c.dy - r, c.dx, c.dy - r * 0.32)
      ..cubicTo(c.dx + r * 0.55, c.dy - r, c.dx + r * 1.1, c.dy - r * 0.1, c.dx, c.dy + r * 0.85)
      ..close();
    canvas.drawPath(path, paint);
  }

  void _star(Canvas canvas, Offset c, double r, double rotation, Paint paint) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5 + rotation;
      final rr = i.isEven ? r : r * 0.34;
      final p = c + Offset(math.cos(a), math.sin(a)) * rr;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _GiftBurstPainter old) =>
      old.animation != animation || old.code != code;
}

class _Speck {
  const _Speck({
    required this.angle,
    required this.distance,
    required this.size,
    required this.phase,
    required this.spin,
  });

  final double angle;
  final double distance;
  final double size;
  final double phase;
  final double spin;
}

enum _BurstShape { petal, heart, star, ember }

class _BurstTheme {
  const _BurstTheme({
    required this.primary,
    required this.glow,
    required this.shape,
  });

  final Color primary;
  final Color glow;
  final _BurstShape shape;

  static _BurstTheme of(String code) {
    final c = code.toLowerCase();
    if (c.contains('tim') || c.contains('heart')) {
      return const _BurstTheme(
        primary: DnkColors.heart,
        glow: Color(0xFFFF8FB0),
        shape: _BurstShape.heart,
      );
    }
    if (c.contains('sao') || c.contains('star')) {
      return const _BurstTheme(
        primary: DnkColors.goldBright,
        glow: DnkColors.goldGlow,
        shape: _BurstShape.star,
      );
    }
    if (c.contains('bonghoa') || c.contains('hoa') || c.contains('lotus')) {
      return const _BurstTheme(
        primary: DnkColors.lotus,
        glow: Color(0xFFFFC6DA),
        shape: _BurstShape.petal,
      );
    }
    if (c.contains('longden') || c.contains('den') || c.contains('phoenix')) {
      return const _BurstTheme(
        primary: Color(0xFFFFB15C),
        glow: DnkColors.goldGlow,
        shape: _BurstShape.ember,
      );
    }
    return const _BurstTheme(
      primary: DnkColors.moon,
      glow: DnkColors.moon,
      shape: _BurstShape.star,
    );
  }
}
