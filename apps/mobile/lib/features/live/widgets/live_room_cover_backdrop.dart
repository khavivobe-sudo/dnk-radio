import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'live_campfire_beach_scene.dart';
import 'room_themes.dart';

/// Strict 2:3 portrait aspect ratio for live room DJ covers.
const double kLiveCoverAspectRatio = 2.0 / 3.0;
const double kLiveCoverMinScale = 0.70;
const double kLiveCoverMaxScale = 1.00;
const double kLiveCoverDefaultScale = 0.90;
const double kLiveCoverDefaultSharpness = 0.85;

/// Lightweight in-memory preference store remembering the DJ's chosen 2:3
/// frame display scale and Ultra-HD clarity level across Go-Live -> Live Room.
class LiveCoverDisplayConfig {
  const LiveCoverDisplayConfig({
    this.frameScale = kLiveCoverDefaultScale,
    this.sharpness = kLiveCoverDefaultSharpness,
    this.containMode = false,
  });

  final double frameScale;
  final double sharpness;
  final bool containMode;

  LiveCoverDisplayConfig copyWith({
    double? frameScale,
    double? sharpness,
    bool? containMode,
  }) =>
      LiveCoverDisplayConfig(
        frameScale: (frameScale ?? this.frameScale)
            .clamp(kLiveCoverMinScale, kLiveCoverMaxScale),
        sharpness: (sharpness ?? this.sharpness).clamp(0.0, 1.0),
        containMode: containMode ?? this.containMode,
      );
}

class LiveCoverPrefs {
  LiveCoverPrefs._();

  static final Map<String, LiveCoverDisplayConfig> _byUrl =
      <String, LiveCoverDisplayConfig>{};
  static LiveCoverDisplayConfig _last = const LiveCoverDisplayConfig();

  static void remember({
    String? url,
    required double frameScale,
    required double sharpness,
    bool containMode = false,
  }) {
    final cfg = LiveCoverDisplayConfig(
      frameScale: frameScale.clamp(kLiveCoverMinScale, kLiveCoverMaxScale),
      sharpness: sharpness.clamp(0.0, 1.0),
      containMode: containMode,
    );
    _last = cfg;
    final key = _normalizeKey(url);
    if (key.isNotEmpty) {
      _byUrl[key] = cfg;
      if (_byUrl.length > 32) {
        _byUrl.remove(_byUrl.keys.first);
      }
    }
  }

  static LiveCoverDisplayConfig forUrl(String? url) {
    final key = _normalizeKey(url);
    if (key.isNotEmpty) {
      final exact = _byUrl[key];
      if (exact != null) return exact;
      // Match trailing `/uploads/...` path regardless of absolute host prefix.
      for (final entry in _byUrl.entries) {
        if (key.endsWith(entry.key) || entry.key.endsWith(key)) {
          return entry.value;
        }
      }
    }
    return _last;
  }

  static String _normalizeKey(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.path.isNotEmpty) return uri.path;
    return trimmed;
  }
}

/// GPU-native zero-cost micro-contrast & clarity matrix for the Ultra-HD
/// cover toggle (leaves flat shadows/skin smooth while making edges pop).
ColorFilter? buildUltraHdColorFilter(double sharpness) {
  final s = sharpness.clamp(0.0, 1.0);
  if (s <= 0.02) return null;
  // Subtle micro-contrast (up to +9%) + tiny clarity lift (up to +4% vibrance).
  final c = 1.0 + s * 0.09;
  final t = (1.0 - c) * 128.0;
  final sat = 1.0 + s * 0.05;
  final invSat = 1.0 - sat;
  const rw = 0.2126;
  const gw = 0.7152;
  const bw = 0.0722;
  final r0 = (invSat * rw + sat) * c;
  final g0 = (invSat * gw) * c;
  final b0 = (invSat * bw) * c;
  final r1 = (invSat * rw) * c;
  final g1 = (invSat * gw + sat) * c;
  final b1 = (invSat * bw) * c;
  final r2 = (invSat * rw) * c;
  final g2 = (invSat * gw) * c;
  final b2 = (invSat * bw + sat) * c;
  return ColorFilter.matrix(<double>[
    r0, g0, b0, 0, t,
    r1, g1, b1, 0, t,
    r2, g2, b2, 0, t,
    0, 0, 0, 1, 0,
  ]);
}

