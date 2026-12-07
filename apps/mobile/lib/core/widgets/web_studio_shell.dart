import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_services.dart';
import '../platform/web_platform_bridge.dart';
import '../state/mini_player.dart';
import '../theme/accent_palette.dart';
import '../theme/app_colors.dart';
import '../theme/day_phase.dart';

/// Clean, distraction-free Web wrapper for DNK Radio.
///
/// - **Desktop / landscape web (`>= 760 px`)**: renders ONLY ONE balanced,
///   widened main app stage (`maxWidth = 560 px`) centered smoothly on a calm
///   dark twilight backdrop — zero left/right sidebars, zero top studio clutter,
///   zero background polling timers, and zero per-frame backdrop tickers.
/// - **Mobile / narrow web (`< 760 px`) or native apps**: full-bleed `100%`
///   viewport with zero outer chrome.
/// - Preserves browser MediaSession API controls, dynamic tab title +
///   `theme-color` synchronization, and safe non-hijacking `M` mute shortcut.
class DnkWebStudioShell extends StatefulWidget {
  const DnkWebStudioShell({
    super.key,
    required this.child,
    required this.palette,
    required this.textScaler,
    this.enableNetworkPolling = false,
    this.forceDesktopChrome = false,
  });

  /// Breakpoint above which the widened centered desktop stage is framed.
  static const double desktopBreakpoint = 760.0;

  /// Spacious, well-proportioned desktop main frame width (24% wider than the
  /// legacy cramped phone column while preserving crisp mobile-first density).
  static const double desktopStageMaxWidth = 560.0;

  /// Maximum desktop stage height on ultra-tall monitors so proportions stay
  /// balanced while filling standard laptop/desktop screens cleanly.
  static const double desktopStageMaxHeight = 980.0;

  /// Computes the responsive main stage size for any viewport.
  static Size computeStageSize(Size viewport) {
    if (viewport.width < desktopBreakpoint) {
      return viewport;
    }
    final horizPad = viewport.width >= 1024.0 ? 24.0 : 16.0;
    final vertPad = viewport.height >= 720.0 ? 16.0 : 10.0;
    final availW = math.max(320.0, viewport.width - horizPad * 2);
    final availH = math.max(240.0, viewport.height - vertPad * 2);
    return Size(
      math.min(desktopStageMaxWidth, availW),
      math.min(desktopStageMaxHeight, availH),
    );
  }

  final Widget child;
  final DayPalette palette;
  final TextScaler textScaler;

  /// Retained as a no-op compatibility flag (the clean shell performs zero
  /// background radar polling).
  final bool enableNetworkPolling;

  /// Allows VM widget tests to exercise the desktop centered stage without `kIsWeb`.
  final bool forceDesktopChrome;

  @override
  State<DnkWebStudioShell> createState() => _DnkWebStudioShellState();
}

class _DnkWebStudioShellState extends State<DnkWebStudioShell> {
  StreamSubscription<String>? _mediaActionSub;
  String? _lastMetaSig;
  String? _lastMediaSig;

  bool get _isWebActive => kIsWeb || widget.forceDesktopChrome;

