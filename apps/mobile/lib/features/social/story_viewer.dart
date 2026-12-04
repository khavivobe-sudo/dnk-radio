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
import '../chat/dm_api.dart';
import '../common/ui.dart';
import '../profile/user_profile_page.dart';
import 'ig_api.dart';
import 'ig_events.dart';
import 'ig_models.dart';

/// Fullscreen 24h story viewer:
///
/// * Starts each user's group at their first unseen story.
/// * Precaches the next story image so advancing feels instant.
/// * Hides the caption box completely when the caption is empty.
/// * Non-owners get a bottom "Trả lời tin…" bar sending a direct DM (pauses
///   timer while typing).
/// * Owners get "Người xem (N)" (`GET /stories/:id/viewers`) and "Xoá tin"
///   (`DELETE /stories/:id`) actions.
class StoryViewer extends StatefulWidget {
  const StoryViewer({
    super.key,
    required this.groups,
    this.initialGroupIndex = 0,
    this.onViewed,
    this.onDeleted,
  });

  final List<IgStoryGroup> groups;
  final int initialGroupIndex;
  final ValueChanged<String>? onViewed;
  final ValueChanged<String>? onDeleted;

  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<StoryViewer>
    with SingleTickerProviderStateMixin {
  static const Duration _storyDuration = Duration(seconds: 5);

  late final AnimationController _progress;
  late List<IgStoryGroup> _groups;
  late int _groupIndex;
  late int _storyIndex;

  final TextEditingController _replyCtrl = TextEditingController();
  final FocusNode _replyFocus = FocusNode();
  bool _sendingReply = false;
  bool _pausedByOverlay = false;

  /// Cached viewer counts per storyId for the owner's bottom bar.
  final Map<String, int> _viewerCounts = <String, int>{};

  double _dragOffset = 0;
  final Set<String> _viewed = {};

  IgStoryGroup? get _group =>
      _groups.isEmpty ? null : _groups[_groupIndex.clamp(0, _groups.length - 1)];

  IgStory? get _story {
    final g = _group;
    if (g == null || g.stories.isEmpty) return null;
    return g.stories[_storyIndex.clamp(0, g.stories.length - 1)];
  }

  bool get _isOwner {
    final myId = context.read<AuthState>().user?.id;
    final group = _group;
    return myId != null && group != null && group.author.id == myId;
  }

  static int _firstUnseenIndex(IgStoryGroup group) {
    final idx = group.stories.indexWhere((s) => !s.viewedByMe);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _groups = [
      for (final g in widget.groups)
        IgStoryGroup(author: g.author, stories: List<IgStory>.of(g.stories)),
    ];
    _groupIndex = _groups.isEmpty
        ? 0
        : widget.initialGroupIndex.clamp(0, _groups.length - 1);
    _storyIndex = _groups.isEmpty ? 0 : _firstUnseenIndex(_groups[_groupIndex]);
    _progress = AnimationController(vsync: this, duration: _storyDuration);
    _progress.addStatusListener((status) {
      if (status == AnimationStatus.completed) _advance();
    });
    _replyFocus.addListener(_onReplyFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCurrent());
  }

  @override
  void dispose() {
    _replyFocus
      ..removeListener(_onReplyFocusChanged)
      ..dispose();
    _replyCtrl.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _onReplyFocusChanged() {
    if (_replyFocus.hasFocus) {
      _progress.stop();
    } else if (!_pausedByOverlay && mounted) {
      _progress.forward();
    }
  }

  void _startCurrent() {
    final story = _story;
    if (story == null) {
      Navigator.of(context).maybePop();
      return;
    }
    _progress
      ..reset()
      ..forward();
    if (_viewed.add(story.id)) {
      story.viewedByMe = true;
      widget.onViewed?.call(story.id);
      IgApi(context.api).viewStory(story.id).catchError((_) {});
    }
    _precacheNext();
    if (_isOwner && !_viewerCounts.containsKey(story.id)) {
      unawaited(_prefetchViewerCount(story.id));
    }
  }

  Future<void> _prefetchViewerCount(String storyId) async {
    try {
      final res = await IgApi(context.api).storyViewers(storyId);
      if (!mounted) return;
      setState(() => _viewerCounts[storyId] = res.total);
    } catch (_) {
      // Viewer count badge stays unlabeled until tapped.
    }
  }

  void _precacheNext() {
    final nextStory = _peekNextStory();
    if (nextStory == null || nextStory.mediaUrl.isEmpty) return;
    final url = context.api.absoluteUrl(nextStory.mediaUrl);
    if (url.isEmpty) return;
    unawaited(
      precacheImage(NetworkImage(url), context).catchError((_) {}),
    );
  }

  IgStory? _peekNextStory() {
    final g = _group;
    if (g == null) return null;
    if (_storyIndex < g.stories.length - 1) {
      return g.stories[_storyIndex + 1];
    }
    if (_groupIndex < _groups.length - 1) {
      final nextGroup = _groups[_groupIndex + 1];
      if (nextGroup.stories.isNotEmpty) {
        return nextGroup.stories[_firstUnseenIndex(nextGroup)];
      }
    }
    return null;
  }

  void _advance() {
    if (!mounted) return;
    final g = _group;
    if (g == null) {
      Navigator.of(context).maybePop();
      return;
    }
    if (_storyIndex < g.stories.length - 1) {
      setState(() => _storyIndex++);
      _startCurrent();
      return;
    }
    if (_groupIndex < _groups.length - 1) {
      setState(() {
        _groupIndex++;
        _storyIndex = _firstUnseenIndex(_groups[_groupIndex]);
      });
      _startCurrent();
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _back() {
    if (_storyIndex > 0) {
      setState(() => _storyIndex--);
      _startCurrent();
      return;
    }
    if (_groupIndex > 0) {
      setState(() {
        _groupIndex--;
        _storyIndex = _groups[_groupIndex].stories.length - 1;
      });
      _startCurrent();
    }
  }

  Future<void> _sendReply() async {
    final group = _group;
    final story = _story;
    final text = _replyCtrl.text.trim();
    if (group == null || story == null || text.isEmpty || _sendingReply) return;

    setState(() => _sendingReply = true);
    _progress.stop();
    try {
      final dmApi = DmApi(context.api);
      final res = await dmApi.getOrCreate(group.author.id);
      final captionSnippet = story.caption.trim();
      final body = captionSnippet.isNotEmpty
          ? 'Trả lời tin ("${captionSnippet.length > 40 ? '${captionSnippet.substring(0, 40)}…' : captionSnippet}"): $text'
          : 'Trả lời tin của bạn: $text';
      await dmApi.send(res.conversation.id, type: 'text', text: body);
      if (!mounted) return;
      _replyCtrl.clear();
      _replyFocus.unfocus();
      Haptics.impact();
      showSnack(context, 'Đã gửi phản hồi tới ${group.author.displayName}');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Không gửi được phản hồi.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _sendingReply = false);
        if (!_replyFocus.hasFocus && !_pausedByOverlay) {
          _progress.forward();
        }
      }
    }
  }

  Future<void> _openViewers() async {
    final story = _story;
    if (story == null) return;
    Haptics.tap();
    _pausedByOverlay = true;
    _progress.stop();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DnkColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _StoryViewersSheet(
        storyId: story.id,
        onTotalLoaded: (total) {
          if (mounted) setState(() => _viewerCounts[story.id] = total);
        },
      ),
    );
    _pausedByOverlay = false;
    if (mounted && !_replyFocus.hasFocus) _progress.forward();
  }

  Future<void> _deleteCurrentStory() async {
    final group = _group;
    final story = _story;
    if (group == null || story == null) return;
    Haptics.tap();
    _pausedByOverlay = true;
    _progress.stop();
    final confirmed = await confirmDialog(
      context,
      title: 'Xoá tin này?',
      message: 'Tin 24 giờ sẽ bị gỡ ngay lập tức và không thể khôi phục.',
      confirmLabel: 'Xoá tin',
      destructive: true,
    );
    if (!confirmed || !mounted) {
      _pausedByOverlay = false;
      if (mounted) _progress.forward();
      return;
    }
    try {
      await IgApi(context.api).deleteStory(story.id);
      if (!mounted) return;
      IgEvents.instance.storyPublished();
      widget.onDeleted?.call(story.id);
      showSnack(context, 'Đã xoá tin');
      group.stories.removeAt(_storyIndex);
      if (group.stories.isEmpty) {
        _groups.removeAt(_groupIndex);
        if (_groups.isEmpty) {
          Navigator.of(context).maybePop();
          return;
        }
        if (_groupIndex >= _groups.length) _groupIndex = _groups.length - 1;
        _storyIndex = _firstUnseenIndex(_groups[_groupIndex]);
      } else if (_storyIndex >= group.stories.length) {
        _storyIndex = group.stories.length - 1;
      }
      _pausedByOverlay = false;
      setState(() {});
      _startCurrent();
    } on ApiException catch (e) {
      _pausedByOverlay = false;
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
      _progress.forward();
    } catch (_) {
      _pausedByOverlay = false;
      if (!mounted) return;
      showSnack(context, 'Không xoá được tin.', isError: true);
      _progress.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = _group;
    final story = _story;
    if (group == null) return const Scaffold(backgroundColor: Colors.black);
    final isOwner = _isOwner;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: GestureDetector(
        onVerticalDragUpdate: (details) {
          if (_replyFocus.hasFocus) return;
          if (details.delta.dy > 0) {
            setState(() => _dragOffset += details.delta.dy);
          }
        },
        onVerticalDragEnd: (details) {
          if (_dragOffset > 90) {
            Navigator.of(context).maybePop();
            return;
          }
          setState(() => _dragOffset = 0);
        },
        child: Transform.translate(
          offset: Offset(0, _dragOffset * 0.6),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (story != null)
                RepaintBoundary(
                  child: Hero(
                    tag: 'story-${story.id}',
                    child: RemoteImage(
                      url: story.mediaUrl,
                      fit: BoxFit.cover,
                      fallbackIcon: Icons.auto_awesome_rounded,
                    ),
                  ),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xCC000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xD9000000),
                    ],
                    stops: [0.0, 0.22, 0.62, 1.0],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_replyFocus.hasFocus) {
                          _replyFocus.unfocus();
                          return;
                        }
                        _back();
                      },
                      onLongPressStart: (_) => _progress.stop(),
                      onLongPressEnd: (_) {
                        if (!_pausedByOverlay && !_replyFocus.hasFocus) {
                          _progress.forward();
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_replyFocus.hasFocus) {
                          _replyFocus.unfocus();
                          return;
                        }
                        _advance();
                      },
                      onLongPressStart: (_) => _progress.stop(),
                      onLongPressEnd: (_) {
                        if (!_pausedByOverlay && !_replyFocus.hasFocus) {
                          _progress.forward();
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (reduceMotion)
                const Positioned.fill(child: IgnorePointer(child: SizedBox())),
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(group, story),
                      const Spacer(),
                      if (story != null && story.caption.trim().isNotEmpty)
                        _caption(story),
                      const SizedBox(height: 12),
                      if (story != null)
                        isOwner ? _ownerBar(story) : _replyBar(group),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(IgStoryGroup group, IgStory? story) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 0),
      child: Column(
        children: [
          _progressBars(),
          const SizedBox(height: 10),
          Row(
            children: [
              DnkAvatar(
                imageUrl: context.api.absoluteUrl(group.author.avatarUrl),
                initials: group.author.initials,
                size: 34,
                borderColor: DnkColors.gold.withValues(alpha: 0.6),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            group.author.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (story?.closeFriendsOnly == true) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: DnkColors.jade.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: DnkColors.jade.withValues(alpha: 0.7),
                              ),
                            ),
                            child: const Text(
                              'Bạn thân',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (story?.createdAt != null)
                      Text(
                        timeAgo(story!.createdAt),
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: 'Đóng',
                icon: Icon(
                  Icons.close_rounded,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _progressBars() {
    final stories = _group?.stories ?? const <IgStory>[];
    return Row(
      children: [
        for (var i = 0; i < stories.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 3),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Container(
                  height: 2.6,
                  color: Colors.white.withValues(alpha: 0.28),
                  child: i < _storyIndex
                      ? const ColoredBox(color: Colors.white)
                      : i == _storyIndex
                      ? AnimatedBuilder(
                          animation: _progress,
                          builder: (context, _) => FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: _progress.value.clamp(0.0, 1.0),
                            child: const ColoredBox(color: Colors.white),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _caption(IgStory story) {
    final caption = story.caption.trim();
    if (caption.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.black.withValues(alpha: 0.42),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Text(
        caption,
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14,
          height: 1.5,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _replyBar(IgStoryGroup group) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.32),
                ),
              ),
              child: TextField(
                controller: _replyCtrl,
                focusNode: _replyFocus,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendReply(),
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13.5,
                  color: Colors.white,
                ),
                cursorColor: DnkColors.goldBright,
                decoration: InputDecoration(
                  hintText: 'Trả lời tin của ${group.author.displayName}…',
                  hintStyle: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _sendingReply ? null : _sendReply,
            child: Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: DnkColors.goldGradient,
              ),
              child: _sendingReply
                  ? const Padding(
                      padding: EdgeInsets.all(11),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          DnkColors.textOnGold,
                        ),
                      ),
                    )
                  : const Icon(
                      Icons.send_rounded,
                      size: 18,
                      color: DnkColors.textOnGold,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ownerBar(IgStory story) {
    final count = _viewerCounts[story.id];
    final label = count != null ? 'Người xem ($count)' : 'Người xem';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          GestureDetector(
            onTap: _openViewers,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.48),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.visibility_outlined,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: _deleteCurrentStory,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: DnkColors.danger.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: DnkColors.danger.withValues(alpha: 0.6),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Xoá tin',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryViewersSheet extends StatefulWidget {
  const _StoryViewersSheet({
    required this.storyId,
    this.onTotalLoaded,
  });

  final String storyId;
  final ValueChanged<int>? onTotalLoaded;

  @override
  State<_StoryViewersSheet> createState() => _StoryViewersSheetState();
}

class _StoryViewersSheetState extends State<_StoryViewersSheet> {
  List<({User user, DateTime? viewedAt})> _viewers = const [];
  int _total = 0;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final res = await IgApi(context.api).storyViewers(widget.storyId);
      if (!mounted) return;
      setState(() {
        _viewers = res.items;
        _total = res.total;
        _loading = false;
      });
      widget.onTotalLoaded?.call(res.total);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: DnkColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(
                    Icons.visibility_outlined,
                    size: 18,
                    color: DnkColors.goldBright,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Người xem ($_total)',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: DnkColors.gold,
                      ),
                    ),
                  ),
                )
              else if (_error != null)
                ErrorPane(error: _error!, onRetry: _load)
              else if (_viewers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: EmptyState(
                    icon: Icons.visibility_off_outlined,
                    title: 'Chưa có ai xem tin này',
                    message: 'Khi có người xem, danh sách sẽ xuất hiện ở đây.',
                    compact: true,
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _viewers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final entry = _viewers[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  UserProfilePage(userId: entry.user.id),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              DnkAvatar(
                                imageUrl: context.api.absoluteUrl(
                                  entry.user.avatarUrl,
                                ),
                                initials: entry.user.initials,
                                size: 38,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.user.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'BeVietnamPro',
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: DnkColors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '@${entry.user.username}',
                                      style: const TextStyle(
                                        fontFamily: 'BeVietnamPro',
                                        fontSize: 11,
                                        color: DnkColors.textTertiary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (entry.viewedAt != null)
                                Text(
                                  timeAgo(entry.viewedAt),
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 11,
                                    color: DnkColors.textTertiary,
                                  ),
                                ),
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
      ),
    );
  }
}
