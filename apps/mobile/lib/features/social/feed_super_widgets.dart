import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';

/// Parses and encodes optional inline voice-note markers inside Community posts:
/// `[[voice:<url>|<durationMs>]]`
///
/// Backwards-compatible with every backend post endpoint — requires zero schema
/// migration while unlocking Instagram-killer audio posts on the Community feed.
class PostVoiceNote {
  const PostVoiceNote({
    required this.url,
    required this.durationMs,
    required this.cleanText,
  });

  final String url;
  final int durationMs;
  final String cleanText;

  static const int maxDurationMs = 300000;

  static final RegExp _pattern = RegExp(r'\[\[voice:([^|\]]+)\|(\d+)\]\]');

  static PostVoiceNote? parse(String rawContent) {
    final match = _pattern.firstMatch(rawContent);
    if (match == null) return null;
    final url = (match.group(1) ?? '').trim();
    if (url.isEmpty) return null;
    final ms = int.tryParse(match.group(2) ?? '') ?? 0;
    final clean = rawContent.replaceAll(_pattern, '').trim();
    return PostVoiceNote(url: url, durationMs: ms, cleanText: clean);
  }

  static String encode({
    required String text,
    required String voiceUrl,
    required int durationMs,
  }) {
    final tag = '[[voice:$voiceUrl|${durationMs.clamp(400, maxDurationMs)}]]';
    final trimmed = text.trim();
    return trimmed.isEmpty ? tag : '$trimmed\n$tag';
  }

  static bool hasVoice(String rawContent) => _pattern.hasMatch(rawContent);
}

/// Interactive Radio Voice-Note Player rendered inside Community post cards.
class PostVoicePlayerCard extends StatefulWidget {
  const PostVoicePlayerCard({
    super.key,
    required this.voice,
    required this.resolvedUrl,
  });

  final PostVoiceNote voice;
  final String resolvedUrl;

  @override
  State<PostVoicePlayerCard> createState() => _PostVoicePlayerCardState();
}

class _PostVoicePlayerCardState extends State<PostVoicePlayerCard> {
  AudioPlayer? _player;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  bool _playing = false;
  bool _loading = false;
  Duration _position = Duration.zero;
  late Duration _total = Duration(
    milliseconds: widget.voice.durationMs > 0 ? widget.voice.durationMs : 15000,
  );

