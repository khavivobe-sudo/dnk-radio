// Garden (profile) header widgets: the hero banner and its small chrome.
//
// Extracted from `profile_page.dart` (2026-11 refactor) — the page had grown to
// ~2 000 lines and these six widgets are a coherent unit: they render the
// garden hero, the streak chip, the stat row, the stone tiles and the two empty
// states. Nothing here knows about the profile page's state machine; every input
// arrives through the constructor.
//
// Public names (previously `_`-prefixed) so `profile_page.dart` can import them.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../social/family_emblems.dart';
import '../social/stream_scene.dart';
import '../common/ui.dart';
import '../vip/vip_badge.dart';
import 'garden_scene.dart';

/// Selectable artistic atmospheres for the personal profile canvas.
enum ProfileAtmosphere {
  goldenMoon(
    id: 'golden_moon',
    label: 'Đêm Trăng Vàng',
    icon: Icons.nights_stay_rounded,
    auroraPrimary: Color(0xFFFFCF6E),
    auroraSecondary: Color(0xFF7B5CFF),
    skyTint: Color(0xFF0B0E1D),
    accent: Color(0xFFFFD875),
  ),
  mysticAurora(
    id: 'mystic_aurora',
    label: 'Cực Quang Huyền Ảo',
    icon: Icons.auto_awesome_rounded,
    auroraPrimary: Color(0xFF42F5C8),
    auroraSecondary: Color(0xFF8C6EFF),
    skyTint: Color(0xFF07131C),
    accent: Color(0xFF66FFE0),
  ),
  imperialSunset(
    id: 'imperial_sunset',
    label: 'Hoàng Hôn Cổ Phong',
    icon: Icons.wb_twilight_rounded,
    auroraPrimary: Color(0xFFFF8E53),
    auroraSecondary: Color(0xFFC94B6D),
    skyTint: Color(0xFF1A0D12),
    accent: Color(0xFFFFB27A),
  ),
  nightRuby(
    id: 'night_ruby',
    label: 'Hồng Ngọc Đêm',
    icon: Icons.diamond_rounded,
    auroraPrimary: Color(0xFFFF6CA8),
    auroraSecondary: Color(0xFF9E44FF),
    skyTint: Color(0xFF140919),
    accent: Color(0xFFFF96C2),
  );

  const ProfileAtmosphere({
    required this.id,
    required this.label,
    required this.icon,
    required this.auroraPrimary,
    required this.auroraSecondary,
    required this.skyTint,
    required this.accent,
  });

  final String id;
  final String label;
  final IconData icon;
  final Color auroraPrimary;
  final Color auroraSecondary;
  final Color skyTint;
  final Color accent;

  static ProfileAtmosphere fromId(String? raw) {
    for (final a in values) {
      if (a.id == raw) return a;
    }
    return ProfileAtmosphere.goldenMoon;
  }
}

/// Default resolver: returns the raw path unchanged.
///
/// `DnkAvatar` accepts a relative URL, so identity is a valid fallback and keeps
/// the widget usable without any network-aware service.
String _identityAvatarUrl(String? raw) => raw ?? '';

/// Height of the living night-scene header (tree, swing, stream).
const double kProfileGardenHeight = 400;

/// The hero banner: the user's garden scene with the identity block on top.

class ProfileGardenHeader extends StatelessWidget {
  const ProfileGardenHeader({
    super.key,
    required this.user,
    required this.followers,
    required this.posts,
    required this.diamonds,
    required this.unlimitedDiamonds,
    required this.streak,
    required this.onCompose,
    required this.onEdit,
    required this.editPill,
    this.avatarUrlBuilder = _identityAvatarUrl,
    this.debugSeconds,
    this.pinnedScene = false,
    this.height = kProfileGardenHeight,
    this.disableParallax = false,
    this.topBar,
    this.atmosphere = ProfileAtmosphere.goldenMoon,
    this.onSelectAtmosphere,
    this.clanName,
    this.clanEmblemId,
    this.isOnline = true,
    this.lastSeenAt,
  });

  /// When true the page paints the [GardenScene] itself as a fixed backdrop
  /// (so the swing girl stays put while the page scrolls) and this header only
  /// draws the identity block on top.
  final bool pinnedScene;

  /// Overall height of the framed garden showcase. Defaults to [kProfileGardenHeight].
  final double height;

