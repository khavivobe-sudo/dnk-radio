import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/ui.dart';
import 'ig_api.dart';
import 'ig_models.dart';

/// Fullscreen 24h story viewer.
///
/// * 5s auto-advance progress bars (tap left/right to navigate)
/// * swipe down to close, long-press to pause the timer
/// * caption overlay + author header, “đã xem” tracked through
///   `POST /stories/:id/view`
class StoryViewer extends StatefulWidget {
  const StoryViewer({
    super.key,
    required this.groups,
    this.initialGroupIndex = 0,
    this.onViewed,
  });

  final List<IgStoryGroup> groups;
  final int initialGroupIndex;
  final ValueChanged<String>? onViewed;

  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<StoryViewer>
    with SingleTickerProviderStateMixin {
  static const Duration _storyDuration = Duration(seconds: 5);

  late final AnimationController _progress;
  late int _groupIndex = widget.initialGroupIndex.clamp(
    0,
    widget.groups.isEmpty ? 0 : widget.groups.length - 1,
  );
  int _storyIndex = 0;
  double _dragOffset = 0;
  final Set<String> _viewed = {};

  IgStoryGroup get _group => widget.groups[_groupIndex];
  IgStory? get _story =>
      _group.stories.isEmpty ? null : _group.stories[_storyIndex];

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: _storyDuration);
    _progress.addStatusListener((status) {
      if (status == AnimationStatus.completed) _advance();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCurrent());
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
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
      widget.onViewed?.call(story.id);
      // Mark as seen server-side (best effort, never blocks the UI).
      IgApi(context.api).viewStory(story.id).catchError((_) {});
    }
  }

  void _advance() {
    if (!mounted) return;
    if (_storyIndex < _group.stories.length - 1) {
      setState(() => _storyIndex++);
      _startCurrent();
      return;
    }
    if (_groupIndex < widget.groups.length - 1) {
      setState(() {
        _groupIndex++;
        _storyIndex = 0;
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
        _storyIndex = widget.groups[_groupIndex].stories.length - 1;
      });
      _startCurrent();
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = _group;
    final story = _story;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onVerticalDragUpdate: (details) {
          if (details.delta.dy > 0) {
            setState(() => _dragOffset += details.delta.dy);
          }
        },
        onVerticalDragEnd: (details) {
          if (_dragOffset > 90 || details.primaryVelocity == null) {
            if (_dragOffset > 90) Navigator.of(context).maybePop();
            setState(() => _dragOffset = 0);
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
              // Cinematic vignette keeps the header/caption readable.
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
              // Tap navigation zones (behind the header/progress bars).
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _back,
                      onLongPressStart: (_) => _progress.stop(),
                      onLongPressEnd: (_) => _progress.forward(),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _advance,
                      onLongPressStart: (_) => _progress.stop(),
                      onLongPressEnd: (_) => _progress.forward(),
                    ),
                  ),
                ],
              ),
              if (reduceMotion)
                const Positioned.fill(child: IgnorePointer(child: SizedBox())),
              SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(group, story),
                    const Spacer(),
                    if (story != null) _caption(story),
                    const SizedBox(height: 18),
                  ],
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
                    Text(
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
    final stories = _group.stories;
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
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.black.withValues(alpha: 0.36),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (caption.isNotEmpty)
            Text(
              caption,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 14,
                height: 1.5,
                color: Colors.white,
              ),
            ),
          if (story.closeFriendsOnly)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 12,
                    color: DnkColors.goldBright.withValues(alpha: 0.9),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Chỉ bạn thân',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      color: DnkColors.goldBright.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