  @override
  void dispose() {
    unawaited(_posSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_player?.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    Haptics.tap();
    if (_playing) {
      await _player?.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final player = _player ??= AudioPlayer();
      _posSub ??= player.onPositionChanged.listen((d) {
        if (mounted) setState(() => _position = d);
      });
      _stateSub ??= player.onPlayerStateChanged.listen((s) {
        if (!mounted) return;
        if (s == PlayerState.completed) {
          setState(() {
            _playing = false;
            _position = Duration.zero;
          });
        }
      });
      await player.play(UrlSource(widget.resolvedUrl));
      final dur = await player.getDuration();
      if (mounted) {
        setState(() {
          if (dur != null && dur.inMilliseconds > 0) _total = dur;
          _playing = true;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _playing = false;
        });
        showSnack(context, 'Không phát được đoạn ghi âm lúc này.', isError: true);
      }
    }
  }

  String _fmt(Duration d) {
    final s = d.inSeconds.clamp(0, 3599);
    final mm = (s ~/ 60).toString();
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = _total.inMilliseconds.clamp(1, 3600000);
    final progress = (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    const bars = <double>[
      0.35, 0.72, 0.55, 0.95, 0.62, 0.44, 0.88, 0.76,
      0.40, 0.92, 0.68, 0.52, 0.84, 0.48, 0.74, 0.36,
      0.66, 0.90, 0.58, 0.42,
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            DnkColors.ink.withValues(alpha: 0.92),
            DnkColors.surface2.withValues(alpha: 0.96),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _playing
              ? DnkColors.goldBright.withValues(alpha: 0.8)
              : DnkColors.gold.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _loading ? null : _toggle,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: DnkColors.goldGradient,
              ),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: DnkColors.textOnGold,
                      ),
                    )
                  : Icon(
                      _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: DnkColors.textOnGold,
                      size: 23,
                    ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.graphic_eq_rounded,
                      size: 13,
                      color: DnkColors.goldBright,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'Tâm sự giọng nói · Radio Clip',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _fmt(_playing ? _position : _total),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 22,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (var i = 0; i < bars.length; i++)
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1.5),
                            height: 6 + bars[i] * 15,
                            decoration: BoxDecoration(
                              color: (i / bars.length) <= progress
                                  ? DnkColors.goldBright
                                  : DnkColors.gold.withValues(alpha: 0.28),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                    ],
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

/// Animated Instagram-style double-tap heart burst overlaid on post photos.
class DoubleTapHeartBurst extends StatelessWidget {
  const DoubleTapHeartBurst({super.key, required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final v = animation.value;
        if (v <= 0.01 || v >= 0.99) return const SizedBox.shrink();
        final scale = v < 0.35
            ? Curves.elasticOut.transform((v / 0.35).clamp(0.0, 1.0)) * 1.15
            : 1.15 - ((v - 0.35) / 0.65) * 0.25;
        final opacity = v < 0.65 ? 1.0 : (1.0 - (v - 0.65) / 0.35).clamp(0.0, 1.0);
        return IgnorePointer(
          child: Center(
            child: Opacity(
              opacity: opacity,
              child: Transform.scale(
                scale: scale.clamp(0.2, 1.4),
                child: Icon(
                  Icons.favorite_rounded,
                  size: 86,
                  color: DnkColors.heart,
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Fullscreen pinch-to-zoom photo lightbox viewer for multi-photo Community posts.
Future<void> showPostImageLightbox(
  BuildContext context, {
  required List<String> urls,
  int initialIndex = 0,
  String? authorName,
  String? caption,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black.withValues(alpha: 0.95),
      pageBuilder: (_, _, _) => _PostImageLightbox(
        urls: urls,
        initialIndex: initialIndex,
        authorName: authorName,
        caption: caption,
      ),
    ),
  );
}

class _PostImageLightbox extends StatefulWidget {
  const _PostImageLightbox({
    required this.urls,
    required this.initialIndex,
    this.authorName,
    this.caption,
  });

  final List<String> urls;
  final int initialIndex;
  final String? authorName;
  final String? caption;

  @override
  State<_PostImageLightbox> createState() => _PostImageLightboxState();
}

class _PostImageLightboxState extends State<_PostImageLightbox> {
  late final PageController _ctrl = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.4),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.urls.length > 1
              ? '${_index + 1} / ${widget.urls.length}'
              : (widget.authorName ?? 'Ảnh bài viết'),
          style: const TextStyle(fontSize: 14, color: Colors.white),
        ),
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _ctrl,
            itemCount: widget.urls.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.0,
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: context.api.absoluteUrl(widget.urls[i]),
                  fit: BoxFit.contain,
                  placeholder: (_, _) => const Center(
                    child: CircularProgressIndicator(color: DnkColors.gold),
                  ),
                  errorWidget: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 48,
                  ),
                ),
              ),
            ),
          ),
          if ((widget.caption ?? '').trim().isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewPaddingOf(context).bottom + 20,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  widget.caption!.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Trending Radio/Community hashtag rail at the top of the Community feed.
class TrendingVibeStrip extends StatelessWidget {
  const TrendingVibeStrip({
    super.key,
    required this.onSelectHashtag,
    this.activeTag,
  });

  final ValueChanged<String> onSelectHashtag;
  final String? activeTag;

  static const List<(String tag, String emoji)> _vibes = <(String, String)>[
    ('TamSuDem', '🌙'),
    ('HatLive', '🎤'),
    ('RadioChill', '🎧'),
    ('ChuaLanh', '✨'),
    ('GocNho', '☕'),
    ('KetBan', '💫'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: _vibes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final (tag, emoji) = _vibes[index];
          final selected = activeTag == tag;
          return GestureDetector(
            onTap: () {
              Haptics.tap();
              onSelectHashtag(tag);
            },
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: selected
                    ? DnkColors.gold.withValues(alpha: 0.22)
                    : DnkColors.surface2.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(DnkRadius.pill),
                border: Border.all(
                  color: selected
                      ? DnkColors.goldBright
                      : DnkColors.borderSoft.withValues(alpha: 0.65),
                ),
              ),
              child: Text(
                '$emoji #$tag',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? DnkColors.goldBright : DnkColors.textSecondary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