  /// Disables scroll parallax when the header is pinned in place outside a Scrollable.
  final bool disableParallax;

  /// Optional floating transparent top navigation chrome merged directly into
  /// the moonlit sky at the top edge of the unified hero canvas.
  final Widget? topBar;

  /// Freezes the scene at this second. Tests / visual review only.
  final double? debugSeconds;

  final User user;
  final int followers;
  final int posts;
  final int diamonds;
  final bool unlimitedDiamonds;
  final int streak;
  final VoidCallback onCompose;
  final VoidCallback onEdit;

  /// Artistic atmosphere preset applied to the aurora & constellation sky.
  final ProfileAtmosphere atmosphere;

  /// Optional tap callback for switching profile atmosphere.
  final VoidCallback? onSelectAtmosphere;

  /// Optional Gia tộc (Clan) showcase on the header.
  final String? clanName;
  final String? clanEmblemId;

  /// Online / last-active indicator for the identity plaque.
  final bool isOnline;
  final DateTime? lastSeenAt;

  /// The owner-only 'edit profile' pill. Injected rather than built here so
  /// this file stays free of the page's navigation/state wiring.
  final Widget editPill;

  /// Resolves the avatar URL. Injected so this file has **no Provider
  /// dependency**: the profile page passes `context.api.absoluteUrl`, a test can
  /// pass the identity function, and the widget stays a pure function of its
  /// arguments. Defaults to identity so a caller that only has a relative path
  /// still renders.
  final String Function(String? raw) avatarUrlBuilder;

  bool get _emptyGarden => followers == 0 && posts == 0 && diamonds == 0;