/// Exact `2:3` Ultra-HD framed portrait backdrop for the Live Radio room.
///
/// - When the DJ attached a cover photo (`coverUrl.isNotEmpty` or
///   [imageOverride] supplied), NEVER stretches or overflows it edge-to-edge!
///   Instead displays the photo at native DPR Ultra-HD sharpness inside a
///   luxury gold-bezel `AspectRatio(aspectRatio: 2 / 3)` portrait frame seated
///   cleanly over a serene dark-velvet room canvas, with user-adjustable
///   [frameScale] (`0.70..1.00`) and [ultraHdSharpness] (`0.0..1.0`).
/// - When no cover photo is set, renders [LiveCampfireBeachScene] (or the DJ's
///   selected [RoomThemeBackdrop] when [useCustomThemeBackdrop] is true).
class LiveRoomCoverBackdrop extends StatelessWidget {
  const LiveRoomCoverBackdrop({
    super.key,
    required this.coverUrl,
    this.imageOverride,
    this.containMode = false,
    this.frameScale = kLiveCoverDefaultScale,
    this.ultraHdSharpness = kLiveCoverDefaultSharpness,
    this.theme = RoomTheme.moonPalace,
    this.useCustomThemeBackdrop = false,
    this.fixedSceneSeconds,
  });

  final String coverUrl;
  final ImageProvider? imageOverride;

  /// When true, displays 100% of a legacy non-2:3 photo uncropped (`BoxFit.contain`)
  /// inside the exact 2:3 luxury frame instead of `BoxFit.cover`.
  final bool containMode;

  /// Adjustable display size factor (`0.70..1.00`) within the live stage safe zone
  /// while strictly preserving the exact `2:3` portrait ratio.
  final double frameScale;

  /// Visual Ultra-HD clarity boost (`0.0..1.0`, default `0.85`).
  final double ultraHdSharpness;

  final RoomTheme theme;
  final bool useCustomThemeBackdrop;

  /// Optional deterministic timestamp forwarded to [LiveCampfireBeachScene]
  /// in visual tests.
  final double? fixedSceneSeconds;

  bool get hasCover => imageOverride != null || coverUrl.trim().isNotEmpty;

  Widget _fallbackScene() {
    if (useCustomThemeBackdrop) {
      return RoomThemeBackdrop(theme: theme);
    }
    return LiveCampfireBeachScene(fixedSeconds: fixedSceneSeconds);
  }

  Widget _buildCoverImage({
    required BuildContext context,
    required double frameLogicalWidth,
    required BoxFit fit,
  }) {
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.5);
    final cachePx = (frameLogicalWidth * dpr).round().clamp(1200, 2400);

