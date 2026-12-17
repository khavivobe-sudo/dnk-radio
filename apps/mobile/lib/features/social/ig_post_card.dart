import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import '../profile/user_profile_page.dart';
import '../settings/report_page.dart';
import '../vip/vip_badge.dart';
import 'comments_sheet.dart';
import 'community_api.dart';
import 'community_models.dart';
import 'feed_super_widgets.dart';
import 'ig_api.dart';
import 'ig_caption.dart';
import 'ig_events.dart';
import 'ig_post_menu.dart';
import 'ig_routes.dart';
import 'poll_widget.dart';
import 'post_detail_page.dart';
import 'repost_sheet.dart';
import 'share_sheet.dart';
import 'social_v390_models.dart';

/// Instagram-grade feed post card:
///
/// * Header: avatar (live ring when broadcasting, tap → profile), displayName,
///   `@username`, optional `đã chỉnh sửa` dot, relative time, `⋯` action menu.
/// * Media: edge-to-edge full-width carousel (1:1 or 4:5) with `1/N` badge,
///   dot indicators, and double-tap animated heart burst + like. Text-only
///   posts render a clean editorial card body.
/// * Action bar: animated Heart (unified reaction `'like'`), Comment bubble
///   (opens [showCommentsSheet]), Share paper-plane (opens [showShareSheet]),
///   and right-aligned Bookmark (optimistic save/unsave).
/// * Bold **"N lượt thích"** line, bold-username caption with 2-line truncation
///   + **"… thêm"** expand, clickable `#hashtag` / `@mention`, and
///   **"Xem tất cả N bình luận"** link.
class IgPostCard extends StatefulWidget {
  const IgPostCard({
    super.key,
    required this.post,
    this.aspectRatio = 1.12,
    this.onOpen,
    this.onAuthorTap,
    this.onChanged,
    this.onDeleted,
    this.showMenu = true,
    this.poll,
    this.onPollChanged,
    this.initialRepostCount = 0,
    this.initialSaveCount = 0,
  });

  final Post post;
  final double aspectRatio;
  final VoidCallback? onOpen;
  final VoidCallback? onAuthorTap;
  final ValueChanged<Post>? onChanged;
  final ValueChanged<String>? onDeleted;
  final bool showMenu;
  final PostPoll? poll;
  final ValueChanged<PostPoll>? onPollChanged;
  final int initialRepostCount;
  final int initialSaveCount;

  @override
  State<IgPostCard> createState() => _IgPostCardState();
}

