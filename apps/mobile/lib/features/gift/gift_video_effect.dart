import 'dart:async';
import 'dart:io' show File;
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'dnk_universe_mask_overlay.dart';
import 'gift_asset_cache.dart';
import 'gift_banner.dart';
import 'gift_models.dart';
import 'gift_safe_zone.dart';

export 'dnk_universe_mask_overlay.dart';

/// Shared cached FragmentProgram for `shaders/vap_alpha.frag` (loaded once per app session).
class VapAlphaShaderCache {
  VapAlphaShaderCache._();

  static const String assetPath = 'shaders/vap_alpha.frag';
  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _loading;

  static bool get isSupported => ui.ImageFilter.isShaderFilterSupported;

  static Future<ui.FragmentProgram?> load() {
    if (!isSupported) return Future<ui.FragmentProgram?>.value(null);
    if (_program != null) return Future<ui.FragmentProgram?>.value(_program);
    return _loading ??= _loadInternal();
  }

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      _program = await ui.FragmentProgram.fromAsset(assetPath);
      return _program;
    } catch (error) {
      debugPrint('VapAlphaShaderCache: shader load failed ($error)');
      _loading = null;
      return null;
    }
  }
}

/// Returns `true` when [videoSize] uses YYEVA / VAP side-by-side Split-Alpha
/// packing (`[RGB left half | Alpha mask right half]`, i.e., landscape `w > h`
/// for a 9:16 portrait or 1:1 square mobile gift).
bool isSplitAlphaVapSize(Size videoSize) {
  if (videoSize.isEmpty) return false;
  return videoSize.width > videoSize.height * 1.02;
}

/// Returns `true` when a Split-Alpha YYEVA MP4 has a 1:1 square visible canvas
/// (`1024×512`, `768×384`, `1500×750` -> `512×512`, `384×384`, `750×750` Small Tier)
/// so the player frames it cleanly inside [LivestreamSafeZone] rather than stretching.
bool isSquareSmallSplitAlphaSize(Size videoSize) {
  if (!isSplitAlphaVapSize(videoSize)) return false;
  final visibleW = videoSize.width / 2.0;
  return (visibleW - videoSize.height).abs() <= 4.0;
}

/// Bundled mid-tier 24fps YYEVA Split-Alpha MP4 asset paths for all 19 signature
/// gifts (5 Small Combo + 6 Medium + 8 Luxury), enabling 0 ms instant playback.
const Map<String, String> kBundledVapAssetPaths = <String, String>{
  // Small Tier (Combo Ladder — 512x512 / 750x750 @ 24fps)
  'hoahong': 'assets/gift-video/hoahong_720.mp4',
  'timbay': 'assets/gift-video/timbay_720.mp4',
  'bongbay_tinhyeu': 'assets/gift-video/bongbay_tinhyeu_720.mp4',
  'hopnhan_nho': 'assets/gift-video/hopnhan_nho_720.mp4',
  // v7.0 — Dâng Hoa Nguyệt Quế: layered white roses + pink carnations, ribbon bow,
  // spiralling petals. 512×512 so it reads cleanly in the combo banner too.
  'tang_hoa': 'assets/gift-video/tang_hoa_720.mp4',
  // Medium Tier (Safe-Zone 9:16 @ 24fps)
  'canhdong_gio': 'assets/gift-video/canhdong_gio_720.mp4',
  'mua_saobang': 'assets/gift-video/mua_saobang_720.mp4',
  'hoiuc_muathu': 'assets/gift-video/hoiuc_muathu_720.mp4',
  'capdoi_tinhyeu': 'assets/gift-video/capdoi_tinhyeu_720.mp4',
  'chuyendoita': 'assets/gift-video/chuyendoita_720.mp4',
  // v7.0 — Soi Trăng Sáng: moon rising over a lake, mirrored glints, a girl on a
  // stone bridge, drifting mist and fireflies. The moon brightens across the clip.
  'soi_trang': 'assets/gift-video/soi_trang_720.mp4',
  // Luxury / VIP Tier (Full Safe-Zone 9:16 @ 24fps + YYEVA mask_text/mask_image)
  'phaohoa_ruc_ro': 'assets/gift-video/phaohoa_ruc_ro_720.mp4',
  'totinh_langman': 'assets/gift-video/totinh_langman_720.mp4',
  'thienduong_cotich': 'assets/gift-video/thienduong_cotich_720.mp4',
  'sieuxe_neon': 'assets/gift-video/sieuxe_neon_720.mp4',
  'vutru_nganha': 'assets/gift-video/vutru_nganha_720.mp4',
  'duthuyen_hoanggia': 'assets/gift-video/duthuyen_hoanggia_720.mp4',
  'rong_anhsang': 'assets/gift-video/rong_anhsang_720.mp4',
  // v7.0 — Vũ Khúc Cổ Trang: an articulated classical dancer in three beats
  // (turn → fan toss → sleeve arc), flanked by red lanterns with gold dust.
  'co_trang_mua': 'assets/gift-video/co_trang_mua_720.mp4',
  'dnk_universe': 'assets/gift-video/dnk_universe_720.mp4',
  // v8.0 — four more alpha vector clips. Each is a painted 2D scene exported as a
  // YYEVA split-alpha MP4, so the file stays small while the motion reads 3D.
  'hoa_anh_dao': 'assets/gift-video/hoa_anh_dao_720.mp4',
  'cau_vong_sao': 'assets/gift-video/cau_vong_sao_720.mp4',
  'phao_dang': 'assets/gift-video/phao_dang_720.mp4',
  'den_long': 'assets/gift-video/den_long_720.mp4',
};