  @override
  Widget build(BuildContext context) {
    final compact = height < 355;
    final topPad = MediaQuery.maybePaddingOf(context)?.top ?? 0;
    final reduceMotion =
        debugSeconds != null ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final scene = Stack(
      fit: StackFit.expand,
      children: [
        GardenScene(
          height: height,
          fixedSeconds: debugSeconds,
          followers: followers,
          posts: posts,
          diamonds: unlimitedDiamonds ? 1000 : diamonds,
          streak: streak,
        ),
        _AuroraConstellationLayer(
          atmosphere: atmosphere,
          animate: !reduceMotion,
          fixedSeconds: debugSeconds,
        ),
      ],
    );
    const textShadow = <Shadow>[
      Shadow(
        color: Color(0xD805060D),
        blurRadius: 10,
        offset: Offset(0, 1.2),
      ),
      Shadow(
        color: Color(0x8805060D),
        blurRadius: 3,
        offset: Offset(0, 0.5),
      ),
    ];
    final activityText = formatExactLastActive(
      lastSeenAt,
      isOnline: isOnline,
    );
    final poeticSignature = (user.bio ?? '').trim().isNotEmpty
        ? user.bio!.trim()
        : 'Khẽ chạm tần số tâm hồn · Sóng đêm DNK';

    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: pinnedScene
                ? const SizedBox.shrink()
                : disableParallax
                    ? scene
                    : ClipRect(
                        child: ScrollParallax(
                          factor: 0.14,
                          maxOffset: 16,
                          child: Transform.scale(
                            scale: 1.04,
                            child: scene,
                          ),
                        ),
                      ),
          ),
          // Gentle top atmospheric veil when floating app-bar chrome is merged
          // directly into the moonlit sky (zero hard divider or opaque bar).
          if (topBar != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: topPad + 72,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        StreamPalette.night0.withValues(alpha: 0.64),
                        StreamPalette.night0.withValues(alpha: 0.24),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          // Silky feather-soft bottom gradient scrim seamlessly blending the
          // moonlit garden & bottom-left user identity into the night surface
          // below — leaving the entire sky, moon, tree, swinging mỹ nhân,
          // glowing spirit rabbits & starlit river 100% unobstructed!
          if (!pinnedScene)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: compact ? 132 : 144,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        StreamPalette.night0.withValues(alpha: 0.14),
                        StreamPalette.night0.withValues(alpha: 0.56),
                        StreamPalette.night0.withValues(alpha: 0.90),
                        StreamPalette.night0,
                      ],
                      stops: const [0.0, 0.25, 0.56, 0.84, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          // Subtle bottom-left feather for effortless name contrast while
          // keeping the right-side flowering bush & spirit rabbits luminous.
          if (!pinnedScene)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: compact ? 128 : 140,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-0.85, 0.88),
                      radius: 1.05,
                      colors: [
                        StreamPalette.night0.withValues(alpha: 0.50),
                        StreamPalette.night0.withValues(alpha: 0.16),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.52, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          if (topBar != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: topBar!,
            ),
          if (onSelectAtmosphere != null)
            Positioned(
              top: topPad + (topBar != null ? 50 : 12),
              right: 14,
              child: GestureDetector(
                onTap: onSelectAtmosphere,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: atmosphere.skyTint.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: atmosphere.accent.withValues(alpha: 0.55),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: atmosphere.auroraPrimary.withValues(alpha: 0.24),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        atmosphere.icon,
                        size: 12.5,
                        color: atmosphere.accent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        atmosphere.label,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: atmosphere.accent,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 13,
                        color: atmosphere.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Compact unified seamless bottom-anchored artistic identity plaque
          Positioned(
            left: 14,
            right: 14,
            bottom: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: () => showAvatarViewer(
                        context,
                        imageUrl: avatarUrlBuilder(user.avatarUrl),
                        displayName: user.displayName,
                        initials: user.initials,
                      ),
                      child: _VinylSoundwaveAvatar(
                        size: compact ? 48 : 52,
                        vipTier: user.vipTier,
                        accent: atmosphere.accent,
                        animate: !reduceMotion,
                        child: DnkAvatar(
                          imageUrl: avatarUrlBuilder(user.avatarUrl),
                          initials: user.initials,
                          size: compact ? 42 : 46,
                          live: user.isLive,
                          borderColor: DnkColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  user.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Playfair',
                                    fontSize: compact ? 18.5 : 20.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: StreamPalette.paper,
                                    shadows: textShadow,
                                  ),
                                ),
                              ),
                              if (user.vipTier > 0) ...[
                                const SizedBox(width: 6),
                                VipBadge(level: user.vipTier, compact: true),
                              ],
                              const SizedBox(width: 5),
                              LevelBadge(level: user.level),
                              if ((clanEmblemId ?? '').isNotEmpty) ...[
                                const SizedBox(width: 5),
                                FamilyEmblemBadge(
                                  emblemId: clanEmblemId!,
                                  size: 20,
                                  showGlow: false,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '@${user.username}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: InkType.caption.copyWith(
                                  fontSize: 10.5,
                                  color: StreamPalette.paperWarm,
                                  shadows: textShadow,
                                ),
                              ),
                              if (activityText.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isOnline
                                        ? DnkColors.jade.withValues(alpha: 0.18)
                                        : StreamPalette.night2.withValues(
                                            alpha: 0.65,
                                          ),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: isOnline
                                          ? DnkColors.jade.withValues(
                                              alpha: 0.55,
                                            )
                                          : StreamPalette.paperEdge.withValues(
                                              alpha: 0.3,
                                            ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 5.5,
                                        height: 5.5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isOnline
                                              ? DnkColors.jade
                                              : DnkColors.textTertiary,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        activityText,
                                        style: TextStyle(
                                          fontFamily: 'BeVietnamPro',
                                          fontSize: 9.2,
                                          fontWeight: FontWeight.w700,
                                          color: isOnline
                                              ? DnkColors.jade
                                              : StreamPalette.paperWarm,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ProfileStreakChip(streak: streak),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            poeticSignature,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Playfair',
                              fontStyle: FontStyle.italic,
                              fontSize: 11.5,
                              height: 1.25,
                              color: StreamPalette.paper.withValues(alpha: 0.88),
                              shadows: textShadow,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: KeyedSubtree(
                    key: const Key('profile_garden_edit_pill'),
                    child: editPill,
                  ),
                ),
                const SizedBox(height: 5),
                _emptyGarden
                    ? ProfileEmptyGardenCta(onCompose: onCompose)
                    : Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 11,
                            color: atmosphere.accent,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              _gardenLine(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: InkType.caption.copyWith(
                                fontSize: 9.8,
                                height: 1.25,
                                color: StreamPalette.paperEdge.withValues(
                                  alpha: 0.90,
                                ),
                                shadows: textShadow,
                              ),
                            ),
                          ),
                        ],
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _gardenLine() {
    final parts = <String>[
      if (followers > 0) '$followers người theo dõi',
      if (posts > 0) '$posts bài viết',
      if (unlimitedDiamonds) 'Viên kim cương vô hạn' else if (diamonds > 0) '$diamonds viên kim cương',
      if (streak > 0) '$streak ngày liên tiếp',
    ];
    if (parts.isEmpty) return 'Khu vườn của bạn đang trống, hãy đăng bài để chia sẻ';
    return 'Vườn của bạn có ${parts.join(' · ')}';
  }
}

/// Animated aurora ribbons, golden constellation lines, and drifting stardust
/// overlaid gently across the profile sky.
class _AuroraConstellationLayer extends StatefulWidget {
  const _AuroraConstellationLayer({
    required this.atmosphere,
    required this.animate,
    this.fixedSeconds,
  });

  final ProfileAtmosphere atmosphere;
  final bool animate;
  final double? fixedSeconds;

  @override
  State<_AuroraConstellationLayer> createState() =>
      _AuroraConstellationLayerState();
}

class _AuroraConstellationLayerState extends State<_AuroraConstellationLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _AuroraConstellationLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.animate && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, _) {
            final t = widget.fixedSeconds != null
                ? (widget.fixedSeconds! / 24.0) % 1.0
                : (widget.animate ? _ctrl.value : 0.25);
            return CustomPaint(
              painter: _AuroraConstellationPainter(
                atmosphere: widget.atmosphere,
                t: t,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AuroraConstellationPainter extends CustomPainter {
  _AuroraConstellationPainter({
    required this.atmosphere,
    required this.t,
  });

  final ProfileAtmosphere atmosphere;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final w = size.width;
    final h = size.height;
    final phase = t * math.pi * 2;

    // 1. Subtle atmosphere sky wash
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            atmosphere.skyTint.withValues(alpha: 0.42),
            atmosphere.auroraSecondary.withValues(alpha: 0.10),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 0.9],
        ).createShader(Offset.zero & size),
    );

    // 2. Sweeping aurora ribbon
    final auroraPath = Path()
      ..moveTo(-w * 0.1, h * 0.24)
      ..cubicTo(
        w * 0.25,
        h * (0.10 + 0.05 * math.sin(phase)),
        w * 0.62,
        h * (0.34 + 0.05 * math.cos(phase)),
        w * 1.12,
        h * (0.16 + 0.04 * math.sin(phase + 1.2)),
      );
    canvas.drawPath(
      auroraPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.16
        ..strokeCap = StrokeCap.round
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 26)
        ..shader = LinearGradient(
          colors: [
            atmosphere.auroraSecondary.withValues(alpha: 0.22),
            atmosphere.auroraPrimary.withValues(alpha: 0.26),
            atmosphere.accent.withValues(alpha: 0.14),
          ],
        ).createShader(Offset.zero & size),
    );

    // 3. Golden constellation network
    final stars = <Offset>[
      Offset(w * 0.14, h * 0.16),
      Offset(w * 0.28, h * 0.11),
      Offset(w * 0.42, h * 0.19),
      Offset(w * 0.56, h * 0.12),
      Offset(w * 0.72, h * 0.20),
      Offset(w * 0.86, h * 0.13),
    ];
    final linePaint = Paint()
      ..color = atmosphere.accent.withValues(alpha: 0.22)
      ..strokeWidth = 0.85;
    for (var i = 0; i < stars.length - 1; i++) {
      canvas.drawLine(stars[i], stars[i + 1], linePaint);
    }
    for (var i = 0; i < stars.length; i++) {
      final twinkle = 0.45 + 0.55 * ((math.sin(phase * 2 + i * 1.1) + 1) / 2);
      canvas.drawCircle(
        stars[i],
        2.0 + twinkle * 1.4,
        Paint()
          ..color = atmosphere.accent.withValues(alpha: 0.28 * twinkle)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 3),
      );
      canvas.drawCircle(
        stars[i],
        1.25,
        Paint()..color = Colors.white.withValues(alpha: 0.65 + 0.35 * twinkle),
      );
    }

