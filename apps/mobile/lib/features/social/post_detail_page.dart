import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/skeletons.dart';
import '../chat/dm_entry.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../profile/user_profile_page.dart';
import '../settings/report_page.dart';
import '../vip/vip_badge.dart';
import 'comments_sheet.dart';
import 'community_api.dart';
import 'community_models.dart';
import 'decree147_gate.dart';
import 'feed_super_widgets.dart';
import 'ig_api.dart';
import 'ig_caption.dart';
import 'ig_events.dart';
import 'ig_models.dart';
import 'ig_post_menu.dart';
import 'ig_routes.dart';
import 'poll_widget.dart';
import 'reaction_bar.dart';
import 'repost_sheet.dart';
import 'share_sheet.dart';
import 'social_v390_models.dart';
import 'stream_scene.dart';

/// “Lá thư trên giấy dó” — the post reading page.
///
/// A warm paper sheet with ink typography, hand-drawn comment separators and a
/// floating reply bar. Every action is real: like/unlike, comment, delete own
/// comment, report/delete the post, author navigation.
class PostDetailPage extends StatefulWidget {
  const PostDetailPage({super.key, required this.postId});

  final String postId;

  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _composerFocus = FocusNode();

  late final AnimationController _doubleTapHeart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final Animation<double> _heartScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 0.45, end: 1.2)
          .chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 35,
    ),
    TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: 35),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.0, end: 1.25)
          .chain(CurveTween(curve: Curves.easeIn)),
      weight: 30,
    ),
  ]).animate(_doubleTapHeart);
  late final Animation<double> _heartOpacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween<double>(begin: 0, end: 1), weight: 20),
    TweenSequenceItem(tween: ConstantTween<double>(1), weight: 50),
    TweenSequenceItem(tween: Tween<double>(begin: 1, end: 0), weight: 30),
  ]).animate(_doubleTapHeart);

  Post? _post;
  List<IgComment> _comments = const [];
  IgComment? _replyTarget;
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _sending = false;
  Object? _error;

  /// Six-emoji reaction state, hydrated once per visit and kept in sync.
  ReactionState _reaction = ReactionState.empty;

  /// v3.9.0: the poll attached to this post (null = no poll).
  PostPoll? _poll;
  int _repostCount = 0;
  int _saveCount = 0;

  /// Comment ids whose reply thread is collapsed by the reader.
  final Set<String> _collapsedThreads = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _doubleTapHeart.dispose();
    _input.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final (loadedPost, page) = await (
        context.api.post(widget.postId),
        IgApi(context.api).comments(widget.postId, limit: 30),
      ).wait;
      if (!mounted) return;
      setState(() {
        _post = loadedPost;
        _saveCount = _saveCount > 0 ? _saveCount : (loadedPost.savedByMe ? 1 : 0);
        _comments = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        _loading = false;
        _error = null;
      });
      unawaited(_loadReactions());
      unawaited(_loadPostExtras());
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _loadMoreComments() async {
    if (_loadingMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await IgApi(context.api)
          .comments(widget.postId, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _comments = [..._comments, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(context, 'Không tải thêm được bình luận.', isError: true);
    }
  }

  /// Hydrates the six-emoji reaction state for this post (once per visit).
  Future<void> _loadReactions() async {
    try {
      final state = await CommunityApi(context.api).reactions(widget.postId);
      if (!mounted) return;
      setState(() => _reaction = state);
    } catch (_) {
      // The bar starts empty; the first tap still works (optimistic + server).
    }
  }

  /// v3.9.0: hydrate the poll, repostCount, and saveCount from raw post DTO.
  Future<void> _loadPostExtras() async {
    try {
      final raw = await context.api.raw('GET', '/api/v1/posts/${widget.postId}');
      final dto = raw['post'] is Map
          ? (raw['post'] as Map).map((k, v) => MapEntry('$k', v))
          : raw;
      final poll = PostPoll.tryParse(dto['poll'], fallbackPostId: widget.postId);
      final reposts = (dto['repostCount'] as num?)?.toInt();
      final saves = (dto['saveCount'] as num?)?.toInt();
      if (!mounted) return;
      setState(() {
        if (poll != null) _poll = poll;
        if (reposts != null && reposts > _repostCount) _repostCount = reposts;
        if (saves != null && saves > _saveCount) _saveCount = saves;
      });
    } catch (_) {
      // Additive feature: never surface an error for missing metadata.
    }
  }

  Future<void> _openRepost() async {
    final post = _post;
    if (post == null) return;
    Haptics.tap();
    final reposted = await showRepostSheet(
      context,
      postId: post.id,
      authorName: post.author.displayName,
    );
    if (!reposted || !mounted) return;
    setState(() => _repostCount += 1);
  }

  /// Called by [ReactionBar] with the predicted state, then the server state.
  void _onReactionChanged(ReactionState state) {
    setState(() {
      _reaction = state;
      // A reaction is the new "like": keep the legacy counters truthful so the
      // rest of the page (and the feed behind it) stays consistent.
      _post = _post?.copyWith(
        likedByMe: state.mine != null,
        likeCount: state.total,
      );
    });
  }

  Future<void> _share() async {
    final post = _post;
    if (post == null) return;
    final count = await showShareSheet(context, post: post);
    if (count == null || !mounted) return;
    showSnack(context, 'Đã chia sẻ bài viết');
  }

  Future<void> _toggleThread(String commentId) async {
    Haptics.tap();
    setState(() {
      if (_collapsedThreads.contains(commentId)) {
        _collapsedThreads.remove(commentId);
      } else {
        _collapsedThreads.add(commentId);
      }
    });
  }

  Future<void> _sendComment() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final replyTo = _replyTarget;
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    try {
      final comment = await IgApi(context.api)
          .createComment(widget.postId, text, parentId: replyTo?.id);
      if (!mounted) return;
      if (comment == null) throw StateError('empty comment');
      Haptics.tap();
      setState(() {
        if (replyTo == null) {
          _comments = [..._comments, comment];
        } else {
          _comments = [
            for (final item in _comments)
              if (item.id == replyTo.id)
                item.copyWith(replies: [...item.replies, comment])
              else
                item,
          ];
        }
        _post = _post?.copyWith(commentCount: (_post?.commentCount ?? 0) + 1);
        _sending = false;
        _replyTarget = null;
      });
      IgEvents.instance.commentsChanged();
      _input.clear();
      if (_scroll.hasClients) {
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      if (await handleDecree147Error(context, error)) return;
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(context, 'Không gửi được lời nhắn.', isError: true);
    }
  }

  Future<void> _deleteComment(IgComment comment) async {
    final ok = await confirmDialog(
      context,
      title: 'Xoá lời nhắn?',
      message: 'Lời nhắn sẽ được gỡ khỏi trang giấy này.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await IgApi(context.api).deleteComment(comment.id);
      if (!mounted) return;
      setState(() {
        _comments = _comments
            .where((item) => item.id != comment.id)
            .map(
              (item) => item.copyWith(
                replies: item.replies
                    .where((reply) => reply.id != comment.id)
                    .toList(),
              ),
            )
            .toList();
        final count = (_post?.commentCount ?? 1) - (1 + comment.replies.length);
        _post = _post?.copyWith(commentCount: count < 0 ? 0 : count);
      });
      IgEvents.instance.commentsChanged();
      showSnack(context, 'Đã xoá lời nhắn');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  /// Optimistically flips a comment heart, then reconciles with the server.
  Future<void> _toggleCommentLike(IgComment comment) async {
    final liked = !comment.likedByMe;
    _setCommentLike(comment.id, liked: liked);
    try {
      final result = liked
          ? await IgApi(context.api).likeComment(comment.id)
          : await IgApi(context.api).unlikeComment(comment.id);
      if (!mounted) return;
      _setCommentLike(comment.id, liked: result.liked, count: result.likeCount);
    } on ApiException catch (error) {
      if (!mounted) return;
      _setCommentLike(comment.id, liked: !liked);
      showSnack(context, error.friendly, isError: true);
    }
  }

  void _setCommentLike(String commentId, {required bool liked, int? count}) {
    if (!mounted) return;
    IgComment update(IgComment item) {
      if (item.id == commentId) {
        final next =
            count ?? (item.likeCount + (liked ? 1 : -1)).clamp(0, 1 << 30);
        return item.copyWith(likedByMe: liked, likeCount: next);
      }
      return item.copyWith(
        replies: item.replies.map((reply) => update(reply)).toList(),
      );
    }

    setState(() {
      _comments = _comments.map(update).toList();
    });
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(
      ClipboardData(text: 'https://dnkradio.app/post/${widget.postId}'),
    );
    if (!mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép liên kết bài viết');
  }

  Future<void> _openMenu() async {
    Haptics.tap();
    final me = context.read<AuthState>().user;
    final post = _post;
    final own = post != null && me != null && post.author.id == me.id;
    final saved = post?.savedByMe ?? false;
    final actions = <SheetAction>[
      if (own)
        SheetAction(
          label: 'Chỉnh sửa bài viết',
          icon: Icons.edit_outlined,
          onTap: _editPost,
        ),
      if (post != null)
        SheetAction(
          label: saved ? 'Bỏ lưu bài viết' : 'Lưu bài viết',
          icon: saved
              ? Icons.bookmark_remove_outlined
              : Icons.bookmark_add_outlined,
          onTap: _toggleSave,
        ),
      if (own)
        SheetAction(
          label: 'Lưu trữ bài viết',
          icon: Icons.inventory_2_outlined,
          onTap: _archivePost,
        ),
      if (own)
        SheetAction(
          label: 'Xoá bài viết',
          icon: Icons.delete_outline_rounded,
          danger: true,
          onTap: _deletePost,
        ),
      if (post != null && !own)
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

  Future<void> _editPost() async {
    final post = _post;
    if (post == null) return;
    final updated = await showEditPostDialog(
      context,
      postId: post.id,
      initialText: post.content,
    );
    if (updated != null && mounted) {
      setState(() => _post = updated);
    }
  }

  Future<void> _doubleTapLike() async {
    final post = _post;
    if (post == null) return;
    Haptics.heavy();
    _doubleTapHeart.forward(from: 0);
    if (_reaction.mine != null) return;
    final optimistic = _reaction.withReaction(ReactionKind.like);
    _onReactionChanged(optimistic);
    try {
      final server = await CommunityApi(
        context.api,
      ).react(post.id, ReactionKind.like);
      if (mounted) _onReactionChanged(server);
    } catch (_) {
      // Best-effort; keep optimistic state.
    }
  }

  Future<void> _openCommentsSheet() async {
    final post = _post;
    if (post == null) return;
    final updated = await showCommentsSheet(
      context,
      postId: post.id,
      initialCommentCount: post.commentCount,
      onCommentCountChanged: (count) {
        if (!mounted) return;
        setState(() => _post = _post?.copyWith(commentCount: count));
      },
      onBouquetChanged: (bouquetCount, viewerSent) {
        if (!mounted) return;
        setState(
          () => _post = _post?.copyWith(
            bouquetCount: bouquetCount,
            viewerSentBouquet: viewerSent,
          ),
        );
      },
    );
    if (!mounted) return;
    if (updated != null && updated != _post?.commentCount) {
      setState(() => _post = _post?.copyWith(commentCount: updated));
    }
    unawaited(_load(silent: true));
  }

  Future<void> _deletePost() async {
    final ok = await confirmDialog(
      context,
      title: 'Gỡ tờ giấy này?',
      message: 'Bài viết sẽ trôi khỏi dòng và không thể khôi phục.',
      confirmLabel: 'Gỡ',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.api.deletePost(widget.postId);
      if (!mounted) return;
      showSnack(context, 'Đã gỡ bài viết');
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> _toggleSave() async {
    final post = _post;
    if (post == null) return;
    final wasSaved = post.savedByMe;
    final prevCount = _saveCount;
    final api = context.api;
    setState(() {
      _post = post.copyWith(savedByMe: !wasSaved);
      _saveCount = (prevCount + (wasSaved ? -1 : 1)).clamp(0, 1 << 30);
    });
    try {
      if (wasSaved) {
        await IgApi(api).unsave(post.id);
      } else {
        await IgApi(api).save(post.id);
      }
      IgEvents.instance.savesChanged();
      if (!mounted) return;
      showSnack(context, wasSaved ? 'Đã bỏ lưu bài viết' : 'Đã lưu bài viết');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _post = post;
        _saveCount = prevCount;
      });
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> _archivePost() async {
    final post = _post;
    if (post == null) return;
    final ok = await confirmDialog(
      context,
      title: 'Lưu trữ bài viết?',
      message: 'Tờ giấy sẽ rời dòng trôi nhưng vẫn nằm trong mục Lưu trữ.',
      confirmLabel: 'Lưu trữ',
    );
    if (!ok || !mounted) return;
    try {
      await IgApi(context.api).archive(post.id);
      IgEvents.instance.archiveChanged();
      if (!mounted) return;
      showSnack(context, 'Đã đưa bài viết vào Lưu trữ');
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  void _reportPost() {
    final post = _post;
    if (post == null) return;
    unawaited(
      showQuickReportSheet(
        context,
        targetType: 'post',
        targetId: post.id,
        targetLabel: 'Bài viết của ${post.author.displayName}',
      ),
    );
  }

  void _openAuthor(String userId) {
    if (userId.isEmpty) return;
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => UserProfilePage(userId: userId)),
    );
  }

  bool _canDelete(IgComment comment) {
    final me = context.read<AuthState>().user;
    if (me == null) return false;
    return me.id == comment.author.id;
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final replyLift = viewInsets > 0 ? viewInsets + 8 : safeBottom + 10;

    return Scaffold(
      backgroundColor: StreamPalette.night0,
      appBar: AppBar(
        backgroundColor: StreamPalette.night0,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
            color: StreamPalette.paperEdge,
          ),
        ),
        title: Text(
          'Lá thư',
          style: InkType.serif(16, color: StreamPalette.paperEdge),
        ),
        actions: [
          if (_post != null &&
              _post!.author.id != context.read<AuthState>().user?.id)
            IconButton(
              tooltip: 'Báo cáo bài viết',
              onPressed: _reportPost,
              icon: const Icon(
                Icons.flag_outlined,
                size: 20,
                color: StreamPalette.paperEdge,
              ),
            ),
          IconButton(
            onPressed: _openMenu,
            icon: const Icon(
              Icons.more_horiz_rounded,
              size: 22,
              color: StreamPalette.paperEdge,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading
          ? const _PaperSkeleton()
          : _error != null
          ? ErrorPane(error: _error!, onRetry: _load)
          : Stack(
              children: [
                Positioned.fill(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: EdgeInsets.fromLTRB(10, 0, 10, 24 + replyLift),
                    child: _sheet(context),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: replyLift,
                  child: _replyBar(context),
                ),
              ],
            ),
    );
  }

  Widget _sheet(BuildContext context) {
    final post = _post;
    if (post == null) return const SizedBox.shrink();
    final author = post.author;
    final voiceNote = PostVoiceNote.parse(post.content);
    final cleanContent = (voiceNote?.cleanText ?? post.content).trim();
    return PaperSurface(
      seed: post.id.hashCode,
      glow: 0.18,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 26),
      radius: BorderRadius.circular(22),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: (MediaQuery.sizeOf(context).height - 220).clamp(
            420.0,
            1200.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DnkAvatar(
                  imageUrl: context.api.absoluteUrl(author.avatarUrl),
                  initials: author.initials,
                  size: 44,
                  live: author.isLive,
                  borderColor: StreamPalette.inkFaint,
                  onTap: () => _openAuthor(author.id),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _openAuthor(author.id),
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
                                style: InkType.serif(17),
                              ),
                            ),
                            if (author.vipTier > 0) ...[
                              const SizedBox(width: 6),
                              VipBadge(level: author.vipTier, compact: true),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '@${author.username}'
                          '${post.isEdited ? ' · đã chỉnh sửa' : ''}'
                          ' · ${timeAgo(post.createdAt)}',
                          style: InkType.caption,
                        ),
                      ],
                    ),
                  ),
                ),
                if (post.mood != 'neutral') _moodStamp(post.mood),
                if (author.id != (context.read<AuthState>().user?.id ?? ''))
                  GestureDetector(
                    onTap: () => openDmWithUser(
                      context,
                      userId: author.id,
                      displayName: author.displayName,
                    ),
                    child: const Padding(
                      padding: EdgeInsets.only(left: 8, top: 3),
                      child: Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 19,
                        color: StreamPalette.inkSoft,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (cleanContent.isNotEmpty)
              GestureDetector(
                onDoubleTap: _doubleTapLike,
                child: IgCaption(
                  text: cleanContent,
                  style: InkType.body.copyWith(fontSize: 15.5, height: 1.75),
                  hashtagStyle: InkType.body.copyWith(
                    fontSize: 15.5,
                    height: 1.75,
                    color: DnkColors.copper,
                    fontWeight: FontWeight.w700,
                  ),
                  mentionStyle: InkType.body.copyWith(
                    fontSize: 15.5,
                    height: 1.75,
                    color: DnkColors.copper,
                    fontWeight: FontWeight.w600,
                  ),
                  onHashtag: (tag) => openHashtag(context, tag),
                  onMention: (username) => openMention(context, username),
                ),
              ),
            if (voiceNote != null) ...[
              const SizedBox(height: 12),
              PostVoicePlayerCard(
                voice: voiceNote,
                resolvedUrl: context.api.absoluteUrl(voiceNote.url),
              ),
            ],
            if (post.imageUrls.isNotEmpty) ...[
              const SizedBox(height: 16),
              _paperImages(context, post),
            ],
            // v3.9.0: the poll, when this post carries one. Rendered above the
            // divider so it reads as part of the post body rather than as an
            // action bar item.
            if (_poll != null) ...[
              const SizedBox(height: 16),
              PollWidget(
                poll: _poll!,
                onChanged: (next) => setState(() => _poll = next),
              ),
            ],
            const SizedBox(height: 18),
            _inkDivider(),
            const SizedBox(height: 10),
            // ---- reactions + actions
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                ReactionBar(
                  postId: widget.postId,
                  state: _reaction,
                  onChanged: _onReactionChanged,
                  onOpenReactions: () => showReactionSheet(
                    context,
                    postId: widget.postId,
                    total: _reaction.total,
                  ),
                ),
                _InkMeta(
                  icon: Icons.mode_comment_outlined,
                  label: formatCount(post.commentCount),
                  onTap: _openCommentsSheet,
                ),
                _InkMeta(
                  icon: Icons.repeat_rounded,
                  label: _repostCount > 0 ? formatCount(_repostCount) : 'Đăng lại',
                  onTap: _openRepost,
                ),
                _InkMeta(
                  icon: post.viewerSentBouquet
                      ? Icons.local_florist_rounded
                      : Icons.local_florist_outlined,
                  label: post.bouquetCount > 0
                      ? '${post.bouquetCount}'
                      : 'Tặng hoa',
                  onTap: _openCommentsSheet,
                ),
                _InkMeta(
                  icon: post.savedByMe
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  label: _saveCount > 0
                      ? formatCount(_saveCount)
                      : (post.savedByMe ? 'Đã lưu' : 'Lưu'),
                  onTap: _toggleSave,
                ),
                _InkMeta(
                  icon: Icons.ios_share_rounded,
                  label: 'Chia sẻ',
                  onTap: _share,
                ),
              ],
            ),
            if (_reaction.total > 0) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => showReactionSheet(
                  context,
                  postId: widget.postId,
                  total: _reaction.total,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.favorite_rounded,
                      size: 13,
                      color: Color(0xFFB8425A),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${formatCount(_reaction.total)} lượt cảm xúc · Xem ai đã thích',
                      style: InkType.caption.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: StreamPalette.inkSoft,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: StreamPalette.inkSoft,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            // ---- per-emoji breakdown (only when someone actually reacted)
            if (_reaction.hasAny) _ReactionBreakdown(state: _reaction),
            const SizedBox(height: 12),
            _inkDivider(),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('Lời nhắn', style: InkType.serif(18)),
                const SizedBox(width: 8),
                Text(
                  '· ${formatCount(post.commentCount)}',
                  style: InkType.caption,
                ),
                const Spacer(),
                InkSeal(label: 'GIẤY DÓ'),
              ],
            ),
            const SizedBox(height: 6),
            if (_comments.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Column(
                  children: [
                    Text(
                      'Trang giấy còn trống…',
                      style: InkType.serif(17, color: StreamPalette.inkSoft),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Hãy là người đầu tiên viết đôi dòng cho tác giả.',
                      textAlign: TextAlign.center,
                      style: InkType.body.copyWith(
                        fontSize: 12.5,
                        color: StreamPalette.inkFaint,
                      ),
                    ),
                    const SizedBox(height: 14),
                    PressableScale(
                      onTap: () {
                        Haptics.tap();
                        _composerFocus.requestFocus();
                      },
                      scale: 0.95,
                      haptic: false,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: StreamPalette.ink.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          'Viết lời nhắn',
                          style: InkType.body.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              ..._comments.asMap().entries.map((entry) {
                final comment = entry.value;
                return FadeSlideIn(
                  key: ValueKey<String>('ink-${comment.id}'),
                  index: entry.key % 8,
                  child: _InkComment(
                    comment: comment,
                    canDeleteOf: _canDelete,
                    onAuthorTap: (item) => _openAuthor(item.author.id),
                    onDelete: _deleteComment,
                    onLike: _toggleCommentLike,
                    onReply: (item) {
                      Haptics.tap();
                      setState(() => _replyTarget = item);
                      _composerFocus.requestFocus();
                    },
                    collapsed: _collapsedThreads.contains(comment.id),
                    onToggleThread: () => _toggleThread(comment.id),
                  ),
                );
              }),
            if (_hasMore)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: _loadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: StreamPalette.inkFaint,
                          ),
                        )
                      : TextButton(
                          onPressed: _loadMoreComments,
                          style: TextButton.styleFrom(
                            foregroundColor: StreamPalette.ink,
                          ),
                          child: const Text('Xem thêm lời nhắn'),
                        ),
                ),
              ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                '— hết trang giấy —',
                style: InkType.caption.copyWith(fontSize: 9.5),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'D N K   R A D I O',
                style: InkType.caption.copyWith(
                  fontSize: 8,
                  letterSpacing: 2.2,
                  color: StreamPalette.paperEdge.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paperImages(BuildContext context, Post post) {
    final urls = post.imageUrls;
    return GestureDetector(
      onDoubleTap: _doubleTapLike,
      child: SizedBox(
        height: 244,
        child: Stack(
          alignment: Alignment.center,
          children: [
            PageView.builder(
              itemCount: urls.length,
              itemBuilder: (context, index) => GestureDetector(
                onTap: () => showPostImageLightbox(
                  context,
                  urls: urls,
                  initialIndex: index,
                  authorName: post.author.displayName,
                  caption: post.content,
                ),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: KenBurnsImage(
                    url: context.api.absoluteUrl(urls[index]),
                    height: 244,
                    radius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _doubleTapHeart,
                builder: (context, _) {
                  if (_doubleTapHeart.isDismissed) {
                    return const SizedBox.shrink();
                  }
                  return Opacity(
                    opacity: _heartOpacity.value.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: _heartScale.value,
                      child: const Icon(
                        Icons.favorite_rounded,
                        size: 80,
                        color: Colors.white,
                        shadows: [
                          Shadow(color: Color(0xAAFF4D79), blurRadius: 20),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inkDivider() {
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            StreamPalette.paperEdge.withValues(alpha: 0),
            StreamPalette.ink.withValues(alpha: 0.22),
            StreamPalette.paperEdge.withValues(alpha: 0),
          ],
        ),
      ),
    );
  }

  Widget _moodStamp(String mood) {
    final labels = <String, String>{
      'happy': 'VUI',
      'sad': 'BUỒN',
      'chill': 'CHILL',
      'love': 'THƯƠNG',
      'angry': 'GIẬN',
      'neutral': 'AN',
    };
    return InkSeal(label: labels[mood] ?? 'AN');
  }

  Widget _replyBar(BuildContext context) {
    final target = _replyTarget;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (target != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: StreamPalette.ink.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: StreamPalette.firefly.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.reply_rounded,
                    size: 13,
                    color: StreamPalette.firefly.withValues(alpha: 0.9),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Đang trả lời ${target.author.displayName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: InkType.caption.copyWith(
                        fontSize: 10.5,
                        color: StreamPalette.paperEdge,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => setState(() => _replyTarget = null),
                    behavior: HitTestBehavior.opaque,
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: StreamPalette.paperEdge.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: StreamPalette.ink,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: StreamPalette.paperEdge.withValues(alpha: 0.55),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: StreamPalette.firefly.withValues(alpha: 0.10),
                blurRadius: 24,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            children: [
              const SizedBox(width: 6),
              Icon(
                Icons.edit_rounded,
                size: 16,
                color: StreamPalette.paperEdge.withValues(alpha: 0.9),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _input,
                  focusNode: _composerFocus,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendComment(),
                  minLines: 1,
                  maxLines: 3,
                  maxLength: 500,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13.5,
                    color: StreamPalette.paper,
                  ),
                  cursorColor: StreamPalette.firefly,
                  decoration: InputDecoration(
                    hintText: 'Viết đôi dòng trên giấy…',
                    hintStyle: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                      color: StreamPalette.paperEdge.withValues(alpha: 0.65),
                    ),
                    counterText: '',
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              PressableScale(
                onTap: _sending ? null : _sendComment,
                scale: 0.88,
                haptic: false,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: DnkColors.goldGradient,
                  ),
                  child: _sending
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              DnkColors.textOnGold,
                            ),
                          ),
                        )
                      : const Icon(
                          Icons.send_rounded,
                          size: 17,
                          color: DnkColors.textOnGold,
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// ink pieces
// ============================================================================

class _InkMeta extends StatelessWidget {
  const _InkMeta({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.92,
      haptic: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: StreamPalette.inkSoft),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: StreamPalette.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

class _InkComment extends StatelessWidget {
  const _InkComment({
    required this.comment,
    required this.canDeleteOf,
    required this.onAuthorTap,
    required this.onDelete,
    required this.onLike,
    required this.onReply,
    required this.collapsed,
    required this.onToggleThread,
    this.depth = 0,
  });

  final IgComment comment;
  final bool Function(IgComment) canDeleteOf;
  final ValueChanged<IgComment> onAuthorTap;
  final ValueChanged<IgComment> onDelete;
  final ValueChanged<IgComment> onLike;
  final ValueChanged<IgComment> onReply;

  /// True when this thread's replies are folded away.
  final bool collapsed;

  /// Folds / unfolds the replies of this thread.
  final VoidCallback onToggleThread;

  final int depth;

  @override
  Widget build(BuildContext context) {
    final author = comment.author;
    final isReply = depth > 0;
    return Padding(
      padding: EdgeInsets.only(top: isReply ? 6 : 9, bottom: isReply ? 0 : 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DnkAvatar(
                imageUrl: context.api.absoluteUrl(author.avatarUrl),
                initials: author.initials,
                size: isReply ? 24 : 30,
                borderColor: StreamPalette.inkFaint,
                onTap: () => onAuthorTap(comment),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: GestureDetector(
                            onTap: () => onAuthorTap(comment),
                            child: Text(
                              author.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: InkType.serif(isReply ? 12.5 : 13.5),
                            ),
                          ),
                        ),
                        if (author.isAdmin) ...[
                          const SizedBox(width: 5),
                          RoleBadge(role: author.role, fontSize: 7),
                        ],
                        const SizedBox(width: 6),
                        Text(
                          '· ${timeAgo(comment.createdAt)}',
                          style: InkType.caption,
                        ),
                        const Spacer(),
                        if (canDeleteOf(comment))
                          GestureDetector(
                            onTap: () => onDelete(comment),
                            behavior: HitTestBehavior.opaque,
                            child: Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: StreamPalette.inkFaint.withValues(
                                alpha: 0.9,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      comment.content,
                      style: InkType.body.copyWith(fontSize: 13.5),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _CommentHeart(
                          comment: comment,
                          onTap: () => onLike(comment),
                        ),
                        const SizedBox(width: 14),
                        GestureDetector(
                          onTap: () => onReply(comment),
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.reply_rounded,
                                  size: 12,
                                  color: StreamPalette.inkFaint.withValues(
                                    alpha: 0.95,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Trả lời',
                                  style: InkType.caption.copyWith(
                                    fontSize: 9.5,
                                  ),
                                ),
                              ],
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
          if (!isReply && comment.replies.isNotEmpty) ...[
            // A thread header: "3 trả lời · Thu gọn". Tapping folds the thread,
            // which keeps long comment sections readable on a phone.
            Padding(
              padding: const EdgeInsets.only(left: 39, top: 4),
              child: GestureDetector(
                onTap: onToggleThread,
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      collapsed
                          ? Icons.expand_more_rounded
                          : Icons.expand_less_rounded,
                      size: 14,
                      color: StreamPalette.ink.withValues(alpha: 0.55),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      collapsed
                          ? 'Xem ${comment.replies.length} trả lời'
                          : 'Thu gọn ${comment.replies.length} trả lời',
                      style: InkType.caption.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: StreamPalette.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 220),
              sizeCurve: Curves.easeOutCubic,
              crossFadeState: collapsed
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: const SizedBox(width: double.infinity),
              secondChild: Padding(
                padding: const EdgeInsets.only(left: 39, top: 2),
                child: Container(
                  padding: const EdgeInsets.only(left: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: StreamPalette.ink.withValues(alpha: 0.18),
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final reply in comment.replies)
                        _InkComment(
                          comment: reply,
                          canDeleteOf: canDeleteOf,
                          onAuthorTap: onAuthorTap,
                          onDelete: onDelete,
                          onLike: onLike,
                          onReply: (_) => onReply(comment),
                          collapsed: collapsed,
                          onToggleThread: onToggleThread,
                          depth: 1,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (isReply)
            Container(
              height: 0.6,
              margin: const EdgeInsets.only(left: 33, top: 7),
              color: StreamPalette.ink.withValues(alpha: 0.08),
            )
          else
            Container(
              height: 0.6,
              margin: const EdgeInsets.only(left: 39, top: 8),
              color: StreamPalette.ink.withValues(alpha: 0.10),
            ),
        ],
      ),
    );
  }
}

/// Per-emoji tally on the reading page: `👍 12  ❤️ 8  😆 3`.
///
/// Only the emoji that actually received a reaction are shown, ordered by
/// count, so the strip reads as a summary rather than a fixed menu.
class _ReactionBreakdown extends StatelessWidget {
  const _ReactionBreakdown({required this.state});

  final ReactionState state;

  @override
  Widget build(BuildContext context) {
    final kinds = ReactionKind.values
        .where((kind) => state.countOf(kind) > 0)
        .toList()
      ..sort((a, b) => state.countOf(b).compareTo(state.countOf(a)));
    if (kinds.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final kind in kinds)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: StreamPalette.ink.withValues(alpha: 0.06),
              border: Border.all(
                color: StreamPalette.ink.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  kind.glyph,
                  style: const TextStyle(fontSize: 11, height: 1),
                ),
                const SizedBox(width: 4),
                Text(
                  formatCount(state.countOf(kind)),
                  style: InkType.caption.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: StreamPalette.inkSoft,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CommentHeart extends StatelessWidget {  const _CommentHeart({required this.comment, required this.onTap});

  final IgComment comment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final liked = comment.likedByMe;
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              size: 13,
              color: liked ? const Color(0xFFB8425A) : StreamPalette.inkFaint,
            ),
            if (comment.likeCount > 0) ...[
              const SizedBox(width: 4),
              Text(
                formatCount(comment.likeCount),
                style: InkType.caption.copyWith(
                  fontSize: 9.5,
                  color: liked
                      ? const Color(0xFFB8425A)
                      : StreamPalette.inkFaint,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PaperSkeleton extends StatelessWidget {
  const _PaperSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 24),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: StreamPalette.paper.withValues(alpha: 0.10),
          border: Border.all(
            color: StreamPalette.paperEdge.withValues(alpha: 0.3),
          ),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ShimmerBox(width: 44, height: 44, radius: 22),
                SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerBox(width: 130, height: 11),
                    SizedBox(height: 6),
                    ShimmerBox(width: 82, height: 8),
                  ],
                ),
              ],
            ),
            SizedBox(height: 18),
            ShimmerBox(width: double.infinity, height: 10),
            SizedBox(height: 7),
            ShimmerBox(width: 260, height: 10),
            SizedBox(height: 7),
            ShimmerBox(width: 210, height: 10),
            SizedBox(height: 18),
            ShimmerBox(width: double.infinity, height: 200, radius: 10),
            SizedBox(height: 18),
            ShimmerBox(width: 160, height: 12),
            SizedBox(height: 14),
            SkeletonListTile(leadingSize: 30, padding: EdgeInsets.zero),
            SizedBox(height: 10),
            SkeletonListTile(leadingSize: 30, padding: EdgeInsets.zero),
          ],
        ),
      ),
    );
  }
}
