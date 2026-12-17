import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/motion_kit.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/premium_motion.dart';
import '../common/dnk_ui.dart';
import '../common/ui.dart';
import '../social/post_detail_page.dart';
import '../social/stream_scene.dart' show StreamPalette;
import 'dm_api.dart';
import 'dm_models.dart';
import 'dm_stickers.dart';

// ============================================================================
// per-chat visual mood / accent themes & swipe-to-reply
// ============================================================================

/// Visual mood & accent theme selectable per DM conversation and persisted in
/// `SharedPreferences`.
enum DmChatMood {
  royalGold(
    id: 'royal_gold',
    label: 'Vàng Hoàng Gia',
    emoji: '✨',
    accent: DnkColors.goldBright,
    bubbleGradient: [Color(0xFFF0CE8E), DnkColors.gold, Color(0xFFC79443)],
    bubbleText: DnkColors.textOnGold,
    backdropTop: Color(0xFF0A0910),
    backdropBottom: Color(0xFF14111D),
  ),
  auroraMidnight(
    id: 'aurora_midnight',
    label: 'Cực Quang Đêm',
    emoji: '🌌',
    accent: Color(0xFF56E2C8),
    bubbleGradient: [Color(0xFF7AF0DA), Color(0xFF34C4AD), Color(0xFF1B8D82)],
    bubbleText: Color(0xFF04221E),
    backdropTop: Color(0xFF061117),
    backdropBottom: Color(0xFF0C1D28),
  ),
  velvetRose(
    id: 'velvet_rose',
    label: 'Hồng Nhung Ấm',
    emoji: '🌹',
    accent: Color(0xFFFF88B4),
    bubbleGradient: [Color(0xFFFFB2CF), Color(0xFFE86A9A), Color(0xFFB54173)],
    bubbleText: Color(0xFF280614),
    backdropTop: Color(0xFF130911),
    backdropBottom: Color(0xFF22101D),
  ),
  jadeZen(
    id: 'jade_zen',
    label: 'Ngọc Bích Tĩnh',
    emoji: '🪷',
    accent: Color(0xFF72E89E),
    bubbleGradient: [Color(0xFFA6F5C4), Color(0xFF47C77D), Color(0xFF269358)],
    bubbleText: Color(0xFF062313),
    backdropTop: Color(0xFF07120D),
    backdropBottom: Color(0xFF0F2119),
  ),
  sunsetAmber(
    id: 'sunset_amber',
    label: 'Hoàng Hôn Ấm',
    emoji: '🌅',
    accent: Color(0xFFFFA564),
    bubbleGradient: [Color(0xFFFFC591), Color(0xFFE68344), Color(0xFFB75424)],
    bubbleText: Color(0xFF2B1004),
    backdropTop: Color(0xFF150C0A),
    backdropBottom: Color(0xFF24130F),
  );

  const DmChatMood({
    required this.id,
    required this.label,
    required this.emoji,
    required this.accent,
    required this.bubbleGradient,
    required this.bubbleText,
    required this.backdropTop,
    required this.backdropBottom,
  });

  final String id;
  final String label;
  final String emoji;
  final Color accent;
  final List<Color> bubbleGradient;
  final Color bubbleText;
  final Color backdropTop;
  final Color backdropBottom;

  static DmChatMood fromId(String? raw) {
    for (final m in values) {
      if (m.id == raw) return m;
    }
    return DmChatMood.royalGold;
  }
}

/// Provides the active [DmChatMood] to descendant DM bubbles.
class DmThemeScope extends InheritedWidget {
  const DmThemeScope({
    super.key,
    required this.mood,
    required super.child,
  });

  final DmChatMood mood;

  static DmChatMood of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DmThemeScope>()?.mood ??
      DmChatMood.royalGold;

  @override
  bool updateShouldNotify(DmThemeScope oldWidget) => oldWidget.mood != mood;
}

/// Swipe-to-reply wrapper around a chat bubble with a tactile reply indicator
/// and automatic spring-back.
class DmSwipeToReply extends StatefulWidget {
  const DmSwipeToReply({
    super.key,
    required this.mine,
    required this.enabled,
    required this.onReply,
    required this.child,
    this.onDoubleTapHeart,
  });

  final bool mine;
  final bool enabled;
  final VoidCallback onReply;
  final VoidCallback? onDoubleTapHeart;
  final Widget child;

  @override
  State<DmSwipeToReply> createState() => _DmSwipeToReplyState();
}