/// Mega VIP Super Gift codes that trigger a luxury gold-cyan VAPX VIP crest.
const Set<String> kMegaVipGiftCodes = <String>{
  'sieuxe_neon',
  'duthuyen_hoanggia',
  'rong_anhsang',
  'hangnga',
  'dnk_universe',
};

/// Gói B / v6.1 — Full-screen **Transparent Alpha-Channel VAP** Gift Video Player
/// (TikTok Live / Bigo Live style).
///
/// Key upgrades over v5:
///  * **Zero opaque black backdrop**: Live Room seats, DJ avatars, and chat stay
///    visible underneath every transparent pixel.
///  * **True GPU Split-Alpha VAP decoding** (`shaders/vap_alpha.frag` via
///    `ui.ImageFilter.shader` on Flutter Impeller): decodes side-by-side
///    `[RGB | Alpha]` H.264 MP4s using **1 single hardware decoder**
///    (`maxConcurrentHeavyDecoders = 1`).
///  * **Luma-Alpha Keying** for legacy dark-backdrop clips (`aurora`, `crystal`,
///    `ember`, `halo`, `solar`, `void`) so they also float cleanly over the room.
///  * **Safe Degradation**: If Impeller shader filtering is unavailable (e.g. Web
///    or Skia software), Split-Alpha VAP clips invoke [onFailed] cleanly so
///    [GiftEffectHost] renders the pixel-matched 60 FPS transparent vector scene.
///  * **VAPX Personalization Ribbon**: Displays sender/receiver glass banner
///    (and romantic `sender ♥ receiver` crest on confession/couple gifts).
class GiftVideoEffect extends StatefulWidget {
  const GiftVideoEffect({
    super.key,
    required this.eventId,
    this.assets,
    this.bundledAssetPath,
    required this.startsAtMs,
    required this.nowMs,
    this.durationMs = kGiftDefaultDurationMs,
    this.muted = false,
    this.onFinished,
    this.onFailed,
    this.vignette = false,
    this.giftName,
    this.event,
  }) : assert(
          assets != null || bundledAssetPath != null,
          'Either cached file assets or a bundledAssetPath must be supplied.',
        );

  /// Idempotency id of the gift (`transactionId` / `eventId`).
  final String eventId;

  /// Verified cached files from [GiftAssetCache] (optional if [bundledAssetPath] is set).
  final GiftCachedAssets? assets;

  /// Optional Flutter asset path (e.g. `assets/gift-video/canhdong_gio_720.mp4`).
  final String? bundledAssetPath;

  /// Server epoch anchor for synchronized start (§3.5).
  final int startsAtMs;

  /// Caller-supplied server clock reading.
  final int nowMs;

  final int durationMs;

  /// When true the clip plays silently (room muted).
  final bool muted;

  /// Fired once when the clip ends or its display window elapses.
  final VoidCallback? onFinished;

  /// Fired when the video or alpha shader cannot run (caller falls back to vector scene).
  final VoidCallback? onFailed;

  /// Optional subtle edge vignette (disabled by default for transparent VAP overlays).
  final bool vignette;

  /// Optional gift name, shown for accessibility.
  final String? giftName;

  /// Optional full [GiftEvent] to render the VAPX personalized sender/receiver banner.
  final GiftEvent? event;

  @override
  State<GiftVideoEffect> createState() => _GiftVideoEffectState();
}

