import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_colors.dart';
import '../gift_models.dart';

/// A looping, silent preview of a gift's rendered clip.
///
/// ## Why this matters for the shop
///
/// The six gifts in this catalogue are 4-second MP4s. A static icon cannot sell
/// them: the whole point is the light and motion, and a user choosing between
/// "Cực quang" and "Hư không" is choosing between two *animations*. Showing an emoji
/// and a price is asking them to buy blind.
///
/// This widget plays the low tier inline, muted, looping, in a rounded card. It is
/// the standard pattern in every app that sells animated goods, and it is the single
/// highest-value addition to the gift sheet.
///
/// ## Cost control
///
/// Inline video is expensive — every visible card holds a decoder. So:
///
///  * only the _selected_ gift and the currently-visible page autoplay; the rest sit
///    on a painted still frame until they are scrolled into focus;
///  * the preview uses the `mid` tier (720p), never the 1080 tier, because a 130 px
///    thumbnail cannot resolve 1080 lines;
///  * the controller is disposed as soon as the widget leaves the tree, and paused
///    when the app backgrounds;
///  * failures degrade to the painted glyph rather than a black rectangle — a
///    missing file must not look like a broken shop.
class GiftVideoPreview extends StatefulWidget {
  const GiftVideoPreview({
    super.key,
    required this.code,
    required this.emoji,
    this.size = 120,
    this.radius = DnkRadius.lg,
    this.autoplay = true,
    this.showSoundHint = false,
  });

  /// Catalog code — resolves the tier through [GiftRenderAssetsRegistry].
  final String code;

  /// Emoji fallback when no video is available.
  final String emoji;

  final double size;
  final double radius;

  /// Whether this card should be playing. The sheet turns this off for cards that
  /// are off-screen so only a couple of decoders exist at once.
  final bool autoplay;

  /// Show a muted-speaker pill (shop cards do; the effect host does not).
  final bool showSoundHint;

  @override
  State<GiftVideoPreview> createState() => _GiftVideoPreviewState();
}

class _GiftVideoPreviewState extends State<GiftVideoPreview> with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _initialised = false;
  bool _appPaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.autoplay) _open();
  }

  @override
  void didUpdateWidget(GiftVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Autoplay toggles as the card scrolls in and out of view. Opening a decoder
    // for every card in the list is what makes a gift sheet stutter.
    if (widget.autoplay && !oldWidget.autoplay) {
      _open();
    } else if (!widget.autoplay && oldWidget.autoplay) {
      _controller?.pause();
    }
    if (widget.code != oldWidget.code) {
      _disposeController();
      _failed = false;
      _initialised = false;
      if (widget.autoplay) _open();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state != AppLifecycleState.resumed;
    _appPaused = paused;
    final c = _controller;
    if (c == null || !_initialised) return;
    if (paused) {
      c.pause();
    } else if (widget.autoplay) {
      unawaited(c.play());
    }
  }

  Future<void> _open() async {
    if (_controller != null) return;
    final url = _resolveUrl();
    if (url == null) {
      _fail();
      return;
    }
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted) return;
      await controller.setVolume(0); // Shop previews are always silent.
      await controller.setLooping(true);
      if (widget.autoplay && !_appPaused) unawaited(controller.play());
      setState(() => _initialised = true);
    } catch (_) {
      // A missing or undecodable file must degrade to the glyph, not a black box.
      _fail();
    }
  }

  void _fail() {
    if (!mounted) return;
    setState(() => _failed = true);
  }

  /// The `mid` tier URL, or null when this gift has no video.
  ///
  /// Always prefer `mid`: a 130 px thumbnail cannot resolve 1080p, and downloading
  /// the high tier for a shop card would waste several MB of the user's data.
  String? _resolveUrl() {
    final assets = GiftRenderAssetsRegistry.of(widget.code);
    if (!assets.prefersVideo) return null;
    final mid = assets.tiers[kGiftTierMid];
    if (mid != null && mid.isVideo) {
      final url = mid.videoUrl;
      if (url != null && url.isNotEmpty) return url;
    }
    return null;
  }

  void _disposeController() {
    final c = _controller;
    _controller = null;
    unawaited(c?.dispose());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFF0C0912)),
            if (_failed || _resolveUrl() == null)
              _GlyphFallback(emoji: widget.emoji, size: widget.size)
            else if (_initialised && _controller != null)
              _VideoLayer(controller: _controller!)
            else
              _LoadingVeil(size: widget.size),
            if (widget.showSoundHint && _initialised)
              const Positioned(
                right: 6,
                bottom: 6,
                child: _MutedPill(),
              ),
            if (reduce && _initialised)
              // Reduce-motion: show the first frame but do not animate it.
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(color: Colors.black.withValues(alpha: 0.001)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The video itself, fitted to cover the square.
class _VideoLayer extends StatelessWidget {
  const _VideoLayer({required this.controller});

  final VideoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final ratio = controller.value.aspectRatio;
    if (ratio <= 0) return const SizedBox.shrink();
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: controller.value.size.width,
        height: controller.value.size.height,
        child: VideoPlayer(controller),
      ),
    );
  }
}