    // 4. Drifting golden stardust motes
    final rng = math.Random(42);
    for (var i = 0; i < 16; i++) {
      final baseX = rng.nextDouble() * w;
      final baseY = rng.nextDouble() * h * 0.68;
      final dx = math.sin(phase + i * 0.7) * 6.0;
      final dy = math.cos(phase + i * 0.9) * 4.5;
      final alpha = 0.25 + 0.5 * ((math.sin(phase * 3 + i) + 1) / 2);
      canvas.drawCircle(
        Offset(baseX + dx, baseY + dy),
        0.9 + rng.nextDouble() * 1.1,
        Paint()..color = atmosphere.accent.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraConstellationPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.atmosphere != atmosphere;
}

/// Spinning vinyl-record & golden soundwave halo framing the profile avatar.
class _VinylSoundwaveAvatar extends StatefulWidget {
  const _VinylSoundwaveAvatar({
    required this.size,
    required this.vipTier,
    required this.accent,
    required this.animate,
    required this.child,
  });

  final double size;
  final int vipTier;
  final Color accent;
  final bool animate;
  final Widget child;

  @override
  State<_VinylSoundwaveAvatar> createState() => _VinylSoundwaveAvatarState();
}

class _VinylSoundwaveAvatarState extends State<_VinylSoundwaveAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _VinylSoundwaveAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.animate && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outer = widget.size + 14;
    return SizedBox(
      width: outer,
      height: outer,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _spin,
            builder: (_, _) => CustomPaint(
              size: Size.square(outer),
              painter: _VinylHaloPainter(
                angle: widget.animate ? _spin.value * math.pi * 2 : 0.4,
                accent: widget.accent,
                vipTier: widget.vipTier,
              ),
            ),
          ),
          VipSupremeAura(
            vipTier: widget.vipTier,
            size: widget.size,
            animate: widget.animate,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: widget.vipTier >= 10
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFFFF4BE),
                          Color(0xFFFFBC38),
                          Color(0xFFFF689C),
                          Color(0xFFFFE57C),
                        ],
                      )
                    : LinearGradient(
                        colors: [widget.accent, DnkColors.gold],
                      ),
              ),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