class _GiftVideoEffectState extends State<GiftVideoEffect>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  VideoPlayerController? _video;
  AudioPlayer? _audio;
  ui.FragmentProgram? _shaderProgram;

  late final AnimationController _dnkClock = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: widget.durationMs > 0
          ? widget.durationMs
          : DnkUniverseMaskSpec.durationMs,
    ),
  );

  Timer? _waitTimer;
  Timer? _endTimer;
  int _generation = 0;

  bool _ready = false;
  bool _failed = false;
  bool _finished = false;
  bool _pausedByLifecycle = false;
  bool _disposed = false;

  Duration _resumePosition = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_prepare());
  }

  @override
  void didUpdateWidget(covariant GiftVideoEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.eventId != widget.eventId ||
        oldWidget.assets?.video.path != widget.assets?.video.path ||
        oldWidget.bundledAssetPath != widget.bundledAssetPath ||
        oldWidget.startsAtMs != widget.startsAtMs) {
      unawaited(_restart());
      return;
    }
    if (oldWidget.muted != widget.muted) {
      unawaited(_applyMute());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.inactive:
        unawaited(_pauseForLifecycle());
      case AppLifecycleState.resumed:
        unawaited(_resumeFromLifecycle());
      case AppLifecycleState.detached:
        unawaited(_teardown());
    }
  }

  // ---------------------------------------------------------------- lifecycle
  Future<void> _pauseForLifecycle() async {
    if (_pausedByLifecycle || _finished || !_ready) return;
    final video = _video;
    if (video == null) return;
    _pausedByLifecycle = true;
    _dnkClock.stop();
    try {
      _resumePosition = video.value.position;
      await video.pause();
      await _audio?.pause();
    } catch (error) {
      debugPrint('GiftVideoEffect: pause failed ($error)');
    }
  }

  Future<void> _resumeFromLifecycle() async {
    if (!_pausedByLifecycle || _finished || !_ready) return;
    _pausedByLifecycle = false;
    if (!giftStillPlaying(
      nowMs: widget.nowMs,
      startsAtMs: widget.startsAtMs,
      durationMs: widget.durationMs,
    )) {
      _complete();
      return;
    }
    try {
      final video = _video;
      if (video == null) return;
      if (_resumePosition > Duration.zero) {
        await video.seekTo(_resumePosition);
      }
      await video.play();
      if (widget.event?.gift.code == DnkUniverseMaskSpec.code) {
        unawaited(_dnkClock.forward());
      }
      final audio = _audio;
      if (audio != null && !widget.muted) await audio.resume();
    } catch (error) {
      debugPrint('GiftVideoEffect: resume failed ($error)');
    }
  }

  // ---------------------------------------------------------------- playback
  Future<void> _restart() async {
    _generation++;
    _waitTimer?.cancel();
    _endTimer?.cancel();
    _finished = false;
    _ready = false;
    _failed = false;
    await _disposePlayers();
    if (!mounted) return;
    setState(() {});
    await _prepare();
  }

  Future<void> _prepare() async {
    final generation = ++_generation;
    try {
      final program = await VapAlphaShaderCache.load();
      if (generation != _generation || !mounted) return;
      _shaderProgram = program;

      final cachedFile = widget.assets?.video;
      final VideoPlayerController controller;
      if (cachedFile != null) {
        controller = VideoPlayerController.file(cachedFile);
      } else {
        controller = VideoPlayerController.asset(widget.bundledAssetPath!);
      }

      await controller.initialize();
      if (generation != _generation || !mounted) {
        await controller.dispose();
        return;
      }

      // Guard: a Split-Alpha VAP MP4 requires our GPU alpha shader so the user
      // never sees raw side-by-side [RGB | Mask] frames on non-Impeller platforms.
      if (isSplitAlphaVapSize(controller.value.size) &&
          (!VapAlphaShaderCache.isSupported || _shaderProgram == null)) {
        await controller.dispose();
        if (!mounted || generation != _generation) return;
        setState(() => _failed = true);
        widget.onFailed?.call();
        return;
      }

      await controller.setLooping(false);
      try {
        await controller.setVolume(0);
      } catch (_) {}
      _video = controller;

      final audioFile = widget.assets?.audio;
      if (audioFile != null && !widget.muted) {
        try {
          final player = AudioPlayer(playerId: 'dnk-gift-video-audio');
          await player.setSource(DeviceFileSource(audioFile.path));
          _audio = player;
        } catch (error) {
          debugPrint('GiftVideoEffect: audio prep failed ($error)');
        }
      }

      if (!mounted) return;
      setState(() => _ready = true);
      await _scheduleStart(generation);
    } catch (error) {
      debugPrint('GiftVideoEffect: prepare failed ($error)');
      if (!mounted) return;
      setState(() => _failed = true);
      widget.onFailed?.call();
    }
  }

  Future<void> _scheduleStart(int generation) async {
    if (!mounted || generation != _generation) return;
    final plan = planGiftPlayback(
      nowMs: widget.nowMs,
      startsAtMs: widget.startsAtMs,
      durationMs: widget.durationMs,
    );

    if (plan.waitMs > 0) {
      _waitTimer = Timer(Duration(milliseconds: plan.waitMs), () {
        _waitTimer = null;
        if (!mounted || generation != _generation) return;
        unawaited(_startPlayback(generation, seekTo: 0));
      });
      return;
    }
    await _startPlayback(generation, seekTo: plan.seekTo);
  }

  Future<void> _startPlayback(int generation, {required double seekTo}) async {
    final video = _video;
    if (video == null || !mounted || generation != _generation) return;
    try {
      if (seekTo > 0) {
        await video.seekTo(Duration(milliseconds: (seekTo * 1000).round()));
      } else {
        await video.seekTo(Duration.zero);
      }
      if (!mounted || generation != _generation) return;
      await video.play();
      if (widget.event?.gift.code == DnkUniverseMaskSpec.code) {
        final effectiveDurationMs = widget.durationMs > 0
            ? widget.durationMs
            : DnkUniverseMaskSpec.durationMs;
        _dnkClock.duration = Duration(milliseconds: effectiveDurationMs);
        final fromFraction =
            ((seekTo * 1000.0) / effectiveDurationMs).clamp(0.0, 1.0);
        unawaited(_dnkClock.forward(from: fromFraction));
      }
      final audio = _audio;
      if (audio != null && !widget.muted) {
        try {
          await audio.seek(Duration(milliseconds: (seekTo * 1000).round()));
          await audio.resume();
        } catch (error) {
          debugPrint('GiftVideoEffect: audio start failed ($error)');
        }
      }
      _scheduleEnd(generation, startedWithSeekTo: seekTo);
    } catch (error) {
      debugPrint('GiftVideoEffect: start failed ($error)');
      if (!mounted) return;
      setState(() => _failed = true);
      widget.onFailed?.call();
    }
  }

  void _scheduleEnd(int generation, {required double startedWithSeekTo}) {
    _endTimer?.cancel();
    final remainingMs = (widget.durationMs - startedWithSeekTo * 1000)
        .clamp(300, widget.durationMs)
        .round();
    _endTimer = Timer(Duration(milliseconds: remainingMs), () {
      if (!mounted || generation != _generation) return;
      _complete();
    });
    final video = _video;
    if (video != null) {
      void listener() {
        final value = video.value;
        if (!value.isInitialized) return;
        if (value.position >= value.duration && value.duration > Duration.zero) {
          video.removeListener(listener);
          if (mounted && generation == _generation) _complete();
        }
      }

      video.addListener(listener);
    }
  }

  Future<void> _applyMute() async {
    final audio = _audio;
    if (audio == null) return;
    try {
      if (widget.muted) {
        await audio.pause();
      } else {
        await audio.resume();
      }
    } catch (_) {}
  }

  void _complete() {
    if (_finished) return;
    _finished = true;
    _dnkClock.stop();
    _endTimer?.cancel();
    _waitTimer?.cancel();
    unawaited(_stopSound());
    // Explicit anti-OOM teardown: clear GPU texture / hardware decoder on finish
    // BEFORE notifying the queue to playNext().
    if (mounted) {
      setState(() => _ready = false);
    }
    unawaited(_disposePlayers());
    widget.onFinished?.call();
  }

  Future<void> _stopSound() async {
    try {
      await _audio?.stop();
    } catch (_) {}
  }

  Future<void> _teardown() async {
    _generation++;
    if (!_disposed) _dnkClock.stop();
    _waitTimer?.cancel();
    _endTimer?.cancel();
    await _disposePlayers();
  }

  Future<void> _disposePlayers() async {
    final video = _video;
    final audio = _audio;
    _video = null;
    _audio = null;
    try {
      await video?.dispose();
    } catch (_) {}
    try {
      await audio?.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_teardown());
    _dnkClock.dispose();
    super.dispose();
  }

  Widget _buildVideoSurface(VideoPlayerController video, Size screenSize) {
    final size = video.value.size;
    final splitAlpha = isSplitAlphaVapSize(size);
    final isSquareSmall = isSquareSmallSplitAlphaSize(size);
    final program = _shaderProgram;

    if (program != null && VapAlphaShaderCache.isSupported) {
      final shader = program.fragmentShader();
      // Uniform 0,1 = u_size (populated automatically by Impeller ImageFilter.shader);
      // Uniform 2 = u_mode (0.0 = Split-Alpha YYEVA [RGB|Alpha], 1.0 = Luma-Key dark bg).
      shader.setFloat(2, splitAlpha ? 0.0 : 1.0);

      if (splitAlpha) {
        final halfW = size.width / 2.0;
        final splitWidget = SizedBox(
          width: halfW,
          height: size.height,
          child: ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 0.5,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.shader(shader),
                  child: VideoPlayer(video),
                ),
              ),
            ),
          ),
        );

        if (isSquareSmall && !screenSize.isEmpty) {
          final safe = LivestreamSafeZone.rectFor(screenSize);
          final dim = (safe.width * 0.72).clamp(140.0, safe.height * 0.85);
          return Positioned.fromRect(
            rect: safe,
            child: Center(
              child: SizedBox.square(
                dimension: dim,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: splitWidget,
                ),
              ),
            ),
          );
        }

        return FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: splitWidget,
        );
      }

      return FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.shader(shader),
            child: VideoPlayer(video),
          ),
        ),
      );
    }

    // Legacy non-Impeller path for non-split portrait videos only.
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: VideoPlayer(video),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const SizedBox.shrink();
    final video = _video;
    final ready = _ready && video != null && video.value.isInitialized;
    final event = widget.event;
    final code = event?.gift.code ?? '';
    final screenSize = MediaQuery.sizeOf(context);
    final safe = LivestreamSafeZone.rectFor(screenSize);
    final bannerBottom = LivestreamSafeZone.bannerBottomInset(screenSize);
    final isDnkUniverse = code == DnkUniverseMaskSpec.code;
    final showVapxCrest = event != null &&
        !isDnkUniverse &&
        (code == 'totinh_langman' ||
            code == 'capdoi_tinhyeu' ||
            code == 'chuyendoita' ||
            code == 'thienduong_cotich' ||
            code == 'hoiuc_muathu' ||
            kMegaVipGiftCodes.contains(code));

    return Stack(
      fit: StackFit.expand,
      children: [
        // Transparent background: Live Room remains fully visible behind the gift!
        if (ready) _buildVideoSurface(video, screenSize),
        if (widget.vignette)
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.95,
                  colors: [
                    Color(0x00000000),
                    Color(0x00000000),
                    Color(0x55000000),
                  ],
                  stops: [0.0, 0.68, 1.0],
                ),
              ),
            ),
          ),
        // DNK Universe exact YYEVA mask_image (2.5-4.5s @ 46%,39% 144px) &
        // mask_text (4.5-6.5s @ y=740-792px, maxW=580px) overlays.
        if (isDnkUniverse && event != null && ready)
          AnimatedBuilder(
            animation: _dnkClock,
            builder: (context, _) => DnkUniverseMaskOverlay(
              event: event,
              elapsedSec: _dnkClock.value *
                  ((widget.durationMs > 0
                          ? widget.durationMs
                          : DnkUniverseMaskSpec.durationMs) /
                      1000.0),
            ),
          ),
        // YYEVA dynamic mask_image (sender avatar) + mask_text (sender/receiver ribbon)
        // placed strictly inside the 9:16 Safe Zone (above the bottom 34% chat tray).
        if (showVapxCrest)
          Positioned(
            left: safe.left,
            right: screenSize.width - safe.right,
            bottom: bannerBottom + 56,
            child: IgnorePointer(
              child: Center(
                child: _VapxPersonalizedCrest(
                  senderName: event.sender.displayName,
                  senderAvatarUrl: event.sender.avatarUrl,
                  receiverName: event.receiver.displayName.isEmpty
                      ? 'Cả phòng'
                      : event.receiver.displayName,
                  giftName: event.gift.name,
                  giftCode: code,
                ),
              ),
            ),
          ),
        if (event != null)
          Positioned(
            left: safe.left,
            right: screenSize.width - safe.right,
            bottom: bannerBottom,
            child: IgnorePointer(
              child: Center(child: GiftBanner.fromEvent(event)),
            ),
          )
        else if (widget.giftName != null)
          Positioned(
            left: safe.left,
            right: screenSize.width - safe.right,
            bottom: bannerBottom,
            child: IgnorePointer(
              child: Semantics(
                label: widget.giftName,
                child: const SizedBox.shrink(),
              ),
            ),
          ),
      ],
    );
  }
}

