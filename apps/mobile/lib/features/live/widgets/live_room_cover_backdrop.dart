import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'live_campfire_beach_scene.dart';
import 'room_themes.dart';

/// Flexible, zero-blur backdrop for the Live Radio room.
///
/// - When the DJ uploaded a custom cover photo (`coverUrl.isNotEmpty` or
///   [imageOverride] supplied), displays that photo **crisply and vividly** with
///   ZERO `ImageFilter.blur` and ZERO dark mid-screen blanket:
///   * Full-bleed hero mode ([containMode] = false, default): razor-sharp
///     `BoxFit.cover` photo with only soft top/bottom edge scrims so the top
///     header and bottom chat stay legible while the entire middle canvas is
///     100% clear.
///   * Framed gallery mode ([containMode] = true): shows 100% of wide/square
///     artwork uncropped (`BoxFit.contain`) inside a gold-rimmed hero card over
///     the room's subtle theme canvas.
/// - When no cover photo is set, renders [LiveCampfireBeachScene] (or the DJ's
///   selected [RoomThemeBackdrop] when [useCustomThemeBackdrop] is true).
class LiveRoomCoverBackdrop extends StatelessWidget {
  const LiveRoomCoverBackdrop({
    super.key,
    required this.coverUrl,
    this.imageOverride,
    this.containMode = false,
    this.theme = RoomTheme.moonPalace,
    this.useCustomThemeBackdrop = false,
    this.fixedSceneSeconds,
  });

  final String coverUrl;
  final ImageProvider? imageOverride;
  final bool containMode;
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

  Widget _buildCoverImage({required BoxFit fit}) {
    final override = imageOverride;
    if (override != null) {
      return Image(
        image: override,
        fit: fit,
        alignment: Alignment.center,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _fallbackScene(),
      );
    }
    return CachedNetworkImage(
      imageUrl: coverUrl,
      fit: fit,
      alignment: Alignment.center,
      memCacheWidth: 1080,
      maxWidthDiskCache: 1440,
      filterQuality: FilterQuality.medium,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, _) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF140F1F), Color(0xFF0A0810)],
          ),
        ),
      ),
      errorWidget: (_, _, _) => _fallbackScene(),
    );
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

    if (containMode) {
      return Stack(
        fit: StackFit.expand,
        children: [
          RoomThemeBackdrop(theme: theme, animate: false),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x8A07050C),
                    Color(0x38090710),
                    Color(0xC806050B),
                  ],
                  stops: [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 82, 16, 344),
              child: Center(
                child: RepaintBoundary(
                  child: Container(
                    key: const ValueKey('live-cover-framed'),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.55),
                        width: 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                        BoxShadow(
                          color: DnkColors.gold.withValues(alpha: 0.16),
                          blurRadius: 18,
                          spreadRadius: -2,
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _buildCoverImage(fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // Default: full-clarity, edge-to-edge vivid DJ cover hero backdrop.
    // Zero blur, zero dark mid-screen blanket — only gentle top/bottom edge
    // vignettes for header & chat contrast.
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: DnkColors.ink),
        RepaintBoundary(
          child: SizedBox.expand(
            key: const ValueKey('live-cover-hero'),
            child: _buildCoverImage(fit: BoxFit.cover),
          ),
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x8006050B), // soft header readability shadow
                  Color(0x0006050B), // 100% crystal-clear hero middle top
                  Color(0x0006050B), // 100% crystal-clear hero middle bottom
                  Color(0x5206050B), // gentle transition into chat area
                  Color(0xCC06050B), // crisp composer readability base
                ],
                stops: [0.0, 0.20, 0.58, 0.76, 1.0],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
