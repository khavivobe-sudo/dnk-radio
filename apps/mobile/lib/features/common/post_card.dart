import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../settings/report_page.dart';
import '../social/community_api.dart';
import '../social/community_models.dart';
import '../social/feed_super_widgets.dart';
import '../social/poll_widget.dart';
import '../social/share_sheet.dart';
import '../social/social_v390_models.dart';
import 'motion.dart';
import 'ui.dart';

/// Instagram-style feed card with optimistic like, image carousel and a
/// long-press / ellipsis action sheet (delete own post, report others).
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    this.onOpen,
    this.onAuthorTap,
    this.onChanged,
    this.onDeleted,
    this.showMenu = true,
    this.padding = const EdgeInsets.fromLTRB(
      DnkSpacing.lg,
      DnkSpacing.md,
      DnkSpacing.lg,
      6,
    ),
    this.poll,
    this.onPollChanged,
  });

  final Post post;
  final VoidCallback? onOpen;
  final VoidCallback? onAuthorTap;
  final ValueChanged<Post>? onChanged;
  final ValueChanged<String>? onDeleted;
  final bool showMenu;
  final EdgeInsetsGeometry padding;

  /// v3.9.0 additive: the poll attached to this post (`null` = no poll).
  ///
  /// Kept as a separate parameter rather than a field on [Post] because
  /// `lib/core/models/models.dart` mirrors the frozen API contract; adding a
  /// required field there would ripple through every screen. Existing call sites
  /// compile and behave unchanged.
  final PostPoll? poll;

  /// Called with the new poll state (optimistic first, then authoritative) so
  /// the parent list can keep one source of truth.
  final ValueChanged<PostPoll>? onPollChanged;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard>
    with SingleTickerProviderStateMixin {
  late Post _post = widget.post;
  late final AnimationController _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _heartScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 1.5,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 38,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1.5,
        end: 1,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 62,
    ),
  ]).animate(_heart);

  final PageController _pages = PageController();
  int _page = 0;
  bool _busyLike = false;

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final a = oldWidget.post;
    final b = widget.post;
    if (a.id != b.id ||
        a.likedByMe != b.likedByMe ||
        a.likeCount != b.likeCount ||
        a.commentCount != b.commentCount) {
      setState(() => _post = b);
    }
  }

  @override
  void dispose() {
    _heart.dispose();
    _pages.dispose();
    super.dispose();
  }

  User? get _me => context.read<AuthState>().user;

  bool get _isMine => _me?.id == _post.author.id;

  Future<void> _toggleLike() async {
    if (_busyLike) return;
    Haptics.tap();
    final liked = !_post.likedByMe;
    if (liked) _heart.forward(from: 0);
    setState(() {
      _post = _post.copyWith(
        likedByMe: liked,
        likeCount: (_post.likeCount + (liked ? 1 : -1)).clamp(0, 1 << 30),
      );
    });
    widget.onChanged?.call(_post);
    _busyLike = true;
    try {
      final state = liked
          ? await CommunityApi(context.api).react(_post.id, ReactionKind.like)
          : await CommunityApi(context.api).unreact(_post.id);
      if (!mounted) return;
      setState(() {
        _post = _post.copyWith(
          likeCount: state.total,
          likedByMe: state.mine != null,
        );
      });
      widget.onChanged?.call(_post);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _post = _post.copyWith(
          likedByMe: !liked,
          likeCount: (_post.likeCount + (liked ? -1 : 1)).clamp(0, 1 << 30),
        );
      });
      widget.onChanged?.call(_post);
      showSnack(context, e.friendly, isError: true);
    } finally {
      _busyLike = false;
    }
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(
      ClipboardData(text: 'https://dnkradio.app/post/${_post.id}'),
    );
    if (!mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép liên kết bài viết');
  }

  Future<void> _openMenu() async {
    Haptics.tap();
    final actions = <SheetAction>[
      if (_isMine)
        SheetAction(
          label: 'Xoá bài viết',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onTap: _deletePost,
        ),
      SheetAction(
        label: 'Báo cáo bài viết',
        icon: Icons.flag_outlined,
        onTap: _reportPost,
      ),
      SheetAction(
        label: 'Sao chép liên kết',
        icon: Icons.link_rounded,
        onTap: _copyLink,
      ),
    ];
    await DnkBottomSheet.actions(
      context,
      title: 'Tuỳ chọn bài viết',
      actions: actions,
    );
  }

  Future<void> _deletePost() async {
    final ok = await confirmDialog(
      context,
      title: 'Xoá bài viết?',
      message: 'Bài viết sẽ bị gỡ khỏi bảng tin và không thể khôi phục.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.api.deletePost(_post.id);
      if (!mounted) return;
      widget.onDeleted?.call(_post.id);
      showSnack(context, 'Đã xoá bài viết');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  void _reportPost() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportPage(
          args: ReportArgs(
            targetType: 'post',
            targetId: _post.id,
            targetLabel: 'Bài viết của ${_post.author.displayName}',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final author = _post.author;
    final hasContent = _post.content.trim().isNotEmpty;
    return Container(
      decoration: const BoxDecoration(
        color: DnkColors.ink2,
        border: Border(bottom: BorderSide(color: DnkColors.borderSoft)),
      ),
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PressableScale(
                onTap: widget.onAuthorTap,
                scale: 0.92,
                child: DnkAvatar(
                  imageUrl: context.api.absoluteUrl(author.avatarUrl),
                  initials: author.initials,
                  size: 42,
                  live: author.isLive,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: widget.onAuthorTap,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              author.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: DnkColors.textPrimary,
                              ),
                            ),
                          ),
                          if (author.isAdmin) ...[
                            const SizedBox(width: 5),
                            RoleBadge(role: author.role, fontSize: 8),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            timeAgo(_post.createdAt),
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                          if (_post.mood != 'neutral') ...[
                            const SizedBox(width: 6),
                            MoodChip(mood: _post.mood, compact: true),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.showMenu)
                IconButton(
                  onPressed: _openMenu,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: DnkColors.textTertiary,
                  ),
                ),
            ],
          ),
          if (hasContent)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _post.content,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 14.5,
                  height: 1.52,
                  color: DnkColors.textPrimary,
                ),
              ),
            ),
          if (_post.imageUrls.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _images(context),
            ),
          // v3.9.0: an attached poll renders as part of the post body. The field
          // is additive and optional — a post without a poll renders exactly as
          // it did before this change.
          if (widget.poll != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: PollWidget(
                poll: widget.poll!,
                compact: true,
                onChanged: widget.onPollChanged,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ActionButton(
                      onTap: _toggleLike,
                      child: ScaleTransition(
                        scale: _heartScale,
                        child: Icon(
                          _post.likedByMe
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 22,
                          color: _post.likedByMe
                              ? DnkColors.heart
                              : DnkColors.textSecondary,
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_post.likeCount > 0) {
                          showReactionSheet(
                            context,
                            postId: _post.id,
                            total: _post.likeCount,
                          );
                        } else {
                          _toggleLike();
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: CountUpText(
                          value: _post.likeCount,
                          duration: const Duration(milliseconds: 340),
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _post.likedByMe
                                ? DnkColors.heart
                                : DnkColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 18),
                _ActionButton(
                  onTap: widget.onOpen,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.mode_comment_outlined,
                        size: 21,
                        color: DnkColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      CountUpText(
                        value: _post.commentCount,
                        duration: const Duration(milliseconds: 340),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _ActionButton(
                  onTap: _copyLink,
                  child: const Icon(
                    Icons.share_outlined,
                    size: 20,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _images(BuildContext context) {
    final urls = _post.imageUrls;
    if (urls.length == 1) {
      return GestureDetector(
        onTap: () => showPostImageLightbox(
          context,
          urls: urls,
          initialIndex: 0,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: RemoteImage(url: urls.first),
          ),
        ),
      );
    }
    final height = (MediaQuery.sizeOf(context).width * 0.72).clamp(
      200.0,
      380.0,
    );
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => showPostImageLightbox(
                  context,
                  urls: urls,
                  initialIndex: i,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  child: RemoteImage(url: urls[i]),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 10,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < urls.length; i++)
                      AnimatedContainer(
                        duration: DnkDurations.fast,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        width: i == _page ? 14 : 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(
                          color: i == _page
                              ? DnkColors.goldBright
                              : Colors.white38,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.9,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: child,
      ),
    );
  }
}