/// YYEVA / VAPX dynamic personalized ribbon (`mask_image` avatar + `mask_text` names)
/// injected cleanly inside the 9:16 Safe Zone over romantic, fairytale, and VIP super gifts.
class _VapxPersonalizedCrest extends StatelessWidget {
  const _VapxPersonalizedCrest({
    required this.senderName,
    required this.receiverName,
    required this.giftName,
    required this.giftCode,
    this.senderAvatarUrl,
  });

  final String senderName;
  final String? senderAvatarUrl;
  final String receiverName;
  final String giftName;
  final String giftCode;

  @override
  Widget build(BuildContext context) {
    final isMegaVip = kMegaVipGiftCodes.contains(giftCode);
    final isFairy = giftCode == 'thienduong_cotich' || giftCode == 'hoiuc_muathu';
    final initials = senderName.trim().isEmpty
        ? '?'
        : senderName.trim().characters.first.toUpperCase();
    final colors = isMegaVip
        ? const [Color(0xE60B1E3D), Color(0xE62E1859), Color(0xE6784B0A)]
        : isFairy
            ? const [Color(0xDD4C2A85), Color(0xDD8C52FF)]
            : giftCode == 'totinh_langman'
                ? const [Color(0xDDFD3B90), Color(0xDDFF99C8)]
                : const [Color(0xDD6C36B5), Color(0xDDE85BA2)];
    final glowColor = isMegaVip
        ? const Color(0xFF3BE8FF)
        : (isFairy ? const Color(0xFFC084FC) : const Color(0xFFFF4D9E));

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(colors: colors),
        border: Border.all(
          color: DnkColors.goldBright.withValues(alpha: 0.85),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: glowColor.withValues(alpha: 0.48),
            blurRadius: 20,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // YYEVA mask_image dynamic sender avatar
          Container(
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: DnkColors.goldBright, width: 1.2),
            ),
            child: CircleAvatar(
              radius: 13,
              backgroundColor: const Color(0xFF2B134D),
              backgroundImage: (senderAvatarUrl != null && senderAvatarUrl!.isNotEmpty)
                  ? NetworkImage(senderAvatarUrl!)
                  : null,
              child: (senderAvatarUrl == null || senderAvatarUrl!.isEmpty)
                  ? Text(
                      initials,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 8),
          if (isMegaVip) ...[
            const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFFE47A), size: 17),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              isMegaVip ? 'VIP $senderName · $giftName' : senderName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          if (!isMegaVip) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7),
              child: Icon(
                isFairy ? Icons.auto_awesome_rounded : Icons.favorite_rounded,
                color: const Color(0xFFFFF3B0),
                size: 16,
              ),
            ),
            Flexible(
              child: Text(
                receiverName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFFF6D6),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Convenience for hosts that only know the tier descriptor (§3.6 fallback).
Widget? buildGiftVideoEffect({
  required String eventId,
  required GiftAssetTier tier,
  required GiftCachedAssets? cached,
  required int startsAtMs,
  required int nowMs,
  int durationMs = kGiftDefaultDurationMs,
  bool muted = false,
  String? giftName,
  GiftEvent? event,
  VoidCallback? onFinished,
  VoidCallback? onFailed,
}) {
  if (!tier.isVideo || cached == null) return null;
  return GiftVideoEffect(
    key: ValueKey<String>('gift-video-$eventId'),
    eventId: eventId,
    assets: cached,
    startsAtMs: startsAtMs,
    nowMs: nowMs,
    durationMs: durationMs,
    muted: muted,
    giftName: giftName,
    event: event,
    onFinished: onFinished,
    onFailed: onFailed,
  );
}

bool get giftVideoPlaybackSupported {
  if (kIsWeb) return true;
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      return true;
    case TargetPlatform.macOS:
    case TargetPlatform.windows:
    case TargetPlatform.linux:
    case TargetPlatform.fuchsia:
      return false;
  }
}

bool get giftVideoFilePlaybackSupported => giftVideoPlaybackSupported && !kIsWeb;

bool giftVideoFileUsable(File? file) {
  if (file == null) return false;
  try {
    return file.existsSync() && file.lengthSync() > 0;
  } catch (_) {
    return false;
  }
}
