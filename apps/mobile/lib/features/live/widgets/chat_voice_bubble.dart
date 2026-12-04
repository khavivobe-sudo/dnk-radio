import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../../core/app_services.dart';
import '../../../core/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/common.dart';

/// Voice payload carried inside the live chat.
///
/// The backend contract for live voice is newer than the shipped server, so the
/// data rides in a marked string until `/chat:send` supports `type:'voice'`:
///   * internal marker: `\u0001V|<mediaUrl>|<durationMs>`
///   * human fallback (old server, plain text): `🎙️ Tin nhắn thoại 12s: <url>`
class VoicePayload {
  const VoicePayload({required this.url, required this.durationMs});

  static const String marker = '\u0001V|';
  static final RegExp _fallback = RegExp(r'^🎙️ Tin nhắn thoại\s*(\d+)s:\s*(\S+)\s*$');

  final String url;
  final int durationMs;

  Duration get duration => Duration(milliseconds: durationMs <= 0 ? 1000 : durationMs);

  /// Encodes a voice message into a [ChatMessage.text] marker.
  static String encode(String url, int durationMs) => '$marker$url|${durationMs.clamp(0, 600000)}';

  /// Parses either the internal marker or the human fallback text.
  static VoicePayload? parse(ChatMessage message) {
    final text = (message.text ?? '').trim();
    if (text.startsWith(marker)) {
      final rest = text.substring(marker.length);
      final split = rest.lastIndexOf('|');
      if (split <= 0) return VoicePayload(url: rest, durationMs: 0);
      final url = rest.substring(0, split);
      final ms = int.tryParse(rest.substring(split + 1)) ?? 0;
      if (url.isEmpty) return null;
      return VoicePayload(url: url, durationMs: ms);
    }
    final match = _fallback.firstMatch(text);
    if (match != null) {
      final seconds = int.tryParse(match.group(1) ?? '') ?? 0;
      final url = match.group(2) ?? '';
      if (url.isEmpty) return null;
      return VoicePayload(url: url, durationMs: seconds * 1000);
    }
    return null;
  }

  /// True when a raw chat payload (or its text) describes a voice message.
  static bool detect(String? type, String? url, String? text) {
    if (type == 'voice') return true;
    if (url != null && isAudioUrl(url)) return true;
    if (text != null) {
      if (text.startsWith(marker)) return true;
      if (_fallback.hasMatch(text.trim())) return true;
    }
    return false;
  }

  static bool isAudioUrl(String url) {
    final lower = url.toLowerCase();
    return lower.endsWith('.m4a') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.wav') ||
        lower.contains('.m4a?') ||
        lower.contains('.webm?');
  }

  /// Human-readable fallback text (old server without voice support).
  static String fallbackText(String url, int durationMs) {
    final seconds = math.max(1, (durationMs / 1000).round());
    return '🎙️ Tin nhắn thoại ${seconds}s: $url';
  }
}

/// Playback state shared across the live chat so only ONE voice clip plays at a
/// time (starting another one stops the previous).
class LiveVoicePlayback {
  LiveVoicePlayback();

  AudioPlayer? _player;
  StreamSubscription<dynamic>? _completeSub;
  StreamSubscription<dynamic>? _positionSub;
  StreamSubscription<dynamic>? _durationSub;
  final ValueNotifier<String?> playingMessageId = ValueNotifier<String?>(null);
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration?> duration = ValueNotifier<Duration?>(null);
  final ValueNotifier<bool> loading = ValueNotifier<bool>(false);

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = _player = AudioPlayer();
    // Listeners are registered exactly once per player (never per tap).
    _completeSub = player.onPlayerComplete.listen((_) {
      playingMessageId.value = null;
      position.value = Duration.zero;
    });
    _positionSub = player.onPositionChanged.listen((p) {
      if (playingMessageId.value != null) position.value = p;
    });
    _durationSub = player.onDurationChanged.listen((d) {
      if (playingMessageId.value != null && d > Duration.zero) duration.value = d;
    });
    return player;
  }

  Future<void> toggle(String messageId, String absoluteUrl, Duration fallbackDuration) async {
    if (playingMessageId.value == messageId) {
      await stop();
      return;
    }
    await stop();
    final player = _ensurePlayer();
    loading.value = true;
    playingMessageId.value = messageId;
    position.value = Duration.zero;
    duration.value = fallbackDuration;
    try {
      await player.play(UrlSource(absoluteUrl));
    } catch (_) {
      playingMessageId.value = null;
      position.value = Duration.zero;
    } finally {
      loading.value = false;
    }
  }

  Future<void> stop() async {
    if (playingMessageId.value == null && _player == null) return;
    playingMessageId.value = null;
    position.value = Duration.zero;
    try {
      await _player?.stop();
    } catch (_) {
      // ignore
    }
  }

  /// Stops playback and disposes the underlying native [AudioPlayer] while
  /// keeping the [ValueNotifier]s alive until [dispose] (so unmounting widgets
  /// can still cleanly detach their listeners).
  Future<void> releasePlayer() async {
    playingMessageId.value = null;
    position.value = Duration.zero;
    duration.value = null;
    loading.value = false;
    final completeSub = _completeSub;
    final positionSub = _positionSub;
    final durationSub = _durationSub;
    final player = _player;
    _completeSub = null;
    _positionSub = null;
    _durationSub = null;
    _player = null;
    await completeSub?.cancel();
    await positionSub?.cancel();
    await durationSub?.cancel();
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  void dispose() {
    unawaited(_completeSub?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_durationSub?.cancel());
    final player = _player;
    _player = null;
    if (player != null) {
      unawaited(player.stop().catchError((Object _) {}));
      unawaited(player.dispose().catchError((Object _) {}));
    }
    playingMessageId.dispose();
    position.dispose();
    duration.dispose();
    loading.dispose();
  }
}