    Widget raw;
    final override = imageOverride;
    if (override != null) {
      raw = Image(
        image: override,
        fit: fit,
        alignment: Alignment.center,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallbackScene(),
      );
    } else {
      raw = CachedNetworkImage(
        imageUrl: coverUrl,
        fit: fit,
        alignment: Alignment.center,
        memCacheWidth: cachePx,
        maxWidthDiskCache: 2400,
        filterQuality: FilterQuality.high,
        fadeInDuration: const Duration(milliseconds: 160),
        placeholder: (_, _) => const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF171126), Color(0xFF0B0912)],
            ),
          ),
        ),
        errorWidget: (_, _, _) => _fallbackScene(),
      );
    }

    final hdFilter = buildUltraHdColorFilter(ultraHdSharpness);
    if (hdFilter != null) {
      raw = ColorFiltered(colorFilter: hdFilter, child: raw);
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    if (!hasCover) {
      return Stack(
        fit: StackFit.expand,
        children: [
          _fallbackScene(),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x9906050B),
                    Color(0x1406050B),
                    Color(0x2206050B),
                    Color(0xCC06050B),
                  ],
                  stops: [0.0, 0.22, 0.68, 1.0],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final safeScale = frameScale.clamp(kLiveCoverMinScale, kLiveCoverMaxScale);
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Serene dark-velvet ambient room backdrop around the 2:3 frame.
        RoomThemeBackdrop(theme: theme, animate: false),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.18),
                radius: 1.05,
                colors: [
                  Color(0x28D4A24C),
                  Color(0xA6090710),
                  Color(0xEB05040A),
                ],
                stops: [0.0, 0.56, 1.0],
              ),
            ),
          ),
        ),
        // Exact 2:3 Ultra-HD framed portrait seated cleanly inside the stage
        // safe zone (never stretches or overflows across the screen!).
        LayoutBuilder(
          builder: (context, constraints) {
            final topReserve = topInset + 58.0;
            final bottomReserve = bottomInset + 312.0;
            final availW = math.max(120.0, constraints.maxWidth - 28.0);
            final availH = math.max(
              180.0,
              constraints.maxHeight - topReserve - bottomReserve,
            );
            // Compute the largest exact 2:3 box fitting in availW x availH,
            // then scale cleanly by the DJ's chosen frameScale (0.70..1.00).
            final maxBoxW = math.min(availW, availH * kLiveCoverAspectRatio);
            final targetW = (maxBoxW * safeScale).clamp(112.0, availW);
            final targetH = targetW / kLiveCoverAspectRatio;

            return Padding(
              padding: EdgeInsets.fromLTRB(14, topReserve, 14, bottomReserve),
              child: Center(
                child: RepaintBoundary(
                  child: SizedBox(
                    width: targetW,
                    height: targetH,
                    child: AspectRatio(
                      key: ValueKey(
                        containMode
                            ? 'live-cover-framed'
                            : 'live-cover-2x3-frame',
                      ),
                      aspectRatio: kLiveCoverAspectRatio,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.62),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                            BoxShadow(
                              color: DnkColors.gold.withValues(alpha: 0.22),
                              blurRadius: 22,
                              spreadRadius: -3,
                            ),
                          ],
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: const Color(0xFF0E0B16),
                            border: Border.all(
                              color: DnkColors.gold.withValues(alpha: 0.62),
                              width: 1.35,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _buildCoverImage(
                                context: context,
                                frameLogicalWidth: targetW,
                                fit: containMode ? BoxFit.contain : BoxFit.cover,
                              ),
                              // Subtle hairline inner rim light — leaves 100%
                              // of the photograph crystal-clear and unobstructed.
                              IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18.6),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.14),
                                      width: 0.75,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Interactive 4× Ultra-HD zoom lightbox (`Xem ảnh gốc`) that lets listeners
/// inspect the DJ's full-resolution cover photo without interrupting live audio.
Future<void> showLiveCoverLightbox(
  BuildContext context, {
  required String coverUrl,
  ImageProvider? imageOverride,
  double ultraHdSharpness = kLiveCoverDefaultSharpness,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.90),
    builder: (ctx) => _LiveCoverLightboxDialog(
      coverUrl: coverUrl,
      imageOverride: imageOverride,
      ultraHdSharpness: ultraHdSharpness,
    ),
  );
}

class _LiveCoverLightboxDialog extends StatelessWidget {
  const _LiveCoverLightboxDialog({
    required this.coverUrl,
    this.imageOverride,
    required this.ultraHdSharpness,
  });

  final String coverUrl;
  final ImageProvider? imageOverride;
  final double ultraHdSharpness;

  @override
  Widget build(BuildContext context) {
    Widget photo;
    if (imageOverride != null) {
      photo = Image(
        image: imageOverride!,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
      );
    } else {
      photo = CachedNetworkImage(
        imageUrl: coverUrl,
        fit: BoxFit.contain,
        maxWidthDiskCache: 2400,
        filterQuality: FilterQuality.high,
      );
    }
    final hdFilter = buildUltraHdColorFilter(ultraHdSharpness);
    if (hdFilter != null) {
      photo = ColorFiltered(colorFilter: hdFilter, child: photo);
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(14),
      child: Stack(
        alignment: Alignment.center,
        children: [
          InteractiveViewer(
            minScale: 1.0,
            maxScale: 4.0,
            child: AspectRatio(
              aspectRatio: kLiveCoverAspectRatio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: DecoratedBox(
                  decoration: const BoxDecoration(color: Color(0xFF0A0810)),
                  child: photo,
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Material(
              color: Colors.black.withValues(alpha: 0.65),
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'Đóng',
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
          Positioned(
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.68),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
              ),
              child: const Text(
                'Tỷ lệ 2:3 · Chụm 2 ngón để phóng to 4× Ultra-HD',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.goldBright,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact in-room tuning bottom sheet letting users adjust the live `2:3`
/// cover frame display scale (`70%–100%`), toggle/tune `Siêu nét Ultra-HD`,
/// toggle uncropped contain mode, or open the 4× Ultra-HD lightbox.
Future<void> showLiveCoverAdjustSheet(
  BuildContext context, {
  required LiveCoverDisplayConfig initial,
  required ValueChanged<LiveCoverDisplayConfig> onChanged,
  required VoidCallback onViewOriginal,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _LiveCoverAdjustSheet(
      initial: initial,
      onChanged: onChanged,
      onViewOriginal: () {
        Navigator.of(ctx).pop();
        onViewOriginal();
      },
    ),
  );
}

class _LiveCoverAdjustSheet extends StatefulWidget {
  const _LiveCoverAdjustSheet({
    required this.initial,
    required this.onChanged,
    required this.onViewOriginal,
  });

  final LiveCoverDisplayConfig initial;
  final ValueChanged<LiveCoverDisplayConfig> onChanged;
  final VoidCallback onViewOriginal;

  @override
  State<_LiveCoverAdjustSheet> createState() => _LiveCoverAdjustSheetState();
}

class _LiveCoverAdjustSheetState extends State<_LiveCoverAdjustSheet> {
  late LiveCoverDisplayConfig _cfg = widget.initial;

  void _update(LiveCoverDisplayConfig next) {
    setState(() => _cfg = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final scalePct = (_cfg.frameScale * 100).round();
    final sharpPct = (_cfg.sharpness * 100).round();
    return Container(
      padding: EdgeInsets.fromLTRB(18, 12, 18, 16 + bottom),
      decoration: BoxDecoration(
        color: const Color(0xF5141020),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: DnkColors.gold.withValues(alpha: 0.35)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.crop_portrait_rounded,
                  size: 18, color: DnkColors.goldBright),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Khung ảnh Live 2:3 · Ultra-HD',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: widget.onViewOriginal,
                icon: const Icon(Icons.zoom_in_rounded,
                    size: 16, color: DnkColors.goldBright),
                label: const Text(
                  'Xem ảnh gốc',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                'Kích thước khung 2:3',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '$scalePct%',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.goldBright,
                ),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('live-cover-scale-slider'),
            value: _cfg.frameScale,
            min: kLiveCoverMinScale,
            max: kLiveCoverMaxScale,
            divisions: 30,
            activeColor: DnkColors.goldBright,
            inactiveColor: Colors.white12,
            onChanged: (v) => _update(_cfg.copyWith(frameScale: v)),
          ),
          Row(
            children: [
              const Text(
                'Siêu nét Ultra-HD',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                sharpPct == 0 ? 'Tắt' : '$sharpPct%',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.goldBright,
                ),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('live-cover-sharpness-slider'),
            value: _cfg.sharpness,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            activeColor: DnkColors.goldBright,
            inactiveColor: Colors.white12,
            onChanged: (v) => _update(_cfg.copyWith(sharpness: v)),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Text('Khớp khung 2:3'),
                  selected: !_cfg.containMode,
                  onSelected: (_) => _update(_cfg.copyWith(containMode: false)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: const Text('Hiện toàn bộ ảnh'),
                  selected: _cfg.containMode,
                  onSelected: (_) => _update(_cfg.copyWith(containMode: true)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