class _VinylHaloPainter extends CustomPainter {
  _VinylHaloPainter({
    required this.angle,
    required this.accent,
    required this.vipTier,
  });

  final double angle;
  final Color accent;
  final int vipTier;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    // Dark vinyl groove disc
    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..color = const Color(0xCC0D0E16)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius - 3.5,
      Paint()
        ..color = accent.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // Spinning specular sweep arc
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 2.5),
      angle,
      math.pi * 0.65,
      false,
      Paint()
        ..color = accent.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0,
    );

    // Soundwave tick rays around outer rim
    const bars = 20;
    final rayPaint = Paint()
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars; i++) {
      final a = (i / bars) * math.pi * 2 + angle * 0.5;
      final wave = 0.35 + 0.65 * ((math.sin(angle * 3 + i * 1.3) + 1) / 2);
      final r0 = radius - 1.5;
      final r1 = r0 + 2.5 * wave;
      rayPaint.color = accent.withValues(alpha: 0.30 + 0.45 * wave);
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * r0, center.dy + math.sin(a) * r0),
        Offset(center.dx + math.cos(a) * r1, center.dy + math.sin(a) * r1),
        rayPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VinylHaloPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.accent != accent;
}

class ProfileStreakChip extends StatelessWidget {
  const ProfileStreakChip({super.key, required this.streak});

  final int streak;