/// A voice message bubble for the live chat: avatar/name handled by the caller,
/// this is the pill itself — play/pause, duration-derived waveform and progress.
class LiveVoiceBubble extends StatefulWidget {
  const LiveVoiceBubble({
    super.key,
    required this.message,
    required this.payload,
    required this.playback,
    required this.mine,
    this.onTapUser,
  });

  final ChatMessage message;
  final VoicePayload payload;
  final LiveVoicePlayback playback;
  final bool mine;
  final void Function(User user)? onTapUser;

  @override
  State<LiveVoiceBubble> createState() => _LiveVoiceBubbleState();
}

class _LiveVoiceBubbleState extends State<LiveVoiceBubble> {
  bool _failed = false;

  Future<void> _toggle() async {
    final url = context.api.absoluteUrl(widget.payload.url);
    if (url.isEmpty) return;
    _failed = false;
    await widget.playback.toggle(widget.message.id, url, widget.payload.duration);
    if (widget.playback.playingMessageId.value == null && mounted) {
      setState(() => _failed = true);
      showSnack(context, 'Không phát được tin nhắn thoại.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.mine;
    final tint = mine ? DnkColors.goldBright : DnkColors.moon;
    final durationLabel = _durationLabel(widget.payload.durationMs);
    return ValueListenableBuilder<String?>(
      valueListenable: widget.playback.playingMessageId,
      builder: (context, playingId, _) {
        final playing = playingId == widget.message.id;
        return ValueListenableBuilder<Duration>(
          valueListenable: widget.playback.position,
          builder: (context, position, _) {
            final totalMs = widget.payload.durationMs <= 0 ? 1000 : widget.payload.durationMs;
            final progress = playing ? (position.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
            return Container(
              width: 196,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: mine ? DnkColors.goldDeep.withValues(alpha: 0.22) : DnkColors.ink.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tint.withValues(alpha: 0.28)),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _toggle,
                    behavior: HitTestBehavior.opaque,
                    child: Semantics(
                      button: true,
                      label: playing ? 'Tạm dừng tin nhắn thoại' : 'Phát tin nhắn thoại',
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: mine ? DnkColors.goldGradient : null,
                          color: mine ? null : DnkColors.gold.withValues(alpha: 0.16),
                          border: Border.all(color: tint.withValues(alpha: 0.4)),
                        ),
                        child: Icon(
                          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          size: 18,
                          color: mine ? DnkColors.textOnGold : DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 20,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _VoiceWavePainter(
                              progress: progress,
                              seed: widget.message.id.hashCode,
                              active: tint,
                              inactive: tint.withValues(alpha: 0.22),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              playing ? _fmt(position) : 'Nghe',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9.5,
                                color: tint.withValues(alpha: 0.75),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _failed ? 'Lỗi phát' : durationLabel,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9.5,
                                color: _failed ? DnkColors.danger : tint.withValues(alpha: 0.55),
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
      },
    );
  }

  static String _durationLabel(int ms) {
    final seconds = math.max(1, (ms / 1000).round());
    if (seconds < 60) return '${seconds}s';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}

class _VoiceWavePainter extends CustomPainter {
  _VoiceWavePainter({
    required this.progress,
    required this.seed,
    required this.active,
    required this.inactive,
  });

  final double progress;
  final int seed;
  final Color active;
  final Color inactive;

  static const int _bars = 26;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final barWidth = size.width / (_bars * 1.8);
    final gap = (size.width - barWidth * _bars) / (_bars - 1);
    final activeBars = (progress * _bars).floor();
    for (var i = 0; i < _bars; i++) {
      final level = 0.25 + random.nextDouble() * 0.75;
      final height = size.height * (0.35 + level * 0.65);
      final x = i * (barWidth + gap);
      final paint = Paint()
        ..color = i <= activeBars ? active : inactive
        ..strokeWidth = barWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(x + barWidth / 2, (size.height - height) / 2),
        Offset(x + barWidth / 2, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceWavePainter old) =>
      old.progress != progress || old.active != active || old.inactive != inactive;
}
