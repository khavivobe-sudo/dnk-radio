import 'dart:async';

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
import '../vip/vip_badge.dart';
import 'decree147_gate.dart';
import 'ig_api.dart';
import 'ig_caption.dart';
import 'ig_events.dart';
import 'ig_models.dart';
import 'ig_routes.dart';
import 'mention_suggestions.dart';

/// Opens an Instagram-style [DraggableScrollableSheet] for viewing, liking,
/// replying to, and composing comments on [postId].
///
/// Returns the latest total comment count when the sheet closes (or `null` if
/// unchanged).
Future<int?> showCommentsSheet(
  BuildContext context, {
  required String postId,
  int initialCommentCount = 0,
  ValueChanged<int>? onCommentCountChanged,
  void Function(int bouquetCount, bool viewerSent)? onBouquetChanged,
}) async {
  Haptics.tap();
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CommentsSheetHost(
      postId: postId,
      initialCommentCount: initialCommentCount,
      onCommentCountChanged: onCommentCountChanged,
      onBouquetChanged: onBouquetChanged,
    ),
  );
}

class _CommentsSheetHost extends StatefulWidget {
  const _CommentsSheetHost({
    required this.postId,
    required this.initialCommentCount,
    this.onCommentCountChanged,
    this.onBouquetChanged,
  });

  final String postId;
  final int initialCommentCount;
  final ValueChanged<int>? onCommentCountChanged;
  final void Function(int bouquetCount, bool viewerSent)? onBouquetChanged;

  @override
  State<_CommentsSheetHost> createState() => _CommentsSheetHostState();
}

