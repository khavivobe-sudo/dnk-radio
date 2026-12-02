import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/social_events.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';

/// The card the feed shows for a **followers-only** post the viewer may not read.
///
/// What it may render is decided entirely by the server: a locked post arrives
/// with `content: ''` and `imageUrls: []`, so there is nothing here to blur or
/// hide that could be recovered from the payload. The frosted panel is a visual
/// convention (this is what is *withheld*), not a security boundary.
///
/// Tapping "Theo dõi" uses the follow endpoint the rest of the app already
/// calls and then asks the parent to refresh **this one card**, so the scroll
/// position and the rest of the page survive.
class LockedPostCard extends StatefulWidget {
  const LockedPostCard({
    super.key,
    required this.post,
    this.onAuthorTap,
    this.onUnlocked,
    this.padding = const EdgeInsets.fromLTRB(
      DnkSpacing.lg,
      DnkSpacing.md,
      DnkSpacing.lg,
      6,
    ),
  });

  final Post post;

  /// Opens the author's profile (the avatar and name stay tappable — a locked
  /// post is a door, not a wall).
  final VoidCallback? onAuthorTap;

  /// Called after a successful follow with the post re-fetched and unlocked.
  final ValueChanged<Post>? onUnlocked;

  final EdgeInsetsGeometry padding;

  @override
  State<LockedPostCard> createState() => _LockedPostCardState();
}

class _LockedPostCardState extends State<LockedPostCard> {
  bool _following = false;
  bool _failed = false;

  Future<void> _follow() async {
    if (_following) return;
    Haptics.tap();
    setState(() {
      _following = true;
      _failed = false;
    });
    try {
      final ok = await context.api.follow(widget.post.author.id);
      if (!mounted) return;
      if (!ok) {
        setState(() => _failed = true);
        return;
      }
      // Tell the rest of the app the graph changed (Home rail, profile counts).
      SocialEvents.instance.followChanged();
      // Re-read just this post so the card can swap to its real content without
      // reloading the page the reader has scrolled through.
      final refreshed = await context.api.post(widget.post.id);
      if (!mounted) return;
      Haptics.impact();
      widget.onUnlocked?.call(refreshed);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _failed = true);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _following = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final me = context.watch<AuthState>().user;
    final isMe = me?.id == post.author.id;

    return Padding(
      padding: widget.padding,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
              child: Row(
                children: [
                  DnkAvatar(
                    imageUrl: post.author.avatarUrl,
                    initials: post.author.initials,
                    size: 34,
                    onTap: widget.onAuthorTap,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: widget.onAuthorTap,
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            post.author.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                          Row(
                            children: const [
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 11,
                                color: DnkColors.gold,
                              ),
                              SizedBox(width: 3),
                              Text(
                                'Chỉ người theo dõi',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: DnkColors.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // ---- the withheld body, shown as frosted glass
            //
            // Constrained rather than a bare `AspectRatio`: in the wide layout
            // the card can span a tablet's full width, where 4:3 would be taller
            // than the viewport and overflow the column.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                    // A soft branded wash. It is deliberately not the real image
                    // blurred: the real image never reaches the device.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            DnkColors.surface3,
                            DnkColors.surface2,
                            DnkColors.ink2,
                          ],
                        ),
                      ),
                    ),
                    if (!MediaQuery.maybeOf(context)!.disableAnimations)
                      Positioned.fill(
                        child: ClipRect(
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: const ColoredBox(
                              color: Color(0x1AFFFFFF),
                            ),
                          ),
                        ),
                      ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: DnkColors.gold.withValues(alpha: 0.12),
                              border: Border.all(
                                color: DnkColors.gold.withValues(alpha: 0.45),
                              ),
                            ),
                            child: const Icon(
                              Icons.lock_rounded,
                              size: 20,
                              color: DnkColors.goldBright,
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              'Theo dõi để xem bài viết này',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 12.5,
                                height: 1.4,
                                color: DnkColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Row(
                children: [
                  if (isMe)
                    // Defensive: the author always sees their own post, so this
                    // branch should be unreachable. Better a read-only hint than
                    // a "Follow yourself" button if a stale page ever shows one.
                    const Text(
                      'Bài viết của bạn',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: DnkColors.textTertiary,
                      ),
                    )
                  else
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: FilledButton.icon(
                          onPressed: _following ? null : _follow,
                          style: FilledButton.styleFrom(
                            backgroundColor: DnkColors.gold,
                            foregroundColor: DnkColors.textOnGold,
                            disabledBackgroundColor: DnkColors.surface3,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(DnkRadius.pill),
                            ),
                            textStyle: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          icon: _following
                              ? const SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: DnkColors.textOnGold,
                                  ),
                                )
                              : const Icon(Icons.person_add_alt_1_rounded, size: 15),
                          label: Text(_following ? 'Đang theo dõi…' : 'Theo dõi'),
                        ),
                      ),
                    ),
                  if (_failed) ...[
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 15,
                      color: DnkColors.danger,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
