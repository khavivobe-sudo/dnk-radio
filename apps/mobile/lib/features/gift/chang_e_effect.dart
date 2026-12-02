import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'chang_e_painters.dart';
import 'gift3d_player.dart';
import 'gift_banner.dart';

export 'chang_e_painters.dart'
    show precacheChangEArtwork, precacheChangEMotion;

/// "Hằng Nga — Vũ khúc ánh trăng", the 100-diamond signature moment.
///
/// A 14 second 2.5D "living painting": the client-supplied artwork is decoded
/// once, texture-mapped onto an 18 × 26 mesh and animated — silk, sleeves and
/// the teal ribbons flow on layered travelling waves while the whole figure
/// sways, breathes and rolls gently around the hips. Behind her a parallax
/// stage (pulsing moon bloom, rotating god-rays, drifting mist, dust motes)
/// fills the whole frame; in front, lotus petals, spores and a climax burst
/// fly toward the camera; the finale sweeps gold and fades in the title.
///
/// The public API is frozen for the live room / host / goldens harness:
///
/// ```dart
/// ChangEEffect(
///   event: event,
///   goldenMoon: false,
///   progress: externalAnimation, // optional scrub for QA
///   onFinished: null,
///   showTitle: true,
/// )
/// ```
///
/// Layout (each layer is its own [CustomPaint], painted in one pass):
///   1. static stage backdrop (raster cached by its boundary)
///   2. volumetric moon bloom, god-rays, mist, halo, dust motes
///   3. the painted figure: mesh warp + floor reflection + gold shimmer
///   4. floating lotus petals, spores, ground petals and the climax burst
///   5. bloom flare / colour grade / gold sweep / title scrim
///   6. the gold ShaderMask title (crisp text, no per-frame layout)
class ChangEEffect extends StatefulWidget {
  const ChangEEffect({
    super.key,
    required this.event,
    this.goldenMoon = false,
    this.progress,
    this.onFinished,
    this.showTitle = true,
  });

  /// Total length of the choreography. `GiftEffectHost` keeps the effect on
  /// screen for this long (the 14 s beat sheet does not compress for shorter
  /// `GiftEvent.durationMs` values).
  static const int totalDurationMs = ChangETimeline.durationMs;
  static const Duration totalDuration =
      Duration(milliseconds: ChangETimeline.durationMs);

  /// Beat-jump positions (seconds) exposed for the QA preview page.
  static const List<double> beats = <double>[
    0.0,
    1.2,
    2.4,
    4.0,
    7.0,
    10.5,
    12.5,
  ];

  /// The authoritative gift event (sender, receiver, count, duration).
  final GiftEvent event;

  /// Warm gold key light instead of the default silver moon.
  final bool goldenMoon;

  /// External progress driver (`0..1`) used by the QA preview page and the
  /// golden harness. When null the widget creates and runs its own controller.
  final Animation<double>? progress;

  /// Fired when the internal controller reaches the end (preview/debug only —
  /// the live path is driven by [GiftEffectHost] timers).
  final VoidCallback? onFinished;

  /// Hide the dedication title (used by QA captures of the pure scenery).
  final bool showTitle;

  @override
  State<ChangEEffect> createState() => _ChangEEffectState();
}