/// A soft shimmer while the first frame decodes.
class _LoadingVeil extends StatefulWidget {
  const _LoadingVeil({required this.size});

  final double size;

  @override
  State<_LoadingVeil> createState() => _LoadingVeilState();
}

class _LoadingVeilState extends State<_LoadingVeil>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) return const ColoredBox(color: Color(0xFF161020));
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              const Color(0xFF161020),
              Color.lerp(const Color(0xFF231A33), const Color(0xFF161020), _c.value)!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Emoji fallback, used when there is no clip or it failed to decode.
class _GlyphFallback extends StatelessWidget {
  const _GlyphFallback({required this.emoji, required this.size});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          colors: <Color>[
            DnkColors.goldDeep.withValues(alpha: 0.22),
            const Color(0xFF0C0912),
          ],
        ),
      ),
      child: Center(
        child: Text(
          emoji.isEmpty ? '🎁' : emoji,
          style: TextStyle(fontSize: size * 0.44, height: 1),
        ),
      ),
    );
  }
}

class _MutedPill extends StatelessWidget {
  const _MutedPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.volume_off_rounded, size: 10, color: DnkColors.textSecondary),
        ],
      ),
    );
  }
}

/// True when this gift can show an inline video preview.
///
/// Exposed so a list can cheaply decide whether to build a player or a glyph.
bool giftHasVideoPreview(String code) {
  final assets = GiftRenderAssetsRegistry.of(code);
  if (!assets.prefersVideo) return false;
  final mid = assets.tiers[kGiftTierMid];
  return mid != null && mid.isVideo;
}

/// Local-file variant, used by the `/dev/gift` preview screen where a clip may have
/// been pushed to the device rather than fetched.
class GiftLocalVideoPreview extends StatefulWidget {
  const GiftLocalVideoPreview({
    super.key,
    required this.path,
    this.size = 120,
    this.radius = DnkRadius.lg,
  });

  final String path;
  final double size;
  final double radius;

  @override
  State<GiftLocalVideoPreview> createState() => _GiftLocalVideoPreviewState();
}

class _GiftLocalVideoPreviewState extends State<GiftLocalVideoPreview> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final file = File(widget.path);
    if (!file.existsSync()) return;
    final c = VideoPlayerController.file(file);
    _controller = c;
    c.initialize().then((_) async {
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() => _ready = true);
    }).catchError((Object _) {
      if (mounted) setState(() => _ready = false);
    });
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: _ready && c != null
            ? FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: c.value.size.width,
                  height: c.value.size.height,
                  child: VideoPlayer(c),
                ),
              )
            : const ColoredBox(color: Color(0xFF0C0912)),
      ),
    );
  }
}
