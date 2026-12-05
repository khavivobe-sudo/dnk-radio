// Garden (profile) header widgets: the hero banner and its small chrome.
//
// Extracted from `profile_page.dart` (2026-11 refactor) — the page had grown to
// ~2 000 lines and these six widgets are a coherent unit: they render the
// garden hero, the streak chip, the stat row, the stone tiles and the two empty
// states. Nothing here knows about the profile page's state machine; every input
// arrives through the constructor.
//
// Public names (previously `_`-prefixed) so `profile_page.dart` can import them.
import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../../core/app_services.dart';
import '../social/stream_scene.dart';
import '../common/ui.dart';
import 'garden_scene.dart';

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
  });

  /// When true the page paints the [GardenScene] itself as a fixed backdrop
  /// (so the swing girl stays put while the page scrolls) and this header only
  /// draws the identity block on top.
  final bool pinnedScene;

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
    return SizedBox(
      height: kProfileGardenHeight,
      child: Stack(
        children: [
          Positioned.fill(
            // The garden drifts against the scroll, so the profile reads as a
            // scene the content moves over rather than a flat header stacked
            // on top of a list. `ScrollParallax` is transform-only and already
            // freezes itself under reduce-motion; no controller here.
            //
            // ClipRect + 1.18x overscan: the parallax translates the scene by up
            // to 42 px, so without the scale a strip of page background would
            // appear along the header edge. The scale hides it and costs nothing
            // (it is a transform on an already-painted subtree).
            child: pinnedScene
                ? const SizedBox.shrink()
                : ClipRect(
              child: ScrollParallax(
                factor: 0.14,
                maxOffset: 16,
                child: Transform.scale(
                  scale: 1.04,
                  child: GardenScene(
                    height: kProfileGardenHeight,
                    fixedSeconds: debugSeconds,
                    followers: followers,
                    posts: posts,
                    diamonds: unlimitedDiamonds ? 1000 : diamonds,
                    streak: streak,
                  ),
                ),
              ),
            ),
          ),
          // readability scrim behind the identity block (top-left → fades out)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 190,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      StreamPalette.night0.withValues(alpha: 0.62),
                      StreamPalette.night0.withValues(alpha: 0.30),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.6, 1.0],
                  ),
                ),
              ),
            ),
          ),          Positioned(
            left: 20,
            right: 20,
            top: 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: DnkColors.goldGradient,
                    boxShadow: [
                      BoxShadow(
                        color: DnkColors.gold.withValues(alpha: 0.35),
                        blurRadius: 22,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: DnkAvatar(
                    imageUrl: avatarUrlBuilder(user.avatarUrl),
                    initials: user.initials,
                    size: 74,
                    live: user.isLive,
                    borderColor: DnkColors.ink,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // The name takes whatever space is left after the badge,
                          // not a fixed share: a long name must ellipsise rather than
                          // push the badge out of the Row. (Before this, the rigid
                          // badge caused a 2.8 px overflow on a normal-length name.)
                          Expanded(
                            child: Text(
                              user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: InkType.serif(
                                22,
                                color: StreamPalette.paper,
                              ),
                            ),
                          ),
                          if (user.isAdmin) ...[
                            const SizedBox(width: 7),
                            // The badge keeps its intrinsic width but may shrink when
                            // the name is very long and unbreakable (a rigid child here
                            // was what overflowed the Row).
                            Flexible(
                              fit: FlexFit.loose,
                              child: RoleBadge(role: user.role),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '@${user.username}',
                        style: InkType.caption.copyWith(
                          color: StreamPalette.paperEdge,
                        ),
                      ),
                      if ((user.bio ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          user.bio!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: InkType.body.copyWith(
                            fontSize: 12.5,
                            height: 1.45,
                            color: StreamPalette.paper.withValues(alpha: 0.86),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      // LevelBadge + streak chip are both intrinsic-width, and the
                      // streak chip grows a dot per day (capped at 4). In a narrow
                      // column that pair can exceed the available width, which
                      // overflows a plain Row. Wrap is the honest fix: on a wide
                      // layout nothing changes, on a narrow one the chip drops to
                      // its own line instead of painting past the edge.
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          LevelBadge(level: user.level),
                          ProfileStreakChip(streak: streak),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // soft vignette so the garden caption always reads cleanly
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 68,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      StreamPalette.night0.withValues(alpha: 0.72),
                      StreamPalette.night0.withValues(alpha: 0.95),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          // The edit pill sits low in the scene so the swing, tree and stream
          // stay visible between the name block and the button.
          Positioned(
            left: 20,
            bottom: _emptyGarden ? 84 : 44,
            child: KeyedSubtree(key: const Key('profile_garden_edit_pill'), child: editPill),
          ),          Positioned(
            left: 20,
            right: 20,
            bottom: 12,
            child: _emptyGarden
                ? ProfileEmptyGardenCta(onCompose: onCompose)
                : Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 12,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          _gardenLine(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: InkType.caption.copyWith(
                            fontSize: 10,
                            height: 1.35,
                            color: StreamPalette.paperEdge.withValues(
                              alpha: 0.9,
                            ),
                          ),
                        ),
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
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color: StreamPalette.night2.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlight
                  ? DnkColors.gold.withValues(alpha: 0.45)
                  : StreamPalette.paperEdge.withValues(alpha: 0.20),
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 13,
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
              const SizedBox(height: 2),
              Text(
                label,
                style: InkType.caption.copyWith(
                  fontSize: 9.5,
                  color: StreamPalette.paperEdge.withValues(alpha: 0.8),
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