  @override
  void initState() {
    super.initState();
    if (_isWebActive) {
      HardwareKeyboard.instance.addHandler(_onHardwareKey);
      _mediaActionSub =
          WebPlatformBridge.mediaActions.listen(_onBrowserMediaAction);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncBrowserMeta();
    });
  }

  @override
  void didUpdateWidget(covariant DnkWebStudioShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.palette != widget.palette) {
      _syncBrowserMeta();
    }
  }

  @override
  void dispose() {
    if (_isWebActive) {
      HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    }
    unawaited(_mediaActionSub?.cancel());
    super.dispose();
  }

  void _onBrowserMediaAction(String action) {
    if (!mounted) return;
    final mini = Provider.of<MiniPlayerState?>(context, listen: false);
    final session = mini?.session;
    if (mini == null || session == null) return;
    if (action == 'play') {
      unawaited(session.setMuted(false));
    } else if (action == 'pause') {
      unawaited(session.setMuted(true));
    } else if (action == 'stop') {
      unawaited(mini.leaveRoom());
    }
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return false;
    }
    if (_isTextInputFocused()) return false;

    if (event.logicalKey == LogicalKeyboardKey.keyM) {
      final mini = Provider.of<MiniPlayerState?>(context, listen: false);
      final session = mini?.session;
      if (session != null) {
        final nextMuted = !session.isMuted;
        unawaited(session.setMuted(nextMuted));
        AppNav.snack(
          nextMuted
              ? 'Đã tạm tắt âm thanh (phím M).'
              : 'Đã bật lại âm thanh phòng Live.',
        );
        return true;
      }
    }
    return false;
  }

  void _syncBrowserMeta() {
    if (!_isWebActive || !mounted) return;
    final mini = Provider.of<MiniPlayerState?>(context, listen: false);
    final session = mini?.session;
    final room = session?.room;
    final hex =
        '#${widget.palette.ink.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

    if (session != null && room != null) {
      final prefix = session.isMuted ? '🔇' : '🔴';
      final docTitle = '$prefix ${room.title} · DNK Radio';
      final metaSig = '$docTitle|$hex';
      if (_lastMetaSig != metaSig) {
        _lastMetaSig = metaSig;
        WebPlatformBridge.setDocumentMeta(
          title: docTitle,
          themeColorHex: hex,
        );
      }

      final artist = room.dj?.displayName.isNotEmpty == true
          ? 'DJ ${room.dj!.displayName}'
          : 'DNK Radio Live';
      final isPlaying = !session.isMuted && session.isConnected;
      final mediaSig =
          'live|${room.id}|${room.title}|$artist|${room.coverUrl ?? ''}|$isPlaying';
      if (_lastMediaSig != mediaSig) {
        _lastMediaSig = mediaSig;
        WebPlatformBridge.setMediaSession(
          title: room.title,
          artist: artist,
          album: 'DNK Radio · Ngôi nhà âm nhạc',
          artworkUrl: room.coverUrl,
          isPlaying: isPlaying,
        );
      }
    } else {
      const docTitle = 'DNK Radio — Ngôi nhà âm nhạc';
      final metaSig = '$docTitle|$hex';
      if (_lastMetaSig != metaSig) {
        _lastMetaSig = metaSig;
        WebPlatformBridge.setDocumentMeta(
          title: docTitle,
          themeColorHex: hex,
        );
      }
      if (_lastMediaSig != 'none') {
        _lastMediaSig = 'none';
        WebPlatformBridge.clearMediaSession();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final mini = context.watch<MiniPlayerState>();
    final palette = widget.palette;
    final appearance = AppearanceScope.controllerOf(context);

    WidgetsBinding.instance.addPostFrameCallback((_) => _syncBrowserMeta());

    // Mobile/narrow web (< 760 px) or native mobile keeps 100% full-bleed viewport.
    if (!_isWebActive || mq.size.width < DnkWebStudioShell.desktopBreakpoint) {
      return MediaQuery(
        data: mq.copyWith(textScaler: widget.textScaler),
        child: widget.child,
      );
    }

    final isLiveOnAir =
        mini.session != null && mini.session!.isConnected && !mini.session!.isMuted;
    final stageSize = DnkWebStudioShell.computeStageSize(mq.size);
    final innerMq = mq.copyWith(
      size: stageSize,
      padding: EdgeInsets.zero,
      viewPadding: EdgeInsets.zero,
      viewInsets: EdgeInsets.zero,
      devicePixelRatio: mq.devicePixelRatio,
      textScaler: widget.textScaler,
    );

    return Material(
      color: palette.ink,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Calm static twilight studio backdrop (zero MaskFilter.blur, zero ticker!)
          RepaintBoundary(
            child: CustomPaint(
              painter: _CalmWebBackdropPainter(
                palette: palette,
                accent: appearance.accent,
                isLiveOnAir: isLiveOnAir,
              ),
            ),
          ),

          // 2. Single clean widened main app frame centered gracefully on desktop
          Center(
            child: Container(
              key: const Key('web-clean-stage-frame'),
              width: stageSize.width,
              height: stageSize.height,
              decoration: BoxDecoration(
                color: palette.ink2,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: (isLiveOnAir ? DnkColors.goldBright : palette.accent)
                      .withValues(alpha: isLiveOnAir ? 0.42 : 0.24),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.62),
                    blurRadius: 44,
                    spreadRadius: 2,
                  ),
                  BoxShadow(
                    color: (isLiveOnAir ? appearance.accent.accent : palette.haze)
                        .withValues(alpha: isLiveOnAir ? 0.16 : 0.10),
                    blurRadius: 60,
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: RepaintBoundary(
                child: MediaQuery(
                  data: innerMq,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CalmWebBackdropPainter extends CustomPainter {
  const _CalmWebBackdropPainter({
    required this.palette,
    required this.accent,
    required this.isLiveOnAir,
  });

  final DayPalette palette;
  final AccentPalette accent;
  final bool isLiveOnAir;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.skyTop, palette.ink, palette.skyBottom],
        ).createShader(rect),
    );

    // Subtle warm central twilight halo behind the single centered stage
    final center = Offset(size.width * 0.5, size.height * 0.46);
    final haloPaint = Paint()
      ..shader = RadialGradient(
        radius: 0.72,
        colors: [
          (isLiveOnAir ? accent.accent : palette.haze)
              .withValues(alpha: isLiveOnAir ? 0.15 : 0.11),
          accent.accent.withValues(alpha: 0.04),
          Colors.transparent,
        ],
        stops: const [0.0, 0.46, 1.0],
      ).createShader(
        Rect.fromCircle(
          center: center,
          radius: size.longestSide * 0.52,
        ),
      );
    canvas.drawRect(rect, haloPaint);
  }

  @override
  bool shouldRepaint(covariant _CalmWebBackdropPainter old) =>
      old.palette != palette ||
      old.accent.id != accent.id ||
      old.isLiveOnAir != isLiveOnAir;
}