  @override
  Widget build(BuildContext context) {
    final lit = streak > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: StreamPalette.night2.withValues(alpha: 0.6),
        border: Border.all(
          color: lit
              ? DnkColors.gold.withValues(alpha: 0.6)
              : StreamPalette.paperEdge.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.local_fire_department_rounded,
            size: 11,
            color: lit ? DnkColors.goldBright : DnkColors.textTertiary,
          ),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              lit ? 'chuỗi $streak ngày' : 'chưa có chuỗi',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: lit ? DnkColors.goldBright : DnkColors.textTertiary,
              ),
            ),
          ),
          if (lit) ...[
            const SizedBox(width: 4),
            for (var i = 0; i < (streak.clamp(1, 4)); i++)
              Container(
                width: 3.5,
                height: 3.5,
                margin: const EdgeInsets.only(right: 1.5),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: DnkColors.goldBright,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class ProfileEmptyGardenCta extends StatelessWidget {
  const ProfileEmptyGardenCta({super.key, required this.onCompose});

  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Khu vườn của bạn còn tối — hãy gieo hạt đầu tiên để thắp sáng.',
            style: InkType.caption.copyWith(
              color: StreamPalette.paper.withValues(alpha: 0.85),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: PressableScale(
            onTap: () {
              Haptics.tap();
              onCompose();
            },
            scale: 0.94,
            haptic: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: DnkColors.goldSheen,
                boxShadow: [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.3),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.local_florist_rounded,
                    size: 13,
                    color: DnkColors.textOnGold,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'Gieo hạt',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textOnGold,
                      ),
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

// ============================================================================
// stats, stones, small pieces
// ============================================================================

class ProfileGardenStat extends StatelessWidget {
  const ProfileGardenStat({super.key,
    required this.value,
    required this.label,
    required this.icon,
    this.onTap,
    this.highlight = false,
  });

  final int value;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PressableScale(
        onTap: onTap,
        scale: 0.95,
        haptic: false,
        child: Container(
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: StreamPalette.night0.withValues(alpha: 0.66),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: highlight
                  ? DnkColors.gold.withValues(alpha: 0.48)
                  : DnkColors.gold.withValues(alpha: 0.18),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: highlight
                    ? DnkColors.goldBright
                    : StreamPalette.paperEdge,
              ),
              const SizedBox(height: 4),
              CountUpText(
                value: value,
                formatter: formatCount,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                  color: highlight ? DnkColors.goldBright : StreamPalette.paper,
                ),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: InkType.caption.copyWith(
                    fontSize: 9.5,
                    color: StreamPalette.paperEdge.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProfileStoneTile extends StatelessWidget {
  const ProfileStoneTile({super.key,
    required this.post,
    required this.seed,
    required this.onTap,
  });

  final Post post;
  final int seed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = post.imageUrls.isNotEmpty;
    // Organic stepping-stone silhouette: every stone is a little different.
    final radius = BorderRadius.only(
      topLeft: Radius.circular(10 + (seed % 4) * 5),
      topRight: Radius.circular(22 - (seed % 3) * 5),
      bottomLeft: Radius.circular(20 - (seed % 2) * 6),
      bottomRight: Radius.circular(12 + (seed % 3) * 4),
    );
    return PressableScale(
      onTap: onTap,
      scale: 0.96,
      haptic: false,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: StreamPalette.paperEdge.withValues(alpha: 0.35),
          ),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF33393B), Color(0xFF20252A)],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasImage)
              RemoteImage(url: post.imageUrls.first)
            else
              Padding(
                padding: const EdgeInsets.all(9),
                child: Center(
                  child: Text(
                    post.content,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: InkType.body.copyWith(
                      fontSize: 10.5,
                      height: 1.4,
                      color: StreamPalette.paper.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x14000000), Color(0x55000000)],
                  stops: [0.45, 1.0],
                ),
              ),
            ),
            // moss light on the stone rim
            Positioned(
              left: 6,
              bottom: 5,
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DnkColors.jade.withValues(alpha: 0.55),
                  boxShadow: [
                    BoxShadow(
                      color: DnkColors.jade.withValues(alpha: 0.5),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
            if (post.imageUrls.length > 1)
              const Positioned(
                top: 5,
                right: 5,
                child: Icon(
                  Icons.filter_none_rounded,
                  size: 12,
                  color: Colors.white70,
                ),
              ),
            if ((post.content).trim().isNotEmpty && hasImage)
              Positioned(
                left: 6,
                right: 6,
                bottom: 4,
                child: Text(
                  post.content,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: InkType.caption.copyWith(
                    fontSize: 8.5,
                    color: StreamPalette.paper.withValues(alpha: 0.75),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ProfileEmptyStones extends StatelessWidget {
  const ProfileEmptyStones({super.key, required this.onCompose});

  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: StreamPalette.night2.withValues(alpha: 0.55),
          border: Border.all(
            color: StreamPalette.paperEdge.withValues(alpha: 0.25),
          ),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.landscape_outlined,
              size: 30,
              color: StreamPalette.paperEdge,
            ),
            const SizedBox(height: 10),
            Text(
              'Những viên đá chìa khóa chưa có viên đá nào',
              style: InkType.serif(17, color: StreamPalette.paper),
            ),
            const SizedBox(height: 6),
            Text(
              'Mỗi bài viết để lại một viên đá trong khu vườn của bạn.',
              textAlign: TextAlign.center,
              style: InkType.caption.copyWith(
                height: 1.5,
                color: StreamPalette.paperEdge,
              ),
            ),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: () {
                Haptics.tap();
                onCompose();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.6),
                  ),
                  color: DnkColors.gold.withValues(alpha: 0.08),
                ),
                child: Text(
                  'Đăng viên đá đầu tiên',
                  style: InkType.body.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