class _CommentsSheetHostState extends State<_CommentsSheetHost> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();

  List<IgComment> _comments = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _sending = false;
  bool _sendingBouquet = false;
  bool _bouquetSent = false;
  int _bouquetCount = 0;
  String? _postAuthorId;
  Object? _error;

  late int _commentCount = widget.initialCommentCount;

  /// Root comment currently being replied to (1-level threading).
  IgComment? _replyTarget;

  /// Comment ids whose replies are collapsed.
  final Set<String> _collapsedThreads = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  User? get _me => context.read<AuthState>().user;

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (page, postMeta) = await (
        IgApi(context.api).comments(widget.postId, limit: 30),
        context.api.post(widget.postId).then<Post?>((p) => p).catchError((_) => null),
      ).wait;
      if (!mounted) return;
      final loadedCount = _countAll(page.items);
      setState(() {
        _comments = page.items;
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        if (loadedCount > _commentCount) _commentCount = loadedCount;
        if (postMeta != null) {
          _bouquetSent = postMeta.viewerSentBouquet;
          _bouquetCount = postMeta.bouquetCount;
          _postAuthorId = postMeta.author.id;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await IgApi(
        context.api,
      ).comments(widget.postId, cursor: _cursor, limit: 30);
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

  int _countAll(List<IgComment> items) {
    var total = 0;
    for (final item in items) {
      total += 1 + item.replies.length;
    }
    return total;
  }

  void _startReply(IgComment rootParent, IgComment replyingTo) {
    Haptics.tap();
    final handle = replyingTo.author.username.trim();
    setState(() => _replyTarget = rootParent);
    if (handle.isNotEmpty) {
      final prefix = '@$handle ';
      if (!_input.text.startsWith(prefix)) {
        _input.value = TextEditingValue(
          text: prefix,
          selection: TextSelection.collapsed(offset: prefix.length),
        );
      }
    }
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final replyParent = _replyTarget;
    final me = _me;
    final tempId = 'temp-${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = me == null
        ? null
        : IgComment(
            id: tempId,
            postId: widget.postId,
            author: me,
            content: text,
            parentId: replyParent?.id,
            createdAt: DateTime.now(),
          );

    Haptics.tap();
    _input.clear();
    setState(() {
      _sending = true;
      _replyTarget = null;
      if (optimistic != null) {
        _insertComment(optimistic, parentId: replyParent?.id);
        _commentCount += 1;
      }
    });
    if (optimistic != null) {
      widget.onCommentCountChanged?.call(_commentCount);
    }

    try {
      final created = await IgApi(context.api).createComment(
        widget.postId,
        text,
        parentId: replyParent?.id,
      );
      if (!mounted) return;
      if (created == null) throw StateError('empty comment');
      setState(() {
        if (optimistic != null) {
          _replaceComment(tempId, created);
        } else {
          _insertComment(created, parentId: replyParent?.id);
          _commentCount += 1;
          widget.onCommentCountChanged?.call(_commentCount);
        }
        _sending = false;
      });
      IgEvents.instance.commentsChanged();
    } catch (error) {
      if (!mounted) return;
      // Roll back optimistic item and restore text so the user can retry.
      setState(() {
        if (optimistic != null) {
          _removeCommentById(tempId);
          _commentCount = (_commentCount - 1).clamp(0, 1 << 30);
          widget.onCommentCountChanged?.call(_commentCount);
        }
        _sending = false;
        _replyTarget = replyParent;
      });
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      if (await handleDecree147Error(context, error)) return;
      if (!mounted) return;
      showSnack(
        context,
        error is ApiException ? error.friendly : 'Không gửi được bình luận.',
        isError: true,
      );
    }
  }

  void _insertComment(IgComment comment, {String? parentId}) {
    if (parentId == null) {
      _comments = [comment, ..._comments];
    } else {
      _collapsedThreads.remove(parentId);
      _comments = [
        for (final item in _comments)
          if (item.id == parentId)
            item.copyWith(replies: [...item.replies, comment])
          else
            item,
      ];
    }
  }

  void _replaceComment(String oldId, IgComment replacement) {
    _comments = [
      for (final item in _comments)
        if (item.id == oldId)
          replacement
        else
          item.copyWith(
            replies: [
              for (final r in item.replies)
                r.id == oldId ? replacement : r,
            ],
          ),
    ];
  }

  void _removeCommentById(String commentId) {
    _comments = _comments
        .where((item) => item.id != commentId)
        .map(
          (item) => item.copyWith(
            replies: item.replies.where((r) => r.id != commentId).toList(),
          ),
        )
        .toList();
  }

  Future<void> _toggleLike(IgComment comment) async {
    if (comment.id.startsWith('temp-')) return;
    Haptics.tap();
    final nextLiked = !comment.likedByMe;
    _setCommentLike(comment.id, liked: nextLiked);
    try {
      final result = nextLiked
          ? await IgApi(context.api).likeComment(comment.id)
          : await IgApi(context.api).unlikeComment(comment.id);
      if (!mounted) return;
      _setCommentLike(comment.id, liked: result.liked, count: result.likeCount);
    } on ApiException catch (error) {
      if (!mounted) return;
      _setCommentLike(comment.id, liked: !nextLiked);
      showSnack(context, error.friendly, isError: true);
    }
  }

  void _setCommentLike(String commentId, {required bool liked, int? count}) {
    IgComment patch(IgComment item) {
      if (item.id == commentId) {
        final nextCount =
            count ?? (item.likeCount + (liked ? 1 : -1)).clamp(0, 1 << 30);
        return item.copyWith(likedByMe: liked, likeCount: nextCount);
      }
      return item.copyWith(
        replies: item.replies.map(patch).toList(growable: false),
      );
    }

    setState(() {
      _comments = _comments.map(patch).toList();
    });
  }

  Future<void> _deleteComment(IgComment comment) async {
    if (comment.id.startsWith('temp-')) return;
    final ok = await confirmDialog(
      context,
      title: 'Xoá bình luận?',
      message: 'Bình luận sẽ được gỡ khỏi bài viết này.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await IgApi(context.api).deleteComment(comment.id);
      if (!mounted) return;
      final removed = 1 + comment.replies.length;
      setState(() {
        _removeCommentById(comment.id);
        _commentCount = (_commentCount - removed).clamp(0, 1 << 30);
      });
      widget.onCommentCountChanged?.call(_commentCount);
      IgEvents.instance.commentsChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  void _openUser(String userId) {
    if (userId.isEmpty) return;
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => UserProfilePage(userId: userId)),
    );
  }

  Future<void> _sendBouquetTip() async {
    if (_sendingBouquet || _bouquetSent) return;
    final me = _me;
    if (me?.isVfxTestAccount == true) {
      showSnack(
        context,
        'Tài khoản test hiệu ứng chỉ dùng tặng quà phòng Live (không tặng xu Cộng đồng).',
        isError: true,
      );
      return;
    }
    if (me != null && _postAuthorId != null && _postAuthorId == me.id) {
      showSnack(context, 'Bạn không thể tự gửi Bóa Hoa cho bài viết của chính mình.', isError: true);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Tặng 1 Bóa Hoa Tri Ân 💐',
      message:
          'Gửi 1 Bóa Hoa có trái tim (1 Kim Cương = 1.000đ) tới tác giả bài viết này.\n'
          '• Trừ ngay 1 💎 khỏi ví & cộng thẳng cho tác giả.\n'
          '• Mỗi bài viết chỉ gửi duy nhất 1 lần (không thu hồi).',
      confirmLabel: 'Tặng ngay (1 💎)',
    );
    if (!ok || !mounted) return;
    Haptics.impact();
    setState(() => _sendingBouquet = true);
    try {
      final res = await context.api.sendPostBouquetTip(
        widget.postId,
        idempotencyKey: 'bouquet-${widget.postId}-${me?.id ?? 'me'}',
      );
      if (!mounted) return;
      final auth = context.read<AuthState>();
      final serverBal = (res['balance'] as num?)?.toInt();
      if (serverBal != null && serverBal >= 0 && auth.user != null && !auth.user!.isUnlimitedDiamonds) {
        await auth.applyUser(auth.user!.copyWith(diamonds: serverBal));
      } else {
        await auth.refreshUser();
      }
      if (!mounted) return;
      final rawComment = res['comment'];
      final IgComment? tipComment = rawComment != null ? IgComment.tryParse(rawComment) : null;
      final nextBouquetCount = (res['bouquetCount'] as num?)?.toInt() ?? (_bouquetCount + 1);
      setState(() {
        _bouquetSent = true;
        _bouquetCount = nextBouquetCount;
        if (tipComment != null && !_comments.any((c) => c.id == tipComment.id)) {
          _insertComment(tipComment);
          _commentCount += 1;
          widget.onCommentCountChanged?.call(_commentCount);
        }
        _sendingBouquet = false;
      });
      widget.onBouquetChanged?.call(_bouquetCount, true);
      IgEvents.instance.commentsChanged();
      showSnack(context, 'Đã gửi tặng 1 Bóa Hoa Tri Ân 💐 (-1 💎)!');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sendingBouquet = false);
      if (e.statusCode == 409) {
        setState(() => _bouquetSent = true);
        widget.onBouquetChanged?.call(_bouquetCount, true);
      }
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sendingBouquet = false);
      showSnack(context, 'Không gửi được Bóa Hoa. Vui lòng thử lại.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.42,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: DnkColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(top: BorderSide(color: DnkColors.borderSoft)),
          ),
          child: Column(
            children: [
              // Drag handle + title
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: DnkColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const SizedBox(width: 32),
                        Expanded(
                          child: Text(
                            _commentCount > 0
                                ? 'Bình luận ($_commentCount)'
                                : 'Bình luận',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              Navigator.of(context).pop(_commentCount),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: DnkColors.borderSoft),
              // Comments list
              Expanded(
                child: _loading
                    ? const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: DnkColors.gold,
                          ),
                        ),
                      )
                    : _error != null && _comments.isEmpty
                    ? ErrorPane(error: _error!, onRetry: _load)
                    : _comments.isEmpty
                    ? ListView(
                        controller: scrollController,
                        children: const [
                          SizedBox(height: 54),
                          EmptyState(
                            icon: Icons.mode_comment_outlined,
                            title: 'Chưa có bình luận nào',
                            message: 'Hãy là người đầu tiên để lại bình luận.',
                            compact: true,
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                        itemCount: _comments.length + (_hasMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _comments.length) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: _loadingMore
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: DnkColors.gold,
                                        ),
                                      )
                                    : TextButton(
                                        onPressed: _loadMore,
                                        child: const Text(
                                          'Xem thêm bình luận',
                                          style: TextStyle(
                                            color: DnkColors.goldBright,
                                          ),
                                        ),
                                      ),
                              ),
                            );
                          }
                          final comment = _comments[index];
                          final collapsed = _collapsedThreads.contains(
                            comment.id,
                          );
                          return _IgCommentThread(
                            comment: comment,
                            myId: _me?.id,
                            collapsed: collapsed,
                            onAuthorTap: _openUser,
                            onLike: _toggleLike,
                            onReply: (target) => _startReply(comment, target),
                            onDelete: _deleteComment,
                            onToggleReplies: () {
                              Haptics.tap();
                              setState(() {
                                if (collapsed) {
                                  _collapsedThreads.remove(comment.id);
                                } else {
                                  _collapsedThreads.add(comment.id);
                                }
                              });
                            },
                          );
                        },
                      ),
              ),
              // Composer
              Container(
                padding: EdgeInsets.fromLTRB(
                  12,
                  8,
                  12,
                  (bottomInset > 0 ? bottomInset : safeBottom) + 10,
                ),
                decoration: const BoxDecoration(
                  color: DnkColors.ink2,
                  border: Border(top: BorderSide(color: DnkColors.borderSoft)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MentionSuggestions(controller: _input, api: context.api),
                    if (_replyTarget != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.reply_rounded,
                              size: 14,
                              color: DnkColors.goldBright,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Đang trả lời @${_replyTarget!.author.username}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 11.5,
                                  color: DnkColors.textSecondary,
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() => _replyTarget = null),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 15,
                                  color: DnkColors.textTertiary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        DnkAvatar(
                          imageUrl: context.api.absoluteUrl(_me?.avatarUrl),
                          initials: _me?.initials ?? '?',
                          size: 32,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: DnkColors.surface2,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: DnkColors.borderSoft),
                            ),
                            child: TextField(
                              controller: _input,
                              focusNode: _focus,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 500,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(),
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 13.5,
                                color: DnkColors.textPrimary,
                              ),
                              cursorColor: DnkColors.gold,
                              decoration: InputDecoration(
                                hintText: _replyTarget != null
                                    ? 'Trả lời @${_replyTarget!.author.username}…'
                                    : 'Thêm bình luận…',
                                hintStyle: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 13,
                                  color: DnkColors.textTertiary,
                                ),
                                counterText: '',
                                isDense: true,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (_postAuthorId == null || _postAuthorId != _me?.id)
                          Tooltip(
                            message: _bouquetSent
                                ? 'Đã tặng Bóa Hoa cho bài viết này'
                                : 'Tặng 1 Bóa Hoa Tri Ân (1 💎 · 1.000đ · 1 lần)',
                            child: PressableScale(
                              onTap: (_sendingBouquet || _bouquetSent) ? null : _sendBouquetTip,
                              scale: 0.9,
                              child: Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(horizontal: 9),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  gradient: _bouquetSent
                                      ? null
                                      : const LinearGradient(
                                          colors: [Color(0xFFFF6B9E), Color(0xFFD4A24C)],
                                        ),
                                  color: _bouquetSent ? DnkColors.surface2 : null,
                                  border: Border.all(
                                    color: _bouquetSent
                                        ? DnkColors.gold.withValues(alpha: 0.45)
                                        : Colors.white.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: _sendingBouquet
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        ),
                                      )
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _bouquetSent ? Icons.check_rounded : Icons.local_florist_rounded,
                                            size: 15,
                                            color: _bouquetSent ? DnkColors.goldBright : Colors.white,
                                          ),
                                          if (!_bouquetSent) ...[
                                            const SizedBox(width: 2),
                                            const Icon(Icons.favorite_rounded, size: 10, color: Color(0xFFFFE4EC)),
                                          ],
                                          if (_bouquetCount > 0) ...[
                                            const SizedBox(width: 3),
                                            Text(
                                              '$_bouquetCount',
                                              style: TextStyle(
                                                fontFamily: 'BeVietnamPro',
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: _bouquetSent ? DnkColors.goldBright : Colors.white,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        PressableScale(
                          onTap: _sending ? null : _send,
                          scale: 0.9,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: DnkColors.goldGradient,
                            ),
                            child: _sending
                                ? const Padding(
                                    padding: EdgeInsets.all(9),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        DnkColors.textOnGold,
                                      ),
                                    ),
                                  )
                                : const Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 19,
                                    color: DnkColors.textOnGold,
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
      },
    );
  }
}