class _ChangEEffectState extends State<ChangEEffect>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  // Painters are long-lived: the mesh warp owns per-frame float buffers that
  // are reused in place. Rebuilt only when the driver or a variant flag
  // changes (never per frame).
  late ChangEBackdropPainter _backdrop;
  late ChangEStagePainter _stage;
  late ChangEArtPainter _figure;
  late ChangEPetalsPainter _petals;
  late ChangEOverlayPainter _overlay;

  Animation<double>? _builtAnimation;
  bool? _builtGoldenMoon;
  bool? _builtShowTitle;

  Widget? _poster;
  bool _posterReduceMotion = false;

  Animation<double> get _animation => widget.progress ?? _controller!;

  @override
  void initState() {
    super.initState();
    if (widget.progress == null) _spawnController();
    _buildPainters(force: true);
    // Decode exactly once, off the first frame; the stage plays immediately.
    ChangEArt.ensureLoaded();
    // …and the client's tracked choreography, so the very first frames already
    // dance to the video's motion instead of our fallback sway.
    ChangEMotion.ensureLoaded();
  }

  void _spawnController() {
    final controller = AnimationController(
      vsync: this,
      duration: ChangEEffect.totalDuration,
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onFinished?.call();
    });
    _controller = controller..forward();
  }

  void _buildPainters({bool force = false}) {
    final animation = _animation;
    if (!force &&
        identical(_builtAnimation, animation) &&
        _builtGoldenMoon == widget.goldenMoon &&
        _builtShowTitle == widget.showTitle) {
      return;
    }
    _builtAnimation = animation;
    _builtGoldenMoon = widget.goldenMoon;
    _builtShowTitle = widget.showTitle;
    _backdrop = ChangEBackdropPainter(goldenMoon: widget.goldenMoon);
    _stage = ChangEStagePainter(animation, goldenMoon: widget.goldenMoon);
    _figure = ChangEArtPainter(animation);
    _petals = ChangEPetalsPainter(animation);
    _overlay = ChangEOverlayPainter(animation, showTitle: widget.showTitle);
  }

  @override
  void didUpdateWidget(covariant ChangEEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hadOwn = oldWidget.progress == null;
    final hasOwn = widget.progress == null;
    if (hadOwn && !hasOwn) {
      _controller?.dispose();
      _controller = null;
    } else if (!hadOwn && hasOwn) {
      _spawnController();
    } else if (hasOwn) {
      _controller?.duration = ChangEEffect.totalDuration;
      _controller?.forward(from: 0);
    }
    _buildPainters();
    if (oldWidget.showTitle != widget.showTitle ||
        oldWidget.goldenMoon != widget.goldenMoon ||
        oldWidget.event != widget.event) {
      _poster = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _paint(CustomPainter painter, {bool cached = false}) {
    final child = CustomPaint(
      painter: painter,
      isComplex: !cached,
      willChange: !cached,
    );
    return cached ? RepaintBoundary(child: child) : child;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final reduceMotion = media?.disableAnimations ?? false;
    if (reduceMotion) {
      _controller?.stop();
      return _buildPoster(context);
    }

    _buildPainters();
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const ColoredBox(color: DnkColors.ink),
          _paint(_backdrop, cached: true),
          // 3D-rendered moon-gate stage (offline CPU renderer), screen-blended
          // so the real 3D arch/moon/light sits inside the night backdrop.
          const Gift3dMoonGate(opacity: 0.55),
          _paint(_stage),
          _paint(_figure),
          _paint(_petals),
          _paint(_overlay),
          if (widget.showTitle)
            RepaintBoundary(
              child: _ChangETitleLayer(
                animation: _animation,
                event: widget.event,
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // REDUCED MOTION — one quiet, fully composed poster instead of the dance.
  // The gift host keeps it on screen for 2.5 s.
  // ---------------------------------------------------------------------------
  Widget _buildPoster(BuildContext context) {
    final cached = _poster;
    if (cached != null && _posterReduceMotion) return cached;
    final animation = AlwaysStoppedAnimation<double>(
      ChangETimeline.secondsToProgress(9.4),
    );
    final built = SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const ColoredBox(color: DnkColors.ink),
          RepaintBoundary(
            child: CustomPaint(
              painter: ChangEBackdropPainter(goldenMoon: widget.goldenMoon),
            ),
          ),
          const Gift3dMoonGate(opacity: 0.55),
          CustomPaint(
            painter: ChangEStagePainter(
              animation,
              goldenMoon: widget.goldenMoon,
            ),
          ),
          CustomPaint(painter: ChangEArtPainter(animation)),
          CustomPaint(painter: ChangEPetalsPainter(animation)),
          CustomPaint(
            painter: ChangEOverlayPainter(animation, showTitle: widget.showTitle),
          ),
          if (widget.showTitle)
            RepaintBoundary(
              child: _ChangETitleLayer(
                animation: const AlwaysStoppedAnimation<double>(1.0),
                event: widget.event,
              ),
            ),
        ],
      ),
    );
    _poster = built;
    _posterReduceMotion = true;
    return built;
  }
}

// =============================================================================
// TITLE LAYER — widget text with a gold ShaderMask, so the calligraphy stays
// crisp at any DPR and costs the compositor almost nothing per frame.
// =============================================================================
class _ChangETitleLayer extends StatelessWidget {
  const _ChangETitleLayer({required this.animation, required this.event});

  final Animation<double> animation;
  final GiftEvent event;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final padding = media?.padding ?? EdgeInsets.zero;
    return LayoutBuilder(
      builder: (context, constraints) {
        final s = math.min(constraints.maxWidth, constraints.maxHeight);
        final scale = (s / 390.0).clamp(0.82, 2.0);

        final titleFade = CurvedAnimation(
          parent: animation,
          curve: Interval(
            ChangETimeline.norm(ChangETimeline.titleStart),
            ChangETimeline.norm(ChangETimeline.titleEnd),
            curve: Curves.easeOutCubic,
          ),
        );
        final subtitleFade = CurvedAnimation(
          parent: animation,
          curve: Interval(
            ChangETimeline.norm(ChangETimeline.subtitleStart),
            ChangETimeline.norm(ChangETimeline.subtitleEnd),
            curve: Curves.easeOut,
          ),
        );
        final dedicationFade = CurvedAnimation(
          parent: animation,
          curve: Interval(
            ChangETimeline.norm(ChangETimeline.dedicationStart),
            ChangETimeline.norm(ChangETimeline.dedicationEnd),
            curve: Curves.easeOut,
          ),
        );
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.16),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(
            parent: animation,
            curve: Interval(
              ChangETimeline.norm(ChangETimeline.titleStart),
              ChangETimeline.norm(13.1),
              curve: Curves.easeOutCubic,
            ),
          ),
        );

        final totalDiamonds =
            event.gift.diamonds * (event.count <= 0 ? 1 : event.count);
        final countSuffix = event.count > 1 ? ' · ×${event.count}' : '';

        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16 * scale,
              right: 16 * scale,
              bottom: padding.bottom + 16 * scale,
            ),
            child: IgnorePointer(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FadeTransition(
                    opacity: titleFade,
                    child: SlideTransition(
                      position: slide,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          FadeTransition(
                            opacity: subtitleFade,
                            child: GiftDivider(
                              width: s * 0.46,
                              opacity: 0.85,
                            ),
                          ),
                          SizedBox(height: 6 * scale),
                          _GoldTitle(scale: scale),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 6 * scale),
                  FadeTransition(
                    opacity: subtitleFade,
                    child: Text(
                      'VŨ KHÚC ÁNH TRÁNG',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      style: TextStyle(
                        // Playfair carries the full Vietnamese glyph set.
                        fontFamily: 'Playfair',
                        fontWeight: FontWeight.w600,
                        fontVariations: const <FontVariation>[
                          FontVariation('wght', 600),
                        ],
                        fontSize: 14.5 * scale,
                        letterSpacing: 4.6 * scale,
                        height: 1.1,
                        color: DnkColors.moon.withValues(alpha: 0.92),
                        shadows: <Shadow>[
                          Shadow(
                            color: DnkColors.ink.withValues(alpha: 0.92),
                            blurRadius: 14,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 10 * scale),
                  FadeTransition(
                    opacity: dedicationFade,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 14.5 * scale,
                              height: 1.25,
                              color: DnkColors.goldBright,
                            ),
                            children: <InlineSpan>[
                              TextSpan(
                                text: 'Kính tặng ',
                                style: TextStyle(
                                  color: DnkColors.textSecondary
                                      .withValues(alpha: 0.92),
                                ),
                              ),
                              TextSpan(
                                text: event.receiver.displayName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: 2 * scale),
                        Text(
                          '$countSuffix${countSuffix.isEmpty ? '' : '  '}'
                          '${event.sender.displayName}  ·  '
                          '$totalDiamonds kim cương',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11.5 * scale,
                            height: 1.2,
                            letterSpacing: 0.2,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GoldTitle extends StatelessWidget {
  const _GoldTitle({required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFFFFF8E4),
          Color(0xFFF4D79B),
          Color(0xFFE0B268),
          Color(0xFFB87F3F),
          Color(0xFFFFEFC6),
        ],
        stops: <double>[0.0, 0.28, 0.58, 0.82, 1.0],
      ).createShader(bounds),
      child: Text(
        'HẰNG NGA',
        textAlign: TextAlign.center,
        maxLines: 1,
        style: TextStyle(
          fontFamily: 'Playfair',
          fontSize: 46 * scale,
          fontWeight: FontWeight.w600,
          fontVariations: const <FontVariation>[FontVariation('wght', 600)],
          letterSpacing: 8 * scale,
          height: 1.05,
          color: Colors.white,
          shadows: <Shadow>[
            Shadow(
              color: DnkColors.gold.withValues(alpha: 0.50),
              blurRadius: 30 * scale,
            ),
            Shadow(
              color: DnkColors.ink.withValues(alpha: 0.92),
              blurRadius: 20 * scale,
              offset: Offset(0, 3 * scale),
            ),
          ],
        ),
      ),
    );
  }
}