class _DmSwipeToReplyState extends State<DmSwipeToReply>
    with SingleTickerProviderStateMixin {
  double _dragOffset = 0;
  bool _triggered = false;

  late final AnimationController _heartCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );

  @override
  void dispose() {
    _heartCtrl.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    // Allow dragging inward: mine drags left (negative), peer drags right (positive),
    // while also tolerating small inward drags in either direction.
    final delta = details.delta.dx;
    final next = (_dragOffset + delta).clamp(
      widget.mine ? -74.0 : -14.0,
      widget.mine ? 14.0 : 74.0,
    );
    final pastThreshold = next.abs() >= 44;
    if (pastThreshold && !_triggered) {
      _triggered = true;
      Haptics.impact();
    } else if (!pastThreshold && _triggered) {
      _triggered = false;
    }
    setState(() => _dragOffset = next);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    final shouldReply =
        _triggered || (details.primaryVelocity ?? 0).abs() > 360;
    setState(() {
      _dragOffset = 0;
      _triggered = false;
    });
    if (shouldReply) {
      Haptics.tap();
      widget.onReply();
    }
  }

  void _handleDragCancel() {
    if (_dragOffset != 0) {
      setState(() {
        _dragOffset = 0;
        _triggered = false;
      });
    }
  }

  void _triggerDoubleTap() {
    if (!widget.enabled || widget.onDoubleTapHeart == null) return;
    Haptics.impact();
    _heartCtrl.forward(from: 0);
    widget.onDoubleTapHeart!();
  }

  @override
  Widget build(BuildContext context) {
    final mood = DmThemeScope.of(context);
    final progress = (_dragOffset.abs() / 46.0).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap:
          widget.enabled && widget.onDoubleTapHeart != null ? _triggerDoubleTap : null,
      onHorizontalDragUpdate: widget.enabled ? _handleDragUpdate : null,
      onHorizontalDragEnd: widget.enabled ? _handleDragEnd : null,
      onHorizontalDragCancel: widget.enabled ? _handleDragCancel : null,
      child: Stack(
        alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
        clipBehavior: Clip.none,
        children: [
          if (progress > 0.05)
            Positioned(
              left: widget.mine ? null : 4,
              right: widget.mine ? 4 : null,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.65 + 0.4 * progress,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: mood.accent.withValues(
                        alpha: _triggered ? 0.30 : 0.14,
                      ),
                      border: Border.all(
                        color: mood.accent.withValues(
                          alpha: _triggered ? 0.9 : 0.4,
                        ),
                      ),
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 16,
                      color: mood.accent,
                    ),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: _dragOffset == 0
                ? const Duration(milliseconds: 190)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(_dragOffset, 0, 0),
            child: widget.child,
          ),
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _heartCtrl,
              builder: (context, _) {
                if (_heartCtrl.isDismissed) return const SizedBox.shrink();
                final v = _heartCtrl.value;
                final scale = v < 0.35
                    ? Curves.elasticOut.transform((v / 0.35).clamp(0.0, 1.0)) * 1.1
                    : 1.1 - ((v - 0.35) / 0.65) * 0.25;
                final opacity =
                    v < 0.6 ? 1.0 : (1.0 - (v - 0.6) / 0.4).clamp(0.0, 1.0);
                return Positioned.fill(
                  child: Center(
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.scale(
                        scale: scale.clamp(0.2, 1.4),
                        child: Transform.translate(
                          offset: Offset(0, -18 * v),
                          child: const Text(
                            '❤️',
                            style: TextStyle(fontSize: 32),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// bubbles
// ============================================================================

/// A text bubble: mine = gold on the right, theirs = warm paper on the left.
class DmTextBubble extends StatelessWidget {
  const DmTextBubble({
    super.key,
    required this.message,
    required this.mine,
    this.peerRead = false,
    this.onLongPress,
    this.onReplyTap,
    this.highlighted = false,
  });

  final DmMessage message;
  final bool mine;
  final bool peerRead;
  final VoidCallback? onLongPress;
  final VoidCallback? onReplyTap;

  /// A short gold glow used when jumping to a pinned / highlighted message.
  final bool highlighted;

  static final RegExp _liveLinkRe = RegExp(r'dnkradio://live/([A-Za-z0-9_-]+)');

  @override
  Widget build(BuildContext context) {
    final mood = DmThemeScope.of(context);
    final sharedPost = message.sharedPost;
    if (sharedPost != null) {
      return DmBubbleGesture(
        onLongPress: onLongPress,
        child: _DmSharedPostCard(
          post: sharedPost,
          message: message,
          mine: mine,
          peerRead: peerRead,
          highlighted: highlighted,
          onReplyTap: onReplyTap,
        ),
      );
    }

    final liveMatch = _liveLinkRe.firstMatch(message.text);
    final invitedRoomId = liveMatch?.group(1);

    return DmBubbleGesture(
      onLongPress: onLongPress,
      child: _BubbleShell(
        mine: mine,
        highlighted: highlighted,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.isForwarded) DmForwardLabel(mine: mine),
            if (message.replyTo != null)
              DmReplyQuote(
                reply: message.replyTo!,
                mine: mine,
                onTap: onReplyTap,
              ),
            Text(
              message.text,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 14.5,
                height: 1.5,
                color: mine ? mood.bubbleText : StreamPalette.ink,
              ),
            ),
            if (invitedRoomId != null && invitedRoomId.isNotEmpty) ...[
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Haptics.impact();
                  AppNav.push(
                    Routes.liveRoom,
                    args: LiveRoomArgs(roomId: invitedRoomId),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: mine ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: mine
                          ? DnkColors.textOnGold.withValues(alpha: 0.28)
                          : DnkColors.gold.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.podcasts_rounded,
                        size: 18,
                        color: mine ? DnkColors.textOnGold : DnkColors.live,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Vào nghe Phòng Live ngay ›',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: mine ? DnkColors.textOnGold : StreamPalette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 3),
            _BubbleMeta(message: message, mine: mine, peerRead: peerRead),
          ],
        ),
      ),
    );
  }
}

/// Instagram-style shared post preview card rendered inside a DM bubble when
/// `message.sharedPost != null`. Tapping opens [PostDetailPage].
class _DmSharedPostCard extends StatelessWidget {
  const _DmSharedPostCard({
    required this.post,
    required this.message,
    required this.mine,
    required this.peerRead,
    required this.highlighted,
    this.onReplyTap,
  });

  final DmSharedPost post;
  final DmMessage message;
  final bool mine;
  final bool peerRead;
  final bool highlighted;
  final VoidCallback? onReplyTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = (post.imageUrl ?? '').trim().isNotEmpty;
    final caption = post.text.trim();
    final author = post.author;
    return Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (message.replyTo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: DmReplyQuote(
              reply: message.replyTo!,
              mine: mine,
              onPaper: true,
              onTap: onReplyTap,
            ),
          ),
        GestureDetector(
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PostDetailPage(postId: post.id),
              ),
            );
          },
          child: Container(
            width: 244,
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: highlighted
                    ? DnkColors.goldBright
                    : DnkColors.gold.withValues(alpha: 0.32),
                width: highlighted ? 1.8 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Author header
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
                  child: Row(
                    children: [
                      DnkAvatar(
                        imageUrl: context.api.absoluteUrl(author?.avatarUrl),
                        initials: author?.initials ??
                            (post.displayAuthor.isNotEmpty
                                ? post.displayAuthor.characters
                                      .take(1)
                                      .toString()
                                      .toUpperCase()
                                : 'B'),
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          post.displayAuthor,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: DnkColors.textTertiary,
                      ),
                    ],
                  ),
                ),
                if (hasImage)
                  AspectRatio(
                    aspectRatio: 4 / 3,
                    child: RemoteImage(
                      url: post.imageUrl,
                      fit: BoxFit.cover,
                      fallbackIcon: Icons.auto_awesome_rounded,
                    ),
                  ),
                if (caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(11, 8, 11, 10),
                    child: Text(
                      caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        height: 1.4,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  )
                else if (!hasImage)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(11, 4, 11, 10),
                    child: Text(
                      'Xem bài viết đã chia sẻ',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 3, right: 2),
          child: _BubbleMeta(message: message, mine: mine, peerRead: peerRead),
        ),
      ],
    );
  }
}

/// An image bubble (thumbnail -> full-screen viewer, optional caption).
class DmImageBubble extends StatelessWidget {
  const DmImageBubble({
    super.key,
    required this.message,
    required this.mine,
    this.peerRead = false,
    this.onLongPress,
    this.onReplyTap,
    this.highlighted = false,
  });

  final DmMessage message;
  final bool mine;
  final bool peerRead;
  final VoidCallback? onLongPress;
  final VoidCallback? onReplyTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final url = context.api.absoluteUrl(message.mediaUrl ?? '');
    return GestureDetector(
      // Long-press anywhere on the bubble cluster (caption + meta included);
      // the inner image detector still wins inside the thumbnail itself.
      onLongPress: onLongPress == null
          ? null
          : () {
              Haptics.impact();
              onLongPress!();
            },
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (message.isForwarded)
            Padding(
              padding: const EdgeInsets.only(bottom: 4, left: 4, right: 4),
              child: DmForwardLabel(mine: mine, onPaper: true),
            ),
          if (message.replyTo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: DmReplyQuote(
                reply: message.replyTo!,
                mine: mine,
                onPaper: true,
                onTap: onReplyTap,
              ),
            ),
          GestureDetector(
            onTap: url.isEmpty
                ? null
                : () => showDmImage(
                      context,
                      url,
                      caption: message.text,
                      senderName: message.senderName,
                    ),
            onLongPress: onLongPress == null
                ? null
                : () {
                    Haptics.impact();
                    onLongPress!();
                  },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                constraints: const BoxConstraints(
                  maxWidth: 236,
                  maxHeight: 300,
                ),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: highlighted
                        ? DnkColors.goldBright
                        : DnkColors.gold.withValues(alpha: 0.35),
                    width: highlighted ? 2 : 1,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Stack(
                  children: [
                    AspectRatio(
                      aspectRatio: 4 / 5,
                      child: RemoteImage(url: message.mediaUrl),
                    ),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Icon(
                          Icons.fullscreen_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (message.pending) ...[
                      const Positioned.fill(
                        child: GoldSendingShimmer(borderRadius: 15),
                      ),
                      const Positioned(
                        left: 7,
                        bottom: 7,
                        child: _SendingChip(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (message.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
              child: Text(
                message.text,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  color: mine ? DnkColors.textSecondary : StreamPalette.inkSoft,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 2),
            child: _BubbleMeta(
              message: message,
              mine: mine,
              peerRead: peerRead,
            ),
          ),
        ],
      ),
    );
  }
}

/// Voice message with a duration-derived waveform, play/pause and progress.
class DmVoiceBubble extends StatefulWidget {
  const DmVoiceBubble({
    super.key,
    required this.message,
    required this.mine,
    this.peerRead = false,
    this.onLongPress,
    this.onReplyTap,
    this.highlighted = false,
  });

  final DmMessage message;
  final bool mine;
  final bool peerRead;
  final VoidCallback? onLongPress;
  final VoidCallback? onReplyTap;
  final bool highlighted;

  @override
  State<DmVoiceBubble> createState() => _DmVoiceBubbleState();
}

class _DmVoiceBubbleState extends State<DmVoiceBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: math.max(500, widget.message.durationMs)),
  );

  /// Lazily created on first play so simply *rendering* a voice bubble never
  /// touches the audio plugin (cheap lists, no platform init, test-friendly).
  AudioPlayer? _player;
  StreamSubscription<dynamic>? _completeSub;
  bool _playing = false;
  bool _loadingAudio = false;
  double _speed = 1.0;

  Future<void> _cycleSpeed() async {
    Haptics.tap();
    final next = _speed == 1.0 ? 1.5 : (_speed == 1.5 ? 2.0 : 1.0);
    setState(() => _speed = next);
    final baseMs = math.max(500, widget.message.durationMs);
    _progress.duration = Duration(milliseconds: (baseMs / next).round());
    try {
      await _player?.setPlaybackRate(next);
    } catch (_) {}
    if (_playing) {
      _progress.forward(from: _progress.value);
    }
  }

  @override
  void dispose() {
    unawaited(_completeSub?.cancel());
    _player?.dispose();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    Haptics.tap();
    final player = _player ??= AudioPlayer();
    _completeSub ??= player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() => _playing = false);
      _progress.reset();
    });
    if (_playing) {
      await player.pause();
      _progress.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }
    final url = context.api.absoluteUrl(widget.message.mediaUrl);
    if (url.isEmpty) return;
    setState(() {
      _loadingAudio = true;
      _playing = true;
    });
    _progress.forward(from: _progress.value >= 1 ? 0 : _progress.value);
    try {
      await player.setPlaybackRate(_speed);
      await player.play(UrlSource(url));
    } catch (error) {
      debugPrint('dm voice play failed: $error');
      if (!mounted) return;
      setState(() => _playing = false);
      _progress.stop();
      showSnack(context, 'Không phát được tin nhắn thoại.', isError: true);
    } finally {
      if (mounted) setState(() => _loadingAudio = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.mine;
    final tint = mine ? DnkColors.textOnGold : StreamPalette.ink;
    final duration = dmDuration(widget.message.durationMs);
    return DmBubbleGesture(
      onLongPress: widget.onLongPress,
      child: _BubbleShell(
        mine: mine,
        highlighted: widget.highlighted,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message.isForwarded) DmForwardLabel(mine: mine),
            if (widget.message.replyTo != null)
              DmReplyQuote(
                reply: widget.message.replyTo!,
                mine: mine,
                onTap: widget.onReplyTap,
              ),
            SizedBox(
              width: 190,
              child: Row(
                children: [
                  _PlayButton(
                    playing: _playing,
                    loading: _loadingAudio,
                    mine: mine,
                    onTap: _toggle,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedBuilder(
                          animation: _progress,
                          builder: (context, _) => CustomPaint(
                            size: const Size(double.infinity, 20),
                            painter: _WavePainter(
                              progress: _progress.value,
                              seed: widget.message.id.hashCode,
                              active: mine
                                  ? DnkColors.textOnGold
                                  : StreamPalette.ink,
                              inactive: tint.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              _playing ? 'Đang phát…' : 'Nghe',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9.5,
                                color: tint.withValues(alpha: 0.7),
                              ),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: _cycleSpeed,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tint.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${_speed == _speed.roundToDouble() ? _speed.toInt() : _speed}x',
                                  style: TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: tint,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (widget.message.durationMs > 0)
                              Text(
                                duration,
                                style: TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 9.5,
                                  color: tint.withValues(alpha: 0.5),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            _BubbleMeta(
              message: widget.message,
              mine: mine,
              peerRead: widget.peerRead,
            ),
          ],
        ),
      ),
    );
  }
}

/// A recalled message: italic, no media, no actions (contract §2.1).
class DmDeletedBubble extends StatelessWidget {
  const DmDeletedBubble({super.key, required this.mine});

  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: DnkColors.surface2.withValues(alpha: 0.72),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 5),
          bottomRight: Radius.circular(mine ? 5 : 18),
        ),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.block_rounded,
            size: 12,
            color: DnkColors.textTertiary.withValues(alpha: 0.8),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Tin nhắn đã thu hồi',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                height: 1.4,
                fontStyle: FontStyle.italic,
                color: DnkColors.textTertiary.withValues(alpha: 0.9),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Wraps a bubble with the long-press affordance (contract §2 action sheet).
class DmBubbleGesture extends StatelessWidget {
  const DmBubbleGesture({super.key, required this.child, this.onLongPress});

  final Widget child;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    if (onLongPress == null) return child;
    return GestureDetector(
      onLongPress: () {
        Haptics.impact();
        onLongPress!();
      },
      child: child,
    );
  }
}

/// “Đã chuyển tiếp” label rendered on top of a forwarded bubble.
class DmForwardLabel extends StatelessWidget {
  const DmForwardLabel({super.key, required this.mine, this.onPaper = false});

  final bool mine;

  /// Set when the label sits above an image bubble (outside the shell).
  final bool onPaper;

  @override
  Widget build(BuildContext context) {
    final color = onPaper
        ? DnkColors.textTertiary
        : (mine ? DnkColors.textOnGold : StreamPalette.inkSoft).withValues(
            alpha: 0.72,
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.forward_rounded, size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            'Đã chuyển tiếp',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.5,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The quoted original rendered at the top of a reply bubble.
class DmReplyQuote extends StatelessWidget {
  const DmReplyQuote({
    super.key,
    required this.reply,
    required this.mine,
    this.onTap,
    this.onPaper = false,
  });

  final DmReplyPreview reply;
  final bool mine;
  final VoidCallback? onTap;

  /// Set when the quote sits outside the bubble (above an image bubble).
  final bool onPaper;

  @override
  Widget build(BuildContext context) {
    final onDark = onPaper;
    final barColor = onDark
        ? DnkColors.goldDeep
        : (mine ? DnkColors.textOnGold : DnkColors.goldDeep);
    final titleColor = onDark
        ? DnkColors.textSecondary
        : (mine ? DnkColors.textOnGold : DnkColors.goldDeep);
    final bodyColor = onDark
        ? DnkColors.textTertiary
        : (mine ? DnkColors.textOnGold : StreamPalette.inkSoft).withValues(
            alpha: 0.78,
          );
    final background = onDark
        ? DnkColors.surface2.withValues(alpha: 0.9)
        : (mine
              ? DnkColors.textOnGold.withValues(alpha: 0.13)
              : StreamPalette.paperEdge.withValues(alpha: 0.24));
    final sender = (reply.senderName ?? '').trim();

    final content = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(7, 5, 8, 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(9),
        border: Border(left: BorderSide(color: barColor, width: 2.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (reply.isImage) ...[
                Icon(Icons.photo_rounded, size: 10, color: titleColor),
                const SizedBox(width: 3),
              ] else if (reply.isVoice) ...[
                Icon(Icons.mic_rounded, size: 10, color: titleColor),
                const SizedBox(width: 3),
              ] else if (reply.isSticker) ...[
                Icon(
                  Icons.emoji_emotions_rounded,
                  size: 10,
                  color: titleColor,
                ),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  sender.isEmpty ? 'Tin nhắn gốc' : sender,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 1.5),
          Text(
            reply.previewText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10.5,
              height: 1.3,
              fontStyle: reply.deleted ? FontStyle.italic : FontStyle.normal,
              color: bodyColor,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap!();
      },
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }
}

/// A sticker bubble (v3.5.0): big art, no bubble chrome, quote + meta below.
///
/// Stickers intentionally break the bubble shell: Telegram-style stickers are
/// the message, not content inside a card. A reply quote and the timestamp still
/// render underneath so the message stays actionable and time-anchored.
class DmStickerBubble extends StatelessWidget {
  const DmStickerBubble({
    super.key,
    required this.message,
    required this.mine,
    this.peerRead = false,
    this.onLongPress,
    this.onReplyTap,
    this.highlighted = false,
    this.size = 132,
  });

  final DmMessage message;
  final bool mine;
  final bool peerRead;
  final VoidCallback? onLongPress;
  final VoidCallback? onReplyTap;
  final bool highlighted;
  final double size;

  @override
  Widget build(BuildContext context) {
    final readColor = mine
        ? DnkColors.textOnGold.withValues(alpha: 0.62)
        : DnkColors.textTertiary;
    return DmBubbleGesture(
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false
            ? Duration.zero
            : DnkMotion.fast,
        padding: const EdgeInsets.all(3),
        decoration: highlighted
            ? BoxDecoration(
                color: DnkColors.goldBright.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(DnkRadius.lg),
                border: Border.all(
                  color: DnkColors.goldBright.withValues(alpha: 0.55),
                ),
              )
            : null,
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (message.isForwarded)
              Padding(
                padding: const EdgeInsets.only(bottom: 3, left: 4, right: 4),
                child: DmForwardLabel(mine: mine, onPaper: true),
              ),
            if (message.replyTo != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: DmReplyQuote(
                  reply: message.replyTo!,
                  mine: mine,
                  onPaper: true,
                  onTap: onReplyTap,
                ),
              ),
            DmStickerArt(
              stickerId: message.stickerId ?? '',
              emoji: message.stickerEmoji,
              size: size,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (message.isEdited)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        'đã sửa',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9,
                          fontStyle: FontStyle.italic,
                          color: readColor,
                        ),
                      ),
                    ),
                  Text(
                    formatClock(message.createdAt ?? DateTime.now()),
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      color: readColor,
                    ),
                  ),
                  if (mine) ...[
                    const SizedBox(width: 4),
                    DmTicks(
                      pending: message.pending,
                      failed: message.failed,
                      read: peerRead,
                      size: 12,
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

/// Reaction chips under a bubble; tap toggles, long-press opens the sheet.
class DmReactionRow extends StatelessWidget {
  const DmReactionRow({
    super.key,
    required this.reactions,
    required this.mine,
    required this.onToggle,
    this.onLongPress,
  });

  final List<DmReaction> reactions;

  /// Whether the bubble belongs to the signed-in user (alignment only).
  final bool mine;
  final ValueChanged<String> onToggle;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    if (reactions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: mine ? WrapAlignment.end : WrapAlignment.start,
        children: [
          for (final reaction in reactions)
            GestureDetector(
              onTap: () {
                Haptics.tap();
                onToggle(reaction.emoji);
              },
              onLongPress: onLongPress == null
                  ? null
                  : () {
                      Haptics.impact();
                      onLongPress!();
                    },
              child: AnimatedContainer(
                duration: DnkDurations.fast,
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: reaction.mine
                      ? DnkColors.gold.withValues(alpha: 0.20)
                      : DnkColors.surface2,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: reaction.mine
                        ? DnkColors.goldBright.withValues(alpha: 0.85)
                        : DnkColors.borderSoft,
                  ),
                  boxShadow: reaction.mine
                      ? [
                          BoxShadow(
                            color: DnkColors.gold.withValues(alpha: 0.22),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      reaction.emoji,
                      style: const TextStyle(fontSize: 11.5, height: 1.1),
                    ),
                    if (reaction.count > 1) ...[
                      const SizedBox(width: 3),
                      Text(
                        '${reaction.count}',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: reaction.mine
                              ? DnkColors.goldBright
                              : DnkColors.textSecondary,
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

/// Banner pinned under the app bar showing the newest pinned message.
class DmPinnedBanner extends StatelessWidget {
  const DmPinnedBanner({
    super.key,
    required this.message,
    required this.total,
    required this.onTap,
  });

  final DmMessage message;
  final int total;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                DnkColors.gold.withValues(alpha: 0.18),
                DnkColors.surface2.withValues(alpha: 0.95),
              ],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.42)),
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DnkColors.gold.withValues(alpha: 0.18),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.45),
                  ),
                ),
                child: const Icon(
                  Icons.push_pin_rounded,
                  size: 13,
                  color: DnkColors.goldBright,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Tin nhắn đã ghim',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            color: DnkColors.goldBright,
                          ),
                        ),
                        if (total > 1) ...[
                          const SizedBox(width: 5),
                          Text(
                            '· $total',
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      dmPreview(message),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: DnkColors.gold,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.playing,
    required this.loading,
    required this.mine,
    required this.onTap,
  });

  final bool playing;
  final bool loading;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: mine
              ? DnkColors.textOnGold.withValues(alpha: 0.14)
              : StreamPalette.ink.withValues(alpha: 0.08),
          border: Border.all(
            color: mine
                ? DnkColors.textOnGold.withValues(alpha: 0.5)
                : StreamPalette.paperEdge,
          ),
        ),
        child: loading
            ? Padding(
                padding: const EdgeInsets.all(9),
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    mine ? DnkColors.textOnGold : StreamPalette.ink,
                  ),
                ),
              )
            : Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 18,
                color: mine ? DnkColors.textOnGold : StreamPalette.ink,
              ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.progress,
    required this.seed,
    required this.active,
    required this.inactive,
  });

  final double progress;
  final int seed;
  final Color active;
  final Color inactive;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 22;
    final random = math.Random(seed & 0x7fffffff);
    final width = size.width / bars;
    final activeWidth = size.width * progress.clamp(0.0, 1.0);
    for (var i = 0; i < bars; i++) {
      final height = 4 + random.nextDouble() * (size.height - 6);
      final x = i * width + width * 0.25;
      final paint = Paint()
        ..strokeWidth = width * 0.5
        ..strokeCap = StrokeCap.round
        ..color = x < activeWidth ? active : inactive;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.active != active;
}

/// Tells bubbles whether they sit at the start / end of a run of consecutive
/// messages from one sender, so they can join corners and show a single tail.
class DmBubbleGrouping extends InheritedWidget {
  const DmBubbleGrouping({
    super.key,
    required this.first,
    required this.last,
    required super.child,
  });

  final bool first;
  final bool last;

  static DmBubbleGrouping of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DmBubbleGrouping>() ??
      const DmBubbleGrouping(first: true, last: true, child: SizedBox.shrink());

  @override
  bool updateShouldNotify(DmBubbleGrouping old) =>
      first != old.first || last != old.last;
}

class _BubbleShell extends StatelessWidget {
  const _BubbleShell({
    required this.mine,
    required this.child,
    this.highlighted = false,
  });

  final bool mine;
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final mood = DmThemeScope.of(context);
    final grouping = DmBubbleGrouping.of(context);
    final near = Radius.circular(grouping.first ? 18 : 5);
    final nearBottom = Radius.circular(grouping.last ? 3 : 5);
    const far = Radius.circular(18);
    return AnimatedContainer(
      duration: DnkDurations.normal,
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
      decoration: BoxDecoration(
        gradient: mine
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: mood.bubbleGradient,
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [StreamPalette.paper, StreamPalette.paperWarm],
              ),
        borderRadius: BorderRadius.only(
          topLeft: mine ? far : near,
          topRight: mine ? near : far,
          bottomLeft: mine ? far : nearBottom,
          bottomRight: mine ? nearBottom : far,
        ),
        border: Border.all(
          color: highlighted
              ? mood.accent
              : (mine
                    ? mood.bubbleGradient.last.withValues(alpha: 0.75)
                    : StreamPalette.paperEdge.withValues(alpha: 0.9)),
          width: highlighted ? 1.8 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
          if (highlighted)
            BoxShadow(
              color: mood.accent.withValues(alpha: 0.45),
              blurRadius: 22,
              spreadRadius: 1,
            ),
        ],
      ),
      child: child,
    );
  }
}

class _BubbleMeta extends StatelessWidget {
  const _BubbleMeta({
    required this.message,
    required this.mine,
    required this.peerRead,
  });

  final DmMessage message;
  final bool mine;
  final bool peerRead;

  @override
  Widget build(BuildContext context) {
    final mood = DmThemeScope.of(context);
    final color = (mine ? mood.bubbleText : StreamPalette.inkSoft)
        .withValues(alpha: 0.68);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (message.isEdited) ...[
          Text(
            '(đã sửa)',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 8.5,
              fontStyle: FontStyle.italic,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
        ],
        Text(
          formatClock(message.createdAt ?? DateTime.now()),
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 8.5,
            color: color,
          ),
        ),
        if (mine) ...[
          const SizedBox(width: 4),
          DmTicks(
            pending: message.pending,
            failed: message.failed,
            read: peerRead,
          ),
        ],
      ],
    );
  }
}

/// `⏳` while sending, `✓` sent, `✓✓` read, `!` failed.
class DmTicks extends StatelessWidget {
  const DmTicks({
    super.key,
    this.pending = false,
    this.failed = false,
    this.read = false,
    this.size = 12,
  });

  final bool pending;
  final bool failed;
  final bool read;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Icon(Icons.error_rounded, size: size, color: DnkColors.danger);
    }
    if (pending) {
      return Icon(
        Icons.schedule_rounded,
        size: size,
        color: DnkColors.textOnGold.withValues(alpha: 0.7),
      );
    }
    return Icon(
      read ? Icons.done_all_rounded : Icons.done_rounded,
      size: size,
      color: read
          ? DnkColors.textOnGold
          : DnkColors.textOnGold.withValues(alpha: 0.55),
    );
  }
}

/// An animated soundwave “đang nhập…” bubble on the peer side.
class DmTypingBubble extends StatefulWidget {
  const DmTypingBubble({super.key, required this.name});

  final String? name;

  @override
  State<DmTypingBubble> createState() => _DmTypingBubbleState();
}

class _DmTypingBubbleState extends State<DmTypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mood = DmThemeScope.of(context);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: StreamPalette.paper,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(5),
              bottomRight: Radius.circular(18),
            ),
            border: Border.all(
              color: mood.accent.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: mood.accent.withValues(alpha: 0.14),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 5; i++)
                  Builder(
                    builder: (_) {
                      final phase = (_controller.value * math.pi * 2) - i * 0.72;
                      final wave = reduce ? 0.55 : (0.35 + 0.65 * ((math.sin(phase) + 1) / 2));
                      return Container(
                        width: 3,
                        height: 5 + wave * 11,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: StreamPalette.inkSoft.withValues(
                            alpha: 0.45 + 0.45 * wave,
                          ),
                        ),
                      );
                    },
                  ),
                const SizedBox(width: 7),
                Text(
                  'đang soạn tin…',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    fontStyle: FontStyle.italic,
                    color: StreamPalette.inkSoft.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Small “Đang gửi…” chip shown over an uploading image bubble.
class _SendingChip extends StatelessWidget {
  const _SendingChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: DnkColors.goldBright.withValues(alpha: 0.35)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 8,
            height: 8,
            child: CircularProgressIndicator(
              strokeWidth: 1.4,
              valueColor: AlwaysStoppedAnimation<Color>(DnkColors.goldBright),
            ),
          ),
          SizedBox(width: 5),
          Text(
            'Đang gửi…',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 8.5,
              fontWeight: FontWeight.w600,
              color: DnkColors.goldBright,
            ),
          ),
        ],
      ),
    );
  }
}