class _IgPostCardState extends State<IgPostCard> with TickerProviderStateMixin {
  late Post _post = widget.post;
  late final AnimationController _heartBtnCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late final Animation<double> _heartBtnScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.0, end: 1.38)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.38, end: 1.0)
          .chain(CurveTween(curve: Curves.elasticOut)),
      weight: 60,
    ),
  ]).animate(_heartBtnCtrl);

  late final AnimationController _heartOverlayCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );
  late final Animation<double> _overlayScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 0.4, end: 1.18)
          .chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 32,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.18, end: 0.96)
          .chain(CurveTween(curve: Curves.easeInOut)),
      weight: 18,
    ),
    TweenSequenceItem(tween: ConstantTween<double>(0.96), weight: 22),
    TweenSequenceItem(
      tween: Tween<double>(begin: 0.96, end: 1.25)
          .chain(CurveTween(curve: Curves.easeIn)),
      weight: 28,
    ),
  ]).animate(_heartOverlayCtrl);
  late final Animation<double> _overlayOpacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween<double>(begin: 0.0, end: 1.0), weight: 18),
    TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: 52),
    TweenSequenceItem(tween: Tween<double>(begin: 1.0, end: 0.0), weight: 30),
  ]).animate(_heartOverlayCtrl);

  final PageController _pages = PageController();
  int _page = 0;
  bool _captionExpanded = false;
  bool _busyLike = false;
  bool _busySave = false;
  late int _repostCount = widget.initialRepostCount;
  late int _saveCount = widget.initialSaveCount > 0
      ? widget.initialSaveCount
      : (_post.savedByMe ? 1 : 0);
  TapGestureRecognizer? _usernameTap;

  @override
  void didUpdateWidget(covariant IgPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final a = oldWidget.post;
    final b = widget.post;
    if (a.id != b.id ||
        a.content != b.content ||
        a.likedByMe != b.likedByMe ||
        a.likeCount != b.likeCount ||
        a.commentCount != b.commentCount ||
        a.bouquetCount != b.bouquetCount ||
        a.viewerSentBouquet != b.viewerSentBouquet ||
        a.savedByMe != b.savedByMe ||
        a.editedAt != b.editedAt) {
      setState(() {
        _post = b;
        if (a.savedByMe != b.savedByMe) {
          _saveCount = (_saveCount + (b.savedByMe ? 1 : -1)).clamp(0, 1 << 30);
        }
      });
    }
    if (oldWidget.initialRepostCount != widget.initialRepostCount &&
        widget.initialRepostCount > _repostCount) {
      setState(() => _repostCount = widget.initialRepostCount);
    }
    if (oldWidget.initialSaveCount != widget.initialSaveCount &&
        widget.initialSaveCount > _saveCount) {
      setState(() => _saveCount = widget.initialSaveCount);
    }
  }

  @override
  void dispose() {
    _usernameTap?.dispose();
    _heartBtnCtrl.dispose();
    _heartOverlayCtrl.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _openAuthor() {
    if (widget.onAuthorTap != null) {
      widget.onAuthorTap!();
      return;
    }
    if (_post.author.id.isEmpty) return;
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfilePage(userId: _post.author.id),
      ),
    );
  }

  void _openDetail() {
    if (widget.onOpen != null) {
      widget.onOpen!();
      return;
    }
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PostDetailPage(postId: _post.id)),
    );
  }

  Future<void> _setLiked(bool targetLiked) async {
    if (_busyLike) return;
    final previous = _post;
    if (previous.likedByMe == targetLiked) return;
    if (targetLiked) _heartBtnCtrl.forward(from: 0);
    final optimistic = previous.copyWith(
      likedByMe: targetLiked,
      likeCount: (previous.likeCount + (targetLiked ? 1 : -1)).clamp(0, 1 << 30),
    );
    setState(() => _post = optimistic);
    widget.onChanged?.call(optimistic);
    _busyLike = true;
    try {
      final state = targetLiked
          ? await CommunityApi(context.api).react(_post.id, ReactionKind.like)
          : await CommunityApi(context.api).unreact(_post.id);
      if (!mounted) return;
      final synced = _post.copyWith(
        likedByMe: state.mine != null,
        likeCount: state.total,
      );
      setState(() => _post = synced);
      widget.onChanged?.call(synced);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _post = previous);
      widget.onChanged?.call(previous);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _post = previous);
      widget.onChanged?.call(previous);
    } finally {
      _busyLike = false;
    }
  }

  void _openImageLightbox(int index) {
    final urls = _post.imageUrls;
    if (urls.isEmpty) return;
    Haptics.tap();
    final voiceNote = PostVoiceNote.parse(_post.content);
    final cleanCaption = (voiceNote?.cleanText ?? _post.content).trim();
    unawaited(
      showPostImageLightbox(
        context,
        urls: urls,
        initialIndex: index.clamp(0, urls.length - 1),
        authorName: _post.author.displayName.isNotEmpty
            ? _post.author.displayName
            : _post.author.username,
        caption: cleanCaption.isEmpty ? null : cleanCaption,
      ),
    );
  }

  void _openLikers() {
    unawaited(
      showReactionSheet(
        context,
        postId: _post.id,
        total: _post.likeCount,
      ),
    );
  }

  void _onDoubleTapMedia() {
    Haptics.heavy();
    _heartOverlayCtrl.forward(from: 0);
    if (!_post.likedByMe) {
      unawaited(_setLiked(true));
    }
  }

  Future<void> _toggleSave() async {
    if (_busySave) return;
    Haptics.tap();
    final previous = _post;
    final prevSaveCount = _saveCount;
    final nextSaved = !previous.savedByMe;
    final optimistic = previous.copyWith(savedByMe: nextSaved);
    setState(() {
      _post = optimistic;
      _saveCount = (prevSaveCount + (nextSaved ? 1 : -1)).clamp(0, 1 << 30);
    });
    widget.onChanged?.call(optimistic);
    _busySave = true;
    try {
      if (nextSaved) {
        await IgApi(context.api).save(_post.id);
      } else {
        await IgApi(context.api).unsave(_post.id);
      }
      IgEvents.instance.savesChanged();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _post = previous;
        _saveCount = prevSaveCount;
      });
      widget.onChanged?.call(previous);
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _post = previous;
        _saveCount = prevSaveCount;
      });
      widget.onChanged?.call(previous);
    } finally {
      _busySave = false;
    }
  }

  Future<void> _openRepost() async {
    Haptics.tap();
    final authorLabel = _post.author.displayName.isNotEmpty
        ? _post.author.displayName
        : _post.author.username;
    final reposted = await showRepostSheet(
      context,
      postId: _post.id,
      authorName: authorLabel,
    );
    if (!reposted || !mounted) return;
    setState(() => _repostCount += 1);
  }

  void _openReport() {
    Haptics.tap();
    final authorLabel = _post.author.displayName.isNotEmpty
        ? _post.author.displayName
        : _post.author.username;
    unawaited(
      showQuickReportSheet(
        context,
        targetType: 'post',
        targetId: _post.id,
        targetLabel: 'Bài viết của $authorLabel',
      ),
    );
  }

  Future<void> _openComments() async {
    final latest = await showCommentsSheet(
      context,
      postId: _post.id,
      initialCommentCount: _post.commentCount,
      onCommentCountChanged: (nextCount) {
        if (!mounted) return;
        final updated = _post.copyWith(commentCount: nextCount);
        setState(() => _post = updated);
        widget.onChanged?.call(updated);
      },
      onBouquetChanged: (bouquetCount, viewerSent) {
        if (!mounted) return;
        final updated = _post.copyWith(
          bouquetCount: bouquetCount,
          viewerSentBouquet: viewerSent,
        );
        setState(() => _post = updated);
        widget.onChanged?.call(updated);
      },
    );
    if (latest != null && latest != _post.commentCount && mounted) {
      final updated = _post.copyWith(commentCount: latest);
      setState(() => _post = updated);
      widget.onChanged?.call(updated);
    }
  }

  Future<void> _openShare() async {
    await showShareSheet(context, post: _post);
  }

  Future<void> _openMenu() async {
    await showIgPostMenu(
      context,
      post: _post,
      onEdited: (updated) {
        if (!mounted) return;
        setState(() => _post = updated);
        widget.onChanged?.call(updated);
      },
      onDeleted: () {
        if (!mounted) return;
        widget.onDeleted?.call(_post.id);
      },
      onSavedChanged: (saved) {
        if (!mounted) return;
        final updated = _post.copyWith(savedByMe: saved);
        setState(() => _post = updated);
        widget.onChanged?.call(updated);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final author = _post.author;
    final voiceNote = PostVoiceNote.parse(_post.content);
    final cleanCaption = (voiceNote?.cleanText ?? _post.content).trim();
    final hasImages = _post.imageUrls.isNotEmpty;
    final multiImage = _post.imageUrls.length > 1;
    String? myId;
    try {
      myId = context.select<AuthState, String?>((a) => a.user?.id);
    } catch (_) {
      myId = null;
    }
    final isOwn = myId != null && myId.isNotEmpty && myId == author.id;

    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DnkColors.surface.withValues(alpha: 0.96),
              DnkColors.surface2.withValues(alpha: 0.78),
            ],
          ),
          border: Border.all(
            color: author.vipTier >= 8
                ? DnkColors.gold.withValues(alpha: 0.38)
                : DnkColors.borderSoft.withValues(alpha: 0.62),
            width: 0.85,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---------------------------------------------------------- Header
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 6, 8),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _openAuthor,
                    child: VipAvatarRing(
                      level: author.vipTier,
                      child: DnkAvatar(
                        imageUrl: context.api.absoluteUrl(author.avatarUrl),
                        initials: author.initials,
                        size: 34,
                        live: author.isLive,
                        borderColor: author.isLive
                            ? DnkColors.live
                            : DnkColors.gold.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: _openAuthor,
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  author.displayName.isNotEmpty
                                      ? author.displayName
                                      : author.username,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: DnkColors.textPrimary,
                                  ),
                                ),
                              ),
                              if (author.vipTier > 0) ...[
                                const SizedBox(width: 6),
                                VipBadge(level: author.vipTier, compact: true),
                              ],
                              if (_post.isFollowersOnly) ...[
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.lock_outline_rounded,
                                  size: 12,
                                  color: DnkColors.gold,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '@${author.username}'
                            '${_post.isEdited ? ' · đã chỉnh sửa' : ''}'
                            ' · ${timeAgo(_post.createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!isOwn)
                  IconButton(
                    key: ValueKey<String>('ig-report-btn-${_post.id}'),
                    tooltip: 'Báo cáo bài viết',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    padding: EdgeInsets.zero,
                    onPressed: _openReport,
                    icon: Icon(
                      Icons.flag_outlined,
                      size: 18,
                      color: DnkColors.textTertiary.withValues(alpha: 0.9),
                    ),
                  ),
                if (widget.showMenu)
                  IconButton(
                    tooltip: 'Tuỳ chọn',
                    onPressed: _openMenu,
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 21,
                      color: DnkColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),

          // --------------------------------------------- Media / Editorial
          if (hasImages)
            _buildMediaCarousel(context)
          else
            _buildEditorialBody(context, cleanCaption, voiceNote),

          if (hasImages && voiceNote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: PostVoicePlayerCard(
                voice: voiceNote,
                resolvedUrl: context.api.absoluteUrl(voiceNote.url),
              ),
            ),

          if (widget.poll != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: PollWidget(
                poll: widget.poll!,
                compact: true,
                onChanged: widget.onPollChanged,
              ),
            ),

          // ------------------------------------------------------ Action bar
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(
                  children: [
                    // Like
                    _IgIconTap(
                      tooltip: _post.likedByMe ? 'Bỏ thích' : 'Thích',
                      onTap: () {
                        Haptics.tap();
                        unawaited(_setLiked(!_post.likedByMe));
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ScaleTransition(
                            scale: _heartBtnScale,
                            child: Icon(
                              _post.likedByMe
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 24,
                              color: _post.likedByMe
                                  ? DnkColors.heart
                                  : DnkColors.textPrimary,
                            ),
                          ),
                          if (_post.likeCount > 0) ...[
                            const SizedBox(width: 3),
                            Text(
                              formatCount(_post.likeCount),
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _post.likedByMe
                                    ? DnkColors.heart
                                    : DnkColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Comment
                    _IgIconTap(
                      tooltip: 'Bình luận',
                      onTap: _openComments,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.mode_comment_outlined,
                            size: 22,
                            color: DnkColors.textPrimary,
                          ),
                          if (_post.commentCount > 0) ...[
                            const SizedBox(width: 3),
                            Text(
                              formatCount(_post.commentCount),
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Repost / Quote
                    _IgIconTap(
                      tooltip: 'Đăng lại / Trích dẫn',
                      onTap: _openRepost,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.repeat_rounded,
                            size: 21,
                            color: _repostCount > 0
                                ? DnkColors.jade
                                : DnkColors.textPrimary,
                          ),
                          if (_repostCount > 0) ...[
                            const SizedBox(width: 3),
                            Text(
                              formatCount(_repostCount),
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.jade,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Share
                    _IgIconTap(
                      tooltip: 'Chia sẻ',
                      onTap: _openShare,
                      child: const Icon(
                        Icons.send_outlined,
                        size: 21,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    // v8.0.0 — Compact TikTok-style Bouquet Tip shortcut (opens comments & bouquet tip)
                    _IgIconTap(
                      tooltip: _post.viewerSentBouquet
                          ? 'Đã tặng Bóa Hoa Tri Ân'
                          : 'Tặng 1 Bóa Hoa Tri Ân (1 💎) trong bình luận',
                      onTap: _openComments,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.local_florist_rounded,
                            size: 20,
                            color: _post.viewerSentBouquet || _post.bouquetCount > 0
                                ? const Color(0xFFFF7AA2)
                                : DnkColors.textPrimary,
                          ),
                          if (_post.bouquetCount > 0) ...[
                            const SizedBox(width: 3),
                            Text(
                              '${_post.bouquetCount}',
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFFF9DB9),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Spacer(),
                    // Bookmark / Save with counter
                    _IgIconTap(
                      tooltip: _post.savedByMe ? 'Bỏ lưu' : 'Lưu bài viết',
                      onTap: _toggleSave,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _post.savedByMe
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            size: 23,
                            color: _post.savedByMe
                                ? DnkColors.goldBright
                                : DnkColors.textPrimary,
                          ),
                          if (_saveCount > 0) ...[
                            const SizedBox(width: 2.5),
                            Text(
                              formatCount(_saveCount),
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _post.savedByMe
                                    ? DnkColors.goldBright
                                    : DnkColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (multiImage) _buildDots(),
              ],
            ),
          ),

          // ---------------------------------------------------- Likes line
          if (_post.likeCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
              child: GestureDetector(
                key: ValueKey<String>('ig-likes-tap-${_post.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: _openLikers,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.favorite_rounded,
                        size: 13.5,
                        color: DnkColors.heart,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${formatCount(_post.likeCount)} lượt thích',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        '· Xem ai đã thích',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.goldBright,
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: DnkColors.goldBright,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // ------------------------------------------------------- Caption
          if (hasImages && cleanCaption.isNotEmpty)
            _buildCaptionBlock(context, cleanCaption),

          // ------------------------------------------------- Comments link
          if (_post.commentCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
              child: GestureDetector(
                onTap: _openComments,
                child: Text(
                  'Xem tất cả ${_post.commentCount} bình luận',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
            ),

          const SizedBox(height: 12),
        ],
      ),
      ),
    );
  }

  Widget _buildMediaCarousel(BuildContext context) {
    final urls = _post.imageUrls;
    return AspectRatio(
      aspectRatio: widget.aspectRatio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Keep media tap/double-tap as a sibling beneath the 'Xem ảnh' pill so
          // tapping 'Xem ảnh' never enters DoubleTapGestureRecognizer's 300ms arena.
          GestureDetector(
            key: ValueKey<String>('ig-media-tap-${_post.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _openImageLightbox(_page),
            onDoubleTap: _onDoubleTapMedia,
            child: urls.length == 1
                ? RemoteImage(
                    url: urls.first,
                    fit: BoxFit.cover,
                    fallbackIcon: Icons.auto_awesome_rounded,
                  )
                : PageView.builder(
                    controller: _pages,
                    itemCount: urls.length,
                    onPageChanged: (index) => setState(() => _page = index),
                    itemBuilder: (_, index) => RemoteImage(
                      url: urls[index],
                      fit: BoxFit.cover,
                      fallbackIcon: Icons.auto_awesome_rounded,
                    ),
                  ),
          ),
          if (urls.length > 1)
            Positioned(
              top: 10,
              right: 10,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_page + 1}/${urls.length}',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: 10,
            bottom: 10,
            child: GestureDetector(
              key: ValueKey<String>('ig-view-photo-btn-${_post.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _openImageLightbox(_page),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.24),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.open_in_full_rounded, size: 11.5, color: Colors.white),
                    SizedBox(width: 3.5),
                    Text(
                      'Xem ảnh',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9.8,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _buildHeartOverlay(),
        ],
      ),
    );
  }

  Widget _buildEditorialBody(
    BuildContext context,
    String text,
    PostVoiceNote? voiceNote,
  ) {
    return GestureDetector(
      onTap: _openDetail,
      onDoubleTap: _onDoubleTapMedia,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14),
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF241B31), Color(0xFF171221), Color(0xFF110D19)],
          ),
          border: Border.all(
            color: DnkColors.gold.withValues(alpha: 0.22),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (text.isNotEmpty)
                  IgCaption(
                    text: text,
                    maxLines: _captionExpanded ? null : 6,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      height: 1.6,
                      color: Color(0xFFF6EFE2),
                    ),
                    onHashtag: (tag) => openHashtag(context, tag),
                    onMention: (username) => openMention(context, username),
                  ),
                if (voiceNote != null) ...[
                  if (text.isNotEmpty) const SizedBox(height: 12),
                  PostVoicePlayerCard(
                    voice: voiceNote,
                    resolvedUrl: context.api.absoluteUrl(voiceNote.url),
                  ),
                ],
                if (text.length > 180 && !_captionExpanded)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: GestureDetector(
                      onTap: () => setState(() => _captionExpanded = true),
                      child: const Text(
                        '… thêm',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            _buildHeartOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeartOverlay() {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _heartOverlayCtrl,
        builder: (context, _) {
          if (_heartOverlayCtrl.isDismissed) return const SizedBox.shrink();
          return Center(
            child: Opacity(
              opacity: _overlayOpacity.value.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: _overlayScale.value,
                child: const Icon(
                  Icons.favorite_rounded,
                  key: ValueKey<String>('ig-double-tap-heart'),
                  size: 88,
                  color: Colors.white,
                  shadows: [
                    Shadow(color: Color(0xAAFF4D79), blurRadius: 24),
                    Shadow(color: Color(0x88000000), blurRadius: 12),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDots() {
    final count = _post.imageUrls.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.symmetric(horizontal: 2.5),
            width: i == _page ? 7 : 5,
            height: i == _page ? 7 : 5,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i == _page
                  ? DnkColors.goldBright
                  : DnkColors.textTertiary.withValues(alpha: 0.45),
            ),
          ),
      ],
    );
  }

  Widget _buildCaptionBlock(BuildContext context, String caption) {
    final handle = _post.author.username.isNotEmpty
        ? _post.author.username
        : _post.author.displayName;
    final usernameTap = _usernameTap ??= TapGestureRecognizer()
      ..onTap = _openAuthor;

    final longCaption = caption.length > 90 || caption.contains('\n');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IgCaption(
            text: caption,
            maxLines: _captionExpanded ? null : 2,
            leadingSpans: [
              TextSpan(
                text: '$handle ',
                recognizer: usernameTap,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
            ],
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 13.5,
              height: 1.48,
              color: DnkColors.textPrimary,
            ),
            onHashtag: (tag) => openHashtag(context, tag),
            onMention: (username) => openMention(context, username),
          ),
          if (longCaption && !_captionExpanded)
            GestureDetector(
              onTap: () {
                Haptics.tap();
                setState(() => _captionExpanded = true);
              },
              child: const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text(
                  '… thêm',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _IgIconTap extends StatelessWidget {
  const _IgIconTap({
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PressableScale(
        onTap: onTap,
        scale: 0.88,
        haptic: false,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: child,
        ),
      ),
    );
  }
}