class _IgCommentThread extends StatelessWidget {
  const _IgCommentThread({
    required this.comment,
    required this.myId,
    required this.collapsed,
    required this.onAuthorTap,
    required this.onLike,
    required this.onReply,
    required this.onDelete,
    required this.onToggleReplies,
  });

  final IgComment comment;
  final String? myId;
  final bool collapsed;
  final ValueChanged<String> onAuthorTap;
  final ValueChanged<IgComment> onLike;
  final ValueChanged<IgComment> onReply;
  final ValueChanged<IgComment> onDelete;
  final VoidCallback onToggleReplies;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IgCommentRow(
            comment: comment,
            isReply: false,
            canDelete: myId != null && myId == comment.author.id,
            onAuthorTap: () => onAuthorTap(comment.author.id),
            onLike: () => onLike(comment),
            onReply: () => onReply(comment),
            onDelete: () => onDelete(comment),
          ),
          if (comment.replies.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 44, top: 4),
              child: GestureDetector(
                onTap: onToggleReplies,
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 22,
                      height: 1,
                      color: DnkColors.border,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      collapsed
                          ? 'Xem ${comment.replies.length} câu trả lời'
                          : 'Ẩn câu trả lời',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!collapsed)
              Padding(
                padding: const EdgeInsets.only(left: 44, top: 8),
                child: Column(
                  children: [
                    for (final reply in comment.replies)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _IgCommentRow(
                          comment: reply,
                          isReply: true,
                          canDelete: myId != null && myId == reply.author.id,
                          onAuthorTap: () => onAuthorTap(reply.author.id),
                          onLike: () => onLike(reply),
                          onReply: () => onReply(reply),
                          onDelete: () => onDelete(reply),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _IgCommentRow extends StatelessWidget {
  const _IgCommentRow({
    required this.comment,
    required this.isReply,
    required this.canDelete,
    required this.onAuthorTap,
    required this.onLike,
    required this.onReply,
    required this.onDelete,
  });

  final IgComment comment;
  final bool isReply;
  final bool canDelete;
  final VoidCallback onAuthorTap;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final author = comment.author;
    final pending = comment.id.startsWith('temp-');
    return Opacity(
      opacity: pending ? 0.65 : 1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DnkAvatar(
            imageUrl: context.api.absoluteUrl(author.avatarUrl),
            initials: author.initials,
            size: isReply ? 26 : 34,
            onTap: onAuthorTap,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: GestureDetector(
                        onTap: onAuthorTap,
                        child: Text(
                          author.username.isNotEmpty
                              ? author.username
                              : author.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (author.vipTier > 0) ...[
                      const SizedBox(width: 5),
                      VipBadge(level: author.vipTier, compact: true),
                    ],
                    const SizedBox(width: 6),
                    Text(
                      pending ? 'Đang gửi…' : timeAgo(comment.createdAt),
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                IgCaption(
                  text: comment.content,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13.5,
                    height: 1.45,
                    color: DnkColors.textPrimary,
                  ),
                  onHashtag: (tag) => openHashtag(context, tag),
                  onMention: (username) => openMention(context, username),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    GestureDetector(
                      onTap: onReply,
                      behavior: HitTestBehavior.opaque,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          'Trả lời',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ),
                    ),
                    if (canDelete && !pending) ...[
                      const SizedBox(width: 14),
                      GestureDetector(
                        onTap: onDelete,
                        behavior: HitTestBehavior.opaque,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            'Xoá',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onLike,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 2, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    comment.likedByMe
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 16,
                    color: comment.likedByMe
                        ? DnkColors.heart
                        : DnkColors.textTertiary,
                  ),
                  if (comment.likeCount > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      formatCount(comment.likeCount),
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10,
                        color: comment.likedByMe
                            ? DnkColors.heart
                            : DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