/// Fullscreen pinch-to-zoom image lightbox for DM photos.
Future<void> showDmImage(
  BuildContext context,
  String url, {
  String? caption,
  String? senderName,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black.withValues(alpha: 0.96),
      pageBuilder: (_, _, _) => _DmImageLightbox(
        url: url,
        caption: caption,
        senderName: senderName,
      ),
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    ),
  );
}

class _DmImageLightbox extends StatefulWidget {
  const _DmImageLightbox({
    required this.url,
    this.caption,
    this.senderName,
  });

  final String url;
  final String? caption;
  final String? senderName;

  @override
  State<_DmImageLightbox> createState() => _DmImageLightboxState();
}

class _DmImageLightboxState extends State<_DmImageLightbox> {
  final TransformationController _transform = TransformationController();
  double _scale = 1.0;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleDoubleTapZoom() {
    Haptics.tap();
    if (_scale > 1.2) {
      _transform.value = Matrix4.identity();
      setState(() => _scale = 1.0);
    } else {
      _transform.value = Matrix4.diagonal3Values(2.3, 2.3, 1.0);
      setState(() => _scale = 2.3);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cleanCaption = (widget.caption ?? '').trim();
    final sender = (widget.senderName ?? '').trim();
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onDoubleTap: _toggleDoubleTapZoom,
            child: InteractiveViewer(
              transformationController: _transform,
              minScale: 0.8,
              maxScale: 5.0,
              onInteractionEnd: (_) {
                final s = _transform.value.getMaxScaleOnAxis();
                if (mounted) setState(() => _scale = s);
              },
              child: Center(
                child: RemoteImage(
                  url: widget.url,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                8,
                MediaQuery.paddingOf(context).top + 6,
                8,
                12,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.78),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      sender.isNotEmpty ? sender : 'Ảnh tin nhắn',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_scale.toStringAsFixed(1)}x',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
          if (cleanCaption.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 20,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Text(
                  cleanCaption,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    height: 1.4,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Centered day pill used between bubbles.
class DmDaySeparator extends StatelessWidget {
  const DmDaySeparator({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          const Expanded(child: GoldHairline(opacity: 0.18)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Text(
                label,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
          ),
          const Expanded(child: GoldHairline(opacity: 0.18)),
        ],
      ),
    );
  }
}

// ============================================================================
// pinned list sheet
// ============================================================================

/// Opens the pinned-message list (contract §2.6 `GET /conversations/:id/pins`).
///
/// Resolves with the tapped message so the chat can jump to it, or `null` when
/// the sheet was simply dismissed.
Future<DmMessage?> showDmPinnedSheet(
  BuildContext context, {
  required DmApi api,
  required String conversationId,
  required String myId,
  List<DmMessage> initial = const [],
  DmMessage Function(DmMessage)? decrypt,
}) {
  return showModalBottomSheet<DmMessage>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
    builder: (ctx) => _PinnedSheet(
      api: api,
      conversationId: conversationId,
      myId: myId,
      initial: initial,
      decrypt: decrypt,
    ),
  );
}

class _PinnedSheet extends StatefulWidget {
  const _PinnedSheet({
    required this.api,
    required this.conversationId,
    required this.myId,
    this.initial = const [],
    this.decrypt,
  });

  final DmApi api;
  final String conversationId;
  final String myId;
  final List<DmMessage> initial;
  final DmMessage Function(DmMessage)? decrypt;

  @override
  State<_PinnedSheet> createState() => _PinnedSheetState();
}

class _PinnedSheetState extends State<_PinnedSheet> {
  late List<DmMessage> _items = widget.initial;
  late bool _loading = widget.initial.isEmpty;
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initial.isEmpty) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rawItems = await widget.api.pins(widget.conversationId);
      final items = widget.decrypt != null
          ? rawItems.map(widget.decrypt!).toList(growable: false)
          : rawItems;
      if (!mounted) return;
      setState(() {
        _items = items;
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

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.62;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.push_pin_rounded,
                  size: 18,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tin nhắn đã ghim',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Chạm vào một tin nhắn để xem trong cuộc trò chuyện.',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: GoldHairline(opacity: 0.16),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      // Skeleton rows instead of a spinner: this panel lists peers, so the
      // skeleton shows the list's own shape while it loads.
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: ShimmerList(count: 4, leading: 40, lines: 1, spacing: 10),
      );
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 30,
                color: DnkColors.textTertiary,
              ),
              const SizedBox(height: 10),
              Text(
                error is ApiExceptionLike
                    ? error.friendly
                    : 'Không tải được tin nhắn đã ghim.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  color: DnkColors.textTertiary,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 150,
                child: SecondaryButton(
                  label: 'Thử lại',
                  onPressed: _load,
                  height: 40,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Chưa có tin nhắn nào được ghim trong cuộc trò chuyện này.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 12.5,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 20),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const PremiumDivider(indent: 4),
      itemBuilder: (context, index) {
        final message = _items[index];
        final mine = message.senderId == widget.myId;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(DnkRadius.sm),
            onTap: () {
              Haptics.tap();
              Navigator.of(context).pop(message);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        mine ? 'Bạn' : (message.senderName ?? 'Người dùng'),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.goldBright,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        formatClock(message.createdAt ?? DateTime.now()),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                      const Spacer(),
                      if (message.isEdited)
                        const Text(
                          '(đã sửa)',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 9,
                            fontStyle: FontStyle.italic,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    dmPreview(message),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      height: 1.4,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
